import 'dart:async';
import 'dart:ui' show SemanticsAction;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/speech_provider.dart';
import 'package:towork/app/workspace_state.dart';
import 'package:towork/core/widgets/app_toast.dart';
import 'package:towork/core/widgets/felt_face.dart';
import 'package:towork/core/widgets/plush_edge.dart';
import 'package:towork/domain/speech/speech_input.dart';
import 'package:towork/domain/settings/appearance_skin.dart';
import 'package:towork/features/chat/widgets/chat_input_bar.dart';
import 'package:towork/features/chat/widgets/voice_input_surface.dart';
import 'package:towork/features/chat/widgets/winter_recording.dart';
import 'package:towork/features/chat/widgets/voice_gesture_geometry.dart';
import 'package:towork/features/settings/widgets/speech_diagnostics_sheet.dart';
import 'package:towork/l10n/strings.dart';
import 'package:towork/theme/app_theme.dart';
import 'package:towork/theme/app_colors.dart';
import 'package:towork/theme/winter_home_palette.dart';

import '../../support/free/fake_speech.dart';

void main() {
  late FakeSpeechInput input;
  late TextEditingController text;
  late FocusNode focus;
  late List<(String, String)> sent;
  setUp(() {
    input = FakeSpeechInput();
    text = TextEditingController();
    focus = FocusNode();
    sent = [];
  });
  tearDown(() async {
    AppToast.dismiss();
    await input.bus.close();
    text.dispose();
    focus.dispose();
  });
  Future<void> mount(
    WidgetTester tester, {
    Completer<bool>? pending,
    VoidCallback? onCancel,
    bool accepted = true,
    ThemeMode themeMode = ThemeMode.light,
    AppearanceSkin skin = AppearanceSkin.standard,
    Widget Function(BuildContext, Widget)? composerScope,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [speechInputProvider.overrideWithValue(input)],
        child: MaterialApp(
          theme: AppTheme.lightFor(skin),
          darkTheme: AppTheme.darkFor(skin),
          themeMode: themeMode,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: Locale(composerScope == null ? 'zh' : 'en'),
          home: Builder(
            builder: (context) {
              final composer = Scaffold(
                body: Align(
                  alignment: Alignment.bottomCenter,
                  child: ChatInputBar(
                    controller: text,
                    focusNode: focus,
                    isGenerating: false,
                    onSend: () {},
                    onStop: () {},
                    mobile: true,
                    onVoiceCancel: onCancel,
                    onVoiceSubmit: (value, id) async {
                      sent.add((value, id));
                      return pending == null ? accepted : await pending.future;
                    },
                  ),
                ),
              );
              return composerScope?.call(context, composer) ?? composer;
            },
          ),
        ),
      ),
    );
  }

  final voice = find.byKey(const ValueKey('voice-input'));
  final keyboard = find.byKey(const ValueKey('switch-to-keyboard'));
  void noModal() {
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.byType(Dialog), findsNothing);
    expect(find.text('重试'), findsNothing);
  }

  Future<void> start(WidgetTester tester) async {
    await tester.longPress(voice);
    await tester.pumpAndSettle();
  }

  testWidgets('short taps do not prepare or start the microphone', (
    tester,
  ) async {
    await mount(tester);
    await tester.tap(voice);
    await tester.pumpAndSettle();
    expect(input.preparations, 0);
    expect(input.starts, isEmpty);
    expect(find.text('按住开始录音，松开发送'), findsOneWidget);
  });

  for (final home in [false, true]) {
    testWidgets('winter voice hold, release and cancel (home: $home)', (
      tester,
    ) async {
      if (home) {
        await tester.runAsync(
          () => ReferenceFelt.forBrightness(Brightness.light),
        );
      }
      await mount(
        tester,
        skin: AppearanceSkin.winterPlush,
        composerScope: home
            ? (_, child) => PlushEdgeScope(quietInwardEdges: true, child: child)
            : null,
      );
      final face = find.byType(VoicePrompt);
      expect(face, findsOneWidget);
      expect(
        find.descendant(of: voice, matching: find.byType(PlushEdge)),
        findsNothing,
      );
      final rect = tester.getRect(voice);
      final hold = await tester.startGesture(tester.getCenter(voice));
      await tester.pump(const Duration(milliseconds: 90));
      expect(input.starts, isEmpty);
      expect(tester.getRect(voice), rect);
      await tester.pump(const Duration(milliseconds: 510));
      await tester.pumpAndSettle();
      expect(input.starts, hasLength(1));
      PlushEdge bubble() => tester.widget<PlushEdge>(
        find
            .ancestor(
              of: find.byKey(const ValueKey('voice-live-text')),
              matching: find.byType(PlushEdge),
            )
            .first,
      );
      expect(bubble().ink, isNotNull);
      expect(face, findsNothing);
      expect(
        find.byType(WinterRecordingBackdrop),
        home ? findsOneWidget : findsNothing,
      );
      if (home) {
        expect(
          bubble().materialTexture,
          same(ReferenceFelt.readyFor(Brightness.light)!.rail),
        );
      }
      expect(bubble().interaction?.pressed, isFalse);
      final recording = tester.element(voice).strings.recording;
      expect(find.bySemanticsLabel(recording), findsOneWidget);
      final id = input.starts.single;
      input.emit(id, SpeechEventKind.finalResult, text: '演示语音');
      await tester.pump();
      await hold.up();
      await tester.pump();
      if (home) {
        final live = find.byKey(const ValueKey('voice-live-text'));
        expect(
          tester.widget<Text>(live).style!.color,
          Color.lerp(
            AppColors.light.labelPrimary,
            WinterHomePalette.light.secondary,
            .32,
          ),
        );
        expect(
          bubble().materialTexture,
          same(ReferenceFelt.readyFor(Brightness.light)!.rail),
        );
      }
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(tester.getRect(voice), rect);
      expect(sent, [('演示语音', id)]);

      final second = await tester.startGesture(tester.getCenter(voice));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pumpAndSettle();
      expect(bubble().interaction?.pressed, isFalse);
      await second.moveTo(
        tester.getCenter(find.byKey(const ValueKey('voice-target-cancel'))),
      );
      await tester.pump();
      if (home) {
        expect(bubble().materialTexture, isNotNull);
        expect(
          tester
              .widget<RecordingSurface>(
                find.byKey(const ValueKey('winter-cancel-wing')),
              )
              .interaction
              .pressed,
          isTrue,
        );
        expect(
          tester
              .widget<Text>(find.byKey(const ValueKey('voice-live-text')))
              .style!
              .color,
          AppColors.light.overdueForeground,
        );
      }
      await second.up();
      await tester.pumpAndSettle();
      expect(tester.getRect(voice), rect);
      expect(sent, hasLength(1));
      expect(face, findsOneWidget);
    });
  }

  testWidgets('voice control and floating feedback inherit the route scope', (
    tester,
  ) async {
    await mount(
      tester,
      composerScope: (context, child) => Localizations.override(
        context: context,
        locale: const Locale('ja'),
        child: Theme(data: AppTheme.dark, child: child),
      ),
    );
    final local = tester.element(find.byType(ChatInputBar)).strings;
    expect(local.localeName, 'ja');
    expect(find.bySemanticsLabel(local.holdToTalk), findsOneWidget);
    final gesture = await tester.startGesture(tester.getCenter(voice));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
    final panel = find.byKey(const ValueKey('voice-live-panel'));
    expect(panel, findsOneWidget);
    expect(Theme.of(tester.element(panel)).brightness, Brightness.dark);
    expect(find.text(local.releaseToSend), findsOneWidget);
    expect(find.bySemanticsLabel(local.recording), findsOneWidget);
    await gesture.moveTo(
      tester.getCenter(find.byKey(const ValueKey('voice-target-cancel'))),
    );
    await tester.pumpAndSettle();
    expect(find.text(local.releaseToCancel), findsOneWidget);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(sent, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('recording and slide zones have one haptic per transition', (
    tester,
  ) async {
    final haptics = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'HapticFeedback.vibrate') {
          haptics.add(call.arguments as String);
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await mount(tester);
    final gesture = await tester.startGesture(tester.getCenter(voice));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
    expect(haptics, ['HapticFeedbackType.mediumImpact']);
    input.emit(input.starts.single, SpeechEventKind.partial, text: '第一句');
    await tester.pump();
    expect(haptics, hasLength(1));
    await gesture.moveTo(
      tester.getCenter(find.byKey(const ValueKey('voice-target-revise'))),
    );
    await tester.pump();
    await gesture.moveBy(const Offset(0, -5));
    await tester.pump();
    expect(haptics, [
      'HapticFeedbackType.mediumImpact',
      'HapticFeedbackType.selectionClick',
    ]);
    await gesture.moveTo(
      tester.getCenter(find.byKey(const ValueKey('voice-target-cancel'))),
    );
    await tester.pump();
    expect(haptics, hasLength(3));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(sent, isEmpty);
  });

  for (final revise in [false, true]) {
    testWidgets('录到时限后明确显示停麦，等待松手再决定发送或编辑 revise=$revise', (tester) async {
      await mount(tester);
      final gesture = await tester.startGesture(tester.getCenter(voice));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pumpAndSettle();
      final id = input.starts.single;
      input.emit(id, SpeechEventKind.partial, text: '讨论预算');
      await tester.pump(const Duration(seconds: 60));
      await tester.pumpAndSettle();
      expect(input.stops, [id]);
      const hint = '录音已结束，松开发送';
      expect(find.text(hint), findsOneWidget);
      expect(tester.getSemantics(voice).hint, hint);
      expect(
        tester
            .getSemantics(voice)
            .getSemanticsData()
            .flagsCollection
            .isLiveRegion,
        isTrue,
      );
      input.emit(id, SpeechEventKind.finalResult, text: '讨论预算和上线时间');
      await tester.pump(const Duration(seconds: 3));
      expect(find.text(hint), findsOneWidget);
      expect(sent, isEmpty);
      if (revise) {
        await gesture.moveTo(
          tester.getCenter(find.byKey(const ValueKey('voice-target-revise'))),
        );
        await tester.pump();
        expect(find.text('松开编辑'), findsOneWidget);
      }
      await gesture.up();
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(input.stops, [id]);
      if (revise) {
        expect(text.text, '讨论预算和上线时间');
        expect(sent, isEmpty);
      } else {
        expect(sent, [('讨论预算和上线时间', id)]);
      }
    });
  }

  testWidgets('dragging back from cancel sends once on release', (
    tester,
  ) async {
    await mount(tester);
    final origin = tester.getCenter(voice);
    final gesture = await tester.startGesture(origin);
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
    final id = input.starts.single;
    await gesture.moveTo(
      tester.getCenter(find.byKey(const ValueKey('voice-target-cancel'))),
    );
    await tester.pump();
    expect(find.text('松开取消'), findsOneWidget);
    await gesture.moveTo(origin);
    await tester.pump();
    expect(find.text('松开发送'), findsOneWidget);
    input.emit(id, SpeechEventKind.finalResult, text: '继续发送');
    await tester.pump(const Duration(seconds: 2));
    expect(sent, isEmpty);
    await gesture.up();
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(sent, [('继续发送', id)]);
  });

  testWidgets('empty text entry supports tap to type and hold to dictate', (
    tester,
  ) async {
    await mount(tester);
    await tester.tap(keyboard);
    await tester.pumpAndSettle();
    focus.unfocus();
    await tester.pumpAndSettle();
    expect(find.text('按住转文字'), findsOneWidget);
    await tester.tap(voice);
    await tester.pumpAndSettle();
    expect(focus.hasFocus, isTrue);
    await tester.enterText(find.byType(TextField), '现有草稿');
    await tester.longPress(find.byType(TextField));
    await tester.pumpAndSettle();
    expect(input.starts, isEmpty);
    expect(text.text, '现有草稿');
    text.clear();
    focus.unfocus();
    await tester.pumpAndSettle();
    final hold = await tester.startGesture(tester.getCenter(voice));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
    final id = input.starts.single;
    await hold.up();
    await tester.pump();
    input.emit(id, SpeechEventKind.finalResult, text: '转成文字');
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(sent, [('转成文字', id)]);
  });

  testWidgets(
    'long transcripts leave both targets fixed and a neutral lane above the thumb',
    (tester) async {
      await mount(tester);
      final gesture = await tester.startGesture(tester.getCenter(voice));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pumpAndSettle();
      final id = input.starts.single;
      final cancel = find.byKey(const ValueKey('voice-target-cancel'));
      final edit = find.byKey(const ValueKey('voice-target-revise'));
      final left = tester.getCenter(cancel);
      final right = tester.getCenter(edit);
      final words = List.filled(30, '请把项目会议调整到下午').join('，');
      input.emit(id, SpeechEventKind.partial, text: words);
      await tester.pumpAndSettle();
      expect(tester.getCenter(cancel), left);
      expect(tester.getCenter(edit), right);
      expect(tester.getSize(cancel).height, greaterThanOrEqualTo(44));
      await gesture.moveTo(Offset((left.dx + right.dx) / 2, left.dy - 10));
      await tester.pump();
      expect(find.text('松开发送'), findsOneWidget);
      expect(find.byTooltip('选择模型'), findsNothing);
      expect(find.text(words), findsOneWidget);
      await gesture.moveTo(left);
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
      expect(sent, isEmpty);
    },
  );

  testWidgets('curved wings select at the outer edges and commit on release', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await mount(tester);
    final gesture = await tester.startGesture(tester.getCenter(voice));
    await tester.pump(const Duration(milliseconds: 650));
    await tester.pumpAndSettle();
    final panel = tester.getRect(
      find.byKey(const ValueKey('voice-live-panel')),
    );
    final geometry = VoiceGestureGeometry(panel.size);
    final edgeY = panel.top + geometry.crest - .03 * geometry.unit;
    await gesture.moveTo(Offset(panel.left + 3, panel.center.dy));
    await tester.pumpAndSettle();
    expect(find.text('松开发送'), findsOneWidget);
    await gesture.moveTo(Offset(panel.left + 3, edgeY));
    await tester.pumpAndSettle();
    expect(find.text('松开取消'), findsOneWidget);
    final id = input.starts.single;
    input.emit(id, SpeechEventKind.finalResult, text: '下午开会');
    await tester.pump();
    await gesture.moveTo(Offset(panel.right - 3, edgeY));
    await tester.pump();
    expect(find.text('松开编辑'), findsOneWidget);
    expect(text.text, isEmpty);
    expect(sent, isEmpty);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(text.text, '下午开会');
    expect(sent, isEmpty);
    semantics.dispose();
  });

  for (final mode in [ThemeMode.light, ThemeMode.dark]) {
    testWidgets('voice recording follows the $mode palette across gestures', (
      tester,
    ) async {
      await mount(tester, themeMode: mode);
      final colors = mode == ThemeMode.light ? AppColors.light : AppColors.dark;
      final gesture = await tester.startGesture(tester.getCenter(voice));
      await tester.pump(const Duration(milliseconds: 650));
      await tester.pumpAndSettle();
      final transcript = find.byKey(const ValueKey('voice-live-text'));
      final container = find
          .ancestor(of: transcript, matching: find.byType(Container))
          .first;
      Color bubbleColor() =>
          (tester.widget<Container>(container).decoration! as BoxDecoration)
              .color!;
      expect(
        bubbleColor(),
        mode == ThemeMode.light ? colors.bgPrimary : colors.brand,
      );
      expect(
        tester.widget<Text>(transcript).style!.color,
        mode == ThemeMode.light ? colors.labelSecondary : colors.onBrand,
      );
      await gesture.moveTo(
        tester.getCenter(find.byKey(const ValueKey('voice-target-cancel'))),
      );
      await tester.pump();
      expect(bubbleColor(), colors.overdueSurface);
      expect(
        tester.widget<Text>(transcript).style!.color,
        colors.overdueForeground,
      );
      await gesture.moveTo(
        tester.getCenter(find.byKey(const ValueKey('voice-target-revise'))),
      );
      await tester.pump();
      expect(
        bubbleColor(),
        mode == ThemeMode.light ? colors.bgPrimary : colors.brand,
      );
      expect(tester.widget<Text>(find.text('编辑')).style!.color, colors.onBrand);
      await gesture.cancel();
      await tester.pumpAndSettle();
    });
  }

  testWidgets('keyboard Space holds and releases the same capture', (
    tester,
  ) async {
    await mount(tester);
    final pointer = find
        .descendant(of: voice, matching: find.byType(GestureDetector))
        .first;
    Focus.of(tester.element(pointer)).requestFocus();
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    final id = input.starts.single;
    expect(input.stops, isEmpty);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect(input.stops, [id]);
    input.emit(id, SpeechEventKind.finalResult, text: '空格键录音');
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(sent, [('空格键录音', id)]);
  });

  testWidgets('screen reader can explicitly start and stop dictation', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await mount(tester);
    tester
        .getSemantics(voice)
        .owner!
        .performAction(tester.getSemantics(voice).id, SemanticsAction.tap);
    await tester.pumpAndSettle();
    final id = input.starts.single;
    expect(input.stops, isEmpty);
    expect(tester.getSemantics(voice).label, '正在录音');
    expect(tester.getSemantics(voice).hint, '激活结束录音，识别后发送');
    tester
        .getSemantics(voice)
        .owner!
        .performAction(tester.getSemantics(voice).id, SemanticsAction.tap);
    await tester.pumpAndSettle();
    expect(input.stops, [id]);
    expect(tester.getSemantics(voice).label, '正在识别语音');
    expect(
      tester
          .getSemantics(voice)
          .getSemanticsData()
          .hasAction(SemanticsAction.tap),
      isFalse,
    );
    input.emit(id, SpeechEventKind.finalResult, text: '待发送文字');
    await tester.pump();
    expect(tester.getSemantics(voice).label, '语音待发送');
    expect(
      tester
          .getSemantics(voice)
          .getSemanticsData()
          .hasAction(SemanticsAction.tap),
      isFalse,
    );
    await tester.tap(find.byTooltip('取消语音输入'));
    await tester.pumpAndSettle();
    semantics.dispose();
  });

  testWidgets('hold releases inline and sends only after a real final', (
    tester,
  ) async {
    await mount(tester);
    final gesture = await tester.startGesture(tester.getCenter(voice));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
    final id = input.starts.single;
    expect(input.stops, isEmpty);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(input.stops, [id]);
    expect(sent, isEmpty);
    noModal();
    input.emit(id, SpeechEventKind.finalResult, text: '按住说话');
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(sent, [('按住说话', id)]);
    noModal();
  });
  testWidgets(
    'release before permission resolves cannot start a late recording',
    (tester) async {
      input.prepareGate = Completer();
      await mount(tester);
      final gesture = await tester.startGesture(tester.getCenter(voice));
      await tester.pump(const Duration(milliseconds: 600));
      await gesture.up();
      await tester.pump();
      input.prepareGate!.complete(input.capabilities);
      await tester.pumpAndSettle();
      expect(input.starts, isEmpty);
      expect(find.text('请在系统设置中允许麦克风权限'), findsNothing);
      expect(sent, isEmpty);
      noModal();
    },
  );
  testWidgets(
    'held recording streams live partials; slide-up revises into text',
    (tester) async {
      await mount(tester);
      final gesture = await tester.startGesture(tester.getCenter(voice));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pumpAndSettle();
      final id = input.starts.single;
      input.emit(id, SpeechEventKind.partial, text: '帮我记');
      await tester.pump();
      expect(find.byKey(const ValueKey('voice-live-text')), findsOneWidget);
      expect(find.text('帮我记'), findsOneWidget);
      input.emit(id, SpeechEventKind.partial, text: '帮我记一条待办');
      await tester.pump();
      expect(find.text('帮我记一条待办'), findsOneWidget);
      // 上滑进入修改区：提示切换，松开后转写落进输入框且不发送。
      await gesture.moveTo(
        tester.getCenter(find.byKey(const ValueKey('voice-target-revise'))),
      );
      await tester.pump();
      expect(find.text('松开编辑'), findsOneWidget);
      await gesture.up();
      await tester.pump();
      expect(input.stops, [id]);
      input.emit(id, SpeechEventKind.finalResult, text: '帮我记一条待办，明天开会');
      await tester.pumpAndSettle();
      expect(text.text, '帮我记一条待办，明天开会');
      expect(focus.hasFocus, isTrue);
      expect(sent, isEmpty);
      input.emit(id, SpeechEventKind.finalResult, text: '迟到的最终');
      await tester.pump(const Duration(seconds: 3));
      expect(sent, isEmpty);
      noModal();
    },
  );
  testWidgets('slide far up cancels outright and rejects late final', (
    tester,
  ) async {
    await mount(tester);
    final gesture = await tester.startGesture(tester.getCenter(voice));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
    final id = input.starts.single;
    await gesture.moveTo(
      tester.getCenter(find.byKey(const ValueKey('voice-target-cancel'))),
    );
    await tester.pump();
    expect(find.text('松开取消'), findsOneWidget);
    await gesture.up();
    await tester.pumpAndSettle();
    input.emit(id, SpeechEventKind.finalResult, text: '取消');
    await tester.pump(const Duration(seconds: 3));
    expect(sent, isEmpty);
    expect(text.text, isEmpty);
    expect(input.cancels, contains(id));
    noModal();
  });
  for (final background in [false, true]) {
    for (final held in [false, true]) {
      testWidgets('收音后等待最后一句再保留草稿 按住=$held 后台=$background', (tester) async {
        await mount(tester);
        if (held) {
          await start(tester);
        } else {
          final node = tester.getSemantics(voice);
          node.owner!.performAction(node.id, SemanticsAction.tap);
          await tester.pumpAndSettle();
          expect(input.stops, isEmpty);
        }
        final id = input.starts.single;
        input.emit(id, SpeechEventKind.partial, text: '先写提纲');
        await tester.pump();
        if (background) {
          addTearDown(
            () => tester.binding.handleAppLifecycleStateChanged(
              AppLifecycleState.resumed,
            ),
          );
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.inactive,
          );
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.paused,
          );
        } else {
          await tester.tap(find.byKey(const ValueKey('voice-target-revise')));
        }
        await tester.pump();
        expect(input.stops, [id]);
        expect(input.cancels, isEmpty);
        expect(sent, isEmpty);
        input.emit(id, SpeechEventKind.finalResult, text: '先写提纲，再核对日期。');
        await tester.pump();
        if (background) {
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.resumed,
          );
        }
        await tester.pumpAndSettle();
        await tester.pump(const Duration(seconds: 3));
        expect(sent, isEmpty);
        expect(text.text, '先写提纲，再核对日期。');
        expect(text.selection.extentOffset, text.text.length);
        expect(focus.hasFocus, !background);
        expect(find.byKey(const ValueKey('voice-live-panel')), findsNothing);
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('点击编辑后解码超时仍能修改已识别的部分', (tester) async {
    await mount(tester);
    await start(tester);
    final id = input.starts.single;
    input.emit(id, SpeechEventKind.partial, text: '需要保留的草稿');
    await tester.pump();
    await tester.tap(keyboard);
    await tester.pump(const Duration(seconds: 30));
    await tester.pumpAndSettle();
    expect(input.cancels, [id]);
    expect(text.text, '需要保留的草稿');
    expect(focus.hasFocus, isTrue);
    expect(sent, isEmpty);
    input.emit(id, SpeechEventKind.finalResult, text: '超时的文本');
    await tester.pump(const Duration(seconds: 3));
    expect(text.text, '需要保留的草稿');
    expect(
      Navigator.of(tester.element(find.byType(TextField))).canPop(),
      isFalse,
    );
  });

  testWidgets('编辑等待最终转写时仍然能主动取消，晚到的文本不写回', (tester) async {
    await mount(tester);
    await start(tester);
    final id = input.starts.single;
    input.emit(id, SpeechEventKind.partial, text: '正在识别');
    await tester.pump();
    await tester.tap(keyboard);
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('voice-target-cancel')));
    await tester.pumpAndSettle();
    input.emit(id, SpeechEventKind.finalResult, text: '已经放弃的内容');
    await tester.pump(const Duration(seconds: 3));
    expect(input.cancels, [id]);
    expect(text.text, isEmpty);
    expect(sent, isEmpty);
    expect(focus.hasFocus, isFalse);
  });

  testWidgets('提交中按系统返回只停止当前请求一次', (tester) async {
    var cancels = 0;
    final pending = Completer<bool>();
    await mount(tester, pending: pending, onCancel: () => cancels++);
    await start(tester);
    input.emit(input.starts.single, SpeechEventKind.finalResult, text: '正在提交');
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump();
    expect(sent, hasLength(1));
    expect(await tester.binding.handlePopRoute(), isTrue);
    await tester.pumpAndSettle();
    expect(cancels, 1);
    pending.complete(false);
    await tester.pumpAndSettle();
    expect(cancels, 1);
    expect(sent, hasLength(1));
    expect(text.text, isEmpty);
    expect(find.byKey(const ValueKey('voice-live-panel')), findsNothing);
  });

  testWidgets('switch to keyboard preserves transcript and cancels auto-send', (
    tester,
  ) async {
    await mount(tester);
    await start(tester);
    input.emit(input.starts.single, SpeechEventKind.finalResult, text: '可编辑草稿');
    await tester.pump();
    await tester.tap(keyboard);
    await tester.pump(const Duration(seconds: 3));
    expect(text.text, '可编辑草稿');
    expect(sent, isEmpty);
    expect(find.byType(TextField), findsOneWidget);
    noModal();
  });
  for (final preview in ['', '来电前']) {
    testWidgets('手势被系统打断后收完尾音，只保留完整草稿，前缀「$preview」', (tester) async {
      await mount(tester);
      final gesture = await tester.startGesture(tester.getCenter(voice));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pumpAndSettle();
      final id = input.starts.single;
      if (preview.isNotEmpty) {
        input.emit(id, SpeechEventKind.partial, text: preview);
      }
      await tester.pump();
      await gesture.cancel();
      await tester.pump();
      expect(input.stops, [id]);
      expect(input.cancels, isEmpty);
      input.emit(id, SpeechEventKind.finalResult, text: '来电前说完了最后一句');
      await tester.pump();
      await tester.pump();
      expect(find.text(strings.voiceInterruptedDraft), findsOneWidget);
      await tester.pump(const Duration(seconds: 4));
      expect(text.text, '来电前说完了最后一句');
      expect(focus.hasFocus, isFalse);
      expect(sent, isEmpty);
      expect(input.cancels, [id]);
      noModal();
    });
  }

  testWidgets('中断后无法获得尾音时尽快恢复已识别的草稿，过期结果不覆盖编辑', (tester) async {
    await mount(tester);
    final gesture = await tester.startGesture(tester.getCenter(voice));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
    final id = input.starts.single;
    input.emit(id, SpeechEventKind.partial, text: '来电前已说的话');
    await tester.pump();
    await gesture.cancel();
    await tester.pump();
    expect(input.stops, [id]);
    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    expect(text.text, '来电前已说的话');
    expect(find.text(strings.voiceInterruptedDraft), findsOneWidget);
    expect(input.cancels, [id]);
    text.text = '我自己改好了';
    input.emit(id, SpeechEventKind.finalResult, text: '来电前的后半句');
    await tester.pump(const Duration(seconds: 4));
    expect(text.text, '我自己改好了');
    expect(sent, isEmpty);
    noModal();
  });

  testWidgets('录音被打断且没有文字时不提示已保留', (tester) async {
    await mount(tester);
    final gesture = await tester.startGesture(tester.getCenter(voice));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
    await gesture.cancel();
    await tester.pump();
    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    expect(text.text, isEmpty);
    expect(sent, isEmpty);
    expect(find.text(strings.recordingInterrupted), findsOneWidget);
    expect(find.text(strings.voiceInterruptedDraft), findsNothing);
  });

  final denial = SpeechCapabilities(
    available: true,
    authorized: false,
    locales: const [],
    onDeviceSupported: true,
  );
  const deniedPrompt = '请在系统设置中允许麦克风权限';
  final settingsAction = find.byKey(const ValueKey('toast-action'));

  Future<Completer<SpeechCapabilities>> releaseDuringPrompt(
    WidgetTester tester, {
    bool cancelled = true,
  }) async {
    final response = input.prepareGate = Completer<SpeechCapabilities>();
    final gesture = await tester.startGesture(tester.getCenter(voice));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump();
    expect(input.preparations, 1);
    if (cancelled) {
      await gesture.cancel();
    } else {
      await gesture.up();
    }
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('voice-live-panel')), findsNothing);
    return response;
  }

  for (final cancelled in [false, true]) {
    testWidgets('授权弹窗中断按住后仍提示拒绝权限，设置入口不自动录音 cancel=$cancelled', (tester) async {
      await mount(tester);
      final response = await releaseDuringPrompt(tester, cancelled: cancelled);
      response.complete(denial);
      await tester.pumpAndSettle();
      expect(find.text(deniedPrompt), findsOneWidget);
      expect(input.starts, isEmpty);
      expect(input.settingsOpenCount, 0);
      expect(settingsAction.hitTestable(), findsOneWidget);
      await tester.tap(settingsAction);
      await tester.pumpAndSettle();
      expect(input.settingsOpenCount, 1);
      expect(input.preparations, 1);
      expect(input.starts, isEmpty);
      expect(find.text(deniedPrompt), findsNothing);
      expect(sent, isEmpty);
    });
  }

  testWidgets('第一次授权迟到时只保留当前的录音反馈', (tester) async {
    await mount(tester);
    final response = await releaseDuringPrompt(tester);
    input.prepareGate = null;
    await start(tester);
    response.complete(denial);
    await tester.pump();
    expect(find.text(deniedPrompt), findsNothing);
    expect(settingsAction, findsNothing);
    expect(input.starts, hasLength(1));
    await tester.tap(find.byKey(const ValueKey('voice-target-cancel')));
    await tester.pumpAndSettle();
    expect(sent, isEmpty);
  });

  testWidgets('未授权的旧录音不会跨会话提示，即使切回原会话', (tester) async {
    await mount(tester);
    final response = await releaseDuringPrompt(tester);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(ChatInputBar)),
      listen: false,
    );
    container.read(currentSessionIdProvider.notifier).state = 'different';
    container.read(currentSessionIdProvider.notifier).state = null;
    response.complete(denial);
    await tester.pumpAndSettle();
    expect(find.text(deniedPrompt), findsNothing);
    expect(settingsAction, findsNothing);
    expect(input.starts, isEmpty);
  });

  testWidgets('再次录音时收起上一条权限设置入口', (tester) async {
    await mount(tester);
    final response = await releaseDuringPrompt(tester);
    response.complete(denial);
    await tester.pumpAndSettle();
    expect(settingsAction, findsOneWidget);
    input.prepareGate = null;
    final gesture = await tester.startGesture(tester.getCenter(voice));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump();
    expect(input.starts, hasLength(1));
    expect(settingsAction, findsNothing);
    await gesture.cancel();
    await tester.pumpAndSettle();
    expect(sent, isEmpty);
  });

  for (final error in [
    SpeechFailureCode.interrupted,
    SpeechFailureCode.permissionDenied,
  ]) {
    testWidgets('只在原生层明确拒绝时显示系统设置入口 $error', (tester) async {
      await mount(tester);
      final response = await releaseDuringPrompt(tester);
      response.completeError(SpeechFailure(error));
      await tester.pumpAndSettle();
      expect(
        settingsAction,
        error == SpeechFailureCode.permissionDenied
            ? findsOneWidget
            : findsNothing,
      );
      expect(input.starts, isEmpty);
      expect(tester.takeException(), isNull);
    });
  }

  for (final cancel in [true, false]) {
    testWidgets('准备语音期间松手后保留空间不足提示，系统中断为 $cancel', (tester) async {
      await mount(tester);
      final response = await releaseDuringPrompt(tester, cancelled: cancel);
      response.completeError(const SpeechFailure(SpeechFailureCode.storage));
      await tester.pumpAndSettle();
      expect(
        find.text(strings.storageIsFullOrUnavailableFreeUp),
        findsOneWidget,
      );
      expect(settingsAction, findsNothing);
      expect(input.starts, isEmpty);
      expect(sent, isEmpty);
      await tester.pump(const Duration(seconds: 5));
    });
  }

  testWidgets('松手后收到复制失败，仅显示通用提示，隐藏内部路径', (tester) async {
    await mount(tester);
    final response = await releaseDuringPrompt(tester, cancelled: false);
    response.completeError(
      PlatformException(code: 'copy_failed', message: 'private/local-path'),
    );
    await tester.pumpAndSettle();
    expect(find.text(strings.voiceInputUnavailable), findsOneWidget);
    expect(find.textContaining('local-path'), findsNothing);
    expect(settingsAction, findsNothing);
    expect(input.starts, isEmpty);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('平台不可用时不提示用户更改权限', (tester) async {
    await mount(tester);
    final response = await releaseDuringPrompt(tester);
    response.complete(
      SpeechCapabilities(
        available: false,
        authorized: false,
        locales: const [],
        onDeviceSupported: false,
      ),
    );
    await tester.pumpAndSettle();
    expect(settingsAction, findsNothing);
    expect(input.starts, isEmpty);
  });

  testWidgets('旧授权提示不能出现在已卸载的页面', (tester) async {
    await mount(tester);
    final response = await releaseDuringPrompt(tester);
    await tester.pumpWidget(const SizedBox.shrink());
    response.complete(denial);
    await tester.pumpAndSettle();
    expect(input.starts, isEmpty);
    expect(input.settingsOpenCount, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('系统设置无法打开时使用安全的麦克风权限说明', (tester) async {
    input.capabilities = denial;
    input.settingsFailure = StateError('platform-private-detail');
    await mount(tester);
    await start(tester);
    expect(find.text(deniedPrompt), findsOneWidget);
    await tester.tap(settingsAction);
    await tester.pumpAndSettle();
    expect(input.settingsOpenCount, 1);
    expect(find.textContaining('platform-private-detail'), findsNothing);
    expect(find.text(deniedPrompt), findsOneWidget);
    expect(settingsAction, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'permission failure shows one toast and immediately restores input',
    (tester) async {
      input.capabilities = SpeechCapabilities(
        available: true,
        authorized: false,
        locales: [],
        onDeviceSupported: true,
      );
      await mount(tester);
      await start(tester);
      expect(input.starts, isEmpty);
      expect(find.text('请在系统设置中允许麦克风权限'), findsOneWidget);
      expect(find.text('按住说话'), findsOneWidget);
      noModal();
    },
  );
  testWidgets('no result shows a toast without a retry panel', (tester) async {
    await mount(tester);
    await start(tester);
    input.emit(
      input.starts.single,
      SpeechEventKind.error,
      error: SpeechFailureCode.noResult,
    );
    await tester.pumpAndSettle();
    expect(find.text('没有听清，请再说一次'), findsOneWidget);
    expect(find.text('按住说话'), findsOneWidget);
    noModal();
    // A new user gesture can record again after the failure.
    await start(tester);
    expect(input.starts, hasLength(2));
    await tester.tap(find.byTooltip('取消语音输入'));
    await tester.pumpAndSettle();
  });
  testWidgets(
    'no network callback is required when the cancellation window ends',
    (tester) async {
      final blocked = Completer<Object?>();
      final messenger = tester.binding.defaultBinaryMessenger;
      const route = MethodChannel('dev.fluttercommunity.plus/connectivity');
      messenger.setMockMethodCallHandler(route, (_) => blocked.future);
      addTearDown(() {
        blocked.complete(['none']);
        messenger.setMockMethodCallHandler(route, null);
      });
      await mount(tester);
      await start(tester);
      input.emit(
        input.starts.single,
        SpeechEventKind.finalResult,
        text: '不等待预检',
      );
      await tester.pump(const Duration(milliseconds: 499));
      expect(sent, isEmpty);
      await tester.pump(const Duration(milliseconds: 1));
      expect(sent, [('不等待预检', input.starts.single)]);
      await tester.pumpAndSettle();
    },
  );
  testWidgets(
    'changing foreground state after handoff does not stop an accepted request',
    (tester) async {
      final pending = Completer<bool>();
      var cancelled = 0;
      await mount(tester, pending: pending, onCancel: () => cancelled++);
      await start(tester);
      input.emit(
        input.starts.single,
        SpeechEventKind.finalResult,
        text: '已经提交',
      );
      await tester.pump(const Duration(seconds: 2));
      expect(sent, hasLength(1));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      pending.complete(true);
      await tester.pumpAndSettle();
      expect(cancelled, 0);
      expect(sent, hasLength(1));
      expect(text.text, isEmpty);
    },
  );
  testWidgets(
    'a submitted recording can no longer be turned back into an editable draft',
    (tester) async {
      final pending = Completer<bool>();
      var cancelled = 0;
      await mount(tester, pending: pending, onCancel: () => cancelled++);
      await start(tester);
      final edit = find.byKey(const ValueKey('voice-target-revise'));
      input.emit(
        input.starts.single,
        SpeechEventKind.finalResult,
        text: '确认发送',
      );
      await tester.pump();
      final point = tester.getCenter(edit);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
      expect(sent, hasLength(1));
      await tester.tapAt(point);
      await tester.pump();
      expect(cancelled, 0);
      expect(text.text, isEmpty);
      expect(focus.hasFocus, isFalse);
      expect(find.text('编辑'), findsNothing);
      expect(find.byTooltip('切换键盘'), findsNothing);
      pending.complete(true);
      await tester.pumpAndSettle();
      expect(sent, hasLength(1));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('a reported offline route does not block the local commit', (
    tester,
  ) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    const route = MethodChannel('dev.fluttercommunity.plus/connectivity');
    messenger.setMockMethodCallHandler(route, (_) async => ['none']);
    addTearDown(() => messenger.setMockMethodCallHandler(route, null));
    await mount(tester);
    await start(tester);
    input.emit(input.starts.single, SpeechEventKind.finalResult, text: '离线草稿');
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    // 网络预检在部分 ROM 上误报 none：不再拦截，照常提交，
    // 真实网络错误由请求层处理。
    expect(sent, [('离线草稿', input.starts.single)]);
    expect(find.text('按住说话'), findsOneWidget);
    noModal();
  });
  testWidgets('background cancels pending send and retains text', (
    tester,
  ) async {
    await mount(tester);
    await start(tester);
    input.emit(input.starts.single, SpeechEventKind.finalResult, text: '中断草稿');
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump(const Duration(seconds: 3));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    expect(sent, isEmpty);
    expect(text.text, '中断草稿');
    noModal();
  });
  testWidgets(
    'diagnostics only inspects without recording or requesting permission',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [speechInputProvider.overrideWithValue(input)],
          child: MaterialApp(
            theme: AppTheme.light,
            home: const Scaffold(body: SpeechDiagnosticsSheet()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('识别服务：可用'), findsOneWidget);
      expect(input.inspections, 1);
      expect(input.preparations, 0);
      expect(input.starts, isEmpty);
    },
  );
}
