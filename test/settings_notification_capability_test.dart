import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/app_preferences_provider.dart';
import 'package:towork/app/local_database_provider.dart';
import 'package:towork/app/local_workspace_session.dart';
import 'package:towork/app/notification_provider.dart';
import 'package:towork/app/providers.dart';
import 'package:towork/app/routes.dart';
import 'package:towork/app/todo/async_todo_commands.dart';
import 'package:towork/app/workspace_clock.dart';
import 'package:towork/core/todo/todo_reminder_editor.dart';
import 'package:towork/core/todo/todo_utils.dart';
import 'package:towork/data/local/app_database.dart';
import 'package:towork/data/local/app_preferences_store.dart';
import 'package:towork/data/local/workspace_command_store.dart';
import 'package:towork/domain/notifications/notification_service.dart';
import 'package:towork/domain/settings/app_preferences.dart';
import 'package:towork/domain/workspace/workspace_commands.dart';
import 'package:towork/features/settings/settings_page.dart';
import 'package:towork/l10n/strings.dart';
import 'package:towork/main.dart';
import 'package:towork/shell/router.dart';
import 'package:towork/theme/app_theme.dart';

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

  testWidgets(
    'settings keeps rules when iOS notification permission is denied, hides registration success, and rechecks on foreground resume',
    (tester) async {
      tester.view.physicalSize = const Size(430, 1900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final now = DateTime.utc(2026, 12, 29, 8);
      final db = AppDatabase(NativeDatabase.memory());
      final prefsStore = SqliteAppPreferencesStore(db);
      final initialPrefs = await prefsStore.loadOrCreate();
      await prefsStore.update({
        'language': 'zh',
        'notify_due': true,
        'notify_morning': false,
        'notify_report': false,
      }, expectedVersion: initialPrefs.version);
      final commandStore = SqliteWorkspaceCommandStore(db, clock: () => now);
      await commandStore.execute(
        WorkspaceCommand(
          operationId: 'seed-settings-ios',
          actions: [
            WorkspaceMutation(
              actionId: 'a1',
              kind: WorkspaceEntityKind.todo,
              entityId: 'ios-todo',
              mutation: WorkspaceMutationKind.create,
              patch: {
                'title': 'iOS 权限测试待办',
                'due_at': now.add(const Duration(hours: 2)).toIso8601String(),
                'remind_rules': [
                  {'id': 'r1', 'offset_minutes': 15},
                ],
              },
            ),
          ],
        ),
      );
      final session = LocalWorkspaceSession(
        commandStore,
        await commandStore.load(),
      );
      final service = FakeNotifications()
        ..access = const NotificationAccess(enabled: false, exact: true)
        ..grantOnRequest = false;
      final container = ProviderContainer(
        overrides: [
          localDatabaseProvider.overrideWith((ref) async => db),
          notificationServiceProvider.overrideWithValue(service),
          workspaceNowProvider.overrideWithValue(() => now),
          workspaceTimeZoneProvider.overrideWithValue(() async => 'UTC'),
          appPreferencesSnapshotProvider.overrideWith(
            (_) => const AppPreferences(
              language: 'zh',
              notifyDue: true,
              notifyMorning: false,
              notifyReport: false,
            ),
          ),
          initialAppLocationProvider.overrideWithValue(AppRoutes.settings),
        ],
      );
      container.read(localWorkspaceSessionProvider.notifier).state = session;
      container.read(todoListProvider);
      container.read(categoryListProvider);

      try {
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const ToWorkApp(),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pumpAndSettle();

        final copy = tester.element(find.byType(SettingsPage)).strings;
        // Zero prompt at startup; denied state never claims registration.
        expect(service.permissionRequests, 0);
        expect(service.notices, isEmpty);
        expect(
          find.text(copy.notificationsAreOffYourReminderRulesAre),
          findsOneWidget,
        );
        expect(find.text(copy.systemNotificationsEnabled), findsNothing);
        expect(find.text(copy.enableExactAlarms), findsNothing);
        expect(find.text(copy.enableNotifications), findsOneWidget);
        expect(find.text(copy.systemNotificationSettings), findsOneWidget);
        expect(
          tester
              .widget<Text>(find.text(copy.systemNotificationSettings))
              .maxLines,
          isNull,
        );
        expect(find.text(copy.checkAndRetry), findsOneWidget);

        await tester.enterText(
          find.byType(TextField),
          copy.notificationSettings,
        );
        await tester.pumpAndSettle();
        expect(
          find.text(copy.notificationsAreOffYourReminderRulesAre),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
        await tester.enterText(find.byType(TextField), '');
        await tester.pumpAndSettle();

        // Explicit request denied: rule stays persisted, still not registered.
        await tester.ensureVisible(find.text(copy.enableNotifications));
        await tester.tap(find.text(copy.enableNotifications));
        await tester.pumpAndSettle();
        expect(service.permissionRequests, 1);
        expect(service.notices, isEmpty);
        expect(
          find.text(copy.notificationsAreOffYourReminderRulesAre),
          findsOneWidget,
        );
        expect(find.text(copy.systemNotificationsEnabled), findsNothing);
        final persisted = (await commandStore.load()).todos.single;
        expect(persisted.data['remind_rules'], hasLength(1));

        // System settings entry reaches native adapter.
        await tester.ensureVisible(find.text(copy.systemNotificationSettings));
        await tester.tap(find.text(copy.systemNotificationSettings));
        await tester.pumpAndSettle();
        expect(service.settingsOpens, 1);

        // User grants in iOS Settings and returns to foreground -> rechecked
        // automatically without prompting again and schedules valid rule.
        service.access = const NotificationAccess(enabled: true, exact: true);
        for (final state in [
          AppLifecycleState.inactive,
          AppLifecycleState.hidden,
          AppLifecycleState.paused,
          AppLifecycleState.hidden,
          AppLifecycleState.inactive,
        ]) {
          tester.binding.handleAppLifecycleStateChanged(state);
        }
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pumpAndSettle();

        expect(service.permissionRequests, 1);
        expect(service.notices, hasLength(1));
        expect(service.notices.values.single.payload, contains('"kind":"due"'));
        expect(find.text(copy.systemNotificationsEnabled), findsOneWidget);
        expect(
          find.text(copy.notificationsAreOffYourReminderRulesAre),
          findsNothing,
        );
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        container.dispose();
        final cleanup = session.dispose().then((_) => db.close());
        await tester.pump();
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));
        await tester.pump(const Duration(milliseconds: 16));
        await cleanup;
      }
    },
  );

  testWidgets(
    'reminder editor keeps rules when denied, exposes settings and retry, and rechecks when returning to foreground',
    (tester) async {
      final now = DateTime.utc(2026, 12, 29, 8);
      final db = AppDatabase(NativeDatabase.memory());
      final prefsStore = SqliteAppPreferencesStore(db);
      final initialPrefs = await prefsStore.loadOrCreate();
      await prefsStore.update({
        'language': 'zh',
        'notify_due': true,
        'notify_morning': false,
        'notify_report': false,
      }, expectedVersion: initialPrefs.version);
      final commandStore = SqliteWorkspaceCommandStore(db, clock: () => now);
      await commandStore.execute(
        WorkspaceCommand(
          operationId: 'seed-editor-ios',
          actions: [
            WorkspaceMutation(
              actionId: 'a1',
              kind: WorkspaceEntityKind.todo,
              entityId: 'editor-todo',
              mutation: WorkspaceMutationKind.create,
              patch: {
                'title': '提醒编辑页待办',
                'due_at': now.add(const Duration(hours: 3)).toIso8601String(),
                'remind_rules': [
                  {'id': 'r1', 'offset_minutes': 15},
                ],
              },
            ),
          ],
        ),
      );
      final session = LocalWorkspaceSession(
        commandStore,
        await commandStore.load(),
      );
      final service = FakeNotifications()
        ..access = const NotificationAccess(enabled: false, exact: true)
        ..grantOnRequest = false;
      final container = ProviderContainer(
        overrides: [
          localDatabaseProvider.overrideWith((ref) async => db),
          notificationServiceProvider.overrideWithValue(service),
          workspaceNowProvider.overrideWithValue(() => now),
          workspaceTimeZoneProvider.overrideWithValue(() async => 'UTC'),
        ],
      );
      container.read(localWorkspaceSessionProvider.notifier).state = session;
      container.read(todoListProvider);
      container.read(categoryListProvider);

      try {
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              locale: const Locale('zh'),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: appLocalizationDelegates,
              theme: AppTheme.light,
              home: Scaffold(
                body: Consumer(
                  builder: (context, ref, _) {
                    final item = ref.watch(todoListProvider).single;
                    return TodoReminderEditor(
                      todo: item,
                      onChanged: (rules) => unawaited(
                        ref
                            .read(asyncTodoCommandsProvider)
                            .saveEdit(
                              item,
                              item.copyWith(remindRules: rules, remindAt: null),
                            ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pumpAndSettle();

        final copy = tester.element(find.byType(TodoReminderEditor)).strings;
        final ruleLabel = remindRuleLabel(
          container.read(todoListProvider).single.remindRules.single,
        );
        expect(service.permissionRequests, 0);
        expect(service.notices, isEmpty);
        expect(find.text(ruleLabel), findsOneWidget);
        expect(
          find.text(copy.notificationsAreOffYourReminderRulesAre),
          findsOneWidget,
        );
        expect(find.text(copy.enableNotifications), findsOneWidget);
        expect(find.text(copy.systemNotificationSettings), findsOneWidget);
        expect(find.text(copy.checkAndRetry), findsOneWidget);
        expect(find.text(copy.systemNotificationsEnabled), findsNothing);

        // User requests permission and denies -> rule remains in editor and DB.
        await tester.tap(find.text(copy.enableNotifications));
        await tester.pumpAndSettle();
        expect(service.permissionRequests, 1);
        expect(service.notices, isEmpty);
        expect(find.text(ruleLabel), findsOneWidget);
        expect(
          (await commandStore.load()).todos.single.data['remind_rules'],
          hasLength(1),
        );

        // Returning from inactive -> resumed (e.g. iOS system alert / switcher)
        // rechecks permission and schedules the retained rule automatically.
        service.access = const NotificationAccess(enabled: true, exact: true);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pumpAndSettle();

        expect(service.notices, hasLength(1));
        expect(service.notices.values.single.payload, contains('"kind":"due"'));
        expect(
          find.text(copy.notificationsAreOffYourReminderRulesAre),
          findsNothing,
        );
        expect(find.text(copy.enableNotifications), findsNothing);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        container.dispose();
        final cleanup = session.dispose().then((_) => db.close());
        await tester.pump();
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));
        await tester.pump(const Duration(milliseconds: 16));
        await cleanup;
      }
    },
  );
}
