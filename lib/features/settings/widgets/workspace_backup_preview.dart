import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:towork/l10n/strings.dart';

import '../../../app/workspace_backup_contract.dart';
import '../../../core/widgets/app_button.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_radii.dart';
import '../../../theme/app_spacing.dart';
import '../../../theme/app_text_styles.dart';
import 'workspace_backup_copy.dart';

export 'workspace_backup_copy.dart';

class WorkspaceBackupPreviewPane extends StatelessWidget {
  const WorkspaceBackupPreviewPane({
    super.key,
    required this.preview,
    required this.replaceAcknowledged,
    required this.onReplaceAcknowledgedChanged,
    required this.onConfirm,
    required this.onCancel,
    required this.onRevalidate,
    this.restoring = false,
    this.progress,
    this.error,
  });

  final BackupPreview preview;
  final bool replaceAcknowledged;
  final ValueChanged<bool> onReplaceAcknowledgedChanged;
  final VoidCallback onConfirm;
  final VoidCallback onCancel;
  final VoidCallback onRevalidate;
  final bool restoring;
  final BackupProgress? progress;
  final Object? error;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final s = context.strings;
    final sourceKindLabel = preview.source == BackupSourceKind.recoveryPoint
        ? s.workspaceBackupSourceRecoveryPointLabel
        : s.workspaceBackupSourceFileLabel;
    final safeName = sanitizeBackupLabel(preview.displayName);
    final differentIdentity =
        preview.sourceIdentity.userId != preview.targetIdentity.userId;
    final stageText = restoring
        ? workspaceBackupStageMessage(s, progress?.stage ?? BackupStage.staging)
        : null;
    final changed =
        error is WorkspaceBackupException &&
        (error as WorkspaceBackupException).code ==
            WorkspaceBackupErrorCode.changed;
    final canConfirm =
        !restoring &&
        !changed &&
        (!preview.replacesExistingWorkspace || replaceAcknowledged);

