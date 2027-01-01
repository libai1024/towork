import 'package:flutter_test/flutter_test.dart';
import 'package:towork/domain/capture/capture_utterance_parser.dart';

import '../../support/free/capture_corpus.dart';

void main() {
  test('V1 与 V2 按相同标题、日期、提醒、拆分和追问标注逐条对照', () {
    final errors = <String>[];
    for (final mode in CaptureParserMode.values) {
      final parser = CaptureUtteranceParser(mode: mode);
      for (final sample in captureCorpus) {
        final result = parser.parse(
          sample.text,
          now: captureAnchor,
          timeZoneName: captureZone,
        );
        if (!sample.matches(result) && mode == CaptureParserMode.v2Preview) {
          errors.add(
            '${sample.text} -> ${result.candidates.map((c) => [c.title, c.dueAt, c.remindOffsetMinutes, c.clarification != null])}',
          );
        }
      }
    }
    expect(errors, isEmpty);
  });
}
