import 'package:drift/drift.dart';

/// Immutable report snapshots (FC5): metrics and their exact denominators
/// are frozen at capture; summaries and renders reference, never rewrite.
class LocalReports extends Table {
  TextColumn get id => text()();
  TextColumn get kind => text()();
  IntColumn get startAt => integer()();
  IntColumn get endAt => integer()();
  TextColumn get timezone => text()();
  TextColumn get snapshot => text()();
  TextColumn get status => text()();
  TextColumn get summary => text().nullable()();
  TextColumn get templateId => text().nullable()();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();
  TextColumn get periodState =>
      text().withDefault(const Constant('finalized'))();
  IntColumn get revision => integer().withDefault(const Constant(1))();
  TextColumn get metricsHash => text().withDefault(const Constant(''))();
  IntColumn get metricsVersion => integer().withDefault(const Constant(1))();
  TextColumn get summaryHash => text().nullable()();
  IntColumn get summaryRevision => integer().nullable()();
  @override
  Set<Column<Object>> get primaryKey => {id};
}

class ReportPeriods extends Table {
  TextColumn get periodKey => text()();
  TextColumn get reportId => text().unique()();
  @override
  Set<Column<Object>> get primaryKey => {periodKey};
}

class ReportRevisions extends Table {
  TextColumn get reportId => text()();
  IntColumn get revision => integer()();
  TextColumn get document => text()();
  TextColumn get operationId => text().unique()();
  @override
  Set<Column<Object>> get primaryKey => {reportId, revision};
}
