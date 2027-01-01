import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/core/widgets/app_toast.dart';
import 'package:towork/core/widgets/clipboard_feedback.dart';
import 'package:towork/core/widgets/reply_copy_button.dart';
import 'package:towork/theme/app_theme.dart';

void main() {
  Future<void> mount(
    WidgetTester tester, {
    required Future<Object?> Function(String) onWrite,
    Widget? button,
  }) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        return onWrite((call.arguments as Map)['text'] as String);
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    addTearDown(AppToast.dismiss);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: button ?? const ReplyCopyButton(text: '原文\n🧑🏽‍💻'),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'failed copy keeps private data out of feedback and can be retried',
    (tester) async {
      var attempts = 0;
      await mount(
        tester,
        onWrite: (text) async {
          expect(text, '原文\n🧑🏽‍💻');
          if (++attempts == 1) {
            throw PlatformException(
              code: 'denied',
              message: 'private failure details',
            );
          }
          return null;
        },
      );
      await tester.tap(find.byType(ReplyCopyButton));
      await tester.pumpAndSettle();
      expect(find.text('复制失败，请重试'), findsOneWidget);
      expect(find.text('已复制'), findsNothing);
      expect(find.textContaining('private failure'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byType(ReplyCopyButton));
      await tester.pumpAndSettle();
      expect(find.text('已复制'), findsOneWidget);
      expect(find.text('复制失败，请重试'), findsNothing);
      AppToast.dismiss();
      await tester.pumpAndSettle();
    },
  );
  testWidgets(
    'success is acknowledged only after the platform accepts a write',
    (tester) async {
      final pending = Completer<void>();
      await mount(
        tester,
        onWrite: (text) async {
          expect(text, '内容');
          await pending.future;
          return null;
        },
        button: Builder(
          builder: (context) => TextButton(
            onPressed: () =>
                copyTextWithFeedback(context, '内容', success: '已复制标题'),
            child: const Text('复制'),
          ),
        ),
      );
      await tester.tap(find.text('复制'));
      await tester.pumpAndSettle();
      expect(find.text('已复制标题'), findsNothing);
      pending.complete();
      await tester.pumpAndSettle();
      expect(find.text('已复制标题'), findsOneWidget);
      AppToast.dismiss();
      await tester.pumpAndSettle();
    },
  );
  testWidgets('completion after app disposal does not touch a dead overlay', (
    tester,
  ) async {
    final pending = Completer<Object?>();
    await mount(tester, onWrite: (text) => pending.future);
    await tester.tap(find.byType(ReplyCopyButton));
    await tester.pumpWidget(const SizedBox());
    pending.complete();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
