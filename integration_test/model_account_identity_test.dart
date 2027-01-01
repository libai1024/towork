import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:towork/app/app_preferences_provider.dart';
import 'package:towork/app/model_settings_provider.dart';
import 'package:towork/app/routes.dart';
import 'package:towork/core/ai/brand_logos.dart';
import 'package:towork/core/ai/model_identity.dart';
import 'package:towork/data/local/app_database.dart';
import 'package:towork/data/local/model_account_store.dart';
import 'package:towork/domain/ai/model_gateway.dart';
import 'package:towork/domain/settings/app_preferences.dart';
import 'package:towork/domain/settings/model_account_service.dart';
import 'package:towork/domain/settings/model_accounts.dart';
import 'package:towork/domain/settings/model_settings_service.dart';
import 'package:towork/features/settings/widgets/settings_shared.dart';
import 'package:towork/main.dart';
import 'package:towork/shell/router.dart';

import '../test/support/free/fake_model_gateway.dart';

const _model = 'team/DeepSeek-chat';
const _other = 'team/gpt-4.1';

/// Never contact an actual provider or access a user's account database.
class _Directory extends FakeKimiGateway {
  @override
  Future<List<String>> listModels(
    Uri endpoint, {
    required String apiKey,
    required ModelCancellation cancellation,
  }) async {
    directoryCalls++;
    return [_model, _other, 'team/custom-route'];
  }
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'custom artwork survives a directory refresh, model switch and SQLite reopen',
    (tester) async {
      final dir = await Directory.systemTemp.createTemp('towork-identity-');
      final file = File('${dir.path}/fixture.sqlite');
      final gateway = _Directory();
      final vault = FakeKeyVault();
      var db = AppDatabase.background(file);
      ModelAccountService open() => ModelAccountService(
        ModelSettingsService(db, vault, gateway),
        SqliteModelAccountStore(db),
      );
      var service = open();
      final root = GlobalKey();
      final shots = <String, String>{};
      binding.reportData = {'screenshots': shots};
      Future<void> capture(String name) async {
        if (!const bool.fromEnvironment('TOWORK_CAPTURE_MODEL_ACCOUNT')) return;
        await tester.pumpAndSettle();
        final boundary =
            root.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 1.5);
        try {
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          shots[name] = base64Encode(bytes!.buffer.asUint8List());
        } finally {
          image.dispose();
        }
      }

      Future<void> mount() async {
        await tester.pumpWidget(
          RepaintBoundary(
            key: root,
            child: ProviderScope(
              overrides: [
                appPreferencesSnapshotProvider.overrideWith(
                  (ref) => const AppPreferences(language: 'zh', theme: 'light'),
                ),
                initialAppLocationProvider.overrideWithValue(
                  AppRoutes.modelAccounts,
                ),
                modelAccountServiceProvider.overrideWith(
                  (ref) async => service,
                ),
              ],
              child: const ToWorkApp(),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      Future<void> detach() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      }

      Finder key(String value) => find.byKey(ValueKey(value));
      AiBrand logo(Finder parent) => tester
          .widget<BrandLogo>(
            find.descendant(of: parent, matching: find.byType(BrandLogo)),
          )
          .brand;
      Future<void> tap(Finder target) async {
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        await tester.tap(target);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }

      try {
        for (final name in ['甲', '乙']) {
          await service.save(
            profile: ModelProfile(
              product: ProviderKind.custom,
              model: _model,
              baseUrl: name == '甲'
                  ? 'https://one.example.test/v1'
                  : 'https://two.example.test/v1',
            ),
            display: ModelDisplay(name: '研发'),
            newKey: 'fixture-$name',
          );
        }
        final before = await service.load();
        final first = before.accounts.first, second = before.accounts.last;
        final a = key('account-${first.id}'), b = key('account-${second.id}');
        final picker = key('model-icon-picker');
        await mount();
        expect(
          find.descendant(of: a, matching: find.text('研发 (1)')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: b, matching: find.text('研发 (2)')),
          findsOneWidget,
        );
        expect(logo(a), AiBrand.deepseek);
        expect(logo(b), AiBrand.deepseek);
        await capture('both-auto');
        await tap(a);
        expect(logo(picker), AiBrand.deepseek);
        await capture('editor');
        await tap(picker);
        await capture('icons');
        await tap(key('model-icon-claude'));
        expect(logo(picker), AiBrand.claude);
        await tap(key('model-fetch'));
        await tap(find.byTooltip('刷新模型列表'));
        expect(gateway.directoryCalls, 2);
        final choice = find.widgetWithText(SheetOptionRow, _model);
        expect(logo(choice), AiBrand.claude);
        expect(
          logo(find.widgetWithText(SheetOptionRow, _other)),
          AiBrand.openai,
        );
        await capture('refreshed');
        await tap(choice);
        await tap(key('model-save'));
        expect(logo(a), AiBrand.claude);
        expect(logo(b), AiBrand.deepseek);
        await capture('manual-and-auto');
        await detach();
        expect(
          (await service.activate(first.id, model: _other)).active!.iconFor(),
          AiBrand.openai,
        );
        expect(
          (await service.activate(second.id)).active!.iconFor(),
          AiBrand.deepseek,
        );
        await service.activate(first.id, model: _model);
        await db.close();
        db = AppDatabase.background(file);
        service = open();
        final after = await service.load();
        expect(after.active!.id, first.id);
        expect(after.active!.profile.model, _model);
        expect(after.active!.credentialRef, first.credentialRef);
        expect(after.byId(second.id)!.credentialRef, second.credentialRef);
        expect(after.active!.display.icons, {_model: 'claude'});
        expect(after.byId(second.id)!.display.icons, isEmpty);
        await mount();
        expect(logo(a), AiBrand.claude);
        expect(logo(b), AiBrand.deepseek);
        await tap(a);
        await tap(picker);
        await tap(key('model-icon-auto'));
        expect(logo(picker), AiBrand.deepseek);
        await tester.enterText(key('custom-provider-name'), '测试环境');
        await tester.pumpAndSettle();
        await tap(key('model-save'));
        expect(find.text('测试环境'), findsOneWidget);
        expect(find.text('研发'), findsOneWidget);
        expect(logo(a), AiBrand.deepseek);
        expect(logo(b), AiBrand.deepseek);
        final reset = await service.load();
        expect(reset.byId(first.id)!.display.icons, isEmpty);
        expect(reset.byId(second.id)!.display.name, '研发');
        expect(gateway.calls, 0);
        await capture('renamed');
      } finally {
        await detach();
        await db.close();
        await dir.delete(recursive: true);
      }
    },
  );
}
