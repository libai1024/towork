import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:towork/l10n/strings.dart';

import '../../../app/workspace_backup_contract.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/app_sheet.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_spacing.dart';
import '../../../theme/app_text_styles.dart';
import 'settings_shared.dart';
import 'workspace_backup_overview.dart';
import 'workspace_backup_preview.dart';

const workspaceBackupEntryKey = ValueKey('workspace-backup-entry');

String workspaceBackupSearchAliases(BuildContext context) {
  final s = context.strings;
  return '${s.workspaceBackupRecoveryPointHeading} '
      '${s.workspaceBackupReminderSwitch} '
      '${s.workspaceBackupLastBackup}';
}

SettingsRow workspaceBackupSettingsRow(BuildContext context, WidgetRef ref) =>
    SettingsRow(
      value: ref.watch(backupReminderDueProvider).valueOrNull == true
          ? context.strings.workspaceBackupDueLabel
          : null,
      key: workspaceBackupEntryKey,
      compact: true,
      icon: LucideIcons.archiveRestore,
      title: context.strings.workspaceBackupTitle,
      showChevron: true,
      onTap: () => showWorkspaceBackupSheet(context),
    );

Future<void> showWorkspaceBackupSheet(BuildContext context) =>
    AppSheet.show<void>(
      context,
      title: context.strings.workspaceBackupTitle,
      guarded: true,
      child: const WorkspaceBackupSheet(),
    );

enum _BackupOp { exporting, selectingFile, previewingRecoveryPoint, restoring }

enum _FailedStep { export, selectFile, previewRecoveryPoint, confirmRestore }

/// Full workspace backup, local reminder toggle, and validated restore flow.
///
/// Reads status lazily on open via [workspaceBackupActionsProvider] without
/// querying SQLite during [SettingsPage] construction.
class WorkspaceBackupSheet extends ConsumerStatefulWidget {
  const WorkspaceBackupSheet({super.key});

  @override
  ConsumerState<WorkspaceBackupSheet> createState() =>
      _WorkspaceBackupSheetState();
}

class _WorkspaceBackupSheetState extends ConsumerState<WorkspaceBackupSheet> {
  WorkspaceBackupActions? _boundActions;
  BackupStatus? _status;
  bool _loadingStatus = true;
  bool _statusLoadFailed = false;
  bool _savingReminder = false;
  BackupScope _exportScope = const BackupScope();
  _BackupOp? _activeOp;
  BackupProgress? _progress;
  Object? _error;
  _FailedStep? _failedStep;
  BackupRecoveryPoint? _failedRecoveryPoint;
  BackupPreview? _preview;
  bool _previewReleased = true;
  bool _replaceAcknowledged = false;
  BackupRestoreReceipt? _completedReceipt;

  bool get _busy => _loadingStatus || _savingReminder || _activeOp != null;

  @override
  void initState() {
    super.initState();
    _boundActions = ref.read(workspaceBackupActionsProvider);
    _reloadStatus();
  }

  @override
  void dispose() {
    _releaseUnconfirmedPreview();
    super.dispose();
  }

  void _releaseUnconfirmedPreview() {
    final preview = _preview;
    final actions = _boundActions;
    if (preview == null || _previewReleased || actions == null) return;
    _previewReleased = true;
    unawaited(actions.discardPreview(preview));
  }

  void _onProgress(BackupProgress progress) {
    if (!mounted) return;
    setState(() => _progress = progress);
  }

  Future<void> _reloadStatus() async {
    final actions = ref.read(workspaceBackupActionsProvider);
    _boundActions = actions;
    if (actions == null) {
      setState(() {
        _status = const BackupStatus();
        _loadingStatus = false;
        _statusLoadFailed = false;
      });
      return;
    }
    setState(() {
      _loadingStatus = true;
      _statusLoadFailed = false;
    });
    try {
      final status = await actions.loadStatus();
      if (!mounted) return;
      setState(() {
        _status = status;
        _loadingStatus = false;
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _statusLoadFailed = true;
        _loadingStatus = false;
      });
    }
  }

  Future<void> _toggleReminder(bool enabled) async {
    if (_busy) return;
    final actions = ref.read(workspaceBackupActionsProvider);
    if (actions == null) return;
    setState(() => _savingReminder = true);
    try {
      final updated = await actions.setReminderEnabled(enabled);
      if (!mounted) return;
      ref.invalidate(backupReminderDueProvider);
      setState(() => _status = updated);
    } on Object {
      if (mounted) {
        AppToast.show(
          context,
          message: context.strings.workspaceBackupReminderSaveFailed,
        );
      }
    } finally {
      if (mounted) setState(() => _savingReminder = false);
    }
  }

