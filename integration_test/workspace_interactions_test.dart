import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:towork/app/app_preferences_provider.dart';
import 'package:towork/app/appearance_skin_provider.dart';
import 'package:towork/app/business_ui_commands.dart';
import 'package:towork/app/local_database_provider.dart';
import 'package:towork/app/local_workspace_session.dart';
import 'package:towork/app/model_settings_provider.dart';
import 'package:towork/app/providers.dart';
import 'package:towork/app/report_generation.dart';
import 'package:towork/app/routes.dart';
import 'package:towork/app/speech_provider.dart';
import 'package:towork/app/workspace_ui_commands.dart';
import 'package:towork/data/local/app_database.dart';
import 'package:towork/data/local/report_store.dart';
import 'package:towork/data/local/workspace_command_store.dart';
import 'package:towork/domain/ai/model_gateway.dart';
import 'package:towork/domain/models/data_table.dart';
import 'package:towork/domain/reports/report_documents.dart';
import 'package:towork/domain/settings/app_preferences.dart';
import 'package:towork/domain/settings/appearance_skin.dart';
import 'package:towork/domain/settings/model_account_service.dart';
import 'package:towork/domain/settings/model_settings_service.dart';
import 'package:towork/core/widgets/app_pressable.dart';
import 'package:towork/features/data_tables/widgets/table_field_form.dart';
import 'package:towork/main.dart';
import 'package:towork/shell/router.dart';

