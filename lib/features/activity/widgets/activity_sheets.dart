import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:towork/l10n/strings.dart';

import '../../../app/activity/activity_providers.dart';
import '../../../app/navigation_requests.dart';
import '../../../app/routes.dart';
import '../../../app/workspace_state.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/app_confirm_dialog.dart';
import '../../../core/widgets/app_pressable.dart';
import '../../../core/widgets/app_sheet.dart';
import '../../../domain/models/category.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_radii.dart';
import '../../../theme/app_spacing.dart';
import '../../../theme/app_text_styles.dart';

Future<void> showActivitySourceSheet(
  BuildContext context,
  WidgetRef ref, {
  required ActivitySourceInspection inspection,
  required Future<void> Function(String todoId) onOpenTodo,
  required Future<void> Function(String captureId) onClearTranscript,
}) {
  return AppSheet.show<void>(
    context,
    title: context.strings.activityTimelineSourceSheetTitle,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.xs,
        AppSpacing.md,
        AppSpacing.md,
      ),
      child: _ActivitySourceSheetBody(
        inspection: inspection,
        onOpenTodo: onOpenTodo,
        onClearTranscript: onClearTranscript,
      ),
    ),
  );
}

class _ActivitySourceSheetBody extends ConsumerWidget {
  const _ActivitySourceSheetBody({
    required this.inspection,
    required this.onOpenTodo,
    required this.onClearTranscript,
  });

  final ActivitySourceInspection inspection;
  final Future<void> Function(String todoId) onOpenTodo;
  final Future<void> Function(String captureId) onClearTranscript;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = AppColors.of(context);
    final s = context.strings;

    final Widget content = switch (inspection.status) {
      ActivitySourceStatus.available when inspection.rawTranscript != null =>
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _captureOriginLabel(s, inspection),
              style: AppTextStyles.caption.copyWith(color: c.labelSecondary),
            ),
            const SizedBox(height: AppSpacing.xs),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(AppSpacing.sm),
              decoration: BoxDecoration(
                color: c.bgSecondary,
                borderRadius: AppRadii.brMd,
              ),
              child: SelectableText(
                inspection.rawTranscript!,
                key: const ValueKey('activity-raw-transcript-text'),
                style: AppTextStyles.body.copyWith(color: c.labelPrimary),
              ),
            ),
          ],
        ),
      ActivitySourceStatus.available when inspection.hasOpenableChat => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (inspection.chatPromptExcerpt != null)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(AppSpacing.sm),
              decoration: BoxDecoration(
                color: c.bgSecondary,
                borderRadius: AppRadii.brMd,
              ),
              child: SelectableText(
                inspection.chatPromptExcerpt!,
                style: AppTextStyles.body.copyWith(color: c.labelPrimary),
              ),
            ),
        ],
      ),
      ActivitySourceStatus.transcriptCleared => Text(
        s.activityTimelineTranscriptClearedDetail,
        key: const ValueKey('activity-source-cleared-message'),
        style: AppTextStyles.body.copyWith(color: c.labelSecondary),
      ),
      ActivitySourceStatus.chatUnavailable => Text(
        s.originalChatDeleted,
        key: const ValueKey('activity-source-chat-deleted'),
        style: AppTextStyles.body.copyWith(color: c.labelSecondary),
      ),
      ActivitySourceStatus.sourceDeleted => Text(
        s.activityTimelineSourceDeletedNotice,
        key: const ValueKey('activity-source-deleted-message'),
        style: AppTextStyles.body.copyWith(color: c.labelSecondary),
      ),
      _ => Text(
        s.activityTimelineNoTranscriptDetail,
        key: const ValueKey('activity-source-no-transcript'),
        style: AppTextStyles.body.copyWith(color: c.labelSecondary),
      ),
    };

    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          content,
          const SizedBox(height: AppSpacing.md),
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            alignment: WrapAlignment.end,
            children: [
              if (inspection.status == ActivitySourceStatus.available &&
                  inspection.rawTranscript != null &&
                  inspection.captureId != null)
                AppButton(
                  key: const ValueKey('activity-clear-transcript-btn'),
                  label: s.activityTimelineClearTranscriptAction,
                  type: AppButtonType.destructive,
                  maxLabelLines: null,
                  onPressed: () async {
                    final ok = await showAppConfirmDialog(
                      context,
                      title: s.activityTimelineClearTranscriptAction,
                      message: s.activityTimelineClearTranscriptConfirm,
                      confirmLabel: s.activityTimelineClearTranscriptAction,
                      destructive: true,
                    );
                    if (!ok || !context.mounted) return;
                    Navigator.of(context).pop();
                    await onClearTranscript(inspection.captureId!);
                  },
                ),
              if (inspection.hasOpenableChat)
                AppButton(
                  key: const ValueKey('activity-open-source-chat-btn'),
                  label: s.activityTimelineOpenChat,
                  type: AppButtonType.secondary,
                  maxLabelLines: null,
                  onPressed: () {
                    final scope = ProviderScope.containerOf(
                      context,
                      listen: false,
                    );
                    final nav = ref.read(appNavigationRequestsProvider);
                    Navigator.of(context).pop();
                    ChatLocation(
                      inspection.sourceSessionId!,
                      inspection.sourceMessageId,
                    ).select(scope);
                    nav.go(AppRoutes.home);
                  },
                ),
              if (inspection.todoAvailable)
                AppButton(
                  key: const ValueKey('activity-source-open-todo-btn'),
                  label: s.activityTimelineOpenTask,
                  type: AppButtonType.primary,
                  maxLabelLines: null,
                  onPressed: () async {
                    Navigator.of(context).pop();
                    await onOpenTodo(inspection.todoId);
                  },
                ),
            ],
          ),
        ],
      ),
    );
  }

  String _captureOriginLabel(
    AppLocalizations s,
    ActivitySourceInspection info,
  ) {
    final kind = info.captureSource == 'text_capture'
        ? s.activityTimelineCaptureSourceText
        : s.activityTimelineCaptureSourceVoice;
    final at = info.captureCreatedAt;
    return at == null ? kind : '$kind  ${formatActivityLocalDateTime(at)}';
  }
}

