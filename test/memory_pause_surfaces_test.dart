import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/app_preferences_provider.dart';
import 'package:towork/app/memory_persistence_provider.dart';
import 'package:towork/app/routes.dart';
import 'package:towork/domain/repositories/memory_persistence.dart';
import 'package:towork/domain/settings/app_preferences.dart';
import 'package:towork/features/settings/widgets/settings_shared.dart';
import 'package:towork/main.dart';
import 'package:towork/shell/router.dart';

import 'support/fake_memory_persistence.dart';

void main() {
  testWidgets(
    'Settings pauses the live vault, and Memory resumes the same setting',
    (tester) async {
      final fake = FakeMemoryPersistence();
      await fake.remember(content: 'Synthetic memory', kindId: 'fact');
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(430, 1800);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            initialAppLocationProvider.overrideWithValue(AppRoutes.settings),
            appPreferencesSnapshotProvider.overrideWith(
              (_) => const AppPreferences(language: 'zh'),
            ),
            memoryPersistenceProvider.overrideWith((_) async => fake),
          ],
          child: const ToWorkApp(),
        ),
      );
      await tester.pumpAndSettle();
      final scope = ProviderScope.containerOf(
        tester.element(find.byType(ToWorkApp)),
      );
      final toggle = find.byWidgetPredicate(
        (widget) => widget is SettingsSwitchRow && widget.title == '免记忆模式',
      );
      SettingsSwitchRow settingsToggle() => tester.widget(toggle);
      expect(settingsToggle().value, isFalse);
      await tester.ensureVisible(toggle);
      await tester.tap(find.text('免记忆模式'));
      await tester.pumpAndSettle();
      expect(settingsToggle().value, isTrue);
      expect(await fake.paused(), isTrue);
      expect(scope.read(appPreferencesSnapshotProvider).memoryPaused, isFalse);
      await expectLater(
        fake.remember(
          content: 'synthetic AI bypass attempt',
          kindId: 'fact',
          source: MemoryPersistSource.ai,
        ),
        throwsA(
          isA<MemoryPersistenceFailure>().having(
            (failure) => failure.code,
            'code',
            MemoryPersistenceFailureCode.paused,
          ),
        ),
      );

      scope.read(appRouterProvider).go(AppRoutes.memory);
      await tester.pumpAndSettle();
      expect(find.textContaining('新对话不会写入记忆库'), findsOneWidget);
      expect(find.text('Synthetic memory', findRichText: true), findsOneWidget);
      await tester.tap(find.text('关闭').first);
      await tester.pumpAndSettle();
      expect(await fake.paused(), isFalse);
      scope.read(appRouterProvider).go(AppRoutes.settings);
      await tester.pumpAndSettle();
      expect(settingsToggle().value, isFalse);
      expect(tester.takeException(), isNull);
    },
  );
}
