import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../workspace/workspace_commands.dart';

/// Frozen report statistics (FC5). Every rate carries its exact numerator and
/// denominator; recurring materialized instances count as todos; cancelled is
/// never completion. All window checks are UTC instant comparisons — the
/// caller derives period bounds from the user's calendar timezone.
enum ReportDocumentStatus { snapshotReady, summaryReady, failed }

enum ReportPeriodKind { weekly, monthly, custom }

class ReportRate {
  const ReportRate({
    required this.numerator,
    required this.denominator,
    required this.label,
  });
  final int numerator, denominator;

  /// 口径 in one sentence, stored so later UI never guesses the formula.
  final String label;
  double? get value => denominator == 0 ? null : numerator * 100 / denominator;

  int? changeFrom(ReportRate? prior) {
    final current = value, previous = prior?.value;
    return current == null || previous == null
        ? null
        : (current - previous).round();
  }

  Map<String, Object?> toJson() => {
    'numerator': numerator,
    'denominator': denominator,
    'label': label,
  };
  factory ReportRate.fromJson(Map<String, Object?> json) => ReportRate(
    numerator: json['numerator']! as int,
    denominator: json['denominator']! as int,
    label: json['label']! as String,
  );
}

class ReportCategoryMetric {
  const ReportCategoryMetric({
    required this.id,
    required this.name,
    required this.colorValue,
    required this.created,
    required this.completed,
  });
  final String id, name;
  final int colorValue, created, completed;

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'color_value': colorValue,
    'created': created,
    'completed': completed,
  };
  factory ReportCategoryMetric.fromJson(Map<String, Object?> json) =>
      ReportCategoryMetric(
        id: json['id']! as String,
        name: json['name']! as String,
        colorValue: json['color_value']! as int,
        created: json['created']! as int,
        completed: json['completed']! as int,
      );
}

class ReportWeek {
  const ReportWeek(this.label, this.created, this.completed);
  final String label;
  final int created, completed;
  Map<String, Object?> toJson() => {
    'label': label,
    'created': created,
    'completed': completed,
  };
  factory ReportWeek.fromJson(Map<String, Object?> m) => ReportWeek(
    m['label'] as String,
    m['created'] as int,
    m['completed'] as int,
  );
}

class ReportRoutine {
  const ReportRoutine(this.title, this.completed, this.total);
  final String title;
  final int completed, total;
  Map<String, Object?> toJson() => {
    'title': title,
    'completed': completed,
    'total': total,
  };
  factory ReportRoutine.fromJson(Map<String, Object?> m) => ReportRoutine(
    m['title'] as String,
    m['completed'] as int,
    m['total'] as int,
  );
}

class ReportCarry {
  const ReportCarry(this.id, this.title, this.version);
  final String id, title;
  final int version;
  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'version': version,
  };
  factory ReportCarry.fromJson(Map<String, Object?> m) =>
      ReportCarry(m['id'] as String, m['title'] as String, m['version'] as int);
}

class ReportMetrics {
  const ReportMetrics({
    this.weeks = const [],
    this.routines = const [],
    this.carryItems = const [],
    this.metricsVersion = 1,
    this.previousMetricsVersion,
    this.unknownCancellations = 0,
    this.previousUnknownCancellations = 0,
    required this.created,
    required this.completed,
    required this.cancelledInWindow,
    required this.openAtEnd,
    required this.overdueAtEnd,
    required this.completion,
    required this.byCategory,
    this.previousCompleted,
    this.previousCompletion,
    required this.dataRowsTotal,
    required this.dataRowsCreated,
    required this.nickname,
  });
  final List<ReportWeek> weeks;
  final List<ReportRoutine> routines;
  final List<ReportCarry> carryItems;
  final int metricsVersion;
  final int? previousMetricsVersion;
  final int unknownCancellations, previousUnknownCancellations;
  bool get sameBasis => (previousMetricsVersion ?? 1) == metricsVersion;
  int? get changePoints =>
      sameBasis ? completion.changeFrom(previousCompletion) : null;
  int get carried => overdueAtEnd;

