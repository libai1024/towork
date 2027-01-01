import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/local_workspace_session.dart';
import '../../../app/report_carry_commands.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/app_confirm_dialog.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../domain/reports/report_documents.dart';
import '../../../domain/workspace/workspace_commands.dart';
import '../../../l10n/strings.dart';
import '../../../theme/app_text_styles.dart';

class ReportCarryView extends ConsumerStatefulWidget {
  const ReportCarryView({super.key, required this.item, required this.endAt});
  final int endAt;
  final ReportCarry item;
  @override
  ConsumerState<ReportCarryView> createState() => _CarryState();
}

class _CarryState extends ConsumerState<ReportCarryView> {
  late ReportCarry? displayed = widget.item;
  bool busy = false, conflict = false;

  Future<void> _run({bool move = false, bool refresh = false}) async {
    final current = displayed;
    final session = ref.read(localWorkspaceSessionProvider);
    if (session == null || current == null || busy) return;
    final actions = ReportCarryCommands(session, widget.endAt);
    final s = context.strings;
    setState(() => busy = true);
    try {
      if (refresh) {
        displayed = await actions.refresh(current.id);
        conflict = false;
        return;
      }
      DateTime? date;
      if (move) {
        final now = DateTime.now();
        final tomorrow = DateTime(now.year, now.month, now.day + 1);
        date = await showDatePicker(
          context: context,
          initialDate: tomorrow,
          firstDate: tomorrow,
          lastDate: DateTime(now.year + 100, 12, 31),
          helpText: s.reportMoveDue,
        );
        if (date == null || !mounted) return;
      } else if (!await showAppConfirmDialog(
            context,
            title: s.reportDropQuestion,
            message: s.reportDropNotice(current.title),
            confirmLabel: s.reportDropTask,
            destructive: true,
          ) ||
          !mounted) {
        return;
      }
      final undo = await actions.apply(current, moveTo: date);
      if (!mounted) return;
      displayed = null;
      AppToast.show(
        context,
        message: s.reportCarriedUpdated,
        actionLabel: s.undo,
        duration: const Duration(seconds: 10),
        onAction: () async {
          try {
            await undo();
            final restored = await actions.refresh(current.id);
            if (mounted) setState(() => displayed = restored);
          } on Object {
            if (mounted) AppToast.show(context, message: s.reportCarryChanged);
          }
        },
      );
    } on Object catch (e) {
      if (e is WorkspaceFailure &&
          e.code == WorkspaceFailureCode.versionConflict) {
        conflict = true;
      } else if (mounted) {
        AppToast.show(context, message: s.reportCarryFailed);
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            displayed?.title ?? widget.item.title,
            style: AppTextStyles.body,
          ),
          if (displayed == null)
            Text(s.reportNotPending, style: AppTextStyles.caption)
          else if (conflict) ...[
            Text(s.reportCarryChanged),
            AppButton(
              label: s.reload,
              enabled: !busy,
              onPressed: () => _run(refresh: true),
              maxLabelLines: null,
            ),
          ] else
            Wrap(
              spacing: 8,
              children: [
                AppButton(
                  label: s.reportMoveDue,
                  enabled: !busy,
                  onPressed: () => _run(move: true),
                  maxLabelLines: null,
                  type: AppButtonType.secondary,
                ),
                AppButton(
                  label: s.reportDropTask,
                  enabled: !busy,
                  onPressed: () => _run(),
                  maxLabelLines: null,
                  type: AppButtonType.ghost,
                ),
              ],
            ),
        ],
      ),
    );
  }
}
