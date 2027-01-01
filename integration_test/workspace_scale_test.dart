import 'dart:convert';
import 'dart:io';
import 'dart:ui' show FrameTiming;

import 'package:drift/drift.dart' show ApplyInterceptor, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:towork/app/local_workspace_session.dart';
import 'package:towork/data/local/app_database.dart';
import 'package:towork/data/local/local_text_search.dart';
import 'package:towork/data/local/workspace_command_store.dart';
import 'package:towork/data/local/workspace_database_lock.dart';

import '../test/support/free/history_seed.dart';
import '../test/support/free/workspace_trace.dart';

int percentile(List<int> values, int p) {
  if (values.isEmpty) return 0;
  final sorted = values.toList()..sort();
  return sorted[(values.length * p / 100).ceil() - 1];
}

void record(String label, Map<String, Object> fields) {
  // ignore: avoid_print
  print('TOWORK_SCALE ${jsonEncode({'case': label, ...fields})}');
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  testWidgets('原生 SQLite 历史投影与中文全文检索', (tester) async {
    final old = driftRuntimeOptions.dontWarnAboutMultipleDatabases;
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    final base = await getTemporaryDirectory();
    await base.create(recursive: true);
    final dir = await base.createTemp('history_device_');
    final timings = <int>[];
    void collect(List<FrameTiming> frames) {
      for (final t in frames) {
        final build = t.buildDuration.inMicroseconds,
            raster = t.rasterDuration.inMicroseconds;
        timings.add(build > raster ? build : raster);
      }
    }

    final display = ValueNotifier('ToWork');
    binding.addTimingsCallback(collect);
    addTearDown(() async {
      binding.removeTimingsCallback(collect);
      display.dispose();
      driftRuntimeOptions.dontWarnAboutMultipleDatabases = old;
      await dir.delete(recursive: true);
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const CircularProgressIndicator(),
                ValueListenableBuilder(
                  valueListenable: display,
                  builder: (_, s, _) => Text(s),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    const repeats = int.fromEnvironment('SAMPLES', defaultValue: 6);
    Future<void> measure(
      String name,
      int n,
      Future<void> Function(int i) body, {
      Future<void> Function(int i)? setup,
      Future<void> Function(int i)? cleanup,
      WorkspaceTrace? trace,
      int Function()? changes,
    }) async {
      final us = <int>[], rows = <int>[], sql = <int>[], rebuilds = <int>[];
      final frames = <int>[];
      for (int i = 0; i < n; i++) {
        await setup?.call(i);
        timings.clear();
        display.value = '$name ${i + 1}/$n';
        await tester.pump();
        trace?.reset();
        final before = changes?.call() ?? 0;
        final watch = Stopwatch()..start();
        await body(i);
        watch.stop();
        us.add(watch.elapsedMicroseconds);
        rows.add(trace?.decoded ?? 0);
        sql.add(trace?.sql ?? 0);
        rebuilds.add((changes?.call() ?? 0) - before);
        await tester.pump();
        await Future<void>.delayed(const Duration(milliseconds: 24));
        frames.addAll(timings);
        await cleanup?.call(i);
      }
      record(name, {
        'n': n,
        'us50': percentile(us, 50),
        'us95': percentile(us, 95),
        'sql50': percentile(sql, 50),
        'rows50': percentile(rows, 50),
        'changes50': percentile(rebuilds, 50),
        'frames': frames.length,
        'slow': frames.where((f) => f > 16667).length,
        'frame95': percentile(frames, 95),
      });
    }

    for (final size in [0, 10000]) {
      for (final full in [true, false]) {
        final file = File('${dir.path}/${size}_$full.db');
        final peer = AppDatabase.background(file);
        await seedHistory(peer, size);
        final external = SqliteWorkspaceCommandStore(
          peer,
          clock: () => historyNow,
        );
        final trace = WorkspaceTrace();
        late AppDatabase db;
        late SqliteWorkspaceCommandStore store;
        late LocalWorkspaceSession session;
        int changes = 0;
        Future<void> open(int _) async {
          db = AppDatabase(
            NativeDatabase.createInBackground(
              file,
              setup: configureWorkspaceConnection,
            ).interceptWith(trace),
          );
          store = SqliteWorkspaceCommandStore(db, clock: () => historyNow);
          final first = full ? await store.load() : await store.loadActive();
          expect(first.todos.length, full ? 32 + size - size ~/ 100 : 32);
          session = LocalWorkspaceSession(store, first, activeOnly: !full);
          session.todos.addListener((_) => changes++);
        }

        Future<void> close(int _) async {
          await session.dispose();
          await db.close();
        }

        final prefix = '${full ? "full" : "recent"}-$size';
        await measure(
          '$prefix-open',
          repeats,
          open,
          cleanup: close,
          trace: trace,
          changes: () => changes,
        );
        await open(0);
        for (final op in ['row', 'done', 'peer']) {
          await measure(
            '$prefix-$op',
            repeats,
            (i) async {
              if (op == 'peer') {
                db.markTablesUpdated(db.allTables);
                await session.refresh();
                expect(
                  session.snapshot.todos.any((v) => v.data['title'] == '跨窗 $i'),
                  isTrue,
                );
              } else {
                await session.execute(editHistoryFixture(op, i));
              }
            },
            setup: op == 'peer'
                ? (i) async {
                    await external.execute(editHistoryFixture(op, i));
                  }
                : null,
            trace: trace,
            changes: () => changes,
          );
        }
        await close(0);
        if (size > 0 && !full) {
          final search = LocalTextSearch(peer);
          final version = await peer
              .customSelect('SELECT sqlite_version() v')
              .getSingle();
          final capable = await search.probe();
          record('platform', {
            'os': Platform.operatingSystem,
            'system': Platform.operatingSystemVersion,
            'sqlite': version.read<String>('v'),
            'fts5': capable,
          });
          if (capable) await search.rebuild();
          for (final use in [false, if (capable) true]) {
            final engine = LocalTextSearch(peer, enabled: use);
            int found = 0;
            await measure(use ? 'fts' : 'like', historyWords.length * 5, (
              i,
            ) async {
              final key = historyWords[i % historyWords.length];
              final result = await engine.search(key, limit: 20);
              expect(result.fullText, use);
              if (result.hits.any(
                (e) => e.id == 'prior_${(i % 4).toString().padLeft(5, "0")}',
              )) {
                found++;
              }
            });
            record('recall', {'fts': use, 'top20': found, 'expected': 20});
            expect(found, 20);
          }
          expect((await search.search('租')).fullText, isFalse);
        }
        await peer.close();
      }
    }
    await tester.pumpWidget(const SizedBox());
  }, timeout: const Timeout(Duration(minutes: 8)));
}
