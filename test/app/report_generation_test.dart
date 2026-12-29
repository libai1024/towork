import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:towork/agent/agent_prompt.dart';
import 'package:towork/app/report_generation.dart';
import 'package:towork/data/local/app_database.dart';
import 'package:towork/data/local/report_store.dart';
import 'package:towork/app/model_transmission.dart';
import 'package:towork/domain/ai/model_gateway.dart';
import 'package:towork/domain/reports/report_documents.dart';

import '../support/free/fake_model_gateway.dart';

import 'package:towork/domain/settings/model_settings.dart';
import 'package:towork/domain/settings/model_settings_service.dart';

class _SummaryGateway implements ModelGateway {
  _SummaryGateway(this.text);
  final String text;
  int calls = 0;
  List<ModelEvent>? script;

  @override
  Stream<ModelEvent> stream(
    ModelRequest request, {
    required String apiKey,
    ModelCancellation? cancellation,
  }) async* {
    calls++;
    expect(request.tools, isEmpty);
    final system = request.messages.first['content']! as String;
    expect(system, contains('唯一事实'));
    expect(system, contains(AgentPrompt.responseStyle));
    expect(system, contains('最多 240 字'));
    if (script case final events?) {
      yield* Stream.fromIterable(events);
      return;
    }
    yield ModelCompleted(
      assistantMessage: {'role': 'assistant', 'content': text},
      finishReason: 'stop',
    );
  }
}

class _AwaitingConsent extends _SummaryGateway implements DeferredModelGateway {
  _AwaitingConsent() : super('已核准');
  final waiting = Completer<void>();
  final consent = Completer<void>();
  ModelCancellation? signal;
  @override
  Stream<ModelEvent> stream(
    ModelRequest request, {
    required String apiKey,
    ModelCancellation? cancellation,
    Future<void> Function()? beforeSend,
  }) async* {
    signal = cancellation;
    waiting.complete();
    await consent.future;
    cancellation?.checkCancelled();
    await beforeSend?.call();
    yield* super.stream(request, apiKey: apiKey, cancellation: cancellation);
  }
}

