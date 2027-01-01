import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:towork/l10n/strings.dart';

import '../../../app/routines_provider.dart';
import '../../../core/todo/todo_detail_sheet.dart';
import '../../../core/todo/todo_editor_controls.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/app_chip.dart';
import '../../../core/widgets/app_inline_input.dart';
import '../../../core/widgets/app_sheet.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../core/workspace_actions.dart';
import '../../../domain/workspace/workspace_commands.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_text_styles.dart';
import 'routine_future_edit_sheet.dart';

void showRoutineUndoToast(
  BuildContext context,
  UiWorkspaceChange<WorkspaceReceipt> change,
  String message,
) {
  final report = AppToast.presenter(context);
  AppToast.show(
    context,
    message: message,
    actionLabel: context.strings.undo,
    duration: const Duration(seconds: 10),
    onAction: () async {
      try {
        await change.undo();
        report(strings.undone);
      } catch (error) {
        report(workspaceErrorMessage(error));
      }
    },
  );
}

Future<void> showRoutinePauseSheet(
  BuildContext context,
  WidgetRef ref,
  RoutineSeriesItem item,
) async {
  final commands = ref.read(routineCommandsProvider);
  if (commands == null) return;
  final s = context.strings;
  final chosen = await AppSheet.show<int?>(
    context,
    title: s.routinePauseSheetTitle,
    child: Builder(
      builder: (sheetCtx) {
        final c = AppColors.of(sheetCtx);
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                item.title,
                style: AppTextStyles.subhead.copyWith(color: c.labelPrimary),
              ),
              const SizedBox(height: 6),
              Text(
                s.routinePauseDisclosure,
                style: AppTextStyles.footnote.copyWith(color: c.labelSecondary),
              ),
              const SizedBox(height: 12),
              for (final count in [1, 2, 3]) ...[
                AppButton(
                  maxLabelLines: null,
                  label: s.routinePausePeriodsOption(count),
                  type: AppButtonType.secondary,
                  expand: true,
                  onPressed: () => Navigator.of(sheetCtx).pop(count),
                ),
                const SizedBox(height: 8),
              ],
              AppButton(
                maxLabelLines: null,
                label: s.routinePauseIndefiniteOption,
                type: AppButtonType.secondary,
                expand: true,
                onPressed: () => Navigator.of(sheetCtx).pop(-1),
              ),
            ],
          ),
        );
      },
    ),
  );
  if (chosen == null || !context.mounted) return;
  final untilIndex = chosen < 0 ? null : item.actionIndex + chosen;
  final change = await workspaceUi(
    context,
    () => commands.pause(
      item.seriesId,
      fromIndex: item.actionIndex,
      untilIndex: untilIndex,
    ),
  );
  if (change != null && context.mounted) {
    showRoutineUndoToast(context, change, context.strings.routinePausedToast);
  }
}

Future<void> showRoutinePolicySheet(
  BuildContext context,
  WidgetRef ref,
  RoutineSeriesItem item,
  List<String> existingGroups,
) => AppSheet.show<void>(
  context,
  title: context.strings.routinePolicyAction,
  child: _RoutinePolicySheet(item: item, existingGroups: existingGroups),
);

class _RoutinePolicySheet extends ConsumerStatefulWidget {
  const _RoutinePolicySheet({required this.item, required this.existingGroups});

  final RoutineSeriesItem item;
  final List<String> existingGroups;

  @override
  ConsumerState<_RoutinePolicySheet> createState() =>
      _RoutinePolicySheetState();
}

