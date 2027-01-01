import 'package:flutter/material.dart';
import 'package:towork/l10n/strings.dart';

import '../../../app/workspace_backup_contract.dart';
import '../../../core/widgets/app_button.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_radii.dart';
import '../../../theme/app_spacing.dart';
import '../../../theme/app_text_styles.dart';

/// Strips directory segments and control characters so host paths never render.
String sanitizeBackupLabel(String raw) {
  final cleaned = raw
      .replaceAll(RegExp(r'[\x00-\x1f\x7f]'), '')
      .trim()
      .replaceAll(RegExp(r'[/\\]+$'), '');
  if (cleaned.isEmpty) return 'backup';
  final last = cleaned.split(RegExp(r'[/\\]')).last.trim();
  return last.isEmpty ? 'backup' : last;
}

/// Formats a local timestamp for settings and backup cards without raw ISO text.
String formatWorkspaceTimestamp(
  BuildContext context,
  DateTime? timestamp, {
  required String neverLabel,
}) {
  if (timestamp == null) return neverLabel;
  final local = timestamp.toLocal();
  String two(int value) => value.toString().padLeft(2, '0');
  final hm = '${two(local.hour)}:${two(local.minute)}';
  final now = DateTime.now();
  final day = DateTime(local.year, local.month, local.day);
  final today = DateTime(now.year, now.month, now.day);
  if (day == today) return context.strings.todayRelativetimelabel(hm);
  if (day == today.subtract(const Duration(days: 1))) {
    return context.strings.yesterdayRelativetimelabel(hm);
  }
  if (local.year != now.year) {
    return '${local.year}-${two(local.month)}-${two(local.day)} $hm';
  }
  return context.strings.formattedValueExportlabel(local.month, local.day, hm);
}

String formatBackupIdentity(AppLocalizations strings, BackupIdentity identity) {
  final safeId = sanitizeBackupLabel(identity.userId);
  final rawName = identity.nickname?.trim();
  if (rawName == null || rawName.isEmpty) return safeId;
  return strings.workspaceBackupIdentityValue(rawName, safeId);
}

String? workspaceBackupStageMessage(
  AppLocalizations strings,
  BackupStage? stage,
) => switch (stage) {
  BackupStage.preparingExport => strings.workspaceBackupStagePreparingExport,
  BackupStage.verifyingExport => strings.workspaceBackupStageVerifyingExport,
  BackupStage.savingExport => strings.workspaceBackupStageSavingExport,
  BackupStage.selected => strings.workspaceBackupStageSelected,
  BackupStage.validating => strings.workspaceBackupStageValidating,
  BackupStage.userConfirmed ||
  BackupStage.staging => strings.workspaceBackupStageStaging,
  BackupStage.committing => strings.workspaceBackupStageCommitting,
  BackupStage.preview ||
  BackupStage.completed ||
  BackupStage.failed ||
  null => null,
};

String workspaceBackupErrorMessage(AppLocalizations strings, Object error) {
  if (error is! WorkspaceBackupException) {
    return strings.workspaceBackupErrUnknown;
  }
  return switch (error.code) {
    WorkspaceBackupErrorCode.unsupportedVersion =>
      strings.workspaceBackupErrUnsupportedVersion,
    WorkspaceBackupErrorCode.sizeLimit => strings.workspaceBackupErrSizeLimit,
    WorkspaceBackupErrorCode.invalidPath =>
      strings.workspaceBackupErrInvalidPath,
    WorkspaceBackupErrorCode.checksum => strings.workspaceBackupErrChecksum,
    WorkspaceBackupErrorCode.missingAttachment =>
      strings.workspaceBackupErrMissingAttachment,
    WorkspaceBackupErrorCode.invalidReference =>
      strings.workspaceBackupErrInvalidReference,
    WorkspaceBackupErrorCode.invalidFormat =>
      strings.workspaceBackupErrInvalidFormat,
    WorkspaceBackupErrorCode.busy => strings.workspaceBackupErrBusy,
    WorkspaceBackupErrorCode.storage => strings.workspaceBackupErrStorage,
    WorkspaceBackupErrorCode.changed => strings.workspaceBackupErrChanged,
  };
}

String workspaceBackupScopeSummary(
  AppLocalizations strings,
  BackupScope scope,
) {
  if (scope.includeChats && scope.includeMemories) {
    return strings.workspaceBackupScopeBothIncluded;
  }
  if (scope.includeChats) return strings.workspaceBackupScopeChatsOnly;
  if (scope.includeMemories) return strings.workspaceBackupScopeMemoriesOnly;
  return strings.workspaceBackupScopeCoreOnly;
}

class WorkspaceBackupErrorCard extends StatelessWidget {
  const WorkspaceBackupErrorCard({
    super.key,
    required this.error,
    this.onRetry,
    this.onRevalidate,
    this.enabled = true,
  });

  final Object error;
  final VoidCallback? onRetry;
  final VoidCallback? onRevalidate;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final strings = context.strings;
    final stale =
        error is WorkspaceBackupException &&
        (error as WorkspaceBackupException).code ==
            WorkspaceBackupErrorCode.changed;
    final showRetry = onRetry != null && !(stale && onRevalidate != null);
    return Semantics(
      liveRegion: true,
      container: true,
      child: Container(
        key: const ValueKey('workspace-backup-error-card'),
        width: double.infinity,
        padding: const EdgeInsets.all(AppSpacing.sm),
        decoration: BoxDecoration(
          color: c.overdueSurface,
          borderRadius: AppRadii.brLg,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              workspaceBackupErrorMessage(strings, error),
              style: AppTextStyles.footnote.copyWith(color: c.red),
            ),
            if (showRetry || onRevalidate != null) ...[
              const SizedBox(height: AppSpacing.xs),
              Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xxs,
                children: [
                  if (showRetry)
                    AppButton(
                      key: const ValueKey('workspace-backup-retry-btn'),
                      label: strings.retry,
                      type: AppButtonType.secondary,
                      enabled: enabled,
                      maxLabelLines: null,
                      onPressed: onRetry,
                    ),
                  if (onRevalidate != null)
                    AppButton(
                      key: const ValueKey('workspace-backup-revalidate-btn'),
                      label: strings.workspaceBackupRevalidateAction,
                      type: stale
                          ? AppButtonType.secondary
                          : AppButtonType.ghost,
                      enabled: enabled,
                      maxLabelLines: null,
                      onPressed: onRevalidate,
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class WorkspaceBackupCountsWrap extends StatelessWidget {
  const WorkspaceBackupCountsWrap({super.key, required this.counts});

  final BackupCounts counts;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final s = context.strings;
    final labels = <String>[
      s.workspaceBackupCountTodos(counts.todos),
      s.workspaceBackupCountCategories(counts.categories),
      s.workspaceBackupCountSeries(counts.series),
      s.workspaceBackupCountTables(counts.tables),
      s.workspaceBackupCountRows(counts.tableRows),
      s.workspaceBackupCountReports(counts.reports),
      s.workspaceBackupCountChats(counts.chatSessions),
      s.workspaceBackupCountMemories(counts.memories),
      s.workspaceBackupCountAttachments(counts.attachments),
    ];
    return Semantics(
      container: true,
      child: Wrap(
        spacing: AppSpacing.xxs,
        runSpacing: AppSpacing.xxs,
        children: [
          for (final label in labels)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: c.bgTertiary,
                borderRadius: AppRadii.brFull,
              ),
              child: Text(
                label,
                style: AppTextStyles.caption.copyWith(color: c.labelPrimary),
              ),
            ),
        ],
      ),
    );
  }
}
