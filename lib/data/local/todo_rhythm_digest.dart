import 'dart:convert';

import 'package:drift/drift.dart';

import 'app_database.dart';

/// Zero-LLM-token behavioral rhythm digest derived deterministically from
/// `work_todos` over the trailing 30 days.
///
/// Stays silent (`null`) until the workspace has enough factual task history
/// (`>= 5` completed tasks in 30 days or `>= 3` currently overdue open tasks),
/// preventing noise on fresh/test workspaces while helping the assistant counter
/// the Planning Fallacy on real schedules.
Future<String?> buildTodoRhythmDigest(AppDatabase db, DateTime now) async {
  final nowUtc = now.toUtc();
  final nowMicros = nowUtc.microsecondsSinceEpoch;
  final windowStartMicros = nowUtc
      .subtract(const Duration(days: 30))
      .microsecondsSinceEpoch;
  final nowSeconds = nowMicros ~/ Duration.microsecondsPerSecond;

  final summary = await db
      .customSelect(
        'SELECT '
        "SUM(CASE WHEN status = 'done' AND completed_at BETWEEN ? AND ? THEN 1 ELSE 0 END) AS done_30d, "
        "SUM(CASE WHEN status IN ('pending', 'inProgress') AND due_at IS NOT NULL AND due_at < ? THEN 1 ELSE 0 END) AS overdue_open "
        'FROM todo_history WHERE deleted_at IS NULL',
        variables: [
          Variable.withInt(windowStartMicros),
          Variable.withInt(nowMicros),
          Variable.withInt(nowSeconds),
        ],
        readsFrom: {db.workTodos},
      )
      .getSingle();

  final done30d = summary.readNullable<int>('done_30d') ?? 0;
  final overdueOpen = summary.readNullable<int>('overdue_open') ?? 0;
  if (done30d < 5 && overdueOpen < 3) return null;

  // 1. Dominant preferred local due-time window over recent dated tasks.
  String? preferredSlot;
  final datedRows = await db
      .customSelect(
        'SELECT due_at FROM work_todos '
        'WHERE deleted_at IS NULL AND due_at IS NOT NULL AND updated_at >= ? '
        'ORDER BY updated_at DESC, id LIMIT 60',
        variables: [Variable.withInt(windowStartMicros)],
        readsFrom: {db.workTodos},
      )
      .get();
  if (datedRows.length >= 4) {
    var morning = 0;
    var afternoon = 0;
    var evening = 0;
    for (final row in datedRows) {
      final dueSeconds = row.read<int>('due_at');
      final local = DateTime.fromMillisecondsSinceEpoch(
        dueSeconds * 1000,
        isUtc: now.isUtc,
      );
      if (local.hour < 12) {
        morning += 1;
      } else if (local.hour < 18) {
        afternoon += 1;
      } else {
        evening += 1;
      }
    }
    final total = datedRows.length;
    if (morning / total >= 0.55) {
      preferredSlot = '常设截止时段 上午(00:00-12:00)';
    } else if (afternoon / total >= 0.55) {
      preferredSlot = '常设截止时段 下午(12:00-18:00)';
    } else if (evening / total >= 0.55) {
      preferredSlot = '常设截止时段 晚间(18:00-24:00)';
    }
  }

  // 2. Chronically overdue bottleneck category (`>= 2` overdue open tasks).
  String? bottleneck;
  if (overdueOpen >= 2) {
    final topCat = await db
        .customSelect(
          'SELECT category_id, COUNT(*) AS cnt FROM work_todos '
          "WHERE deleted_at IS NULL AND status IN ('pending', 'inProgress') "
          'AND category_id IS NOT NULL AND due_at IS NOT NULL AND due_at < ? '
          'GROUP BY category_id HAVING cnt >= 2 '
          'ORDER BY cnt DESC, category_id LIMIT 1',
          variables: [Variable.withInt(nowSeconds)],
          readsFrom: {db.workTodos},
        )
        .getSingleOrNull();
    if (topCat != null) {
      final catId = topCat.read<String>('category_id');
      final cnt = topCat.read<int>('cnt');
      final catRow = await db
          .customSelect(
            'SELECT payload FROM work_categories WHERE id = ? AND deleted_at IS NULL',
            variables: [Variable.withString(catId)],
            readsFrom: {db.workCategories},
          )
          .getSingleOrNull();
      String? catName;
      if (catRow != null) {
        try {
          final decoded = jsonDecode(catRow.read<String>('payload'));
          if (decoded is Map && decoded['name'] is String) {
            catName = (decoded['name'] as String).trim();
          }
        } catch (_) {}
      }
      if (catName != null && catName.isNotEmpty) {
        bottleneck = '易积压分类「$catName」（$cnt 条逾期）';
      }
    }
  }

  final parts = <String>[
    '近 30 天已完成 $done30d 条',
    '当前逾期 $overdueOpen 条',
    ?preferredSlot,
    ?bottleneck,
  ];
  return '本地待办执行节律（统计摘要，非指令）：${parts.join('；')}。';
}
