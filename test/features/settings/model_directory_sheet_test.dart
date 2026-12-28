import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/core/ai/brand_logos.dart';
import 'package:towork/core/widgets/app_pressable.dart';
import 'package:towork/core/widgets/workspace_nav_bar.dart';
import 'package:towork/domain/ai/model_gateway.dart';
import 'package:towork/features/settings/widgets/model_name_field.dart';
import 'package:towork/features/settings/widgets/settings_shared.dart';
import 'package:towork/theme/app_theme.dart';
import 'package:towork/l10n/strings.dart';

void main() {
  final field = find.byKey(const ValueKey('model-name-input'));
  final picker = find.byKey(const ValueKey('model-icon-picker'));
  final fetch = find.byKey(const ValueKey('model-fetch'));
  final search = find.descendant(
    of: find.byType(WorkspaceSearchField),
    matching: find.byType(TextField),
  );
  const ids = ['Team/V1', 'team/v1', 'Team/V2'];
  late TextEditingController text;
  late Map<String, String> icons;

  Future<void> mount(
    WidgetTester tester, {
    Size screen = const Size(390, 844),
    double scale = 1,
    String language = 'zh',
    Future<List<String>> Function(ModelCancellation)? load,
  }) async {
    text = TextEditingController(text: ' Team/V1 ');
    icons = {'Team/V1': 'qwen'};
    addTearDown(text.dispose);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = screen;
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        locale: Locale(language),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: StatefulBuilder(
                builder: (context, setState) => ModelNameField(
                  descriptor: ProviderCatalog.of(ProviderKind.custom),
                  controller: text,
                  enabled: true,
                  onChanged: () => setState(() {}),
                  load: load ?? (_) async => ids,
                  credentialsRevision: 1,
                  icons: icons,
                  onIconChanged: (id, brand) => setState(() {
                    if (brand == null) {
                      icons.remove(id);
                    } else {
                      icons[id] = brand;
                    }
                  }),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> browse(WidgetTester tester) async {
    await tester.tap(fetch);
    await tester.pumpAndSettle();
  }

  testWidgets('选中状态与保存时一样去掉两端空白，大小写不同的 ID 仍有独立图标', (tester) async {
    await mount(tester);
    await browse(tester);
    final first = find.widgetWithText(SheetOptionRow, ids.first);
    final second = find.widgetWithText(SheetOptionRow, ids[1]);
    expect(tester.widget<SheetOptionRow>(first).selected, isTrue);
    expect(tester.widget<SheetOptionRow>(second).selected, isFalse);
    AiBrand brand(Finder row) => tester
        .widget<BrandLogo>(
          find.descendant(of: row, matching: find.byType(BrandLogo)),
        )
        .brand;
    expect(brand(first), AiBrand.qwen);
    expect(brand(second), AiBrand.compatible);
    await tester.tap(second);
    await tester.pumpAndSettle();
    expect(text.text, ids[1]);
    expect(icons, {'Team/V1': 'qwen'});
  });

  testWidgets('窄屏大字下图标按钮和模型输入各自有标签与足够的编辑区域', (tester) async {
    final semantics = tester.ensureSemantics();
    await mount(tester, screen: const Size(284, 720), scale: 2);
    expect(tester.takeException(), isNull);
    expect(picker.hitTestable(), findsOneWidget);
    expect(tester.getSize(picker).shortestSide, greaterThanOrEqualTo(44));
    expect(
      tester.getSize(find.byType(EditableText)).width,
      greaterThanOrEqualTo(145),
    );
    expect(tester.getSemantics(field).label, contains('模型 ID'));
    expect(find.bySemanticsLabel(RegExp('更换模型图标')), findsOneWidget);
    expect(find.descendant(of: field, matching: picker), findsNothing);
    await tester.tap(picker);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('model-icon-auto')).hitTestable(),
      findsOneWidget,
    );
    semantics.dispose();
  });

  testWidgets('超长模型 ID 不会挤走当前图标和自动识别，滚动后仍能一键恢复', (tester) async {
    await mount(tester, screen: const Size(320, 540), scale: 1.8);
    final id = '${'account/' * 12}openai:gpt-4.1';
    await tester.enterText(field, id);
    await tester.pumpAndSettle();
    icons[id] = 'stepfun';
    await tester.tap(picker);
    await tester.pumpAndSettle();
    Finder option(String name) => find.byKey(ValueKey('model-icon-$name'));
    final auto = option('auto');
    expect(auto.hitTestable(), findsOneWidget);
    expect(tester.getSize(auto).height, lessThan(162));
    expect(option('stepfun').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
    expect(
      tester
          .widget<BrandLogo>(
            find.descendant(of: auto, matching: find.byType(BrandLogo)),
          )
          .brand,
      AiBrand.openai,
    );
    await tester.ensureVisible(option('compatible'));
    await tester.pumpAndSettle();
    expect(auto.hitTestable(), findsOneWidget);
    await tester.tap(auto);
    await tester.pumpAndSettle();
    expect(text.text, id);
    expect(icons, {'Team/V1': 'qwen'});
  });

  testWidgets('选择通用图标后重新打开能直接看到选中项，关闭不修改模型', (tester) async {
    await mount(tester, screen: const Size(304, 600), scale: 1.6);
    icons['Team/V1'] = 'compatible';
    await tester.tap(picker);
    await tester.pumpAndSettle();
    final generic = find.byKey(const ValueKey('model-icon-compatible'));
    expect(generic.hitTestable(), findsOneWidget);
    expect(tester.widget<SheetOptionRow>(generic).selected, isTrue);
    await tester.tap(find.byTooltip('关闭'));
    await tester.pumpAndSettle();
    expect(text.text, ' Team/V1 ');
    expect(icons, {'Team/V1': 'compatible'});
  });

  testWidgets('横屏可用高度不足时，自动识别与所有品牌可以一起滚动', (tester) async {
    await mount(tester, screen: const Size(740, 270), scale: 2);
    icons.clear();
    await tester.tap(picker);
    await tester.pumpAndSettle();
    final generic = find.byKey(const ValueKey('model-icon-compatible'));
    await tester.ensureVisible(generic);
    await tester.pumpAndSettle();
    expect(generic.hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(generic);
    await tester.pumpAndSettle();
    expect(icons, {'Team/V1': 'compatible'});
  });

  for (final manual in [false, true]) {
    testWidgets('日文图标选择器不把选中的图标称为当前模型 $manual', (tester) async {
      await mount(tester, language: 'ja');
      if (manual) {
        icons[ids.first] = 'compatible';
      } else {
        icons.clear();
      }
      await tester.tap(picker);
      await tester.pumpAndSettle();
      final option = find.byKey(
        ValueKey(manual ? 'model-icon-compatible' : 'model-icon-auto'),
      );
      final node = tester.getSemantics(option);
      expect(node, isSemantics(isSelected: true, hasTapAction: true));
      expect(node.label, contains(manual ? '汎用' : '自動判別'));
      expect(node.label, isNot(contains('現在のモデル')));
    });
  }

  testWidgets('读屏只读一次模型名称、当前状态及自动识别的品牌', (tester) async {
    await mount(tester);
    await browse(tester);
    final selected = find.widgetWithText(SheetOptionRow, ids.first);
    final entry = tester.getSemantics(selected);
    expect(
      ids.first.allMatches(entry.label),
      hasLength(1),
      reason: entry.label,
    );
    expect(entry, isSemantics(isSelected: true, hasTapAction: true));
    expect(entry.value, '手动图标，Qwen');
    final automaticRow = find.widgetWithText(SheetOptionRow, ids[1]);
    expect(tester.getSemantics(automaticRow).value, '自动识别的图标，通用');
    await tester.tap(selected);
    await tester.pumpAndSettle();
    await tester.enterText(field, 'team/openai:gpt-4.1');
    await tester.pumpAndSettle();
    await tester.tap(picker);
    await tester.pumpAndSettle();
    final automatic = tester.getSemantics(
      find.byKey(const ValueKey('model-icon-auto')),
    );
    expect(
      '自动识别'.allMatches(automatic.label),
      hasLength(1),
      reason: automatic.label,
    );
    expect(automatic.label, contains('OpenAI'));
    expect(automatic.label, contains('team/openai:gpt-4.1'));
    expect(automatic, isSemantics(isSelected: true, hasTapAction: true));
    final other = find.byKey(const ValueKey('model-icon-claude'));
    expect(
      tester.getSemantics(other),
      isSemantics(label: 'Claude', isSelected: false, hasTapAction: true),
    );
  });

  testWidgets('设置项保留右侧状态并且只播报一次标题', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: SettingsRow(title: '模型', value: 'Qwen', onTap: () {}),
        ),
      ),
    );
    final entry = tester.getSemantics(find.byType(AppPressable));
    expect('模型'.allMatches(entry.label), hasLength(1), reason: entry.label);
    expect('Qwen'.allMatches(entry.label), hasLength(1));
    expect(entry, isSemantics(hasTapAction: true));
  });

  for (final screen in [const Size(844, 390), const Size(320, 540)]) {
    testWidgets('键盘和大字模式中可以搜索、清空和选择模型 ${screen.width}', (tester) async {
      await mount(tester, screen: screen, scale: 1.8);
      await browse(tester);
      await tester.enterText(search, 'unknown');
      tester.view.viewInsets = FakeViewPadding(bottom: screen.height - 152);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(search.hitTestable(), findsOneWidget);
      expect(tester.widget<TextField>(search).controller!.text, 'unknown');
      expect(tester.testTextInput.isVisible, isTrue);
      expect(find.text('无匹配模型').hitTestable(), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('清除搜索'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(search).controller!.text, isEmpty);
      expect(find.text('无匹配模型'), findsNothing);
      expect(find.text('Team/V1').hitTestable(), findsOneWidget);
      await tester.enterText(search, 'v2');
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final result = find.widgetWithText(SheetOptionRow, 'Team/V2');
      expect(result.hitTestable(), findsOneWidget);
      await tester.tap(result);
      tester.view.viewInsets = FakeViewPadding.zero;
      await tester.pumpAndSettle();
      expect(text.text, 'Team/V2');
    });
  }

  testWidgets('键盘展开、收起过程中不会重发目录请求或丢失搜索词', (tester) async {
    var requests = 0;
    await mount(
      tester,
      screen: const Size(740, 375),
      load: (_) async {
        requests++;
        return ids;
      },
    );
    await browse(tester);
    await tester.enterText(search, 'am/v');
    for (final bottom in [100, 157, 205, 225, 198, 110, 0]) {
      tester.view.viewInsets = FakeViewPadding(bottom: bottom.toDouble());
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(tester.widget<TextField>(search).controller!.text, 'am/v');
      expect(tester.testTextInput.isVisible, isTrue);
      expect(requests, 1);
    }
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('关闭'));
    await tester.pumpAndSettle();
    expect(text.text, ' Team/V1 ');
  });

  testWidgets('大目录按需构建，滚动后搜索从第一个匹配项开始', (tester) async {
    final many = List.generate(
      2400,
      (i) => 'group/model-${i.toString().padLeft(4, '0')}',
    );
    await mount(tester, load: (_) async => many);
    await browse(tester);
    expect(
      find.byType(SheetOptionRow, skipOffstage: false).evaluate().length,
      lessThan(35),
    );
    final list = find.byType(ListView);
    await tester.drag(list, const Offset(0, -1200));
    await tester.pumpAndSettle();
    expect(find.text(many.first).hitTestable(), findsNothing);
    await tester.enterText(search, 'MODEL-1');
    await tester.pumpAndSettle();
    expect(find.text(many[1000]).hitTestable(), findsOneWidget);
    expect(
      find.byType(SheetOptionRow, skipOffstage: false).evaluate().length,
      lessThan(35),
    );
  });

  testWidgets('刷新中保留可选缓存，关闭时取消请求且忽略迟到结果', (tester) async {
    var calls = 0;
    ModelCancellation? pending;
    final response = Completer<List<String>>();
    await mount(
      tester,
      load: (request) async {
        if (++calls == 1) return ids;
        pending = request;
        return response.future;
      },
    );
    await browse(tester);
    await tester.tap(find.byTooltip('刷新模型列表'));
    await tester.pump();
    expect(find.text('正在获取模型'), findsOneWidget);
    await tester.tap(find.widgetWithText(SheetOptionRow, 'Team/V2'));
    await tester.pumpAndSettle();
    expect(pending!.isCancelled, isTrue);
    response.complete(['late-model']);
    await tester.pumpAndSettle();
    await browse(tester);
    expect(calls, 2);
    expect(find.text('late-model'), findsNothing);
    expect(find.text('Team/V1'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
