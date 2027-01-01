import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:towork/app/speech_provider.dart';
import 'package:towork/data/local/app_database.dart';
import 'package:towork/data/local/capture_store.dart';
import 'package:towork/data/local/workspace_command_store.dart';
import 'package:towork/data/platform/sherpa_speech_input.dart';
import 'package:towork/domain/capture/capture_command_planner.dart';
import 'package:towork/domain/capture/capture_models.dart';
import 'package:towork/domain/capture/capture_utterance_parser.dart';

import '../test/support/free/capture_corpus.dart';

void main() => runCorpus(const []);

/// The optional synthetic speech probes exercise the packaged model. A
/// separate microphone run is required to accept physical-device recording.
void runCorpus(List<String> clips) {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('同一标注集比较解析、真实 FC1 写入、重试和重开', (_) async {
    final base = await getTemporaryDirectory();
    await base.create(recursive: true);
    final dir = await base.createTemp('corpus-');
    addTearDown(() => dir.delete(recursive: true));
    Future<void> measure(
      String label,
      List<String> inputs,
      CaptureParserMode mode,
    ) async {
      final parser = CaptureUtteranceParser(mode: mode);
      final file = File('${dir.path}/$label.db');
      final db = AppDatabase.background(file);
      final storage = SqliteCaptureStore(db, clock: () => captureAnchor);
      final ids = <String, String>{};
      final errors = <int>[];
      final groups = <String, List<int>>{};
      int tasks = 0;
      try {
        for (final (index, text) in inputs.indexed) {
          final sample = captureCorpus[index];
          final score = groups.putIfAbsent(sample.group, () => [0, 0, 0, 0]);
          score[0]++;
          final id = 'probe_$index';
          final parsed = parser.parse(
            text,
            now: captureAnchor,
            timeZoneName: captureZone,
            captureId: id,
          );
          if (sample.matches(parsed)) {
            score[1]++;
          } else {
            errors.add(index + 1);
            if (label == 'synth') {
              // Synthetic, fixed public test sentences only. No microphone input.
              // ignore: avoid_print
              print('TOWORK_SYNTH_MISS ${index + 1} $text');
            }
          }
          if (!sample.ask &&
              parsed.candidates.any((c) => c.clarification != null)) {
            score[2]++;
          }
          if (parsed.isEmpty) continue;
          final batch = planCaptureBatch(
            captureId: id,
            parsed: parsed,
            now: captureAnchor,
          );
          final receipt = await storage.commitCapture(
            source: CaptureSource.todoVoice,
            parsed: parsed,
            batch: batch,
          );
          final retry = await storage.retryStagedCapture(id);
          expect(retry.operationId, receipt.operationId);
          expect(receipt.primaryTodos.length, parsed.candidates.length);
          for (final todo in receipt.primaryTodos) {
            ids[todo.id] = parsed.rawText;
          }
          tasks += receipt.primaryTodos.length;
          score[3]++;
        }
      } finally {
        await db.close();
      }
      final restored = AppDatabase.background(file);
      try {
        final reopened = SqliteCaptureStore(restored);
        final actual = (await SqliteWorkspaceCommandStore(
          restored,
        ).load()).todos;
        expect(actual.length, tasks);
        expect(ids.length, tasks);
        for (final item in actual) {
          expect((await reopened.traceForTodo(item.id))?.rawText, ids[item.id]);
        }
      } finally {
        await restored.close();
      }
      // ignore: avoid_print
      print(
        'TOWORK_CORPUS ${jsonEncode({'platform': Platform.operatingSystem, 'mode': label, 'scores': groups, 'misses': errors, 'tasks': tasks})}',
      );
      expect(groups['single']![3], 20);
      if (label == 'v2Preview') expect(errors, isEmpty);
    }

    for (final mode in CaptureParserMode.values) {
      await measure(mode.name, captureCorpus.map((s) => s.text).toList(), mode);
    }
    if (clips.isNotEmpty) {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final store = await container.read(offlineAsrStoreProvider.future);
      expect(store.isReady, isTrue);
      final speech = SherpaSpeechInput(store: store);
      addTearDown(speech.dispose);
      final transcripts = <String>[];
      for (final clip in clips) {
        final bytes = Uint8List.fromList(gzip.decode(base64Decode(clip)));
        transcripts.add(await speech.decodePcm16(bytes));
      }
      expect(transcripts, hasLength(20));
      await measure('synth', transcripts, CaptureParserMode.v2Preview);
    }
  }, timeout: const Timeout(Duration(minutes: 8)));
}
