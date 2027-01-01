import 'dart:io';
import 'dart:isolate';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:towork/l10n/strings.dart';

import '../../data/local/activity_schema.dart';
import '../../data/local/activity_store.dart';
import '../../data/local/export_file.dart';
import '../../domain/activity/activity_markdown.dart';
import '../../domain/activity/activity_models.dart';
import '../exports.dart';
import '../local_database_provider.dart';
import '../workspace_clock.dart';

export '../../domain/activity/activity_markdown.dart';
export '../../domain/activity/activity_models.dart';

final activityQueryStoreProvider = FutureProvider<ActivityQueryStore>((
  ref,
) async {
  final db = await ref.watch(localDatabaseProvider.future);
  final now = ref.watch(workspaceNowProvider);
  final store = SqliteActivityStore(db, clock: now);
  await store.ensureReady();
  return store;
});

final activityRevisionProvider = StreamProvider.autoDispose<int>((ref) async* {
  try {
    final db = await ref.watch(localDatabaseProvider.future);
    await installActivitySchema(db);
    yield* db
        .customSelect(
          'SELECT revision FROM $activityMetaTable WHERE id = 1',
          readsFrom: {
            db.workspaceOperations,
            db.workTodos,
            db.workCategories,
            db.chatConversations,
            db.chatTurns,
          },
        )
        .watchSingle()
        .map((r) => r.read<int>('revision'))
        .distinct();
  } on Object {
    yield 0;
  }
});

ActivityMarkdownLabels activityMarkdownLabelsFor(AppLocalizations s) =>
    ActivityMarkdownLabels(
      heading: s.activityTimelineMarkdownHeading,
      rangeLine: s.activityTimelineMarkdownRange,
      summaryLine: s.activityTimelineMarkdownSummary,
      emptyText: s.activityTimelineEmptyPeriod,
      uncategorized: s.uncategorized,
      kindCreated: s.activityTimelineKindCreated,
      kindCompleted: s.activityTimelineKindCompleted,
      kindRescheduled: s.activityTimelineKindRescheduled,
      kindCancelled: s.activityTimelineKindCancelled,
      dueFormatter: s.activityTimelineDueLabel,
      dueCleared: s.activityTimelineDueCleared,
    );

Future<File> writeActivityMonthMarkdown(
  Directory directory, {
  required int year,
  required int month,
  required String content,
}) async {
  final monthKey = formatActivityIsoMonth(year, month);
  final stem = exportFileStem('activity_$monthKey', fallback: 'activity');
  final file = File(
    '${directory.path}/${stem}_${DateTime.now().microsecondsSinceEpoch}.md',
  );
  await directory.create(recursive: true);
  return Isolate.run(
    () => writeAtomicExport(file, (writer) => writer.writeStringSync(content)),
  );
}

/// Exports visible active events for [year]-[month] as unencrypted Markdown.
/// Returns `null` when busy, inactive, or cancelled by the user. Never reads
/// or mutates `local_reports` / `report_revisions`.
Future<ExportReceipt?> exportActivityMonthMarkdown({
  required FileExport exporter,
  required ActivityQueryStore store,
  required int year,
  required int month,
  required Map<String, String> categoryNames,
  required AppLocalizations l10n,
  required bool Function() active,
}) async {
  if (!active()) return null;
  final labels = activityMarkdownLabelsFor(l10n);
  return exporter.save((directory) async {
    final events = await store.loadMonthEvents(year, month);
    final markdown = buildActivityMonthlyMarkdown(
      year: year,
      month: month,
      events: events,
      categoryNames: categoryNames,
      labels: labels,
    );
    return writeActivityMonthMarkdown(
      directory,
      year: year,
      month: month,
      content: markdown,
    );
  }, active: active);
}