import '../test/support/free/fake_model_gateway.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('分类、批量补值和报告停止均走隔离工作区', (tester) async {
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    final pictures = <String, String>{};
    binding.reportData = {'screenshots': pictures};
    for (final mode in ['light', 'dark']) {
      final root = GlobalKey();
      final dir = await Directory.systemTemp.createTemp('towork-interactions-');
      final db = AppDatabase.background(File('${dir.path}/workspace.sqlite'));
      final store = SqliteWorkspaceCommandStore(db);
      final session = LocalWorkspaceSession(store, await store.load());
      final reply = Completer<void>();
      final gateway = FakeKimiGateway()..waitForResponse = reply;
      final config = FakeKimiConfigurationStore();
      final settings = ModelSettingsService(config, FakeKeyVault(), gateway);
      final accounts = ModelAccountService(settings, config);
      await accounts.save(
        profile: ModelProfile(
          model: 'gpt-5.4-mini',
          product: ProviderKind.custom,
          baseUrl: 'https://mock.example.test/v1',
        ),
        newKey: 'fixture-only',
      );
      final scope = ProviderContainer(
        overrides: [
          appPreferencesSnapshotProvider.overrideWith(
            (_) => AppPreferences(language: 'zh', theme: mode),
          ),
          currentAppearanceSkinProvider.overrideWithValue(
            AppearanceSkin.standard,
          ),
          localDatabaseProvider.overrideWith((_) async => db),
          localWorkspaceSessionProvider.overrideWith((_) => session),
          modelSettingsServiceProvider.overrideWith((_) async => settings),
          modelAccountServiceProvider.overrideWith((_) async => accounts),
          prefetchOfflineSpeechProvider.overrideWithValue(() {}),
        ],
      );
      Future<void> capture(String scene) async {
        await tester.pumpAndSettle();
        debugPrint('AUDIT $mode $scene');
        expect(tester.takeException(), isNull, reason: scene);
        final boundary = tester.renderObject<RenderRepaintBoundary>(
          find.byKey(root),
        );
        final image = await boundary.toImage(
          pixelRatio: tester.view.devicePixelRatio,
        );
        try {
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          pictures['${Platform.operatingSystem}-$mode-$scene'] = base64Encode(
            bytes!.buffer.asUint8List(),
          );
        } finally {
          image.dispose();
        }
      }

      Future<void> tap(Finder item) async {
        expect(item, findsOneWidget);
        if (item.hitTestable().evaluate().isEmpty) {
          await tester.ensureVisible(item);
        }
        await tester.pumpAndSettle();
        await tester.tap(item);
        await tester.pumpAndSettle();
      }

      try {
        await scope.read(localDatabaseProvider.future);
        await scope.read(workspaceUiCommandsProvider).run((_, categories) {
          final work = categories.createCategory(
            name: '工作',
            colorValue: Colors.blue.toARGB32(),
            iconKey: 'briefcase',
          );
          categories.createCategory(
            name: '项目进度',
            colorValue: Colors.indigo.toARGB32(),
            parentId: work.id,
          );
          categories.createCategory(
            name: '会议记录',
            colorValue: Colors.orange.toARGB32(),
            parentId: work.id,
          );
          categories.createCategory(
            name: '学习',
            colorValue: Colors.green.toARGB32(),
          );
          categories.createCategory(
            name: '生活',
            colorValue: Colors.pink.toARGB32(),
          );
        });
        final ledger = await scope
            .read(businessUiCommandsProvider)
            .createTable(
              name: '项目清单',
              columns: [
                DataColumnDef(name: '事项', type: 'text', isRequired: true),
              ],
              seedRows: [
                {'事项': '整理访谈记录'},
                {'事项': '确认评审时间'},
              ],
            );
        final service = await scope.read(reportGenerationProvider.future);
        final report = await service!.generate(
          kind: ReportPeriodKind.weekly,
          timezone: 'Asia/Shanghai',
        );
        await tester.pumpWidget(
          RepaintBoundary(
            key: root,
            child: UncontrolledProviderScope(
              container: scope,
              child: const ToWorkApp(),
            ),
          ),
        );
        final router = scope.read(appRouterProvider);
        Future<void> open(String route) async {
          router.go(route);
          await tester.pumpAndSettle();
        }

        await open(AppRoutes.categories);
        await tap(find.byTooltip('排序分类'));
        final expand = find.byWidgetPredicate(
          (w) => w is AppPressable && w.semanticLabel == '展开子分类',
        );
        await tap(expand.first);
        await capture('category-order');
        await tap(find.text('项目进度'));
        await capture('category-menu');
        await tap(find.text('下移'));
        final tree = scope.read(categoryListProvider.notifier);
        expect(tree.childrenOf(tree.roots.first.id).last.name, '项目进度');

        await open(AppRoutes.dataTable(ledger.id));
        await tap(find.byTooltip('表设置'));
        await tap(find.text('管理字段'));
        await tap(find.text('添加字段'));
        await tester.enterText(find.byType(TextField).last, '下次回访');
        await tap(find.text('日期时间'));
        await tap(find.byKey(const ValueKey('field-required')));
        await tap(find.byKey(const ValueKey('field-default-picker')));
        await tap(find.text('明天'));
        await capture('date-picker');
        await tap(find.text('保存'));
        await tap(find.text('单选'));
        final inputs = find.descendant(
          of: find.byType(TableFieldForm),
          matching: find.byType(TextField),
        );
        expect(inputs, findsNWidgets(2));
        await tap(inputs.first);
        await tester.enterText(inputs.first, '进度');
        await tester.pumpAndSettle();
        expect(tester.widget<TextField>(inputs.first).controller!.text, '进度');
        await tap(inputs.last);
        await tester.enterText(inputs.last, '待安排，进行中，已完成');
        await tester.pumpAndSettle();
        await tap(find.text('进行中'));
        expect(tester.widget<TextField>(inputs.first).controller!.text, '进度');
        await capture('field-value');
        await tap(find.text('添加'));
        for (
          var i = 0;
          i < 30 && find.byType(TableFieldForm).evaluate().isNotEmpty;
          i++
        ) {
          await tester.pump(const Duration(milliseconds: 80));
        }
        await tester.pumpAndSettle();
        final rows = scope.read(dataTableProvider.notifier).rowsOf(ledger.id);
        expect(rows.map((row) => row.values['进度']), ['进行中', '进行中']);
        Navigator.of(tester.element(find.text('添加字段'))).pop();
        await tester.pumpAndSettle();
        await open(AppRoutes.reports);
        await tap(find.text('待总结'));
        Future<void> summaryAction(Finder action) async {
          final list = find
              .descendant(
                of: find.byKey(const ValueKey('production-report-detail')),
                matching: find.byType(Scrollable),
              )
              .first;
          await tester.scrollUntilVisible(
            action,
            280,
            scrollable: list,
            maxScrolls: 12,
          );
          await Scrollable.ensureVisible(
            tester.element(action),
            alignment: .66,
          );
          await tester.pumpAndSettle();
        }

        final generate = find.text('生成总结');
        await summaryAction(generate);
        await tap(generate);
        await capture('summary-detail');
        router.pop();
        await tester.pumpAndSettle();
        await capture('summary-list');
        await tap(find.text('生成中'));
        final stop = find.byKey(const ValueKey('report-summary-stop'));
        await summaryAction(stop);
        await tap(stop);
        reply.complete();
        await tester.pumpAndSettle();
        final retained = await SqliteReportStore(db).read(report.id);
        expect(gateway.calls, 1);
        expect(retained!.snapshotId, report.snapshotId);
        expect(retained.status, ReportDocumentStatus.snapshotReady);
        expect(tester.takeException(), isNull);
      } finally {
        if (!reply.isCompleted) reply.complete();
        await tester.pumpWidget(const SizedBox.shrink());
        scope.dispose();
        await session.dispose();
        await db.close();
        await dir.delete(recursive: true);
      }
    }
  });
}
