import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:towork/app/routes.dart';
import 'package:towork/app/update/release_history_provider.dart';
import 'package:towork/app/update/update_provider.dart';
import 'package:towork/core/widgets/app_sheet.dart';
import 'package:towork/core/widgets/workspace_nav_bar.dart';
import 'package:towork/domain/update/app_update.dart';
import 'package:towork/domain/update/release_history.dart';
import 'package:towork/features/settings/settings_page.dart';
import 'package:towork/features/settings/widgets/settings_row.dart';
import 'package:towork/features/update/version_history_page.dart';
import 'package:towork/main.dart';
import 'package:towork/shell/router.dart';
import 'package:towork/theme/app_text_styles.dart';
import 'package:towork/theme/app_theme.dart';

final _ios = TargetPlatformVariant.only(TargetPlatform.iOS);

void _phone(WidgetTester tester, {double width = 390}) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 844);
  addTearDown(tester.view.reset);
}

Future<GoRouter> _settings(WidgetTester tester) async {
  _phone(tester);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        initialAppLocationProvider.overrideWithValue(AppRoutes.settings),
        installedAppProvider.overrideWith(
          (_) async => const InstalledApp(versionName: '1.2.3', versionCode: 7),
        ),
        releaseHistoryProvider.overrideWith(
          (_) => Stream.value([
            const ReleaseHistoryEntry(
              build: 7,
              patch: 0,
              version: '1.2.3',
              date: '2026-01-01',
              title: '随包说明',
              notes: ['本地可读'],
            ),
          ]),
        ),
        updateControllerProvider.overrideWith(
          (_) => throw StateError('An iOS route initialized the installer'),
        ),
      ],
      child: const ToWorkApp(),
    ),
  );
  await tester.pumpAndSettle();
  return ProviderScope.containerOf(tester.element(find.byType(ToWorkApp)))
      .read(appRouterProvider);
}

void main() {
  testWidgets('iOS 设置阻止不适用的深链，版本行只打开离线说明', (tester) async {
    final router = await _settings(tester);
    for (final path in [AppRoutes.quickAssist, AppRoutes.membership]) {
      router.go(path);
      await tester.pumpAndSettle();
      expect(router.state.uri.path, AppRoutes.settings);
    }
    final version = find.text('1.2.3 (7)');
    await tester.scrollUntilVisible(
      version,
      175,
      scrollable: find
          .descendant(
            of: find.byKey(const ValueKey('settings-list')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.ensureVisible(version);
    await tester.pumpAndSettle();
    await tester.tap(version);
    await tester.pumpAndSettle();
    expect(find.byType(VersionHistoryPage), findsOneWidget);
    expect(find.text('本地可读'), findsOneWidget);
    expect(find.text('检查更新'), findsNothing);
  }, variant: _ios);

  testWidgets('iOS 外观和无草稿的助手偏好可从左缘滑回设置', (tester) async {
    final router = await _settings(tester);
    for (final target in [
      AppRoutes.appearance,
      AppRoutes.assistantPreferences,
    ]) {
      router.go(target);
      await tester.pumpAndSettle();
      expect(router.state.uri.path, target);
      if (target == AppRoutes.appearance) {
        final gallery = tester.getRect(
          find.byKey(const ValueKey('skin-gallery')),
        );
        expect(
          gallery.top,
          greaterThan(tester.getBottomLeft(find.text('字号')).dy),
        );
        expect(gallery.bottom, lessThan(844));
      }
      await tester.timedDragFrom(
        const Offset(1, 280),
        const Offset(342, 0),
        const Duration(milliseconds: 300),
      );
      await tester.pumpAndSettle();
      expect(router.state.uri.path, AppRoutes.settings);
      expect(find.byType(SettingsPage), findsOneWidget);
    }
  }, variant: _ios);

  testWidgets('iOS 不对称工具栏居中，面板左侧关闭，标题和按钮都可读', (tester) async {
    _phone(tester);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: Builder(
            builder: (context) => WorkspaceNavBar(
              title: '工作区',
              onBack: () {},
              actions: [
                WorkspaceToolbarAction(
                  icon: Icons.edit,
                  label: '编辑',
                  onTap: () => AppSheet.show<void>(
                    context,
                    title: '编辑日期',
                    child: const SizedBox(height: 128),
                  ),
                ),
                WorkspaceToolbarAction(
                  icon: Icons.add,
                  label: '新增',
                  onTap: () {},
                ),
              ],
            ),
          ),
        ),
      ),
    );
    expect(AppTextStyles.rowTitle.fontFamily, 'CupertinoSystemText');
    expect(tester.getCenter(find.text('工作区')).dx, closeTo(195, 1));
    expect(find.byIcon(CupertinoIcons.back), findsOneWidget);
    await tester.tap(find.byTooltip('编辑'));
    await tester.pumpAndSettle();
    final close = find.byIcon(CupertinoIcons.xmark);
    expect(
      tester.getCenter(close).dx,
      lessThan(tester.getCenter(find.text('编辑日期')).dx),
    );
    await tester.tap(close);
    await tester.pumpAndSettle();
    expect(find.text('编辑日期'), findsNothing);
  }, variant: _ios);

  testWidgets('iOS 窄屏双倍字号让标题与长说明分别占行', (tester) async {
    _phone(tester, width: 320);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    const value = '周一到周五，每天提醒一次';
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: Column(
            children: [
              WorkspaceNavBar(
                title: '助手偏好',
                onBack: () {},
                actions: [
                  WorkspaceToolbarAction(
                    icon: Icons.add,
                    label: '新增',
                    onTap: () {},
                  ),
                ],
              ),
              SettingsRow(
                title: '提醒时间',
                value: value,
                showChevron: true,
                onTap: () {},
              ),
            ],
          ),
        ),
      ),
    );
    expect(
      tester.getTopLeft(find.text('助手偏好')).dy,
      greaterThan(tester.getBottomLeft(find.byIcon(Icons.add)).dy),
    );
    expect(
      tester.getTopLeft(find.text(value)).dy,
      greaterThanOrEqualTo(tester.getBottomLeft(find.text('提醒时间')).dy),
    );
    expect(tester.takeException(), isNull);
  }, variant: _ios);
}
