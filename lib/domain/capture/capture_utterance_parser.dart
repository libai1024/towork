import 'capture_models.dart';
import 'chinese_time_parser.dart';

export 'capture_preview_tracker.dart';

enum CaptureParserMode {
  /// V1 single-utterance baseline: treats the whole transcript as one item
  /// without multi-clause splitting, self-correction collapse, or prompts.
  v1Single,

  /// V2 preview & single-batch commit: multi-item splitting, targeted
  /// self-correction, and time-only ambiguity clarification.
  v2Preview,
}

final _clauseSplitter = RegExp(r'[，,。；;\n]+');

final _multiConnectorPrefix = RegExp(
  r'^(?:然后再|然后|接着再|接着|另外再|另外|还有|顺便再|顺便|以及|再(?!过))\s*',
);

final _standaloneCorrectionMarker = RegExp(
  r'^(?:不对|不是|错了|说错了|口误|不对不对|等一下|等等|啊不对)$',
);

final _leadingCorrectionPrefix = RegExp(r'^(?:不对|不是|说错了|口误|算了|抱歉)[，,\s]*');

final _patchVerbPattern = RegExp(
  r'^(.*?)(?:改到|改成|改为|推迟到|挪到|调到|换成|应该是|其实是|是)\s*(.+)$',
);

final _cancelPreviousPattern = RegExp(r'^(?:前面那个|刚才那个|那个)?(?:算了|不用了|取消|不要了)$');

class CaptureUtteranceParser {
  const CaptureUtteranceParser({this.mode = CaptureParserMode.v2Preview});

  final CaptureParserMode mode;

  CaptureParseResult parse(
    String transcript, {
    required DateTime now,
    String timeZoneName = '',
    String? captureId,
    int sequence = 0,
    bool isTemporary = false,
  }) {
    final trimmed = transcript.trim();
    if (trimmed.isEmpty ||
        trimmed.replaceAll(RegExp(r'[\s，,。；;！!？?、…—\-]'), '').isEmpty) {
      return CaptureParseResult(
        rawText: trimmed,
        candidates: const [],
        captureId: captureId,
        sequence: sequence,
        isTemporary: isTemporary,
      );
    }

    final ianaZone = resolveCaptureIanaZone(timeZoneName, now.timeZoneOffset);

    if (mode == CaptureParserMode.v1Single) {
      final spec = parseChineseTemporal(trimmed, now: now, ianaZone: ianaZone);
      final item = _DraftCandidate(
        rawClause: trimmed,
        taskClause: trimmed,
        spec: spec,
      ).toCandidate(0, ianaZone, allowClarification: false);
      return CaptureParseResult(
        rawText: trimmed,
        candidates: [item],
        captureId: captureId,
        sequence: sequence,
        isTemporary: isTemporary,
      );
    }

    final drafts = _parseMultiAndCorrections(
      trimmed,
      now: now,
      ianaZone: ianaZone,
    );
    return CaptureParseResult(
      rawText: trimmed,
      candidates: [
        for (var i = 0; i < drafts.length; i++)
          drafts[i].toCandidate(i, ianaZone),
      ],
      captureId: captureId,
      sequence: sequence,
      isTemporary: isTemporary,
    );
  }

  List<_DraftCandidate> _parseMultiAndCorrections(
    String raw, {
    required DateTime now,
    required String? ianaZone,
  }) {
    final segments = raw
        .split(_clauseSplitter)
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    if (segments.isEmpty) return const [];

    final drafts = <_DraftCandidate>[];
    var pendingCorrection = false;

    for (var rawClause in segments) {
      if (_standaloneCorrectionMarker.hasMatch(rawClause)) {
        if (drafts.isNotEmpty) pendingCorrection = true;
        continue;
      }

      var isCorrection = pendingCorrection;
      pendingCorrection = false;

      if (_leadingCorrectionPrefix.hasMatch(rawClause) && drafts.isNotEmpty) {
        isCorrection = true;
        rawClause = rawClause.replaceFirst(_leadingCorrectionPrefix, '').trim();
        if (rawClause.isEmpty) {
          pendingCorrection = true;
          continue;
        }
      }

      if (drafts.isNotEmpty && _cancelPreviousPattern.hasMatch(rawClause)) {
        drafts.removeLast();
        continue;
      }

      final patchMatch = drafts.isNotEmpty
          ? _patchVerbPattern.firstMatch(rawClause)
          : null;
      if (isCorrection ||
          (patchMatch != null &&
              RegExp(r'(?:改到|改成|改为|推迟到|挪到|调到)').hasMatch(rawClause))) {
        _applyCorrection(
          drafts,
          rawClause,
          patchMatch: patchMatch,
          now: now,
          ianaZone: ianaZone,
        );
        continue;
      }

      var taskClause = rawClause;
      var hadMultiConnector = false;
      if (drafts.isNotEmpty && _multiConnectorPrefix.hasMatch(taskClause)) {
        hadMultiConnector = true;
        final stripped = taskClause
            .replaceFirst(_multiConnectorPrefix, '')
            .trim();
        if (stripped.isNotEmpty) taskClause = stripped;
      }

      final spec = parseChineseTemporal(
        taskClause,
        now: now,
        ianaZone: ianaZone,
      );
      if (!hadMultiConnector &&
          drafts.isNotEmpty &&
          spec.cleanedText.isEmpty &&
          spec.hasDateOrTimeToken &&
          drafts.last.spec.day == null &&
          drafts.last.spec.repeatRule == null) {
        drafts[drafts.length - 1] = drafts.last.mergeTemporal(spec, rawClause);
        continue;
      }

      drafts.add(
        _DraftCandidate(
          rawClause: rawClause,
          taskClause: taskClause,
          spec: spec,
        ),
      );
    }

    if (drafts.isEmpty) {
      final fallback = parseChineseTemporal(raw, now: now, ianaZone: ianaZone);
      return [_DraftCandidate(rawClause: raw, taskClause: raw, spec: fallback)];
    }
    return drafts;
  }