const String activityCategoryAll = '__all__';
const String activityCategoryUncategorized = '__uncategorized__';

Future<String?> showActivityCategorySheet(
  BuildContext context, {
  required List<Category> categories,
  required String selected,
}) {
  final s = context.strings;
  final c = AppColors.of(context);
  final active = categories.where((e) => !e.archived).toList()
    ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
  final roots = active.where((e) => e.parentId == null).toList();

  Widget row(String id, String label, {double indent = 0}) => AppPressable(
    key: ValueKey('activity-category-option-$id'),
    minSize: 44,
    onTap: () => Navigator.of(context).pop(id),
    child: Padding(
      padding: EdgeInsets.fromLTRB(16 + indent, 10, 16, 10),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: AppTextStyles.body.copyWith(
                color: c.labelPrimary,
                fontWeight: selected == id ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
          ),
          if (selected == id)
            Icon(LucideIcons.check, size: 18, color: c.labelPrimary),
        ],
      ),
    ),
  );

  return AppSheet.show<String>(
    context,
    title: s.activityTimelineAllCategories,
    child: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          row(activityCategoryAll, s.activityTimelineAllCategories),
          row(activityCategoryUncategorized, s.uncategorized),
          for (final root in roots) ...[
            row(root.id, root.name),
            for (final child in active.where((e) => e.parentId == root.id))
              row(child.id, child.name, indent: 20),
          ],
        ],
      ),
    ),
  );
}

Future<({int year, int month})?> showActivityExportMonthSheet(
  BuildContext context, {
  required int initialYear,
  required int initialMonth,
}) {
  return AppSheet.show<({int year, int month})>(
    context,
    title: context.strings.activityTimelineExportSheetTitle,
    child: _ExportMonthPickerBody(
      initialYear: initialYear,
      initialMonth: initialMonth,
    ),
  );
}

class _ExportMonthPickerBody extends StatefulWidget {
  const _ExportMonthPickerBody({
    required this.initialYear,
    required this.initialMonth,
  });

  final int initialYear;
  final int initialMonth;

  @override
  State<_ExportMonthPickerBody> createState() => _ExportMonthPickerBodyState();
}

class _ExportMonthPickerBodyState extends State<_ExportMonthPickerBody> {
  late int _year = widget.initialYear;
  late int _month = widget.initialMonth;

  void _stepMonth(int delta) {
    final next = DateTime(_year, _month + delta);
    setState(() {
      _year = next.year;
      _month = next.month;
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final s = context.strings;
    final monthLabel = formatActivityIsoMonth(_year, _month);

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.xs,
        AppSpacing.md,
        AppSpacing.md,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            s.activityTimelineExportNotice,
            style: AppTextStyles.footnote.copyWith(color: c.labelSecondary),
          ),
          const SizedBox(height: AppSpacing.md),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AppPressable(
                key: const ValueKey('activity-export-prev-month'),
                minSize: 44,
                semanticLabel: s.activityTimelinePreviousPeriod,
                borderRadius: AppRadii.brFull,
                onTap: () => _stepMonth(-1),
                child: Icon(
                  LucideIcons.chevronLeft,
                  size: 20,
                  color: c.labelPrimary,
                ),
              ),
              const SizedBox(width: 12),
              Text(
                monthLabel,
                key: const ValueKey('activity-export-selected-month'),
                style: AppTextStyles.title3.copyWith(
                  color: c.labelPrimary,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(width: 12),
              AppPressable(
                key: const ValueKey('activity-export-next-month'),
                minSize: 44,
                semanticLabel: s.activityTimelineNextPeriod,
                borderRadius: AppRadii.brFull,
                onTap: () => _stepMonth(1),
                child: Icon(
                  LucideIcons.chevronRight,
                  size: 20,
                  color: c.labelPrimary,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            alignment: WrapAlignment.end,
            children: [
              AppButton(
                key: const ValueKey('activity-cancel-export-btn'),
                label: s.cancel,
                type: AppButtonType.ghost,
                maxLabelLines: null,
                onPressed: () => Navigator.of(context).pop(),
              ),
              AppButton(
                key: const ValueKey('activity-confirm-export-btn'),
                label: s.activityTimelineExportConfirmMonth(monthLabel),
                type: AppButtonType.primary,
                maxLabelLines: null,
                onPressed: () =>
                    Navigator.of(context).pop((year: _year, month: _month)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
