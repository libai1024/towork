import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/core/widgets/app_button.dart';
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
                  for (final skin in AppearanceSkin.values)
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
}
