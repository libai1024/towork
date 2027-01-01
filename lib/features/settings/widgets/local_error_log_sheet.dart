import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:towork/l10n/strings.dart';

import '../../../app/local_error_log_provider.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/app_confirm_dialog.dart';
import '../../../core/widgets/app_sheet.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../domain/diagnostics/local_error_log.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_radii.dart';
import '../../../theme/app_spacing.dart';
import '../../../theme/app_text_styles.dart';
import 'settings_row.dart';

SettingsRow localErrorLogSettingsRow(BuildContext context) => SettingsRow(
  compact: true,
  icon: LucideIcons.fileWarning,
  title: context.strings.localErrorLog,
  showChevron: true,
  onTap: () => showLocalErrorLogSheet(context),
);

Future<void> showLocalErrorLogSheet(BuildContext context) =>
    AppSheet.show<void>(
      context,
      title: context.strings.localErrorLog,
      child: const LocalErrorLogSheet(),
    );

/// Inspects, clears, and manually exports sanitized on-device error logs.
///
/// Works directly against [localErrorLogStoreProvider] without opening SQLite
/// or making network requests.
class LocalErrorLogSheet extends ConsumerStatefulWidget {
  const LocalErrorLogSheet({super.key});

  @override
  ConsumerState<LocalErrorLogSheet> createState() => _LocalErrorLogSheetState();
}

class _LocalErrorLogSheetState extends ConsumerState<LocalErrorLogSheet> {
  LocalErrorLogSummary? _summary;
  bool _loading = true;
  bool _loadFailed = false;
  bool _exporting = false;
  bool _clearing = false;

