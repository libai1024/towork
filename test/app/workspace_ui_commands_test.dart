import 'dart:io';
import 'dart:ui';

import 'package:drift/drift.dart' show driftRuntimeOptions;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/business_ui_commands.dart';
import 'package:towork/app/local_database_provider.dart';
import 'package:towork/app/local_workspace_session.dart';
import 'package:towork/app/providers.dart';
import 'package:towork/app/workspace_ui_commands.dart';
import 'package:towork/data/local/app_database.dart';
import 'package:towork/data/local/workspace_command_store.dart';
import 'package:towork/domain/models/models.dart';
import 'package:towork/domain/use_cases/category_actions.dart';
import 'package:towork/domain/workspace/workspace_commands.dart';
import 'package:towork/app/todo/async_todo_commands.dart';

void main() {
  late Directory dir;
  late AppDatabase db;
  late LocalWorkspaceSession session;
  late WorkspaceUiCommands commands;
  late AsyncTodoCommands todos;
  Future<void> attach() async {
    final store = SqliteWorkspaceCommandStore(db);
    session = LocalWorkspaceSession(store, await store.load());
    commands = WorkspaceUiCommands(
      session.todos,
      session.categories,
      session: session,
    );
    todos = AsyncTodoCommands(commands, DateTime.now);
  }

  Future<void> close() async {
    await session.dispose();
    session.todos.dispose();
    session.categories.dispose();
    await db.close();
  }

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('towork-ui-commands');
    db = AppDatabase.background(File('${dir.path}/db.sqlite'));
    await attach();
  });
  tearDown(() async {
    await close();
    await dir.delete(recursive: true);
  });

  test('empty production workspace never injects demo seeds', () {
    expect(session.todos.snapshot, isEmpty);
    expect(session.categories.snapshot, isEmpty);
    expect(session.todos, isNot(isA<TodoStore>()));
  });
  test('manual create, batch completion, restart and durable undo use the same records', () async {
    final createdCategory = await commands.run(
      (t, c) => c.createCategory(name: '工作', colorValue: 0xff112233),
    );
    final a = await todos.create(
      title: '准备周会',
      categoryId: createdCategory.value.id,
    );
    final b = await todos.create(
      title: '发送资料',
      categoryId: createdCategory.value.id,
    );
    expect(a.version, 1);
    final completed = await todos.complete([a.id, b.id]);
    expect(completed.count, 2);
    expect(
      session.todos.snapshot.every((t) => t.status == TodoStatus.done),
      isTrue,
    );
    await completed.undo();
    expect(
      session.todos.snapshot.every((t) => t.status == TodoStatus.pending),
      isTrue,
    );
    final deleted = await todos.delete([a.id]);
    expect(session.todos.byId(a.id), isNull);
    await deleted.undo();
    await close();
    db = AppDatabase.background(File('${dir.path}/db.sqlite'));
    await attach();
    expect(session.todos.snapshot, hasLength(2));
    expect(session.todos.byId(a.id)!.version, 5);
    expect(session.categories.snapshot.single.color, const Color(0xff112233));
  });
  test(
    'a stale detail edit is rejected instead of overwriting newer fields',
    () async {
      final initial = await todos.create(title: '初始');
      await commands.updateTodo(initial.copyWith(note: '已提交备注'));
      await expectLater(
        commands.updateTodo(initial.copyWith(title: '旧页面改名')),
        throwsA(isA<WorkspaceFailure>()),
      );
      expect(session.todos.byId(initial.id)!.note, '已提交备注');
      expect(session.todos.byId(initial.id)!.title, '初始');
    },
  );
  test(
    'failed save keeps projection intact and form retry reuses stable identity',
    () async {
      await db.customStatement('PRAGMA query_only = ON');
      await expectLater(
        commands.createTodo(title: '重试', operationId: 'same-form'),
        throwsA(isA<WorkspaceFailure>()),
      );
      expect(session.todos.snapshot, isEmpty);
      await db.customStatement('PRAGMA query_only = OFF');
      final result = await commands.createTodo(
        title: '重试',
        operationId: 'same-form',
      );
      expect(result.id, 'same-form_t_0');
      expect(session.todos.snapshot, hasLength(1));
    },
  );
  test(
    'clearing a deadline drops only relative rules in one undoable write',
    () async {
      final due = DateTime(2026, 11, 20, 18);
      final fixed = DateTime(2026, 11, 20, 8);
      final task = await todos.create(
        title: '核对库存',
        dueAt: due,
        remindRules: [
          const RemindRule(id: 'due', offsetMinutes: 0),
          RemindRule(id: 'fixed', absoluteAt: fixed),
          const RemindRule(id: 'before', offsetMinutes: 15),
        ],
      );
      final next = DateTime(2026, 11, 21);
      await todos.editSelection([task], TodoFieldEdit.reschedule(next));
      final scheduled = session.todos.byId(task.id)!;
      expect(scheduled.dueAt, next);
      expect(scheduled.remindRules, hasLength(3));
      const clear = TodoFieldEdit.reschedule(null);
      final change = await commands.editTodoFields([task.id], clear);
      final saved = session.todos.byId(task.id)!;
      final draft = clear.applyTo(scheduled, fixed);
      for (final result in [saved, draft]) {
        expect(result.dueAt, isNull);
        expect(result.remindRules.map((rule) => rule.id), ['fixed']);
        expect(result.remindRules.single.absoluteAt, fixed);
      }
      expect(saved.version, scheduled.version + 1);
      await change.undo();
      final restored = session.todos.byId(task.id)!;
      expect(restored.dueAt, next);
      expect(restored.remindRules.map((rule) => rule.id), [
        'due',
        'fixed',
        'before',
      ]);
      await close();
      db = AppDatabase.background(File('${dir.path}/db.sqlite'));
      await attach();
      expect(session.todos.byId(task.id)!.remindRules, hasLength(3));
    },
  );

  test('a batch retains a single durable undo, skips unchanged rows and rejects stale selections', () async {
    final category = (await commands.run(
      (_, repo) => repo.createCategory(name: '出差', colorValue: 0xff567890),
    )).value;
    final a = await todos.create(title: '机票', dueAt: DateTime(2026, 12, 8, 11));
    final b = await todos.create(
      title: '住宿',
      categoryId: category.id,
      dueAt: DateTime(2026, 12, 9, 18),
    );
    final move = await todos.editSelection([
      a,
      b,
      a,
    ], TodoFieldEdit.categorize(category.id));
    expect(move.count, 1);
    expect(session.todos.byId(a.id)!.categoryId, category.id);
    expect(session.todos.byId(b.id)!.version, b.version);
    await move.undo();
    expect(session.todos.byId(a.id)!.categoryId, isNull);
    final current = session.todos.byId(a.id)!;
    final reschedule = await todos.editSelection([
      current,
      b,
    ], TodoFieldEdit.reschedule(DateTime(2026, 12, 15, 12)));
    expect(reschedule.count, 2);
    await reschedule.undo();
    final first = session.todos.byId(a.id)!;
    final second = session.todos.byId(b.id)!;
    expect(first.dueAt, a.dueAt);
    expect(second.dueAt, b.dueAt);
    await commands.updateTodo(second.copyWith(note: '新备注'));
    for (final change in [
      () => todos.editSelection([
        first,
        second,
      ], const TodoFieldEdit.reschedule(null)),
      () => todos.editSelection([
        first,
        second,
      ], TodoFieldEdit.categorize(category.id)),
      () => todos.deleteSelection([first, second]),
    ]) {
      await expectLater(
        change(),
        throwsA(
          isA<WorkspaceFailure>().having(
            (error) => error.code,
            'code',
            WorkspaceFailureCode.versionConflict,
          ),
        ),
      );
    }
    expect(session.todos.byId(a.id)!.version, first.version);
    expect(session.todos.byId(b.id)!.note, '新备注');
    await expectLater(
      todos.editSelection([first], const TodoFieldEdit.categorize('removed')),
      throwsA(isA<WorkspaceFailure>()),
    );
    await close();
    db = AppDatabase.background(File('${dir.path}/db.sqlite'));
    await attach();
    expect(session.todos.byId(a.id)!.dueAt, a.dueAt);
    expect(session.todos.byId(b.id)!.dueAt, b.dueAt);
    expect(session.todos.byId(b.id)!.note, '新备注');
  });

  test('field commands deduplicate ids, skip unchanged writes and undo only the addressed task', () async {
    final task = await todos.create(title: '改期', note: '原备注');
    final other = await todos.create(title: '保持原样');
    final due = DateTime(2026, 11, 22, 9);
    final change = await commands.editTodoFields([
      task.id,
      task.id,
      'missing',
    ], TodoFieldEdit.reschedule(due));
    expect(change.value, 1);
    final unchanged = await todos.editSelection([
      session.todos.byId(task.id)!,
    ], TodoFieldEdit.reschedule(due.toUtc()));
    expect(unchanged.count, 0);
    expect(session.todos.byId(task.id)!.version, 2);
    expect((await db.select(db.workspaceOperations).get()).length, 3);
    await change.undo();
    final restored = session.todos.byId(task.id)!;
    expect(restored.dueAt, isNull);
    expect(restored.note, '原备注');
    expect(session.todos.byId(other.id)!.version, 1);
    expect((await todos.complete([task.id, task.id])).count, 1);
    expect((await todos.complete([task.id])).count, 0);
  });

  test(
    'a second connection can replay a committed form after other writes',
    () async {
      await todos.create(title: '已有记录');
      final due = DateTime(2026, 11, 20, 16);
      Future<Todo> submit(
        AsyncTodoCommands target, {
        String title = '  核对款项  ',
      }) => target.create(
        operationId: 'same-completed-form',
        title: title,
        note: '检查明细',
        priority: TodoPriority.urgent,
        dueAt: due,
        status: TodoStatus.done,
        remindRules: const [RemindRule(id: 'r1', offsetMinutes: 15)],
      );
      final original = await submit(todos);
      expect(original.sortOrder, 1);
      expect(original.completedAt, isNotNull);
      await todos.create(title: '另一条待办');
      final previousWarning =
          driftRuntimeOptions.dontWarnAboutMultipleDatabases;
      driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
      addTearDown(
        () => driftRuntimeOptions.dontWarnAboutMultipleDatabases =
            previousWarning,
      );
      final peerDb = AppDatabase.background(File('${dir.path}/db.sqlite'));
      final store = SqliteWorkspaceCommandStore(peerDb);
      final peer = LocalWorkspaceSession(store, await store.load());
      try {
        final peerCommands = WorkspaceUiCommands(
          peer.todos,
          peer.categories,
          session: peer,
        );
        final peerTodos = AsyncTodoCommands(peerCommands, DateTime.now);
        final replay = await submit(peerTodos);
        expect(replay.id, original.id);
        expect(replay.sortOrder, original.sortOrder);
        expect(replay.completedAt, original.completedAt);
        expect(replay.createdAt, original.createdAt);
        expect(replay.note, '检查明细');
        expect(replay.dueAt, due);
        expect(replay.priority, TodoPriority.urgent);
        expect(replay.remindRules.single.offsetMinutes, 15);
        expect(peer.todos.snapshot, hasLength(3));
        await expectLater(
          submit(peerTodos, title: '另一份表单'),
          throwsA(
            isA<WorkspaceFailure>().having(
              (e) => e.code,
              'code',
              WorkspaceFailureCode.idempotencyMismatch,
            ),
          ),
        );
        final chat = await peerCommands.appendTodo(
          title: '检查邮件',
          source: TodoSource.ai,
          sourceMessageId: 'chat1',
        );
        expect(chat.value.source, TodoSource.ai);
        expect(chat.value.sourceMessageId, 'chat1');
        await chat.undo();
      } finally {
        await peer.dispose();
        peer.todos.dispose();
        peer.categories.dispose();
        await peerDb.close();
      }
      await close();
      db = AppDatabase.background(File('${dir.path}/db.sqlite'));
      await attach();
      expect(session.todos.snapshot, hasLength(3));
      expect(session.todos.byId(original.id)!.title, '核对款项');
      expect(session.todos.byId(original.id)!.version, 1);
    },
  );

  test(
    'category delete and undo update both projections in one commit',
    () async {
      final category = (await commands.run(
        (t, c) => c.createCategory(name: '项目', colorValue: 0xff334455),
      )).value;
      final task = await todos.create(title: '任务', categoryId: category.id);
      final undo = await commands.deleteCategory(
        category.id,
        preview: CategoryDeletePreview.capture(
          category.id,
          session.categories,
          session.todos,
        ),
        policy: CategoryDeletionPolicy.keepTodosAndChildren,
      );
      expect(session.categories.snapshot, isEmpty);
      expect(session.todos.byId(task.id)!.categoryId, isNull);
      expect(await undo.undo(), CategoryUndoResult.restored);
      expect(session.categories.snapshot.single.id, category.id);
      expect(session.todos.byId(task.id)!.categoryId, category.id);
    },
  );
  test('older receipt cannot replace a newer committed projection', () async {
    final task = await todos.create(title: '初始');
    final older = session.snapshot;
    await commands.updateTodo(task.copyWith(title: '较新'));
    session.accept(older);
    expect(session.todos.byId(task.id)!.title, '较新');
  });
  test(
    'category confirmation cannot silently include a newly attached task',
    () async {
      final category = (await commands.run(
        (t, c) => c.createCategory(name: '待确认', colorValue: 0xff334455),
      )).value;
      await todos.create(title: '预览中的任务', categoryId: category.id);
      final preview = CategoryDeletePreview.capture(
        category.id,
        session.categories,
        session.todos,
      );
      await todos.create(title: '确认期间新加入', categoryId: category.id);
      await expectLater(
        commands.deleteCategory(
          category.id,
          policy: CategoryDeletionPolicy.deleteSubtree,
          preview: preview,
        ),
        throwsA(
          isA<WorkspaceFailure>().having(
            (e) => e.code,
            'code',
            WorkspaceFailureCode.versionConflict,
          ),
        ),
      );
      expect(session.todos.snapshot, hasLength(2));
      expect(session.categories.snapshot, hasLength(1));
    },
  );

  test('provider adapters maintain single subscriptions and refresh data tables across connections', () async {
    final previousWarning = driftRuntimeOptions.dontWarnAboutMultipleDatabases;
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    addTearDown(
      () =>
          driftRuntimeOptions.dontWarnAboutMultipleDatabases = previousWarning,
    );

    final container = ProviderContainer(
      overrides: [localDatabaseProvider.overrideWith((ref) async => db)],
    );
    await container.read(localDatabaseProvider.future);
    container.read(localWorkspaceSessionProvider.notifier).state = session;

    expect(container.read(todoListProvider), isEmpty);
    expect(session.todos.activeListenerCount, 1);
    expect(session.categories.activeListenerCount, 0);
    expect(container.read(categoryListProvider), isEmpty);
    expect(session.categories.activeListenerCount, 1);
    final tableStore = container.read(dataTableProvider.notifier);
    expect(tableStore.activeListenerCount, 1);

    final business = container.read(businessUiCommandsProvider);
    final table = await business.createTable(
      name: '物资台账',
      columns: [DataColumnDef(name: '名称', type: 'text', isRequired: true)],
    );
    final row = await business.addRow(table, {'名称': '初版'});
    await container.pump();
    await business.updateCell(
      container.read(dataTableProvider).tables.single,
      row,
      '名称',
      '修订版',
    );
    await container.pump();
    final removed = await business.deleteRow(
      container.read(dataTableProvider).rows.single,
    );
    await container.pump();
    expect(container.read(dataTableProvider).rows, isEmpty);
    await removed.undo();
    await container.pump();
    expect(container.read(dataTableProvider).rows.single.values['名称'], '修订版');

    final peerDb = AppDatabase.background(File('${dir.path}/db.sqlite'));
    final peerStore = SqliteWorkspaceCommandStore(peerDb);
    final peer = LocalWorkspaceSession(peerStore, await peerStore.load());
    try {
      await BusinessUiCommands(tableStore, session: peer).updateCell(
        container.read(dataTableProvider).tables.single,
        container.read(dataTableProvider).rows.single,
        '名称',
        '跨窗提交',
      );
      session.accept(await SqliteWorkspaceCommandStore(db).load());
      await container.pump();
      expect(
        container.read(dataTableProvider).rows.single.values['名称'],
        '跨窗提交',
      );
    } finally {
      await peer.dispose();
      peer.todos.dispose();
      peer.categories.dispose();
      await peerDb.close();
    }

    container.dispose();
    expect(session.todos.activeListenerCount, 0);
    expect(session.categories.activeListenerCount, 0);
    expect(tableStore.activeListenerCount, 0);
  });
}
