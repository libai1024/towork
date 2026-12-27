import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/core/widgets/app_toast.dart';
import 'package:towork/theme/app_theme.dart';

void main() {
  testWidgets('撤销只对仍显示的那一条生效，连续触发只执行一次', (tester) async {
    var count = 0;
    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.light, home: const Scaffold()),
    );
    final context = tester.element(find.byType(Scaffold));
    void show() => AppToast.show(
      context,
      message: '已操作',
      actionLabel: '撤销',
      onAction: () => count++,
    );
    show();
    await tester.pumpAndSettle();
    final action = find.byKey(const ValueKey('toast-action'));
    await tester.tap(action);
    await tester.tap(action);
    await tester.pumpAndSettle();
    expect(count, 1);
    show();
    await tester.pumpAndSettle();
    AppToast.show(context, message: '新反馈');
    await tester.tap(action);
    await tester.pumpAndSettle();
    expect(count, 1);
    expect(find.text('新反馈'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
  });

  for (final centered in [false, true]) {
    testWidgets('长反馈与横屏键盘共享可视区域，居中模式 $centered', (tester) async {
      const message = '刚刚更改了长名称的任务，继续查看这条任务对应的原始对话与记录。';
      var count = 0;
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 568);
      addTearDown(tester.view.reset);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(
        MaterialApp(theme: AppTheme.light, home: const Scaffold()),
      );
      final context = tester.element(find.byType(Scaffold));
      if (centered) {
        AppToast.showCentered(context, message);
      } else {
        AppToast.show(
          context,
          message: message,
          completion: true,
          actionLabel: '元に戻す',
          onAction: () => count++,
          duration: const Duration(seconds: 10),
        );
      }
      final label = find.text(message);
      final undo = find.byKey(const ValueKey('toast-action'));
      final close = find.byKey(const ValueKey('toast-dismiss'));
      for (final (size, ime) in [
        (const Size(320, 568), 260.0),
        (const Size(844, 320), 236.0),
        (const Size(390, 844), 335.0),
        (const Size(390, 844), 0.0),
      ]) {
        tester.view.physicalSize = size;
        tester.view.viewInsets = FakeViewPadding(bottom: ime);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        for (final item in [
          label,
          if (!centered) ...[undo, close],
        ]) {
          final box = tester.getRect(item);
          expect(box.left, greaterThanOrEqualTo(0));
          expect(box.top, greaterThanOrEqualTo(0));
          expect(box.right, lessThanOrEqualTo(size.width));
          expect(box.bottom, lessThanOrEqualTo(size.height - ime));
          expect(box.width, greaterThan(30));
          if (item != label) {
            expect(box.height, greaterThanOrEqualTo(44));
            expect(item.hitTestable(), findsOneWidget);
          }
        }
      }
      if (!centered) {
        await tester.tap(undo);
        await tester.pumpAndSettle();
        expect(count, 1);
      }
      await tester.pump(const Duration(seconds: 3));
      expect(label, findsNothing);
    });
  }
  testWidgets('undo is reachable at the edge of a full touch target', (
    tester,
  ) async {
    var restored = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => AppToast.show(
                context,
                message: '已删除任务',
                actionLabel: '撤销',
                onAction: () => restored++,
              ),
              child: const Text('删除'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    final action = find.byKey(const ValueKey('toast-action'));
    final bounds = tester.getRect(action);
    expect(bounds.width, greaterThanOrEqualTo(44));
    expect(bounds.height, greaterThanOrEqualTo(44));
    await tester.tapAt(bounds.topLeft + const Offset(2, 2));
    await tester.pumpAndSettle();
    expect(restored, 1);
    expect(find.text('已删除任务'), findsNothing);
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    final dismiss = find.byKey(const ValueKey('toast-dismiss'));
    expect(tester.getSize(dismiss), const Size(44, 44));
    await tester.tap(dismiss);
    await tester.pumpAndSettle();
    expect(find.text('已删除任务'), findsNothing);
    expect(restored, 1, reason: 'Dismissing feedback must not undo the action');
    expect(tester.takeException(), isNull);
  });

  testWidgets('a presenter becomes harmless after its root overlay closes', (
    tester,
  ) async {
    late ValueChanged<String> oldPresenter;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: Builder(
            builder: (context) {
              oldPresenter = AppToast.presenter(context);
              return const SizedBox.shrink();
            },
          ),
        ),
      ),
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    late ValueChanged<String> currentPresenter;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: Builder(
            builder: (context) {
              currentPresenter = AppToast.presenter(context);
              return const SizedBox.shrink();
            },
          ),
        ),
      ),
    );
    currentPresenter('当前应用的提示');
    await tester.pumpAndSettle();
    oldPresenter('已关闭应用的提示');
    await tester.pumpAndSettle();
    expect(find.text('当前应用的提示'), findsOneWidget);
    expect(find.text('已关闭应用的提示'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets(
    'an action may replace its toast without dismissing the new feedback',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => AppToast.show(
                  context,
                  message: '已修改',
                  actionLabel: '撤销',
                  onAction: () => AppToast.show(context, message: '内容已变化，无法撤销'),
                ),
                child: const Text('执行'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('执行'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('撤销'));
      await tester.pumpAndSettle();
      expect(find.text('内容已变化，无法撤销'), findsOneWidget);
      expect(find.text('已修改'), findsNothing);
      await tester.pump(const Duration(seconds: 3));
      expect(find.text('内容已变化，无法撤销'), findsNothing);
    },
  );
}
