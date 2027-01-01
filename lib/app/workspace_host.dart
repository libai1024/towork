import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/widgets/app_button.dart';
import '../l10n/strings.dart';
import '../theme/app_theme.dart';
import 'workspace_backup_contract.dart';

typedef CommitRestore = Future<BackupRestoreReceipt> Function();
typedef RestartWorkspace = Future<BackupRestoreReceipt> Function(CommitRestore);
final workspaceRestartProvider = Provider<RestartWorkspace?>((ref) => null);

/// Above ProviderScope so no repository, in-memory draft, credential cache or
/// old route can survive a workspace replacement. The quick panel never gets
/// a restart callback and keeps its read lease until the engine shuts down.
class WorkspaceHost extends StatefulWidget {
  const WorkspaceHost({super.key, required this.builder});
  final Widget Function(RestartWorkspace) builder;
  @override
  State<WorkspaceHost> createState() => _WorkspaceHostState();
}

class _WorkspaceHostState extends State<WorkspaceHost> {
  bool _paused = false;
  BackupRestoreReceipt? _receipt;
  WorkspaceBackupErrorCode? _failure;
  late Locale _locale;

  Future<BackupRestoreReceipt> _restart(CommitRestore commit) async {
    if (!mounted || _paused) {
      throw const WorkspaceBackupException(WorkspaceBackupErrorCode.busy);
    }
    _locale = Locale(strings.localeName);
    setState(() => _paused = true);
    // Provider disposal, including work queued in onDispose, must start before
    // the commit callback waits for the owning Drift connection to close.
    await WidgetsBinding.instance.endOfFrame;
    try {
      final receipt = await commit();
      if (mounted) setState(() => _receipt = receipt);
      return receipt;
    } catch (error) {
      if (mounted) {
        setState(
          () => _failure = error is WorkspaceBackupException
              ? error.code
              : WorkspaceBackupErrorCode.storage,
        );
      }
      rethrow;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_paused) return widget.builder(_restart);
    return MaterialApp(
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      locale: _locale,
      debugShowCheckedModeBanner: false,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: appLocalizationDelegates,
      home: Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Builder(
                builder: (context) {
                  final s = context.strings;
                  final receipt = _receipt;
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (receipt == null && _failure == null) ...[
                        const CircularProgressIndicator.adaptive(),
                        const SizedBox(height: 16),
                        Text(s.workspaceBackupStageCommitting),
                      ] else ...[
                        if (receipt != null) ...[
                          Text(
                            s.workspaceBackupCompletedHeading,
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            s.workspaceBackupCompletedSummary(
                              receipt.counts.total,
                            ),
                          ),
                          if (receipt.createdRecoveryPoint != null)
                            Text(s.workspaceBackupCompletedRecoverySaved),
                        ] else
                          Text(switch (_failure) {
                            WorkspaceBackupErrorCode.busy =>
                              s.workspaceBackupErrBusy,
                            WorkspaceBackupErrorCode.changed =>
                              s.workspaceBackupErrChanged,
                            _ => s.workspaceBackupErrStorage,
                          }),
                        const SizedBox(height: 20),
                        AppButton(
                          label: s.workspaceBackupDoneAction,
                          onPressed: () => setState(() {
                            _paused = false;
                            _receipt = null;
                            _failure = null;
                          }),
                        ),
                      ],
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}
