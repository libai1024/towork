import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/data/notifications/native_notification_service.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('dexterous.com/flutter/local_notifications');

  test('native reports unsupported on non-mobile/non-macOS hosts without plugin calls', () async {
    final calls = <MethodCall>[];
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      calls.add(call);
      return null;
    });
    addTearDown(() {
      debugDefaultTargetPlatformOverride = null;
      binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
    });
    final service = NativeNotificationService();
    expect(service.supported, isFalse);
    final access = await service.inspect();
    expect(access.supported, isFalse);
    expect(access.enabled, isFalse);
    expect(access.exact, isFalse);
    await service.initialize((_) {});
    await service.requestPermission();
    await service.requestExactPermission();
    await service.openSettings();
    expect(await service.pending(), isEmpty);
    expect(await service.deliveredPayloads(), isEmpty);
    await service.cancel(1);
    expect(calls, isEmpty);
  });

  test('iOS initializes without prompting, tracks deny/grant/revoke/restore, and wires schedule/pending/cancel/open', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    IOSFlutterLocalNotificationsPlugin.registerWith();
    final calls = <MethodCall>[];
    var osEnabled = false;
    var grantOnRequest = false;
    var returnNullPermissions = false;
    var failDeliveredRead = false;
    final pendingStore = <Map<String, Object?>>[];
    Map<String, Object?>? launchDetails = {
      'notificationLaunchedApp': true,
      'notificationResponse': {
        'notificationId': 42,
        'payload':
            '{"towork":1,"job_id":"j1","epoch":1,"todo_id":"t1","kind":"due"}',
        'notificationResponseType': 0,
      },
    };
    binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      calls.add(call);
      switch (call.method) {
        case 'initialize':
          return false;
        case 'getNotificationAppLaunchDetails':
          return launchDetails;
        case 'checkPermissions':
          if (returnNullPermissions) return null;
          return {
            'isEnabled': osEnabled,
            'isAlertEnabled': osEnabled,
            'isBadgeEnabled': false,
            'isSoundEnabled': osEnabled,
            'isProvisionalEnabled': false,
            'isCriticalEnabled': false,
            'isProvidesAppNotificationSettingsEnabled': false,
            'isCarPlayEnabled': false,
          };
        case 'requestPermissions':
          osEnabled = grantOnRequest;
          return grantOnRequest;
        case 'openAppNotificationSettings':
          return true;
        case 'zonedSchedule':
          final args = (call.arguments as Map).cast<String, Object?>();
          pendingStore.add({
            'id': args['id'],
            'title': args['title'],
            'body': args['body'],
            'payload': args['payload'],
          });
          return null;
        case 'pendingNotificationRequests':
          return pendingStore;
        case 'getActiveNotifications':
          if (failDeliveredRead) throw PlatformException(code: 'unavailable');
          return [
            {'id': 30, 'payload': 'delivered'},
            {'id': 31},
            {'payload': 'no ID'},
          ];
        case 'cancel':
          final id = call.arguments as int;
          pendingStore.removeWhere((item) => item['id'] == id);
          return null;
      }
      return null;
    });
    addTearDown(() {
      debugDefaultTargetPlatformOverride = null;
      binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
    });

    final service = NativeNotificationService();
    expect(service.supported, isTrue);

    final taps = <String?>[];
    await service.initialize(taps.add);
    final initCall = calls.singleWhere((c) => c.method == 'initialize');
    final initArgs = (initCall.arguments as Map).cast<String, Object?>();
    expect(initArgs['requestAlertPermission'], isFalse);
    expect(initArgs['requestBadgePermission'], isFalse);
    expect(initArgs['requestSoundPermission'], isFalse);
    expect(initArgs['requestProvisionalPermission'], isFalse);
    expect(initArgs['requestCriticalPermission'], isFalse);
    expect(calls.where((c) => c.method == 'requestPermissions'), isEmpty);
    expect(taps, [
      '{"towork":1,"job_id":"j1","epoch":1,"todo_id":"t1","kind":"due"}',
    ]);

    // Re-initializing the same service does not replay the launch payload.
    await service.initialize(taps.add);
    expect(taps, hasLength(1));

    // Before authorization: supported=true, enabled=false, exact=true.
    var access = await service.inspect();
    expect(access.supported, isTrue);
    expect(access.enabled, isFalse);
    expect(access.exact, isTrue);

    // Explicit request denied: stays disabled.
    grantOnRequest = false;
    await service.requestPermission();
    final reqArgs =
        (calls.lastWhere((c) => c.method == 'requestPermissions').arguments
                as Map)
            .cast<String, Object?>();
    expect(reqArgs['alert'], isTrue);
    expect(reqArgs['sound'], isTrue);
    expect(reqArgs['badge'], isFalse);
    expect(reqArgs['provisional'], isFalse);
    access = await service.inspect();
    expect(access.enabled, isFalse);
    expect(access.exact, isTrue);

    // Explicit request granted: becomes enabled.
    grantOnRequest = true;
    await service.requestPermission();
    access = await service.inspect();
    expect(access.enabled, isTrue);
    expect(access.exact, isTrue);

    // Revoked in iOS Settings -> inspect reflects disabled.
    osEnabled = false;
    access = await service.inspect();
    expect(access.enabled, isFalse);

    // Restored in iOS Settings -> inspect reflects enabled without prompting.
    final promptCountBeforeRestore = calls
        .where((c) => c.method == 'requestPermissions')
        .length;
    osEnabled = true;
    access = await service.inspect();
    expect(access.enabled, isTrue);
    expect(
      calls.where((c) => c.method == 'requestPermissions').length,
      promptCountBeforeRestore,
    );

    // Null permission response fails closed without throwing.
    returnNullPermissions = true;
    access = await service.inspect();
    expect(access.supported, isTrue);
    expect(access.enabled, isFalse);
    expect(access.exact, isTrue);
    returnNullPermissions = false;

    // iOS does not replicate Android exact alarm permission.
    final countBeforeExact = calls.length;
    await service.requestExactPermission();
    expect(calls.length, countBeforeExact);

    // Settings deep link.
    await service.openSettings();
    expect(calls.last.method, 'openAppNotificationSettings');

    // Schedule, pending, cancel.
    final at = DateTime.now().toUtc().add(const Duration(hours: 2));
    const payload =
        '{"towork":1,"language":"zh","job_id":"j2","epoch":3,"todo_id":"t2","kind":"due"}';
    await service.schedule(
      id: 101,
      at: at,
      title: '待办提醒',
      body: '提交报告',
      payload: payload,
      exact: true,
    );
    final scheduleArgs =
        (calls.lastWhere((c) => c.method == 'zonedSchedule').arguments as Map)
            .cast<String, Object?>();
    expect(scheduleArgs['id'], 101);
    expect(scheduleArgs['title'], '待办提醒');
    expect(scheduleArgs['body'], '提交报告');
    expect(scheduleArgs['payload'], payload);
    expect(scheduleArgs['timeZoneName'], 'Etc/UTC');
    final darwinDetails = (scheduleArgs['platformSpecifics'] as Map)
        .cast<String, Object?>();
    expect(darwinDetails['presentAlert'], isTrue);
    expect(darwinDetails['presentSound'], isTrue);
    expect(darwinDetails['presentBanner'], isTrue);
    expect(darwinDetails['presentList'], isTrue);

    final pending = await service.pending();
    expect(pending, hasLength(1));
    expect(pending.single.id, 101);
    expect(pending.single.payload, payload);
    expect(await service.deliveredPayloads(), {30: 'delivered'});
    failDeliveredRead = true;
    expect(await service.deliveredPayloads(), isEmpty);
    expect((await service.pending()).single.id, 101);

    await service.cancel(101);
    expect(calls.last.method, 'cancel');
    expect(calls.last.arguments, 101);
    expect(await service.pending(), isEmpty);

    // Runtime tap response forwards payload to foreground callback.
    final response = Completer<void>();
    binding.channelBuffers.push(
      channel.name,
      const StandardMethodCodec().encodeMethodCall(
        const MethodCall('didReceiveNotificationResponse', {
          'notificationId': 101,
          'payload': payload,
          'notificationResponseType': 0,
        }),
      ),
      (_) => response.complete(),
    );
    await response.future;
    expect(taps.last, payload);
  });

  test(
    'Android exact permission and scheduling modes remain unchanged',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      AndroidFlutterLocalNotificationsPlugin.registerWith();
      final calls = <MethodCall>[];
      var enabled = false;
      var exact = false;
      binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        calls.add(call);
        switch (call.method) {
          case 'initialize':
            return true;
          case 'getNotificationAppLaunchDetails':
            return null;
          case 'areNotificationsEnabled':
            return enabled;
          case 'canScheduleExactNotifications':
            return exact;
          case 'requestNotificationsPermission':
            enabled = true;
            return true;
          case 'requestExactAlarmsPermission':
            exact = true;
            return true;
          case 'openAppNotificationSettings':
            return true;
        }
        return null;
      });
      addTearDown(() {
        debugDefaultTargetPlatformOverride = null;
        binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
      });

      final service = NativeNotificationService();
      expect(service.supported, isTrue);
      await service.initialize((_) {});

      var access = await service.inspect();
      expect(access.supported, isTrue);
      expect(access.enabled, isFalse);
      expect(access.exact, isFalse);
      expect(await service.deliveredPayloads(), isEmpty);
      expect(
        calls.map((c) => c.method),
        isNot(contains('getActiveNotifications')),
      );

      await service.requestPermission();
      await service.requestExactPermission();
      expect(
        calls.map((c) => c.method),
        containsAll([
          'requestNotificationsPermission',
          'requestExactAlarmsPermission',
        ]),
      );
      access = await service.inspect();
      expect(access.enabled, isTrue);
      expect(access.exact, isTrue);

      final at = DateTime.now().toUtc().add(const Duration(hours: 1));
      const payload = '{"towork":1,"language":"en","kind":"due"}';
      await service.schedule(
        id: 11,
        at: at,
        title: 'Task',
        body: 'Inexact',
        payload: payload,
        exact: false,
      );
      var specifics =
          ((calls.last.arguments as Map)['platformSpecifics'] as Map)
              .cast<String, Object?>();
      expect(specifics['scheduleMode'], 'inexactAllowWhileIdle');

      await service.schedule(
        id: 12,
        at: at,
        title: 'Task',
        body: 'Exact',
        payload: payload,
        exact: true,
      );
      specifics = ((calls.last.arguments as Map)['platformSpecifics'] as Map)
          .cast<String, Object?>();
      expect(specifics['scheduleMode'], 'exactAllowWhileIdle');

      await service.cancel(12);
      expect(calls.last.method, 'cancel');
      expect(calls.last.arguments, {'id': 12, 'tag': null});
    },
  );

  test(
    'macOS initialization, permissions and scheduling remain unchanged',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      MacOSFlutterLocalNotificationsPlugin.registerWith();
      final calls = <MethodCall>[];
      var enabled = false;
      binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        calls.add(call);
        switch (call.method) {
          case 'initialize':
            return false;
          case 'getNotificationAppLaunchDetails':
            return null;
          case 'checkPermissions':
            return {
              'isEnabled': enabled,
              'isAlertEnabled': enabled,
              'isBadgeEnabled': false,
              'isSoundEnabled': enabled,
              'isProvisionalEnabled': false,
              'isCriticalEnabled': false,
              'isProvidesAppNotificationSettingsEnabled': false,
            };
          case 'requestPermissions':
            enabled = true;
            return true;
          case 'openAppNotificationSettings':
            return true;
        }
        return null;
      });
      addTearDown(() {
        debugDefaultTargetPlatformOverride = null;
        binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
      });

      final service = NativeNotificationService();
      expect(service.supported, isTrue);
      await service.initialize((_) {});
      final initArgs =
          (calls.singleWhere((c) => c.method == 'initialize').arguments as Map)
              .cast<String, Object?>();
      expect(initArgs['requestAlertPermission'], isFalse);
      expect(initArgs['requestBadgePermission'], isFalse);
      expect(initArgs['requestSoundPermission'], isFalse);

      var access = await service.inspect();
      expect(access.enabled, isFalse);
      expect(access.exact, isTrue);
      expect(await service.deliveredPayloads(), isEmpty);
      expect(
        calls.map((c) => c.method),
        isNot(contains('getActiveNotifications')),
      );

      await service.requestPermission();
      access = await service.inspect();
      expect(access.enabled, isTrue);
      expect(access.exact, isTrue);

      final countBeforeExact = calls.length;
      await service.requestExactPermission();
      expect(calls.length, countBeforeExact);

      final at = DateTime.now().toUtc().add(const Duration(hours: 1));
      await service.schedule(
        id: 21,
        at: at,
        title: '提醒',
        body: 'macOS',
        payload: '{"towork":1,"language":"zh","kind":"due"}',
        exact: true,
      );
      expect(calls.last.method, 'zonedSchedule');
      await service.openSettings();
      expect(calls.last.method, 'openAppNotificationSettings');
      await service.cancel(21);
      expect(calls.last.method, 'cancel');
      expect(calls.last.arguments, 21);
    },
  );

  test('background initialization preserves foreground tap routing and ignores launch navigation', () async {
    var launchChecks = 0;
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    AndroidFlutterLocalNotificationsPlugin.registerWith();
    binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      if (call.method == 'getNotificationAppLaunchDetails') {
        launchChecks++;
        return null;
      }
      return true;
    });
    addTearDown(() {
      debugDefaultTargetPlatformOverride = null;
      binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
    });
    final taps = <String?>[];
    await NativeNotificationService().initialize(taps.add);
    await NativeNotificationService(background: true)
        .initialize((_) => fail('background cannot navigate'));
    final response = Completer<void>();
    binding.channelBuffers.push(
      channel.name,
      const StandardMethodCodec().encodeMethodCall(
        const MethodCall('didReceiveNotificationResponse', {
          'notificationId': 1,
          'payload': 'target',
          'notificationResponseType': 0,
        }),
      ),
      (_) => response.complete(),
    );
    await response.future;
    expect(taps, ['target']);
    expect(launchChecks, 1);
  });
}
