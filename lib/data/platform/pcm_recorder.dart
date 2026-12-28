import 'dart:typed_data';

import 'package:record/record.dart' as record;

abstract interface class AsrRecorder {
  Future<bool> hasPermission({bool request = true});
  Future<Stream<Uint8List>> startPcm();
  Future<void> stopPcm();
  Future<void> dispose();
}

typedef RecorderFactory = Future<AsrRecorder> Function();

/// File-backed test sources have no audio session to interrupt.
abstract interface class InterruptibleAsrRecorder implements AsrRecorder {
  Stream<void> get interruptions;
}

class RecordPcmRecorder implements InterruptibleAsrRecorder {
  RecordPcmRecorder({record.AudioRecorder? recorder})
    : _recorder = recorder ?? record.AudioRecorder();
  final record.AudioRecorder _recorder;

  @override
  Stream<void> get interruptions => _recorder
      .onStateChanged()
      .where((state) => state == record.RecordState.pause)
      .map((_) {});

  @override
  Future<bool> hasPermission({bool request = true}) =>
      _recorder.hasPermission(request: request);
  @override
  Future<Stream<Uint8List>> startPcm() => _recorder.startStream(
    const record.RecordConfig(
      encoder: record.AudioEncoder.pcm16bits,
      sampleRate: 16000,
      numChannels: 1,
      // End the interrupted session as a draft. Never restart a microphone
      // automatically after a call, notification, or competing audio session.
      audioInterruption: record.AudioInterruptionMode.pause,
      iosConfig: record.IosRecordConfig(
        allowHapticsAndSystemSoundsDuringRecording: true,
      ),
    ),
  );
  @override
  Future<void> stopPcm() async {
    await _recorder.stop();
  }

  @override
  Future<void> dispose() => _recorder.dispose();
}
