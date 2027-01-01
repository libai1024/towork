import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/data/platform/today_widget_entry.dart';
import 'package:towork/data/platform/voice_shortcut_entry.dart';
import 'package:towork/domain/capture/capture_models.dart';
import 'package:towork/domain/voice_shortcuts/voice_shortcut.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  for (final (channel, defaultSource) in [
    (VoiceShortcutEntry.iosChannel, VoiceShortcutSource.iosAppIntent),
    (VoiceShortcutEntry.androidChannel, VoiceShortcutSource.androidWidget),
  ]) {
    group(channel.name, () {
      late VoiceShortcutEntry entry;
      late List<VoiceShortcutRequest> received;
      late List<String> acknowledged;
      late int drains;
      late Object? pending;

      setUp(() {
        entry = VoiceShortcutEntry(supported: true, channel: channel);
        received = [];
        acknowledged = [];
        drains = 0;
        pending = null;
        messenger.setMockMethodCallHandler(channel, (call) async {
          switch (call.method) {
            case 'takeVoiceCapture':
              drains++;
              final next = pending;
              pending = null;
              return next;
            case 'acknowledgeVoiceCapture':
              final args = call.arguments as Map<Object?, Object?>;
              acknowledged.add(args['requestId'] as String);
              return null;
            default:
              fail('Unexpected method ${call.method}');
          }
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

      test(
        'cold-start request drains once and maps to systemShortcut',
        () async {
          pending = {
            'requestId': 'vc_cold_1',
            'source': defaultSource.wire,
            'issuedAtMs': 1700000000000,
            'consumed': false,
          };
          await entry.start(received.add);
          expect(received, hasLength(1));
          expect(received.single.requestId, 'vc_cold_1');
          expect(received.single.source, defaultSource);
          expect(received.single.captureSource, CaptureSource.systemShortcut);

          await signal('voiceCaptureAvailable');
          expect(received, hasLength(1));
        },
      );

      test(
        'warm signal drains new request and ignores unrelated methods',
        () async {
          await entry.start(received.add);
          expect(received, isEmpty);
          expect(drains, 1);

          pending = {
            'requestId': 'vc_warm_2',
            'source': VoiceShortcutSource.iosControlCenter.wire,
            'issuedAtMs': 1700000001000,
          };
          await signal('unrelatedSignal');
          expect(received, isEmpty);
          expect(drains, 1);

          await signal('voiceCaptureAvailable');
          expect(received, hasLength(1));
          expect(received.single.requestId, 'vc_warm_2');
          expect(received.single.source, VoiceShortcutSource.iosControlCenter);
        },
      );

      test('acknowledge forwards trimmed valid request IDs only', () async {
        await entry.acknowledge('  vc_ack_1  ');
        await entry.acknowledge('   ');
        await entry.acknowledge('invalid id with spaces');
        expect(acknowledged, ['vc_ack_1']);
      });

      test(
        'malformed payloads and unsupported or older hosts degrade safely',
        () async {
          for (final invalid in <Object?>[
            'not-a-map',
            {'requestId': '', 'source': defaultSource.wire},
            {'requestId': 'bad space', 'source': defaultSource.wire},
            {'requestId': 'a' * 129, 'source': defaultSource.wire},
            {'requestId': 'vc_ok', 'source': 'unknown_source'},
            {
              'requestId': 'vc_ok',
              'source': defaultSource.wire,
              'issuedAtMs': -1,
            },
          ]) {
            pending = invalid;
            expect(await entry.takePending(), isNull, reason: '$invalid');
          }

          messenger.setMockMethodCallHandler(channel, null);
          expect(await entry.takePending(), isNull);
          await entry.acknowledge('vc_old_host');

          messenger.setMockMethodCallHandler(
            channel,
            (_) async => throw PlatformException(code: 'unavailable'),
          );
          expect(await entry.takePending(), isNull);
          await entry.acknowledge('vc_err_host');

          final disabled = VoiceShortcutEntry(
            supported: false,
            channel: channel,
          );
          addTearDown(disabled.dispose);
          expect(await disabled.takePending(), isNull);
        },
      );
    });
  }

  test(
    'Today widget and voice shortcut channels stay strictly isolated',
    () async {
      var todayOpens = 0;
      final voiceRequests = <VoiceShortcutRequest>[];
      Object? todayPending = true;
      Object? voicePending;

      messenger.setMockMethodCallHandler(TodayWidgetEntry.iosChannel, (
        call,
      ) async {
        final next = todayPending;
        todayPending = false;
        return next;
      });
      messenger.setMockMethodCallHandler(VoiceShortcutEntry.iosChannel, (
        call,
      ) async {
        if (call.method == 'takeVoiceCapture') {
          final next = voicePending;
          voicePending = null;
          return next;
        }
        return null;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(TodayWidgetEntry.iosChannel, null);
        messenger.setMockMethodCallHandler(VoiceShortcutEntry.iosChannel, null);
      });

      final today = TodayWidgetEntry(
        supported: true,
        channel: TodayWidgetEntry.iosChannel,
      );
      final voice = VoiceShortcutEntry(
        supported: true,
        channel: VoiceShortcutEntry.iosChannel,
      );
      addTearDown(() {
        today.dispose();
        voice.dispose();
      });

      await today.start(() => todayOpens++);
      await voice.start(voiceRequests.add);
      expect(todayOpens, 1);
      expect(voiceRequests, isEmpty);

      voicePending = {
        'requestId': 'ios_vc_isolated',
        'source': 'ios_app_intent',
        'issuedAtMs': 42,
      };
      await messenger.handlePlatformMessage(
        VoiceShortcutEntry.iosChannel.name,
        VoiceShortcutEntry.iosChannel.codec.encodeMethodCall(
          const MethodCall('voiceCaptureAvailable'),
        ),
        (_) {},
      );
      await pumpEventQueue();
      expect(todayOpens, 1);
      expect(voiceRequests.map((r) => r.requestId), ['ios_vc_isolated']);
    },
  );
}
