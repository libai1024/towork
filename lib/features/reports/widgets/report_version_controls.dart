import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/report_generation.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/app_confirm_dialog.dart';
import '../../../core/widgets/app_sheet.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../domain/reports/report_documents.dart';
import '../../../domain/workspace/workspace_commands.dart';
import '../../../l10n/strings.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_text_styles.dart';
import '../report_production.dart';

class ReportVersionControls extends ConsumerStatefulWidget {
  const ReportVersionControls({
    super.key,
    required this.latest,
    required this.shown,
    required this.select,
  });
  final ReportDocument latest, shown;
  final ValueChanged<ReportDocument?> select;
  @override
  ConsumerState<ReportVersionControls> createState() => _VersionState();
}

class _VersionState extends ConsumerState<ReportVersionControls> {
  bool busy = false;
  String? retry;
  @override
  void didUpdateWidget(ReportVersionControls old) {
    super.didUpdateWidget(old);
    if (old.latest.updatedAt != widget.latest.updatedAt) retry = null;
  }

  Future<void> _run(bool revise) async {
    if (busy) return;
    final doc = widget.latest;
    final s = context.strings;
    setState(() => busy = true);
    try {
      final service = await ref.read(reportGenerationProvider.future);
      if (!mounted || service == null) return;
      if (revise) {
        if (!await showAppConfirmDialog(
              context,
              title: s.reportReviseQuestion,
              message: s.reportRevisionNotice,
              confirmLabel: s.reportRevise,
            ) ||
            !mounted) {
          return;
        }
        retry ??= newWorkspaceId('revision');
        await service.revise(doc, retry!);
        if (mounted) {
          retry = null;
          widget.select(null);
        }
      } else {
        final versions = await service.revisions(doc.id);
        if (!mounted) return;
        final selected = await AppSheet.show<ReportDocument>(
          context,
          title: s.reportVersionHistory,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final version in [doc, ...versions])
                  AppButton(
                    label:
                        '${s.reportRevisionNumber(version.revision)}  ${version.revision == doc.revision ? s.reportCurrentVersion : s.reportOldVersion}',
                    selected: version.revision == widget.shown.revision,
                    maxLabelLines: null,
                    type: AppButtonType.ghost,
                    onPressed: () => Navigator.pop(context, version),
                  ),
              ],
            ),
          ),
        );
        if (mounted && selected != null) {
          widget.select(
            selected.revision == widget.latest.revision ? null : selected,
          );
        }
      }
    } on Object catch (e) {
      if (mounted) {
        AppToast.show(
          context,
          message:
              e is WorkspaceFailure &&
                  e.code == WorkspaceFailureCode.versionConflict
              ? s.reportRevisionConflict
              : s.reportGenerationFailedTryAgain,
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final doc = widget.shown;
    final historical = !doc.isCurrent || doc.revision != widget.latest.revision;
    return Wrap(
      spacing: 10,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          historical
              ? '${s.reportOldVersion}  ${s.reportRevisionNumber(doc.revision)}'
              : periodStateLabel(doc),
          style: AppTextStyles.footnote.copyWith(
            color: AppColors.of(context).labelSecondary,
          ),
        ),
        if (widget.latest.revision > 1)
          AppButton(
            label: s.reportVersionHistory,
            enabled: !busy,
            type: AppButtonType.ghost,
            maxLabelLines: null,
            onPressed: () => _run(false),
          ),
        if (!doc.isDraft && !historical && doc.kind != ReportPeriodKind.custom)
          AppButton(
            label: s.reportRevise,
            enabled: !busy,
            type: AppButtonType.secondary,
            maxLabelLines: null,
            onPressed: () => _run(true),
          ),
      ],
    );
  }
}