  Future<void> _runExport() async {
    if (_busy) return;
    final actions = ref.read(workspaceBackupActionsProvider);
    if (actions == null) return;
    final route = ModalRoute.of(context);
    setState(() {
      _activeOp = _BackupOp.exporting;
      _progress = const BackupProgress(BackupStage.preparingExport);
      _error = null;
      _failedStep = null;
    });
    try {
      final receipt = await actions.exportBackup(
        scope: _exportScope,
        onProgress: _onProgress,
        active: () => mounted && route?.isCurrent != false,
      );
      if (!mounted || receipt == null) return;
      ref.invalidate(backupReminderDueProvider);
      final latestActions = ref.read(workspaceBackupActionsProvider) ?? actions;
      BackupStatus? refreshed;
      try {
        refreshed = await latestActions.loadStatus();
      } on Object {
        refreshed = (_status ?? const BackupStatus()).copyWith(
          lastBackupAt: receipt.createdAt,
          reminderDue: false,
        );
      }
      if (!mounted) return;
      setState(() => _status = refreshed);
      AppToast.show(
        context,
        message: receipt.picked
            ? context.strings.workspaceBackupSaved
            : context.strings.exported(
                sanitizeBackupLabel(receipt.suggestedName),
              ),
      );
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error;
        _failedStep = _FailedStep.export;
      });
    } finally {
      if (mounted) {
        setState(() {
          _activeOp = null;
          _progress = null;
        });
      }
    }
  }

  Future<void> _runSelectBackup() async {
    if (_busy) return;
    final actions = ref.read(workspaceBackupActionsProvider);
    if (actions == null) return;
    final route = ModalRoute.of(context);
    _releaseUnconfirmedPreview();
    setState(() {
      _preview = null;
      _replaceAcknowledged = false;
      _activeOp = _BackupOp.selectingFile;
      _progress = const BackupProgress(BackupStage.selected);
      _error = null;
      _failedStep = null;
    });
    try {
      final preview = await actions.selectAndValidateBackup(
        onProgress: _onProgress,
        active: () => mounted && route?.isCurrent != false,
      );
      if (!mounted || preview == null) return;
      setState(() {
        _preview = preview;
        _previewReleased = false;
        _replaceAcknowledged = false;
        _completedReceipt = null;
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error;
        _failedStep = _FailedStep.selectFile;
      });
    } finally {
      if (mounted) {
        setState(() {
          _activeOp = null;
          _progress = null;
        });
      }
    }
  }

  Future<void> _runPreviewRecoveryPoint(BackupRecoveryPoint point) async {
    if (_busy) return;
    final actions = ref.read(workspaceBackupActionsProvider);
    if (actions == null) return;
    _releaseUnconfirmedPreview();
    setState(() {
      _preview = null;
      _replaceAcknowledged = false;
      _failedRecoveryPoint = point;
      _activeOp = _BackupOp.previewingRecoveryPoint;
      _progress = const BackupProgress(BackupStage.validating);
      _error = null;
      _failedStep = null;
    });
    try {
      final preview = await actions.previewRecoveryPoint(
        point,
        onProgress: _onProgress,
      );
      if (!mounted) return;
      setState(() {
        _preview = preview;
        _previewReleased = false;
        _replaceAcknowledged = false;
        _completedReceipt = null;
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error;
        _failedStep = _FailedStep.previewRecoveryPoint;
      });
    } finally {
      if (mounted) {
        setState(() {
          _activeOp = null;
          _progress = null;
        });
      }
    }
  }

  Future<void> _runConfirmRestore() async {
    final preview = _preview;
    if (preview == null || _busy) return;
    if (preview.replacesExistingWorkspace && !_replaceAcknowledged) return;
    final actions = ref.read(workspaceBackupActionsProvider);
    if (actions == null) return;
    setState(() {
      _activeOp = _BackupOp.restoring;
      _progress = const BackupProgress(BackupStage.userConfirmed);
      _error = null;
      _failedStep = null;
    });
    try {
      final receipt = await actions.confirmRestore(
        preview,
        allowReplace: preview.replacesExistingWorkspace && _replaceAcknowledged,
        onProgress: _onProgress,
      );
      _previewReleased = true;
      if (!mounted) return;
      final latestActions = ref.read(workspaceBackupActionsProvider);
      BackupStatus? refreshed;
      try {
        refreshed = latestActions == null
            ? _status
            : await latestActions.loadStatus();
      } on Object {
        refreshed = _status;
      }
      if (!mounted) return;
      setState(() {
        _status = refreshed;
        _preview = null;
        _replaceAcknowledged = false;
        _completedReceipt = receipt;
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error;
        _failedStep = _FailedStep.confirmRestore;
      });
    } finally {
      if (mounted) {
        setState(() {
          _activeOp = null;
          _progress = null;
        });
      }
    }
  }

  void _cancelPreview() {
    if (_activeOp == _BackupOp.restoring) return;
    _releaseUnconfirmedPreview();
    setState(() {
      _preview = null;
      _replaceAcknowledged = false;
      _error = null;
      _failedStep = null;
    });
  }

  void _revalidatePreviewSource() {
    final preview = _preview;
    final point = _failedRecoveryPoint ?? _status?.latestRecoveryPoint;
    if (preview?.source == BackupSourceKind.recoveryPoint && point != null) {
      unawaited(_runPreviewRecoveryPoint(point));
    } else {
      unawaited(_runSelectBackup());
    }
  }

  @override
  Widget build(BuildContext context) {
    _boundActions = ref.watch(workspaceBackupActionsProvider);
    return PopScope<void>(
      canPop: _activeOp == null,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _releaseUnconfirmedPreview();
      },
      child: _buildBody(context),
    );
  }

  Widget _buildBody(BuildContext context) {
    final completed = _completedReceipt;
    if (completed != null) {
      return WorkspaceBackupCompletedPane(
        receipt: completed,
        onDone: () => AppSheet.finish<void>(context),
      );
    }
    final preview = _preview;
    if (preview != null) {
      return WorkspaceBackupPreviewPane(
        preview: preview,
        replaceAcknowledged: _replaceAcknowledged,
        onReplaceAcknowledgedChanged: (v) =>
            setState(() => _replaceAcknowledged = v),
        onConfirm: _runConfirmRestore,
        onCancel: _cancelPreview,
        onRevalidate: _revalidatePreviewSource,
        restoring: _activeOp == _BackupOp.restoring,
        progress: _progress,
        error: _failedStep == _FailedStep.confirmRestore ? _error : null,
      );
    }
    if (_loadingStatus) {
      return const Padding(
        padding: EdgeInsets.all(AppSpacing.xl),
        child: Center(child: CircularProgressIndicator.adaptive()),
      );
    }
    final c = AppColors.of(context);
    final s = context.strings;
    if (_statusLoadFailed) {
      return Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              s.workspaceBackupLoadFailed,
              style: AppTextStyles.footnote.copyWith(color: c.red),
            ),
            const SizedBox(height: AppSpacing.xs),
            AppButton(
              key: const ValueKey('workspace-backup-status-retry'),
              label: s.retry,
              type: AppButtonType.secondary,
              maxLabelLines: null,
              onPressed: _reloadStatus,
            ),
          ],
        ),
      );
    }
    final restoreFailed =
        _failedStep == _FailedStep.selectFile ||
        _failedStep == _FailedStep.previewRecoveryPoint;
    return WorkspaceBackupOverviewPane(
      status: _status ?? const BackupStatus(),
      exportScope: _exportScope,
      busy: _busy,
      exporting: _activeOp == _BackupOp.exporting,
      selectingFile: _activeOp == _BackupOp.selectingFile,
      previewingRecoveryPoint: _activeOp == _BackupOp.previewingRecoveryPoint,
      stageText: workspaceBackupStageMessage(s, _progress?.stage),
      exportError: _failedStep == _FailedStep.export ? _error : null,
      restoreError: restoreFailed ? _error : null,
      onToggleReminder: _toggleReminder,
      onExportScopeChanged: (scope) => setState(() => _exportScope = scope),
      onExport: _runExport,
      onSelectBackup: _runSelectBackup,
      onPreviewRecoveryPoint: _runPreviewRecoveryPoint,
      onRetryRestore:
          _failedStep == _FailedStep.previewRecoveryPoint &&
              _failedRecoveryPoint != null
          ? () => _runPreviewRecoveryPoint(_failedRecoveryPoint!)
          : _runSelectBackup,
    );
  }
}
