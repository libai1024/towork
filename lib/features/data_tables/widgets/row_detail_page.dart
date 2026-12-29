import 'package:towork/l10n/strings.dart';

import '../../../app/business_ui_commands.dart';

import 'package:flutter/material.dart' hide DataRow;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../app/routes.dart';
import '../../../core/widgets/app_empty_state.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/clipboard_feedback.dart';
import '../../../core/widgets/app_pressable.dart';
import '../../../core/widgets/workspace_nav_bar.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../app/providers.dart';
import '../../../domain/models/models.dart';
import '../../../domain/text_limits.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_radii.dart';
import '../../../theme/app_text_styles.dart';
import 'badges.dart';
import 'field_editors.dart';
import 'formatters.dart';
import 'optional_boolean_field.dart';
import 'full_cell_text.dart';
import 'repository_command.dart';
import 'history_sheet.dart';
import 'local_image_import_page.dart';
import '../../../app/local_workspace_session.dart';

/// 行详情页（07-data-tables.md §3.3）：全宽字段列表，点按单字段弹编辑器。
class RowDetailPage extends ConsumerWidget {
  const RowDetailPage({super.key, required this.tableId, required this.rowId});

  final String tableId;
  final String rowId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = AppColors.of(context);
    final snapshot = ref.watch(dataTableProvider);
    final table = snapshot.tables
        .where((table) => table.id == tableId)
        .firstOrNull;
    final row = snapshot.rows
        .where((row) => row.tableId == tableId && row.id == rowId)
        .firstOrNull;

    if (table == null || table.archived || row == null) {
      return Scaffold(
        backgroundColor: c.bgGround,
        body: SafeArea(
          child: AppEmptyState(
            icon: LucideIcons.fileQuestion,
            title: context.strings.recordNoLongerExists,
            actionLabel: context.strings.backToTable,
            onAction: () => context.popOrGo(AppRoutes.dataTable(tableId)),
          ),
        ),
      );
    }

    final firstField = table.columns.isEmpty ? null : table.columns.first.name;
    final firstValue = row.values[firstField] ?? '';
    final title = firstValue.isEmpty
        ? context.strings.recordDetails
        : shortenLabel(firstValue, 96);

