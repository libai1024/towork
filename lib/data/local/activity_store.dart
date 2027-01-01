import 'package:drift/drift.dart' show Variable;

import '../../domain/activity/activity_models.dart';
import 'activity_recall_queries.dart';
import 'activity_schema.dart';
import 'activity_source_inspector.dart';
import 'app_database.dart';
import 'capture_schema.dart';

/// SQLite implementation of [ActivityQueryStore], combining range pagination,
/// category filtering, D2 [LocalTextSearch], V1 capture transcript inspection,
/// and D5 bounded recall and ID verification contracts.
class SqliteActivityStore implements ActivityQueryStore {
  SqliteActivityStore(
    this.db, {
    this.clock = DateTime.now,
    this.fullTextEnabled = true,
  }) : projector = ActivityEventProjector(db, clock: clock);

  final AppDatabase db;
  final DateTime Function() clock;
  final bool fullTextEnabled;
  final ActivityEventProjector projector;

  Future<void>? _ready;

  Future<void> ensureReady() => _ready ??= installActivitySchema(db);

  Future<void> _prepareRead() async {
    await ensureReady();
    if (await projector.hasPendingBackfill()) {
      await projector.syncAll();
    }
  }

  @override
  Future<ActivityPage> queryPage({
    DateTime? start,
    DateTime? end,
    Set<ActivityEventKind>? kinds,
    Set<String>? categoryIds,
    bool uncategorizedOnly = false,
    String? searchQuery,
    bool includeUndone = true,
    ActivityCursor? after,
    int limit = 50,
  }) async {
    if (limit < 1 || limit > 200) {
      throw RangeError.range(limit, 1, 200, 'limit');
    }
    await _prepareRead();

    final trimmedSearch = searchQuery?.trim() ?? '';
    ({Set<String> todoIds, bool fullText})? searchMatch;
    if (trimmedSearch.isNotEmpty) {
      searchMatch = await matchActivityTodoIds(
        db,
        query: trimmedSearch,
        clock: clock,
        fullTextEnabled: fullTextEnabled,
      );
    }

    return db.transaction(() async {
      final revision = await _readRevision();
      if (after != null && after.revision != revision) {
        throw const ActivityTimelineChanged();
      }
      if ((kinds != null && kinds.isEmpty) ||
          (!uncategorizedOnly && categoryIds != null && categoryIds.isEmpty) ||
          (searchMatch != null && searchMatch.todoIds.isEmpty)) {
        return ActivityPage(
          items: const [],
          revision: revision,
          fullTextSearchUsed: searchMatch?.fullText ?? false,
        );
      }

      final hasCapture = await hasCaptureSchemaTables(db);
      final clauses = <String>[];
      final args = <Variable<Object>>[];

      if (!includeUndone) clauses.add('e.is_undone = 0');
      if (start != null) {
        clauses.add('e.occurred_at >= ?');
        args.add(Variable.withInt(start.toUtc().microsecondsSinceEpoch));
      }
      if (end != null) {
        clauses.add('e.occurred_at < ?');
        args.add(Variable.withInt(end.toUtc().microsecondsSinceEpoch));
      }
      if (kinds != null) {
        clauses.add('e.event_kind IN (${_placeholders(kinds.length)})');
        for (final k in kinds) {
          args.add(Variable.withString(k.wire));
        }
      }
      if (uncategorizedOnly) {
        clauses.add('t.category_id IS NULL');
      } else if (categoryIds != null) {
        clauses.add('t.category_id IN (${_placeholders(categoryIds.length)})');
        for (final id in categoryIds) {
          args.add(Variable.withString(id));
        }
      }
      if (searchMatch != null) {
        final ids = searchMatch.todoIds.toList();
        clauses.add('e.entity_id IN (${_placeholders(ids.length)})');
        for (final id in ids) {
          args.add(Variable.withString(id));
        }
      }
      if (after != null) {
        clauses.add('(e.occurred_at, e.event_id) < (?, ?)');
        args
          ..add(Variable.withInt(after.occurredAtMicros))
          ..add(Variable.withString(after.eventId));
      }

      final where = clauses.isEmpty ? '' : 'WHERE ${clauses.join(' AND ')}';
      final sql =
          '${activityEventSelectSql(hasCapture: hasCapture)} '
          '$where ORDER BY e.occurred_at DESC, e.event_id DESC LIMIT ?';
      args.add(Variable.withInt(limit + 1));

      final rows = await db.customSelect(sql, variables: args).get();
      final slice = rows.take(limit).map(decodeActivityEventRow).toList();
      final next = rows.length <= limit
          ? null
          : (
              occurredAtMicros: slice.last.occurredAtMicros,
              eventId: slice.last.eventId,
              revision: revision,
            );
      return ActivityPage(
        items: slice,
        next: next,
        revision: revision,
        fullTextSearchUsed: searchMatch?.fullText ?? false,
      );
    });
  }