  final int created, completed, cancelledInWindow, openAtEnd, overdueAtEnd;
  final ReportRate completion;
  final List<ReportCategoryMetric> byCategory;
  final int? previousCompleted;
  final ReportRate? previousCompletion;
  final int dataRowsTotal, dataRowsCreated;
  final String nickname;

  Map<String, Object?> toJson() => {
    // Keep unversioned v1 payloads byte-compatible with their saved digest.
    if (metricsVersion >= 2) ...{
      'metrics_version': metricsVersion,
      if (weeks.isNotEmpty) 'weeks': [for (final item in weeks) item.toJson()],
      if (routines.isNotEmpty)
        'routines': [for (final item in routines) item.toJson()],
      if (carryItems.isNotEmpty)
        'carry_items': [for (final item in carryItems) item.toJson()],
      'carried': carried,
      'unknown_cancellations': unknownCancellations,
      'previous_unknown_cancellations': previousUnknownCancellations,
      if (changePoints != null) 'change_points': changePoints,
    },
    if (previousMetricsVersion != null)
      'previous_metrics_version': previousMetricsVersion,
    'created': created,
    'completed': completed,
    'cancelled_in_window': cancelledInWindow,
    'open_at_end': openAtEnd,
    'overdue_at_end': overdueAtEnd,
    'completion': completion.toJson(),
    'by_category': [for (final c in byCategory) c.toJson()],
    if (previousCompleted != null) 'previous_completed': previousCompleted,
    if (previousCompletion != null)
      'previous_completion': previousCompletion!.toJson(),
    'data_rows_total': dataRowsTotal,
    'data_rows_created': dataRowsCreated,
    'nickname': nickname,
  };
  factory ReportMetrics.fromJson(Map<String, Object?> json) => ReportMetrics(
    weeks: List.unmodifiable(
      (json['weeks'] as List? ?? const []).cast<Map<String, Object?>>().map(
        ReportWeek.fromJson,
      ),
    ),
    routines: List.unmodifiable(
      (json['routines'] as List? ?? const []).cast<Map<String, Object?>>().map(
        ReportRoutine.fromJson,
      ),
    ),
    carryItems: List.unmodifiable(
      (json['carry_items'] as List? ?? const [])
          .cast<Map<String, Object?>>()
          .map(ReportCarry.fromJson),
    ),
    metricsVersion: json['metrics_version'] as int? ?? 1,
    previousMetricsVersion: json['previous_metrics_version'] as int?,
    unknownCancellations: json['unknown_cancellations'] as int? ?? 0,
    previousUnknownCancellations:
        json['previous_unknown_cancellations'] as int? ?? 0,
    created: json['created']! as int,
    completed: json['completed']! as int,
    cancelledInWindow: json['cancelled_in_window']! as int,
    openAtEnd: json['open_at_end']! as int,
    overdueAtEnd: (json['carried'] ?? json['overdue_at_end'])! as int,
    completion: ReportRate.fromJson(
      (json['completion']! as Map).cast<String, Object?>(),
    ),
    byCategory: List.unmodifiable([
      for (final raw in json['by_category']! as List)
        ReportCategoryMetric.fromJson((raw as Map).cast<String, Object?>()),
    ]),
    previousCompleted: json['previous_completed'] as int?,
    previousCompletion: json['previous_completion'] == null
        ? null
        : ReportRate.fromJson(
            (json['previous_completion']! as Map).cast<String, Object?>(),
          ),
    dataRowsTotal: json['data_rows_total']! as int,
    dataRowsCreated: json['data_rows_created']! as int,
    nickname: json['nickname']! as String,
  );
}

