import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/core/widgets/app_button.dart';
import 'package:towork/core/widgets/plush_edge.dart';
import 'package:towork/domain/settings/appearance_skin.dart';
import 'package:towork/theme/app_theme.dart';

const _scene = ValueKey('plush-motion-scene');
const _duration = Duration(microseconds: 33333);
const _press = 6, _release = 28, _settled = 39, _count = 53;
const _ratio = 3.0;

void main() {
  for (final reduced in [false, true]) {
    testWidgets(
      'matched button states change only exterior pixels (reduced: $reduced)',
      (tester) async {
        const save = bool.fromEnvironment('TOWORK_CAPTURE_MOTION');
        if (save) {
          await tester.runAsync(() async {
            final font = FontLoader('Inter')
              ..addFont(rootBundle.load('assets/fonts/Inter-SemiBold.ttf'));
            await font.load();
          });
        }
        final output = Directory(
          'screenshots/foundation/winter-plush-outward-motion',
        );
        if (save && !reduced) {
          await tester.runAsync(() => output.create(recursive: true));
        }
        final calls = [0, 0];
        final gestures = <TestGesture>[];
        await tester.pumpWidget(
          MaterialApp(
            home: Material(
              child: Center(
                child: RepaintBoundary(
                  key: _scene,
                  child: MediaQuery(
                    data: MediaQueryData(disableAnimations: reduced),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (var i = 0; i < 2; i++)
                          Theme(
                            data: AppTheme.lightFor(
                              i == 0
                                  ? AppearanceSkin.standard
                                  : AppearanceSkin.winterPlush,
                            ),
                            child: _Tile(onPressed: () => calls[i]++),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final scene = find.byKey(_scene);
        final base = find.byType(AppButton).first;
        final winter = find.byType(AppButton).last;
        final buttons = [base, winter];
        final sceneOrigin = tester.getTopLeft(scene);
        final box = tester.getRect(base).shift(-sceneOrigin);
        final half = tester.getSize(scene).width / 2;
        expect(
          tester.getRect(winter).shift(-sceneOrigin),
          box.translate(half, 0),
        );
        for (final button in buttons) {
          final label = find.descendant(
            of: button,
            matching: find.byWidgetPredicate(
              (widget) =>
                  widget is Semantics && widget.properties.label == 'Add task',
            ),
          );
          expect(tester.widget<Semantics>(label).properties.button, isTrue);
        }
        final painters = tester
            .widgetList<PlushEdge>(find.byType(PlushEdge))
            .toList();
        expect(painters.first.ink, isNull);
        expect(painters.last.ink, isNotNull);
        expect(painters.last.interaction == null, reduced);

        final boundary = tester.renderObject<RenderRepaintBoundary>(scene);
        final snapshots = <int, _Frame>{};
        final sampled = {
          0,
          11,
          15,
          24,
          28,
          29,
          30,
          32,
          34,
          _settled,
          _count - 1,
        };
        const contour = RoundedSuperellipseBorder(
          borderRadius: BorderRadius.all(Radius.circular(999)),
        );
        final outer = contour.getOuterPath(box.inflate(5.10));
        final interior = contour.getOuterPath(box);
        void assertExterior(_Frame frame, int index) {
          var changes = 0;
          frame.forEachSample((x, y, a, b) {
            if (a == b) return;
            changes++;
            final at = Offset((x + .5) / _ratio, (y + .5) / _ratio);
            if (interior.contains(at)) {
              fail('A/B frame $index changed an inside pixel at $at');
            }
            if (!outer.contains(at)) {
              fail('A/B frame $index changed a pixel beyond the rim at $at');
            }
          });
          expect(
            changes,
            greaterThan(1200),
            reason: 'Visible fur on frame $index',
          );
        }

        for (var i = 0; i < _count; i++) {
          if (i == _press) {
            for (final button in buttons) {
              gestures.add(
                await tester.startGesture(
                  tester.getTopLeft(button) + const Offset(54, 15),
                ),
              );
            }
          }
          if (i == _release) {
            for (final gesture in gestures) {
              await gesture.up();
            }
          }
          await tester.pump(_duration);
          final capture = !reduced && save;
          if (!sampled.contains(i) && !capture) continue;
          await tester.runAsync(() async {
            final image = await boundary.toImage(pixelRatio: _ratio);
            try {
              final raw = (await image.toByteData(
                format: ui.ImageByteFormat.rawRgba,
              ))!;
              final frame = _Frame(raw, image.width, image.height);
              assertExterior(frame, i);
              if (sampled.contains(i)) snapshots[i] = frame;
              if (capture) {
                final png = (await image.toByteData(
                  format: ui.ImageByteFormat.png,
                ))!;
                await File(
                  '${output.path}/button-${i.toString().padLeft(2, '0')}.png',
                ).writeAsBytes(png.buffer.asUint8List());
              }
            } finally {
              image.dispose();
            }
          });
        }

        expect(calls, [1, 1]);
        for (final button in buttons) {
          final target = tester.getRect(button);
          await tester.tapAt(Offset(target.center.dx, target.top - 2));
        }
        await tester.pumpAndSettle();
        expect(calls, [1, 1], reason: 'Visible fur cannot extend hit targets');
        expect(tester.getRect(base).shift(-sceneOrigin), box);
        expect(
          tester.getRect(winter).shift(-sceneOrigin),
          box.translate(half, 0),
        );
        expect(find.bySemanticsLabel(RegExp('Add task')), findsNWidgets(2));
        // Reduced motion still draws the fleece but must not deform it. The
        // default press opacity is independent, so compare full-alpha frames
        // after its release animation or examine motion on actual contact.
        final idle = snapshots[0]!;
        final returning = snapshots[32]!;
        expect(
          idle.bytes.buffer.asUint8List(),
          snapshots[_settled]!.bytes.buffer.asUint8List(),
        );
        expect(
          idle.bytes.buffer.asUint8List(),
          snapshots[_count - 1]!.bytes.buffer.asUint8List(),
        );
        var movingPixels = 0, close = 0, far = 0;
        idle.forEachSample((x, y, a, b) {
          if (returning.pixel(x, y) != a) {
            fail(
              'Default surface still changed after its press opacity settled',
            );
          }
          if (returning.pixel(x + returning.width ~/ 2, y) == b) return;
          movingPixels++;
          final distance = (x / _ratio - box.left - 54).abs();
          if (distance < 56) close++;
          if (distance > 105) far++;
        });
        if (reduced) {
          expect(movingPixels, 0);
        } else {
          expect(movingPixels, greaterThan(40));
          expect(close, greaterThan(far));
        }
        expect(tester.binding.transientCallbackCount, 0);
      },
    );
  }
  testWidgets('keyboard focus and activate keep the same original button', (
    tester,
  ) async {
    var taps = 0;
    for (final skin in AppearanceSkin.values) {
      await tester.pumpWidget(
        MaterialApp(
          key: ValueKey(skin),
          theme: AppTheme.lightFor(skin),
          home: Scaffold(
            body: Center(
              child: AppButton(label: 'Confirm', onPressed: () => taps++),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final button = find.byType(AppButton);
      final bounds = tester.getRect(button);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      final edge = tester.widget<PlushEdge>(find.byType(PlushEdge));
      if (skin == AppearanceSkin.winterPlush) {
        expect(edge.interaction?.highlighted, isTrue);
      } else {
        expect(edge.ink, isNull);
        expect(edge.interaction, isNull);
      }
      expect(
        find.descendant(
          of: button,
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Container &&
                widget.foregroundDecoration is BoxDecoration &&
                (widget.foregroundDecoration! as BoxDecoration).border != null,
          ),
        ),
        findsOneWidget,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(tester.getRect(button), bounds);
    }
    expect(taps, AppearanceSkin.values.length);
  });
}

class _Frame {
  const _Frame(this.bytes, this.width, this.height);
  final ByteData bytes;
  final int width, height;
  int pixel(int x, int y) => bytes.getUint32((y * width + x) * 4);
  void forEachSample(void Function(int x, int y, int a, int b) visit) {
    final half = width ~/ 2;
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < half; x++) {
        final i = (y * width + x) * 4;
        visit(x, y, bytes.getUint32(i), bytes.getUint32(i + half * 4));
      }
    }
  }
}

class _Tile extends StatelessWidget {
  const _Tile({required this.onPressed});
  final VoidCallback onPressed;
  @override
  Widget build(BuildContext context) => ColoredBox(
    color: AppTheme.light.scaffoldBackgroundColor,
    child: SizedBox(
      width: 310,
      height: 86,
      child: Center(
        child: SizedBox(
          width: 230,
          child: AppButton(label: 'Add task', onPressed: onPressed),
        ),
      ),
    ),
  );
}
