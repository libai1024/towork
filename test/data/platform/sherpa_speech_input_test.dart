import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/data/platform/offline_asr_decoder.dart';
import 'package:towork/data/platform/offline_asr_model_store.dart';
import 'package:towork/data/platform/sherpa_speech_input.dart';
import 'package:towork/data/platform/vad_streaming_transcriber.dart';
import 'package:towork/domain/speech/speech_input.dart';

class _Store extends OfflineAsrModelStore {
  _Store() : super(Dio(), root: Directory.systemTemp);
  @override
  bool get isReady => true;
}

class _Recorder implements InterruptibleAsrRecorder {
  final pauses = StreamController<void>.broadcast();
  @override
  Stream<void> get interruptions => pauses.stream;
  final chunks = StreamController<Uint8List>.broadcast();
  final permissions = <bool>[];
  int starts = 0, stops = 0, disposals = 0;
  Completer<bool>? permissionGate;
  Completer<void>? startGate;
  bool closeOnStop = false;
  @override
  Future<bool> hasPermission({bool request = true}) async {
    permissions.add(request);
    return permissionGate == null ? true : await permissionGate!.future;
  }

  @override
  Future<Stream<Uint8List>> startPcm() async {
    starts++;
    await startGate?.future;
    return chunks.stream;
  }

  @override
  Future<void> stopPcm() async {
    stops++;
    if (closeOnStop) await chunks.close();
  }

  @override
  Future<void> dispose() async {
    disposals++;
  }
}

class _Decoder implements AsrDecoder {
  int decodes = 0, feeds = 0, finishes = 0, begins = 0, warmUps = 0;
  Completer<void>? warmGate;
  Completer<String>? gate;

  /// Simulates a loaded VAD: each feed returns the scripted stream state.
  bool streaming = false;
  final fedSamples = <int>[];
  final states = <AsrStreamState>[];
  Completer<void>? feedGate;
  String finished = '明天开会。';
  bool feedError = false;
  @override
  Future<void> warmUp(AsrEngineConfig config) async {
    warmUps++;
    await warmGate?.future;
  }

  @override
  Future<String> decode(Float32List samples) async {
    decodes++;
    return gate == null ? '明天开会' : gate!.future;
  }

  @override
  Future<bool> beginStream() async {
    begins++;
    return streaming;
  }

  @override
  Future<AsrStreamState> feedStream(Float32List samples) async {
    feeds++;
    if (feedError) throw StateError('native feed failed');
    fedSamples.add(samples.length);
    await feedGate?.future;
    return states.isEmpty ? AsrStreamState.empty : states.removeAt(0);
  }

  @override
  Future<String> finishStream() async {
    finishes++;
    return finished;
  }

  @override
  Future<void> dispose() async {}
}

