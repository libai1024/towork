import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/core/widgets/app_toast.dart';
import 'package:towork/theme/app_theme.dart';

void main() {
  final surface = find.byKey(const ValueKey('toast-surface'));
  final closeToast = find.byKey(const ValueKey('toast-dismiss'));
  for (final dark in [false, true]) {
    testWidgets('短提示按文字收紧并可直接点按收起 dark=$dark', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(390, 844);
      addTearDown(t.view.reset);
      await t.pumpWidget(
        MaterialApp(
          theme: dark ? AppTheme.dark : AppTheme.light,
          home: const Scaffold(),
        ),
      );
      final context = t.element(find.byType(Scaffold));
      AppToast.show(context, message: '已复制');
      await t.pumpAndSettle();
      expect(closeToast, findsNothing);
      expect(t.getSize(surface).height, 32);
      expect(t.getSize(surface).width, lessThan(90));
      expect(t.getCenter(surface).dx, 195);
      expect(t.widget<Text>(find.text('已复制')).style!.fontSize, 12);
      await t.tapAt(t.getCenter(surface));
      await t.pumpAndSettle();
      expect(surface, findsNothing);
      AppToast.show(
        context,
        message: '待办已完成',
        completion: true,
        actionLabel: '撤销',
        onAction: () {},
      );
      await t.pumpAndSettle();
      expect(t.getSize(surface).height, 36);
      expect(t.getSize(surface).width, lessThan(210));
      expect(t.getSize(closeToast), const Size.square(44));
      expect(closeToast.hitTestable(), findsOneWidget);
      await t.tap(closeToast);
      await t.pumpAndSettle();
      expect(surface, findsNothing);
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('长提示会换行，居中测试结果不拦截点击', (t) async {
    var taps = 0;
    await t.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => taps++,
            child: const SizedBox.expand(),
          ),
        ),
      ),
    );
    final context = t.element(find.byType(Scaffold));
    AppToast.show(
      context,
      message: 'The connection was closed. Please try again after checking your network settings.',
    );
    await t.pumpAndSettle();
    expect(t.getSize(surface).width, lessThanOrEqualTo(296));
    expect(t.getSize(surface).height, greaterThan(32));
    AppToast.showCentered(context, '连接成功');
    await t.pumpAndSettle();
    expect(t.getCenter(surface), const Offset(400, 300));
    expect(closeToast, findsNothing);
    await t.tapAt(t.getCenter(surface));
    expect(taps, 1);
    await t.pump(const Duration(seconds: 3));
    expect(surface, findsNothing);
  });

  testWidgets('提示跟随编辑框增高与键盘，切换页面后释放位置', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(390, 844);
    addTearDown(t.view.reset);
    final key = GlobalKey<NavigatorState>();
    final height = ValueNotifier(112.0);
    addTearDown(height.dispose);
    const editor = ValueKey('editor');
    await t.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        navigatorKey: key,
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: AppToastAnchor(
              child: ValueListenableBuilder(
                valueListenable: height,
                builder: (_, value, _) =>
                    SizedBox(key: editor, height: value, width: 345),
              ),
            ),
          ),
        ),
      ),
    );
    final context = t.element(find.byType(Scaffold));
    AppToast.show(
      context,
      message: '请先保存草稿',
      duration: const Duration(seconds: 15),
    );
    for (final (size, keyboard) in [
      (112.0, 0.0),
      (168.0, 0.0),
      (170.0, 320.0),
      (105.0, 320.0),
    ]) {
      height.value = size;
      t.view.viewInsets = FakeViewPadding(bottom: keyboard);
      await t.pumpAndSettle();
      final gap =
          t.getTopLeft(find.byKey(editor)).dy - t.getBottomLeft(surface).dy;
      expect(gap, inInclusiveRange(10, 20));
    }
    t.view.viewInsets = FakeViewPadding.zero;
    await t.pumpAndSettle();
    key.currentState!.push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('另一页')),
      ),
    );
    await t.pumpAndSettle();
    AppToast.show(t.element(find.text('另一页')), message: '与上一页无关');
    await t.pumpAndSettle();
    expect(t.getBottomLeft(surface).dy, greaterThan(750));
    key.currentState!.pop();
    await t.pumpAndSettle();
    AppToast.show(context, message: '已经回来');
    await t.pumpAndSettle();
    expect(
      t.getBottomLeft(surface).dy,
      lessThan(t.getTopLeft(find.byKey(editor)).dy - 9),
    );
    expect(t.takeException(), isNull);
    await t.pump(const Duration(seconds: 3));
  });

  testWidgets('嵌套导航的两种提示共用根浮层，并避让当前输入栏', (tester) async {
    final root = GlobalKey<NavigatorState>();
    const field = ValueKey('nested-editor');
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: root,
        theme: AppTheme.light,
        home: Navigator(
          onGenerateRoute: (_) => MaterialPageRoute<void>(
            builder: (context) => const Scaffold(
              body: Align(
                alignment: Alignment.bottomCenter,
                child: AppToastAnchor(
                  child: SizedBox(key: field, width: 300, height: 138),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final context = tester.element(find.byKey(field));
    final report = AppToast.presenter(context);
    for (final show in <VoidCallback>[
      () => report('已保存'),
      () => AppToast.show(context, message: '已复制'),
    ]) {
      show();
      await tester.pumpAndSettle();
      expect(Overlay.of(tester.element(surface)), root.currentState!.overlay);
      final gap =
          tester.getTopLeft(find.byKey(field)).dy -
          tester.getBottomLeft(surface).dy;
      expect(gap, inInclusiveRange(10, 20));
    }
    AppToast.dismiss();
    await tester.pumpAndSettle();
  });

  testWidgets('已显示的提示跟随未重建的输入栏滑入，停下后不请求新帧', (tester) async {
    final offset = ValueNotifier<double>(240);
    addTearDown(offset.dispose);
    const editor = ValueKey('sliding-editor');
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: ValueListenableBuilder(
              valueListenable: offset,
              builder: (_, dy, child) =>
                  Transform.translate(offset: Offset(0, dy), child: child),
              child: const AppToastAnchor(
                child: SizedBox(key: editor, width: 320, height: 128),
              ),
            ),
          ),
        ),
      ),
    );
    AppToast.show(tester.element(find.byKey(editor)), message: '已保存');
    await tester.pumpAndSettle();
    for (final dy in [24.0, 0.0]) {
      offset.value = dy;
      await tester.pumpAndSettle();
      final gap =
          tester.getTopLeft(find.byKey(editor)).dy -
          tester.getBottomLeft(surface).dy;
      expect(gap, inInclusiveRange(10, 20));
      expect(tester.binding.hasScheduledFrame, isFalse);
    }
    AppToast.dismiss();
    await tester.pump();
  });

  testWidgets('辅助导航保留带操作的提示，普通提示仍按时消失', (t) async {
    await t.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(accessibleNavigation: true, disableAnimations: true),
          child: child!,
        ),
        home: const Scaffold(),
      ),
    );
    final context = t.element(find.byType(Scaffold));
    AppToast.show(context, message: '已恢复', actionLabel: '撤销', onAction: () {});
    await t.pumpAndSettle();
    await t.pump(const Duration(seconds: 10));
    expect(find.text('撤销').hitTestable(), findsOneWidget);
    await t.tap(closeToast);
    await t.pumpAndSettle();
    expect(surface, findsNothing);
    AppToast.show(context, message: '已保存');
    await t.pump();
    await t.pump(const Duration(seconds: 3));
    expect(surface, findsNothing);
    expect(t.takeException(), isNull);
  });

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
