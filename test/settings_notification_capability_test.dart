import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/app_preferences_provider.dart';
import 'package:towork/app/notification_provider.dart';
import 'package:towork/app/routes.dart';
import 'package:towork/domain/notifications/notification_service.dart';
import 'package:towork/domain/settings/app_preferences.dart';
import 'package:towork/features/settings/settings_page.dart';
import 'package:towork/l10n/strings.dart';
import 'package:towork/main.dart';
import 'package:towork/shell/router.dart';

import 'support/free/fake_notifications.dart';

void main() {
  for (final supported in [false, true]) {
    testWidgets('notification settings match capability ($supported)', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(430, 1900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      const saved = AppPreferences(
        language: 'en',
        notifyDue: true,
        notifyMorning: false,
        notifyReport: true,
        morningHour: 10,
      );
      final service = FakeNotifications()
        ..access = NotificationAccess(
          enabled: false,
          exact: false,
          supported: supported,
        );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appPreferencesSnapshotProvider.overrideWith((_) => saved),
            notificationServiceProvider.overrideWithValue(service),
            initialAppLocationProvider.overrideWithValue(AppRoutes.settings),
          ],
          child: const ToWorkApp(),
        ),
      );
      await tester.pumpAndSettle();
      final page = tester.element(find.byType(SettingsPage));
      final copy = page.strings;
      expect(find.text(copy.notifications), findsOneWidget);
      for (final word in [
        copy.dueReminders,
        copy.morningDigest,
        copy.reportReadyNotifications,
      ]) {
        expect(find.text(word), supported ? findsOneWidget : findsNothing);
      }
      expect(
        find.text(copy.localNotificationsAreUnavailableOnThisPlatform),
        supported ? findsNothing : findsOneWidget,
      );
      final scope = ProviderScope.containerOf(page);
      expect(scope.read(appPreferencesSnapshotProvider), same(saved));
      expect(service.permissionRequests, 0);
    });
  }
}