  void _applyCorrection(
    List<_DraftCandidate> drafts,
    String correctionClause, {
    required RegExpMatch? patchMatch,
    required DateTime now,
    required String? ianaZone,
  }) {
    var targetIndex = drafts.length - 1;
    var payload = correctionClause;

    if (patchMatch != null) {
      final targetHint = patchMatch.group(1)!.trim();
      payload = patchMatch.group(2)!.trim();
      if (targetHint.isNotEmpty) {
        final matched = drafts.lastIndexWhere(
          (d) =>
              d.effectiveTitle.contains(targetHint) ||
              targetHint.contains(d.effectiveTitle),
        );
        if (matched >= 0) targetIndex = matched;
      }
    }

    final previous = drafts[targetIndex];
    final patchSpec = parseChineseTemporal(
      payload,
      now: now,
      ianaZone: ianaZone,
      fallbackDay: previous.spec.day,
    );

    if (patchSpec.hasDateOrTimeToken && patchSpec.cleanedText.isEmpty) {
      drafts[targetIndex] = previous.applyTemporalOverride(
        patchSpec,
        correctionClause,
      );
      return;
    }

    if (patchSpec.hasDateOrTimeToken && patchSpec.cleanedText.isNotEmpty) {
      final matched = drafts.lastIndexWhere(
        (d) => d.effectiveTitle == patchSpec.cleanedText,
      );
      if (matched >= 0) {
        drafts[matched] = drafts[matched].applyTemporalOverride(
          patchSpec,
          correctionClause,
        );
      } else {
        drafts[targetIndex] = _DraftCandidate(
          rawClause: '${previous.rawClause}，$correctionClause',
          taskClause: payload,
          spec: patchSpec,
        );
      }
      return;
    }

    drafts[targetIndex] = _DraftCandidate(
      rawClause: '${previous.rawClause}，$correctionClause',
      taskClause: payload,
      spec: ParsedTemporalSpec(
        cleanedText: patchSpec.cleanedText.isEmpty
            ? payload
            : patchSpec.cleanedText,
        day: previous.spec.day,
        hour: previous.spec.hour,
        minute: previous.spec.minute,
        hasExplicitTime: previous.spec.hasExplicitTime,
        hasDateOrTimeToken: previous.spec.hasDateOrTimeToken,
        ambiguousRawHour: previous.spec.ambiguousRawHour,
        remindRequested: previous.spec.remindRequested,
        remindOffsetMinutes: previous.spec.remindOffsetMinutes,
        repeatRule: previous.spec.repeatRule,
        dayPeriod: previous.spec.dayPeriod,
      ),
    );
  }
}

class _DraftCandidate {
  const _DraftCandidate({
    required this.rawClause,
    required this.taskClause,
    required this.spec,
  });

  final String rawClause;
  final String taskClause;
  final ParsedTemporalSpec spec;

  String get effectiveTitle =>
      spec.cleanedText.isEmpty ? taskClause.trim() : spec.cleanedText;

  _DraftCandidate mergeTemporal(ParsedTemporalSpec next, String extraClause) =>
      _DraftCandidate(
        rawClause: '$rawClause，$extraClause',
        taskClause: taskClause,
        spec: ParsedTemporalSpec(
          cleanedText: spec.cleanedText,
          day: next.day ?? spec.day,
          hour: next.hour ?? spec.hour,
          minute: next.hour != null ? next.minute : spec.minute,
          hasExplicitTime: next.hasExplicitTime || spec.hasExplicitTime,
          hasDateOrTimeToken: true,
          isVague: next.isVague || spec.isVague,
          ambiguousRawHour: next.ambiguousRawHour ?? spec.ambiguousRawHour,
          remindRequested: spec.remindRequested || next.remindRequested,
          remindOffsetMinutes:
              next.remindOffsetMinutes ?? spec.remindOffsetMinutes,
          repeatRule: next.repeatRule ?? spec.repeatRule,
          dayPeriod: next.dayPeriod ?? spec.dayPeriod,
        ),
      );

