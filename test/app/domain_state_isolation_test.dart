import 'dart:io';
import 'dart:ui' show Color;

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/business_ui_commands.dart';
import 'package:towork/app/local_database_provider.dart';
import 'package:towork/app/local_workspace_session.dart';
import 'package:towork/app/providers.dart';
import 'package:towork/app/todo/async_todo_commands.dart';
import 'package:towork/app/workspace_ui_commands.dart';
import 'package:towork/core/categories/category_catalog.dart';
import 'package:towork/data/local/app_database.dart';
import 'package:towork/data/local/report_snapshot_builder.dart';
import 'package:towork/data/local/report_store.dart';
import 'package:towork/data/local/workspace_command_store.dart';
import 'package:towork/data/seeds/quota_seed.dart';
import 'package:towork/domain/models/models.dart';
import 'package:towork/domain/reports/report_documents.dart';
import 'package:towork/domain/repositories/list_store.dart';
import 'package:towork/features/data_tables/application/data_table_library.dart';
import 'package:towork/theme/app_colors.dart';

class _SpyTodoStore extends TodoReadStore {
  _SpyTodoStore([super.initial = const []]);

  int subscribeCalls = 0;
  int unsubscribeCalls = 0;
  int disposeCalls = 0;

  void publish(List<Todo> next) => state = next;

  @override
  RemoveStoreListener addListener(
    StoreListener<List<Todo>> listener, {
    bool fireImmediately = true,
  }) {
    subscribeCalls++;
    final remove = super.addListener(
      listener,
      fireImmediately: fireImmediately,
    );
    var removed = false;
    return () {
      if (!removed) {
        removed = true;
        unsubscribeCalls++;
      }
      remove();
    };
  }

  @override
  void dispose() {
    disposeCalls++;
    super.dispose();
  }
}

class _SpyQuotaStore extends QuotaStore {
  _SpyQuotaStore() : super(seedQuotaState(QuotaDemo.empty));

  QuotaDemo _demo = QuotaDemo.empty;
  int subscribeCalls = 0;
  int unsubscribeCalls = 0;
  int disposeCalls = 0;

  @override
  QuotaDemo get demo => _demo;

  @override
  void applyDemo(QuotaDemo demo) {
    _demo = demo;
    state = seedQuotaState(demo);
  }

  @override
  void dismissLimitEvent() {
    if (state.limitEvent == null) return;
    state = QuotaState(
      bars: state.bars,
      limitEvent: state.limitEvent,
      limitEventDismissed: true,
    );
  }

  @override
  RemoveStoreListener addListener(
    StoreListener<QuotaState> listener, {
    bool fireImmediately = true,
  }) {
    subscribeCalls++;
    final remove = super.addListener(
      listener,
      fireImmediately: fireImmediately,
    );
    var removed = false;
    return () {
      if (!removed) {
        removed = true;
        unsubscribeCalls++;
      }
      remove();
    };
  }

  @override
  void dispose() {
    disposeCalls++;
    super.dispose();
  }
}

