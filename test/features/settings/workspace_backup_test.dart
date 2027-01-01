import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/backup_export.dart';
import 'package:towork/app/providers.dart';
import 'package:towork/app/workspace_backup_contract.dart';
import 'package:towork/core/widgets/app_button.dart';
import 'package:towork/core/widgets/app_toast.dart';
import 'package:towork/features/settings/settings_page.dart';
import 'package:towork/features/settings/widgets/workspace_backup_sheet.dart';
import 'package:towork/l10n/strings.dart';
import 'package:towork/theme/app_theme.dart';

class _FakeWorkspaceBackupActions implements WorkspaceBackupActions {
  _FakeWorkspaceBackupActions({BackupStatus? initialStatus})
    : status = initialStatus ?? const BackupStatus();

  BackupStatus status;
  @override
  Future<bool> reminderDue() async =>
      status.reminderEnabled && status.reminderDue;
  int loadStatusCalls = 0;
  int exportCalls = 0;
  int selectCalls = 0;
  int previewRecoveryCalls = 0;
  int confirmCalls = 0;

  final List<bool> reminderUpdates = [];
  final List<BackupScope> exportedScopes = [];
  final List<(BackupPreview, bool)> confirmedRestores = [];
  final List<BackupPreview> discardedPreviews = [];

  Object? loadError;
  Object? reminderError;
  Future<BackupExportReceipt?> Function(
    BackupScope scope,
    BackupProgressCallback? onProgress,
    bool Function()? active,
  )?
  onExport;
  Future<BackupPreview?> Function(
    BackupProgressCallback? onProgress,
    bool Function()? active,
  )?
  onSelect;
  Future<BackupPreview> Function(
    BackupRecoveryPoint point,
    BackupProgressCallback? onProgress,
  )?
  onPreviewRecovery;
  Future<BackupRestoreReceipt> Function(
    BackupPreview preview,
    bool allowReplace,
    BackupProgressCallback? onProgress,
  )?
  onConfirm;

  @override
  Future<BackupStatus> loadStatus() async {
    loadStatusCalls++;
    if (loadError case final error?) throw error;
    return status;
  }

  @override
  Future<BackupStatus> setReminderEnabled(bool enabled) async {
    if (reminderError case final error?) throw error;
    reminderUpdates.add(enabled);
    status = status.copyWith(reminderEnabled: enabled);
    return status;
  }

  @override
  Future<BackupExportReceipt?> exportBackup({
    BackupScope scope = const BackupScope(),
    BackupProgressCallback? onProgress,
    bool Function()? active,
  }) async {
    exportCalls++;
    exportedScopes.add(scope);
    if (active != null && !active()) return null;
    if (onExport != null) return onExport!(scope, onProgress, active);
    onProgress?.call(const BackupProgress(BackupStage.preparingExport));
    onProgress?.call(const BackupProgress(BackupStage.verifyingExport));
    final now = DateTime(2026, 12, 29, 10, 15);
    status = status.copyWith(lastBackupAt: now, reminderDue: false);
    return BackupExportReceipt(
      backupId: 'bk_001',
      suggestedName: '/Users/alice/private/towork_backup_20261229.zip',
      createdAt: now,
      counts: const BackupCounts(todos: 8, categories: 2, attachments: 1),
      scope: scope,
    );
  }

  @override
  Future<BackupPreview?> selectAndValidateBackup({
    BackupProgressCallback? onProgress,
    bool Function()? active,
  }) async {
    selectCalls++;
    if (active != null && !active()) return null;
    if (onSelect != null) return onSelect!(onProgress, active);
    onProgress?.call(const BackupProgress(BackupStage.selected));
    onProgress?.call(const BackupProgress(BackupStage.validating));
    return _samplePreview(targetIsEmpty: true);
  }

