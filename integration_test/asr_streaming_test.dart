import 'dart:async';
import 'dart:math' as math;
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart' show MethodChannel, PlatformException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:towork/app/capture/quick_capture_service.dart';
import 'package:towork/app/capture/quick_capture_session_controller.dart';
import 'package:towork/app/speech_provider.dart';
import 'package:towork/app/workspace_ui_commands.dart';
import 'package:towork/data/local/app_database.dart';
import 'package:towork/data/local/capture_schema.dart';
import 'package:towork/data/local/capture_store.dart';
import 'package:towork/data/local/workspace_command_store.dart';
import 'package:towork/data/platform/offline_asr_decoder.dart';
import 'package:towork/data/platform/offline_asr_model_store.dart';
import 'package:towork/data/platform/sherpa_speech_input.dart';
import 'package:towork/data/repositories/category_repository.dart';
import 'package:towork/data/repositories/todo_repository.dart';
import 'package:towork/domain/capture/capture_models.dart';
import 'package:towork/domain/speech/speech_input.dart';

import 'fixtures/paced_audio.dart';
import 'fixtures/zh_en_sample_wav.dart';
import 'fixtures/zh_sample_wav.dart';

/// Real-FFI acceptance of the bundled SenseVoice + VAD streaming recognizer.
///
/// Use production providers, including Android streaming and direct iOS
/// bundle access. Audio is replayed through the capture
/// path in 100 ms chunks at real-time pace, as the microphone delivers it,
/// so partial timings mean what they would on a phone (emulator CPU, not a
/// device benchmark).
///
///     flutter test integration_test/asr_streaming_test.dart -d emulator-5554
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  late OfflineAsrModelStore senseVoice, vad;
  setUpAll(() async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final clock = Stopwatch()..start();
    container.read(prefetchOfflineSpeechProvider)();
    senseVoice = await container.read(offlineAsrStoreProvider.future);
    vad = await container.read(offlineVadStoreProvider.future);
    if (Platform.isIOS) {
      for (final path in [
        senseVoice.modelPath,
        senseVoice.tokensPath,
        vad.modelPath,
      ]) {
        expect(path, contains('.app/'));
        expect(path, contains('flutter_assets/'));
        expect(await File(path).exists(), isTrue);
      }
      expect(senseVoice.usesBundledFiles && vad.usesBundledFiles, isTrue);
    }
    // ignore: avoid_print
    print('Bundled model install: ${clock.elapsedMilliseconds} ms');
  });

  if (Platform.isIOS) {
    testWidgets(
      'reject a vocabulary with the right size but an invalid digest',
      (_) async {
        final spec = senseVoice.spec;
        final name = spec.tokensFile!;
        final path = await const MethodChannel('towork/assets')
            .invokeMethod<String>('verifiedSpeechAsset', {
              'asset': '${spec.assetDir}/$name',
              'bytes': spec.files[name],
              'sha256': '0' * 64,
            });
        expect(path, isNull);
      },
    );
  }

  if (Platform.isAndroid) {
    testWidgets('insufficient space leaves no partial copy', (_) async {
      final scratch = await Directory.systemTemp.createTemp('speech-check');
      addTearDown(() => scratch.delete(recursive: true));
      final target = File('${scratch.path}/check.part');
      await expectLater(
        const MethodChannel('towork/assets').invokeMethod<void>('copyAsset', {
          'asset': '${vad.spec.assetDir}/${vad.spec.modelFile}',
          'target': target.path,
          'bytes': 1 << 50,
        }),
        throwsA(
          isA<PlatformException>().having((e) => e.code, 'code', 'no_space'),
        ),
      );
      expect(await target.exists(), isFalse);
      expect(senseVoice.usesBundledFiles, isFalse);
    });
  }

  testWidgets('bundled SenseVoice + VAD previews Chinese with punctuation', (
    tester,
  ) async {
    expect(senseVoice.isReady, isTrue, reason: '随包 SenseVoice 应安装成功');
    expect(vad.isReady, isTrue, reason: '随包 VAD 应安装成功');
    final engine = SherpaSpeechInput.engineOf(
      senseVoice,
      vadPath: vad.modelPath,
    )!;
    final run = await _stream(engine, pcm16FromWav(zhSampleWavBytes()));
    run.report('SenseVoice+VAD zh');
    expect(run.peak, greaterThan(0));
    expect(run.partials, isNotEmpty, reason: '说话过程中应有实时预览');
    expect(run.firstPartialMs, lessThan(run.audioMs), reason: '首个预览须在音频结束前出现');
    expect(run.finalText, startsWith('重点'), reason: '首字不能被 VAD 切掉');
    expect(run.finalText, contains('三个问题'));
    expect(run.finalText, contains('金融'));
    expect(run.finalText, matches(RegExp(r'[，。？！]')), reason: 'ITN 应带标点');
  });

  testWidgets('mixed Chinese/English streams both scripts', (tester) async {
    final engine = SherpaSpeechInput.engineOf(
      senseVoice,
      vadPath: vad.modelPath,
    )!;
    final run = await _stream(engine, pcm16FromWav(zhEnSampleWavBytes()));
    run.report('SenseVoice+VAD zh-en');
    expect(run.partials, isNotEmpty);
    expect(run.finalText.toLowerCase(), contains('yesterday'));
    expect(run.finalText, contains('星期'));
  });

  testWidgets('without VAD the final still comes from one full decode', (
    tester,
  ) async {
    final engine = SherpaSpeechInput.engineOf(senseVoice)!;
    final run = await _stream(engine, pcm16FromWav(zhSampleWavBytes()));
    run.report('SenseVoice no-VAD');
    expect(run.partials, isEmpty);
    expect(run.finalText, contains('金融'));
  });

  testWidgets('a new capture can start right after the previous final', (
    tester,
  ) async {
    final input = SherpaSpeechInput(
      loadEngine: () async =>
          SherpaSpeechInput.engineOf(senseVoice, vadPath: vad.modelPath),
      recorderFactory: () async =>
          PacedRecorder(pcm16FromWav(zhSampleWavBytes())),
    );
    addTearDown(input.dispose);
    final first = await _capture(input, 'a');
    final second = await _capture(input, 'b');
    expect(second, first, reason: '同一输入、同一音频，结果应一致');
  });

  testWidgets(
    'V2 1.2 streaming candidate preview writes zero SQLite rows during partials, commits without VAD, and drops cancelled late speech',
    (tester) async {
      final scratch = await Directory.systemTemp.createTemp(
        'v2-stream-preview',
      );
      addTearDown(() => scratch.delete(recursive: true));
      final db = AppDatabase.background(File('${scratch.path}/preview.sqlite'));
      addTearDown(db.close);
      await installCaptureSchema(db);
      final now = DateTime.utc(2026, 11, 2, 1, 30);
      final cmdStore = SqliteWorkspaceCommandStore(db, clock: () => now);
      final capStore = SqliteCaptureStore(
        db,
        commandStore: cmdStore,
        clock: () => now,
      );
      final todos = TodoRepository();
      final categories = CategoryRepository();
      addTearDown(todos.dispose);
      addTearDown(categories.dispose);
      final service = QuickCaptureService(
        store: capStore,
        session: null,
        uiCommands: WorkspaceUiCommands(todos, categories),
        todoReader: todos,
        clock: () => now,
        readTimeZone: () async => 'Asia/Shanghai',
        bumpRevision: () {},
      );

      Future<Set<String>> savedIds() async => {
        for (final todo in (await cmdStore.load()).todos) todo.id,
      };
      Future<int> receiptCount() async =>
          (await db.select(db.workspaceOperations).get()).length;
      late Set<String> firstIds;
      // 1. Streaming with VAD: partials update preview candidates with 0 DB writes.
      // Permission preparation probes and disposes a recorder. The recording
      // must own a fresh stream, just as it does on the production host.
      late PacedRecorder paced;
      final streamingInput = SherpaSpeechInput(
        loadEngine: () async =>
            SherpaSpeechInput.engineOf(senseVoice, vadPath: vad.modelPath),
        recorderFactory: () async =>
            paced = PacedRecorder(pcm16FromWav(zhSampleWavBytes())),
      );
      await streamingInput.warmUp();
      final ctrl = QuickCaptureSessionController(
        input: streamingInput,
        service: service,
        source: CaptureSource.todoVoice,
      );
      try {
        var sawPartialCandidates = false;
        final committed = Completer<void>();
        ctrl.addListener((s) {
          if (s.partialSequence > 0 && s.previewCandidates.isNotEmpty) {
            sawPartialCandidates = true;
          }
          if (s.phase == QuickCapturePhase.draft && !committed.isCompleted) {
            committed.completeError(
              StateError(s.problem ?? 'unexpected draft'),
            );
          }
          if (s.phase == QuickCapturePhase.committed &&
              !committed.isCompleted) {
            committed.complete();
          }
        });
        await ctrl.startVoice();
        await Future<void>.delayed(const Duration(seconds: 2));
        expect((await cmdStore.load()).todos, isEmpty, reason: '部分结果零落库');
        expect(ctrl.snapshot.phase, QuickCapturePhase.recording);
        await paced.drained.timeout(const Duration(seconds: 20));
        await ctrl.stopVoice();
        await committed.future.timeout(const Duration(seconds: 60));
        expect(sawPartialCandidates, isTrue);
        // The fixture contains two sentences. Both belong to one receipt.
        firstIds = ctrl.snapshot.committed!.todos.map((t) => t.id).toSet();
        expect(firstIds, hasLength(2));
        expect(await savedIds(), firstIds);
        expect(await receiptCount(), 1);

        // 2. Cancelled capture drops late audio/transcript without persisting.
        final cancelInput = SherpaSpeechInput(
          loadEngine: () async =>
              SherpaSpeechInput.engineOf(senseVoice, vadPath: vad.modelPath),
          recorderFactory: () async =>
              PacedRecorder(pcm16FromWav(zhSampleWavBytes())),
        );
        final cancelCtrl = QuickCaptureSessionController(
          input: cancelInput,
          service: service,
          source: CaptureSource.todoVoice,
        );
        try {
          await cancelCtrl.startVoice();
          await Future<void>.delayed(const Duration(milliseconds: 500));
          cancelCtrl.cancel();
          await Future<void>.delayed(const Duration(seconds: 2));
          expect(cancelCtrl.snapshot.transcript, isEmpty);
          expect(await savedIds(), firstIds);
          expect(await receiptCount(), 1);
        } finally {
          cancelCtrl.dispose();
          await cancelInput.dispose();
        }
      } finally {
        ctrl.dispose();
        await streamingInput.dispose();
      }

      // 3. Without VAD (no partial preview model): final decode still commits.
      late PacedRecorder noVadRecorder;
      final noVadInput = SherpaSpeechInput(
        loadEngine: () async => SherpaSpeechInput.engineOf(senseVoice),
        recorderFactory: () async =>
            noVadRecorder = PacedRecorder(pcm16FromWav(zhSampleWavBytes())),
      );
      final noVadCtrl = QuickCaptureSessionController(
        input: noVadInput,
        service: service,
        source: CaptureSource.quickAskVoice,
      );
      try {
        final committed = Completer<void>();
        noVadCtrl.addListener((s) {
          if (s.phase == QuickCapturePhase.draft && !committed.isCompleted) {
            committed.completeError(
              StateError(s.problem ?? 'unexpected draft'),
            );
          }
          if (s.phase == QuickCapturePhase.committed &&
              !committed.isCompleted) {
            committed.complete();
          }
        });
        await noVadCtrl.startVoice();
        expect(noVadCtrl.snapshot.phase, QuickCapturePhase.recording);
        await noVadRecorder.drained.timeout(const Duration(seconds: 20));
        await noVadCtrl.stopVoice();
        await committed.future.timeout(const Duration(seconds: 60));
        final secondIds = noVadCtrl.snapshot.committed!.todos
            .map((t) => t.id)
            .toSet();
        expect(secondIds, hasLength(firstIds.length));
        expect(secondIds.intersection(firstIds), isEmpty);
        expect(await savedIds(), {...firstIds, ...secondIds});
        expect(await receiptCount(), 2);
      } finally {
        noVadCtrl.dispose();
        await noVadInput.dispose();
      }
    },
  );
}

