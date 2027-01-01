import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Live workspace backup and restore actions.
///
/// Returns `null` when no live local workspace is active (such as demo mode).
/// Previews and widget tests inject a pure double by overriding this provider.
final workspaceBackupActionsProvider = Provider<WorkspaceBackupActions?>(
  (ref) => null,
);

/// The settings row only reads the reminder preference. Reading the full
/// recovery archive is reserved for the backup sheet.
final backupReminderDueProvider = FutureProvider.autoDispose<bool>((ref) async {
  final actions = ref.watch(workspaceBackupActionsProvider);
  return actions == null ? false : actions.reminderDue();
});

typedef BackupProgressCallback = void Function(BackupProgress progress);

/// Optional private content included alongside core tasks, categories,
/// recurring series, tables, reports, receipts, and referenced attachments.
class BackupScope {
  const BackupScope({
    this.includeChats = true,
    this.includeMemories = true,
    this.includeCaptures = false,
  });

  final bool includeChats;
  final bool includeMemories;
  final bool includeCaptures;

  BackupScope copyWith({
    bool? includeChats,
    bool? includeMemories,
    bool? includeCaptures,
  }) => BackupScope(
    includeCaptures: includeCaptures ?? this.includeCaptures,
    includeChats: includeChats ?? this.includeChats,
    includeMemories: includeMemories ?? this.includeMemories,
  );

  @override
  bool operator ==(Object other) =>
      other is BackupScope &&
      other.includeChats == includeChats &&
      other.includeCaptures == includeCaptures &&
      other.includeMemories == includeMemories;

  @override
  int get hashCode =>
      Object.hash(includeChats, includeMemories, includeCaptures);
}

/// Sanitized workspace identity shown during preview and recovery confirmation.
class BackupIdentity {
  const BackupIdentity({required this.userId, this.nickname});

  final String userId;
  final String? nickname;

  @override
  bool operator ==(Object other) =>
      other is BackupIdentity &&
      other.userId == userId &&
      other.nickname == nickname;

  @override
  int get hashCode => Object.hash(userId, nickname);
}

/// Per-category entity counts recorded in a backup manifest or active store.
class BackupCounts {
  const BackupCounts({
    this.todos = 0,
    this.categories = 0,
    this.series = 0,
    this.tables = 0,
    this.tableRows = 0,
    this.reports = 0,
    this.chatSessions = 0,
    this.memories = 0,
    this.attachments = 0,
  });

  final int todos;
  final int categories;
  final int series;
  final int tables;
  final int tableRows;
  final int reports;
  final int chatSessions;
  final int memories;
  final int attachments;

  int get total =>
      todos +
      categories +
      series +
      tables +
      tableRows +
      reports +
      chatSessions +
      memories +
      attachments;

  @override
  bool operator ==(Object other) =>
      other is BackupCounts &&
      other.todos == todos &&
      other.categories == categories &&
      other.series == series &&
      other.tables == tables &&
      other.tableRows == tableRows &&
      other.reports == reports &&
      other.chatSessions == chatSessions &&
      other.memories == memories &&
      other.attachments == attachments;

  @override
  int get hashCode => Object.hash(
    todos,
    categories,
    series,
    tables,
    tableRows,
    reports,
    chatSessions,
    memories,
    attachments,
  );
}

enum BackupSourceKind { file, recoveryPoint }

/// Latest verified pre-replace automatic recovery point stored on this device.
class BackupRecoveryPoint {
  const BackupRecoveryPoint({
    required this.id,
    required this.createdAt,
    required this.identity,
    required this.counts,
    this.scope = const BackupScope(),
    this.appVersion,
    this.schemaVersion,
  });

  /// Opaque identifier managed by the runtime; never a raw filesystem path.
  final String id;
  final DateTime createdAt;
  final BackupIdentity identity;
  final BackupCounts counts;
  final BackupScope scope;
  final String? appVersion;
  final int? schemaVersion;
}

/// On-device backup status loaded when opening the Backup & Restore sheet.
class BackupStatus {
  const BackupStatus({
    this.lastBackupAt,
    this.reminderEnabled = true,
    this.reminderIntervalDays = 14,
    this.reminderDue = false,
    this.currentIdentity,
    this.latestRecoveryPoint,
    this.pointUnavailable = false,
  });

  final DateTime? lastBackupAt;
  final bool reminderEnabled;
  final int reminderIntervalDays;
  final bool reminderDue;
  final BackupIdentity? currentIdentity;
  final BackupRecoveryPoint? latestRecoveryPoint;
  final bool pointUnavailable;

  BackupStatus copyWith({
    DateTime? lastBackupAt,
    bool clearLastBackupAt = false,
    bool? reminderEnabled,
    int? reminderIntervalDays,
    bool? reminderDue,
    BackupIdentity? currentIdentity,
    BackupRecoveryPoint? latestRecoveryPoint,
    bool clearLatestRecoveryPoint = false,
  }) => BackupStatus(
    lastBackupAt: clearLastBackupAt
        ? null
        : (lastBackupAt ?? this.lastBackupAt),
    reminderEnabled: reminderEnabled ?? this.reminderEnabled,
    reminderIntervalDays: reminderIntervalDays ?? this.reminderIntervalDays,
    reminderDue: reminderDue ?? this.reminderDue,
    currentIdentity: currentIdentity ?? this.currentIdentity,
    pointUnavailable: pointUnavailable,
    latestRecoveryPoint: clearLatestRecoveryPoint
        ? null
        : (latestRecoveryPoint ?? this.latestRecoveryPoint),
  );
}