  @override
  Future<BackupPreview> previewRecoveryPoint(
    BackupRecoveryPoint point, {
    BackupProgressCallback? onProgress,
  }) async {
    previewRecoveryCalls++;
    if (onPreviewRecovery != null) {
      return onPreviewRecovery!(point, onProgress);
    }
    onProgress?.call(const BackupProgress(BackupStage.validating));
    return BackupPreview(
      backupId: point.id,
      displayName: '/var/mobile/private/recovery_20261228.zip',
      createdAt: point.createdAt,
      appVersion: point.appVersion ?? '1.3.2+28',
      schemaVersion: point.schemaVersion ?? 13,
      sourceIdentity: point.identity,
      targetIdentity: const BackupIdentity(
        userId: 'local_target_99',
        nickname: '当前设备',
      ),
      counts: point.counts,
      targetCounts: const BackupCounts(todos: 5, categories: 1),
      targetIsEmpty: false,
      scope: point.scope,
      source: BackupSourceKind.recoveryPoint,
    );
  }

  @override
  Future<BackupRestoreReceipt> confirmRestore(
    BackupPreview preview, {
    required bool allowReplace,
    BackupProgressCallback? onProgress,
  }) async {
    confirmCalls++;
    confirmedRestores.add((preview, allowReplace));
    if (preview.replacesExistingWorkspace && !allowReplace) {
      throw const WorkspaceBackupException(WorkspaceBackupErrorCode.changed);
    }
    if (onConfirm != null) {
      return onConfirm!(preview, allowReplace, onProgress);
    }
    onProgress?.call(const BackupProgress(BackupStage.staging));
    onProgress?.call(const BackupProgress(BackupStage.committing));
    final savedRecovery = preview.replacesExistingWorkspace
        ? BackupRecoveryPoint(
            id: 'rp_auto_after_replace',
            createdAt: DateTime(2026, 12, 29, 11, 0),
            identity: preview.targetIdentity,
            counts: preview.targetCounts,
          )
        : null;
    if (savedRecovery != null) {
      status = status.copyWith(latestRecoveryPoint: savedRecovery);
    }
    return BackupRestoreReceipt(
      backupId: preview.backupId,
      restoredAt: DateTime(2026, 12, 29, 11, 1),
      restoredIdentity: preview.sourceIdentity,
      counts: preview.counts,
      createdRecoveryPoint: savedRecovery,
    );
  }

  @override
  Future<void> discardPreview(BackupPreview preview) async {
    discardedPreviews.add(preview);
  }
}

BackupPreview _samplePreview({
  required bool targetIsEmpty,
  BackupScope scope = const BackupScope(),
  String sourceUserId = 'local_source_01',
  String targetUserId = 'local_target_02',
  String sourceNickname = '旧手机工作区',
  bool settingsOnly = false,
}) => BackupPreview(
  backupId: 'bk_sample_2026',
  displayName: '/Users/alice/Documents/secret_folder/towork_full_20251130.zip',
  createdAt: DateTime(2025, 11, 30, 19, 45),
  appVersion: '1.3.2+28',
  schemaVersion: 13,
  sourceIdentity: BackupIdentity(
    userId: sourceUserId,
    nickname: sourceNickname,
  ),
  targetIdentity: BackupIdentity(userId: targetUserId, nickname: '新设备工作区'),
  counts: const BackupCounts(
    todos: 128,
    categories: 12,
    series: 6,
    tables: 3,
    tableRows: 450,
    reports: 9,
    chatSessions: 34,
    memories: 18,
    attachments: 7,
  ),
  targetCounts: targetIsEmpty || settingsOnly
      ? const BackupCounts()
      : const BackupCounts(todos: 15, categories: 3, memories: 4),
  targetIsEmpty: targetIsEmpty,
  scope: scope,
);