    return Scaffold(
      backgroundColor: c.bgGround,
      body: SafeArea(
        child: Column(
          children: [
            WorkspaceNavBar(
              title: title,
              onBack: () => context.popOrGo(AppRoutes.dataTable(tableId)),
              actions: [
                WorkspaceToolbarGroup(
                  children: [
                    WorkspaceToolbarAction(
                      icon: LucideIcons.history,
                      label: context.strings.changeHistory,
                      onTap: () =>
                          showRowHistorySheet(context, table: table, row: row),
                    ),
                  ],
                ),
              ],
            ),
            Expanded(
              child: CustomScrollView(
                slivers: [
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
                    sliver: DecoratedSliver(
                      decoration: BoxDecoration(
                        color: c.bgPrimary,
                        borderRadius: AppRadii.brLg,
                      ),
                      sliver: SliverList.separated(
                        itemCount: table.columns.length,
                        separatorBuilder: (_, _) => Divider(
                          indent: 16,
                          height: .5,
                          thickness: .5,
                          color: c.separator,
                        ),
                        itemBuilder: (context, i) => _FieldRow(
                          table: table,
                          row: row,
                          column: table.columns[i],
                        ),
                      ),
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                      child: Column(
                        children: [
                          if (ref.watch(localWorkspaceSessionProvider) != null)
                            RowImageSources(
                              rowId: row.id,
                              version: row.version,
                            ),
                          Wrap(
                            alignment: WrapAlignment.center,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 6,
                            runSpacing: 4,
                            children: [
                              Text(
                                context.strings.updated(
                                  relativeTime(row.updatedAt),
                                ),
                                style: AppTextStyles.caption.copyWith(
                                  color: c.labelTertiary,
                                ),
                                textAlign: TextAlign.center,
                              ),
                              if (row.source == DataChangeSource.ai)
                                const AiBadge(),
                            ],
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
    );
  }
}

class _FieldRow extends ConsumerWidget {
  const _FieldRow({
    required this.table,
    required this.row,
    required this.column,
  });

  final DataTableDef table;
  final DataRow row;
  final DataColumnDef column;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = AppColors.of(context);
    final raw = row.values[column.name] ?? '';
    final isBool = column.fieldType == DataFieldType.boolean;

    final label = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Text(
            column.name,
            style: AppTextStyles.footnote.copyWith(color: c.labelSecondary),
          ),
        ),
        if (column.isRequired)
          Text(
            ' *',
            style: AppTextStyles.footnote.copyWith(color: c.labelPrimary),
          ),
      ],
    );

    if (isBool) {
      void save(String value) {
        runDataCommand(context, () async {
          await ref
              .read(businessUiCommandsProvider)
              .updateCell(table, row, column.name, value);
          if (!context.mounted) return;
          HapticFeedback.lightImpact();
          AppToast.show(context, message: context.strings.saved);
        });
      }

      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: column.isRequired
            ? Row(
                children: [
                  Expanded(child: label),
                  Switch(
                    value: raw == 'true',
                    activeTrackColor: c.brand,
                    onChanged: (v) => save(boolRaw(v)),
                  ),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  label,
                  const SizedBox(height: 6),
                  OptionalBooleanField(value: raw, onChanged: save),
                ],
              ),
      );
    }

    final display = formatCellValue(column, raw);
    final longText =
        (column.fieldType == DataFieldType.text ||
            column.fieldType == DataFieldType.selection) &&
        (display.length > 48 || display.contains('\n'));
    final stacked =
        longText ||
        column.name.length > 8 ||
        display.length > 16 ||
        MediaQuery.textScalerOf(context).scale(16) >= 22;
    final style = AppTextStyles.body.copyWith(
      color: display.isEmpty ? c.labelTertiary : c.labelPrimary,
    );
    final value = Text(
      display.isEmpty ? context.strings.notSet : shortenLabel(display, 200),
      style: isNumericColumn(column) ? tabularStyle(style) : style,
      textAlign: stacked ? TextAlign.start : TextAlign.end,
      maxLines: longText ? 4 : null,
      overflow: longText ? TextOverflow.ellipsis : null,
    );
    final arrow = Icon(
      LucideIcons.chevronRight,
      size: 16,
      color: c.labelQuaternary,
    );
    final editor = AppPressable(
      onTap: () => _edit(context, ref),
      onLongPress: raw.isEmpty
          ? null
          : () => copyTextWithFeedback(context, raw),
      borderRadius: AppRadii.brLg,
      semanticLabel: context.strings.editCategorylist(column.name),
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 12, 16, longText ? 0 : 12),
        child: stacked
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(child: label),
                      const SizedBox(width: 8),
                      arrow,
                    ],
                  ),
                  const SizedBox(height: 6),
                  value,
                ],
              )
            : Row(
                children: [
                  Expanded(flex: 2, child: label),
                  const SizedBox(width: 8),
                  Expanded(flex: 3, child: value),
                  const SizedBox(width: 4),
                  arrow,
                ],
              ),
      ),
    );
    if (!longText) return editor;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        editor,
        AppButton(
          label: context.strings.viewFullCell,
          type: AppButtonType.ghost,
          icon: LucideIcons.expand,
          onPressed: () =>
              showFullCellText(context, label: column.name, value: raw),
        ),
      ],
    );
  }

  Future<void> _edit(BuildContext context, WidgetRef ref) async {
    final result = await showFieldEditor(
      context,
      column: column,
      current: row.values[column.name],
      onSave: (value) async {
        if (value == (row.values[column.name] ?? '')) return;
        await ref
            .read(businessUiCommandsProvider)
            .updateCell(table, row, column.name, value);
      },
    );
    if (result == null || !context.mounted) return;
    if (result == (row.values[column.name] ?? '')) return;
    HapticFeedback.lightImpact();
    AppToast.show(context, message: context.strings.saved);
  }
}