  @override
  Future<ActivityPeriodSummary> summarizePeriod({
    required DateTime start,
    required DateTime end,
    Set<String>? categoryIds,
    bool uncategorizedOnly = false,
  }) async {
    await _prepareRead();
    if (!uncategorizedOnly && categoryIds != null && categoryIds.isEmpty) {
      return const ActivityPeriodSummary(
        created: 0,
        completed: 0,
        rescheduled: 0,
        cancelled: 0,
      );
    }
    final clauses = <String>[
      'e.is_undone = 0',
      'e.occurred_at >= ?',
      'e.occurred_at < ?',
    ];
    final args = <Variable<Object>>[
      Variable.withInt(start.toUtc().microsecondsSinceEpoch),
      Variable.withInt(end.toUtc().microsecondsSinceEpoch),
    ];
    if (uncategorizedOnly) {
      clauses.add('t.category_id IS NULL');
    } else if (categoryIds != null) {
      clauses.add('t.category_id IN (${_placeholders(categoryIds.length)})');
      for (final id in categoryIds) {
        args.add(Variable.withString(id));
      }
    }
    final rows = await db
        .customSelect(
          'SELECT e.event_kind AS kind, COUNT(*) AS total '
          'FROM activity_events e '
          'JOIN work_todos t ON t.id = e.entity_id AND t.deleted_at IS NULL '
          'WHERE ${clauses.join(' AND ')} GROUP BY e.event_kind',
          variables: args,
        )
        .get();
    var created = 0, completed = 0, rescheduled = 0, cancelled = 0;
    for (final row in rows) {
      final count = row.read<int>('total');
      switch (ActivityEventKind.tryFromWire(row.read<String>('kind'))) {
        case ActivityEventKind.created:
          created = count;
        case ActivityEventKind.completed:
          completed = count;
        case ActivityEventKind.rescheduled:
          rescheduled = count;
        case ActivityEventKind.cancelled:
          cancelled = count;
        case null:
          break;
      }
    }
    return ActivityPeriodSummary(
      created: created,
      completed: completed,
      rescheduled: rescheduled,
      cancelled: cancelled,
    );
  }

  @override
  Future<OnThisDaySummary> loadOnThisDay(
    DateTime today, {
    int perSection = 5,
  }) async {
    await _prepareRead();
    final dismissed = await isOnThisDayDismissed();
    final dates = resolveOnThisDayDates(today);
    if (dismissed) {
      return OnThisDaySummary(
        dismissed: true,
        lastMonthDate: dates.lastMonthDate,
        lastYearDate: dates.lastYearDate,
      );
    }
    final cap = perSection.clamp(1, 20);
    Future<List<ActivityEvent>> readDay(DateTime? date) async {
      if (date == null) return const [];
      final bounds = activityPeriodBounds(date, ActivityPeriodUnit.day);
      final page = await queryPage(
        start: bounds.start,
        end: bounds.end,
        includeUndone: false,
        limit: cap,
      );
      return page.items;
    }

    return OnThisDaySummary(
      dismissed: false,
      lastMonthDate: dates.lastMonthDate,
      lastYearDate: dates.lastYearDate,
      lastMonthEvents: await readDay(dates.lastMonthDate),
      lastYearEvents: await readDay(dates.lastYearDate),
    );
  }

  @override
  Future<bool> isOnThisDayDismissed() async {
    await ensureReady();
    final row = await db
        .customSelect(
          'SELECT on_this_day_dismissed FROM activity_timeline_prefs WHERE id = 1',
        )
        .getSingleOrNull();
    return (row?.read<int>('on_this_day_dismissed') ?? 0) != 0;
  }

