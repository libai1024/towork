import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:towork/app/memory_persistence_provider.dart';
import 'package:towork/app/providers.dart';
import 'package:towork/app/routes.dart';
import 'package:towork/app/workspace_clock.dart';
import 'package:towork/app/workspace_state.dart';
import 'package:towork/core/todo/todo_detail_sheet.dart';
import 'package:towork/core/widgets/app_button.dart';
import 'package:towork/data/repositories/todo_repository.dart';
import 'package:towork/domain/models/models.dart';
import 'package:towork/domain/repositories/memory_persistence.dart';
import 'package:towork/features/memory/memory_page.dart';
import 'package:towork/features/memory/widgets/memory_list_row.dart';
import 'package:towork/l10n/strings.dart';
import 'package:towork/theme/app_theme.dart';

import '../../support/fake_memory_persistence.dart';

void main() {
  final fixedNow = DateTime(2026, 12, 29, 10, 30);

  Future<(ProviderContainer, GoRouter)> mountMemoryRouter(
    WidgetTester tester,
    FakeMemoryPersistence fake, {
    List<Todo> todos = const [],
    String locale = 'zh',
    double textScale = 1.0,
    Size surface = const Size(430, 900),
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = surface;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    final todoRepo = TodoRepository(initial: todos, clock: () => fixedNow);
    final container = ProviderContainer(
      overrides: [
        workspaceNowProvider.overrideWithValue(() => fixedNow),
        memoryPersistenceProvider.overrideWith((ref) async => fake),
        todoListProvider.overrideWith((ref) => todoRepo),
      ],
    );
    addTearDown(container.dispose);

    final router = GoRouter(
      initialLocation: AppRoutes.memory,
      routes: [
        GoRoute(
          path: AppRoutes.home,
          builder: (_, _) => const Scaffold(body: Text('HOME_ROUTE_REACHED')),
        ),
        GoRoute(path: AppRoutes.memory, builder: (_, _) => const MemoryPage()),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          theme: AppTheme.light,
          locale: Locale(locale),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: appLocalizationDelegates,
          routerConfig: router,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pumpAndSettle();
    return (container, router);
  }

  testWidgets(
    'pending AI candidates stay in inbox while confirmed memories show in library; covers message, todo, utterance and unavailable source paths',
    (tester) async {
      final fake = FakeMemoryPersistence(clock: () => fixedNow);
      await fake.remember(content: '已确认存量：周报每周五归档', kindId: 'fact');
      final chatCandidate = await fake.remember(
        content: '华北项目材料由王总双签验收',
        kindId: 'fact',
        source: MemoryPersistSource.ai,
        occurredAt: DateTime.utc(2026, 9, 15),
        entities: [
          MemoryEntityRef.named(type: 'person', label: '王总'),
          MemoryEntityRef.named(type: 'project', label: '华北项目'),
        ],
        sourceMessageId: 'msg_42',
        sourceSessionId: 'sess_arch',
      );
      fake.setSourceTarget(
        chatCandidate.memoryId,
        const MemorySourceTarget(
          kind: MemorySourceKind.chatMessage,
          available: true,
          sessionId: 'sess_arch',
          sessionTitle: '档案交接沟通',
          messageId: 'msg_42',
          utterance: '王总刚刚确认 9 月 15 日起华北项目材料走双签',
        ),
      );

      final todoCandidate = await fake.remember(
        content: '季度移交清单需要在月底前核对签章',
        kindId: 'event',
        source: MemoryPersistSource.ai,
        sourceTodoId: 'todo_src_1',
      );
      fake.setSourceTarget(
        todoCandidate.memoryId,
        const MemorySourceTarget(
          kind: MemorySourceKind.todo,
          available: true,
          todoId: 'todo_src_1',
          todoTitle: '核对季度档案移交清单',
        ),
      );

      final utteranceCandidate = await fake.remember(
        content: '差旅发票统一提交电子原件',
        kindId: 'preference',
        source: MemoryPersistSource.ai,
        sourceCaptureId: 'cap_7',
      );
      fake.setSourceTarget(
        utteranceCandidate.memoryId,
        MemorySourceTarget(
          kind: MemorySourceKind.utterance,
          available: true,
          captureId: 'cap_7',
          utterance: '快记原话：以后差旅发票都交电子原件，不贴纸质票了',
          recordedAt: fixedNow.toUtc(),
        ),
      );

      final brokenCandidate = await fake.remember(
        content: '临时讨论纪要：下周复盘排期',
        kindId: 'event',
        source: MemoryPersistSource.ai,
        sourceSessionId: 'sess_removed',
      );

      final seededTodo = Todo(
        id: 'todo_src_1',
        title: '核对季度档案移交清单',
        createdAt: fixedNow,
      );
      final (container, router) = await mountMemoryRouter(
        tester,
        fake,
        todos: [seededTodo],
      );

      // Library view ('all') shows only the 1 confirmed memory + inbox banner.
      expect(find.byType(MemoryListRow), findsOneWidget);
      expect(find.textContaining('已确认存量：周报每周五归档'), findsOneWidget);
      expect(find.text('华北项目材料由王总双签验收'), findsNothing);
      expect(
        find.byKey(const ValueKey('memory-open-inbox-banner')),
        findsOneWidget,
      );

      // Enter Inbox via banner.
      await tester.tap(find.byKey(const ValueKey('memory-open-inbox-banner')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('memory-inbox-list')), findsOneWidget);

      // Occurred date (explicit vs unknown) and associated entity chips render.
      await tester.scrollUntilVisible(
        find.text('华北项目材料由王总双签验收'),
        160,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text('人物 王总'), findsOneWidget);
      expect(find.text('项目 华北项目'), findsOneWidget);
      expect(find.textContaining('2026年9月15日'), findsOneWidget);
      expect(find.text('王总刚刚确认 9 月 15 日起华北项目材料走双签'), findsOneWidget);

      // Missing occurredAt renders as Unknown without fabricating a date.
      await tester.scrollUntilVisible(
        find.text('季度移交清单需要在月底前核对签章'),
        160,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.textContaining('发生时间 未知'), findsWidgets);

      // Source path 1: original Todo opens TodoDetailSheet.
      final todoSourceBtn = find.byKey(
        ValueKey('inbox_source_${todoCandidate.memoryId}'),
      );
      await tester.ensureVisible(todoSourceBtn);
      await tester.tap(todoSourceBtn);
      await tester.pumpAndSettle();
      expect(find.byType(TodoDetailSheet), findsOneWidget);
      expect(find.text('核对季度档案移交清单'), findsWidgets);
      Navigator.of(tester.element(find.byType(TodoDetailSheet))).pop();
      await tester.pumpAndSettle();

      // Source path 2: original Utterance opens read-only utterance sheet.
      final utteranceSourceBtn = find.byKey(
        ValueKey('inbox_source_${utteranceCandidate.memoryId}'),
      );
      await tester.scrollUntilVisible(
        utteranceSourceBtn,
        160,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.tap(utteranceSourceBtn);
      await tester.pumpAndSettle();
      expect(find.text('记录原话'), findsOneWidget);
      expect(find.text('快记原话：以后差旅发票都交电子原件，不贴纸质票了'), findsWidgets);
      Navigator.of(tester.element(find.text('记录原话'))).pop();
      await tester.pumpAndSettle();

      // Source path 3: invalidated source fails closed, refreshes UI, stays put.
      fake.setSourceTarget(
        brokenCandidate.memoryId,
        const MemorySourceTarget(
          kind: MemorySourceKind.chatMessage,
          available: false,
          sessionId: 'sess_removed',
        ),
      );
      final brokenSourceBtn = find.byKey(
        ValueKey('inbox_source_${brokenCandidate.memoryId}'),
      );
      await tester.scrollUntilVisible(
        brokenSourceBtn,
        160,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.tap(brokenSourceBtn);
      await tester.pumpAndSettle();
      expect(router.routeInformationProvider.value.uri.path, AppRoutes.memory);
      expect(find.text('原内容已不可用'), findsWidgets);
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();

      // Source path 4: original Chat Message selects ChatLocation and navigates home.
      final chatSourceBtn = find.byKey(
        ValueKey('inbox_source_${chatCandidate.memoryId}'),
      );
      await tester.scrollUntilVisible(
        chatSourceBtn,
        -160,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.tap(chatSourceBtn);
      await tester.pumpAndSettle();
      expect(router.routeInformationProvider.value.uri.path, AppRoutes.home);
      expect(find.text('HOME_ROUTE_REACHED'), findsOneWidget);
      expect(container.read(currentSessionIdProvider), 'sess_arch');
      expect(container.read(chatLocationProvider)?.messageId, 'msg_42');
    },
  );

  testWidgets(
    'batch confirm rejects entire batch when one selected candidate changed concurrently, shows diff, refreshes, and re-selection applies only to target',
    (tester) async {
      final fake = FakeMemoryPersistence(clock: () => fixedNow);
      final first = await fake.remember(
        content: '第一条候选：固定周一早会',
        kindId: 'preference',
        source: MemoryPersistSource.ai,
      );
      final second = await fake.remember(
        content: '第二条候选：周三下午复盘',
        kindId: 'event',
        source: MemoryPersistSource.ai,
      );

      await mountMemoryRouter(tester, fake);
      await tester.tap(find.byKey(const ValueKey('memory-open-inbox-banner')));
      await tester.pumpAndSettle();

      // Select both items at displayed version 1.
      await tester.tap(find.byKey(ValueKey('inbox_select_${first.memoryId}')));
      await tester.tap(find.byKey(ValueKey('inbox_select_${second.memoryId}')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('memory-inbox-batch-confirm')),
        findsOneWidget,
      );

      // Simulate concurrent edit on peer connection (version 1 -> 2) before submit.
      await fake.update(
        second.memoryId,
        content: '第二条候选：周四下午复盘',
        expectedVersion: 1,
      );

      await tester.tap(
        find.byKey(const ValueKey('memory-inbox-batch-confirm')),
      );
      await tester.pumpAndSettle();

      // Whole batch rejected: zero confirmed items!
      expect(
        await fake.list(reviewStatus: MemoryReviewStatus.confirmed),
        isEmpty,
      );
      expect(
        find.byKey(const ValueKey('memory-review-conflict-card')),
        findsOneWidget,
      );
      expect(find.textContaining('第二条候选：周三下午复盘'), findsOneWidget);
      expect(find.textContaining('第二条候选：周四下午复盘'), findsWidgets);
      // Stale selection cleared until user re-selects intentionally.
      expect(
        find.byKey(const ValueKey('memory-inbox-batch-confirm')),
        findsNothing,
      );

      // Re-select ONLY first candidate and confirm -> only first changes!
      await tester.tap(find.byKey(ValueKey('inbox_select_${first.memoryId}')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('memory-inbox-batch-confirm')),
      );
      await tester.pumpAndSettle();

      expect(
        (await fake.list(reviewStatus: MemoryReviewStatus.confirmed))
            .map((m) => m.id),
        [first.memoryId],
      );
      expect(
        (await fake.list(reviewStatus: MemoryReviewStatus.pending))
            .map((m) => m.id),
        [second.memoryId],
      );

      // Pause memory: confirm is disabled in inbox, while discard still works.
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('免记忆模式，当前关闭'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('开启'));
      await tester.pumpAndSettle();

      final confirmBtn = tester.widget<AppButton>(
        find.byKey(ValueKey('inbox_confirm_${second.memoryId}')),
      );
      expect(confirmBtn.enabled, isFalse);

      await tester.tap(
        find.byKey(ValueKey('inbox_discard_${second.memoryId}')),
      );
      await tester.pumpAndSettle();
      expect(find.text('丢弃 1 条待确认记忆？'), findsOneWidget);
      expect(find.textContaining('无法恢复'), findsOneWidget);
      expect(await fake.list(), hasLength(2));
      await tester.tap(find.text('丢弃 1 条'));
      await tester.pumpAndSettle();
      expect(await fake.list(), hasLength(1));
      expect(find.text('暂无待确认记忆'), findsOneWidget);
    },
  );

  testWidgets('discard keeps both candidates until explicit confirmation', (
    tester,
  ) async {
    final fake = FakeMemoryPersistence(clock: () => fixedNow);
    final ids = <String>[];
    for (final title in ['会议偏好', '归档流程']) {
      final result = await fake.remember(
        content: title,
        kindId: 'fact',
        source: MemoryPersistSource.ai,
      );
      ids.add(result.memoryId);
    }
    await mountMemoryRouter(tester, fake);
    await tester.tap(find.byKey(const ValueKey('memory-open-inbox-banner')));
    await tester.pumpAndSettle();
    for (final id in ids) {
      await tester.tap(find.byKey(ValueKey('inbox_select_$id')));
      await tester.pumpAndSettle();
    }
    final discard = find.byKey(const ValueKey('memory-inbox-batch-discard'));
    await tester.tap(discard);
    await tester.pumpAndSettle();
    expect(find.text('丢弃 2 条待确认记忆？'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(Dialog),
        matching: find.bySemanticsLabel('丢弃 2 条'),
      ),
      findsOneWidget,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(await fake.list(), hasLength(2));
    await tester.tap(discard);
    await tester.pumpAndSettle();
    final submit = find.descendant(
      of: find.byType(Dialog),
      matching: find.text('丢弃 2 条'),
    );
    final buttonContext = tester.element(submit);
    Focus.of(buttonContext).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(await fake.list(), isEmpty);
  });

  for (final lang in ['zh', 'en', 'ja']) {
    testWidgets(
      'inbox layout fits 320px narrow screen at 2x text scale in $lang without overflow',
      (tester) async {
        final fake = FakeMemoryPersistence(clock: () => fixedNow);
        await fake.remember(
          content:
              'Long candidate memory statement for mobile accessibility check',
          kindId: 'preference',
          source: MemoryPersistSource.ai,
          entities: [
            MemoryEntityRef.named(type: 'project', label: 'North Grid Phase 2'),
          ],
          sourceSessionId: 'sess_1',
        );
        await mountMemoryRouter(
          tester,
          fake,
          locale: lang,
          textScale: 2.0,
          surface: const Size(320, 680),
        );
        await tester.tap(
          find.byKey(const ValueKey('memory-open-inbox-banner')),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  }
}
