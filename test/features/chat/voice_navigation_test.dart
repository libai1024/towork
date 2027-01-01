import 'dart:ui' show SemanticsAction;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/app_preferences_provider.dart';
import 'package:towork/app/navigation_requests.dart';
import 'package:towork/app/providers.dart';
import 'package:towork/app/routes.dart';
import 'package:towork/app/speech_provider.dart';
import 'package:towork/domain/speech/speech_input.dart';
import 'package:towork/features/chat/view_models/chat_drafts.dart';
import 'package:towork/app/workspace_state.dart';
import 'package:towork/domain/settings/app_preferences.dart';
import 'package:towork/main.dart';

import '../../support/free/fake_speech.dart';

void main() {
  late FakeSpeechInput speech;
  setUp(() => speech = FakeSpeechInput());
  tearDown(() => speech.bus.close());

  Future<ProviderContainer> mount(WidgetTester tester, Size size) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appPreferencesSnapshotProvider.overrideWith(
            (_) => const AppPreferences(language: 'zh'),
          ),
          initialInputModeProvider.overrideWithValue(ChatInputMode.voice),
          inputPreferenceStoreProvider.overrideWithValue(null),
          prefetchOfflineSpeechProvider.overrideWithValue(() {}),
          speechInputProvider.overrideWithValue(speech),
        ],
        child: const ToWorkApp(),
      ),
    );
    await tester.pumpAndSettle();
    return ProviderScope.containerOf(tester.element(find.byType(ToWorkApp)));
  }

  test('过期的录音回调不能覆盖新草稿或复活已删除的会话', () {
    final draft = ChatDraft();
    final old = draft.beginVoice();
    final current = draft.beginVoice();
    old('旧录音');
    expect(draft.recording.value, isTrue);
    expect(draft.text, isEmpty);
    draft.text = '后来输入';
    draft.clear();
    current('已经手动清空');
    expect(draft.recording.value, isFalse);
    expect(draft.text, isEmpty);
    final disposed = draft.beginVoice();
    draft.dispose();
    expect(() => disposed('已经删除'), returnsNormally);
  });

  final voice = find.byKey(const ValueKey('voice-input'));
  Future<void> dictate(WidgetTester tester) async {
    final node = tester.getSemantics(voice);
    node.owner!.performAction(node.id, SemanticsAction.tap);
    await tester.pumpAndSettle();
    expect(speech.starts, isNotEmpty);
    expect(find.byKey(const ValueKey('voice-live-panel')), findsOneWidget);
  }

  Future<List<bool>> trackBack(WidgetTester tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    final changes = <bool>[];
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'SystemNavigator.setFrameworkHandlesBack') {
        changes.add(call.arguments as bool);
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await mount(tester, const Size(390, 844));
    return changes;
  }

  for (final side in ['chat-header-menu', 'chat-header-glass']) {
    testWidgets('安卓系统返回只在侧栏可见时由 Flutter 接管 $side', (tester) async {
      final changes = await trackBack(tester);
      final trigger = side == 'chat-header-menu'
          ? find.byKey(ValueKey(side))
          : find.byTooltip('打开今日总览');
      expect(changes.lastOrNull, isNot(isTrue));
      await tester.tap(trigger);
      await tester.pumpAndSettle();
      expect(changes.lastOrNull, isTrue);
      expect(await tester.binding.handlePopRoute(), isTrue);
      await tester.pumpAndSettle();
      expect(changes.lastOrNull, isFalse);
      expect(trigger.hitTestable(), findsOneWidget);
      await tester.tap(trigger);
      await tester.pumpAndSettle();
      expect(changes.lastOrNull, isTrue);
      await tester.tapAt(Offset(side == 'chat-header-menu' ? 380 : 10, 300));
      await tester.pumpAndSettle();
      expect(changes.lastOrNull, isFalse);
      expect(trigger.hitTestable(), findsOneWidget);
    });
  }

  testWidgets('安卓返回分发随录音层切换，取消后没有残留的返回拦截', (tester) async {
    final changes = await trackBack(tester);
    await dictate(tester);
    expect(changes.lastOrNull, isTrue);
    await tester.tap(find.byKey(const ValueKey('voice-target-cancel')));
    await tester.pumpAndSettle();
    expect(changes.lastOrNull, isFalse);
    await dictate(tester);
    expect(changes.lastOrNull, isTrue);
    expect(await tester.binding.handlePopRoute(), isTrue);
    await tester.pumpAndSettle();
    expect(changes.lastOrNull, isFalse);
    expect(speech.cancels, speech.starts);
    expect(voice.hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('从侧栏进入待办之后 Android 返回仍由应用接管，直到回到首页', (tester) async {
    final changes = await trackBack(tester);
    await tester.tap(find.byTooltip('打开菜单'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('待办'));
    await tester.pumpAndSettle();
    expect(changes.lastOrNull, isTrue);
    expect(await tester.binding.handlePopRoute(), isTrue);
    await tester.pumpAndSettle();
    expect(changes.lastOrNull, isFalse);
    expect(voice.hitTestable(), findsOneWidget);
  });

  for (final phase in ['recording', 'finalizing', 'pending']) {
    testWidgets('系统返回优先取消录音，留在原会话 $phase', (tester) async {
      final scope = await mount(tester, const Size(390, 844));
      final id = scope.read(sessionListProvider).first.id;
      scope.read(currentSessionIdProvider.notifier).state = id;
      await tester.pumpAndSettle();
      await dictate(tester);
      final capture = speech.starts.single;
      speech.emit(capture, SpeechEventKind.partial, text: '准备取消');
      if (phase != 'recording') speech.emit(capture, SpeechEventKind.ended);
      if (phase == 'pending') {
        speech.emit(capture, SpeechEventKind.finalResult, text: '未发送的内容');
      }
      await tester.pump();
      expect(await tester.binding.handlePopRoute(), isTrue);
      await tester.pumpAndSettle();
      expect(speech.cancels, [capture]);
      speech.emit(capture, SpeechEventKind.finalResult, text: '取消后才收到');
      await tester.pump(const Duration(seconds: 3));
      expect(find.byKey(const ValueKey('voice-live-panel')), findsNothing);
      expect(voice.hitTestable(), findsOneWidget);
      expect(Navigator.of(tester.element(voice)).canPop(), isFalse);
      expect(scope.read(currentSessionIdProvider), id);
      expect(scope.read(chatDraftsProvider).forSession(id).text, isEmpty);
      expect(tester.takeException(), isNull);
    });
  }

  for (final phase in ['recording', 'finalizing', 'pending']) {
    testWidgets('切换会话只在原会话保留未发转写 $phase', (tester) async {
      final scope = await mount(tester, const Size(1170, 810));
      final sessions = scope.read(sessionListProvider);
      final current = scope.read(currentSessionIdProvider.notifier);
      final drafts = scope.read(chatDraftsProvider);
      current.state = sessions.first.id;
      await tester.pumpAndSettle();
      await dictate(tester);
      final id = speech.starts.single;
      speech.emit(id, SpeechEventKind.partial, text: '这段只属于原会话');
      if (phase != 'recording') speech.emit(id, SpeechEventKind.ended);
      if (phase == 'pending') {
        speech.emit(id, SpeechEventKind.finalResult, text: '转写完整');
      }
      await tester.pump();
      current.state = sessions.last.id;
      await tester.pumpAndSettle();
      expect(speech.cancels, [id]);
      expect(drafts.forSession(sessions.last.id).text, isEmpty);
      speech.emit(id, SpeechEventKind.finalResult, text: '迟到的结果');
      await tester.pump(const Duration(seconds: 4));
      current.state = sessions.first.id;
      await tester.pumpAndSettle();
      final expected = phase == 'pending' ? '转写完整' : '这段只属于原会话';
      expect(drafts.existing(sessions.first.id)?.text, expected);
      expect(find.text(expected), findsOneWidget);
      expect(find.text('迟到的结果'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('键盘只剩空白时一次切换即可录音，离开再回来仍有转写', (tester) async {
    final scope = await mount(tester, const Size(390, 844));
    final nav = scope.read(appNavigationRequestsProvider);
    await tester.tap(find.byKey(const ValueKey('switch-to-keyboard')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('chat-text-input')),
      ' \n　',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('switch-to-voice')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('switch-to-keyboard')), findsOneWidget);
    await dictate(tester);
    final id = speech.starts.single;
    speech.emit(id, SpeechEventKind.partial, text: '继续整理周报');
    await tester.pump();
    nav.go(AppRoutes.todos);
    await tester.pumpAndSettle();
    nav.go(AppRoutes.home);
    await tester.pumpAndSettle();
    expect(scope.read(chatDraftsProvider).forSession(null).text, '继续整理周报');
    expect(speech.cancels, [id]);
    expect(find.text('继续整理周报'), findsOneWidget);
  });

  test('语音开始时的空白可以替换，录音之后的手动编辑优先', () {
    final draft = ChatDraft()..text = ' \n　';
    addTearDown(draft.dispose);
    draft.beginVoice()('周会纪要');
    expect(draft.text, '周会纪要');
    draft.text = ' ';
    final release = draft.beginVoice();
    draft.text = '  ';
    release('迟到的转写');
    expect(draft.text, '  ');
  });

  testWidgets('另一窗口更新默认输入方式时不中断正在进行的录音', (tester) async {
    final scope = await mount(tester, const Size(390, 844));
    await dictate(tester);
    final id = speech.starts.single;
    speech.emit(id, SpeechEventKind.partial, text: '先继续听');
    await tester.pump();
    await scope
        .read(defaultInputModeProvider.notifier)
        .select(ChatInputMode.keyboard);
    await tester.pump();
    expect(speech.stops, isEmpty);
    expect(speech.cancels, isEmpty);
    expect(find.byKey(const ValueKey('voice-live-panel')), findsOneWidget);
    speech.emit(id, SpeechEventKind.partial, text: '先继续听下一句话');
    await tester.pump();
    expect(find.text('先继续听下一句话'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(speech.cancels, [id]);
  });

  testWidgets('另一窗口同步输入方式时已聚焦的键盘和光标保持原位', (tester) async {
    final scope = await mount(tester, const Size(390, 844));
    await tester.tap(find.byKey(const ValueKey('switch-to-keyboard')));
    await tester.pumpAndSettle();
    final field = find.byKey(const ValueKey('chat-text-input'));
    await tester.enterText(field, '保留输入');
    final editor = tester.widget<TextField>(field);
    editor.controller!.selection = const TextSelection.collapsed(offset: 2);
    final mode = scope.read(defaultInputModeProvider.notifier);
    await mode.select(ChatInputMode.keyboard);
    await tester.pumpAndSettle();
    await mode.select(ChatInputMode.voice);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(field).focusNode!.hasFocus, isTrue);
    expect(editor.controller!.text, '保留输入');
    expect(editor.controller!.selection.baseOffset, 2);
  });

  testWidgets('待办通知跳转后保留新对话的未发转写，返回不触发发送', (tester) async {
    final scope = await mount(tester, const Size(390, 844));
    final nav = scope.read(appNavigationRequestsProvider);
    await dictate(tester);
    final id = speech.starts.single;
    speech.emit(id, SpeechEventKind.finalResult, text: '回到对话再确认');
    await tester.pump();
    nav.go(AppRoutes.todos);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 3));
    nav.go(AppRoutes.home);
    await tester.pumpAndSettle();
    expect(scope.read(currentSessionIdProvider), isNull);
    expect(speech.cancels, [id]);
    expect(find.text('回到对话再确认'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('同一帧切走又回来不能继续发送之前的识别结果', (tester) async {
    final scope = await mount(tester, const Size(390, 844));
    await dictate(tester);
    final id = speech.starts.single;
    speech.emit(id, SpeechEventKind.finalResult, text: '这段需要我确认');
    final current = scope.read(currentSessionIdProvider.notifier);
    current.state = scope.read(sessionListProvider).first.id;
    current.state = null;
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 3));
    expect(current.state, isNull);
    expect(speech.cancels, [id]);
    expect(find.text('这段需要我确认'), findsOneWidget);
    expect(find.byKey(const ValueKey('chat-text-input')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('通知在倒计时最后一毫秒跳转也不会发送', (tester) async {
    final scope = await mount(tester, const Size(390, 844));
    await dictate(tester);
    final id = speech.starts.single;
    speech.emit(id, SpeechEventKind.finalResult, text: '仅留在原处');
    await tester.pump(const Duration(milliseconds: 1999));
    scope.read(appNavigationRequestsProvider).go(AppRoutes.todos);
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pumpAndSettle();
    expect(scope.read(currentSessionIdProvider), isNull);
    expect(scope.read(chatDraftsProvider).existing(null)?.text, '仅留在原处');
    expect(tester.takeException(), isNull);
  });

  for (final width in [844.0, 915.0]) {
    testWidgets('按住说话旋转到横屏后，首次触点不误取消，仍能主动选择编辑 $width', (tester) async {
      await mount(tester, Size(412, width));
      final gesture = await tester.startGesture(tester.getCenter(voice));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pumpAndSettle();
      final id = speech.starts.single;
      speech.emit(id, SpeechEventKind.partial, text: '旋转时记录');
      tester.view.physicalSize = Size(width, 412);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('voice-live-panel')), findsOneWidget);
      final cancel = find.byKey(const ValueKey('voice-target-cancel'));
      final revise = find.byKey(const ValueKey('voice-target-revise'));
      final resumed = width < 900
          ? tester.getCenter(cancel)
          : const Offset(457, 326);
      await gesture.moveTo(resumed);
      await tester.pump();
      await gesture.moveBy(const Offset(1, 0));
      await tester.pump();
      expect(find.text('松开取消'), findsNothing);
      expect(find.text('松开发送'), findsOneWidget);
      expect(speech.cancels, isEmpty);
      await gesture.moveTo(tester.getCenter(revise));
      await tester.pump();
      expect(find.text('松开编辑'), findsOneWidget);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(speech.stops, [id]);
      speech.emit(id, SpeechEventKind.finalResult, text: '旋转时记录的完整一句话');
      await tester.pumpAndSettle();
      expect(find.text('旋转时记录的完整一句话'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('主动取消不保留文字', (tester) async {
    final scope = await mount(tester, const Size(390, 844));
    await dictate(tester);
    speech.emit(speech.starts.single, SpeechEventKind.partial, text: '不要保留');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('voice-target-cancel')));
    await tester.pumpAndSettle();
    expect(scope.read(chatDraftsProvider).isEmpty(), isTrue);
    expect(find.text('不要保留'), findsNothing);
  });

  for (final size in [const Size(390, 844), const Size(1170, 810)]) {
    testWidgets(
      'recording hides background actions inside its viewport at $size',
      (tester) async {
        await mount(tester, size);
        final owner = tester.getSemantics(voice).owner!;
        String tree() => owner.rootSemanticsNode!.toStringDeep();
        expect(tree(), contains('搜索会话和待办'));
        await dictate(tester);
        expect(tree(), contains('取消语音输入'));
        expect(tree(), contains('编辑转写'));
        expect(tree(), isNot(contains('打开今日总览')));
        expect(tree(), isNot(contains('打开菜单')));
        await tester.tap(find.byKey(const ValueKey('voice-target-cancel')));
        await tester.pumpAndSettle();
        expect(tree(), contains('打开今日总览'));
      },
    );
  }
}
