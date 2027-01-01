import 'dart:io';
import 'dart:ui' show Color;

import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite3;
import 'package:towork/app/category_color.dart';
import 'package:towork/data/local/app_database.dart';
import 'package:towork/data/local/report_snapshot_builder.dart';
import 'package:towork/data/local/report_store.dart';
import 'package:towork/data/local/workspace_model_codec.dart';
import 'package:towork/domain/models/models.dart';
import 'package:towork/domain/reports/report_documents.dart';
import 'package:towork/domain/workspace/workspace_commands.dart';

WorkspaceEntity _todo(
  String id, {
  String status = 'pending',
  DateTime? completedAt,
  DateTime? dueAt,
  DateTime? cancelledAt,
  DateTime? deletedAt,
  String? categoryId,
  DateTime? createdAt,
  String? seriesId,
  String? rule,
}) => WorkspaceEntity(
  kind: WorkspaceEntityKind.todo,
  id: id,
  version: 1,
  data: {
    'title': id,
    'note': null,
    'status': status,
    'priority': 'none',
    'due_at': dueAt?.toUtc().toIso8601String(),
    'remind_at': null,
    'remind_rules': <Object?>[],
    'repeat_rule': rule,
    'repeat_timezone': null,
    'series_id': seriesId,
    'occurrence_key': null,
    'occurrence_index': null,
    'occurrence_at': null,
    'category_id': categoryId,
    'source': 'manual',
    'source_message_id': null,
    'tags': <Object?>[],
    'sort_order': 0,
    if (cancelledAt != null)
      'cancelled_at': cancelledAt.toUtc().toIso8601String(),
    'completed_at': completedAt?.toUtc().toIso8601String(),
  },
  createdAt: createdAt ?? DateTime.utc(2026, 9, 20),
  deletedAt: deletedAt,
  updatedAt: DateTime.utc(2026, 9, 20),
);

ReportMetrics _month(int month, List<WorkspaceEntity> items) =>
    ReportSnapshotBuilder.build(
      snapshot: WorkspaceSnapshot(items),
      nickname: '林',
      startAt: DateTime.utc(2026, month).microsecondsSinceEpoch,
      endAt: DateTime.utc(2026, month + 1).microsecondsSinceEpoch,
      previousStartAt: DateTime.utc(2026, month - 1).microsecondsSinceEpoch,
      categoryIds: items
          .where((e) => e.kind == WorkspaceEntityKind.category)
          .map((e) => e.id),
    );

