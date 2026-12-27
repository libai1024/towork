import 'package:towork/l10n/strings.dart';

import '../../../app/business_ui_commands.dart';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/app_pressable.dart';
import '../../../core/widgets/app_sheet.dart';
import '../../../domain/data_tables/business_validation.dart';
import '../../../domain/models/models.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_radii.dart';
import '../../../theme/app_text_styles.dart';
import 'formatters.dart';
import 'table_field_form.dart';
import 'repository_command.dart';
import '../../../core/widgets/sheet_form_guard.dart';
import 'data_table_type_sheet.dart';

/// 从模板/空白新建表（07-data-tables.md §5.1）：预填表名 + 字段预览（可删可加）。
/// 返回新建的 DataTableDef（取消返回 null）。
Future<DataTableDef?> showNewTableSheet(
  BuildContext context, {
  DataTableTemplate? template,
  String? initialTypeId,
}) {
  return AppSheet.show<DataTableDef>(
    context,
    title: context.strings.newTable,
    guarded: true,
    compactForKeyboard: true,
    child: ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * .80,
      ),
      child: _NewTableSheet(template: template, initialTypeId: initialTypeId),
    ),
  );
}

class _NewTableSheet extends ConsumerStatefulWidget {
  const _NewTableSheet({this.template, this.initialTypeId});

  final DataTableTemplate? template;
  final String? initialTypeId;

  @override
  ConsumerState<_NewTableSheet> createState() => _NewTableSheetState();
}

class _NewTableSheetState extends ConsumerState<_NewTableSheet> {
  late final TextEditingController _nameController = TextEditingController(
    text: widget.template?.name ?? '',
  );
  late final List<DataColumnDef> _initialColumns = List.of(
    widget.template?.columns ??
        [
          DataColumnDef(
            name: strings.nameNewTableSheet,
            type: 'text',
            isRequired: true,
          ),
          DataColumnDef(name: strings.notes, type: 'text'),
        ],
  );
  late final _columns = List.of(_initialColumns);
  String? _nameError;
  final _nameFocus = FocusNode();
  bool _saving = false;
  late String? _typeId = widget.initialTypeId;

  @override
  void dispose() {
    _nameController.dispose();
    _nameFocus.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    if (_saving) return;
    final name = _nameController.text.trim();
    if (name.isEmpty || name.length > BusinessTableLimits.nameLength) {
      setState(
        () => _nameError = name.isEmpty
            ? context.strings.enterATableName
            : context.strings.tableInputTooLong(BusinessTableLimits.nameLength),
      );
      _nameFocus.requestFocus();
      return;
    }
    if (_columns.isEmpty) return;
    setState(() => _saving = true);
    await runDataCommand(context, () async {
      final table = await ref
          .read(businessUiCommandsProvider)
          .createTable(
            name: name,
            iconKey: widget.template?.iconKey ?? 'table',
            description: widget.template?.description ?? '',
            columns: _columns,
            seedRows: widget.template?.seedRows ?? const [],
            typeId: _typeId,
          );
      if (mounted) Navigator.of(context).pop(table);
    });
    if (mounted) setState(() => _saving = false);
  }

  Future<void> _addField() async {
    final column = await AppSheet.show<DataColumnDef>(
      context,
      title: context.strings.addFieldBuildfieldlist,
      guarded: true,
      compactForKeyboard: true,
      child: Builder(
        builder: (sheetContext) => TableFieldForm(
          columns: _columns,
          rowCount: 0,
          onSubmit: (field, _) async => Navigator.of(sheetContext).pop(field),
          onCancel: () => Navigator.of(sheetContext).pop(),
        ),
      ),
    );
    if (column == null || !mounted) return;
    setState(() => _columns.add(column));
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return SheetFormGuard(
      isSaving: () => _saving,
      hasChanges: () =>
          _nameController.text != (widget.template?.name ?? '') ||
          _typeId != widget.initialTypeId ||
          !listEquals(_initialColumns, _columns),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              children: [
                TextField(
                  controller: _nameController,
                  focusNode: _nameFocus,
                  autofocus: widget.template == null,
                  style: AppTextStyles.body.copyWith(color: c.labelPrimary),
                  cursorColor: c.brand,
                  onChanged: (_) {
                    if (_nameError != null) setState(() => _nameError = null);
                  },
                  decoration: InputDecoration(
                    hintText: context.strings.tableName,
                    errorText: _nameError,
                    errorMaxLines: 3,
                  ),
                ),
                const SizedBox(height: 12),
                DataTableTypeField(
                  value: _typeId,
                  onChanged: (value) => setState(() => _typeId = value),
                ),
                const SizedBox(height: 16),
                Text(
                  _columns.isEmpty
                      ? context.strings.addAtLeastOneField
                      : context.strings.fieldsBuild(_columns.length),
                  style: AppTextStyles.caption.copyWith(
                    color: c.labelTertiary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                Container(
                  decoration: BoxDecoration(
                    color: c.bgPrimary,
                    borderRadius: AppRadii.brLg,
                    border: Border.all(color: c.separator, width: 0.5),
                  ),
                  child: Column(
                    children: [
                      for (var i = 0; i < _columns.length; i++) ...[
                        if (i > 0)
                          Divider(
                            indent: 16,
                            height: 0.5,
                            thickness: 0.5,
                            color: c.separator,
                          ),
                        _FieldPreviewRow(
                          column: _columns[i],
                          onDelete: () => setState(() => _columns.removeAt(i)),
                        ),
                      ],
                      Divider(
                        indent: 16,
                        height: 0.5,
                        thickness: 0.5,
                        color: c.separator,
                      ),
                      AppPressable(
                        onTap: _addField,
                        borderRadius: AppRadii.brLg,
                        semanticLabel: context.strings.addFieldBuildfieldlist,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 10,
                          ),
                          child: Row(
                            children: [
                              Icon(LucideIcons.plus, size: 16, color: c.brand),
                              const SizedBox(width: 8),
                              Text(
                                context.strings.addFieldBuildfieldlist,
                                style: AppTextStyles.body.copyWith(
                                  color: c.brand,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: AppButton(
              label: context.strings.create,
              expand: true,
              loading: _saving,
              onPressed: _columns.isEmpty ? null : _create,
            ),
          ),
        ],
      ),
    );
  }
}

class _FieldPreviewRow extends StatelessWidget {
  const _FieldPreviewRow({required this.column, required this.onDelete});

  final DataColumnDef column;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: [
          Expanded(
            child: Text(
              column.name,
              style: AppTextStyles.body.copyWith(color: c.labelPrimary),
            ),
          ),
          if (column.isRequired)
            Text(
              context.strings.required,
              style: AppTextStyles.caption.copyWith(color: c.labelPrimary),
            ),
          const SizedBox(width: 8),
          Text(
            fieldTypeLabel(column.type),
            style: AppTextStyles.caption.copyWith(color: c.labelTertiary),
          ),
          const SizedBox(width: 8),
          AppPressable(
            onTap: onDelete,

            behavior: HitTestBehavior.translucent,
            semanticLabel: context.strings.deleteFieldBuild(column.name),
            child: Icon(LucideIcons.x, size: 16, color: c.labelQuaternary),
          ),
        ],
      ),
    );
  }
}
