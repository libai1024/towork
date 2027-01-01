import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:record/record.dart' as record;
import 'package:towork/app/speech_provider.dart';
import 'package:towork/data/local/app_database.dart';
import 'package:towork/data/local/capture_schema.dart';
import 'package:towork/data/local/capture_store.dart';
import 'package:towork/data/local/workspace_command_store.dart';
import 'package:towork/data/platform/sherpa_speech_input.dart';
import 'package:towork/data/platform/speech_input_selector.dart';
import 'package:towork/domain/capture/capture_command_planner.dart';
import 'package:towork/domain/capture/capture_eval_corpus.dart';
import 'package:towork/domain/capture/capture_models.dart';
import 'package:towork/domain/capture/capture_utterance_parser.dart';
import 'package:towork/features/chat/view_models/speech_capture_controller.dart';

import '../test/support/free/fake_speech.dart';
import 'fixtures/zh_sample_wav.dart';

/// 真实识别管线验收：随包 SenseVoice 资产 → 平台模型准备 → sherpa FFI 装载 →
/// 解码一段真实中文语音（模型仓库官方测试样本，16k/mono/PCM16，与
/// record 采集格式一致）。跑在 Android / iOS / macOS；不涉及麦克风权限。
/// 语音样本以 gzip+base64 常量内嵌在测试源码（fixtures/zh_sample_wav.dart），
/// 只随测试构建编译；pubspec 不再声明它为资产，正式包不含测试样本。
///
///     flutter test integration_test/asr_pipeline_test.dart -d macos
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  if (const bool.fromEnvironment('ASR_MIC_SMOKE')) {
    testWidgets(
      'Android microphone delivers 16k mono PCM and releases cleanly',
      (tester) async {
        final native = record.AudioRecorder();
        final recorder = RecordPcmRecorder(recorder: native);
        try {
          expect(await recorder.hasPermission(request: false), isTrue);
          final paused = recorder.interruptions.first;
          final stream = await recorder.startPcm();
          var bytes = 0;
          final received = Completer<void>();
          final subscription = stream.listen((chunk) {
            bytes += chunk.length;
            if (bytes >= 8000 && !received.isCompleted) received.complete();
          });
          try {
            await received.future.timeout(const Duration(seconds: 5));
            await native.pause();
            await paused.timeout(const Duration(seconds: 3));
            await recorder.stopPcm();
            expect(bytes, greaterThanOrEqualTo(8000));
            // ignore: avoid_print
            print('AudioRecord paused and stopped, PCM bytes: $bytes');
          } finally {
            await subscription.cancel();
          }
        } finally {
          await recorder.dispose();
        }
      },
    );
  }

  testWidgets('bundled model installs and decodes real Chinese speech', (
    tester,
  ) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final store = await container.read(offlineAsrStoreProvider.future);
    expect(store.isReady, isTrue, reason: '内置模型资产应安装成功');

    final pcm = _pcm16FromWav(zhSampleWavBytes(), 'zh-sample.wav');
    expect(pcm.lengthInBytes, greaterThan(16000 * 2), reason: '样本应长于 1 秒');

    final input = SherpaSpeechInput(store: store);
    addTearDown(input.dispose);
    var uiTicks = 0;
    final ticker = Timer.periodic(
      const Duration(milliseconds: 10),
      (_) => uiTicks++,
    );
    final stopwatch = Stopwatch()..start();
    late String text;
    try {
      text = await input.decodePcm16(pcm);
    } finally {
      ticker.cancel();
    }
    // ignore: avoid_print
    print('Cold ASR: ${stopwatch.elapsedMilliseconds} ms; UI ticks: $uiTicks');
    expect(uiTicks, greaterThan(0), reason: '模型装载/推理不能阻塞主 isolate');
    // ignore: avoid_print
    print('ASR transcript: "$text"');
    expect(text, isNotEmpty, reason: '离线解码应产出非空转写');
    // 离线模型对固定输入的转写是确定性的；样本为中文金融评论开头。
    expect(text, contains('三个问题'));
    expect(text, contains('金融'));
  });
  for (final interrupted in [false, true]) {
    testWidgets(
      interrupted
          ? 'Interrupted offline capture keeps its last sentence as an unsent draft'
          : 'PCM capture through selector reaches final and submission once',
      (tester) async {
        final container = ProviderContainer();
        addTearDown(container.dispose);
        final store = await container.read(offlineAsrStoreProvider.future);
        final pcm = _pcm16FromWav(zhSampleWavBytes(), 'zh-sample.wav');
        final native =
            FakeSpeechInput(); // Available native must still be bypassed.
        late _FixtureRecorder current;
        final offline = SherpaSpeechInput(
          store: store,
          recorderFactory: () async => current = _FixtureRecorder(pcm),
        );
        final selector = SpeechInputSelector(
          native,
          offline,
          preferOffline: true,
        );
        final submitted = Completer<String>();
        var submissions = 0;
        final capture = SpeechCaptureController(
          input: selector,
          waitForRelease: true,
          autoSendDelay: Duration.zero,
          finalTimeout: const Duration(seconds: 30),
          submit: (text, id) async {
            submissions++;
            submitted.complete(text);
            return true;
          },
          cancelSubmission: () {},
        );
        try {
          await capture.start();
          expect(
            capture.snapshot.phase,
            SpeechPhase.recording,
            reason: '同步 listening 事件必须抵达控制器',
          );
          await Future<void>.delayed(const Duration(milliseconds: 50));
          if (interrupted) {
            final draft = Completer<String>();
            final remove = capture.addListener((snapshot) {
              if (snapshot.phase == SpeechPhase.draft && !draft.isCompleted) {
                draft.complete(snapshot.text);
              }
            });
            try {
              current.pauses.add(null);
              await Future<void>.delayed(Duration.zero);
              await capture.stop();
              final text = await draft.future.timeout(
                const Duration(seconds: 7),
              );
              expect(text, contains('三个问题'));
              expect(capture.interrupted, isTrue);
              expect(capture.snapshot.phase, SpeechPhase.draft);
              expect(submissions, 0);
              expect(native.starts, isEmpty);
              // ignore: avoid_print
              print(
                'Interrupted capture retained ${text.length} characters, no submission',
              );
            } finally {
              remove();
            }
            return;
          }
          await capture.stop();
          final text = await submitted.future.timeout(
            const Duration(seconds: 30),
          );
          expect(text, contains('三个问题'));
          expect(submissions, 1);
          expect(native.starts, isEmpty);
          // ignore: avoid_print
          print('Full capture transcript: "$text"');
        } finally {
          capture.dispose();
          await selector.dispose();
          await offline.dispose();
          await native.bus.close();
        }
      },
    );
  }

  testWidgets(
    'Offline parser fixture without model credentials: 20 single-task captures persist, replay idempotently, and retain raw transcripts across SQLite reopen',
    (tester) async {
      final scratch = await Directory.systemTemp.createTemp('v1-offline-20');
      addTearDown(() => scratch.delete(recursive: true));
      final dbFile = File('${scratch.path}/offline.sqlite');
      const parser = CaptureUtteranceParser();

      // Phase 1: Unconfigured workspace (zero model accounts / keys), commit 20 items.
      final db1 = AppDatabase.background(dbFile);
      await installCaptureSchema(db1);
      expect((await db1.readConfiguration()).credentialRef, isNull);
      final store1 = SqliteCaptureStore(
        db1,
        clock: () => captureCorpusReferenceNow,
      );
      final primaryTodoIds = <String>[];

      for (final sample in offlineTwentySingleTaskCorpus) {
        final parsed = parser.parse(
          sample.utterance,
          now: captureCorpusReferenceNow,
          timeZoneName: captureCorpusReferenceZone,
          captureId: sample.id,
        );
        final batch = planCaptureBatch(
          captureId: sample.id,
          parsed: parsed,
          now: captureCorpusReferenceNow,
        );
        final committed = await store1.commitCapture(
          source: CaptureSource.todoVoice,
          parsed: parsed,
          batch: batch,
          latencyMs: 15,
        );
        // Replay duplicate callback for every sample to assert zero duplicate tasks.
        final replayed = await store1.commitCapture(
          source: CaptureSource.todoVoice,
          parsed: parsed,
          batch: batch,
          latencyMs: 19,
        );
        expect(replayed.operationId, committed.operationId);
        primaryTodoIds.add(committed.primaryTodos.single.id);
      }
      await db1.close();

      // Phase 2: Reopen SQLite database from disk and verify 20/20 tasks & raw transcripts.
      final db2 = AppDatabase.background(dbFile);
      try {
        final store2 = SqliteCaptureStore(
          db2,
          clock: () => captureCorpusReferenceNow,
        );
        final cmd2 = SqliteWorkspaceCommandStore(
          db2,
          clock: () => captureCorpusReferenceNow,
        );
        final snapshot = await cmd2.load();
        expect(primaryTodoIds.toSet(), hasLength(20));

        for (var i = 0; i < offlineTwentySingleTaskCorpus.length; i++) {
          final sample = offlineTwentySingleTaskCorpus[i];
          final todoId = primaryTodoIds[i];
          final entity = snapshot.todos.firstWhere((e) => e.id == todoId);
          expect(entity.data['title'], sample.expectedItems.single.title);
          final trace = await store2.traceForTodo(todoId);
          expect(trace, isNotNull, reason: sample.id);
          expect(trace!.rawText, sample.utterance, reason: sample.id);
        }
        final metrics = await store2.loadMetrics();
        expect(metrics.overall.validCaptures, 20);
        expect(metrics.overall.firstPassSucceeded, 20);
      } finally {
        await db2.close();
      }
    },
  );
}

