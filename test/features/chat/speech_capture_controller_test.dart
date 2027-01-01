import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/domain/speech/speech_input.dart';
import 'package:towork/features/chat/view_models/speech_capture_controller.dart';

import '../../support/free/fake_speech.dart';

void main() {
  late FakeSpeechInput input;
  late SpeechCaptureController vm;
  late List<(String, String)> submissions;
  bool accept = true;
  int cancelCount = 0, sequence = 0;
  Completer<bool>? submitGate;
  setUp(() {
    input = FakeSpeechInput();
    submissions = [];
    accept = true;
    cancelCount = 0;
    sequence = 0;
    submitGate = null;
  });
  tearDown(() async {
    await input.bus.close();
  });
  void run(void Function(FakeAsync) body, {bool held = false}) {
    fakeAsync((clock) {
      vm = SpeechCaptureController(
        input: input,
        waitForRelease: held,
        submit: (text, id) async {
          submissions.add((text, id));
          return submitGate == null ? accept : await submitGate!.future;
        },
        cancelSubmission: () => cancelCount++,
        newId: () => 'capture_${++sequence}',
      );
      try {
        body(clock);
      } finally {
        vm.dispose();
        clock.flushMicrotasks();
      }
    });
  }

  void start(FakeAsync clock) {
    unawaited(vm.start());
    clock.flushMicrotasks();
  }

  void finalResult(String id, [String text = '明天开会']) =>
      input.emit(id, SpeechEventKind.finalResult, text: text);

  test(
    'final during a hold waits for release and a full cancellation window',
    () {
      run((clock) {
        start(clock);
        finalResult('capture_1');
        clock.elapse(const Duration(seconds: 10));
        expect(submissions, isEmpty);
        unawaited(vm.stop());
        clock.flushMicrotasks();
        clock.elapse(const Duration(milliseconds: 1999));
        expect(submissions, isEmpty);
        clock.elapse(const Duration(milliseconds: 1));
        expect(submissions, [('明天开会', 'capture_1')]);
      }, held: true);
    },
  );

  for (final held in [false, true]) {
    test('系统暂停与松手重叠只保留草稿，下一次录音可正常发送，长按=$held', () {
      run((clock) {
        start(clock);
        input.emit('capture_1', SpeechEventKind.partial, text: '第一');
        input.emit('capture_1', SpeechEventKind.interrupted);
        input.emit('capture_1', SpeechEventKind.interrupted);
        unawaited(vm.stop());
        clock.flushMicrotasks();
        expect(vm.snapshot.phase, SpeechPhase.finalizing);
        expect(input.stops, ['capture_1']);
        finalResult('capture_1', '第一次完整草稿');
        clock.elapse(const Duration(seconds: 8));
        expect(vm.snapshot.phase, SpeechPhase.draft);
        expect(vm.snapshot.text, '第一次完整草稿');
        expect(submissions, isEmpty);
        start(clock);
        input.emit('capture_1', SpeechEventKind.interrupted);
        expect(vm.interrupted, isFalse);
        unawaited(vm.stop());
        finalResult('capture_2', '正常的新消息');
        clock.elapse(const Duration(seconds: 3));
        expect(submissions, [('正常的新消息', 'capture_2')]);
      }, held: held);
    });
  }

  test('系统打断待发倒计时后不发送，也不能取消已提交的请求', () {
    run((clock) {
      start(clock);
      finalResult('capture_1');
      input.emit('capture_1', SpeechEventKind.interrupted);
      clock.elapse(const Duration(seconds: 3));
      expect(vm.snapshot.phase, SpeechPhase.draft);
      expect(submissions, isEmpty);
      start(clock);
      submitGate = Completer<bool>();
      finalResult('capture_2');
      clock.elapse(const Duration(seconds: 3));
      expect(vm.snapshot.phase, SpeechPhase.submitting);
      input.emit('capture_2', SpeechEventKind.interrupted);
      submitGate!.complete(true);
      clock.flushMicrotasks();
      expect(cancelCount, 0);
      expect(vm.snapshot.phase, SpeechPhase.sent);
    });
  });

  test('recording limit stops the mic without releasing a held command', () {
    run((clock) {
      start(clock);
      clock.elapse(const Duration(seconds: 60));
      expect(input.stops, ['capture_1']);
      finalResult('capture_1');
      clock.elapse(const Duration(seconds: 10));
      expect(submissions, isEmpty);
      unawaited(vm.stop());
      clock.elapse(const Duration(seconds: 2));
      expect(submissions, [('明天开会', 'capture_1')]);
    }, held: true);
  });

  test('every new held capture requires its own release', () {
    run((clock) {
      start(clock);
      unawaited(vm.stop());
      finalResult('capture_1', '上一段');
      clock.elapse(const Duration(seconds: 2));
      expect(submissions, [('上一段', 'capture_1')]);
      start(clock);
      finalResult('capture_2', '手指仍未松开');
      clock.elapse(const Duration(seconds: 4));
      expect(submissions, hasLength(1));
      unawaited(vm.stop());
      clock.elapse(const Duration(seconds: 2));
      expect(submissions.last, ('手指仍未松开', 'capture_2'));
    }, held: true);
  });

  test('a stuck permission request cannot leave the user in a permanent waiting state', () {
    run((clock) {
      final late = input.prepareGate = Completer();
      start(clock);
      clock.elapse(const Duration(minutes: 1));
      expect(vm.snapshot.phase, SpeechPhase.draft);
      expect(vm.snapshot.problem, isNotEmpty);
      input.prepareGate = null;
      start(clock);
      expect(input.starts, ['capture_2']);
      late.complete(input.capabilities);
      clock.flushMicrotasks();
      expect(input.starts, ['capture_2']);
      expect(vm.snapshot.phase, SpeechPhase.recording);
    });
  });

  test('a stuck start is cancelled at timeout and cannot block a retry', () {
    run((clock) {
      input.startListening = false;
      final late = input.startGate = Completer<void>();
      var completed = false;
      unawaited(vm.start().then((_) => completed = true));
      clock.flushMicrotasks();
      expect(vm.snapshot.phase, SpeechPhase.starting);
      clock.elapse(const Duration(seconds: 8));
      expect(vm.snapshot.phase, SpeechPhase.draft);
      expect(input.cancels, ['capture_1']);
      expect(completed, isTrue);

      input.startGate = null;
      input.startListening = true;
      start(clock);
      expect(input.starts, ['capture_1', 'capture_2']);
      expect(vm.snapshot.phase, SpeechPhase.recording);
      late.completeError(StateError('late start failure'));
      clock.flushMicrotasks();
      expect(vm.snapshot.captureId, 'capture_2');
      expect(vm.snapshot.phase, SpeechPhase.recording);
      expect(submissions, isEmpty);
    });
  });

  test('a quick release interrupts startup before listening', () {
    run((clock) {
      input.startListening = false;
      final late = input.startGate = Completer<void>();
      start(clock);
      unawaited(vm.stop());
      clock.flushMicrotasks();
      expect(vm.snapshot.phase, SpeechPhase.cancelled);
      expect(input.cancels, ['capture_1']);
      late.complete();
      input.emit('capture_1', SpeechEventKind.listening);
      finalResult('capture_1');
      clock.elapse(const Duration(seconds: 60));
      expect(input.stops, isEmpty);
      expect(submissions, isEmpty);
    }, held: true);
  });

  test('a hung stop does not delay a timeout, cancellation or retry', () {
    run((clock) {
      final late = input.stopGate = Completer<void>();
      start(clock);
      unawaited(vm.stop());
      clock.flushMicrotasks();
      expect(input.stops, ['capture_1']);
      clock.elapse(const Duration(seconds: 5));
      expect(input.cancels, ['capture_1']);
      expect(vm.snapshot.phase, SpeechPhase.draft);
      start(clock);
      expect(vm.snapshot.phase, SpeechPhase.recording);
      late.complete();
      finalResult('capture_1');
      clock.elapse(const Duration(seconds: 3));
      expect(submissions, isEmpty);
    });
  });

  test(
    'cancelled permission and cleanup do not hold a new capture hostage',
    () {
      run((clock) {
        final late = input.prepareGate = Completer<SpeechCapabilities>();
        final delayedCancel = input.cancelGate = Completer<void>();
        start(clock);
        vm.cancel();
        input.prepareGate = null;
        start(clock);
        expect(input.starts, ['capture_2']);
        expect(vm.snapshot.phase, SpeechPhase.recording);
        late.complete(input.capabilities);
        delayedCancel.completeError(StateError('platform cancel failed'));
        clock.flushMicrotasks();
        expect(input.starts, ['capture_2']);
        expect(submissions, isEmpty);
      });
    },
  );

  test('an interruption while entering finalization cannot revive timers', () {
    run((clock) {
      vm.addListener((snapshot) {
        if (snapshot.phase == SpeechPhase.finalizing) {
          vm.cancel(keepDraft: true);
        }
      });
      start(clock);
      input.emit('capture_1', SpeechEventKind.partial, text: '保留这行');
      unawaited(vm.stop());
      clock.flushMicrotasks();
      expect(vm.snapshot.phase, SpeechPhase.draft);
      expect(vm.snapshot.text, '保留这行');
      expect(input.stops, isEmpty);
      expect(clock.nonPeriodicTimerCount, 0);
    });
  });

  test('an immediate recording interruption cannot stop the next capture', () {
    run((clock) {
      final remove = vm.addListener((snapshot) {
        if (snapshot.phase == SpeechPhase.recording) vm.cancel();
      });
      start(clock);
      remove();
      expect(clock.nonPeriodicTimerCount, 0);
      clock.elapse(const Duration(seconds: 2));
      start(clock);
      clock.elapse(const Duration(seconds: 58));
      expect(vm.snapshot.phase, SpeechPhase.recording);
      expect(input.stops, isEmpty);
    });
  });

  test('identical partial results do not rebuild the full transcript', () {
    run((clock) {
      start(clock);
      var changes = 0;
      final remove = vm.addListener((_) => changes++, fireImmediately: false);
      for (var i = 0; i < 20; i++) {
        input.emit('capture_1', SpeechEventKind.partial, text: '正在口述');
      }
      expect(changes, 1);
      input.emit('capture_1', SpeechEventKind.partial, text: '正在口述第二句');
      expect(changes, 2);
      remove();
    });
  });

  test(
    'genuine final auto-sends once after cancel window using capture identity',
    () {
      run((clock) {
        start(clock);
        expect(vm.snapshot.phase, SpeechPhase.recording);
        input.emit('capture_1', SpeechEventKind.partial, text: '明天');
        clock.elapse(const Duration(seconds: 1));
        expect(submissions, isEmpty);
        finalResult('capture_1');
        finalResult('capture_1', '重复回调');
        clock.elapse(const Duration(milliseconds: 1999));
        expect(submissions, isEmpty);
        clock.elapse(const Duration(milliseconds: 1));
        expect(submissions, [('明天开会', 'capture_1')]);
        expect(vm.snapshot.phase, SpeechPhase.sent);
        finalResult('capture_1');
        clock.flushMicrotasks();
        expect(submissions, hasLength(1));
      });
    },
  );
  test('stop waits for real final, never promotes a partial at timeout', () {
    run((clock) {
      start(clock);
      input.emit('capture_1', SpeechEventKind.partial, text: '未完成');
      unawaited(vm.stop());
      clock.flushMicrotasks();
      expect(input.stops, ['capture_1']);
      expect(vm.snapshot.phase, SpeechPhase.finalizing);
      clock.elapse(const Duration(seconds: 5));
      expect(vm.snapshot.phase, SpeechPhase.draft);
      expect(vm.snapshot.text, '未完成');
      finalResult('capture_1');
      clock.elapse(const Duration(seconds: 3));
      expect(submissions, isEmpty);
    });
  });
  test('silence end then final can send without a second user action', () {
    run((clock) {
      start(clock);
      input.emit('capture_1', SpeechEventKind.ended);
      finalResult('capture_1');
      clock.elapse(const Duration(seconds: 2));
      expect(vm.snapshot.phase, SpeechPhase.sent);
    });
  });
  test('cancel during the preview window invalidates final and timer', () {
    run((clock) {
      start(clock);
      finalResult('capture_1');
      vm.cancel();
      finalResult('capture_1');
      clock.elapse(const Duration(seconds: 10));
      expect(submissions, isEmpty);
      expect(vm.snapshot.phase, SpeechPhase.cancelled);
      expect(input.cancels, contains('capture_1'));
    });
  });
  test('cancel pending permission never begins a late microphone capture', () {
    run((clock) {
      input.prepareGate = Completer();
      start(clock);
      vm.cancel();
      input.prepareGate!.complete(input.capabilities);
      clock.flushMicrotasks();
      expect(input.starts, isEmpty);
      expect(submissions, isEmpty);
    });
  });
  test('old native capture callbacks cannot contaminate a new session', () {
    run((clock) {
      start(clock);
      vm.cancel();
      start(clock);
      finalResult('capture_1', '旧删除指令');
      input.emit(
        'capture_1',
        SpeechEventKind.error,
        error: SpeechFailureCode.interrupted,
      );
      expect(vm.snapshot.phase, SpeechPhase.recording);
      expect(vm.snapshot.text, isEmpty);
      finalResult('capture_2', '新指令');
      clock.elapse(const Duration(seconds: 2));
      expect(submissions, [('新指令', 'capture_2')]);
    });
  });
  test('denied permission never starts recognition', () {
    run((clock) {
      input.capabilities = SpeechCapabilities(
        available: true,
        authorized: false,
        locales: [],
        onDeviceSupported: false,
      );
      start(clock);
      expect(vm.snapshot.phase, SpeechPhase.draft);
      expect(input.starts, isEmpty);
      expect(vm.snapshot.problem, contains('权限'));
    });
  });
  test(
    'on-device mode never falls back to an unsupported remote recognizer',
    () {
      run((clock) {
        input.capabilities = SpeechCapabilities(
          available: true,
          authorized: true,
          locales: [],
          onDeviceSupported: false,
        );
        unawaited(vm.start(onDevice: true));
        clock.flushMicrotasks();
        expect(input.starts, isEmpty);
        expect(vm.snapshot.problem, contains('不会自动切换'));
      });
    },
  );
  test('known missing locale cannot silently use another language', () {
    run((clock) {
      input.capabilities = SpeechCapabilities(
        available: true,
        authorized: true,
        locales: ['en-US'],
        onDeviceSupported: true,
      );
      start(clock);
      expect(input.starts, isEmpty);
      expect(vm.snapshot.problem, contains('所选语言'));
    });
  });
  test('a second final after submission cannot replay the accepted input', () {
    run((clock) {
      start(clock);
      finalResult('capture_1');
      clock.elapse(const Duration(seconds: 2));
      expect(submissions, hasLength(1));
      finalResult('capture_1', '迟到的最终结果');
      clock.elapse(const Duration(minutes: 1));
      expect(submissions, [('明天开会', 'capture_1')]);
    });
  });
  test('cancellation at the end of preview still prevents submission', () {
    run((clock) {
      start(clock);
      finalResult('capture_1');
      clock.elapse(const Duration(milliseconds: 1999));
      vm.cancel();
      clock.elapse(const Duration(seconds: 1));
      expect(submissions, isEmpty);
    });
  });
  test('cancel after handoff cancels Agent request, never claims rollback', () {
    run((clock) {
      submitGate = Completer();
      start(clock);
      finalResult('capture_1');
      clock.elapse(const Duration(seconds: 2));
      expect(vm.snapshot.phase, SpeechPhase.submitting);
      vm.cancel();
      submitGate!.complete(true);
      clock.flushMicrotasks();
      expect(cancelCount, 1);
      expect(vm.snapshot.phase, SpeechPhase.cancelled);
      expect(submissions, hasLength(1));
    });
  });
  test(
    'error arriving before auto-send retains draft and suppresses the final',
    () {
      run((clock) {
        start(clock);
        finalResult('capture_1');
        input.emit(
          'capture_1',
          SpeechEventKind.error,
          error: SpeechFailureCode.network,
        );
        clock.elapse(const Duration(seconds: 5));
        expect(submissions, isEmpty);
        expect(vm.snapshot.text, '明天开会');
        expect(vm.snapshot.phase, SpeechPhase.draft);
      });
    },
  );
  test('native start timeout exposes a recoverable error', () {
    run((clock) {
      input.startListening = false;
      start(clock);
      clock.elapse(const Duration(seconds: 8));
      expect(vm.snapshot.phase, SpeechPhase.draft);
      expect(input.cancels, contains('capture_1'));
    });
  });
  test(
    'recording duration limit stops audio but does not send partial text',
    () {
      run((clock) {
        start(clock);
        input.emit('capture_1', SpeechEventKind.partial, text: '很长的录音');
        clock.elapse(const Duration(seconds: 60));
        expect(input.stops, ['capture_1']);
        clock.elapse(const Duration(seconds: 5));
        expect(submissions, isEmpty);
        expect(vm.snapshot.phase, SpeechPhase.draft);
      });
    },
  );
  test('blank final is not an accepted input', () {
    run((clock) {
      start(clock);
      finalResult('capture_1', '  ');
      clock.elapse(const Duration(seconds: 3));
      expect(submissions, isEmpty);
      expect(vm.snapshot.phase, SpeechPhase.draft);
    });
  });
  test('rejected input commit retains text for manual retry', () {
    run((clock) {
      accept = false;
      start(clock);
      finalResult('capture_1');
      clock.elapse(const Duration(seconds: 2));
      expect(vm.snapshot.phase, SpeechPhase.draft);
      expect(vm.snapshot.text, '明天开会');
      clock.elapse(const Duration(seconds: 5));
      expect(submissions, hasLength(1));
    });
  });
  test(
    'early hold release during startup cancels rather than recording later',
    () {
      run((clock) {
        input.startListening = false;
        start(clock);
        unawaited(vm.stop());
        clock.flushMicrotasks();
        input.emit('capture_1', SpeechEventKind.listening);
        finalResult('capture_1');
        clock.elapse(const Duration(seconds: 2));
        expect(submissions, isEmpty);
        expect(vm.snapshot.phase, SpeechPhase.cancelled);
      });
    },
  );
}