Future<AppLocalizations> _pumpSettings(
  WidgetTester tester, {
  required WorkspaceBackupActions? backupActions,
  WorkspaceExportWriter? jsonWriter,
  Locale locale = const Locale('zh'),
  Size size = const Size(360, 760),
  double textScale = 1.0,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  addTearDown(tester.view.reset);
  addTearDown(AppToast.dismiss);

  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: [
        workspaceBackupActionsProvider.overrideWithValue(backupActions),
        if (jsonWriter != null)
          workspaceExportWriterProvider.overrideWithValue(jsonWriter),
        appVersionProvider.overrideWithValue('1.3.2+28'),
      ],
      child: MaterialApp(
        theme: AppTheme.light,
        locale: locale,
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: appLocalizationDelegates,
        home: const SettingsPage(),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return tester.element(find.byType(SettingsPage)).strings;
}

Future<void> _tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'backup entry shows only for live workspace, preserves JSON export, and avoids DB reads on build',
    (tester) async {
      final demoStrings = await _pumpSettings(tester, backupActions: null);
      await tester.enterText(find.byType(TextField), '导出');
      await tester.pumpAndSettle();
      expect(find.byKey(workspaceBackupEntryKey), findsNothing);
      expect(find.text(demoStrings.exportData), findsOneWidget);

      final fake = _FakeWorkspaceBackupActions();
      final liveStrings = await _pumpSettings(
        tester,
        backupActions: fake,
        jsonWriter: (_, _) => throw StateError('plain json path kept'),
      );
      // Building SettingsPage must not proactively call loadStatus().
      expect(fake.loadStatusCalls, 0);

      // Search finds both Backup & Restore and plain JSON export or specific aliases.
      await tester.enterText(find.byType(TextField), '恢复点');
      await tester.pumpAndSettle();
      expect(find.byKey(workspaceBackupEntryKey), findsOneWidget);
      expect(find.text(liveStrings.workspaceBackupTitle), findsOneWidget);

      await tester.enterText(
        find.byType(TextField),
        liveStrings.workspaceDataFiles,
      );
      await tester.pumpAndSettle();
      expect(find.byKey(workspaceBackupEntryKey), findsOneWidget);
      expect(find.text(liveStrings.workspaceDataExport), findsOneWidget);
      expect(fake.loadStatusCalls, 0);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'recovers from initial status load error, manages reminder, export scope, cancel zero-write, and retry',
    (tester) async {
      final fake = _FakeWorkspaceBackupActions(
        initialStatus: const BackupStatus(
          reminderEnabled: true,
          reminderDue: true,
        ),
      )..loadError = StateError('temporary db lock');

      final s = await _pumpSettings(tester, backupActions: fake);
      await tester.enterText(find.byType(TextField), s.workspaceBackupTitle);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(workspaceBackupEntryKey));
      await tester.pumpAndSettle();

      expect(fake.loadStatusCalls, 1);
      expect(find.text(s.workspaceBackupLoadFailed), findsOneWidget);
      fake.loadError = null;
      await _tapVisible(
        tester,
        find.byKey(const ValueKey('workspace-backup-status-retry')),
      );
      expect(fake.loadStatusCalls, 2);

      expect(
        find.byKey(const ValueKey('workspace-backup-reminder-banner')),
        findsOneWidget,
      );
      expect(find.text(s.workspaceBackupNever), findsOneWidget);
      expect(find.text(s.workspaceBackupExclusionNotice), findsOneWidget);
      expect(find.text(s.workspaceBackupSystemBoundaryNotice), findsOneWidget);

      // Turning off local periodic reminder persists and hides the due banner.
      await _tapVisible(
        tester,
        find.byKey(const ValueKey('workspace-backup-reminder-switch')),
      );
      expect(fake.reminderUpdates, [false]);
      expect(
        find.byKey(const ValueKey('workspace-backup-reminder-banner')),
        findsNothing,
      );

      // Uncheck conversations and memories, then cancel destination picker: zero write.
      await _tapVisible(
        tester,
        find.byKey(const ValueKey('workspace-backup-include-chats')),
      );
      await _tapVisible(
        tester,
        find.byKey(const ValueKey('workspace-backup-include-memories')),
      );
      fake.onExport = (_, _, _) async => null;
      await _tapVisible(
        tester,
        find.byKey(const ValueKey('workspace-backup-export-btn')),
      );
      expect(fake.exportedScopes, [
        const BackupScope(includeChats: false, includeMemories: false),
      ]);
      expect(find.text(s.workspaceBackupSaved), findsNothing);
      expect(find.text(s.workspaceBackupNever), findsOneWidget);

      // Failure hides raw filesystem errors, preserves scope, and succeeds on retry.
      fake.onExport = (_, _, _) async =>
          throw Exception('/Users/alice/private/secret_disk_full');
      await _tapVisible(
        tester,
        find.byKey(const ValueKey('workspace-backup-export-btn')),
      );
      expect(find.text(s.workspaceBackupErrUnknown), findsOneWidget);
      expect(find.textContaining('/Users/alice'), findsNothing);

      final exportCompleter = Completer<BackupExportReceipt?>();
      fake.onExport = (scope, onProgress, _) {
        onProgress?.call(const BackupProgress(BackupStage.verifyingExport));
        return exportCompleter.future;
      };
      final retryFinder = find.byKey(
        const ValueKey('workspace-backup-retry-btn'),
      );
      await tester.ensureVisible(retryFinder);
      await tester.pumpAndSettle();
      await tester.tap(retryFinder);
      await tester.pump();
      expect(find.text(s.workspaceBackupStageVerifyingExport), findsOneWidget);
      expect(
        fake.exportedScopes.last,
        const BackupScope(includeChats: false, includeMemories: false),
      );

      final backupTime = DateTime.now();
      fake.status = fake.status.copyWith(lastBackupAt: backupTime);
      exportCompleter.complete(
        BackupExportReceipt(
          backupId: 'bk_02',
          suggestedName: '/Users/alice/Desktop/my_clean_backup.zip',
          createdAt: backupTime,
          counts: const BackupCounts(todos: 3),
          picked: false,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(s.exported('my_clean_backup.zip')), findsOneWidget);
      expect(find.textContaining('/Users/alice'), findsNothing);
      expect(find.text(s.workspaceBackupNever), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'empty workspace import sanitizes paths, cancels with zero writes, and passes identical preview on confirm',
    (tester) async {
      final firstPreview = _samplePreview(
        targetIsEmpty: true,
        scope: const BackupScope(includeChats: true, includeMemories: false),
      );
      final fake = _FakeWorkspaceBackupActions()
        ..onSelect = (_, _) async => firstPreview;
      final s = await _pumpSettings(tester, backupActions: fake);
      await tester.enterText(find.byType(TextField), s.workspaceBackupTitle);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(workspaceBackupEntryKey));
      await tester.pumpAndSettle();

      await _tapVisible(
        tester,
        find.byKey(const ValueKey('workspace-backup-select-btn')),
      );

      // Raw directory prefix is stripped; identity, version, counts, and empty notice render.
      expect(find.textContaining('towork_full_20251130.zip'), findsOneWidget);
      expect(find.textContaining('/Users/alice'), findsNothing);
      expect(find.textContaining('secret_folder'), findsNothing);
      expect(find.textContaining('旧手机工作区'), findsOneWidget);
      expect(find.textContaining('local_source_01'), findsOneWidget);
      expect(find.textContaining('新设备工作区'), findsOneWidget);
      expect(find.textContaining('local_target_02'), findsOneWidget);
      expect(
        find.text(s.workspaceBackupDifferentIdentityNotice),
        findsOneWidget,
      );
      expect(find.text(s.workspaceBackupScopeChatsOnly), findsOneWidget);
      expect(find.text(s.workspaceBackupCountTodos(128)), findsOneWidget);
      expect(find.text(s.workspaceBackupCountRows(450)), findsOneWidget);
      expect(find.text(s.workspaceBackupCountAttachments(7)), findsOneWidget);
      expect(find.text(s.workspaceBackupEmptyTargetNotice), findsOneWidget);
      expect(find.text(s.workspaceBackupPostRestoreBoundary), findsOneWidget);
      expect(
        find.byKey(const ValueKey('workspace-backup-replace-ack')),
        findsNothing,
      );

      // Cancel before confirming discards preview and performs zero writes.
      await _tapVisible(
        tester,
        find.byKey(const ValueKey('workspace-backup-preview-cancel')),
      );
      expect(fake.confirmCalls, 0);
      expect(fake.discardedPreviews, hasLength(1));
      expect(identical(fake.discardedPreviews.single, firstPreview), isTrue);

      // Re-select and confirm: exact same preview reference is passed with allowReplace: false.
      final secondPreview = _samplePreview(targetIsEmpty: true);
      fake.onSelect = (_, _) async => secondPreview;
      await _tapVisible(
        tester,
        find.byKey(const ValueKey('workspace-backup-select-btn')),
      );
      await _tapVisible(
        tester,
        find.byKey(const ValueKey('workspace-backup-preview-confirm')),
      );

      expect(fake.confirmCalls, 1);
      final (confirmedPreview, allowReplace) = fake.confirmedRestores.single;
      expect(identical(confirmedPreview, secondPreview), isTrue);
      expect(allowReplace, isFalse);
      expect(find.text(s.workspaceBackupCompletedHeading), findsOneWidget);
      expect(
        find.text(
          s.workspaceBackupCompletedSummary(secondPreview.counts.total),
        ),
        findsOneWidget,
      );
      await _tapVisible(
        tester,
        find.byKey(const ValueKey('workspace-backup-done-btn')),
      );
      expect(find.byType(WorkspaceBackupSheet), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('仅有设置也提示替换，不显示替换 0 项', (tester) async {
    final fake = _FakeWorkspaceBackupActions()
      ..onSelect = (_, _) async =>
          _samplePreview(targetIsEmpty: false, settingsOnly: true);
    final s = await _pumpSettings(tester, backupActions: fake);
    await tester.enterText(find.byType(TextField), s.workspaceBackupTitle);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(workspaceBackupEntryKey));
    await tester.pumpAndSettle();
    await _tapVisible(
      tester,
      find.byKey(const ValueKey('workspace-backup-select-btn')),
    );
    expect(find.text(s.workspaceBackupSettingsReplaceWarning), findsOneWidget);
    expect(find.text(s.workspaceBackupReplaceWarning(0)), findsNothing);
    final button = find.byKey(
      const ValueKey('workspace-backup-preview-confirm'),
    );
    expect(tester.widget<AppButton>(button).enabled, isFalse);
  });

  testWidgets(
    'non-empty workspace never auto-allows replace, offers no merge, and supports latest automatic recovery point',
    (tester) async {
      final recoveryPoint = BackupRecoveryPoint(
        id: 'rp_latest_01',
        createdAt: DateTime(2026, 12, 28, 21, 10),
        identity: const BackupIdentity(
          userId: 'local_prev_77',
          nickname: '替换前快照',
        ),
        counts: const BackupCounts(
          todos: 42,
          categories: 5,
          reports: 2,
          memories: 9,
          attachments: 3,
        ),
        appVersion: '1.3.2+28',
        schemaVersion: 13,
      );
      final replacePreview = _samplePreview(targetIsEmpty: false);
      final fake = _FakeWorkspaceBackupActions(
        initialStatus: BackupStatus(
          lastBackupAt: DateTime(2026, 12, 10, 9, 0),
          reminderEnabled: true,
          reminderDue: true,
          latestRecoveryPoint: recoveryPoint,
        ),
      )..onSelect = (_, _) async => replacePreview;

      final s = await _pumpSettings(tester, backupActions: fake);
      await tester.enterText(find.byType(TextField), s.workspaceBackupTitle);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(workspaceBackupEntryKey));
      await tester.pumpAndSettle();

      // Recovery point card is visible on overview without raw paths.
      expect(
        find.byKey(const ValueKey('workspace-backup-recovery-point-card')),
        findsOneWidget,
      );
      expect(find.textContaining('替换前快照'), findsOneWidget);
      expect(find.text(s.workspaceBackupCountTodos(42)), findsOneWidget);

      // Select backup targeting a non-empty workspace.
      await _tapVisible(
        tester,
        find.byKey(const ValueKey('workspace-backup-select-btn')),
      );
      expect(
        find.text(
          s.workspaceBackupReplaceWarning(replacePreview.targetCounts.total),
        ),
        findsOneWidget,
      );

      // Confirm button starts disabled until explicit replacement acknowledgement.
      final confirmFinder = find.byKey(
        const ValueKey('workspace-backup-preview-confirm'),
      );
      final ackFinder = find.byKey(
        const ValueKey('workspace-backup-replace-ack'),
      );
      expect(tester.widget<CheckboxListTile>(ackFinder).value, isFalse);
      expect(tester.widget<AppButton>(confirmFinder).enabled, isFalse);

      // Dismissing sheet via route pop cancels with zero writes.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(fake.confirmCalls, 0);
      expect(identical(fake.discardedPreviews.last, replacePreview), isTrue);

      // Reopen and restore from the latest automatic recovery point instead.
      await tester.tap(find.byKey(workspaceBackupEntryKey));
      await tester.pumpAndSettle();
      await _tapVisible(
        tester,
        find.byKey(const ValueKey('workspace-backup-recovery-point-btn')),
      );
      expect(fake.previewRecoveryCalls, 1);
      expect(
        find.textContaining(s.workspaceBackupSourceRecoveryPointLabel),
        findsOneWidget,
      );
      expect(find.textContaining('/var/mobile'), findsNothing);
      expect(tester.widget<AppButton>(confirmFinder).enabled, isFalse);

      await _tapVisible(tester, ackFinder);
      expect(tester.widget<AppButton>(confirmFinder).enabled, isTrue);
      await _tapVisible(tester, confirmFinder);

      expect(fake.confirmCalls, 1);
      expect(fake.confirmedRestores.single.$2, isTrue);
      expect(
        fake.confirmedRestores.single.$1.source,
        BackupSourceKind.recoveryPoint,
      );
      expect(
        find.text(s.workspaceBackupCompletedRecoverySaved),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'maps all 10 controlled error codes and handles busy retry vs changed revalidation',
    (tester) async {
      final fake = _FakeWorkspaceBackupActions();
      final s = await _pumpSettings(tester, backupActions: fake);
      await tester.enterText(find.byType(TextField), s.workspaceBackupTitle);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(workspaceBackupEntryKey));
      await tester.pumpAndSettle();

      final expectedMessages = <WorkspaceBackupErrorCode, String>{
        WorkspaceBackupErrorCode.unsupportedVersion:
            s.workspaceBackupErrUnsupportedVersion,
        WorkspaceBackupErrorCode.sizeLimit: s.workspaceBackupErrSizeLimit,
        WorkspaceBackupErrorCode.invalidPath: s.workspaceBackupErrInvalidPath,
        WorkspaceBackupErrorCode.checksum: s.workspaceBackupErrChecksum,
        WorkspaceBackupErrorCode.missingAttachment:
            s.workspaceBackupErrMissingAttachment,
        WorkspaceBackupErrorCode.invalidReference:
            s.workspaceBackupErrInvalidReference,
        WorkspaceBackupErrorCode.invalidFormat:
            s.workspaceBackupErrInvalidFormat,
        WorkspaceBackupErrorCode.busy: s.workspaceBackupErrBusy,
        WorkspaceBackupErrorCode.storage: s.workspaceBackupErrStorage,
        WorkspaceBackupErrorCode.changed: s.workspaceBackupErrChanged,
      };

      for (final entry in expectedMessages.entries) {
        expect(WorkspaceBackupErrorCode.tryParse(entry.key.code), entry.key);
        fake.onSelect = (_, _) async =>
            throw WorkspaceBackupException(entry.key, entry: '/secret/entry');
        await _tapVisible(
          tester,
          find.byKey(const ValueKey('workspace-backup-select-btn')),
        );
        expect(find.text(entry.value), findsOneWidget);
        expect(find.textContaining('/secret/entry'), findsNothing);
      }

      // Now pass validation, fail confirmRestore first with `busy` (direct retry),
      // then with `changed` (forces revalidation to obtain a fresh preview).
      final stalePreview = _samplePreview(targetIsEmpty: true);
      final freshPreview = _samplePreview(targetIsEmpty: true);
      fake.onSelect = (_, _) async => stalePreview;
      await _tapVisible(
        tester,
        find.byKey(const ValueKey('workspace-backup-retry-btn')),
      );
      expect(find.text(s.workspaceBackupPreviewHeading), findsOneWidget);

      fake.onConfirm = (_, _, _) async =>
          throw const WorkspaceBackupException(WorkspaceBackupErrorCode.busy);
      await _tapVisible(
        tester,
        find.byKey(const ValueKey('workspace-backup-preview-confirm')),
      );
      expect(find.text(s.workspaceBackupErrBusy), findsOneWidget);
      expect(
        find.byKey(const ValueKey('workspace-backup-retry-btn')),
        findsOneWidget,
      );

      // Retry hits `changed`: direct retry hides and revalidate gets freshPreview.
      fake.onConfirm = (_, _, _) async => throw const WorkspaceBackupException(
        WorkspaceBackupErrorCode.changed,
      );
      await _tapVisible(
        tester,
        find.byKey(const ValueKey('workspace-backup-retry-btn')),
      );
      expect(find.text(s.workspaceBackupErrChanged), findsOneWidget);
      expect(
        tester
            .widget<AppButton>(
              find.byKey(const ValueKey('workspace-backup-preview-confirm')),
            )
            .enabled,
        isFalse,
      );
      expect(
        find.byKey(const ValueKey('workspace-backup-retry-btn')),
        findsNothing,
      );

      fake.onSelect = (_, _) async => freshPreview;
      fake.onConfirm = null;
      await _tapVisible(
        tester,
        find.byKey(const ValueKey('workspace-backup-revalidate-btn')),
      );
      expect(identical(fake.discardedPreviews.last, stalePreview), isTrue);

      await _tapVisible(
        tester,
        find.byKey(const ValueKey('workspace-backup-preview-confirm')),
      );
      expect(identical(fake.confirmedRestores.last.$1, freshPreview), isTrue);
      expect(find.text(s.workspaceBackupCompletedHeading), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'supports zh/en/ja narrow 320px at 2x text scale, keyboard Enter/Escape, and screen reader semantics',
    (tester) async {
      for (final locale in const [Locale('zh'), Locale('en'), Locale('ja')]) {
        final preview = _samplePreview(
          targetIsEmpty: false,
          sourceUserId: 'local_0123456789abcdef0123456789abcdef',
          sourceNickname: 'VeryLongWorkspaceOwnerNickname_2026',
        );
        final fake = _FakeWorkspaceBackupActions(
          initialStatus: BackupStatus(
            lastBackupAt: DateTime(2025, 11, 2, 8, 5),
            reminderEnabled: true,
            reminderDue: true,
          ),
        )..onSelect = (_, _) async => preview;

        final s = await _pumpSettings(
          tester,
          backupActions: fake,
          locale: locale,
          size: const Size(320, 568),
          textScale: 2.0,
        );

        await tester.enterText(find.byType(TextField), s.workspaceBackupTitle);
        await tester.pumpAndSettle();
        expect(
          tester.getSize(find.byKey(workspaceBackupEntryKey)).height,
          greaterThanOrEqualTo(44),
        );
        await tester.tap(find.byKey(workspaceBackupEntryKey));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // Screen reader switch node carries merged toggled semantics.
        final switchFinder = find.byKey(
          const ValueKey('workspace-backup-reminder-switch'),
        );
        await tester.ensureVisible(switchFinder);
        await tester.pumpAndSettle();
        expect(
          tester.getSemantics(switchFinder),
          matchesSemantics(
            label: s.workspaceBackupReminderSwitch,
            hasToggledState: true,
            isToggled: true,
            hasEnabledState: true,
            isEnabled: true,
            hasTapAction: true,
          ),
        );

        // Activate "Choose backup file" button via keyboard focus + Enter.
        final selectBtn = find.byKey(
          const ValueKey('workspace-backup-select-btn'),
        );
        await tester.ensureVisible(selectBtn);
        await tester.pumpAndSettle();
        expect(tester.getSize(selectBtn).height, greaterThanOrEqualTo(44));
        final selectLabel = find
            .descendant(of: selectBtn, matching: find.byType(Text))
            .first;
        Focus.of(tester.element(selectLabel)).requestFocus();
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();

        expect(find.text(s.workspaceBackupPreviewHeading), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Escape key dismisses the preview sheet with zero writes.
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(fake.confirmCalls, 0);
        expect(identical(fake.discardedPreviews.single, preview), isTrue);
        expect(tester.takeException(), isNull);
      }
    },
  );
}