/// Validated restore candidate.
///
/// Intentionally non-const and free of `File` or host paths: callers must pass
/// the exact same preview instance back to [WorkspaceBackupActions.confirmRestore].
class BackupPreview {
  BackupPreview({
    required this.backupId,
    required this.displayName,
    required this.createdAt,
    required this.appVersion,
    required this.schemaVersion,
    required this.sourceIdentity,
    required this.targetIdentity,
    required this.counts,
    required this.targetIsEmpty,
    this.targetCounts = const BackupCounts(),
    this.scope = const BackupScope(),
    this.source = BackupSourceKind.file,
    this.formatVersion = 1,
    this.encrypted = false,
  });

  final String backupId;

  /// Sanitized file basename or logical label, never a raw directory path.
  final String displayName;
  final DateTime createdAt;
  final String appVersion;
  final int schemaVersion;
  final BackupIdentity sourceIdentity;
  final BackupIdentity targetIdentity;
  final BackupCounts counts;
  final BackupCounts targetCounts;
  final bool targetIsEmpty;
  final BackupScope scope;
  final BackupSourceKind source;
  final int formatVersion;
  final bool encrypted;

  bool get replacesExistingWorkspace => !targetIsEmpty;
}

class BackupExportReceipt {
  const BackupExportReceipt({
    required this.backupId,
    required this.suggestedName,
    required this.createdAt,
    required this.counts,
    this.scope = const BackupScope(),
    this.picked = true,
  });

  final String backupId;

  /// Suggested basename only; system save dialogs may rename the target file.
  final String suggestedName;
  final DateTime createdAt;
  final BackupCounts counts;
  final BackupScope scope;
  final bool picked;
}

class BackupRestoreReceipt {
  const BackupRestoreReceipt({
    required this.backupId,
    required this.restoredAt,
    required this.restoredIdentity,
    required this.counts,
    this.createdRecoveryPoint,
    this.deduplicated = false,
    this.requiresModelReconfiguration = true,
  });

  final String backupId;
  final DateTime restoredAt;
  final BackupIdentity restoredIdentity;
  final BackupCounts counts;
  final BackupRecoveryPoint? createdRecoveryPoint;
  final bool deduplicated;
  final bool requiresModelReconfiguration;
}

enum BackupStage {
  preparingExport,
  verifyingExport,
  savingExport,
  selected,
  validating,
  preview,
  userConfirmed,
  staging,
  committing,
  completed,
  failed,
}

class BackupProgress {
  const BackupProgress(this.stage, {this.completedSteps, this.totalSteps});

  final BackupStage stage;
  final int? completedSteps;
  final int? totalSteps;
}

/// Stable failure codes mapped to localized recovery instructions in the UI.
enum WorkspaceBackupErrorCode {
  unsupportedVersion('unsupported_version'),
  sizeLimit('size_limit'),
  invalidPath('invalid_path'),
  checksum('checksum'),
  missingAttachment('missing_attachment'),
  invalidReference('invalid_reference'),
  invalidFormat('invalid_format'),
  busy('busy'),
  storage('storage'),
  changed('changed');

  const WorkspaceBackupErrorCode(this.code);

  final String code;

  static WorkspaceBackupErrorCode? tryParse(String raw) {
    for (final value in values) {
      if (value.code == raw) return value;
    }
    return null;
  }
}

class WorkspaceBackupException implements Exception {
  const WorkspaceBackupException(this.code, {this.entry});

  final WorkspaceBackupErrorCode code;

  /// Optional sanitized archive entry or entity kind; never a host file path.
  final String? entry;

  @override
  String toString() => 'WorkspaceBackupException(${code.code})';
}

/// Presentation-facing contract for full workspace backup and restore.
///
/// Implementations own native file pickers, temporary files, SQLite locking,
/// pre-replace recovery points, atomic directory switching, and DB reopen.
abstract interface class WorkspaceBackupActions {
  Future<bool> reminderDue();

  /// Reads last backup timestamp, reminder switch, and latest recovery point.
  Future<BackupStatus> loadStatus();

  /// Updates the local-only periodic backup reminder switch.
  Future<BackupStatus> setReminderEnabled(bool enabled);

  /// Creates and verifies a workspace backup, then saves it via a picker.
  ///
  /// Returns `null` when the user cancels the destination picker or [active]
  /// becomes false before presentation.
  Future<BackupExportReceipt?> exportBackup({
    BackupScope scope = const BackupScope(),
    BackupProgressCallback? onProgress,
    bool Function()? active,
  });

  /// Lets the user pick a backup package and runs pre-import validation.
  ///
  /// Returns `null` when file selection is canceled.
  Future<BackupPreview?> selectAndValidateBackup({
    BackupProgressCallback? onProgress,
    bool Function()? active,
  });

  /// Validates [point] against the current workspace and builds a preview.
  Future<BackupPreview> previewRecoveryPoint(
    BackupRecoveryPoint point, {
    BackupProgressCallback? onProgress,
  });

  /// Executes staging and atomic workspace switch for the exact [preview]
  /// object previously returned by [selectAndValidateBackup] or
  /// [previewRecoveryPoint].
  ///
  /// When [BackupPreview.replacesExistingWorkspace] is true, [allowReplace]
  /// must be explicitly confirmed by the user (`true`) or the restore fails.
  Future<BackupRestoreReceipt> confirmRestore(
    BackupPreview preview, {
    required bool allowReplace,
    BackupProgressCallback? onProgress,
  });

  /// Releases any staged handle for an unconfirmed [preview] on cancel/close.
  Future<void> discardPreview(BackupPreview preview);
}
