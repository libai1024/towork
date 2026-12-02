import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/data/platform/today_widget_entry.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final channel in [
    TodayWidgetEntry.androidChannel,
    TodayWidgetEntry.iosChannel,
  ]) {
    group(channel.name, () {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

      late TodayWidgetEntry entry;
      late int opens;
      late int drains;
      late Object? pending;

      setUp(() {
        entry = TodayWidgetEntry(supported: true, channel: channel);
        opens = 0;
        drains = 0;
        pending = null;
        messenger.setMockMethodCallHandler(channel, (call) async {
          expect(call.method, 'takeOpenToday');
          drains++;
          final next = pending;
          pending = false;
          return next;
        });
      });

      tearDown(() {
        entry.dispose();
        messenger.setMockMethodCallHandler(channel, null);
      });

      Future<void> signal(String method) async {
        await messenger.handlePlatformMessage(
          channel.name,
          channel.codec.encodeMethodCall(MethodCall(method)),
          (_) {},
        );
        await pumpEventQueue();
      }

      test('cold request drains when Flutter starts listening', () async {
        pending = true;
        await entry.start(() => opens++);
        expect(opens, 1);
        await signal('openTodayAvailable');
        expect(opens, 1);
      });

      test(
        'warm signals drain new requests and ignore unknown events',
        () async {
          await entry.start(() => opens++);
          expect(opens, 0);
          pending = true;
          await signal('unrelated');
          expect(opens, 0);
          expect(drains, 1);
          await signal('openTodayAvailable');
          expect(opens, 1);
        },
      );

      test('an older host leaves the current route unchanged', () async {
        messenger.setMockMethodCallHandler(channel, null);
        await entry.start(() => opens++);
        expect(opens, 0);
      });

      test(
        'non-boolean replies and unsupported hosts do not open Today',
        () async {
          pending = '/todos';
          await entry.start(() => opens++);
          expect(opens, 0);
          await TodayWidgetEntry(
            supported: false,
            channel: channel,
          ).start(() => opens++);
          expect(opens, 0);
          expect(drains, 1);
        },
      );
    });
  }
}
