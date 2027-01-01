import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:towork/l10n/strings.dart';

import '../../app/business_ui_commands.dart';
import '../../app/routes.dart';
import '../../core/widgets/app_confirm_dialog.dart';
import '../../core/widgets/app_pressable.dart';
import '../../core/widgets/app_sheet.dart';
import '../../core/widgets/app_toast.dart';
import '../../domain/models/models.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_radii.dart';
import '../../theme/app_text_styles.dart';
import 'application/data_table_library.dart';
import 'data_table_export.dart';
import 'widgets/badges.dart';
import 'widgets/data_table_type_sheet.dart';
import 'widgets/field_editors.dart';
import 'widgets/formatters.dart';
import 'widgets/repository_command.dart';

class DataTableListTile extends ConsumerWidget {
  const DataTableListTile({super.key, required this.summary});

  final DataTableSummary summary;
  DataTableDef get table => summary.table;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = AppColors.of(context);
    final pending = summary.pendingCount;
    final lastUpdate = summary.updatedAt;
    final sub = context.strings.fieldsRows(
      table.columns.length,
      summary.rowCount,
      relativeTime(lastUpdate),
    );

    if (table.archived) {
      return AppPressable(
        key: ValueKey('restore-table-${table.id}'),
        semanticLabel: context.strings.restoreTableNamed(table.name),
        onTap: () async {
          final saved = await runDataCommand(
            context,
            () => ref.read(businessUiCommandsProvider).unarchiveTable(table),
          );
          if (!saved) return;
          if (context.mounted) {
            ref
                .read(dataTableLibraryFilterProvider.notifier)
                .selectType(allDataTableTypes);
            AppToast.show(context, message: context.strings.restored);
          }
        },
        child: ExcludeSemantics(
          child: Row(
            children: [
              Icon(LucideIcons.archive, size: 20, color: c.labelSecondary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  table.name,
                  style: AppTextStyles.body.copyWith(color: c.labelPrimary),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                context.strings.restore,
                style: AppTextStyles.controlTitle.copyWith(color: c.accentText),
              ),
            ],
          ),
        ),
      );
    }
    return AppPressable(
      onTap: () => context.push(AppRoutes.dataTable(table.id)),
      onLongPress: () => _showContextSheet(context, ref),
      borderRadius: AppRadii.brLg,
      semanticLabel: pending > 0
          ? context.strings.fieldsRowsAiChangesToReview(
              table.name,
              table.columns.length,
              summary.rowCount,
              pending,
            )
          : context.strings.fieldsRowsBuild(
              table.name,
              table.columns.length,
              summary.rowCount,
            ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 72),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: c.fill1,
                  borderRadius: AppRadii.brXl,
                ),
                child: Icon(
                  tableIcon(table.iconKey),
                  size: 20,
                  color: c.labelPrimary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      table.name,
                      style: AppTextStyles.body.copyWith(
                        color: c.labelPrimary,
                        fontWeight: FontWeight.w500,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      sub,
                      style: AppTextStyles.footnote.copyWith(
                        color: c.labelSecondary,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              if (pending > 0) ...[
                AiBadge(count: pending),
                const SizedBox(width: 6),
              ],
              Icon(
                LucideIcons.chevronRight,
                size: 16,
                color: c.labelQuaternary,
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showContextSheet(BuildContext context, WidgetRef ref) {
    final c = AppColors.of(context);
    AppSheet.show<void>(
      context,
      title: table.name,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _SheetAction(
            icon: LucideIcons.pencil,
            label: context.strings.rename,
            onTap: () async {
              Navigator.of(context).pop();
              await _rename(context, ref);
            },
          ),
          _SheetAction(
            icon: LucideIcons.folder,
            label: context.strings.changeType,
            onTap: () async {
              Navigator.of(context).pop();
              final selected = await showDataTableTypePicker(
                context,
                selectedId: table.typeId,
              );
              if (selected == null || !context.mounted) return;
              await runDataCommand(
                context,
                () => ref
                    .read(businessUiCommandsProvider)
                    .assignType(table, selected.id),
              );
            },
          ),
          _SheetAction(
            icon: LucideIcons.copy,
            label: context.strings.copyTableStructure,
            onTap: () {
              runDataCommand(context, () async {
                final copy = await ref
                    .read(businessUiCommandsProvider)
                    .createTable(
                      name: context.strings.copy(table.name),
                      iconKey: table.iconKey,
                      description: table.description,
                      columns: table.columns,
                      typeId: table.typeId,
                    );
                if (!context.mounted) return;
                Navigator.of(context).pop();
                AppToast.show(
                  context,
                  message: context.strings.createdCopy(copy.name),
                );
              });
            },
          ),
          _SheetAction(
            icon: LucideIcons.upload,
            label: context.strings.exportCsv,
            onTap: () {
              Navigator.of(context).pop();
              exportTableRecords(context, ref, table.id);
            },
          ),
          _SheetAction(
            icon: LucideIcons.archive,
            label: context.strings.archive,
            color: c.labelPrimary,
            onTap: () async {
              Navigator.of(context).pop();
              final confirmed = await showAppConfirmDialog(
                context,
                title: context.strings.archiveThisTable,
                message: context.strings.archivedTablesAreHiddenArchiveATable,
                confirmLabel: context.strings.archive,
                destructive: true,
              );
              if (!confirmed || !context.mounted) return;
              await runDataCommand(context, () async {
                await ref.read(businessUiCommandsProvider).archiveTable(table);
                if (!context.mounted) return;
                AppToast.show(
                  context,
                  message: context.strings.archivedShowcontextsheet(table.name),
                );
              });
            },
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }

  Future<void> _rename(BuildContext context, WidgetRef ref) async {
    final name = await showFieldEditor(
      context,
      column: DataColumnDef(name: context.strings.rename, type: 'text'),
      current: table.name,
      editingName: true,
      onSave: (value) async {
        if (value == table.name) return;
        await ref.read(businessUiCommandsProvider).renameTable(table, value);
      },
    );
    if (name != null && name != table.name && context.mounted) {
      AppToast.show(context, message: context.strings.renamedTo(name));
    }
  }
}

class _SheetAction extends StatelessWidget {
  const _SheetAction({
    required this.icon,
    required this.label,
    required this.onTap,
    this.color,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final fg = color ?? c.labelPrimary;
    return AppPressable(
      onTap: onTap,
      semanticLabel: label,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Icon(icon, size: 20, color: color ?? c.labelSecondary),
            const SizedBox(width: 12),
            Expanded(
              child: Text(label, style: AppTextStyles.body.copyWith(color: fg)),
            ),
          ],
        ),
      ),
    );
  }
}