  bool get _busy => _loading || _exporting || _clearing;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    setState(() {
      _loading = true;
      _loadFailed = false;
    });
    try {
      final summary = await ref.read(localErrorLogStoreProvider).loadSummary();
      if (!mounted) return;
      setState(() {
        _summary = summary;
        _loading = false;
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _loadFailed = true;
        _loading = false;
      });
    }
  }

  Future<void> _export() async {
    if (_busy) return;
    final exporter = ref.read(localErrorLogExportProvider);
    final route = ModalRoute.of(context);
    setState(() => _exporting = true);
    try {
      final receipt = await exporter(
        active: () => mounted && route?.isCurrent != false,
      );
      if (receipt == null || !mounted) return;
      AppToast.show(
        context,
        message: receipt.picked
            ? context.strings.exportFileSaved
            : context.strings.exported(receipt.name),
      );
    } on Object {
      if (mounted) {
        AppToast.show(context, message: context.strings.exportFailedTryAgain);
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _clear() async {
    if (_busy) return;
    final strings = context.strings;
    final confirmed = await showAppConfirmDialog(
      context,
      title: strings.localErrorLogClearTitle,
      message: strings.localErrorLogClearMessage,
      confirmLabel: strings.localErrorLogClear,
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    setState(() => _clearing = true);
    try {
      final store = ref.read(localErrorLogStoreProvider);
      await store.clear();
      final summary = await store.loadSummary();
      if (!mounted) return;
      setState(() => _summary = summary);
      AppToast.show(context, message: context.strings.localErrorLogCleared);
    } on Object {
      if (mounted) {
        AppToast.show(
          context,
          message: context.strings.localErrorLogClearFailed,
        );
      }
    } finally {
      if (mounted) setState(() => _clearing = false);
    }
  }

  String _formatKb(int bytes) {
    final kb = bytes / 1024;
    if (kb == 0) return '0';
    return kb < 10 ? kb.toStringAsFixed(1) : kb.toStringAsFixed(0);
  }

  String _formatTimestamp(DateTime utc) {
    final local = utc.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${local.year}-${two(local.month)}-${two(local.day)} '
        '${two(local.hour)}:${two(local.minute)}:${two(local.second)}';
  }

  String _entryLabel(AppLocalizations strings, ErrorLogEntrypoint entry) =>
      switch (entry) {
        ErrorLogEntrypoint.main => strings.localErrorLogEntryMain,
        ErrorLogEntrypoint.quickAssist => strings.localErrorLogEntryQuickAssist,
      };

  String _sourceLabel(AppLocalizations strings, ErrorLogSource source) =>
      switch (source) {
        ErrorLogSource.flutterFramework => strings.localErrorLogSourceFramework,
        ErrorLogSource.platformAsync => strings.localErrorLogSourceAsync,
        ErrorLogSource.startup => strings.localErrorLogSourceStartup,
      };

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final strings = context.strings;
    final summary = _summary;
    final records = summary?.records ?? const <ErrorLogRecord>[];
    final header = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          strings.localErrorLogScopeNotice,
          style: AppTextStyles.footnote.copyWith(color: c.labelSecondary),
        ),
        if (summary != null) ...[
          const SizedBox(height: AppSpacing.xs),
          Text(
            strings.localErrorLogSummary(
              summary.records.length,
              _formatKb(summary.totalBytes),
              _formatKb(summary.maxTotalBytes),
            ),
            style: AppTextStyles.caption.copyWith(color: c.labelTertiary),
          ),
        ],
        if (summary?.degraded == true) ...[
          const SizedBox(height: AppSpacing.xs),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(AppSpacing.xs),
            decoration: BoxDecoration(
              color: c.fill1,
              borderRadius: AppRadii.brMd,
            ),
            child: Text(
              strings.localErrorLogDegradedNotice,
              style: AppTextStyles.caption.copyWith(color: c.orange),
            ),
          ),
        ],
        const SizedBox(height: AppSpacing.sm),
        Wrap(
          spacing: AppSpacing.xs,
          runSpacing: AppSpacing.xs,
          children: [
            AppButton(
              key: const ValueKey('local-error-log-export'),
              label: strings.localErrorLogExport,
              icon: LucideIcons.download,
              loading: _exporting,
              enabled: !_busy && records.isNotEmpty,
              maxLabelLines: null,
              onPressed: _export,
            ),
            AppButton(
              key: const ValueKey('local-error-log-clear'),
              label: strings.localErrorLogClear,
              type: AppButtonType.destructive,
              loading: _clearing,
              enabled:
                  !_busy &&
                  (records.isNotEmpty || (summary?.totalBytes ?? 0) > 0),
              maxLabelLines: null,
              onPressed: _clear,
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        if (_loading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: AppSpacing.md),
            child: Center(child: CircularProgressIndicator.adaptive()),
          )
        else if (_loadFailed)
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                strings.localErrorLogLoadFailed,
                style: AppTextStyles.footnote.copyWith(color: c.red),
              ),
              const SizedBox(height: AppSpacing.xs),
              AppButton(
                label: strings.localErrorLogRetry,
                type: AppButtonType.ghost,
                onPressed: _reload,
              ),
            ],
          )
        else if (records.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
            child: Text(
              strings.localErrorLogEmpty,
              style: AppTextStyles.footnote.copyWith(color: c.labelTertiary),
            ),
          ),
      ],
    );
    return ListView.builder(
      shrinkWrap: true,
      key: const ValueKey('local-error-log-list'),
      primary: false,
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.xxs,
        AppSpacing.md,
        AppSpacing.md,
      ),
      itemCount: _loading || _loadFailed ? 1 : records.length + 1,
      itemBuilder: (context, index) {
        if (index == 0) return header;
        final record = records[records.length - index];
        return Padding(
          padding: EdgeInsets.only(top: index == 1 ? 0 : AppSpacing.xs),
          child: _ErrorRecordTile(
            record: record,
            entryLabel: _entryLabel(strings, record.entrypoint),
            sourceLabel: _sourceLabel(strings, record.source),
            timestampLabel: _formatTimestamp(record.recordedAt),
          ),
        );
      },
    );
  }
}

class _ErrorRecordTile extends StatelessWidget {
  const _ErrorRecordTile({
    required this.record,
    required this.entryLabel,
    required this.sourceLabel,
    required this.timestampLabel,
  });

  final ErrorLogRecord record;
  final String entryLabel;
  final String sourceLabel;
  final String timestampLabel;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final previewFrames = record.stackFrames.take(4).toList();
    return Container(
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
                record.errorType,
                style: AppTextStyles.footnote.copyWith(
                  color: c.labelPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                '$entryLabel  $sourceLabel',
                style: AppTextStyles.caption.copyWith(color: c.labelSecondary),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            '$timestampLabel  ${record.appVersion}',
            style: AppTextStyles.caption.copyWith(color: c.labelTertiary),
          ),
          if (previewFrames.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.xxs),
            Text(
              previewFrames.join('\n'),
              style: AppTextStyles.caption.copyWith(
                color: c.labelSecondary,
                fontFamily: 'monospace',
              ),
            ),
          ],
        ],
      ),
    );
  }
}