/// The immutable artifact: an archived report never rewrites when nicknames
/// or categories are renamed later, because refs live inside the snapshot.
class ReportDocument {
  const ReportDocument({
    required this.id,
    required this.kind,
    required this.startAt,
    required this.endAt,
    required this.timezone,
    required this.metrics,
    required this.status,
    this.summary,
    this.templateId,
    required this.snapshotId,
    this.isCurrent = true,
    this.isDraft = false,
    this.revision = 1,
    this.summaryHash,
    this.summaryRevision,
    this.categoryScope,
    required this.createdAt,
    required this.updatedAt,
  });
  final String id, timezone, snapshotId;
  // Projection only. A duplicate v13 ID remains readable by its original link.
  final bool isCurrent;
  final bool isDraft;
  final int revision;
  final String? summaryHash;
  final int? summaryRevision;
  final List<String>? categoryScope;
  String get metricsHash =>
      snapshotId.isEmpty ? reportSnapshotId(snapshotJson()) : snapshotId;
  bool get summaryStale =>
      summary != null &&
      (summaryHash != null && summaryHash != metricsHash ||
          summaryRevision != null && summaryRevision != revision);
  bool matches(ReportDocument other) =>
      id == other.id &&
      revision == other.revision &&
      metricsHash == other.metricsHash;
  Map<String, Object?> toJson() => {
    'id': id,
    'kind': kind.name,
    'start_at': startAt,
    'end_at': endAt,
    'timezone': timezone,
    'period_state': isDraft ? 'draft' : 'finalized',
    'revision': revision,
    'metrics_hash': metricsHash,
    'metrics_version': metrics.metricsVersion,
    'snapshot': snapshotJson(),
    'status': status.name,
    'summary': summary,
    'template_id': templateId,
    'summary_hash': summaryHash,
    'summary_revision': summaryRevision,
    'created_at': createdAt,
    'updated_at': updatedAt,
  };

  factory ReportDocument.fromJson(Map<String, Object?> data) {
    final raw = data['snapshot'];
    final snapshot = ((raw is String ? jsonDecode(raw) : raw) as Map)
        .cast<String, Object?>();
    final hash = reportSnapshotId(snapshot);
    if (data['metrics_hash'] case final String expected
        when expected.isNotEmpty && hash != expected) {
      throw const FormatException('Report content does not match its digest');
    }
    return ReportDocument(
      id: data['id']! as String,
      kind: ReportPeriodKind.values.byName(data['kind']! as String),
      startAt: data['start_at']! as int,
      endAt: data['end_at']! as int,
      timezone: data['timezone']! as String,
      metrics: ReportMetrics.fromJson(
        (snapshot['metrics'] as Map).cast<String, Object?>(),
      ),
      snapshotId: hash,
      isCurrent: data['is_current'] != 0,
      isDraft: data['period_state'] == 'draft',
      revision: data['revision'] as int? ?? 1,
      categoryScope: (snapshot['category_scope'] as List?)
          ?.cast<String>()
          .toList(growable: false),
      summaryHash: data['summary_hash'] as String?,
      summaryRevision: data['summary_revision'] as int?,
      status: ReportDocumentStatus.values.byName(data['status']! as String),
      summary: data['summary'] as String?,
      templateId: data['template_id'] as String?,
      createdAt: data['created_at']! as int,
      updatedAt: data['updated_at']! as int,
    );
  }
  final ReportPeriodKind kind;
  final ReportDocumentStatus status;
  final int startAt, endAt, createdAt, updatedAt;
  final ReportMetrics metrics;
  final String? summary, templateId;
  bool get endExclusive => true;

  /// Digest input: deliberately excludes any snapshot_id field so the id is
  /// a pure function of the frozen content.
  Map<String, Object?> snapshotJson() => {
    'schema_version': 1,
    'period': {
      'start': DateTime.fromMicrosecondsSinceEpoch(
        startAt,
        isUtc: true,
      ).toIso8601String(),
      'end_exclusive': DateTime.fromMicrosecondsSinceEpoch(
        endAt,
        isUtc: true,
      ).toIso8601String(),
      'timezone': timezone,
    },
    if (categoryScope != null) 'category_scope': categoryScope,
    'metrics': metrics.toJson(),
  };
}

abstract interface class ReportDocumentStore {
  Future<ReportDocument> create(ReportDocument document);
  Future<ReportDocument?> read(String id);
  Future<List<ReportDocument>> list({bool newestFirst});
  Future<ReportDocument> saveSummary(
    String id, {
    required String summary,
    String? templateId,
  });
  Future<ReportDocument> markFailed(String id);
}

/// Deterministic snapshot digest over the frozen payload.
String reportSnapshotId(Map<String, Object?> snapshotJson) => sha256
    .convert(utf8.encode(canonicalWorkspaceJson(snapshotJson)))
    .toString();