void main() {
  test('月度固定事项按到期月份归属，按周统计首尾截断且不重复', () {
    final m = _month(11, [
      for (final day in [1, 30, 31])
        _todo(
          '账单$day',
          seriesId: 'rent',
          rule: 'FREQ=MONTHLY;BYMONTHDAY=1',
          dueAt: DateTime.utc(2026, 11, day),
          status: day == 1 ? 'done' : 'pending',
          completedAt: day == 1 ? DateTime.utc(2026, 11, 1) : null,
        ),
      _todo(
        '周会',
        seriesId: 'weekly',
        rule: 'FREQ=WEEKLY',
        dueAt: DateTime.utc(2026, 11, 9),
      ),
    ]);
    expect(m.routines.single.completed, 1);
    expect(m.routines.single.total, 2);
    expect(m.weeks.first.label, '11/1–11/1');
    expect(m.weeks.last.label, '11/30–11/30');
    expect(m.weeks.fold(0, (n, x) => n + x.created), m.created);
    expect(m.weeks.fold(0, (n, x) => n + x.completed), m.completed);
    expect(ReportMetrics.fromJson(m.toJson()).toJson(), m.toJson());
  });

  test('B3 later completions do not rewrite November', () {
    final items = [
      for (var i = 0; i < 10; i++)
        _todo(
          'task$i',
          status: 'done',
          createdAt: DateTime.utc(2026, 11),
          dueAt: DateTime.utc(2026, 11, 10),
          completedAt: DateTime.utc(2026, i < 5 ? 11 : 12, 3),
        ),
    ];
    final november = _month(11, items);
    expect(november.completion.value, 50);
    expect(november.completion.numerator, 5);
    expect(november.completion.denominator, 10);
    expect(november.overdueAtEnd, 5);
    final december = _month(12, items);
    expect(december.completed, 5);
    expect(december.previousCompletion?.value, 50);
    expect(december.completion.value, isNull);
  });

  test('B4 future slots do not dilute December or inflate new tasks', () {
    final december = _month(12, [
      for (var i = 0; i < 36; i++)
        _todo(
          'slot$i',
          status: 'done',
          seriesId: i < 31 ? 'daily' : 'month$i',
          createdAt: DateTime.utc(2026, 11),
          dueAt: DateTime.utc(2026, 12, i % 31 + 1),
          completedAt: DateTime.utc(2026, 12, i % 31 + 1),
        ),
      for (var i = 1; i <= 90; i++)
        _todo(
          'future$i',
          seriesId: 'daily',
          createdAt: DateTime.utc(2026, 12, 31),
          dueAt: DateTime.utc(2027, 1, i),
        ),
    ]);
    expect(december.completion.denominator, 36);
    expect(december.completion.numerator, 36);
    expect(december.created, 36);
    expect(december.completed, 36);
    expect(december.openAtEnd, 0);
    expect(december.byCategory.single.created, 36);
  });

  test('end is exclusive for cancellation and completion, no deadline and tombstones', () {
    final end = DateTime.utc(2026, 12);
    final day = end.subtract(const Duration(days: 1));
    final todos = [
      _todo('before', status: 'cancelled', dueAt: day, cancelledAt: day),
      _todo('at', status: 'cancelled', dueAt: day, cancelledAt: end),
      _todo('next', status: 'done', dueAt: day, completedAt: end),
      _todo('undated', status: 'done', completedAt: day, createdAt: day),
      _todo(
        'deleted',
        status: 'done',
        completedAt: day,
        dueAt: day,
        deletedAt: end,
      ),
    ];
    final m = _month(11, todos);
    expect((m.completed, m.cancelledInWindow, m.carried), (1, 1, 2));
    expect((m.completion.numerator, m.completion.denominator), (0, 2));
    final next = _month(12, todos);
    expect((next.completed, next.cancelledInWindow, next.carried), (1, 1, 0));
    final single = _month(11, [todos[3]]);
    expect((single.created, single.completed, single.carried), (1, 1, 0));
    expect(single.completion.value, isNull);
    expect(single.changePoints, isNull);
  });

  test(
    'an early completion counts by due date, missing evidence is explicit',
    () {
      final nov = DateTime.utc(2026, 11);
      final m = _month(11, [
        _todo(
          'early',
          status: 'done',
          completedAt: DateTime.utc(2026, 10, 30),
          dueAt: nov,
        ),
        _todo('lost', status: 'cancelled', dueAt: nov),
        _todo('later', status: 'pending', dueAt: DateTime.utc(2026, 12)),
      ]);
      expect((m.unknownCancellations, m.cancelledInWindow), (1, 0));
      expect((m.completed, m.openAtEnd, m.carried), (0, 1, 0));
      expect(m.completion.value, 100);
      expect(ReportMetrics.fromJson(m.toJson()).toJson(), m.toJson());
    },
  );

  test('v1 digest and label survive reads, mixed versions suppress change', () {
    final v2 = _month(11, [
      _todo('prev', dueAt: DateTime.utc(2026, 10)),
      _todo(
        'next',
        status: 'done',
        completedAt: DateTime.utc(2026, 11),
        dueAt: DateTime.utc(2026, 11),
      ),
    ]).toJson();
    final decoded = ReportMetrics.fromJson(v2);
    expect(decoded.metricsVersion, 2);
    expect(decoded.completion.label, startsWith('v2'));
    expect(decoded.changePoints, 100);
    expect(decoded.toJson(), v2);
    expect(
      ReportMetrics.fromJson({...v2, 'previous_metrics_version': 1})
          .changePoints,
      isNull,
    );
    final legacy = <String, Object?>{
      'created': 3,
      'completed': 2,
      'cancelled_in_window': 1,
      'open_at_end': 3,
      'overdue_at_end': 2,
      'by_category': <Object?>[],
      'nickname': '旧称',
      'completion': {'numerator': 2, 'denominator': 5, 'label': '原口径'},
      'data_rows_total': 0,
      'data_rows_created': 0,
    };
    final old = ReportMetrics.fromJson(legacy);
    expect(old.metricsVersion, 1);
    expect(old.toJson(), legacy);
    expect(reportSnapshotId(old.toJson()), reportSnapshotId(legacy));
  });

  // 周：2026-09-14 00:00 UTC → 09-21 00:00 UTC（Asia/Shanghai 日历周由调用方换算）。
  final start = DateTime.utc(2026, 9, 14).microsecondsSinceEpoch;
  final end = DateTime.utc(2026, 9, 21).microsecondsSinceEpoch;
  final prevStart = DateTime.utc(2026, 9, 7).microsecondsSinceEpoch;

  test('frozen metrics: window counts, cancel excluded, denominator exact', () {
    final todos = [
      // 周内创建、周内完成。
      _todo(
        'done_in',
        dueAt: DateTime.utc(2026, 9, 16),
        status: 'done',
        completedAt: DateTime.utc(2026, 9, 16),
        createdAt: DateTime.utc(2026, 9, 15),
        categoryId: 'cat_work',
      ),
      // 重复实例：同样按实例计入完成。
      _todo(
        'repeat_instance',
        dueAt: DateTime.utc(2026, 9, 17),
        status: 'done',
        completedAt: DateTime.utc(2026, 9, 17),
        createdAt: DateTime.utc(2026, 9, 14),
        seriesId: 'series_1',
        categoryId: 'cat_work',
      ),
      // 上周完成：不计入本周 completed，也不在分母。
      _todo(
        'done_before',
        status: 'done',
        completedAt: DateTime.utc(2026, 9, 10),
        createdAt: DateTime.utc(2026, 9, 8),
      ),
      // 周内创建、无截止，只计未完成。
      _todo('open_new', createdAt: DateTime.utc(2026, 9, 18)),
      // 周前创建并到期，只计结转。
      _todo(
        'overdue_old',
        createdAt: DateTime.utc(2026, 9, 10),
        dueAt: DateTime.utc(2026, 9, 12),
      ),
      // 周内取消：不计完成；取消也不占分母。
      _todo(
        'cancelled',
        cancelledAt: DateTime.utc(2026, 9, 18),
        status: 'cancelled',
        createdAt: DateTime.utc(2026, 9, 15),
      ),
      // 下周创建：不进任何本周口径。
      _todo('future', createdAt: DateTime.utc(2026, 9, 22)),
    ];
    final snapshot = WorkspaceSnapshot([
      ...todos,
      WorkspaceEntity(
        kind: WorkspaceEntityKind.category,
        id: 'cat_work',
        version: 1,
        data: const {
          'name': '工作',
          'color_value': 0xff3366cc,
          'icon_key': 'briefcase',
          'parent_id': null,
          'sort_order': 0,
          'archived': false,
        },
        createdAt: DateTime.utc(2026, 1, 1),
        updatedAt: DateTime.utc(2026, 1, 1),
      ),
    ]);

    final metrics = ReportSnapshotBuilder.build(
      snapshot: snapshot,
      nickname: '小王',
      startAt: start,
      endAt: end,
      previousStartAt: prevStart,
      categoryIds: ['cat_work'],
      dataRowsTotal: 42,
      dataRowsCreated: 3,
    );

    expect(
      metrics.created,
      4,
      reason: '周内创建 4 条（done_in/repeat/open_new/cancelled）',
    );
    expect(metrics.completed, 2);
    expect(metrics.cancelledInWindow, 1);
    expect(metrics.openAtEnd, 2, reason: 'open_new + overdue_old');
    expect(metrics.overdueAtEnd, 1);
    expect(metrics.completion.numerator, 2);
    expect(metrics.completion.denominator, 2);
    expect(metrics.completion.value, 100.0);
    expect(metrics.completion.label, contains('期末前未取消'));
    expect(metrics.previousCompleted, 1, reason: '上周完成 done_before');
    final work = metrics.byCategory.singleWhere((c) => c.id == 'cat_work');
    expect(work.name, '工作');
    expect(work.created, 2);
    expect(work.completed, 2);
    final uncategorized = metrics.byCategory.singleWhere((c) => c.id.isEmpty);
    expect(uncategorized.created, 2, reason: 'open_new + cancelled');
    expect(uncategorized.completed, 0);
    expect(metrics.dataRowsTotal, 42);
    expect(metrics.nickname, '小王');
  });

  test('store persists immutable snapshots; summary updates status', () async {
    final dir = await Directory.systemTemp.createTemp('towork-reports-');
    var db = AppDatabase.background(File('${dir.path}/db.sqlite'));
    final store = SqliteReportStore(db);
    final metrics = ReportSnapshotBuilder.build(
      snapshot: WorkspaceSnapshot([
        WorkspaceEntity(
          kind: WorkspaceEntityKind.category,
          id: 'c1',
          version: 1,
          data: const {
            'name': '旧名',
            'color_value': 0xff112233,
            'icon_key': 'folder',
            'parent_id': null,
            'sort_order': 0,
            'archived': false,
          },
          createdAt: DateTime.utc(2026, 1, 1),
          updatedAt: DateTime.utc(2026, 1, 1),
        ),
      ]),
      nickname: '旧昵称',
      startAt: start,
      endAt: end,
      previousStartAt: prevStart,
      categoryIds: ['c1'],
    );
    final snapshotJson = {
      'schema_version': 1,
      'period': {
        'start': DateTime.fromMicrosecondsSinceEpoch(
          start,
          isUtc: true,
        ).toIso8601String(),
        'end_exclusive': DateTime.fromMicrosecondsSinceEpoch(
          end,
          isUtc: true,
        ).toIso8601String(),
        'timezone': 'Asia/Shanghai',
      },
      'metrics': metrics.toJson(),
    };
    final doc = ReportDocument(
      id: 'report_w38',
      kind: ReportPeriodKind.weekly,
      startAt: start,
      endAt: end,
      timezone: 'Asia/Shanghai',
      metrics: metrics,
      status: ReportDocumentStatus.snapshotReady,
      snapshotId: reportSnapshotId(snapshotJson),
      createdAt: 0,
      updatedAt: 0,
    );
    final saved = await store.create(doc);
    expect(saved.status, ReportDocumentStatus.snapshotReady);
    expect(saved.snapshotId, doc.snapshotId);

    final summarized = await store.saveSummary(
      'report_w38',
      summary: '本周完成了两项工作。',
      templateId: 'weekly-simple',
    );
    expect(summarized.status, ReportDocumentStatus.summaryReady);
    expect(summarized.summary, contains('两项'));
    expect(summarized.templateId, 'weekly-simple');

    await db.close();
    db = AppDatabase.background(File('${dir.path}/db.sqlite'));
    final reopened = await SqliteReportStore(db).read('report_w38');
    // 归档快照不随分类/昵称后续改名重写。
    expect(reopened!.metrics.byCategory.single.name, '旧名');
    expect(reopened.metrics.nickname, '旧昵称');
    expect(reopened.snapshotId, doc.snapshotId);
    expect(reopened.summary, contains('两项'));

    final failed = await SqliteReportStore(db).markFailed('report_w38');
    expect(failed.status, ReportDocumentStatus.failed);
    expect(failed.snapshotId, doc.snapshotId, reason: '失败不重写快照');
    // FC5：总结失败可以重生成——failed 文档允许再次保存总结。
    final retried = await SqliteReportStore(db)
        .saveSummary('report_w38', summary: '重生成总结');
    expect(retried.status, ReportDocumentStatus.summaryReady);
    await expectLater(
      SqliteReportStore(db).read('missing'),
      completion(isNull),
    );
    await db.close();
    await dir.delete(recursive: true);
  });

  test('v11 upgrade creates report tables; foreign table rolls back', () async {
    final dir = await Directory.systemTemp.createTemp('towork-reports-mig-');
    final migrationFile = File('${dir.path}/migration.sqlite');
    var raw = sqlite3.sqlite3.open(migrationFile.path);
    raw.execute(File('test/fixtures/local/schema_v11.sql').readAsStringSync());
    raw.execute('PRAGMA user_version = 11');
    raw.execute(
      "INSERT INTO local_profiles VALUES(1,'old-user','保留姓名',1,1700000000)",
    );
    raw.close();
    var db = AppDatabase.background(migrationFile);
    expect(await SqliteReportStore(db).list(), isEmpty);
    expect(
      (await db.customSelect('PRAGMA user_version').getSingle()).read<int>(
        'user_version',
      ),
      db.schemaVersion,
    );
    expect((await db.loadOrCreateProfile()).nickname, '保留姓名');
    await db.close();

    final foreign = File('${dir.path}/foreign.sqlite');
    raw = sqlite3.sqlite3.open(foreign.path);
    raw.execute(File('test/fixtures/local/schema_v11.sql').readAsStringSync());
    raw.execute('PRAGMA user_version = 11');
    raw.execute('CREATE TABLE local_reports(alien TEXT)');
    raw.close();
    db = AppDatabase.background(foreign);
    await expectLater(db.select(db.localReports).get(), throwsA(anything));
    await db.close();
    raw = sqlite3.sqlite3.open(foreign.path);
    expect(raw.select('PRAGMA user_version').single['user_version'], 11);
    raw.close();
    await dir.delete(recursive: true);
  });

  test('legacy ARGB category values stay identical across workspace codec, report metrics and UI Color', () async {
    const legacyArgb = 0xFF4A6B76;
    final createdAt = DateTime.utc(2026, 11, 2);
    final categoryEntity = WorkspaceEntity(
      kind: WorkspaceEntityKind.category,
      id: 'cat_legacy',
      version: 1,
      data: const {
        'name': '历史档案',
        'color_value': legacyArgb,
        'icon_key': 'archive',
        'parent_id': null,
        'sort_order': 0,
        'archived': false,
      },
      createdAt: createdAt,
      updatedAt: createdAt,
    );
    final decodedCategory = workspaceCategory(categoryEntity);
    expect(decodedCategory.colorValue, legacyArgb);
    expect(decodedCategory.color, const Color(legacyArgb));
    expect(categoryWorkspaceData(decodedCategory)['color_value'], legacyArgb);

    final metrics = _month(11, [
      categoryEntity,
      _todo(
        'archived_item',
        status: 'done',
        categoryId: 'cat_legacy',
        createdAt: DateTime.utc(2026, 11, 5),
        dueAt: DateTime.utc(2026, 11, 10),
        completedAt: DateTime.utc(2026, 11, 8),
      ),
    ]);
    final metric = metrics.byCategory.singleWhere(
      (item) => item.id == 'cat_legacy',
    );
    expect(metric.colorValue, legacyArgb);
    final ref = ReportCategoryRef(
      id: decodedCategory.id,
      name: decodedCategory.name,
      colorValue: decodedCategory.colorValue,
    );
    expect(ref.color, Color(metric.colorValue));
  });
}