/// 校验 RIFF/WAVE（PCM16 mono 16k）样本并抽出 PCM 字节。样本字节来自
/// 内嵌常量：桌面/移动实机的测试进程被沙盒限制在 app 容器内，文件系统
/// 读不到仓库目录；而若把样本声明为 pubspec 资产，它会进入正式发布包。
/// 内嵌进测试源码两头都满足（见 fixtures/zh_sample_wav.dart）。
Uint8List _pcm16FromWav(Uint8List wav, String name) {
  expect(wav.sublist(0, 4), equals('RIFF'.codeUnits), reason: '$name 非 WAV');
  var pos = 12;
  int? channels;
  int? sampleRate;
  int? bits;
  Uint8List? data;
  while (pos + 8 <= wav.length) {
    final view = ByteData.sublistView(wav);
    final id = String.fromCharCodes(wav.sublist(pos, pos + 4));
    final size = view.getUint32(pos + 4, Endian.little);
    if (id == 'fmt ') {
      channels = view.getUint16(pos + 10, Endian.little);
      sampleRate = view.getUint32(pos + 12, Endian.little);
      bits = view.getUint16(pos + 22, Endian.little);
    } else if (id == 'data') {
      data = Uint8List.sublistView(wav, pos + 8, pos + 8 + size);
      break;
    }
    pos += 8 + size + (size % 2);
  }
  expect(data, isNotNull, reason: '$name 缺 data 块');
  expect(bits, 16, reason: '$name 应为 16bit PCM');
  expect(channels, 1, reason: '$name 应为单声道');
  expect(sampleRate, 16000, reason: '$name 应为 16kHz');
  return data!;
}

class _FixtureRecorder implements InterruptibleAsrRecorder {
  final pauses = StreamController<void>.broadcast();
  @override
  Stream<void> get interruptions => pauses.stream;
  _FixtureRecorder(this.pcm);
  final Uint8List pcm;
  final chunks = StreamController<Uint8List>();
  bool started = false;
  @override
  Future<bool> hasPermission({bool request = true}) async => true;
  @override
  Future<Stream<Uint8List>> startPcm() async {
    started = true;
    chunks.add(pcm);
    return chunks.stream;
  }

  @override
  Future<void> stopPcm() async {
    await chunks.close();
  }

  @override
  Future<void> dispose() async {
    await pauses.close();
    if (started) {
      await chunks.close();
    } else {
      unawaited(chunks.close());
    }
  }
}
