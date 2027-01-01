import 'dart:convert';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart'
    show MissingPluginException, PlatformException;

import '../../l10n/generated/app_localizations.dart';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

import '../../domain/notifications/notification_service.dart';

class NativeNotificationService implements NotificationService {
  NativeNotificationService({
    FlutterLocalNotificationsPlugin? plugin,
    this.background = false,
  }) : plugin = plugin ?? FlutterLocalNotificationsPlugin();
  final FlutterLocalNotificationsPlugin plugin;
  final bool background;
  bool _launchChecked = false;
  static void Function(String?)? _foregroundOpen;
  static const _darwinInit = DarwinInitializationSettings(
    requestAlertPermission: false,
    requestBadgePermission: false,
    requestSoundPermission: false,
  );
  static const _darwinDetails = DarwinNotificationDetails(
    presentAlert: true,
    presentSound: true,
    presentBanner: true,
    presentList: true,
  );
  @override
  bool get supported =>
      !kIsWeb &&
      {
        TargetPlatform.android,
        TargetPlatform.iOS,
        TargetPlatform.macOS,
      }.contains(defaultTargetPlatform);
  AndroidFlutterLocalNotificationsPlugin? get _android => plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();
  IOSFlutterLocalNotificationsPlugin? get _ios => plugin
      .resolvePlatformSpecificImplementation<
        IOSFlutterLocalNotificationsPlugin
      >();
  MacOSFlutterLocalNotificationsPlugin? get _mac => plugin
      .resolvePlatformSpecificImplementation<
        MacOSFlutterLocalNotificationsPlugin
      >();
  @override
  Future<void> initialize(void Function(String?) onOpen) async {
    if (!supported) return;
    if (!background) _foregroundOpen = onOpen;
    await plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('ic_stat_towork'),
        iOS: _darwinInit,
        macOS: _darwinInit,
      ),
      onDidReceiveNotificationResponse: (event) =>
          _foregroundOpen?.call(event.payload),
    );
    if (background || _launchChecked) return;
    _launchChecked = true;
    final launch = await plugin.getNotificationAppLaunchDetails();
    if (launch?.didNotificationLaunchApp == true) {
      onOpen(launch?.notificationResponse?.payload);
    }
  }

  @override
  Future<NotificationAccess> inspect() async {
    if (!supported) {
      return const NotificationAccess(
        enabled: false,
        exact: false,
        supported: false,
      );
    }
    if (_android case final android?) {
      return NotificationAccess(
        enabled: await android.areNotificationsEnabled() ?? false,
        exact: await android.canScheduleExactNotifications() ?? false,
      );
    }
    if (_ios case final ios?) {
      return NotificationAccess(
        enabled: (await ios.checkPermissions())?.isEnabled ?? false,
        exact: true,
      );
    }
    return NotificationAccess(
      enabled: (await _mac?.checkPermissions())?.isEnabled ?? false,
      exact: true,
    );
  }

  @override
  Future<void> requestPermission() async {
    if (!supported) return;
    if (_android case final android?) {
      await android.requestNotificationsPermission();
    } else if (_ios case final ios?) {
      await ios.requestPermissions(alert: true, sound: true);
    } else {
      await _mac?.requestPermissions(alert: true, sound: true);
    }
  }

  @override
  Future<void> requestExactPermission() async {
    if (!supported || defaultTargetPlatform != TargetPlatform.android) return;
    await _android?.requestExactAlarmsPermission();
  }

  @override
  Future<void> openSettings() async {
    if (!supported) return;
    await plugin.openAppNotificationSettings();
  }

  @override
  Future<List<PendingNotice>> pending() async {
    if (!supported) return const [];
    return [
      for (final p in await plugin.pendingNotificationRequests())
        PendingNotice(p.id, p.payload),
    ];
  }

  @override
  Future<Map<int, String>> deliveredPayloads() async {
    if (!supported || defaultTargetPlatform != TargetPlatform.iOS) {
      return const {};
    }
    try {
      return {
        for (final notice in await plugin.getActiveNotifications())
          if (notice.id != null && notice.payload != null)
            notice.id!: notice.payload!,
      };
    } on MissingPluginException {
      return const {};
    } on PlatformException {
      // A notification center read failure must not block future reminders.
      return const {};
    }
  }

  @override
  Future<void> cancel(int id) async {
    if (!supported) return;
    await plugin.cancel(id: id);
  }

  @override
  Future<void> schedule({
    required int id,
    required DateTime at,
    required String title,
    required String body,
    required String payload,
    required bool exact,
  }) async {
    if (!supported) return;
    final language = (jsonDecode(payload) as Map)['language'];
    final locale = Locale(
      language is String && language.isNotEmpty ? language : 'zh',
    );
    final copy = lookupAppLocalizations(
      AppLocalizations.delegate.isSupported(locale)
          ? locale
          : const Locale('zh'),
    );
    await plugin.zonedSchedule(
      id: id,
      title: title,
      body: body,
      payload: payload,
      scheduledDate: tz.TZDateTime.from(at.toUtc(), tz.UTC),
      androidScheduleMode: exact
          ? AndroidScheduleMode.exactAllowWhileIdle
          : AndroidScheduleMode.inexactAllowWhileIdle,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          'towork_reminders_v1',
          copy.tasksAndDailyDigest,
          channelDescription: copy.yourTaskRemindersAndDailyDigests,
          importance: Importance.high,
          priority: Priority.high,
          visibility: NotificationVisibility.private,
        ),
        iOS: _darwinDetails,
        macOS: _darwinDetails,
      ),
    );
  }
}
