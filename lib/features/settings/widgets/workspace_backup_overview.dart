import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:towork/l10n/strings.dart';

import '../../../app/workspace_backup_contract.dart';
import '../../../core/widgets/app_button.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_radii.dart';
import '../../../theme/app_spacing.dart';
import '../../../theme/app_text_styles.dart';
import 'settings_shared.dart';
import 'workspace_backup_copy.dart';

class WorkspaceBackupOverviewPane extends StatelessWidget {
  const WorkspaceBackupOverviewPane({
    super.key,
    required this.status,
    required this.exportScope,
    required this.busy,
    required this.exporting,
    required this.selectingFile,
    required this.previewingRecoveryPoint,
    required this.onToggleReminder,
    required this.onExportScopeChanged,
    required this.onExport,
    required this.onSelectBackup,
    required this.onPreviewRecoveryPoint,
    this.stageText,
    this.exportError,
    this.restoreError,
    this.onRetryRestore,
  });

  final BackupStatus status;
  final BackupScope exportScope;
  final bool busy;
  final bool exporting;
  final bool selectingFile;
  final bool previewingRecoveryPoint;
  final ValueChanged<bool> onToggleReminder;
  final ValueChanged<BackupScope> onExportScopeChanged;
  final VoidCallback onExport;
  final VoidCallback onSelectBackup;
  final ValueChanged<BackupRecoveryPoint> onPreviewRecoveryPoint;
  final String? stageText;
  final Object? exportError;
  final Object? restoreError;
  final VoidCallback? onRetryRestore;

