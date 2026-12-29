import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/core/widgets/app_button.dart';
import 'package:towork/core/widgets/mobile_sidebar_reveal.dart';
import 'package:towork/core/widgets/plush_edge.dart';
import 'package:towork/features/chat/widgets/chat_header.dart';
import 'package:towork/l10n/strings.dart';
import 'package:towork/domain/settings/appearance_skin.dart';
import 'package:towork/theme/app_theme.dart';

void main() {
  testWidgets('exterior fleece avoids tight neighbors and bounded clips', (
    tester,
  ) async {
    const stage = ValueKey('clearance');
    const occupied = ValueKey('occupied');
    const viewport = ValueKey('viewport');
    const ratio = 3.0;
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: Center(
            child: RepaintBoundary(
              key: stage,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final skin in [
                    AppearanceSkin.standard,
                    AppearanceSkin.winterPlush,
                  ])
                    Theme(
                      data: AppTheme.lightFor(skin),
                      child: ColoredBox(
                        color: AppTheme.light.scaffoldBackgroundColor,
                        child: SizedBox(
                          width: 270,
                          height: 80,
                          child: Center(
                            child: ClipRect(
                              key: viewport,
                              child: Padding(
                                padding: const EdgeInsets.only(
                                  top: 2,
                                  bottom: 6,
                                  right: 8,
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    SizedBox(
                                      key: occupied,
                                      width: 38,
                                      height: 44,
                                      child: ColoredBox(
                                        color: AppTheme.light.colorScheme.error,
                                      ),
                                    ),
                                    const SizedBox(width: 1.5),
                                    SizedBox(
                                      width: 135,
                                      child: AppButton(
                                        label: 'Add task',
                                        onPressed: () {},
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final scene = find.byKey(stage);
    final origin = tester.getTopLeft(scene);
    final area = tester.getRect(find.byKey(occupied).first).shift(-origin);
    final clip = tester.getRect(find.byKey(viewport).first).shift(-origin);
    final button = tester.getRect(find.byType(AppButton).first).shift(-origin);
    final boundary = tester.renderObject<RenderRepaintBoundary>(scene);
    final result = await tester.runAsync(() async {
      final frame = await boundary.toImage(pixelRatio: ratio);
      try {
        final bytes = (await frame.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!;
        final half = frame.width ~/ 2;
        var free = 0;
        for (var y = 0; y < frame.height; y++) {
          for (var x = 0; x < half; x++) {
            final at = Offset((x + .5) / ratio, (y + .5) / ratio);
            final i = (y * frame.width + x) * 4;
            if (bytes.getUint32(i) == bytes.getUint32(i + half * 4)) continue;
            // The first sibling was painted beneath the button's layer,
            // so it would be tinted if the clearance mask were absent.
            expect(area.contains(at), isFalse, reason: 'Neighbor touched: $at');
            expect(clip.contains(at), isTrue, reason: 'Escaped clip: $at');
            if (at.dx > button.right) free++;
          }
        }
        return free;
      } finally {
        frame.dispose();
      }
    });
    expect(
      result,
      greaterThan(100),
      reason: 'Clear edge should still be fuzzy',
    );
  });

  testWidgets(
    'mobile Winter rail paints through its pure sidebar hit overlay',
    (tester) async {
      const stage = ValueKey('mobile-rail-stage');
      const width = 402.0;
      const ratio = 3.0;
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(width, 840);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      var opens = 0;
      Future<ui.Image> draw(AppearanceSkin skin) async {
        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('en'),
            theme: AppTheme.darkFor(skin),
            themeAnimationDuration: Duration.zero,
            home: PlushEdgeScope(
              quietInwardEdges: true,
              child: RepaintBoundary(
                key: stage,
                child: MobileSidebarReveal(
                  sidebar: const ColoredBox(color: Colors.blue),
                  endSidebar: const ColoredBox(color: Colors.green),
                  child: Scaffold(
                    backgroundColor: const Color(0xff19191c),
                    body: Padding(
                      padding: const EdgeInsets.only(top: 36),
                      child: Column(
                        children: [
                          ChatHeader(
                            desktop: false,
                            onMenu: () {},
                            onSearch: () {},
                            onOverview: () => opens++,
                            onNew: () {},
                            onOptions: () => opens++,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final boundary = tester.renderObject<RenderRepaintBoundary>(
          find.byKey(stage),
        );
        return (await tester.runAsync(
          () => boundary.toImage(pixelRatio: ratio),
        ))!;
      }

      final standard = await draw(AppearanceSkin.standard);
      addTearDown(standard.dispose);
      // The first frame can precede asynchronous decoding of device assets.
      final interim = await draw(AppearanceSkin.winterPlush);
      interim.dispose();
      final winter = await draw(AppearanceSkin.winterPlush);
      addTearDown(winter.dispose);
      final rail = tester.getRect(
        find.byKey(const ValueKey('chat-header-glass')),
      );
      final sweep = await tester.runAsync(() async {
        final a = (await standard.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!;
        final b = (await winter.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!;
        var left = 0, right = 0;
        for (
          var y = ((rail.top - 6) * ratio).round();
          y < (rail.top - 1) * ratio;
          y++
        ) {
          for (
            var x = ((width * .75 - 27) * ratio).round();
            x < (width * .75 + 27) * ratio;
            x++
          ) {
            final offset = (y * standard.width + x) * 4;
            if (a.getUint32(offset) == b.getUint32(offset)) continue;
            x < width * .75 * ratio ? left++ : right++;
          }
        }
        return (left: left, right: right);
      });
      expect(sweep!.left, greaterThan(90));
      expect(sweep.right, greaterThan(90));
      await tester.tap(find.byTooltip('Chat options'));
      await tester.pumpAndSettle();
      expect(opens, 1, reason: 'Swipe overlay still permits toolbar taps');
    },
  );
}
