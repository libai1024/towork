import 'dart:async';

import 'package:towork/domain/speech/speech_input.dart';

class FakeSpeechInput implements SpeechInput {
  final bus = StreamController<SpeechEvent>.broadcast(sync: true);
  final starts = <String>[], stops = <String>[], cancels = <String>[];
  bool startListening = true;
  int inspections = 0, preparations = 0, settingsOpenCount = 0;
  Object? settingsFailure;
  Completer<SpeechCapabilities>? prepareGate, inspectGate;
  Completer<void>? startGate, stopGate, cancelGate;
  SpeechCapabilities capabilities = SpeechCapabilities(
    available: true,
    authorized: true,
    locales: ['zh-CN', 'en-US'],
    onDeviceSupported: true,
  );
  @override
  Stream<SpeechEvent> get events => bus.stream;
  void emit(
    String id,
    SpeechEventKind kind, {
    String text = '',
    SpeechFailureCode? error,
  }) => bus.add(SpeechEvent(id, kind, text: text, error: error));
  @override
  Future<SpeechCapabilities> inspect(String locale) async {
    inspections++;
    return inspectGate == null ? capabilities : await inspectGate!.future;
  }

  @override
  Future<SpeechCapabilities> prepare(
    String locale, {
    bool Function()? isCurrent,
  }) async {
    preparations++;
    return prepareGate == null ? capabilities : await prepareGate!.future;
  }

  @override
  Future<void> start(
    String id, {
    required String locale,
    required bool onDevice,
  }) async {
    starts.add(id);
    if (startListening) emit(id, SpeechEventKind.listening);
    await startGate?.future;
  }

  @override
  Future<void> stop(String id) async {
    stops.add(id);
    await stopGate?.future;
  }

  @override
  Future<void> cancel(String id) async {
    cancels.add(id);
    await cancelGate?.future;
  }

  @override
  Future<void> openSettings() async {
    settingsOpenCount++;
    if (settingsFailure case final error?) throw error;
  }
}
