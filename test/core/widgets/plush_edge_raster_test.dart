import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/core/widgets/app_button.dart';
import 'package:towork/domain/settings/appearance_skin.dart';
import 'package:towork/theme/app_theme.dart';

void main() {
  for (final pixelRatio in [1.0, 3.0]) {
    testWidgets(
      'Winter Plush changes only button exterior pixels at ${pixelRatio}x',
      (tester) async {
        final capture =
            pixelRatio == 3 &&
            const bool.fromEnvironment('TOWORK_CAPTURE_SKIN');
        if (capture) {
          await tester.runAsync(() async {
            final font = FontLoader('Inter')
              ..addFont(rootBundle.load('assets/fonts/Inter-SemiBold.ttf'));
            await font.load();
          });
        }
        const scene = ValueKey('skin-raster-scene');
        final sceneFinder = find.byKey(scene);

        Future<(ui.Image, Rect)> render(AppearanceSkin skin) async {
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.lightFor(skin),
              themeAnimationDuration: Duration.zero,
              home: Scaffold(
                body: Center(
                  child: RepaintBoundary(
                    key: scene,
                    child: ColoredBox(
                      color: AppTheme.light.scaffoldBackgroundColor,
                      child: SizedBox(
                        width: 310,
                        height: 86,
                        child: Center(
                          child: SizedBox(
                            width: 230,
                            child: AppButton(
                              label: 'Add task',
                              onPressed: () {},
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          final rect = tester
              .getRect(find.byType(AppButton))
              .shift(-tester.getTopLeft(sceneFinder));
          final boundary = tester.renderObject<RenderRepaintBoundary>(
            sceneFinder,
          );
          final image = await tester.runAsync(
            () => boundary.toImage(pixelRatio: pixelRatio),
          );
          return (image!, rect);
        }

        final (base, baseRect) = await render(AppearanceSkin.standard);
        final (winter, winterRect) = await render(AppearanceSkin.winterPlush);
        addTearDown(base.dispose);
        addTearDown(winter.dispose);
        expect(baseRect, winterRect);
        expect(base.width, winter.width);
        expect(base.height, winter.height);

        final changedCount = await tester.runAsync(() async {
          final a = (await base.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          ))!;
          final b = (await winter.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          ))!;
          const contour = RoundedSuperellipseBorder(
            borderRadius: BorderRadius.all(Radius.circular(999)),
          );
          final outer = contour.getOuterPath(baseRect.inflate(5.1));
          final inner = contour.getOuterPath(baseRect);
          var changed = 0;
          for (var y = 0; y < base.height; y++) {
            for (var x = 0; x < base.width; x++) {
              final i = (y * base.width + x) * 4;
              if (a.getUint32(i) == b.getUint32(i)) continue;
              final point = Offset(
                (x + .5) / pixelRatio,
                (y + .5) / pixelRatio,
              );
              expect(
                outer.contains(point) && !inner.contains(point),
                isTrue,
                reason: 'Unexpected change away from the contour: $point',
              );
              changed++;
            }
          }
          if (capture) {
            final recorder = ui.PictureRecorder();
            final canvas = Canvas(recorder);
            canvas.drawImage(base, Offset.zero, Paint());
            canvas.drawImage(winter, Offset(base.width.toDouble(), 0), Paint());
            final picture = recorder.endRecording();
            final pair = await picture.toImage(base.width * 2, base.height);
            try {
              final png = (await pair.toByteData(
                format: ui.ImageByteFormat.png,
              ))!;
              final output = File(
                'screenshots/foundation/winter-plush-outward-comparison.png',
              );
              await output.parent.create(recursive: true);
              await output.writeAsBytes(png.buffer.asUint8List());
              debugPrint(
                'Same-size capture: $changed contour pixels per sample.',
              );
            } finally {
              pair.dispose();
              picture.dispose();
            }
          }
          return changed;
        });
        expect(changedCount, greaterThan(0));
        expect(changedCount, lessThan(base.width * base.height * .07));
      },
    );
  }
}
