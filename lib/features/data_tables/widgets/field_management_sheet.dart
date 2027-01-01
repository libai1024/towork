import 'package:towork/l10n/strings.dart';

import '../../../app/business_ui_commands.dart';

import 'package:flutter/material.dart' hide DataRow;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../app/providers.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/app_field_label.dart';
import '../../../core/widgets/app_pressable.dart';
import '../../../core/widgets/app_sheet.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../domain/models/models.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_radii.dart';
import '../../../theme/app_text_styles.dart';
import '../../../domain/workspace/workspace_commands.dart';
import 'table_field_form.dart';
import '../../../core/widgets/sheet_form_guard.dart';
import '../../../core/widgets/app_confirm_dialog.dart';
import 'repository_command.dart';

part 'field_management_row.dart';

/// 字段管理面板（07-data-tables.md 表设置入口）：列出字段 + 重命名 / 删除，
/// 底部展开「添加字段」表单。不提供修改已有字段类型 / 精度 / 必填的能力。
void showFieldManagementSheet(
  BuildContext context,
  WidgetRef ref,
  DataTableDef table,
) {
  AppSheet.show<void>(
    context,
    title: context.strings.manageFields,
    guarded: true,
    compactForKeyboard: true,
    child: ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * .75,
      ),
      child: _FieldManagementSheet(tableId: table.id),
    ),
  );
}

/// 类型中文名（text→文本、number→数字、money→金额、date→日期、
/// datetime→日期时间、enum→单选、bool→布尔）。
String fieldTypeName(DataColumnDef column) => switch (column.fieldType) {
  DataFieldType.text => strings.text,
  DataFieldType.number => strings.number,
  DataFieldType.money => strings.currency,
  DataFieldType.date => strings.date,
  DataFieldType.datetime => strings.dateAndTime,
  DataFieldType.selection => strings.singleSelect,
  DataFieldType.boolean => strings.boolean,
};

class _FieldManagementSheet extends ConsumerStatefulWidget {
  const _FieldManagementSheet({required this.tableId});

  final String tableId;

  @override
  ConsumerState<_FieldManagementSheet> createState() =>
      _FieldManagementSheetState();
}

class _FieldManagementSheetState extends ConsumerState<_FieldManagementSheet> {
  bool _adding = false;

  Future<bool> _renameField(DataColumnDef column, String name) async {
    if (name == column.name) return true;
    // 每次操作前取最新表；表可能已被删除或归档。
    final current = ref
        .read(dataTableProvider.notifier)
        .tableById(widget.tableId);
    if (current == null) return false;
    final commands = ref.read(businessUiCommandsProvider);
    return runDataCommand(
      context,
      () => commands.renameField(current, column.id ?? column.name, name),
    );
  }

  Future<void> _removeField(DataColumnDef column) async {
    final current = ref
        .read(dataTableProvider.notifier)
        .tableById(widget.tableId);
    if (current == null) return;
    final commands = ref.read(businessUiCommandsProvider);
    final fieldKey = column.id ?? column.name;
    final usage = commands.fieldUsageCount(current, fieldKey);
    // 一条命令 500 动作上限：字段本身 + N 行清值。
    if (usage + 1 > WorkspaceCommand.maxActions) {
      await showAppConfirmDialog(
        context,
        title: context.strings.deletionUnavailable,
        message: context.strings.tooManyRecordsUseThisFieldTo,
        confirmLabel: context.strings.gotIt,
      );
      return;
    }
    final confirmed = await showAppConfirmDialog(
      context,
      title: context.strings.deleteField(column.name),
      message: usage == 0
          ? context.strings.thisFieldHasNoValues
          : context.strings.alsoClearsThisFieldInRows(usage),
      confirmLabel: context.strings.deleteLabel,
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    await runDataCommand(context, () async {
      final fresh = ref
          .read(dataTableProvider.notifier)
          .tableById(widget.tableId);
      if (fresh == null) return;
      final change = await commands.removeField(fresh, fieldKey);
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      AppToast.show(
        context,
        message: context.strings.fieldDeleted,
        actionLabel: context.strings.undo,
        onAction: () => runDataCommand(context, change.undo),
      );
    });
  }

  Future<void> _addField(
    DataTableDef table,
    DataColumnDef field,
    String? backfill,
  ) async {
    final change = await ref
        .read(businessUiCommandsProvider)
        .addField(table, field, backfillValue: backfill);
    if (!mounted) return;
    HapticFeedback.mediumImpact();
    setState(() => _adding = false);
    AppToast.show(
      context,
      message: context.strings.fieldAdded,
      actionLabel: context.strings.undo,
      onAction: () => runDataCommand(context, change.undo),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final bundle = ref.watch(dataTableProvider);
    final table = ref
        .read(dataTableProvider.notifier)
        .tableById(widget.tableId);
    if (table == null) {
      return Center(
        child: Text(
          context.strings.tableUnavailable,
          style: AppTextStyles.body.copyWith(color: c.labelTertiary),
        ),
      );
    }
    if (!_adding) return _buildFieldList(c, table);
    return TableFieldForm(
      columns: table.columns,
      rowCount: bundle.rows.where((r) => r.tableId == table.id).length,
      onSubmit: (field, backfill) => _addField(table, field, backfill),
      onCancel: () => setState(() => _adding = false),
    );
  }

  Widget _buildFieldList(AppColors c, DataTableDef table) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            context.strings.fieldsBuildfieldlist(table.columns.length),
            style: AppTextStyles.caption.copyWith(color: c.labelTertiary),
          ),
        ),
        const SizedBox(height: 4),
        Flexible(
          child: table.columns.isEmpty
              ? Center(
                  heightFactor: 2,
                  child: Text(
                    context.strings.noFieldsYet,
                    style: AppTextStyles.body.copyWith(color: c.labelTertiary),
                  ),
                )
              : ListView.builder(
                  shrinkWrap: true,
                  padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                  itemCount: table.columns.length,
                  itemBuilder: (context, i) => _FieldRow(
                    column: table.columns[i],
                    onRename: () => _showRenameDialog(table.columns[i]),
                    onRemove: () => _removeField(table.columns[i]),
                  ),
                ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
          child: AppButton(
            label: context.strings.addFieldBuildfieldlist,
            icon: LucideIcons.plus,
            type: AppButtonType.secondary,
            expand: true,
            onPressed: () => setState(() => _adding = true),
          ),
        ),
      ],
    );
  }

  Future<void> _showRenameDialog(DataColumnDef column) async {
    final name = await showDialog<String>(
      context: context,
      barrierColor: AppColors.of(context).scrim,
      builder: (dialogContext) => Dialog(
        backgroundColor: AppColors.of(dialogContext).bgPrimary,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: AppRadii.brXl),
        child: _RenameFieldDialog(
          column: column,
          onSave: (name) => _renameField(column, name),
        ),
      ),
    );
    if (name != null && mounted) {
      AppToast.show(context, message: context.strings.renamedTo(name));
    }
  }
}
