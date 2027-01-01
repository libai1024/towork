import 'dart:async';
import 'dart:ui' show SemanticsAction, ImageByteFormat;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/appearance_skin_provider.dart';
import 'package:towork/app/assist_provider.dart';
import 'package:towork/app/dependencies.dart';
import 'package:towork/app/providers.dart'
    show themeModeProvider, sessionListProvider, todoListProvider;
import 'package:towork/domain/chat/record_target.dart';
import 'package:towork/core/widgets/felt_face.dart';
import 'package:towork/core/widgets/plush_edge.dart';
import 'package:towork/domain/settings/appearance_skin.dart';
import 'package:towork/features/chat/widgets/winter_recording.dart';
import 'package:towork/features/chat/widgets/summer_recording.dart';
import 'package:towork/theme/summer_surf_palette.dart';
import 'package:towork/features/chat/widgets/voice_input_surface.dart';
import 'package:towork/theme/winter_home_palette.dart';
import 'package:towork/app/navigation_requests.dart';
import 'package:towork/app/routes.dart';
import 'package:towork/app/speech_provider.dart';
import 'package:towork/app/workspace_state.dart';
import 'package:towork/core/widgets/app_toast.dart';
import 'package:towork/core/todo/todo_detail_sheet.dart';
import 'package:towork/domain/assist/quick_assist.dart';
import 'package:towork/domain/speech/speech_input.dart';
import 'package:towork/app/chat/chat_view_model.dart';
import 'package:towork/features/chat/widgets/chat_thread.dart';
import 'package:towork/features/chat/widgets/chat_voice_feedback.dart';
import 'package:towork/shell/quick_assist_panel.dart';
import 'package:towork/shell/quick_assist_app.dart';

import 'support/free/fake_speech.dart';

class _Host implements AssistHost {
  _Host([this.initial = const AssistLaunch()]);

  final AssistLaunch initial;
  Completer<AssistLaunch>? pending;
  final again = StreamController<AssistLaunch>.broadcast(sync: true);
  final events = <String>[];
  AssistHandoff? handoff;
  bool? keptPanel;
  String? notice;

  @override
  Future<AssistLaunch> launch() async => pending?.future ?? initial;

  @override
  Stream<AssistLaunch> get relaunches => again.stream;

  @override
  Future<void> close() async => events.add('close');

  @override
  Future<void> hide(String notice) async {
    this.notice = notice;
    events.add('hide');
  }

  @override
  Future<void> openApp(AssistHandoff handoff, {bool keepPanel = false}) async {
    this.handoff = handoff;
    keptPanel = keepPanel;
    events.add('open');
  }
}

class _SavingChat extends ChatViewModel {
  _SavingChat(Ref ref, this.gate)
    : super(
        chats: ref.read(sessionListProvider.notifier),
        todos: ref.read(todoListProvider.notifier),
        gateway: ref.read(chatGatewayProvider),
        currentSession: () => ref.read(currentSessionIdProvider),
        selectSession: (id) =>
            ref.read(currentSessionIdProvider.notifier).state = id,
      );

  final Completer<bool> gate;

  @override
  Future<bool> sendPersisted(
    String input, {
    required String model,
    bool agentEnabled = true,
    String? inputId,
    String? attachmentId,
    String? replyToInputId,
    RecordTarget? recordTarget,
    int? replacePendingRevision,
    bool fromVoice = false,
    bool separateSession = false,
  }) async {
    state = const ChatGenerationState(isGenerating: true, isSavingInput: true);
    final accepted = await gate.future;
    state = const ChatGenerationState();
    return accepted && send(input, model: model, agentEnabled: agentEnabled);
  }
}