void main() {
  late _Recorder recorder;
  late _Decoder decoder;
  late SherpaSpeechInput input;
  late List<SpeechEvent> events;
  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    recorder = _Recorder();
    decoder = _Decoder();
    input = SherpaSpeechInput(
      store: _Store(),
      recorderFactory: () async => recorder,
      decoder: decoder,
    );
    events = [];
    input.events
        .where((event) => event.kind != SpeechEventKind.level)
        .listen(events.add);
  });
  tearDown(() async {
    await input.dispose();
    await recorder.chunks.close();
    await recorder.pauses.close();
  });
  Future<void> record() async {
    await input.start('one', locale: 'zh-CN', onDevice: true);
    recorder.chunks.add(Uint8List(32000));
    await Future<void>.delayed(Duration.zero);
  }

  test(
    'cancel during model loading frees the slot before any recorder opens',
    () async {
      final slowLoad = Completer<AsrEngineConfig?>();
      final engine = SherpaSpeechInput.engineOf(_Store());
      var loads = 0;
      var recorders = 0;
      final slow = SherpaSpeechInput(
        loadEngine: () async => ++loads == 1 ? slowLoad.future : engine,
        recorderFactory: () async {
          recorders++;
          return recorder;
        },
        decoder: decoder,
      );
      addTearDown(slow.dispose);
      final first = slow.start('old', locale: 'zh-CN', onDevice: true);
      await slow.cancel('old');
      final retry = slow.start('new', locale: 'zh-CN', onDevice: true);
      slowLoad.complete(engine);
      await Future.wait([first, retry]);
      expect(recorders, 1);
      expect(recorder.starts, 1);
      await slow.cancel('new');
      expect(recorder.disposals, 1);
    },
  );

  test(
    'a late permission check cannot open the microphone after release',
    () async {
      final gate = recorder.permissionGate = Completer<bool>();
      final start = input.start('one', locale: 'zh-CN', onDevice: true);
      await Future<void>.delayed(Duration.zero);
      expect(recorder.permissions, [false]);
      await input.cancel('one');
      gate.complete(true);
      await start;
      expect(recorder.starts, 0);
      expect(recorder.disposals, 1);
      expect(decoder.warmUps, 0);
      expect(events, isEmpty);
    },
  );

  test('a cancelled in-flight PCM start cannot block a clean retry', () async {
    final gate = recorder.startGate = Completer<void>();
    final first = input.start('one', locale: 'zh-CN', onDevice: true);
    await Future<void>.delayed(Duration.zero);
    expect(recorder.starts, 1);
    await input.cancel('one');
    recorder.startGate = null;
    final retry = input.start('two', locale: 'zh-CN', onDevice: true);
    gate.complete();
    await Future.wait([first, retry]);
    expect(recorder.disposals, 1);
    expect(recorder.stops, 1);
    expect(events.single.captureId, 'two');
    await input.cancel('two');
    expect(recorder.disposals, 2);
  });

  test(
    'cancelling while warming up never resets the next speech stream',
    () async {
      final gate = decoder.warmGate = Completer<void>();
      await record();
      await input.cancel('one');
      gate.complete();
      await Future<void>.delayed(Duration.zero);
      expect(decoder.begins, 0);
      expect(recorder.disposals, 1);
    },
  );

  test(
    'leaving during engine lookup never requests microphone permission',
    () async {
      var active = true;
      final preparing = input.prepare('zh-CN', isCurrent: () => active);
      active = false;
      await expectLater(preparing, throwsA(isA<SpeechFailure>()));
      expect(recorder.permissions, isEmpty);
      expect(recorder.disposals, 0);
    },
  );

  test(
    'recording and streaming only resolve the selected model once',
    () async {
      var loads = 0;
      final fixed = SherpaSpeechInput(
        loadEngine: () async {
          loads++;
          return SherpaSpeechInput.engineOf(_Store());
        },
        recorderFactory: () async => recorder,
        decoder: decoder,
      );
      addTearDown(fixed.dispose);
      await fixed.start('one', locale: 'zh-CN', onDevice: true);
      recorder.chunks.add(Uint8List(32000));
      await Future<void>.delayed(Duration.zero);
      await fixed.stop('one');
      expect(loads, 1);
      expect(decoder.warmUps, 1);
      expect(decoder.decodes, 1);
    },
  );

  test('诊断不安装资源，安装失败仍允许下一次主动录音重试', () async {
    var loads = 0;
    bool available = false;
    final offline = SherpaSpeechInput(
      inspectReady: () async => available,
      loadEngine: () async {
        loads++;
        return SherpaSpeechInput.engineOf(_Store());
      },
      recorderFactory: () async => recorder,
    );
    addTearDown(offline.dispose);
    expect((await offline.inspect('zh-CN')).available, isFalse);
    expect(loads, 0);
    expect(recorder.permissions, isEmpty);
    expect((await offline.prepare('zh-CN')).available, isTrue);
    expect(loads, 1);
    available = true;
    expect((await offline.inspect('zh-CN')).authorized, isTrue);
    expect(recorder.permissions, [true, false]);
    expect(loads, 1);
  });

  test('Linux reports the offline recognizer unavailable without opening a recorder', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    final caps = await input.inspect('zh-CN');
    expect(caps.available, isFalse);
    expect(recorder.permissions, isEmpty);
  });

  test(
    'inspection never requests permission and disposes its temporary recorder',
    () async {
      await input.inspect('zh-CN');
      expect(recorder.permissions, [false]);
      expect(recorder.disposals, 1);
    },
  );
  test(
    'stop without stream done still decodes and releases the microphone',
    () async {
      await record();
      await input.stop('one');
      expect(events.map((e) => e.kind), [
        SpeechEventKind.listening,
        SpeechEventKind.finalResult,
        SpeechEventKind.ended,
      ]);
      expect(events[1].text, '明天开会');
      expect(decoder.decodes, 1);
      expect(recorder.stops, 1);
      expect(recorder.disposals, 1);
    },
  );
  test('stream done racing stop decodes once', () async {
    recorder.closeOnStop = true;
    await record();
    await input.stop('one');
    await Future<void>.delayed(Duration.zero);
    expect(decoder.decodes, 1);
    expect(
      events.where((e) => e.kind == SpeechEventKind.finalResult),
      hasLength(1),
    );
  });
  test('cancel during inference suppresses the late transcript', () async {
    decoder.gate = Completer();
    await record();
    final stopping = input.stop('one');
    await Future<void>.delayed(Duration.zero);
    expect(decoder.decodes, 1);
    await input.cancel('one');
    decoder.gate!.complete('不能发送');
    await stopping;
    expect(events.where((e) => e.kind == SpeechEventKind.finalResult), isEmpty);
    expect(recorder.disposals, 1);
  });
  test(
    'audio error releases the microphone and emits only one failure',
    () async {
      await record();
      recorder.chunks.addError(StateError('microphone lost'));
      await Future<void>.delayed(Duration.zero);
      expect(
        events.where((e) => e.kind == SpeechEventKind.error),
        hasLength(1),
      );
      expect(recorder.disposals, 1);
      expect(decoder.decodes, 0);
    },
  );
  for (final streaming in [true, false]) {
    test('音频焦点被系统拿走时停止一次并解完最后一段，流式=$streaming', () async {
      decoder.streaming = streaming;
      await record();
      final ended = input.events.firstWhere(
        (e) => e.kind == SpeechEventKind.ended,
      );
      recorder.pauses
        ..add(null)
        ..add(null);
      await ended.timeout(const Duration(seconds: 2));
      expect(events.map((event) => event.kind), [
        SpeechEventKind.listening,
        SpeechEventKind.interrupted,
        SpeechEventKind.finalResult,
        SpeechEventKind.ended,
      ]);
      expect(events[2].text, startsWith('明天开会'));
      expect(recorder.stops, 1);
      expect(recorder.disposals, 1);
      expect(recorder.pauses.hasListener, isFalse);
      expect(decoder.finishes, streaming ? 1 : 0);
      expect(decoder.decodes, streaming ? 0 : 1);
      await input.start('two', locale: 'zh-CN', onDevice: true);
      expect(events.last.captureId, 'two');
      expect(events.last.kind, SpeechEventKind.listening);
      await input.cancel('two');
      expect(recorder.stops, 2);
      expect(recorder.pauses.hasListener, isFalse);
    });
  }

  test('打开麦克风时被打断不进入录音，迟到的启动不能占用下一次录音', () async {
    final gate = recorder.startGate = Completer<void>();
    final pending = input.start('opening', locale: 'zh-CN', onDevice: true);
    await Future<void>.delayed(Duration.zero);
    expect(recorder.pauses.hasListener, isTrue);
    recorder.pauses.add(null);
    await Future<void>.delayed(Duration.zero);
    expect(events.single.error, SpeechFailureCode.interrupted);
    expect(recorder.stops, 1);
    expect(recorder.disposals, 1);
    recorder.startGate = null;
    await input.start('next', locale: 'zh-CN', onDevice: true);
    gate.complete();
    await pending;
    expect(events, hasLength(2));
    expect(events.last.captureId, 'next');
    expect(events.last.kind, SpeechEventKind.listening);
  });

  test('暂停和用户松手重叠时只收尾一次，取消后不写入迟到结果', () async {
    final gate = decoder.gate = Completer<String>();
    await record();
    recorder.pauses.add(null);
    await Future<void>.delayed(Duration.zero);
    final stopping = input.stop('one');
    await input.cancel('one');
    gate.complete('不要写回');
    await stopping;
    expect(events.map((e) => e.kind), [
      SpeechEventKind.listening,
      SpeechEventKind.interrupted,
    ]);
    expect(recorder.stops, 1);
    expect(recorder.disposals, 1);
    expect(decoder.decodes, 1);
  });

  test('empty audio ends as noResult without invoking the model', () async {
    await input.start('one', locale: 'zh-CN', onDevice: true);
    await input.stop('one');
    expect(events.last.error, SpeechFailureCode.noResult);
    expect(decoder.decodes, 0);
  });
  test(
    'dispose while recording releases native recorder exactly once',
    () async {
      await record();
      await input.dispose();
      await input.dispose();
      expect(recorder.disposals, 1);
      expect(recorder.stops, 1);
    },
  );

  test('a listener can start the next capture right after the final', () async {
    final next = Completer<void>();
    input.events.listen((event) {
      if (event.captureId == 'one' &&
          event.kind == SpeechEventKind.finalResult) {
        next.complete(input.start('two', locale: 'zh-CN', onDevice: true));
      }
    });
    await record();
    await input.stop('one');
    await next.future;
    expect(events.last.captureId, 'two');
    expect(events.last.kind, SpeechEventKind.listening);
  });

  group('VAD streaming', () {
    setUp(() => decoder.streaming = true);
    Future<void> settle() async {
      for (var i = 0; i < 5; i++) {
        await Future<void>.delayed(Duration.zero);
      }
    }

    test('emits live partials and finishes from the stream', () async {
      decoder.states
        ..add(const AsrStreamState('', '明天'))
        ..add(const AsrStreamState('明天开会。', ''));
      await input.start('one', locale: 'zh-CN', onDevice: true);
      recorder.chunks.add(Uint8List(3200));
      await settle();
      recorder.chunks.add(Uint8List(3200));
      await settle();
      await input.stop('one');
      expect(events.map((e) => e.kind), [
        SpeechEventKind.listening,
        SpeechEventKind.partial,
        SpeechEventKind.partial,
        SpeechEventKind.finalResult,
        SpeechEventKind.ended,
      ]);
      expect(events[1].text, '明天');
      expect(events[2].text, '明天开会。');
      expect(events[3].text, '明天开会。');
      expect(decoder.finishes, 1);
      expect(decoder.decodes, 0, reason: '流式会话已出字，松开后不再整段重解');
    });

    test(
      'audio arriving during a slow feed coalesces into one request',
      () async {
        decoder.feedGate = Completer();
        await input.start('one', locale: 'zh-CN', onDevice: true);
        recorder.chunks.add(Uint8List(1600));
        await settle();
        for (var i = 0; i < 4; i++) {
          recorder.chunks.add(Uint8List(1600));
        }
        await settle();
        expect(decoder.feeds, 1);
        decoder.feedGate!.complete();
        await settle();
        expect(decoder.fedSamples, [800, 3200]);
        await input.stop('one');
      },
    );

    test('VAD hearing no speech ends as noResult, no full decode', () async {
      decoder.finished = '';
      await record();
      await input.stop('one');
      expect(decoder.finishes, 1);
      expect(decoder.decodes, 0, reason: '整段解码近乎静音会臆造文字');
      expect(events.last.error, SpeechFailureCode.noResult);
    });

    test('a failed stream falls back to one full decode', () async {
      decoder.feedError = true;
      await record();
      await input.stop('one');
      expect(decoder.finishes, 0);
      expect(decoder.decodes, 1);
      expect(
        events.firstWhere((e) => e.kind == SpeechEventKind.finalResult).text,
        '明天开会',
      );
    });

    test('cancel while a feed is in flight emits nothing more', () async {
      decoder.feedGate = Completer();
      decoder.states.add(const AsrStreamState('', '不能出现'));
      await record();
      await input.cancel('one');
      decoder.feedGate!.complete();
      await settle();
      expect(events.map((e) => e.kind), [SpeechEventKind.listening]);
      expect(recorder.disposals, 1);
    });
  });
}