class _RoutinePolicySheetState extends ConsumerState<_RoutinePolicySheet> {
  late final TextEditingController _groupCtrl;
  late RoutineCatchUp _catchUp;
  late int _leadDays;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _groupCtrl = TextEditingController(text: widget.item.config.group ?? '');
    _catchUp = widget.item.config.catchUp;
    _leadDays = widget.item.config.leadDays;
  }

  @override
  void dispose() {
    _groupCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final commands = ref.read(routineCommandsProvider);
    if (_saving || commands == null) return;
    setState(() => _saving = true);
    final trimmed = _groupCtrl.text.trim();
    final group = trimmed.isEmpty ? null : trimmed;
    final change = await workspaceUi(
      context,
      () => commands.updatePolicy(
        widget.item.seriesId,
        group: group,
        catchUp: _catchUp,
        leadDays: _leadDays,
      ),
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (change != null) {
      showRoutineUndoToast(
        context,
        change,
        context.strings.routinePolicySavedToast,
      );
      AppSheet.finish<void>(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final s = context.strings;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            s.routineGroupLabel,
            style: AppTextStyles.footnote.copyWith(color: c.labelTertiary),
          ),
          const SizedBox(height: 6),
          TextField(
            key: const ValueKey('routine-group-input'),
            controller: _groupCtrl,
            enabled: !_saving,
            maxLength: 80,
            style: AppTextStyles.body.copyWith(color: c.labelPrimary),
            decoration: appInlineInput(
              hintText: s.routineGroupHint,
              hintStyle: AppTextStyles.body.copyWith(color: c.labelTertiary),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
              constraints: const BoxConstraints(minHeight: 44),
            ),
          ),
          if (widget.existingGroups.isNotEmpty) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                AppChip(
                  label: s.routineUngrouped,
                  selected: _groupCtrl.text.trim().isEmpty,
                  onTap: () => setState(_groupCtrl.clear),
                ),
                for (final g in widget.existingGroups)
                  AppChip(
                    label: g,
                    selected: _groupCtrl.text.trim() == g,
                    onTap: () => setState(() => _groupCtrl.text = g),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 14),
          Text(
            s.routineCatchUpLabel,
            style: AppTextStyles.footnote.copyWith(color: c.labelTertiary),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              AppChip(
                label: s.routineCatchUpAll,
                selected: _catchUp == RoutineCatchUp.all,
                onTap: () => setState(() => _catchUp = RoutineCatchUp.all),
              ),
              AppChip(
                label: s.routineCatchUpLatest,
                selected: _catchUp == RoutineCatchUp.latest,
                onTap: () => setState(() => _catchUp = RoutineCatchUp.latest),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                s.routineLeadDaysLabel,
                style: AppTextStyles.footnote.copyWith(color: c.labelTertiary),
              ),
              TodoEditorStepper(
                label: s.routineLeadDaysLabel,
                value: _leadDays,
                min: 0,
                max: 30,
                onChanged: (v) => setState(() => _leadDays = v),
              ),
            ],
          ),
          const SizedBox(height: 16),
          AppButton(
            key: const ValueKey('routine-policy-save'),
            label: s.complete,
            expand: true,
            loading: _saving,
            onPressed: _save,
          ),
        ],
      ),
    );
  }
}

Future<void> showRoutineEditMenu(
  BuildContext context,
  WidgetRef ref,
  RoutineSeriesItem item,
  List<String> existingGroups,
) async {
  final s = context.strings;
  final choice = await AppSheet.show<String>(
    context,
    title: s.edit,
    child: Builder(
      builder: (sheetCtx) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (item.actionTodoId != null) ...[
              AppButton(
                maxLabelLines: null,
                label: s.routineEditCurrentAction,
                type: AppButtonType.secondary,
                expand: true,
                onPressed: () => Navigator.of(sheetCtx).pop('current'),
              ),
              const SizedBox(height: 8),
            ],
            AppButton(
              maxLabelLines: null,
              label: s.routineEditFutureAction,
              type: AppButtonType.secondary,
              expand: true,
              onPressed: () => Navigator.of(sheetCtx).pop('future'),
            ),
            const SizedBox(height: 8),
            AppButton(
              maxLabelLines: null,
              label: s.routinePolicyAction,
              type: AppButtonType.secondary,
              expand: true,
              onPressed: () => Navigator.of(sheetCtx).pop('policy'),
            ),
          ],
        ),
      ),
    ),
  );
  if (choice == null || !context.mounted) return;
  if (choice == 'current' && item.actionTodoId != null) {
    await showTodoDetailSheet(context, item.actionTodoId!);
  } else if (choice == 'policy') {
    await showRoutinePolicySheet(context, ref, item, existingGroups);
  } else if (choice == 'future') {
    await AppSheet.show<void>(
      context,
      title: s.routineEditFutureAction,
      child: RoutineFutureEditSheet(item: item),
    );
  }
}
