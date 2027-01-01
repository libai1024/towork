import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/capture/quick_capture_service.dart';
import 'package:towork/app/capture/quick_capture_session_controller.dart';
import 'package:towork/app/workspace_ui_commands.dart';
import 'package:towork/data/local/app_database.dart';
import 'package:towork/data/local/capture_store.dart';
import 'package:towork/data/repositories/category_repository.dart';
import 'package:towork/data/repositories/todo_repository.dart';
import 'package:towork/domain/capture/capture_models.dart';
import 'package:towork/domain/speech/speech_input.dart';

import '../support/free/fake_speech.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  late FakeSpeechInput speech;
  late QuickCaptureSessionController controller;
  late SqliteCaptureStore store;
  late int milliseconds;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final todos = TodoRepository();
    final categories = CategoryRepository();
    addTearDown(todos.dispose);
    addTearDown(categories.dispose);
    speech = FakeSpeechInput();
    addTearDown(speech.bus.close);
    milliseconds = 0;
    store = SqliteCaptureStore(
      db,
      beforeFinalizeCommit: () => milliseconds += 47,
    );
    await store.ensureReady();
    controller = QuickCaptureSessionController(
      input: speech,
      service: QuickCaptureService(
        store: store,
        session: null,
        uiCommands: WorkspaceUiCommands(todos, categories),
        todoReader: todos,
        clock: () => DateTime(2026, 11, 2, 9),
        readTimeZone: () async => 'Asia/Shanghai',
        bumpRevision: () {},
      ),
      source: CaptureSource.todoVoice,
      monotonicElapsed: () => Duration(milliseconds: milliseconds),
    );
    addTearDown(controller.dispose);
  });

  for (final partial in ['', '下周交周报']) {
    test('中断只保留听到的草稿，迟到回调不写入「$partial」', () async {
      await controller.startVoice();
      final id = speech.starts.single;
      if (partial.isNotEmpty) {
        speech.emit(id, SpeechEventKind.partial, text: partial);
      }
      controller.interrupt();
      speech.emit(id, SpeechEventKind.finalResult, text: partial);
      expect(controller.snapshot.interrupted, isTrue);
      expect(controller.snapshot.phase, QuickCapturePhase.draft);
      expect(controller.snapshot.transcript, partial);
      expect(controller.snapshot.committed, isNull);
      speech.emit(id, SpeechEventKind.finalResult, text: '过期文字');
      expect(controller.snapshot.transcript, partial);
      expect((await store.commands.load()).todos, isEmpty);
    });
  }

  test('取消和过期回调无写入，重复最终回调只生成一张回执，耗时包含持久化', () async {
    await controller.startVoice();
    final old = speech.starts.single;
    speech.emit(old, SpeechEventKind.partial, text: '不保存');
    controller.cancel();
    expect(controller.snapshot.transcript, isEmpty);
    await controller.startVoice(held: true);
    final fresh = speech.starts.last;
    speech.emit(old, SpeechEventKind.finalResult, text: '过期任务');
    expect(controller.snapshot.previewCandidates, isEmpty);
    milliseconds = 30;
    await controller.stopVoice();
    milliseconds = 130;
    final done = Completer<void>();
    controller.addListener((s) {
      if (s.phase == QuickCapturePhase.committed && !done.isCompleted) {
        done.complete();
      }
    });
    speech.emit(fresh, SpeechEventKind.finalResult, text: '交周报');
    speech.emit(fresh, SpeechEventKind.finalResult, text: '重复的结果');
    await done.future.timeout(const Duration(seconds: 4));
    final saved = (await store.commands.load()).todos.single;
    expect(saved.data['title'], '交周报');
    expect((await store.loadMetrics()).overall.latenciesMs, [147]);
    expect(await controller.undoCommitted(), isTrue);
    expect((await store.commands.load()).todos, isEmpty);
  });

  test('没有端侧能力时保留文字入口，不启动联网识别', () async {
    speech.capabilities = SpeechCapabilities(
      available: true,
      authorized: true,
      locales: const [],
      onDeviceSupported: false,
    );
    await controller.startVoice();
    expect(speech.starts, isEmpty);
    expect(controller.snapshot.phase, QuickCapturePhase.draft);
    expect(controller.snapshot.problem, isNotNull);
    expect((await store.commands.load()).todos, isEmpty);
  });
}