    return SingleChildScrollView(
      key: const ValueKey('workspace-backup-preview-scroll'),
      primary: false,
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.xxs,
        AppSpacing.md,
        AppSpacing.md,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(
            header: true,
            child: Text(
              s.workspaceBackupPreviewHeading,
              style: AppTextStyles.subhead.copyWith(color: c.labelPrimary),
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(AppSpacing.sm),
            decoration: BoxDecoration(
              color: c.bgSecondary,
              borderRadius: AppRadii.brLg,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xxs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      '$sourceKindLabel  $safeName',
                      style: AppTextStyles.footnote.copyWith(
                        color: c.labelPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: c.fill1,
                        borderRadius: AppRadii.brFull,
                      ),
                      child: Text(
                        preview.encrypted
                            ? s.workspaceBackupEncryptedBadge
                            : s.workspaceBackupUnencryptedBadge,
                        style: AppTextStyles.caption.copyWith(
                          color: c.labelSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xxs),
                Text(
                  '${formatWorkspaceTimestamp(context, preview.createdAt, neverLabel: s.workspaceBackupNever)}'
                  '  ${s.workspaceBackupMetaVersion(preview.appVersion, preview.schemaVersion)}',
                  style: AppTextStyles.caption.copyWith(color: c.labelTertiary),
                ),
                const SizedBox(height: AppSpacing.xs),
                _IdentityLine(
                  label: s.workspaceBackupSourceIdentityLabel,
                  value: formatBackupIdentity(s, preview.sourceIdentity),
                ),
                const SizedBox(height: AppSpacing.xxs),
                _IdentityLine(
                  label: s.workspaceBackupTargetIdentityLabel,
                  value: formatBackupIdentity(s, preview.targetIdentity),
                ),
                if (differentIdentity) ...[
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    s.workspaceBackupDifferentIdentityNotice,
                    style: AppTextStyles.caption.copyWith(color: c.orange),
                  ),
                ],
                const SizedBox(height: AppSpacing.xs),
                Text(
                  workspaceBackupScopeSummary(s, preview.scope),
                  style: AppTextStyles.caption.copyWith(
                    color: c.labelSecondary,
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  preview.scope.includeCaptures
                      ? s.workspaceBackupContainsCaptures
                      : s.workspaceBackupNoCaptures,
                  style: AppTextStyles.caption.copyWith(
                    color: c.labelSecondary,
                  ),
                ),
                WorkspaceBackupCountsWrap(counts: preview.counts),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          if (preview.targetIsEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(AppSpacing.sm),
              decoration: BoxDecoration(
                color: c.fill1,
                borderRadius: AppRadii.brLg,
              ),
              child: Text(
                s.workspaceBackupEmptyTargetNotice,
                style: AppTextStyles.footnote.copyWith(color: c.labelPrimary),
              ),
            )
          else
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(AppSpacing.sm),
              decoration: BoxDecoration(
                color: c.accentSoft,
                borderRadius: AppRadii.brLg,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Icon(
                          LucideIcons.triangleAlert,
                          size: 16,
                          color: c.accentText,
                        ),
                      ),
                      const SizedBox(width: AppSpacing.xs),
                      Expanded(
                        child: Text(
                          preview.targetCounts.total == 0
                              ? s.workspaceBackupSettingsReplaceWarning
                              : s.workspaceBackupReplaceWarning(
                                  preview.targetCounts.total,
                                ),
                          style: AppTextStyles.footnote.copyWith(
                            color: c.labelPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.xxs),
                  Material(
                    type: MaterialType.transparency,
                    child: CheckboxListTile.adaptive(
                      key: const ValueKey('workspace-backup-replace-ack'),
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      activeColor: c.brand,
                      checkColor: c.onBrand,
                      value: replaceAcknowledged,
                      onChanged: restoring
                          ? null
                          : (checked) =>
                                onReplaceAcknowledgedChanged(checked == true),
                      title: Text(
                        s.workspaceBackupReplaceAcknowledge,
                        style: AppTextStyles.footnote.copyWith(
                          color: c.labelPrimary,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            s.workspaceBackupPostRestoreBoundary,
            style: AppTextStyles.caption.copyWith(color: c.labelSecondary),
          ),
          if (stageText != null) ...[
            const SizedBox(height: AppSpacing.xs),
            Semantics(
              liveRegion: true,
              child: Text(
                stageText,
                style: AppTextStyles.caption.copyWith(color: c.labelSecondary),
              ),
            ),
          ],
          if (error != null) ...[
            const SizedBox(height: AppSpacing.xs),
            WorkspaceBackupErrorCard(
              error: error!,
              enabled: !restoring,
              onRetry: canConfirm ? onConfirm : null,
              onRevalidate: onRevalidate,
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            children: [
              AppButton(
                key: const ValueKey('workspace-backup-preview-cancel'),
                label: s.cancel,
                type: AppButtonType.ghost,
                enabled: !restoring,
                maxLabelLines: null,
                onPressed: onCancel,
              ),
              AppButton(
                key: const ValueKey('workspace-backup-preview-confirm'),
                label: preview.targetIsEmpty
                    ? s.workspaceBackupConfirmImportAction
                    : s.workspaceBackupConfirmReplaceAction,
                loading: restoring,
                enabled: canConfirm,
                maxLabelLines: null,
                onPressed: onConfirm,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _IdentityLine extends StatelessWidget {
  const _IdentityLine({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Semantics(
      container: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: AppTextStyles.caption.copyWith(color: c.labelTertiary),
          ),
          Text(
            value,
            style: AppTextStyles.footnote.copyWith(color: c.labelPrimary),
          ),
        ],
      ),
    );
  }
}

class WorkspaceBackupCompletedPane extends StatelessWidget {
  const WorkspaceBackupCompletedPane({
    super.key,
    required this.receipt,
    required this.onDone,
  });

  final BackupRestoreReceipt receipt;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final s = context.strings;
    return SingleChildScrollView(
      key: const ValueKey('workspace-backup-completed-scroll'),
      primary: false,
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.xxs,
        AppSpacing.md,
        AppSpacing.md,
      ),
      child: Semantics(
        liveRegion: true,
        container: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Icon(LucideIcons.circleCheck, size: 20, color: c.green),
                const SizedBox(width: AppSpacing.xs),
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      receipt.deduplicated
                          ? s.workspaceBackupAlreadyRestored
                          : s.workspaceBackupCompletedHeading,
                      style: AppTextStyles.subhead.copyWith(
                        color: c.labelPrimary,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              formatBackupIdentity(s, receipt.restoredIdentity),
              style: AppTextStyles.footnote.copyWith(
                color: c.labelPrimary,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            if (!receipt.deduplicated)
              Text(
                s.workspaceBackupCompletedSummary(receipt.counts.total),
                style: AppTextStyles.footnote.copyWith(color: c.labelSecondary),
              ),
            if (receipt.createdRecoveryPoint != null) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(
                s.workspaceBackupCompletedRecoverySaved,
                style: AppTextStyles.caption.copyWith(color: c.labelSecondary),
              ),
            ],
            const SizedBox(height: AppSpacing.sm),
            WorkspaceBackupCountsWrap(counts: receipt.counts),
            const SizedBox(height: AppSpacing.md),
            AppButton(
              key: const ValueKey('workspace-backup-done-btn'),
              label: s.workspaceBackupDoneAction,
              expand: true,
              maxLabelLines: null,
              onPressed: onDone,
            ),
          ],
        ),
      ),
    );
  }
}
