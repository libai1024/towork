import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/model_settings_provider.dart';
import 'package:towork/app/routes.dart';
import 'package:towork/core/ai/model_identity.dart';
import 'package:towork/domain/ai/model_gateway.dart';
import 'package:towork/domain/settings/model_account_service.dart';
import 'package:towork/domain/settings/model_accounts.dart';
import 'package:towork/domain/settings/model_settings_service.dart';
import 'package:towork/main.dart';
import 'package:towork/shell/router.dart';

import '../../support/free/fake_model_gateway.dart';

Future<ModelAccountService> _create(List<String> names, String model) async {
  final db = FakeKimiConfigurationStore();
  final service = ModelAccountService(
    ModelSettingsService(db, FakeKeyVault(), FakeKimiGateway()),
    db,
  );
  for (final (index, name) in names.indexed) {
    await service.save(
      profile: ModelProfile(
        product: ProviderKind.custom,
        model: model,
        baseUrl: 'https://gateway-$index.test/v1',
      ),
      display: ModelDisplay(name: name),
      newKey: 'fixture',
    );
  }
  return service;
}

Future<ModelAccountsSnapshot> _mount(
  WidgetTester tester,
  String name,
  String model, {
  double scale = 1,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(scale > 1 ? 320 : 390, 844);
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  final service = await _create([name, name], model);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        initialAppLocationProvider.overrideWithValue(AppRoutes.modelAccounts),
        modelAccountServiceProvider.overrideWith((ref) async => service),
      ],
      child: const ToWorkApp(),
    ),
  );
  await tester.pumpAndSettle();
  return service.load();
}

void main() {
  test('内置服务商保留原名，兼容账户编号避开内置和用户预留的名称', () async {
    final service = await _create([
      'DeepSeek',
      'DeepSeek (1)',
      'DeepSeek',
    ], 'deepseek-chat');
    for (var i = 0; i < 2; i++) {
      await service.save(
        profile: ModelProfile(
          product: ProviderKind.deepseek,
          model: 'deepseek-chat',
        ),
        newKey: 'fixture',
      );
    }
    final data = await service.load();
    expect(data.accounts.map(data.providerName), [
      'DeepSeek (2)',
      'DeepSeek (1)',
      'DeepSeek (3)',
      'DeepSeek',
      'DeepSeek',
    ]);
    expect(data.accounts.first.display.name, 'DeepSeek');
    expect(
      data.connectionModel(data.accounts.first),
      'DeepSeek (2) / deepseek-chat',
    );
  });

  test(
    'literal and generated numeric suffixes cannot hide the selected account',
    () async {
      final service = await _create([
        '研发',
        '研发 (1)',
        '研发',
        '研发 (3)',
        '研发 (1) (1)',
      ], 'private-route');
      final data = await service.load();
      expect(data.accounts.map(data.providerName), [
        '研发 (2)',
        '研发 (1)',
        '研发 (4)',
        '研发 (3)',
        '研发 (1) (1)',
      ]);
      expect(data.accounts.map((item) => item.display.name), [
        '研发',
        '研发 (1)',
        '研发',
        '研发 (3)',
        '研发 (1) (1)',
      ]);
    },
  );
  for (final model in ['team/DeepSeek-chat', 'deepseek-flash']) {
    testWidgets(
      'account cards use available space for the full custom ID $model',
      (tester) async {
        final data = await _mount(tester, '研发', model);
        for (final account in data.accounts) {
          final label = find.descendant(
            of: find.byKey(ValueKey('account-${account.id}')),
            matching: find.text(model),
          );
          expect(label, findsOneWidget);
          expect(
            tester
                .renderObject<RenderParagraph>(
                  find.descendant(of: label, matching: find.byType(RichText)),
                )
                .didExceedMaxLines,
            isFalse,
          );
        }
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'long names retain the differentiating number at two times text scale',
    (tester) async {
      const name = '开发与集成环境 🧑‍💻 项目模型供应商测试网关';
      const model = 'organization/subteam/DeepSeek-chat-high';
      final data = await _mount(tester, name, model, scale: 2);
      for (final (index, account) in data.accounts.indexed) {
        final card = find.byKey(ValueKey('account-${account.id}'));
        final numberLabel = find.descendant(
          of: card,
          matching: find.textContaining('(${index + 1})'),
        );
        expect(numberLabel, findsOneWidget);
        expect(
          tester
              .renderObject<RenderParagraph>(
                find.descendant(
                  of: numberLabel,
                  matching: find.byType(RichText),
                ),
              )
              .didExceedMaxLines,
          isFalse,
        );
        final id = find.descendant(
          of: card,
          matching: find.textContaining('high'),
        );
        expect(id, findsOneWidget);
        expect(
          tester
              .renderObject<RenderParagraph>(
                find.descendant(of: id, matching: find.byType(RichText)),
              )
              .didExceedMaxLines,
          isFalse,
        );
        expect(
          tester.getSemantics(card).label,
          contains('$name (${index + 1})'),
        );
        final label = tester.getSemantics(card).label;
        expect(model.allMatches(label), hasLength(1), reason: label);
        expect(
          '$name (${index + 1})'.allMatches(label),
          hasLength(1),
          reason: label,
        );
      }
      expect(tester.takeException(), isNull);
    },
  );
}
