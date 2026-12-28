import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:towork/app/app_preferences_provider.dart';
import 'package:towork/app/appearance_skin_provider.dart';
import 'package:towork/app/providers.dart';
import 'package:towork/core/widgets/app_toast.dart';
import 'package:towork/domain/settings/app_preferences.dart';
import 'package:towork/domain/settings/appearance_skin.dart';
import 'package:towork/l10n/strings.dart';
import 'package:towork/main.dart';

/// Review the real overlay on a synthetic home page. Uses no model or account.
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('short feedback, undo, connection results and long notices', (
    tester,
  ) async {
    final shots = <String, String>{};
    binding.reportData = {'screenshots': shots};
    for (final skin in AppearanceSkin.values) {
      final container = ProviderContainer(
        overrides: [
          appPreferencesSnapshotProvider.overrideWith(
            (_) => const AppPreferences(language: 'zh', theme: 'light'),
          ),
          currentAppearanceSkinProvider.overrideWithValue(skin),
          whiteLightEnabledProvider.overrideWithValue(true),
        ],
      );
      final key = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: key,
          child: UncontrolledProviderScope(
            container: container,
            child: const ToWorkApp(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final context = tester.element(
        find.byKey(const ValueKey('chat-header-menu')),
      );
      final s = context.strings;
      Future<void> capture(
        String label,
        String text, {
        String? action,
        bool completion = false,
        bool centered = false,
      }) async {
        if (centered) {
          AppToast.showCentered(context, text);
        } else {
          AppToast.show(
            context,
            message: text,
            completion: completion,
            actionLabel: action,
            onAction: action == null ? null : () {},
          );
        }
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 420));
        await tester.pump();
        final surface = tester.getRect(
          find.byKey(const ValueKey('toast-surface')),
        );
        final bar = tester.getRect(find.byKey(const ValueKey('chat-composer')));
        final name = '${skin.name}-$label';
        debugPrint(
          'TOAST $name ${surface.width.toStringAsFixed(1)}x${surface.height.toStringAsFixed(1)} gap=${(bar.top - surface.bottom).toStringAsFixed(1)}',
        );
        final layer =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final frame = await layer.toImage(
          pixelRatio: tester.view.devicePixelRatio,
        );
        try {
          final bytes = await frame.toByteData(format: ui.ImageByteFormat.png);
          shots[name] = base64Encode(bytes!.buffer.asUint8List());
        } finally {
          frame.dispose();
          AppToast.dismiss();
          await tester.pumpAndSettle();
        }
        expect(tester.takeException(), isNull, reason: name);
      }

      try {
        await capture('saved', '已复制');
        await capture('undo', '待办已完成', action: s.undo, completion: true);
        await capture(
          'microphone',
          s.allowMicrophoneAccessInSystemSettings,
          action: s.openDeviceSettings,
        );
        await capture('center', '连接成功', centered: true);
        await capture('error', s.secureStorageIsUnavailableUnlockTheDevice);
        container.read(themeModeProvider.notifier).state = ThemeMode.dark;
        await tester.pumpAndSettle();
        await capture('dark-saved', '已复制');
        await capture('dark-undo', '待办已完成', action: s.undo, completion: true);
        await capture(
          'dark-error',
          s.secureStorageIsUnavailableUnlockTheDevice,
        );
        container.read(fontScaleProvider.notifier).state = 1.6;
        await tester.pumpAndSettle();
        await capture(
          'large',
          s.allowMicrophoneAccessInSystemSettings,
          action: s.openDeviceSettings,
        );
      } finally {
        AppToast.dismiss();
        await tester.pumpWidget(const SizedBox());
        container.dispose();
      }
    }
  });
}
