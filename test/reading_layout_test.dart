import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/core/widgets/workspace_nav_bar.dart';
import 'package:towork/features/reports/widgets/report_layout.dart';
import 'package:towork/features/reports/widgets/report_stat_card.dart';
import 'package:towork/features/settings/widgets/settings_row.dart';
import 'package:towork/l10n/strings.dart';
import 'package:towork/theme/app_theme.dart';

Future<void> _render(
  WidgetTester tester,
  Widget content, {
  double width = 390,
  double scale = 1,
  double height = 844,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, height);
  addTearDown(tester.view.reset);
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light,
      locale: const Locale('zh'),
      localizationsDelegates: appLocalizationDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: SingleChildScrollView(child: content)),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  final metrics = ReportMetricsLayout(
    cards: true,
    children: const [
      ReportStatCard(value: '12', label: '新增', sub: '按任务首次创建日期计算，包含月度事项。'),
      ReportStatCard(value: '8', label: '完成'),
      ReportStatCard(value: '4', label: '结转'),
      ReportStatCard(value: '10', label: '未完成', sub: '含跨周期任务。'),
    ],
  );

  testWidgets('指标卡同行等高，说明较长时下一行仍然对齐', (tester) async {
    await _render(tester, metrics);
    final cards = find.byType(ReportStatCard);
    Rect bounds(int index) => tester.getRect(cards.at(index));
    expect(bounds(0).bottom, bounds(1).bottom);
    expect(bounds(0).right, lessThan(bounds(1).left));
    expect(bounds(2).top, bounds(3).top);
    expect(bounds(2).top, greaterThan(bounds(0).bottom));
    expect(bounds(2).bottom, bounds(3).bottom);
    expect(tester.takeException(), isNull);
  });

  testWidgets('窄屏大字时单列显示全部指标与说明', (tester) async {
    await _render(tester, metrics, width: 320, scale: 2);
    final cards = find.byType(ReportStatCard);
    for (var i = 1; i < 4; i++) {
      expect(
        tester.getTopLeft(cards.at(i)).dy,
        greaterThan(tester.getBottomLeft(cards.at(i - 1)).dy),
      );
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('放大字号时设置值换到标题下方且操作仍然可点', (tester) async {
    var taps = 0;
    await _render(
      tester,
      SettingsRow(
        title: '默认输入方式',
        value: '按住说话',
        showChevron: true,
        onTap: () => taps++,
      ),
      width: 320,
      scale: 2,
    );
    final title = tester.getRect(find.text('默认输入方式'));
    final detail = tester.getRect(find.text('按住说话'));
    expect(detail.left, title.left);
    expect(detail.top, greaterThanOrEqualTo(title.bottom));
    await tester.tap(find.text('按住说话'));
    expect(taps, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('窄屏大字时工作区标题和操作分行，横屏恢复单行', (tester) async {
    final nav = WorkspaceNavBar(
      title: '日程',
      onBack: () {},
      actions: [
        WorkspaceToolbarAction(icon: Icons.add, label: '新建', onTap: () {}),
      ],
    );
    await _render(tester, nav, width: 320, scale: 1.8);
    final title = find.text('日程');
    final action = find.byIcon(Icons.add);
    expect(
      tester.getTopLeft(title).dy,
      greaterThan(tester.getBottomRight(action).dy),
    );
    tester.view.physicalSize = const Size(844, 320);
    await tester.pumpAndSettle();
    expect(tester.getCenter(title).dy, closeTo(tester.getCenter(action).dy, 1));
    expect(tester.takeException(), isNull);
  });
}
