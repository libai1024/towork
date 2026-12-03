import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/speech_provider.dart';
import 'package:towork/core/widgets/felt_face.dart';
import 'package:towork/core/widgets/plush_edge.dart';
import 'package:towork/core/widgets/quick_assist_felt_face.dart';
import 'package:towork/domain/models/chat.dart';
import 'package:towork/domain/settings/appearance_skin.dart';
import 'package:towork/features/chat/widgets/chat_header.dart';
import 'package:towork/features/chat/widgets/chat_input_bar.dart';
import 'package:towork/features/chat/widgets/chat_messages.dart';
import 'package:towork/l10n/strings.dart';
import 'package:towork/theme/app_theme.dart';

void main() {
  for (final compact in [false, true]) {
    testWidgets(
      'existing chat surfaces share measured styling in both Winter schemes ($compact)',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = compact
            ? const Size(390, 844)
            : const Size(1440, 850);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.runAsync(() async {
          await ReferenceFelt.forBrightness(Brightness.dark);
          await ReferenceFelt.forBrightness(Brightness.light);
        });
        expect(ReferenceFelt.readyFor(Brightness.dark), isNotNull);
        expect(ReferenceFelt.readyFor(Brightness.light), isNotNull);
        final text = TextEditingController();
        final focus = FocusNode();
        addTearDown(text.dispose);
        addTearDown(focus.dispose);
        var searches = 0;
        final arrival = ChatMessage(
          id: 'example-msg',
          sessionId: 'example',
          role: ChatRole.user,
          type: ChatMessageType.text,
          content: 'Sent sample',
          createdAt: DateTime(2026),
        );
        Future<void> mount(
          AppearanceSkin skin, {
          bool dark = true,
          bool reduce = false,
          bool contrast = false,
          bool home = true,
        }) async {
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                prefetchOfflineSpeechProvider.overrideWithValue(() {}),
              ],
              child: MaterialApp(
                theme: dark ? AppTheme.darkFor(skin) : AppTheme.lightFor(skin),
                themeAnimationDuration: Duration.zero,
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                locale: const Locale('en'),
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(
                    context,
                  ).copyWith(disableAnimations: reduce, highContrast: contrast),
                  child: PlushEdgeScope(quietInwardEdges: home, child: child!),
                ),
                home: Scaffold(
                  body: Column(
                    children: [
                      ChatHeader(
                        desktop: !compact,
                        onMenu: () {},
                        onSearch: () => searches++,
                        onOverview: () {},
                        onNew: () {},
                      ),
                      UserBubble(message: arrival),
                      const Spacer(),
                      Padding(
                        padding: const EdgeInsets.all(12),
                        child: ChatInputBar(
                          controller: text,
                          focusNode: focus,
                          isGenerating: false,
                          mobile: compact,
                          onSend: () {},
                          onStop: () {},
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
        }

        final header = find.byKey(const ValueKey('chat-header-glass'));
        final composer = find.byKey(const ValueKey('chat-composer'));
        final bubble = find.byType(UserBubble);
        PlushEdge fringe(Finder surface) => tester.widget<PlushEdge>(
          find.descendant(
            of: surface,
            matching: find.byWidgetPredicate(
              (widget) => widget is PlushEdge && widget.materialInk != null,
            ),
          ),
        );
        List<Rect> geometry() =>
            [header, composer, bubble].map(tester.getRect).toList();

        await mount(AppearanceSkin.standard);
        final original = geometry();
        for (final surface in [header, composer]) {
          expect(fringe(surface).ink, isNull);
        }
        bool fabricOn(Finder surface) => find
            .descendant(
              of: surface,
              matching: find.byWidgetPredicate(
                (widget) =>
                    widget is CustomPaint && widget.painter is FeltFacePainter,
              ),
            )
            .evaluate()
            .isNotEmpty;
        final generic = find.byWidgetPredicate(
          (widget) =>
              widget is PlushEdge &&
              widget.materialInk == null &&
              widget.placement == PlushPlacement.inside &&
              widget.ink != null,
        );
        expect(fabricOn(header), isFalse);
        expect(fabricOn(composer), isFalse);
        await mount(AppearanceSkin.winterPlush);
        expect(fabricOn(header), isTrue);
        expect(fabricOn(composer), isTrue);
        expect(
          fringe(composer).materialLoft,
          greaterThan(fringe(header).materialLoft),
        );
        expect(generic, findsNothing);
        expect(
          geometry().last.size.width,
          greaterThanOrEqualTo(original.last.size.width),
        );
        if (!compact) {
          expect(
            tester.getSize(header).height,
            greaterThan(original.first.height),
          );
          expect(
            tester.getSize(composer).height,
            greaterThan(original[1].height),
          );
        }
        expect(
          find.descendant(of: bubble, matching: find.byType(PlushEdge)),
          findsNothing,
        );
        for (final surface in [header, composer]) {
          expect(fringe(surface).ink, isNotNull);
          expect(fringe(surface).placement, PlushPlacement.outside);
        }

        final button = find
            .descendant(of: header, matching: find.byType(IconButton))
            .first;
        final hold = await tester.startGesture(tester.getCenter(button));
        await tester.pump(const Duration(milliseconds: 100));
        expect(fringe(header).interaction?.pressed, isTrue);
        await hold.up();
        await tester.pumpAndSettle();
        expect(searches, 1);
        expect(fringe(header).interaction?.pressed, isFalse);

        await tester.tap(find.byKey(const ValueKey('switch-to-keyboard')));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), 'a live draft');
        final editable = tester.state<EditableTextState>(
          find.byType(EditableText),
        );
        expect(focus.hasFocus, isTrue);
        await mount(AppearanceSkin.winterPlush, reduce: true);
        expect(fringe(composer).ink, isNotNull);
        expect(fringe(composer).interaction, isNull);
        expect(
          tester.state<EditableTextState>(find.byType(EditableText)),
          same(editable),
        );
        expect(text.text, 'a live draft');

        await mount(AppearanceSkin.winterPlush, contrast: true);
        expect(fringe(header).ink, isNull);
        expect(fringe(composer).ink, isNull);
        await mount(AppearanceSkin.winterPlush, home: false);
        expect(fabricOn(composer), isFalse);
        expect(fringe(composer).materialTexture, isNull);
        expect(fringe(composer).materialLoft, 9.6);
        expect(generic, findsWidgets);
        expect(
          find.descendant(
            of: composer,
            matching: find.byWidgetPredicate(
              (widget) =>
                  widget is CustomPaint &&
                  widget.painter is QuickAssistFeltFacePainter,
            ),
          ),
          findsOneWidget,
        );
        expect(text.text, 'a live draft');
        await mount(AppearanceSkin.winterPlush, dark: false);
        expect(fabricOn(header), isTrue);
        expect(fabricOn(composer), isTrue);
        expect(generic, findsNothing);
        expect(
          fringe(composer).materialTexture,
          same(ReferenceFelt.readyFor(Brightness.light)!.edge),
        );
        expect(fringe(composer).ink, isNotNull);
        expect(
          tester.state<EditableTextState>(find.byType(EditableText)),
          same(editable),
        );
        expect(text.text, 'a live draft');
        expect(
          find.descendant(of: bubble, matching: find.byType(PlushEdge)),
          findsNothing,
        );
        await mount(AppearanceSkin.winterPlush, dark: false, home: false);
        expect(fabricOn(composer), isFalse);
        expect(fringe(composer).ink, isNull);
        expect(generic, findsWidgets);
      },
    );
  }
}