  @override
  Future<void> setOnThisDayDismissed(bool dismissed) async {
    await ensureReady();
    await db.transaction(() async {
      await db.customStatement(
        'INSERT INTO activity_timeline_prefs '
        '(id, on_this_day_dismissed, updated_at) VALUES (1, ?, ?) '
        'ON CONFLICT(id) DO UPDATE SET '
        'on_this_day_dismissed = excluded.on_this_day_dismissed, '
        'updated_at = excluded.updated_at',
        [dismissed ? 1 : 0, clock().toUtc().microsecondsSinceEpoch],
      );
      await db.customStatement(
        'UPDATE activity_timeline_meta SET revision = revision + 1 WHERE id = 1',
      );
    });
  }

  @override
  Future<List<ActivityEvent>> loadMonthEvents(
    int year,
    int month, {
    Set<String>? categoryIds,
    bool uncategorizedOnly = false,
  }) async {
    await _prepareRead();
    if (!uncategorizedOnly && categoryIds != null && categoryIds.isEmpty) {
      return const [];
    }
    final start = DateTime(year, month);
    final end = DateTime(year, month + 1);
    final hasCapture = await hasCaptureSchemaTables(db);
    final clauses = <String>[
      'e.is_undone = 0',
      'e.occurred_at >= ?',
      'e.occurred_at < ?',
    ];
    final args = <Variable<Object>>[
      Variable.withInt(start.toUtc().microsecondsSinceEpoch),
      Variable.withInt(end.toUtc().microsecondsSinceEpoch),
    ];
    if (uncategorizedOnly) {
      clauses.add('t.category_id IS NULL');
    } else if (categoryIds != null) {
      clauses.add('t.category_id IN (${_placeholders(categoryIds.length)})');
      for (final id in categoryIds) {
        args.add(Variable.withString(id));
      }
    }
    final rows = await db
        .customSelect(
          '${activityEventSelectSql(hasCapture: hasCapture)} '
          'WHERE ${clauses.join(' AND ')} '
          'ORDER BY e.occurred_at DESC, e.event_id DESC',
          variables: args,
        )
        .get();
    return rows.map(decodeActivityEventRow).toList(growable: false);
  }

  @override
  Future<ActivitySourceInspection> inspectEventSource(
    String eventId, {
    int? expectedTodoVersion,
  }) async {
    await _prepareRead();
    return inspectActivityEventSource(
      db,
      eventId: eventId,
      expectedTodoVersion: expectedTodoVersion,
    );
  }

  @override
  Future<void> clearEventTranscript(String captureId) async {
    await ensureReady();
    if (!await hasCaptureSchemaTables(db)) return;
    final nowUs = clock().toUtc().microsecondsSinceEpoch;
    await db.transaction(() async {
      await db.customStatement(
        'UPDATE $captureMainTable '
        'SET raw_text = NULL, raw_cleared_at = COALESCE(raw_cleared_at, ?) '
        'WHERE capture_id = ?',
        [nowUs, captureId],
      );
      await db.customStatement(
        'UPDATE activity_timeline_meta SET revision = revision + 1 WHERE id = 1',
      );
    });
  }

  @override
  Future<ActivityRecallResult> searchRecallEvidence(
    ActivityRecallQuery query,
  ) async {
    await _prepareRead();
    return runActivityRecallSearch(
      db,
      query: query,
      clock: clock,
      fullTextEnabled: fullTextEnabled,
    );
  }

  @override
  Future<Map<String, ActivityVerifiedEvent>> verifyEventsByIds(
    Iterable<String> eventIds, {
    Map<String, int>? expectedTodoVersions,
  }) async {
    await _prepareRead();
    return verifyActivityEventsByIds(
      db,
      eventIds: eventIds,
      expectedTodoVersions: expectedTodoVersions,
    );
  }

  Future<int> _readRevision() async {
    final row = await db
        .customSelect(
          'SELECT revision FROM activity_timeline_meta WHERE id = 1',
        )
        .getSingle();
    return row.read<int>('revision');
  }
}

String _placeholders(int count) => List.filled(count, '?').join(', ');
