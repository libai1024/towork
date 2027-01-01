import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../app/navigation_requests.dart';
import '../../app/report_generation.dart';
import '../../app/routes.dart';
import '../../domain/chat/local_chat.dart';
import '../../domain/chat/report_entry.dart';
import '../../domain/recurrence/recurrence_schedule.dart';
import '../../domain/reports/report_documents.dart';
import '../../l10n/strings.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_text_styles.dart';
import '../widgets/ai_component_card.dart';
import '../widgets/app_pressable.dart';

List<ChatReportEntry> reportEntriesFromTurn(LocalChatTurn turn) =>
    turn.undoneAt != null
    ? const []
    : reportEntriesFromHistory(turn.run.history, turn.historyStart);

void openChatReport(BuildContext context, WidgetRef ref, String reportId) {
  final target = AppRoutes.report(reportId);
  final router = GoRouter.maybeOf(context);
  if (router == null) {
    ref.read(appNavigationRequestsProvider).go(target);
  } else {
    router.push(target);
  }
}

class AgentReportResults extends ConsumerWidget {
  const AgentReportResults({super.key, required this.entries});

  final List<ChatReportEntry> entries;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final liveList = ref.watch(productionReportListProvider).valueOrNull;
    final byId = <String, ReportDocument>{
      if (liveList != null)
        for (final doc in liveList) doc.id: doc,
    };
    return Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 6,
      children: [
        for (final entry in entries)
          _ReportEntryCard(
            key: ValueKey('result-report-card-${entry.reportId}'),
            entry: entry,
            live: byId[entry.reportId],
          ),
      ],
    );
  }
}

class _ReportEntryCard extends ConsumerWidget {
  const _ReportEntryCard({super.key, required this.entry, this.live});

  final ChatReportEntry entry;
  final ReportDocument? live;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = AppColors.of(context);
    final s = context.strings;
    final doc = live;
    int year = entry.year;
    int month = entry.month;
    if (doc != null) {
      final civil = RecurrenceTimeZones.civil(
        DateTime.fromMicrosecondsSinceEpoch(doc.startAt, isUtc: true),
        doc.timezone,
      );
      year = civil.year;
      month = civil.month;
    }
    final isDraft = doc?.isDraft ?? entry.isDraft;
    final revision = doc?.revision ?? entry.revision;
    final completed = doc?.metrics.completed ?? entry.completed;
    final created = doc?.metrics.created ?? entry.created;
    final carried = doc?.metrics.carried ?? entry.carried;
    final summaryLabel = doc != null
        ? (doc.summaryStale
              ? s.reportSummaryStale
              : doc.status == ReportDocumentStatus.summaryReady
              ? s.summarized
              : s.awaitingSummary)
        : (entry.summaryReady ? s.summarized : s.awaitingSummary);
    final stateLabel = isDraft
        ? '${s.reportDraftState}  $summaryLabel'
        : '${s.reportFinalized}  ${s.reportRevisionNumber(revision)}  $summaryLabel';
    final title = s.monthlyReportProductionnavtitle(year, month);
    final summary = s.monthlyReviewChatSummary(completed, created, carried);

    return AiComponentCard(
      child: AppPressable(
        key: ValueKey('result-report-${entry.reportId}'),
        semanticLabel:
            '${s.monthlyReviewOpenReportSemantics(year, month)}, $stateLabel, $summary',
        onTap: () => openChatReport(context, ref, entry.reportId),
        child: ExcludeSemantics(
          child: Row(
            children: [
              Icon(LucideIcons.fileText, color: c.brand, size: 18),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      style: AppTextStyles.subhead.copyWith(
                        color: c.labelPrimary,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      stateLabel,
                      style: AppTextStyles.caption.copyWith(
                        color: c.labelSecondary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      summary,
                      style: AppTextStyles.footnote.copyWith(
                        color: c.labelPrimary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                s.monthlyReviewOpenAction,
                style: AppTextStyles.footnote.copyWith(
                  color: c.brand,
                  fontWeight: FontWeight.w500,
                ),
              ),
              Icon(LucideIcons.chevronRight, color: c.labelSecondary, size: 16),
            ],
          ),
        ),
      ),
    );
  }
}
