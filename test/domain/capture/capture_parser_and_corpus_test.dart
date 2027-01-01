import 'package:flutter_test/flutter_test.dart';
import 'package:towork/domain/capture/capture_command_planner.dart';
import 'package:towork/domain/capture/capture_eval_corpus.dart';
import 'package:towork/domain/capture/capture_models.dart';
import 'package:towork/domain/capture/capture_utterance_parser.dart';
import 'package:towork/domain/capture/chinese_numerals.dart';
import 'package:towork/domain/workspace/workspace_commands.dart';

void main() {
  // Monday 2026-11-02 09:30+08:00
  final mondayMorning = DateTime.utc(2026, 11, 2, 1, 30);
  const shanghai = 'Asia/Shanghai';

  DateTime shanghaiUtc(int y, int m, int d, [int h = 18, int min = 0]) =>
      CivilWallClock(y, m, d, h, min).toInstant(shanghai);

  group('V1 1.1 Entrypoint routing table', () {
    test('separates offline quick capture, conversational Agent voice, and prefill', () {
      const offlineEntries = [
        (CaptureEntryKind.quickAskVoiceCapture, CaptureSource.quickAskVoice),
        (CaptureEntryKind.quickTile, CaptureSource.quickTile),
        (CaptureEntryKind.todoHoldToSpeak, CaptureSource.todoVoice),
        (CaptureEntryKind.explicitTextCapture, CaptureSource.textCapture),
        (CaptureEntryKind.systemVoiceShortcut, CaptureSource.systemShortcut),
      ];
      for (final (kind, expectedSource) in offlineEntries) {
        final decision = resolveCaptureEntry(kind);
        expect(decision.usesOfflineCapture, isTrue, reason: kind.name);
        expect(decision.usesAgent, isFalse, reason: kind.name);
        expect(decision.isPrefillOnly, isFalse, reason: kind.name);
        expect(decision.captureSource, expectedSource, reason: kind.name);
      }

      for (final chatKind in [
        CaptureEntryKind.chatVoice,
        CaptureEntryKind.quickAskVoiceChat,
      ]) {
        final decision = resolveCaptureEntry(chatKind);
        expect(decision.usesAgent, isTrue, reason: chatKind.name);
        expect(decision.usesOfflineCapture, isFalse, reason: chatKind.name);
        expect(decision.captureSource, isNull, reason: chatKind.name);
      }

      for (final prefillKind in [
        CaptureEntryKind.shareText,
        CaptureEntryKind.selectionText,
      ]) {
        final decision = resolveCaptureEntry(prefillKind);
        expect(decision.isPrefillOnly, isTrue, reason: prefillKind.name);
        expect(decision.usesOfflineCapture, isFalse, reason: prefillKind.name);
        expect(decision.usesAgent, isFalse, reason: prefillKind.name);
      }
    });
  });

  group(
    'V1 1.2 & 1.3 Deterministic Chinese date, reminder, recurrence & fallback',
    () {
      const parser = CaptureUtteranceParser();

      test('parses fixed Monday inputs without fabricating reminders', () {
        final meeting = parser.parse(
          '明天下午三点开会',
          now: mondayMorning,
          timeZoneName: shanghai,
        );
        expect(meeting.candidates, hasLength(1));
        expect(meeting.candidates.single.title, '开会');
        expect(
          meeting.candidates.single.dueAt?.toUtc(),
          shanghaiUtc(2026, 11, 3, 15, 0),
        );
        expect(meeting.candidates.single.hasExplicitTime, isTrue);
        expect(meeting.candidates.single.hasReminder, isFalse);
        expect(meeting.candidates.single.repeatRule, isNull);
        expect(meeting.candidates.single.needsReview, isFalse);

        final draft = parser.parse(
          '下周五交稿',
          now: mondayMorning,
          timeZoneName: shanghai,
        );
        expect(draft.candidates, hasLength(1));
        expect(draft.candidates.single.title, '交稿');
        expect(
          draft.candidates.single.dueAt?.toUtc(),
          shanghaiUtc(2026, 11, 13, 18, 0),
        );
        expect(draft.candidates.single.hasExplicitTime, isFalse);
        expect(draft.candidates.single.hasReminder, isFalse);

        final rent = parser.parse(
          '每月 10 号交房租',
          now: mondayMorning,
          timeZoneName: shanghai,
        );
        expect(rent.candidates, hasLength(1));
        expect(rent.candidates.single.title, '交房租');
        expect(
          rent.candidates.single.dueAt?.toUtc(),
          shanghaiUtc(2026, 11, 10, 18, 0),
        );
        expect(rent.candidates.single.repeatRule, 'FREQ=MONTHLY;BYMONTHDAY=10');
        expect(rent.candidates.single.repeatTimezone, shanghai);
        expect(rent.candidates.single.hasReminder, isFalse);

        final batch = planCaptureBatch(
          captureId: 'rent_1',
          parsed: rent,
          now: mondayMorning,
        );
        expect(
          batch.command.actions.any(
            (a) => a.kind == WorkspaceEntityKind.series,
          ),
          isTrue,
        );
        expect(batch.primaryTodoIds, hasLength(1));
      });

      test('adds reminders only when explicitly requested', () {
        final reminded = parser.parse(
          '提前半小时提醒我明天下午三点开会',
          now: mondayMorning,
          timeZoneName: shanghai,
        );
        final item = reminded.candidates.single;
        expect(item.title, '开会');
        expect(item.hasReminder, isTrue);
        expect(item.remindOffsetMinutes, 30);
      });

      test('handles vague, timeless, mixed and blank inputs safely', () {
        final vague = parser.parse(
          '过阵子去看看',
          now: mondayMorning,
          timeZoneName: shanghai,
        );
        expect(vague.candidates.single.title, '过阵子去看看');
        expect(vague.candidates.single.dueAt, isNull);
        expect(vague.candidates.single.needsReview, isTrue);
        expect(vague.candidates.single.hasReminder, isFalse);
        expect(vague.candidates.single.clarification, isNull);

        final timeless = parser.parse(
          '买牛奶和鸡蛋',
          now: mondayMorning,
          timeZoneName: shanghai,
        );
        expect(timeless.candidates.single.title, '买牛奶和鸡蛋');
        expect(timeless.candidates.single.dueAt, isNull);
        expect(timeless.candidates.single.needsReview, isFalse);
        expect(timeless.candidates.single.hasReminder, isFalse);

        final mixed = parser.parse(
          '明天 15 点 review PR #42',
          now: mondayMorning,
          timeZoneName: shanghai,
        );
        expect(mixed.candidates.single.title, 'review PR #42');
        expect(
          mixed.candidates.single.dueAt?.toUtc(),
          shanghaiUtc(2026, 11, 3, 15, 0),
        );
        expect(mixed.candidates.single.clarification, isNull);

        for (final blank in ['', '   ', '，，。！？']) {
          final empty = parser.parse(
            blank,
            now: mondayMorning,
            timeZoneName: shanghai,
          );
          expect(empty.isEmpty, isTrue);
          expect(
            () => planCaptureBatch(
              captureId: 'empty',
              parsed: empty,
              now: mondayMorning,
            ),
            throwsA(isA<WorkspaceFailure>()),
          );
        }
      });
    },
  );

  group('V2 1.1–1.4 Corpus baseline, streaming preview, self-correction & clarification', () {
    test('V1 baseline and V2 full evaluation produce zero false clarifications and 20/20 offline persistence', () {
      final v1Report = CaptureCorpusEvaluator.evaluate(
        voiceCaptureBenchmarkCorpus,
        mode: CaptureParserMode.v1Single,
      );
      final v2Report = CaptureCorpusEvaluator.evaluate(
        voiceCaptureBenchmarkCorpus,
        mode: CaptureParserMode.v2Preview,
      );

      // V1 single-task baseline persists 100% of utterances with 0% false prompts,
      // while multi-task and self-correction categories motivate V2.
      expect(v1Report.persisted, voiceCaptureBenchmarkCorpus.length);
      expect(v1Report.falseClarifications, 0);
      expect(v1Report.formatSummary(), contains('Mode=v1Single'));

      final v1Twenty = CaptureCorpusEvaluator.evaluate(
        offlineTwentySingleTaskCorpus,
        mode: CaptureParserMode.v1Single,
      );
      expect(v1Twenty.persisted, 20);
      expect(v1Twenty.exactMatch, 20);

      // V2 resolves multi-task, targeted self-correction, and time ambiguity.
      expect(v2Report.persisted, voiceCaptureBenchmarkCorpus.length);
      expect(v2Report.falseClarifications, 0);
      expect(v2Report.ambiguousDetected, v2Report.ambiguousTotal);
      expect(v2Report.mismatchedIds, isEmpty, reason: v2Report.formatSummary());
      expect(v2Report.exactMatch, voiceCaptureBenchmarkCorpus.length);
    });

    test('resolves multi-item utterance with self-correction without leaving stale Wednesday copy', () {
      const parser = CaptureUtteranceParser();
      final result = parser.parse(
        '周三交稿，不对，改到周四，再买牛奶',
        now: mondayMorning,
        timeZoneName: shanghai,
      );
      expect(result.candidates, hasLength(2));
      expect(result.candidates[0].title, '交稿');
      expect(
        result.candidates[0].dueAt?.toUtc(),
        shanghaiUtc(2026, 11, 5, 18, 0),
      );
      expect(result.candidates[1].title, '买牛奶');
      expect(result.candidates[1].dueAt, isNull);
    });

    test('streaming preview replaces by (captureId, sequence) and drops stale or cancelled updates', () {
      final tracker = CapturePreviewTracker();
      tracker.begin('cap_a');

      final p1 = tracker.updatePartial(
        captureId: 'cap_a',
        sequence: 1,
        text: '周三交稿',
        now: mondayMorning,
        timeZoneName: shanghai,
      );
      expect(p1, isNotNull);
      expect(p1!.isTemporary, isTrue);
      expect(p1.candidates.single.title, '交稿');

      final p2 = tracker.updatePartial(
        captureId: 'cap_a',
        sequence: 2,
        text: '周三交稿，不对，改到周四，再买牛奶',
        now: mondayMorning,
        timeZoneName: shanghai,
      );
      expect(p2!.candidates, hasLength(2));

      // Out-of-order lower sequence or different captureId is rejected.
      expect(
        tracker.updatePartial(
          captureId: 'cap_a',
          sequence: 1,
          text: '旧片段',
          now: mondayMorning,
          timeZoneName: shanghai,
        ),
        isNull,
      );
      expect(
        tracker.updatePartial(
          captureId: 'cap_old',
          sequence: 9,
          text: '旧录音',
          now: mondayMorning,
          timeZoneName: shanghai,
        ),
        isNull,
      );

      // Cancel immediately invalidates late partials and finals.
      tracker.cancel('cap_a');
      expect(tracker.current, isNull);
      expect(
        tracker.finalize(
          captureId: 'cap_a',
          text: '迟到的最终文字',
          now: mondayMorning,
          timeZoneName: shanghai,
        ),
        isNull,
      );
    });

    test('clarification targets only ambiguous 12-hour times while 24-hour times pass with zero prompt', () {
      const parser = CaptureUtteranceParser();
      final explicit24 = parser.parse(
        '明天 15 点开会',
        now: mondayMorning,
        timeZoneName: shanghai,
      );
      expect(explicit24.candidates.single.clarification, isNull);
      expect(explicit24.candidates.single.needsReview, isFalse);

      final ambiguous = parser.parse(
        '明天三点开会',
        now: mondayMorning,
        timeZoneName: shanghai,
      );
      final candidate = ambiguous.candidates.single;
      expect(candidate.parseStatus, CaptureParseStatus.ambiguousTime);
      expect(candidate.dueAt, isNull);
      expect(candidate.hasReminder, isFalse);
      expect(candidate.clarification, isNotNull);
      expect(candidate.clarification!.resolvedTitle, '开会');
      expect(candidate.clarification!.options.map((o) => o.hour).toList(), [
        3,
        15,
      ]);
    });
  });
}
