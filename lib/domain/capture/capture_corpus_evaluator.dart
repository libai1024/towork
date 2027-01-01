import 'capture_eval_corpus.dart';
import 'capture_models.dart';
import 'capture_utterance_parser.dart';

class CaptureCategoryScore {
  const CaptureCategoryScore({
    required this.category,
    required this.total,
    required this.persisted,
    required this.exactMatch,
    required this.falseClarifications,
    required this.clarificationMatches,
  });

  final CaptureCorpusCategory category;
  final int total;
  final int persisted;
  final int exactMatch;
  final int falseClarifications;
  final int clarificationMatches;
}

class CaptureCorpusReport {
  CaptureCorpusReport({
    required this.mode,
    required this.total,
    required this.persisted,
    required this.exactMatch,
    required this.nonAmbiguousTotal,
    required this.falseClarifications,
    required this.ambiguousTotal,
    required this.ambiguousDetected,
    required Map<CaptureCorpusCategory, CaptureCategoryScore> byCategory,
    required List<String> mismatchedIds,
  }) : byCategory = Map.unmodifiable(byCategory),
       mismatchedIds = List.unmodifiable(mismatchedIds);

  final CaptureParserMode mode;
  final int total;
  final int persisted;
  final int exactMatch;
  final int nonAmbiguousTotal;
  final int falseClarifications;
  final int ambiguousTotal;
  final int ambiguousDetected;
  final Map<CaptureCorpusCategory, CaptureCategoryScore> byCategory;
  final List<String> mismatchedIds;

  double get persistenceRate => total == 0 ? 0 : persisted / total;
  double get firstPassExactRate => total == 0 ? 0 : exactMatch / total;
  double get falseClarificationRate =>
      nonAmbiguousTotal == 0 ? 0 : falseClarifications / nonAmbiguousTotal;

  String formatSummary() {
    final lines = <String>[
      'Mode=${mode.name} total=$total persisted=$persisted/$total '
          'exact=$exactMatch/$total falseClarify=$falseClarifications/$nonAmbiguousTotal '
          'ambiguityRecall=$ambiguousDetected/$ambiguousTotal',
      for (final entry in byCategory.entries)
        '  ${entry.key.name}: exact=${entry.value.exactMatch}/${entry.value.total}, '
            'persisted=${entry.value.persisted}/${entry.value.total}, '
            'falseClarify=${entry.value.falseClarifications}',
    ];
    return lines.join('\n');
  }
}

class CaptureCorpusEvaluator {
  const CaptureCorpusEvaluator._();

  static CaptureCorpusReport evaluate(
    List<CaptureCorpusSample> samples, {
    required CaptureParserMode mode,
    DateTime? now,
    String timeZoneName = captureCorpusReferenceZone,
  }) {
    final parser = CaptureUtteranceParser(mode: mode);
    final refNow = now ?? captureCorpusReferenceNow;
    var persisted = 0;
    var exact = 0;
    var nonAmbiguousTotal = 0;
    var falseClarifications = 0;
    var ambiguousTotal = 0;
    var ambiguousDetected = 0;
    final mismatched = <String>[];
    final buckets = <CaptureCorpusCategory, List<(bool, bool, bool, bool)>>{};

    for (final sample in samples) {
      final result = parser.parse(
        sample.utterance,
        now: refNow,
        timeZoneName: timeZoneName,
      );
      final didPersist = !result.isEmpty;
      if (didPersist) persisted++;

      final hasClarification = result.candidates.any(
        (c) => c.clarification != null,
      );
      if (sample.expectsClarification) {
        ambiguousTotal++;
        if (hasClarification) ambiguousDetected++;
      } else {
        nonAmbiguousTotal++;
        if (hasClarification) falseClarifications++;
      }

      final isExact = _matchesExpected(sample, result, mode: mode);
      if (isExact) {
        exact++;
      } else {
        mismatched.add(sample.id);
      }

      (buckets[sample.category] ??= []).add((
        didPersist,
        isExact,
        !sample.expectsClarification && hasClarification,
        sample.expectsClarification == hasClarification,
      ));
    }

    final byCategory = <CaptureCorpusCategory, CaptureCategoryScore>{
      for (final entry in buckets.entries)
        entry.key: CaptureCategoryScore(
          category: entry.key,
          total: entry.value.length,
          persisted: entry.value.where((e) => e.$1).length,
          exactMatch: entry.value.where((e) => e.$2).length,
          falseClarifications: entry.value.where((e) => e.$3).length,
          clarificationMatches: entry.value.where((e) => e.$4).length,
        ),
    };

    return CaptureCorpusReport(
      mode: mode,
      total: samples.length,
      persisted: persisted,
      exactMatch: exact,
      nonAmbiguousTotal: nonAmbiguousTotal,
      falseClarifications: falseClarifications,
      ambiguousTotal: ambiguousTotal,
      ambiguousDetected: ambiguousDetected,
      byCategory: byCategory,
      mismatchedIds: mismatched,
    );
  }

  static bool _matchesExpected(
    CaptureCorpusSample sample,
    CaptureParseResult actual, {
    required CaptureParserMode mode,
  }) {
    if (actual.candidates.length != sample.expectedItems.length) return false;
    final hasClarification = actual.candidates.any(
      (c) => c.clarification != null,
    );
    if (mode == CaptureParserMode.v2Preview &&
        hasClarification != sample.expectsClarification) {
      return false;
    }
    for (var i = 0; i < sample.expectedItems.length; i++) {
      final exp = sample.expectedItems[i];
      final got = actual.candidates[i];
      if (got.title != exp.title ||
          got.dueAt?.toUtc() != exp.dueUtc?.toUtc() ||
          got.hasReminder != exp.hasReminder ||
          got.repeatRule != exp.repeatRule ||
          got.needsReview != exp.needsReview) {
        return false;
      }
    }
    return true;
  }
}