void main() {
  late FakeSpeechInput speech;
  setUp(() => speech = FakeSpeechInput());
  tearDown(() async {
    AppToast.dismiss();
    await speech.bus.close();
  });

  const frame = ValueKey('quick-assist-test-frame');
  const card = ValueKey('quick-assist-card');
  const handle = ValueKey('quick-assist-handle');
  const input = ValueKey('chat-text-input');
  final greeting = find.byKey(const ValueKey('quick-assist-greeting'));
  Finder suggestion(String label) =>
      find.byKey(ValueKey('quick-assist-suggestion-$label'));

  Future<ProviderContainer> mount(
    WidgetTester tester,
    _Host host, {
    ChatInputMode mode = ChatInputMode.keyboard,
    AppearanceSkin? skin,
    ThemeMode? themeMode,
    Completer<bool>? saving,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    addTearDown(host.again.close);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          if (saving != null)
            chatViewModelProvider.overrideWith(
              (ref) => _SavingChat(ref, saving),
            ),
          if (skin != null)
            currentAppearanceSkinProvider.overrideWithValue(skin),
          if (themeMode != null)
            themeModeProvider.overrideWith((ref) => themeMode),
          assistHostProvider.overrideWithValue(host),
          speechInputProvider.overrideWithValue(speech),
          initialInputModeProvider.overrideWithValue(mode),
        ],
        child: const RepaintBoundary(key: frame, child: QuickAssistApp()),
      ),
    );
    await tester.pumpAndSettle();
    return ProviderScope.containerOf(
      tester.element(find.byType(QuickAssistPanel)),
    );
  }

  String text(WidgetTester tester) =>
      tester.widget<TextField>(find.byKey(input)).controller!.text;

  /// 把时间往前推到这次回复收完。回复由计时器驱动，不会自己排帧。
  Future<void> finish(WidgetTester tester) async {
    final container = ProviderScope.containerOf(
      tester.element(find.byType(QuickAssistPanel)),
    );
    bool generating() => container.read(chatViewModelProvider).isGenerating;
    for (var i = 0; i < 300 && generating(); i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(generating(), isFalse);
    await tester.pumpAndSettle();
  }

  /// 点一下并等离场动画播完。
  Future<void> leave(WidgetTester tester, Key key) async {
    await tester.tap(find.byKey(key));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  testWidgets('半屏展开：卡片贴底、占窗口一半多一点，空白页给出问候和建议', (tester) async {
    final host = _Host();
    await mount(tester, host);
    final rect = tester.getRect(find.byKey(card));
    expect(rect.left, 8);
    expect(rect.right, 382);
    expect(rect.bottom, 836);
    expect(rect.height, closeTo(844 * .56, .5));
    expect(greeting, findsOneWidget);
    expect(suggestion('今天还有什么要做'), findsOneWidget);
    expect(suggestion('记一条待办'), findsOneWidget);
    expect(find.byType(ChatThread), findsNothing);
    expect(host.events, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('快问首次滑入和重新唤起后，提示留在输入栏上方', (tester) async {
    final host = _Host();
    await mount(tester, host);
    for (final relaunch in [false, true]) {
      if (relaunch) {
        host.again.add(const AssistLaunch());
        await tester.pumpAndSettle();
      }
      final editor = find.byKey(const ValueKey('chat-composer'));
      AppToast.show(tester.element(editor), message: '已复制');
      await tester.pumpAndSettle();
      final toast = find.byKey(const ValueKey('toast-surface'));
      final gap = tester.getTopLeft(editor).dy - tester.getBottomLeft(toast).dy;
      expect(gap, inInclusiveRange(10, 38), reason: 'relaunch=$relaunch');
      AppToast.dismiss();
      await tester.pump();
    }
  });

  testWidgets('键盘弹出时卡片整体上移，不被遮挡', (tester) async {
    await mount(tester, _Host());
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pumpAndSettle();
    final rect = tester.getRect(find.byKey(card));
    expect(rect.bottom, 844 - 300 - 8);
    expect(rect.top, greaterThanOrEqualTo(8));
    expect(tester.takeException(), isNull);
  });

  testWidgets('横屏键盘只留出一行空间时仍可编辑和发送多行草稿', (tester) async {
    final host = _Host();
    await mount(tester, host);
    tester.view.physicalSize = const Size(844, 390);
    tester.view.viewInsets = const FakeViewPadding(bottom: 270);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    const draft = '准备评审\n第一项\n第二项\n第三项\n第四项';
    await tester.enterText(find.byKey(input), draft);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final send = find.byTooltip('发送消息');
    expect(send.hitTestable(), findsOneWidget);
    expect(tester.getRect(send).bottom, lessThanOrEqualTo(120));
    expect(find.byKey(input).hitTestable(), findsOneWidget);
    tester.view.viewInsets = FakeViewPadding.zero;
    await tester.pumpAndSettle();
    expect(text(tester), draft);
    expect(
      find.byKey(const ValueKey('quick-assist-close')).hitTestable(),
      findsOneWidget,
    );
    await tester.tap(send);
    await tester.pump();
    expect(find.text(draft), findsOneWidget);
    await finish(tester);
  });

  testWidgets('窄屏和大字号下录音入口不挤掉键盘按钮', (tester) async {
    await mount(tester, _Host(), mode: ChatInputMode.voice);
    tester.view.physicalSize = const Size(280, 628);
    tester.platformDispatcher.textScaleFactorTestValue = 2.5;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(
      find.byKey(const ValueKey('voice-input')).hitTestable(),
      findsOneWidget,
    );
    final keyboard = find.byKey(const ValueKey('switch-to-keyboard'));
    expect(keyboard.hitTestable(), findsOneWidget);
    await tester.tap(keyboard);
    await tester.pumpAndSettle();
    expect(find.byKey(input), findsOneWidget);
  });

  testWidgets('上拖展开，下拖收回半屏，半屏再下拖关闭', (tester) async {
    final host = _Host();
    await mount(tester, host);
    final half = tester.getRect(find.byKey(card)).height;
    final expand = find.bySemanticsLabel('展开快问面板');
    expect(expand.hitTestable(), findsOneWidget);
    expect(tester.getSize(expand).height, greaterThanOrEqualTo(48));
    await tester.tap(expand);
    await tester.pumpAndSettle();
    expect(tester.getRect(find.byKey(card)).height, greaterThan(half));
    final collapse = find.bySemanticsLabel('收起快问面板');
    expect(collapse.hitTestable(), findsOneWidget);
    await tester.tap(collapse);
    await tester.pumpAndSettle();
    expect(tester.getRect(find.byKey(card)).height, half);

    await tester.drag(find.byKey(handle), const Offset(0, -140));
    await tester.pumpAndSettle();
    expect(tester.getRect(find.byKey(card)).height, 844 - 8 - 8);

    await tester.drag(find.byKey(handle), const Offset(0, 140));
    await tester.pumpAndSettle();
    expect(tester.getRect(find.byKey(card)).height, half);
    expect(host.events, isEmpty);

    await tester.drag(find.byKey(handle), const Offset(0, 140));
    await tester.pumpAndSettle();
    expect(host.events, ['close']);
  });

  testWidgets('点卡片以外、按返回键、点关闭按钮都会关闭', (tester) async {
    var host = _Host();
    await mount(tester, host);
    await tester.tapAt(const Offset(195, 120));
    await tester.pumpAndSettle();
    expect(host.events, ['close']);

    // 每次都是一个全新的面板，和真实的窗口一样。
    await tester.pumpWidget(const SizedBox());
    host = _Host();
    await mount(tester, host);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(host.events, ['close']);

    await tester.pumpWidget(const SizedBox());
    host = _Host();
    await mount(tester, host);
    await tester.tap(find.byKey(const ValueKey('quick-assist-close')));
    await tester.pumpAndSettle();
    expect(host.events, ['close']);
    // 卡片已经滑走，再点空白处不会重复收尾。
    await tester.tapAt(const Offset(195, 120));
    await tester.pumpAndSettle();
    expect(host.events, ['close']);
  });

  testWidgets('建议项直接发出一句话并进入对话', (tester) async {
    final host = _Host();
    final container = await mount(tester, host);
    await tester.tap(suggestion('今天还有什么要做'));
    await tester.pump();
    expect(container.read(currentSessionIdProvider), isNotNull);
    expect(find.byType(ChatThread), findsOneWidget);
    expect(find.text('今天还有什么要做？'), findsOneWidget);
    expect(greeting, findsNothing);
    await finish(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('「记一条待办」只预填，等用户接着写', (tester) async {
    final container = await mount(tester, _Host());
    await tester.tap(suggestion('记一条待办'));
    await tester.pumpAndSettle();
    expect(text(tester), '帮我记一条待办：');
    expect(container.read(currentSessionIdProvider), isNull);
  });

  testWidgets('分享带入的文字只预填不发送，并给出针对它的建议', (tester) async {
    final host = _Host(
      const AssistLaunch(source: AssistSource.share, text: '周五下午三点和李总开会'),
    );
    final container = await mount(tester, host);
    expect(text(tester), '周五下午三点和李总开会');
    expect(container.read(currentSessionIdProvider), isNull);
    expect(find.text('处理这段文字'), findsOneWidget);
    expect(suggestion('记成待办'), findsOneWidget);
    expect(suggestion('今天还有什么要做'), findsNothing);

    await tester.tap(suggestion('记成待办'));
    await tester.pump();
    expect(container.read(currentSessionIdProvider), isNotNull);
    expect(find.textContaining('把下面的内容记成待办：'), findsOneWidget);
    expect(text(tester), isEmpty, reason: '原文已经随建议发出');
    await finish(tester);
  });

  testWidgets('清空带入的文字后回到通用建议', (tester) async {
    await mount(
      tester,
      _Host(const AssistLaunch(source: AssistSource.selection, text: '一段话')),
    );
    await tester.enterText(find.byKey(input), '');
    await tester.pumpAndSettle();
    expect(suggestion('记成待办'), findsNothing);
    expect(suggestion('记一条待办'), findsOneWidget);
  });

  for (final label in ['记成待办', '总结要点']) {
    testWidgets('编辑分享内容后「$label」只发送当前可见的文字', (tester) async {
      final host = _Host(
        const AssistLaunch(source: AssistSource.share, text: '会议记录（内部备注）'),
      );
      await mount(tester, host);
      await tester.enterText(find.byKey(input), '会议记录（已修订）');
      await tester.pump();
      await tester.tap(suggestion(label));
      await tester.pump();
      expect(find.textContaining('内部备注'), findsNothing);
      expect(find.textContaining('已修订'), findsOneWidget);
      expect(text(tester), isEmpty);
      await finish(tester);
    });
  }

  testWidgets('首次唤起迟到不能覆盖较新的分享或启动旧听写', (tester) async {
    final pending = Completer<AssistLaunch>();
    final host = _Host()..pending = pending;
    await mount(tester, host);
    host.again.add(
      const AssistLaunch(source: AssistSource.share, text: '最新材料'),
    );
    await tester.pumpAndSettle();
    pending.complete(
      const AssistLaunch(source: AssistSource.voice, voice: true),
    );
    await tester.pumpAndSettle();
    expect(text(tester), '最新材料');
    expect(speech.starts, isEmpty);
  });

  testWidgets('用户先开始输入时迟到的分享不会覆盖草稿', (tester) async {
    final pending = Completer<AssistLaunch>();
    final host = _Host()..pending = pending;
    await mount(tester, host);
    await tester.enterText(find.byKey(input), '刚写的草稿');
    pending.complete(
      const AssistLaunch(source: AssistSource.share, text: '过时的内容'),
    );
    await tester.pumpAndSettle();
    expect(text(tester), '刚写的草稿');
  });

  testWidgets('连续唤起时旧听写不能跑到下一张分享卡片', (tester) async {
    final host = _Host();
    await mount(tester, host);
    host.again.add(const AssistLaunch(source: AssistSource.voice, voice: true));
    host.again.add(const AssistLaunch(source: AssistSource.share, text: '新材料'));
    await tester.pumpAndSettle();
    expect(speech.starts, isEmpty);
    expect(text(tester), '新材料');
  });

  testWidgets('收到新分享会结束上次录音，保留新带入的内容', (tester) async {
    final host = _Host(
      const AssistLaunch(source: AssistSource.voice, voice: true),
    );
    await mount(tester, host, mode: ChatInputMode.voice);
    final id = speech.starts.single;
    host.again.add(
      const AssistLaunch(source: AssistSource.share, text: '换个话题'),
    );
    await tester.pumpAndSettle();
    expect(speech.cancels, contains(id));
    expect(text(tester), '换个话题');
    expect(find.byKey(const ValueKey('voice-live-panel')), findsNothing);
  });

  testWidgets('快问中的待办来源能在主应用里打开原会话', (tester) async {
    final host = _Host();
    await mount(tester, host);
    unawaited(
      showTodoDetailSheet(tester.element(find.byType(QuickAssistPanel)), 't1'),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('来自对话'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('来自对话'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(host.events, ['open']);
    expect(host.handoff?.sessionId, 's1');
    expect(host.handoff?.location, AppRoutes.home);
  });

  testWidgets('录音层只暴露自身的读屏操作，取消后恢复建议词', (tester) async {
    final handle = tester.ensureSemantics();
    await mount(tester, _Host(const AssistLaunch(voice: true)));
    final cancel = find.byKey(const ValueKey('voice-target-cancel'));
    final owner = tester.getSemantics(cancel).owner!;
    String tree() => owner.rootSemanticsNode!.toStringDeep();
    expect(tree(), contains('取消语音输入'));
    expect(tree(), contains('编辑'));
    expect(tree(), isNot(contains('今天还有什么要做')));
    expect(tree(), isNot(contains('记一条待办')));
    await tester.tap(cancel);
    await tester.pumpAndSettle();
    expect(tree(), contains('今天还有什么要做'));
    expect(speech.cancels, speech.starts);
    handle.dispose();
  });

  testWidgets('建议词已有焦点时开始听写，回车不能穿透录音层', (tester) async {
    final scope = await mount(tester, _Host(), mode: ChatInputMode.voice);
    final behind = Focus.of(tester.element(find.text('今天还有什么要做')));
    behind.requestFocus();
    await tester.pump();
    expect(behind.hasPrimaryFocus, isTrue);
    final action = tester.getSemantics(
      find.byKey(const ValueKey('voice-input')),
    );
    action.owner!.performAction(action.id, SemanticsAction.tap);
    await tester.pumpAndSettle();
    expect(speech.starts, hasLength(1));
    expect(behind.hasFocus, isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(scope.read(currentSessionIdProvider), isNull);
    await tester.tap(find.byKey(const ValueKey('voice-target-cancel')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('Tab 和反向 Tab 在录音操作之间循环，Escape 退出后不发送', (tester) async {
    final host = _Host(const AssistLaunch(voice: true));
    final scope = await mount(tester, host);
    final visited = <FocusNode>{};
    for (final reverse in [false, true]) {
      if (reverse) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      for (var i = 0; i < 7; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        final node = FocusManager.instance.primaryFocus!;
        final inside = node.context
            ?.findAncestorWidgetOfExactType<VoiceRecordingPanel>();
        expect(
          inside,
          isNotNull,
          reason: 'Tab escaped the voice overlay: ${node.debugLabel}',
        );
        visited.add(node);
      }
      if (reverse) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    }
    expect(visited, hasLength(3));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(speech.cancels, speech.starts);
    expect(find.byKey(const ValueKey('voice-live-panel')), findsNothing);
    expect(scope.read(currentSessionIdProvider), isNull);
    expect(host.events, isEmpty);
    expect(tester.takeException(), isNull);
  });

  for (final brightness in Brightness.values) {
    testWidgets('夏日快问的录音、转写和主窗口共用水色 $brightness', (tester) async {
      await mount(
        tester,
        _Host(const AssistLaunch(voice: true)),
        skin: AppearanceSkin.summerSurf,
        themeMode: brightness == Brightness.light
            ? ThemeMode.light
            : ThemeMode.dark,
      );
      final id = speech.starts.single;
      speech.emit(id, SpeechEventKind.partial, text: '记下一个想法');
      await tester.pumpAndSettle();
      final back = find.byType(SummerRecordingBackdrop);
      expect(back, findsOneWidget);
      final panel = find.byKey(const ValueKey('quick-assist-surface'));
      final palette = SummerSurfPalette.maybeOf(tester.element(panel))!;
      expect(tester.widget<SummerRecordingBackdrop>(back).surf, same(palette));
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('voice-live-text')))
            .style!
            .color,
        palette.ink,
      );
      expect(
        tester.getRect(panel).intersect(tester.getRect(back)),
        tester.getRect(back),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('软绒快问保留上沿纹理、透明语音区和横屏可编辑区域 $brightness', (tester) async {
      await tester.runAsync(() => ReferenceFelt.forBrightness(brightness));
      await mount(
        tester,
        _Host(),
        mode: ChatInputMode.voice,
        skin: AppearanceSkin.winterPlush,
        themeMode: brightness == Brightness.light
            ? ThemeMode.light
            : ThemeMode.dark,
      );
      final surface = find.byKey(const ValueKey('quick-assist-surface'));
      final palette = WinterHomePalette.of(tester.element(surface));
      final decoration =
          tester.widget<DecoratedBox>(surface).decoration as BoxDecoration;
      expect(decoration.gradient, palette.recordingBackground);
      expect(PlushEdgeScope.referenceHomeOf(tester.element(greeting)), isTrue);
      final host = find
          .ancestor(
            of: find.byType(VoicePrompt),
            matching: find.byType(Container),
          )
          .first;
      final plate = tester.widget<Container>(host).decoration as BoxDecoration;
      expect(plate.color, Colors.transparent);
      final rect = tester.getRect(find.byKey(const ValueKey('chat-composer')));
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(frame),
      );
      final tones = await tester.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 2);
        try {
          final data = (await image.toByteData(
            format: ImageByteFormat.rawRgba,
          ))!;
          final y = ((rect.top - 3) * 2).round();
          final x = (rect.center.dx * 2).round();
          return {
            for (int i = x - 108; i < x + 108; i++)
              data.getUint32((y * image.width + i) * 4),
          };
        } finally {
          image.dispose();
        }
      });
      expect(tones!.length, greaterThan(5));
      await tester.tap(find.byKey(const ValueKey('switch-to-keyboard')));
      await tester.pumpAndSettle();
      tester.view.physicalSize = const Size(844, 390);
      tester.view.viewInsets = const FakeViewPadding(bottom: 270);
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(input), '保留草稿');
      await tester.pumpAndSettle();
      expect(find.byTooltip('发送消息').hitTestable(), findsOneWidget);
      expect(find.byKey(input).hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('快速提问录音层和转写框使用与首页一致的绒面 $brightness', (tester) async {
      final felt = await tester.runAsync(
        () => ReferenceFelt.forBrightness(brightness),
      );
      await mount(
        tester,
        _Host(const AssistLaunch(voice: true)),
        skin: AppearanceSkin.winterPlush,
        themeMode: brightness == Brightness.light
            ? ThemeMode.light
            : ThemeMode.dark,
      );
      final id = speech.starts.single;
      speech.emit(id, SpeechEventKind.partial, text: '把想法写下来');
      await tester.pumpAndSettle();
      expect(find.byType(WinterRecordingBackdrop), findsOneWidget);
      final live = find.byKey(const ValueKey('voice-live-text'));
      final bubble = tester.widget<RecordingSurface>(
        find.ancestor(of: live, matching: find.byType(RecordingSurface)).first,
      );
      final palette = WinterHomePalette.of(tester.element(live));
      expect(
        bubble.color,
        brightness == Brightness.light ? palette.composer : palette.rail,
      );
      final edge = tester.widget<PlushEdge>(
        find.ancestor(of: live, matching: find.byType(PlushEdge)).first,
      );
      expect(edge.placement, PlushPlacement.outside);
      expect(edge.materialTexture, same(felt!.rail));
      expect(
        find.byKey(const ValueKey('voice-inline-status')).hitTestable(),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('voice-target-cancel')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('结束听写后保留键盘焦点，回车可编辑最终结果', (tester) async {
    await mount(tester, _Host(const AssistLaunch(voice: true)));
    final id = speech.starts.single;
    final voice = find.byKey(const ValueKey('voice-input'));
    final node = tester.getSemantics(voice);
    node.owner!.performAction(node.id, SemanticsAction.tap);
    await tester.pumpAndSettle();
    expect(speech.stops, [id]);
    speech.emit(id, SpeechEventKind.finalResult, text: '明天先回邮件');
    await tester.pumpAndSettle();
    final focused = FocusManager.instance.primaryFocus;
    expect(
      focused?.context?.findAncestorWidgetOfExactType<VoiceRecordingPanel>(),
      isNotNull,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(text(tester), '明天先回邮件');
    expect(find.byKey(const ValueKey('voice-live-panel')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('语音唤起直接开始听写', (tester) async {
    await mount(
      tester,
      _Host(const AssistLaunch(source: AssistSource.voice, voice: true)),
      mode: ChatInputMode.voice,
    );
    expect(speech.starts, hasLength(1));
    expect(find.text('正在听…'), findsOneWidget);
    final bounds = tester.getRect(find.byKey(card));
    final recording = tester.getRect(
      find.byKey(const ValueKey('voice-live-panel')),
    );
    // The recording covers the interior of the card, inside its outline.
    expect(bounds.contains(recording.topLeft), isTrue);
    expect(bounds.contains(recording.bottomRight), isTrue);
    expect((bounds.topLeft - recording.topLeft).distance, lessThan(2));
    expect((bounds.bottomRight - recording.bottomRight).distance, lessThan(2));
    expect(recording.top, greaterThan(0));
  });

  testWidgets('语音唤起可以直接点击结束录音，重复点击只停止一次', (tester) async {
    final container = await mount(
      tester,
      _Host(const AssistLaunch(voice: true)),
    );
    final id = speech.starts.single;
    final status = find.byKey(const ValueKey('voice-inline-status'));
    expect(find.text('结束录音'), findsOneWidget);
    expect(tester.getSize(status).height, greaterThanOrEqualTo(44));
    expect(find.bySemanticsLabel('正在录音'), findsOneWidget);
    speech.emit(id, SpeechEventKind.partial, text: '下午开会');
    await tester.pump();
    final point = tester.getCenter(status);
    await tester.tapAt(point);
    await tester.pump();
    await tester.tapAt(point);
    await tester.pump();
    expect(speech.stops, [id]);
    expect(find.text('结束录音'), findsNothing);
    expect(container.read(currentSessionIdProvider), isNull);
    speech.emit(id, SpeechEventKind.finalResult, text: '下午开会');
    await tester.pump();
    await tester.tap(find.byTooltip('取消语音输入'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 3));
    expect(container.read(currentSessionIdProvider), isNull);
  });

  testWidgets('快问听写横屏和键盘收起过程中仍能点到结束和编辑', (tester) async {
    await mount(tester, _Host(const AssistLaunch(voice: true)));
    final id = speech.starts.single;
    speech.emit(id, SpeechEventKind.partial, text: '上周的项目总结' * 90);
    tester.view.physicalSize = const Size(844, 390);
    final status = find.byKey(const ValueKey('voice-inline-status'));
    for (final inset in [270.0, 175.0, 0.0]) {
      tester.view.viewInsets = FakeViewPadding(bottom: inset);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(status.hitTestable(), findsOneWidget);
      final box = tester.getRect(status);
      expect(box.bottom, lessThanOrEqualTo(390 - inset));
    }
    final edit = tester.getRect(
      find.byKey(const ValueKey('voice-target-revise')),
    );
    await tester.tapAt(edit.topCenter + const Offset(0, 2));
    await tester.pumpAndSettle();
    expect(speech.stops, [id]);
    expect(speech.cancels, isEmpty);
    final full = '${'上周的项目总结' * 90}和明天的计划';
    speech.emit(id, SpeechEventKind.finalResult, text: full);
    await tester.pumpAndSettle();
    expect(text(tester), full);
    expect(speech.cancels, [id]);
  });

  testWidgets('语音快问保留完整的两秒取消窗口，只发送一次', (tester) async {
    final host = _Host(const AssistLaunch(voice: true));
    final container = await mount(tester, host);
    final id = speech.starts.single;
    speech.emit(id, SpeechEventKind.finalResult, text: '今天的安排');
    await tester.pump(const Duration(milliseconds: 1999));
    expect(container.read(currentSessionIdProvider), isNull);
    await tester.pump(const Duration(milliseconds: 1));
    expect(container.read(chatViewModelProvider).isGenerating, isTrue);
    final first = container.read(currentSessionIdProvider);
    expect(first, isNotNull);
    speech.emit(id, SpeechEventKind.finalResult, text: '重复的语音回调');
    await finish(tester);
    expect(container.read(currentSessionIdProvider), first);
    expect(find.text('重复的语音回调'), findsNothing);
  });

  for (final openApp in [false, true]) {
    testWidgets('快问待发倒计时结束前离场立即取消录音，跳主应用 $openApp', (tester) async {
      final host = _Host(const AssistLaunch(voice: true));
      final container = await mount(tester, host);
      final id = speech.starts.single;
      speech.emit(id, SpeechEventKind.finalResult, text: '尚未确认的录音');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1850));
      if (openApp) {
        container.read(appNavigationRequestsProvider).go(AppRoutes.settings);
      } else {
        await tester.binding.handlePopRoute();
      }
      await tester.pump();
      expect(speech.cancels, contains(id));
      expect(find.byKey(const ValueKey('voice-live-panel')), findsNothing);
      await tester.pump(const Duration(milliseconds: 400));
      expect(container.read(currentSessionIdProvider), isNull);
      expect(container.read(chatViewModelProvider).isGenerating, isFalse);
      expect(host.events, [openApp ? 'open' : 'close']);
      speech.emit(id, SpeechEventKind.finalResult, text: '迟到的录音');
      await tester.pump(const Duration(seconds: 3));
      expect(container.read(currentSessionIdProvider), isNull);
    });
  }

  testWidgets('离开录音页时不等待动画或最终结果便释放麦克风', (tester) async {
    final host = _Host(const AssistLaunch(voice: true));
    await mount(tester, host);
    final id = speech.starts.single;
    await tester.tapAt(const Offset(48, 88));
    await tester.pump();
    expect(speech.cancels, [id]);
    expect(host.events, isEmpty);
    await tester.pump(const Duration(milliseconds: 400));
    expect(host.events, ['close']);
  });

  testWidgets('已完成对话的离场动画被唤起打断时，分享进入新会话', (tester) async {
    final host = _Host();
    final container = await mount(tester, host);
    await tester.tap(suggestion('今天还有什么要做'));
    await finish(tester);
    expect(container.read(currentSessionIdProvider), isNotNull);
    await tester.tap(find.byKey(const ValueKey('quick-assist-close')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 90));
    host.again.add(
      const AssistLaunch(source: AssistSource.share, text: '下一段分享'),
    );
    await tester.pumpAndSettle();
    expect(host.events, isEmpty);
    expect(container.read(currentSessionIdProvider), isNull);
    expect(greeting, findsOneWidget);
    expect(text(tester), '下一段分享');
    expect(suggestion('总结要点').hitTestable(), findsOneWidget);
  });

  testWidgets('生成中关闭：面板收到后台，回复收完才退出', (tester) async {
    final host = _Host();
    await mount(tester, host);
    await tester.tap(suggestion('今天还有什么要做'));
    await tester.pump(const Duration(milliseconds: 100));

    await leave(tester, const ValueKey('quick-assist-close'));
    expect(host.events, ['hide']);
    expect(host.notice, contains('后台'));

    await finish(tester);
    expect(host.events, ['hide', 'close']);
  });

  testWidgets('收在后台时再次唤起：重新亮出并接着这段对话，不再自动退出', (tester) async {
    final host = _Host();
    final container = await mount(tester, host);
    await tester.tap(suggestion('今天还有什么要做'));
    await tester.pump(const Duration(milliseconds: 100));
    final session = container.read(currentSessionIdProvider);
    await leave(tester, const ValueKey('quick-assist-close'));
    expect(host.events, ['hide']);

    host.again.add(const AssistLaunch(source: AssistSource.assistant));
    await finish(tester);
    expect(host.events, ['hide']);
    expect(container.read(currentSessionIdProvider), session);
    expect(find.byType(ChatThread), findsOneWidget);
    expect(tester.getRect(find.byKey(card)).bottom, 836);
  });

  testWidgets('空闲时再次唤起是一段新对话', (tester) async {
    final host = _Host();
    final container = await mount(tester, host);
    await tester.tap(suggestion('今天还有什么要做'));
    await finish(tester);
    expect(container.read(currentSessionIdProvider), isNotNull);

    host.again.add(
      const AssistLaunch(source: AssistSource.share, text: '新带入的文字'),
    );
    await tester.pumpAndSettle();
    expect(container.read(currentSessionIdProvider), isNull);
    expect(greeting, findsOneWidget);
    expect(text(tester), '新带入的文字');
  });

  testWidgets('后台保留的面板重新唤起时从底部全宽展开', (tester) async {
    final host = _Host();
    await mount(tester, host, mode: ChatInputMode.voice);
    host.again.add(const AssistLaunch(source: AssistSource.shortcut));
    await tester.pump();
    final start = tester.getRect(find.byKey(card));
    expect(start.top, greaterThanOrEqualTo(844));
    expect(start.left, 8);
    expect(start.right, 382);
    await tester.pump(const Duration(milliseconds: 120));
    final entering = tester.getRect(find.byKey(card));
    expect(entering.top, lessThan(start.top));
    expect(entering.left, 8);
    expect(entering.right, 382);
    await tester.pumpAndSettle();
    expect(tester.getRect(find.byKey(card)).bottom, 836);
    expect(host.events, isEmpty);
  });

  testWidgets('「新对话」回到空白页', (tester) async {
    final container = await mount(tester, _Host());
    expect(find.byKey(const ValueKey('quick-assist-new')), findsNothing);
    await tester.tap(suggestion('今天还有什么要做'));
    await finish(tester);
    await tester.tap(find.byKey(const ValueKey('quick-assist-new')));
    await tester.pumpAndSettle();
    expect(container.read(currentSessionIdProvider), isNull);
    expect(greeting, findsOneWidget);
  });

  testWidgets('空闲重新唤起清掉上次分享草稿', (tester) async {
    final host = _Host(
      const AssistLaunch(source: AssistSource.share, text: '旧分享草稿'),
    );
    await mount(tester, host);
    host.again.add(const AssistLaunch(source: AssistSource.assistant));
    await tester.pumpAndSettle();
    expect(text(tester), isEmpty);
    expect(suggestion('记一条待办'), findsOneWidget);
  });

  testWidgets('键盘打开时发送按钮可点且进入消息流', (tester) async {
    await mount(tester, _Host());
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.enterText(find.byKey(input), '检查面板发送');
    await tester.pumpAndSettle();
    final send = find.byTooltip('发送消息');
    expect(tester.getRect(send).bottom, lessThan(844 - 300));
    await tester.tap(send);
    await tester.pump();
    expect(greeting, findsNothing);
    expect(find.text('检查面板发送'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('在 ToWork 中打开：带上当前会话并关闭面板', (tester) async {
    final host = _Host();
    final container = await mount(tester, host);
    await tester.tap(suggestion('今天还有什么要做'));
    await finish(tester);
    final session = container.read(currentSessionIdProvider);

    await tester.tap(find.byKey(const ValueKey('quick-assist-open-app')));
    await tester.pumpAndSettle();
    expect(host.events, ['open']);
    expect(host.handoff!.sessionId, session);
    expect(host.handoff!.location, isNull);
    expect(host.keptPanel, isFalse);
  });

  testWidgets('首条快问正在落盘时连续点打开，只在会话可用后交接一次', (tester) async {
    final host = _Host();
    final saving = Completer<bool>();
    final container = await mount(tester, host, saving: saving);
    await tester.tap(suggestion('今天还有什么要做'));
    await tester.pump();
    const open = ValueKey('quick-assist-open-app');
    await leave(tester, open);
    expect(host.events, isEmpty);
    expect(container.read(currentSessionIdProvider), isNull);
    await tester.tap(find.byKey(open));
    saving.complete(true);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(host.events, ['open']);
    expect(host.handoff!.sessionId, isNotNull);
    expect(host.handoff!.sessionId, container.read(currentSessionIdProvider));
    expect(host.keptPanel, isTrue);
    await finish(tester);
    expect(host.events, ['open', 'close']);
  });

  testWidgets('保存失败留在快问并保留原稿，用户仍可以主动打开设置', (tester) async {
    final host = _Host();
    final saving = Completer<bool>();
    final container = await mount(tester, host, saving: saving);
    await tester.enterText(find.byKey(input), '保留这条草稿');
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('发送消息'));
    await tester.pump();
    await leave(tester, const ValueKey('quick-assist-open-app'));
    saving.complete(false);
    await tester.pumpAndSettle();
    expect(host.events, isEmpty);
    expect(text(tester), '保留这条草稿');
    container.read(appNavigationRequestsProvider).go(AppRoutes.modelAccounts);
    await tester.pumpAndSettle();
    expect(host.handoff!.location, AppRoutes.modelAccounts);
  });

  testWidgets('保存时被再次唤起，旧的打开请求不能带走新面板', (tester) async {
    final host = _Host();
    final saving = Completer<bool>();
    await mount(tester, host, saving: saving);
    await tester.tap(suggestion('今天还有什么要做'));
    await tester.pump();
    await leave(tester, const ValueKey('quick-assist-open-app'));
    host.again.add(const AssistLaunch(source: AssistSource.assistant));
    saving.complete(true);
    await finish(tester);
    expect(host.events, isEmpty);
    expect(find.byKey(card), findsOneWidget);
  });

  testWidgets('生成中在 ToWork 中打开：面板留在后台收尾', (tester) async {
    final host = _Host();
    await mount(tester, host);
    await tester.tap(suggestion('今天还有什么要做'));
    await tester.pump(const Duration(milliseconds: 100));
    await leave(tester, const ValueKey('quick-assist-open-app'));
    expect(host.events, ['open']);
    expect(host.keptPanel, isTrue);

    await finish(tester);
    expect(host.events, ['open', 'close']);
  });

  testWidgets('应用内的跳转请求交还主应用处理', (tester) async {
    final host = _Host();
    final container = await mount(tester, host);
    container.read(appNavigationRequestsProvider).go(AppRoutes.modelAccounts);
    await tester.pumpAndSettle();
    expect(host.events, ['open']);
    expect(host.handoff!.location, AppRoutes.modelAccounts);
  });

  testWidgets('工作区未就绪：加载中不画卡片，失败时可重试，点空白处都能退出', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    final host = _Host();
    addTearDown(host.again.close);
    var retried = 0;
    Widget app(VoidCallback? retry) => ProviderScope(
      overrides: [assistHostProvider.overrideWithValue(host)],
      child: QuickAssistApp(home: QuickAssistStartup(retry: retry)),
    );

    await tester.pumpWidget(app(null));
    await tester.pumpAndSettle();
    expect(find.byKey(card), findsNothing);
    await tester.tapAt(const Offset(195, 400));
    await tester.pump();
    expect(host.events, ['close']);

    await tester.pumpWidget(app(() => retried++));
    await tester.pumpAndSettle();
    expect(find.byKey(card), findsOneWidget);
    expect(find.textContaining('无法打开工作区'), findsOneWidget);
    await tester.tap(find.text('重新打开'));
    await tester.pump();
    expect(retried, 1);
    await tester.tapAt(const Offset(195, 120));
    await tester.pump();
    expect(host.events, ['close', 'close']);
  });
}