  _DraftCandidate applyTemporalOverride(
    ParsedTemporalSpec patch,
    String correctionClause,
  ) {
    final nextDay = patch.day ?? spec.day;
    var nextHour = patch.hour;
    var nextMinute = patch.minute;
    var nextExplicitTime = patch.hasExplicitTime;
    var nextAmbiguous = patch.ambiguousRawHour;
    final nextPeriod = patch.dayPeriod ?? spec.dayPeriod;

    if (patch.ambiguousRawHour != null && spec.dayPeriod != null) {
      final raw = patch.ambiguousRawHour!;
      nextHour = switch (spec.dayPeriod!) {
        CaptureDayPeriod.morning => raw == 12 ? 0 : raw,
        CaptureDayPeriod.afternoon ||
        CaptureDayPeriod.evening => raw >= 1 && raw <= 11 ? raw + 12 : raw,
      };
      nextExplicitTime = true;
      nextAmbiguous = null;
    } else if (!patch.hasExplicitTime &&
        patch.ambiguousRawHour == null &&
        spec.hasExplicitTime) {
      nextHour = spec.hour;
      nextMinute = spec.minute;
      nextExplicitTime = true;
    }

    return _DraftCandidate(
      rawClause: '$rawClause，$correctionClause',
      taskClause: taskClause,
      spec: ParsedTemporalSpec(
        cleanedText: spec.cleanedText,
        day: nextDay,
        hour: nextHour,
        minute: nextMinute,
        hasExplicitTime: nextExplicitTime,
        hasDateOrTimeToken: true,
        isVague: patch.isVague,
        ambiguousRawHour: nextAmbiguous,
        remindRequested: spec.remindRequested || patch.remindRequested,
        remindOffsetMinutes:
            patch.remindOffsetMinutes ?? spec.remindOffsetMinutes,
        repeatRule: patch.repeatRule ?? spec.repeatRule,
        dayPeriod: nextPeriod,
      ),
    );
  }

  CaptureCandidate toCandidate(
    int index,
    String? ianaZone, {
    bool allowClarification = true,
  }) {
    final missingAction = spec.cleanedText.isEmpty;
    final missingRecurringZone = spec.repeatRule != null && ianaZone == null;

    if (spec.isVague || missingAction || missingRecurringZone) {
      return CaptureCandidate(
        index: index,
        title: taskClause.trim(),
        rawClause: rawClause,
        parseStatus: CaptureParseStatus.needsReview,
      );
    }

    if (spec.ambiguousRawHour != null && spec.day != null) {
      if (!allowClarification) {
        return CaptureCandidate(
          index: index,
          title: taskClause.trim(),
          rawClause: rawClause,
          parseStatus: CaptureParseStatus.needsReview,
        );
      }
      final rawHour = spec.ambiguousRawHour!;
      final amHour = rawHour == 12 ? 0 : rawHour;
      final pmHour = rawHour == 12 ? 12 : rawHour + 12;
      final pmPeriod = pmHour >= 18
          ? CaptureDayPeriod.evening
          : CaptureDayPeriod.afternoon;
      return CaptureCandidate(
        index: index,
        title: taskClause.trim(),
        rawClause: rawClause,
        parseStatus: CaptureParseStatus.ambiguousTime,
        clarification: CaptureTimeClarification(
          candidateIndex: index,
          resolvedTitle: spec.cleanedText,
          rawHour: rawHour,
          minute: spec.minute,
          remindOffsetMinutes: spec.remindRequested
              ? (spec.remindOffsetMinutes ?? 0)
              : null,
          options: [
            CaptureTimeOption(
              period: CaptureDayPeriod.morning,
              hour: amHour,
              minute: spec.minute,
              resolvedDueAt: spec.day!
                  .withTime(amHour, spec.minute)
                  .toInstant(ianaZone),
            ),
            CaptureTimeOption(
              period: pmPeriod,
              hour: pmHour,
              minute: spec.minute,
              resolvedDueAt: spec.day!
                  .withTime(pmHour, spec.minute)
                  .toInstant(ianaZone),
            ),
          ],
        ),
      );
    }

    final dueAt = spec.day
        ?.withTime(
          spec.hasExplicitTime ? (spec.hour ?? 18) : 18,
          spec.hasExplicitTime ? spec.minute : 0,
        )
        .toInstant(ianaZone);

    return CaptureCandidate(
      index: index,
      title: spec.cleanedText,
      rawClause: rawClause,
      parseStatus: CaptureParseStatus.resolved,
      dueAt: dueAt,
      hasExplicitTime: spec.hasExplicitTime,
      remindOffsetMinutes: dueAt != null && spec.remindRequested
          ? (spec.remindOffsetMinutes ?? 0)
          : null,
      repeatRule: spec.repeatRule,
      repeatTimezone: spec.repeatRule != null ? ianaZone : null,
    );
  }
}