  int _overdueDays() {
    final last = status.lastBackupAt;
    if (last == null) return status.reminderIntervalDays;
    final elapsed = DateTime.now().difference(last).inDays;
    return math.max(1, math.max(status.reminderIntervalDays, elapsed));
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final s = context.strings;
    final recoveryPoint = status.latestRecoveryPoint;
    final validating = selectingFile || previewingRecoveryPoint;

    return SingleChildScrollView(
      key: const ValueKey('workspace-backup-main-scroll'),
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
          if (status.reminderEnabled && status.reminderDue) ...[
            Container(
              key: const ValueKey('workspace-backup-reminder-banner'),
              width: double.infinity,
              padding: const EdgeInsets.all(AppSpacing.sm),
              decoration: BoxDecoration(
                color: c.accentSoft,
                borderRadius: AppRadii.brLg,
              ),
              child: Text(
                status.lastBackupAt == null
                    ? s.workspaceBackupReminderDueNever
                    : s.workspaceBackupReminderDueDays(_overdueDays()),
                style: AppTextStyles.footnote.copyWith(color: c.labelPrimary),
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
          SettingsRow(
            compact: true,
            icon: LucideIcons.history,
            title: s.workspaceBackupLastBackup,
            value: formatWorkspaceTimestamp(
              context,
              status.lastBackupAt,
              neverLabel: s.workspaceBackupNever,
            ),
          ),
          SettingsSwitchRow(
            key: const ValueKey('workspace-backup-reminder-switch'),
            compact: true,
            icon: LucideIcons.bell,
            title: s.workspaceBackupReminderSwitch,
            value: status.reminderEnabled,
            enabled: !busy,
            onChanged: onToggleReminder,
          ),
          Padding(
            padding: const EdgeInsets.only(top: 2, bottom: AppSpacing.sm),
            child: Text(
              s.workspaceBackupReminderHint,
              style: AppTextStyles.caption.copyWith(color: c.labelTertiary),
            ),
          ),
          Container(height: 0.5, color: c.separator),
          const SizedBox(height: AppSpacing.sm),
          Semantics(
            header: true,
            child: Text(
              s.workspaceBackupCreateHeading,
              style: AppTextStyles.subhead.copyWith(color: c.labelPrimary),
            ),
          ),
          const SizedBox(height: AppSpacing.xxs),
          Text(
            s.workspaceBackupBaseScopeNotice,
            style: AppTextStyles.footnote.copyWith(color: c.labelSecondary),
          ),
          CheckboxListTile.adaptive(
            key: const ValueKey('workspace-backup-include-chats'),
            contentPadding: EdgeInsets.zero,
            activeColor: c.brand,
            checkColor: c.onBrand,
            value: exportScope.includeChats,
            onChanged: busy
                ? null
                : (v) => onExportScopeChanged(
                    exportScope.copyWith(includeChats: v == true),
                  ),
            title: Text(
              s.workspaceBackupIncludeChats,
              style: AppTextStyles.body.copyWith(color: c.labelPrimary),
            ),
          ),
          CheckboxListTile.adaptive(
            key: const ValueKey('workspace-backup-include-memories'),
            contentPadding: EdgeInsets.zero,
            activeColor: c.brand,
            checkColor: c.onBrand,
            value: exportScope.includeMemories,
            onChanged: busy
                ? null
                : (v) => onExportScopeChanged(
                    exportScope.copyWith(includeMemories: v == true),
                  ),
            title: Text(
              s.workspaceBackupIncludeMemories,
              style: AppTextStyles.body.copyWith(color: c.labelPrimary),
            ),
          ),
          CheckboxListTile.adaptive(
            key: const ValueKey('workspace-backup-include-captures'),
            contentPadding: EdgeInsets.zero,
            activeColor: c.brand,
            checkColor: c.onBrand,
            value: exportScope.includeCaptures,
            onChanged: busy
                ? null
                : (v) => onExportScopeChanged(
                    exportScope.copyWith(includeCaptures: v == true),
                  ),
            title: Text(
              s.workspaceBackupIncludeCaptures,
              style: AppTextStyles.body.copyWith(color: c.labelPrimary),
            ),
          ),
          Text(
            s.workspaceBackupExclusionNotice,
            style: AppTextStyles.caption.copyWith(color: c.labelSecondary),
          ),
          const SizedBox(height: AppSpacing.xxs),
          Text(
            s.workspaceBackupSystemBoundaryNotice,
            style: AppTextStyles.caption.copyWith(color: c.labelTertiary),
          ),
          if (exporting && stageText != null) ...[
            const SizedBox(height: AppSpacing.xs),
            Semantics(
              liveRegion: true,
              child: Text(
                stageText!,
                style: AppTextStyles.caption.copyWith(color: c.labelSecondary),
              ),
            ),
          ],
          if (exportError != null) ...[
            const SizedBox(height: AppSpacing.xs),
            WorkspaceBackupErrorCard(
              error: exportError!,
              enabled: !busy,
              onRetry: onExport,
            ),
          ],
          const SizedBox(height: AppSpacing.sm),
          AppButton(
            key: const ValueKey('workspace-backup-export-btn'),
            label: s.workspaceBackupCreateAction,
            icon: LucideIcons.download,
            expand: true,
            loading: exporting,
            enabled: !busy,
            maxLabelLines: null,
            onPressed: onExport,
          ),
          const SizedBox(height: AppSpacing.md),
          Container(height: 0.5, color: c.separator),
          const SizedBox(height: AppSpacing.sm),
          Semantics(
            header: true,
            child: Text(
              s.workspaceBackupRestoreHeading,
              style: AppTextStyles.subhead.copyWith(color: c.labelPrimary),
            ),
          ),
          const SizedBox(height: AppSpacing.xxs),
          Text(
            s.workspaceBackupRestoreIntro,
            style: AppTextStyles.footnote.copyWith(color: c.labelSecondary),
          ),
          if (status.pointUnavailable)
            Text(
              s.workspaceBackupPointUnavailable,
              style: AppTextStyles.footnote.copyWith(
                color: c.overdueForeground,
              ),
            ),
          if (validating && stageText != null) ...[
            const SizedBox(height: AppSpacing.xs),
            Semantics(
              liveRegion: true,
              child: Text(
                stageText!,
                style: AppTextStyles.caption.copyWith(color: c.labelSecondary),
              ),
            ),
          ],
          if (restoreError != null) ...[
            const SizedBox(height: AppSpacing.xs),
            WorkspaceBackupErrorCard(
              error: restoreError!,
              enabled: !busy,
              onRetry: onRetryRestore,
            ),
          ],
          const SizedBox(height: AppSpacing.sm),
          AppButton(
            key: const ValueKey('workspace-backup-select-btn'),
            label: s.workspaceBackupSelectAction,
            icon: LucideIcons.folderUp,
            type: AppButtonType.secondary,
            expand: true,
            loading: selectingFile,
            enabled: !busy,
            maxLabelLines: null,
            onPressed: onSelectBackup,
          ),
          if (recoveryPoint != null) ...[
            const SizedBox(height: AppSpacing.sm),
            _RecoveryPointCard(
              point: recoveryPoint,
              busy: busy,
              loading: previewingRecoveryPoint,
              onPreview: () => onPreviewRecoveryPoint(recoveryPoint),
            ),
          ],
        ],
      ),
    );
  }
}

class _RecoveryPointCard extends StatelessWidget {
  const _RecoveryPointCard({
    required this.point,
    required this.busy,
    required this.loading,
    required this.onPreview,
  });

  final BackupRecoveryPoint point;
  final bool busy;
  final bool loading;
  final VoidCallback onPreview;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final s = context.strings;
    return Container(
      key: const ValueKey('workspace-backup-recovery-point-card'),
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: c.bgSecondary,
        borderRadius: AppRadii.brLg,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(
              s.workspaceBackupRecoveryPointHeading,
              style: AppTextStyles.footnote.copyWith(
                color: c.labelPrimary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            s.workspaceBackupRecoveryPointHint,
            style: AppTextStyles.caption.copyWith(color: c.labelSecondary),
          ),
          const SizedBox(height: AppSpacing.xxs),
          Text(
            '${formatWorkspaceTimestamp(context, point.createdAt, neverLabel: s.workspaceBackupNever)}'
            '  ${formatBackupIdentity(s, point.identity)}',
            style: AppTextStyles.caption.copyWith(color: c.labelTertiary),
          ),
          const SizedBox(height: AppSpacing.xs),
          WorkspaceBackupCountsWrap(counts: point.counts),
          const SizedBox(height: AppSpacing.xs),
          AppButton(
            key: const ValueKey('workspace-backup-recovery-point-btn'),
            label: s.workspaceBackupRecoveryPointAction,
            icon: LucideIcons.rotateCcw,
            type: AppButtonType.ghost,
            loading: loading,
            enabled: !busy,
            maxLabelLines: null,
            onPressed: onPreview,
          ),
        ],
      ),
    );
  }
}