void main() {
  final fixedNow = DateTime.utc(2026, 11, 10, 9);

  test('ListStore and QuotaStore providers keep exactly one active subscription across init, updates, swaps and disposal', () {
    final generation = StateProvider<int>((ref) => 0);
    final createdTodos = <_SpyTodoStore>[];
    final createdQuotas = <_SpyQuotaStore>[];

    final container = ProviderContainer(
      overrides: [
        todoListProvider.overrideWith((ref) {
          final step = ref.watch(generation);
          final store = _SpyTodoStore([
            Todo(id: 'seed-$step', title: '初始 $step', createdAt: fixedNow),
          ]);
          createdTodos.add(store);
          return store;
        }),
        quotaDetailProvider.overrideWith((ref) {
          ref.watch(generation);
          final store = _SpyQuotaStore();
          createdQuotas.add(store);
          return store;
        }),
      ],
    );

    final todoEvents = <List<String>>[];
    final quotaEvents = <bool>[];
    final todoSub = container.listen(
      todoListProvider,
      (_, next) => todoEvents.add([for (final item in next) item.id]),
      fireImmediately: true,
    );
    final quotaSub = container.listen(
      quotaDetailProvider,
      (_, next) => quotaEvents.add(next.showLimitBanner),
      fireImmediately: true,
    );

    final firstTodos =
        container.read(todoListProvider.notifier) as _SpyTodoStore;
    final firstQuota =
        container.read(quotaDetailProvider.notifier) as _SpyQuotaStore;
    expect(firstTodos.activeListenerCount, 1);
    expect(firstTodos.subscribeCalls, 1);
    expect(firstQuota.activeListenerCount, 1);
    expect(firstQuota.subscribeCalls, 1);
    expect(todoEvents.single, ['seed-0']);
    expect(quotaEvents.single, isFalse);

    firstTodos.publish([
      Todo(id: 'u1', title: '更新一', createdAt: fixedNow),
      Todo(id: 'u2', title: '更新二', createdAt: fixedNow),
    ]);
    firstQuota.applyDemo(QuotaDemo.limited);
    firstQuota.dismissLimitEvent();
    expect(firstTodos.activeListenerCount, 1);
    expect(firstTodos.subscribeCalls, 1);
    expect(firstQuota.activeListenerCount, 1);
    expect(firstQuota.subscribeCalls, 1);
    expect(container.read(todoListProvider).map((t) => t.id), ['u1', 'u2']);
    expect(quotaEvents, [false, true, false]);

    // Dependency change swaps stores cleanly without leaking old listeners.
    container.read(generation.notifier).state = 1;
    expect(container.read(todoListProvider).single.id, 'seed-1');
    final secondTodos =
        container.read(todoListProvider.notifier) as _SpyTodoStore;
    final secondQuota =
        container.read(quotaDetailProvider.notifier) as _SpyQuotaStore;
    expect(firstTodos.activeListenerCount, 0);
    expect(firstTodos.unsubscribeCalls, 1);
    expect(firstTodos.disposeCalls, 1);
    expect(firstTodos.mounted, isFalse);
    expect(firstQuota.activeListenerCount, 0);
    expect(firstQuota.unsubscribeCalls, 1);
    expect(firstQuota.disposeCalls, 1);
    expect(secondTodos.activeListenerCount, 1);
    expect(secondQuota.activeListenerCount, 1);

    todoSub.close();
    quotaSub.close();
    container.dispose();
    expect(secondTodos.activeListenerCount, 0);
    expect(secondTodos.unsubscribeCalls, 1);
    expect(secondTodos.disposeCalls, 1);
    expect(secondTodos.mounted, isFalse);
    expect(secondQuota.activeListenerCount, 0);
    expect(secondQuota.unsubscribeCalls, 1);
    expect(secondQuota.disposeCalls, 1);
    expect(secondQuota.mounted, isFalse);
  });

  test('legacy ARGB colors round-trip identically across workspace SQLite, report snapshots and UI Color presentation', () async {
    final dir = await Directory.systemTemp.createTemp('towork-argb-roundtrip');
    final dbFile = File('${dir.path}/workspace.sqlite');
    var db = AppDatabase.background(dbFile);
    try {
      final store = SqliteWorkspaceCommandStore(db, clock: () => fixedNow);
      var session = LocalWorkspaceSession(store, await store.load());
      final commands = WorkspaceUiCommands(
        session.todos,
        session.categories,
        session: session,
      );
      final todos = AsyncTodoCommands(commands, () => fixedNow);

      final paletteSwatch = categoryPaletteOf(AppColors.light)[6].color;
      const legacyCustomArgb = 0xCC4A6B76;
      final presetCat = (await commands.run(
        (_, c) => c.createWithColor(name: '档案馆', color: paletteSwatch),
      )).value;
      final customCat = (await commands.run(
        (_, c) => c.createCategory(name: '专项台账', colorValue: legacyCustomArgb),
      )).value;

      await todos.create(
        title: '核对旧档',
        categoryId: customCat.id,
        dueAt: fixedNow.add(const Duration(hours: 4)),
      );

      final builtMetrics = ReportSnapshotBuilder.build(
        snapshot: session.snapshot,
        nickname: '测试员',
        startAt: DateTime.utc(2026, 11, 1).microsecondsSinceEpoch,
        endAt: DateTime.utc(2026, 12, 1).microsecondsSinceEpoch,
        previousStartAt: DateTime.utc(2026, 10, 1).microsecondsSinceEpoch,
        categoryIds: [presetCat.id, customCat.id],
      );
      final reportDoc = ReportDocument(
        id: 'report_2026_11',
        kind: ReportPeriodKind.monthly,
        startAt: DateTime.utc(2026, 11, 1).microsecondsSinceEpoch,
        endAt: DateTime.utc(2026, 12, 1).microsecondsSinceEpoch,
        timezone: 'UTC',
        metrics: builtMetrics,
        status: ReportDocumentStatus.snapshotReady,
        snapshotId: '',
        createdAt: fixedNow.microsecondsSinceEpoch,
        updatedAt: fixedNow.microsecondsSinceEpoch,
      );
      await SqliteReportStore(db).create(reportDoc);

      await session.dispose();
      session.todos.dispose();
      session.categories.dispose();
      await db.close();

      // Reopen database and verify exact ARGB values and UI Color mapping.
      db = AppDatabase.background(dbFile);
      final reopenedStore = SqliteWorkspaceCommandStore(
        db,
        clock: () => fixedNow,
      );
      session = LocalWorkspaceSession(
        reopenedStore,
        await reopenedStore.load(),
      );
      final reopenedPreset = session.categories.byId(presetCat.id)!;
      final reopenedCustom = session.categories.byId(customCat.id)!;
      expect(reopenedPreset.colorValue, paletteSwatch.toARGB32());
      expect(reopenedPreset.color, Color(paletteSwatch.toARGB32()));
      expect(reopenedCustom.colorValue, legacyCustomArgb);
      expect(reopenedCustom.color, const Color(legacyCustomArgb));
      expect(reopenedCustom.color.toARGB32(), legacyCustomArgb);

      final reopenedReport = (await SqliteReportStore(db)
          .read('report_2026_11'))!;
      final metricById = {
        for (final m in reopenedReport.metrics.byCategory) m.id: m,
      };
      expect(metricById[presetCat.id]!.colorValue, reopenedPreset.colorValue);
      expect(metricById[customCat.id]!.colorValue, legacyCustomArgb);

      final ref = ReportCategoryRef(
        id: reopenedCustom.id,
        name: reopenedCustom.name,
        colorValue: reopenedCustom.colorValue,
      );
      expect(ref.colorValue, legacyCustomArgb);
      expect(ref.color, reopenedCustom.color);

      await session.dispose();
      session.todos.dispose();
      session.categories.dispose();
    } finally {
      await db.close();
      await dir.delete(recursive: true);
    }
  });

  test('DataTableStore Notifier composition supports row edit, undo, library filter Notifier and cross-window refresh', () async {
    final previousWarning = driftRuntimeOptions.dontWarnAboutMultipleDatabases;
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    addTearDown(
      () =>
          driftRuntimeOptions.dontWarnAboutMultipleDatabases = previousWarning,
    );

    final dir = await Directory.systemTemp.createTemp('towork-table-notifier');
    final dbFile = File('${dir.path}/workspace.sqlite');
    final mainDb = AppDatabase.background(dbFile);
    final peerDb = AppDatabase.background(dbFile);
    try {
      final mainStore = SqliteWorkspaceCommandStore(mainDb);
      final mainSession = LocalWorkspaceSession(
        mainStore,
        await mainStore.load(),
      );
      final peerStore = SqliteWorkspaceCommandStore(peerDb);
      final peerSession = LocalWorkspaceSession(
        peerStore,
        await peerStore.load(),
      );

      final container = ProviderContainer(
        overrides: [localDatabaseProvider.overrideWith((ref) async => mainDb)],
      );
      await container.read(localDatabaseProvider.future);
      container.read(localWorkspaceSessionProvider.notifier).state =
          mainSession;

      final projection = container.read(dataTableProvider.notifier);
      expect(projection.activeListenerCount, 1);

      final mainCommands = container.read(businessUiCommandsProvider);
      final type = await mainCommands.createType('财务');
      final table = await mainCommands.createTable(
        name: '报销明细',
        typeId: type.id,
        columns: [
          DataColumnDef(name: '项目', type: 'text', isRequired: true),
          DataColumnDef(name: '金额', type: 'money'),
        ],
      );

      await container.pump();
      // Verify DataTableLibraryController Notifier filtering.
      container
          .read(dataTableLibraryFilterProvider.notifier)
          .selectType(type.id);
      container.read(dataTableLibraryFilterProvider.notifier).search('报销');
      expect(
        container.read(dataTableLibraryProvider).tables.single.table.id,
        table.id,
      );

      // Row creation, cell edit, delete and undo.
      final createdRow = await mainCommands.addRow(table, {
        '项目': '差旅票据',
        '金额': '120',
      });
      await container.pump();
      expect(
        container.read(dataTableProvider).rows.single.values['金额'],
        '120.00',
      );
      await mainCommands.updateCell(
        container.read(dataTableProvider).tables.single,
        container.read(dataTableProvider).rows.single,
        '金额',
        '180',
      );
      await container.pump();
      expect(
        container.read(dataTableProvider).rows.single.values['金额'],
        '180.00',
      );

      final deletion = await mainCommands.deleteRow(
        container.read(dataTableProvider).rows.single,
      );
      await container.pump();
      expect(container.read(dataTableProvider).rows, isEmpty);
      await deletion.undo();
      await container.pump();
      expect(container.read(dataTableProvider).rows.single.id, createdRow.id);
      expect(
        container.read(dataTableProvider).rows.single.values['金额'],
        '180.00',
      );

      // Cross-window write from peer connection refreshes main window projection.
      peerSession.accept(await peerStore.load());
      final peerCommands = BusinessUiCommands(projection, session: peerSession);
      final peerTable = container.read(dataTableProvider).tables.single;
      final peerRow = container.read(dataTableProvider).rows.single;
      await peerCommands.updateCell(peerTable, peerRow, '金额', '260');

      mainSession.accept(await mainStore.load());
      await container.pump();
      expect(
        container.read(dataTableProvider).rows.single.values['金额'],
        '260.00',
      );
      expect(projection.activeListenerCount, 1);

      // Invalidation detaches and disposes the old projection before re-subscribing.
      container.invalidate(dataTableProvider);
      final rebuiltProjection = container.read(dataTableProvider.notifier);
      expect(identical(rebuiltProjection, projection), isFalse);
      expect(projection.activeListenerCount, 0);
      expect(projection.mounted, isFalse);
      expect(rebuiltProjection.activeListenerCount, 1);

      container.dispose();
      expect(rebuiltProjection.activeListenerCount, 0);
      expect(rebuiltProjection.mounted, isFalse);

      await peerSession.dispose();
      peerSession.todos.dispose();
      peerSession.categories.dispose();
      await mainSession.dispose();
      mainSession.todos.dispose();
      mainSession.categories.dispose();
    } finally {
      await peerDb.close();
      await mainDb.close();
      await dir.delete(recursive: true);
    }
  });
}