class _Run {
  double peak = 0;
  _Run(this.audioMs);
  final int audioMs;
  final partials = <(int, String)>[];
  late String finalText;
  late int finalMs, releaseMs;
  int get firstPartialMs => partials.first.$1;

  void report(String label) {
    // ignore: avoid_print
    print(
      '$label: audio ${audioMs}ms, ${partials.length} partials, '
      'first at ${partials.isEmpty ? '-' : firstPartialMs}ms, '
      'release→final ${finalMs - releaseMs}ms',
    );
    for (final (ms, text) in partials) {
      // ignore: avoid_print
      print('  [$ms ms] $text');
    }
    // ignore: avoid_print
    print('  final: $finalText');
  }
}

Future<_Run> _stream(AsrEngineConfig engine, Uint8List pcm) async {
  final recorder = PacedRecorder(pcm);
  final input = SherpaSpeechInput(
    loadEngine: () async => engine,
    recorderFactory: () async => recorder,
  );
  try {
    // Load the model first: the measurement is about streaming, not cold IO.
    await input.warmUp();
    final run = _Run(pcm.length * 1000 ~/ 32000);
    final clock = Stopwatch()..start();
    final done = Completer<void>();
    final sub = input.events.listen((event) {
      switch (event.kind) {
        case SpeechEventKind.partial:
          run.partials.add((clock.elapsedMilliseconds, event.text));
        case SpeechEventKind.finalResult:
          run.finalText = event.text;
          run.finalMs = clock.elapsedMilliseconds;
        case SpeechEventKind.ended:
          done.complete();
        case SpeechEventKind.error:
          done.completeError(SpeechFailure(event.error!));
        case SpeechEventKind.level:
          run.peak = math.max(run.peak, event.level);
        case SpeechEventKind.interrupted:
        case SpeechEventKind.listening:
      }
    });
    try {
      await input.start('run', locale: 'zh-CN', onDevice: true);
      await recorder.drained;
      run.releaseMs = clock.elapsedMilliseconds;
      await input.stop('run');
      await done.future.timeout(const Duration(seconds: 60));
      return run;
    } finally {
      await sub.cancel();
    }
  } finally {
    await input.dispose();
  }
}

Future<String> _capture(SherpaSpeechInput input, String id) async {
  final result = input.events.firstWhere(
    (e) => e.captureId == id && e.kind == SpeechEventKind.finalResult,
  );
  await input.start(id, locale: 'zh-CN', onDevice: true);
  await Future<void>.delayed(const Duration(seconds: 6));
  await input.stop(id);
  final text = (await result.timeout(const Duration(seconds: 60))).text;
  // ignore: avoid_print
  print('Capture $id: $text');
  return text;
}
