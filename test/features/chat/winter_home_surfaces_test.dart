import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/app_preferences_provider.dart';
import 'package:towork/app/appearance_skin_provider.dart';
import 'package:towork/app/speech_provider.dart';
import 'package:towork/core/widgets/felt_face.dart';
import 'package:towork/core/widgets/plush_edge.dart';
import 'package:towork/domain/settings/app_preferences.dart';
import 'package:towork/domain/settings/appearance_skin.dart';
import 'package:towork/domain/speech/speech_input.dart';
import 'package:towork/features/chat/widgets/voice_input_surface.dart';
import 'package:towork/features/chat/widgets/winter_recording.dart';
import 'package:towork/l10n/strings.dart';
import 'package:towork/main.dart';
import 'package:towork/theme/app_colors.dart';
import 'package:towork/theme/winter_home_palette.dart';

import '../../support/free/fake_speech.dart';

const stage = ValueKey('winter-home-scene');

Future<void> mount(
  WidgetTester tester,
  Size size,
  Brightness brightness, {
  FakeSpeechInput? input,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  await tester.runAsync(() => ReferenceFelt.forBrightness(brightness));
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        currentAppearanceSkinProvider.overrideWithValue(
          AppearanceSkin.winterPlush,
        ),
        appPreferencesSnapshotProvider.overrideWith(
          (_) => AppPreferences(theme: brightness.name, language: 'zh'),
        ),
        prefetchOfflineSpeechProvider.overrideWithValue(() {}),
        if (input != null) ...[speechInputProvider.overrideWithValue(input)],
      ],
      child: const RepaintBoundary(key: stage, child: ToWorkApp()),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  final composer = find.byKey(const ValueKey('chat-composer'));
  final voice = find.byType(VoicePrompt);
  final menu = find.byKey(const ValueKey('chat-header-menu'));
  final rail = find.byKey(const ValueKey('chat-header-glass'));
  final sidebar = find.byKey(const ValueKey('sidebar-home-toolbar'));

  void expectFelt(WidgetTester tester, Finder target) {
    final fringe = tester.widget<PlushEdge>(
      find.descendant(
        of: target,
        matching: find.byWidgetPredicate(
          (widget) => widget is PlushEdge && widget.materialTexture != null,
        ),
      ),
    );
    expect(fringe.ink, isNotNull);
    expect(fringe.placement, PlushPlacement.outside);
  }

  for (final brightness in Brightness.values) {
    testWidgets(
      'recording follows the original slide zones in ${brightness.name}',
      (tester) async {
        final input = FakeSpeechInput();
        addTearDown(input.bus.close);
        await mount(tester, const Size(390, 844), brightness, input: input);
        final hold = await tester.startGesture(tester.getCenter(voice));
        await tester.pump(const Duration(milliseconds: 600));
        await tester.pumpAndSettle();
        final cancel = find.byKey(const ValueKey('winter-cancel-wing'));
        final edit = find.byKey(const ValueKey('winter-edit-wing'));
        for (final surface in [
          cancel,
          edit,
          find.byKey(const ValueKey('winter-recording-base')),
        ]) {
          expectFelt(tester, surface);
        }
        final left = tester.getCenter(
          find.byKey(const ValueKey('voice-target-cancel')),
        );
        final right = tester.getCenter(
          find.byKey(const ValueKey('voice-target-revise')),
        );
        final words = List.filled(10, '明天下午开会').join('，');
        input.emit(input.starts.single, SpeechEventKind.partial, text: words);
        await tester.pumpAndSettle();
        final live = find.byKey(const ValueKey('voice-live-text'));
        final colors = AppColors.of(tester.element(live));
        final light = brightness == Brightness.light;
        void checkTranscript({bool cancelling = false}) {
          final plate = tester.widget<RecordingSurface>(
            find.ancestor(of: live, matching: find.byType(RecordingSurface)),
          );
          final ink = tester.widget<Text>(live).style!.color!;
          final background = plate.color!;
          if (cancelling) {
            expect(background, colors.overdueSurface);
            expect(ink, colors.overdueForeground);
          } else if (light) {
            final palette = WinterHomePalette.light;
            expect(background, palette.composer);
            expect(
              ink,
              Color.lerp(colors.labelPrimary, palette.secondary, .32),
            );
          } else {
            expect(background, WinterHomePalette.dark.rail);
            expect(ink, colors.labelPrimary);
          }
          final a = ink.computeLuminance() + .05;
          final b = background.computeLuminance() + .05;
          expect(a > b ? a / b : b / a, greaterThan(4.5));
        }

        void checkWing(Finder wing, String target) {
          final label = tester.widget<Text>(
            find.descendant(
              of: find.byKey(ValueKey(target)),
              matching: find.byType(Text),
            ),
          );
          final ink = label.style!.color!.computeLuminance() + .05;
          final face = tester
              .widgetList<DecoratedBox>(
                find.descendant(of: wing, matching: find.byType(DecoratedBox)),
              )
              .map((box) => box.decoration)
              .whereType<ShapeDecoration>()
              .firstWhere((shape) => shape.gradient != null);
          for (final color in face.gradient!.colors) {
            final b = color.computeLuminance() + .05;
            expect(ink > b ? ink / b : b / ink, greaterThanOrEqualTo(4.5));
          }
        }

        checkTranscript();
        await hold.moveTo(left);
        await tester.pumpAndSettle();
        checkTranscript(cancelling: true);
        checkWing(cancel, 'voice-target-cancel');
        expect(
          tester.widget<RecordingSurface>(cancel).interaction.pressed,
          isTrue,
        );
        expect(find.text('松开取消'), findsOneWidget);
        await hold.moveTo(right);
        await tester.pumpAndSettle();
        checkTranscript();
        expect(
          tester.widget<RecordingSurface>(cancel).interaction.pressed,
          isFalse,
        );
        expect(
          tester.widget<RecordingSurface>(edit).interaction.pressed,
          isTrue,
        );
        checkWing(edit, 'voice-target-revise');
        expect(find.text('松开编辑'), findsOneWidget);
        await hold.up();
        await tester.pump();
        input.emit(
          input.starts.single,
          SpeechEventKind.finalResult,
          text: words,
        );
        await tester.pumpAndSettle();
        expect(find.byType(WinterRecordingBackdrop), findsNothing);
        final field = find.byKey(const ValueKey('chat-text-input'));
        expect(tester.widget<TextField>(field).controller!.text, words);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'phone shows both rails and an unclipped composer in ${brightness.name}',
      (tester) async {
        await mount(tester, const Size(320, 640), brightness);
        for (final surface in [menu, rail, composer]) {
          expectFelt(tester, surface);
        }
        expect(
          tester.getSize(find.byKey(const ValueKey('voice-input'))).height,
          greaterThanOrEqualTo(48),
        );
        expect(
          tester.getRect(composer).contains(tester.getCenter(voice)),
          isTrue,
        );
        expect(tester.getRect(menu).right, lessThan(tester.getRect(rail).left));

        for (final action in ['add-attachment', 'switch-to-keyboard']) {
          final button = find.byKey(ValueKey(action));
          expect(tester.getSize(button).shortestSide, greaterThanOrEqualTo(48));
          final discs = tester
              .widgetList<DecoratedBox>(
                find.descendant(
                  of: button,
                  matching: find.byType(DecoratedBox),
                ),
              )
              .map((e) => e.decoration)
              .whereType<BoxDecoration>()
              .where((d) => d.shape == BoxShape.circle);
          expect(discs.single.color, Colors.transparent);
        }
        // The greeting used to clip all pile above the face, leaving only a
        // uniform shadow along the flat middle of its upper rim.
        final rect = tester.getRect(composer);
        final boundary = tester.renderObject<RenderRepaintBoundary>(
          find.byKey(stage),
        );
        final tones = await tester.runAsync(() async {
          final image = await boundary.toImage(pixelRatio: 2);
          try {
            final data = (await image.toByteData(
              format: ui.ImageByteFormat.rawRgba,
            ))!;
            final y = ((rect.top - 3) * 2).round();
            return {
              for (
                var x = (rect.center.dx * 2).round() - 120;
                x < rect.center.dx * 2 + 120;
                x++
              )
                data.getUint32((y * image.width + x) * 4),
            };
          } finally {
            image.dispose();
          }
        });
        expect(tones!.length, greaterThan(5));

        await tester.tap(find.byKey(const ValueKey('switch-to-keyboard')));
        await tester.pumpAndSettle();
        expect(voice, findsNothing);
        final field = find.byKey(const ValueKey('chat-text-input'));
        await tester.enterText(field, '未发送的草稿');
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pumpAndSettle();
        await tester.tap(menu);
        await tester.pumpAndSettle();
        expectFelt(tester, find.byKey(const ValueKey('sidebar-profile')));
        expectFelt(
          tester,
          find.byKey(const ValueKey('sidebar-new-conversation')),
        );
        await tester.tapAt(const Offset(314, 300));
        await tester.pumpAndSettle();
        expect(tester.widget<TextField>(field).controller!.text, '未发送的草稿');
        expect(voice, findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('desktop keeps the left toolbar when the sidebar collapses', (
    tester,
  ) async {
    await mount(tester, const Size(1440, 900), Brightness.dark);
    final copy = tester.element(rail).strings;
    for (final toggle in [copy.collapseSidebar, copy.expandSidebar]) {
      for (final surface in [sidebar, rail, composer]) {
        expectFelt(tester, surface);
      }
      expect(voice, findsOneWidget);
      await tester.tap(find.byTooltip(toggle));
      await tester.pumpAndSettle();
    }
    expect(find.byTooltip(copy.collapseSidebar), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
