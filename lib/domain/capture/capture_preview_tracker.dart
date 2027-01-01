import 'capture_models.dart';
import 'capture_utterance_parser.dart';

/// Tracks streaming partial previews by `(captureId, sequence)` (V2 1.2).
/// Rejects stale capture IDs, out-of-order sequences, and late callbacks after
/// cancellation.
class CapturePreviewTracker {
  CapturePreviewTracker({this._parser = const CaptureUtteranceParser()});

  final CaptureUtteranceParser _parser;
  String? _activeCaptureId;
  int _lastSequence = -1;
  bool _retired = false;
  CaptureParseResult? _current;

  String? get activeCaptureId => _activeCaptureId;
  int get lastSequence => _lastSequence;
  CaptureParseResult? get current => _current;

  void begin(String captureId) {
    _activeCaptureId = captureId;
    _lastSequence = 0;
    _retired = false;
    _current = null;
  }

  CaptureParseResult? updatePartial({
    required String captureId,
    required int sequence,
    required String text,
    required DateTime now,
    String timeZoneName = '',
  }) {
    if (_retired ||
        _activeCaptureId != captureId ||
        sequence <= _lastSequence) {
      return null;
    }
    _lastSequence = sequence;
    _current = _parser.parse(
      text,
      now: now,
      timeZoneName: timeZoneName,
      captureId: captureId,
      sequence: sequence,
      isTemporary: true,
    );
    return _current;
  }

  CaptureParseResult? finalize({
    required String captureId,
    required String text,
    required DateTime now,
    String timeZoneName = '',
  }) {
    if (_retired || _activeCaptureId != captureId) return null;
    _retired = true;
    _lastSequence++;
    _current = _parser.parse(
      text,
      now: now,
      timeZoneName: timeZoneName,
      captureId: captureId,
      sequence: _lastSequence,
      isTemporary: false,
    );
    return _current;
  }

  void cancel([String? captureId]) {
    if (captureId != null && _activeCaptureId != captureId) return;
    _retired = true;
    _activeCaptureId = null;
    _current = null;
  }
}
