import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/app_preferences_provider.dart';
import 'package:towork/app/chat/chat_view_model.dart';
import 'package:towork/l10n/strings.dart';
import 'package:towork/app/local_chat_runtime.dart';
import 'package:towork/app/providers.dart';
import 'package:towork/app/update/restart_readiness.dart';
import 'package:towork/app/workspace_state.dart';
import 'package:towork/data/local/app_database.dart';
import 'package:towork/data/local/app_preferences_store.dart';
import 'package:towork/data/local/chat_persistence.dart';
import 'package:towork/domain/ai/model_gateway.dart';
import 'package:towork/domain/settings/model_settings_service.dart';
import 'package:towork/features/chat/view_models/chat_drafts.dart';
import 'package:towork/main.dart';

import '../../support/free/fake_model_gateway.dart';

class _Vault extends FakeKeyVault {
  Completer<void>? pending;

  @override
  Future<String?> read(String reference) async {
    await pending?.future;
    return super.read(reference);
  }
}

void main() {
  final field = find.byKey(const ValueKey('chat-text-input'));
  final keyboard = find.byKey(const ValueKey('switch-to-keyboard'));

  Future<ProviderContainer> open(
    WidgetTester tester, {
    double width = 390,
    LocalChatRuntime? runtime,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, 844);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          if (runtime != null)
            localChatRuntimeProvider.overrideWith((_) => runtime),
        ],
        child: const ToWorkApp(),
      ),
    );
    await tester.pumpAndSettle();
    return ProviderScope.containerOf(tester.element(find.byType(ToWorkApp)));
  }

  Future<void> write(WidgetTester tester, String text) async {
    if (keyboard.evaluate().isNotEmpty) {
      await tester.tap(keyboard);
      await tester.pumpAndSettle();
    }
    await tester.enterText(field, text);
    await tester.pump();
  }

  TextEditingController editor(WidgetTester tester) =>
      tester.widget<TextField>(field).controller!;

  testWidgets('新对话和已有会话各自恢复文字及选区，不带入未结束的输入法组合', (tester) async {
    final scope = await open(tester);
    final rooms = scope.read(sessionListProvider);
    Future<void> select(String? id) async {
      scope.read(currentSessionIdProvider.notifier).state = id;
      await tester.pumpAndSettle();
    }

    await write(tester, '新对话的草稿');
    await select(rooms.first.id);
    expect(find.text('新对话的草稿'), findsNothing);
    await write(tester, '周五的评审');
    const selection = TextSelection(baseOffset: 1, extentOffset: 3);
    editor(tester).value = const TextEditingValue(
      text: '周五的评审',
      selection: selection,
      composing: TextRange(start: 3, end: 5),
    );
    await select(rooms.last.id);
    await write(tester, '第二段的追问');
    await select(rooms.first.id);
    expect(editor(tester).text, '周五的评审');
    expect(editor(tester).selection, selection);
    expect(editor(tester).value.composing, TextRange.empty);
    await select(null);
    expect(editor(tester).text, '新对话的草稿');
    await select(rooms.last.id);
    expect(editor(tester).text, '第二段的追问');
  });

  testWidgets('隐藏的未发送文字阻止静默重启，删除原会话后解除', (tester) async {
    final scope = await open(tester);
    final guards = scope.read(updateRestartGuardsProvider);
    bool ready() => guards.every((guard) => guard());
    expect(ready(), isTrue);
    final room = scope.read(sessionListProvider).first;
    scope.read(currentSessionIdProvider.notifier).state = room.id;
    await tester.pumpAndSettle();
    await write(tester, '还没写完');
    scope.read(currentSessionIdProvider.notifier).state = null;
    await tester.pumpAndSettle();
    expect(ready(), isFalse);
    scope.read(sessionListProvider.notifier).deleteSession(room.id);
    await tester.pumpAndSettle();
    expect(ready(), isTrue);
  });

  testWidgets('另一窗口删除当前会话后回到原有的新对话草稿', (tester) async {
    final scope = await open(tester);
    final room = scope.read(sessionListProvider).first;
    await write(tester, '准备另起话题');
    scope.read(currentSessionIdProvider.notifier).state = room.id;
    await tester.pumpAndSettle();
    await write(tester, '跟随会话删除');
    scope.read(sessionListProvider.notifier).deleteSession(room.id);
    await tester.pumpAndSettle();
    expect(scope.read(currentSessionIdProvider), isNull);
    expect(editor(tester).text, '准备另起话题');
    editor(tester).clear();
    expect(scope.read(chatDraftsProvider).isEmpty(), isTrue);
  });

  testWidgets('延迟收到回执，只清除已写入的原草稿', (tester) async {
    final scope = await open(tester);
    final drafts = scope.read(chatDraftsProvider);
    final rooms = scope.read(sessionListProvider);
    final current = scope.read(currentSessionIdProvider.notifier);
    current.state = rooms.first.id;
    await tester.pumpAndSettle();
    await write(tester, '待发送');
    final draft = drafts.forSession(rooms.first.id);
    final result = Completer<bool>();
    final sent = draft.submit(() => result.future);
    current.state = rooms.last.id;
    await tester.pumpAndSettle();
    await write(tester, '后来编辑的草稿');
    result.complete(true);
    expect(await sent, isTrue);
    expect(editor(tester).text, '后来编辑的草稿');
    expect(draft.text, isEmpty);
    final other = drafts.forSession(rooms.last.id);
    final retyped = other.submit(() async => true);
    other.clear();
    other.text = '后来编辑的草稿';
    expect(await retyped, isTrue);
    expect(other.text, '后来编辑的草稿');
    expect(await other.submit(() async => false), isFalse);
    expect(other.text, '后来编辑的草稿');
  });

  testWidgets('等待密钥和数据库写入时保持键盘，首条提交后仅发送一次', (tester) async {
    final db = AppDatabase(NativeDatabase.memory());

    final vault = _Vault();
    final model = FakeKimiGateway();
    final settings = ModelSettingsService(db, vault, model);
    await settings.save(
      profile: ModelProfile(model: 'fixture', product: ProviderKind.kimiCode),
      expectedVersion: 0,
      newKey: 'synthetic-key',
    );
    await SqliteAppPreferencesStore(db).loadOrCreate();
    final runtime = LocalChatRuntime(
      db,
      settings,
      await ChatPersistence(db).load(),
      await db.readConfiguration(),
    );

    try {
      final scope = await open(tester, runtime: runtime);
      vault.pending = Completer<void>();
      await write(tester, '首条真实写入');
      await tester.testTextInput.receiveAction(TextInputAction.send);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(scope.read(chatViewModelProvider).isSavingInput, isTrue);
      expect(tester.testTextInput.isVisible, isTrue);
      await tester.testTextInput.receiveAction(TextInputAction.send);
      vault.pending!.complete();
      // Let Drift finish its transactions between frames of the fake clock.
      for (
        var i = 0;
        i < 50 && scope.read(chatViewModelProvider).isGenerating;
        i++
      ) {
        await tester.pump(const Duration(milliseconds: 20));
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      }
      await tester.pump(const Duration(milliseconds: 40));
      final state = scope.read(chatViewModelProvider);
      expect(state.isGenerating, isFalse);
      expect(state.error, isNull);
      expect(scope.read(currentSessionIdProvider), isNotNull);
      expect(editor(tester).text, isEmpty);
      expect(model.calls, 1);
      expect(tester.testTextInput.isVisible, isTrue);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 16));
      // Drift drops cached watchers on a zero-duration timer.
      final cleanup = runtime.dispose().then((_) => db.close());
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump(const Duration(milliseconds: 16));
      await cleanup;
    }
  });

  testWidgets('自动换用找不到候选时输入保留，键盘上方有说明，手选后只提交一次', (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    final model = FakeKimiGateway();
    final settings = ModelSettingsService(db, _Vault(), model);
    await settings.save(
      profile: ModelProfile(model: 'fixture', product: ProviderKind.kimiCode),
      expectedVersion: 0,
      newKey: 'test-fixture',
    );
    await SqliteAppPreferencesStore(db).loadOrCreate();
    final runtime = LocalChatRuntime(
      db,
      settings,
      await ChatPersistence(db).load(),
      await db.readConfiguration(),
    );
    final id = (await runtime.accounts.load()).activeId!;
    await runtime.accounts.setAutoRoute(id, false);
    try {
      final scope = await open(tester, runtime: runtime);
      final store = SqliteAppPreferencesStore(db);
      scope.read(activePreferencesStoreProvider.notifier).state = store;
      final preferences = scope.read(appPreferencesControllerProvider);
      await preferences.refresh();
      await preferences.save({'auto_route': true});
      const draft = '能否继续处理昨天那条记录';
      await write(tester, draft);
      tester.view.viewInsets = const FakeViewPadding(bottom: 315);
      await tester.pumpAndSettle();
      Future<void> submit() async {
        await tester.testTextInput.receiveAction(TextInputAction.send);
        await tester.pump();
        for (
          var i = 0;
          i < 50 && scope.read(chatViewModelProvider).isGenerating;
          i++
        ) {
          await tester.pump(const Duration(milliseconds: 20));
          await tester.runAsync(() => Future<void>.delayed(Duration.zero));
        }
        await tester.pump(const Duration(milliseconds: 350));
      }

      await submit();
      expect(model.calls, 0);
      expect(scope.read(currentSessionIdProvider), isNull);
      expect(editor(tester).text, draft);
      expect(tester.testTextInput.isVisible, isTrue);
      final toast = find.text(strings.noAutomaticModel);
      expect(toast, findsOneWidget);
      expect(tester.getBottomLeft(toast).dy, lessThan(844 - 315));
      await preferences.save({'auto_route': false});
      await submit();
      expect(model.calls, 1);
      expect(scope.read(chatViewModelProvider).error, isNull);
      expect(editor(tester).text, isEmpty);
      expect(runtime.projection.data.turns, hasLength(1));
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 16));
      final cleanup = runtime.dispose().then((_) => db.close());
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump(const Duration(milliseconds: 16));
      await cleanup;
    }
  });

  for (final width in [390.0, 1180.0]) {
    testWidgets('发送首条消息后继续在同一输入框追问，宽度 $width', (tester) async {
      final scope = await open(tester, width: width);
      await write(tester, '第一条消息');
      final focus = tester.widget<TextField>(field).focusNode!;
      expect(focus.hasFocus, isTrue);
      await tester.testTextInput.receiveAction(TextInputAction.send);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      final created = scope.read(currentSessionIdProvider);
      expect(created, isNotNull);
      expect(field, findsOneWidget);
      expect(editor(tester).text, isEmpty);
      expect(tester.widget<TextField>(field).focusNode!.hasFocus, isTrue);
      expect(tester.testTextInput.isVisible, isTrue);
      await write(tester, '我还有一个问题');
      scope.read(chatViewModelProvider.notifier).cancel();
      await tester.pumpAndSettle();
      scope.read(currentSessionIdProvider.notifier).state = null;
      await tester.pumpAndSettle();
      expect(keyboard, findsOneWidget);
      expect(find.text('我还有一个问题'), findsNothing);
      scope.read(currentSessionIdProvider.notifier).state = created;
      await tester.pumpAndSettle();
      expect(editor(tester).text, '我还有一个问题');
    });
  }
}