void main() {
  late Directory dir;
  late AppDatabase db;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('towork-report-gen-');
    db = AppDatabase.background(File('${dir.path}/db.sqlite'));
  });

  tearDown(() async {
    await db.close();
    await dir.delete(recursive: true);
  });

  test(
    'weekly bounds use Monday 00:00 in the report timezone; idempotent',
    () async {
      final settings = ModelSettingsService(
        db,
        FakeKeyVault(),
        createPlatformModelGateway(),
      );
      final service = ReportGenerationService(
        db,
        settings,
        clock: () => DateTime.utc(2026, 9, 25, 3), // 周五 UTC；上海已是周五 11 点
      );
      final doc = await service.generate(
        kind: ReportPeriodKind.weekly,
        timezone: 'Asia/Shanghai',
      );
      // 2026-09-21 是周一；上海 00:00 = 前一日 16:00 UTC。
      expect(
        DateTime.fromMicrosecondsSinceEpoch(doc.startAt, isUtc: true),
        DateTime.utc(2026, 9, 20, 16),
      );
      expect(
        DateTime.fromMicrosecondsSinceEpoch(doc.endAt, isUtc: true),
        DateTime.utc(2026, 9, 27, 16),
      );
      expect(doc.kind, ReportPeriodKind.weekly);
      expect(doc.status, ReportDocumentStatus.snapshotReady);
      expect(doc.metrics.nickname, isNotEmpty);

      // 同周期重跑返回既有文档，不新建。
      final again = await service.generate(
        kind: ReportPeriodKind.weekly,
        timezone: 'Asia/Shanghai',
      );
      expect(again.id, doc.id);
      expect((await SqliteReportStore(db).list()), hasLength(1));

      // 月报：9 月 1 日上海 00:00。
      final month = await service.generate(
        kind: ReportPeriodKind.monthly,
        timezone: 'Asia/Shanghai',
      );
      expect(
        DateTime.fromMicrosecondsSinceEpoch(month.startAt, isUtc: true),
        DateTime.utc(2026, 8, 31, 16),
      );
      expect(
        DateTime.fromMicrosecondsSinceEpoch(month.endAt, isUtc: true),
        DateTime.utc(2026, 9, 30, 16),
      );
    },
  );

  test(
    'weekly boundaries stay at local midnight across both DST changes',
    () async {
      final settings = ModelSettingsService(
        db,
        FakeKeyVault(),
        _SummaryGateway('unused'),
      );
      Future<ReportDocument> generate(DateTime when) {
        return ReportGenerationService(
          db,
          settings,
          clock: () => when,
        ).generate(kind: ReportPeriodKind.weekly, timezone: 'America/New_York');
      }

      for (final (start, end, hours) in [
        (DateTime.utc(2026, 3, 2, 5), DateTime.utc(2026, 3, 9, 4), 167),
        (DateTime.utc(2026, 10, 26, 4), DateTime.utc(2026, 11, 2, 5), 169),
      ]) {
        final doc = await generate(start);
        expect(doc.startAt, start.microsecondsSinceEpoch);
        expect(doc.endAt, end.microsecondsSinceEpoch);
        expect(end.difference(start).inHours, hours);
        expect(
          (await generate(end.subtract(const Duration(microseconds: 1)))).id,
          doc.id,
        );
        expect((await generate(end)).startAt, doc.endAt);
      }
    },
  );

  Future<ReportGenerationService> withGateway(_SummaryGateway gateway) async {
    final settings = ModelSettingsService(
      db,
      FakeKeyVault(),
      createPlatformModelGateway(),
    );
    await settings.save(
      profile: ModelProfile(
        model: 'report-fixture',
        product: ProviderKind.kimiCode,
      ),
      expectedVersion: 0,
      newKey: 'synthetic-report-key',
    );
    return ReportGenerationService(db, settings, gateway: gateway);
  }

  Future<ReportDocument> weekly(ReportGenerationService service) => service
      .generate(kind: ReportPeriodKind.weekly, timezone: 'Asia/Shanghai');

  test(
    'stopping during authorization preserves the snapshot and submits nothing',
    () async {
      final gateway = _AwaitingConsent();
      final service = await withGateway(gateway);
      final doc = await weekly(service);
      final pending = service.summarize(doc);
      await gateway.waiting.future;
      final finished = expectLater(
        pending,
        throwsA(
          isA<ModelFailure>().having(
            (e) => e.code,
            'code',
            ModelFailureCode.cancelled,
          ),
        ),
      );
      expect(service.cancelSummary(doc.id), isTrue);
      expect(gateway.signal?.isCancelled, isTrue);
      expect(service.cancelSummary(doc.id), isFalse);
      await finished;
      gateway.consent.complete();
      final stored = await SqliteReportStore(db).read(doc.id);
      expect(stored!.status, ReportDocumentStatus.snapshotReady);
      expect(stored.updatedAt, doc.updatedAt);
      expect(gateway.calls, 0);
    },
  );

  test(
    'declining external transmission keeps the original report status',
    () async {
      final gateway = _AwaitingConsent();
      final service = await withGateway(gateway);
      final doc = await weekly(service);
      final result = service.summarize(doc);
      await gateway.waiting.future;
      gateway.consent.completeError(
        const ModelFailure(ModelFailureCode.cancelled),
      );
      await expectLater(
        result,
        throwsA(
          isA<ModelFailure>().having(
            (error) => error.code,
            'code',
            ModelFailureCode.cancelled,
          ),
        ),
      );
      expect(gateway.calls, 0);
      final current = await SqliteReportStore(db).read(doc.id);
      expect(current!.status, doc.status);
      expect(current.updatedAt, doc.updatedAt);
      expect(service.cancelSummary(doc.id), isFalse);
    },
  );

  test('revoking a key during consent keeps the message local', () async {
    final gateway = _AwaitingConsent();
    final vault = FakeKeyVault();
    final settings = ModelSettingsService(db, vault, gateway);
    final service = ReportGenerationService(db, settings);
    await settings.save(
      profile: ModelProfile(model: 'local-sample'),
      expectedVersion: 0,
      newKey: 'fixture',
    );
    final doc = await weekly(service);
    final result = service.summarize(doc);
    await gateway.waiting.future;
    vault.values.clear();
    gateway.consent.complete();
    await expectLater(
      result,
      throwsA(
        isA<SettingsFailure>().having(
          (e) => e.code,
          'code',
          SettingsFailureCode.missingKey,
        ),
      ),
    );
    expect(gateway.calls, 0);
    expect(
      (await SqliteReportStore(db).read(doc.id))!.updatedAt,
      doc.updatedAt,
    );
  });

  test('authorization cannot send a summary after another window switched connections', () async {
    final gateway = _AwaitingConsent();
    final settings = ModelSettingsService(db, FakeKeyVault(), gateway);
    final service = ReportGenerationService(db, settings);
    final first = await settings.save(
      profile: ModelProfile(model: 'first', product: ProviderKind.kimiCode),
      expectedVersion: 0,
      newKey: 'fixture',
    );
    final doc = await weekly(service);
    final pending = service.summarize(
      doc,
      expectedVersion: first.configuration.version,
    );
    await gateway.waiting.future;
    await settings.save(
      profile: ModelProfile(model: 'next', product: ProviderKind.deepseek),
      expectedVersion: first.configuration.version,
      newKey: 'fixture-2',
    );
    gateway.consent.complete();
    await expectLater(
      pending,
      throwsA(
        isA<SettingsFailure>().having(
          (e) => e.code,
          'code',
          SettingsFailureCode.conflict,
        ),
      ),
    );
    expect(gateway.calls, 0);
    expect(
      (await SqliteReportStore(db).read(doc.id))!.updatedAt,
      doc.updatedAt,
    );
  });

  test(
    'parallel and stale summary requests use one billed completion',
    () async {
      final gateway = _SummaryGateway('进展：完成两项。\n待改进：一项逾期。\n关注：下周复盘。');
      final service = await withGateway(gateway);
      final doc = await weekly(service);
      final summaries = await Future.wait([
        for (int i = 0; i < 4; i++) service.summarize(doc),
      ]);
      for (final result in summaries) {
        expect(result.status, ReportDocumentStatus.summaryReady);
        expect(result.summary, gateway.text);
      }
      expect(gateway.calls, 1);
      // 再次进入详情时，上一帧的快照可能还没有收到成功状态。
      final again = await service.summarize(doc);
      expect(gateway.calls, 1);
      expect(again.summary, gateway.text);
      expect((await service.summarize(again)).summary, gateway.text);
      expect(gateway.calls, 1);
    },
  );

  test(
    'only a completed, non-empty summary is archived, then retry works',
    () async {
      final gateway = _SummaryGateway('最终完整总结');
      final service = await withGateway(gateway);
      final doc = await weekly(service);
      final store = SqliteReportStore(db);
      ModelCompleted complete(String text, [String reason = 'stop']) =>
          ModelCompleted(
            assistantMessage: {'role': 'assistant', 'content': text},
            finishReason: reason,
          );

      for (final events in <List<ModelEvent>>[
        [const ModelTextDelta('这个句子不完整')],
        [complete('  \n  ')],
        [const ModelTextDelta('截断了'), complete('截断了', 'length')],
      ]) {
        gateway.script = events;
        await expectLater(service.summarize(doc), throwsA(isA<ModelFailure>()));
        final stored = (await store.read(doc.id))!;
        expect(stored.status, ReportDocumentStatus.failed);
        expect(stored.summary, isNull);
        expect(stored.snapshotId, doc.snapshotId);
      }
      gateway.script = [const ModelTextDelta('最终'), complete('  最终完整总结\n')];
      final retried = await service.summarize(doc);
      expect(retried.summary, gateway.text);
      expect(retried.snapshotId, doc.snapshotId);
      expect(gateway.calls, 4);
    },
  );
}
