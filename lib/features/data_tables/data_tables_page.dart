import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:towork/l10n/strings.dart';

import '../../app/providers.dart';
import '../../app/routes.dart';
import '../../core/widgets/app_empty_state.dart';
import '../../core/widgets/app_pressable.dart';
import '../../core/widgets/app_sheet.dart';
import '../../core/widgets/app_toast.dart';
import '../../core/widgets/glass_surface.dart';
import '../../core/widgets/workspace_bottom_bar.dart';
import '../../core/widgets/workspace_dock_layer.dart';
import '../../core/widgets/workspace_nav_bar.dart';
import '../../core/widgets/workspace_scope_rail.dart';
import '../../domain/models/models.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_radii.dart';
import '../../theme/app_text_styles.dart';
import 'application/data_table_library.dart';
import 'data_table_list_tile.dart';
import 'widgets/data_table_type_sheet.dart';
import 'widgets/formatters.dart';
import 'widgets/new_table_sheet.dart';

/// A compact type index beside a live table library; controls float over content.
class DataTablesPage extends ConsumerStatefulWidget {
  const DataTablesPage({super.key});

  @override
  ConsumerState<DataTablesPage> createState() => _DataTablesPageState();
}

class _DataTablesPageState extends ConsumerState<DataTablesPage> {
  late final TextEditingController _searchController;

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController(
      text: ref.read(dataTableLibraryFilterProvider).query,
    );
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _createTable({DataTableTemplate? template}) async {
    final table = await showNewTableSheet(
      context,
      template: template,
      initialTypeId: ref.read(dataTableLibraryProvider).newTableTypeId,
    );
    if (table == null || !mounted) return;
    AppToast.show(
      context,
      message: context.strings.createdCreatetable(table.name),
    );
    context.push(AppRoutes.dataTable(table.id));
  }

  Future<void> _createType() async {
    final type = await showCreateDataTableTypeSheet(context);
    if (type == null || !mounted) return;
    ref.read(dataTableLibraryFilterProvider.notifier).selectType(type.id);
    _searchController.clear();
    ref.read(dataTableLibraryFilterProvider.notifier).search('');
  }

  void _clearSearch() {
    _searchController.clear();
    ref.read(dataTableLibraryFilterProvider.notifier).search('');
  }

  Future<void> _showTemplates() async {
    final template = await AppSheet.show<DataTableTemplate>(
      context,
      title: context.strings.createFromTemplate,
      child: Consumer(
        builder: (sheetContext, sheetRef, _) => ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          children: [
            for (final template in sheetRef.watch(dataTableTemplatesProvider))
              AppPressable(
                semanticLabel: context.strings.createFromTemplateShowtemplates(
                  template.name,
                ),
                borderRadius: AppRadii.brLg,
                onTap: () => Navigator.of(sheetContext).pop(template),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      Icon(tableIcon(template.iconKey), size: 20),
                      const SizedBox(width: 12),
                      Expanded(child: Text(template.name)),
                      Text(
                        context.strings.fields(template.columns.length),
                        style: AppTextStyles.caption.copyWith(
                          color: AppColors.of(sheetContext).labelSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
    if (template != null && mounted) await _createTable(template: template);
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final library = ref.watch(dataTableLibraryProvider);
    final filter = ref.watch(dataTableLibraryFilterProvider);
    final controller = ref.read(dataTableLibraryFilterProvider.notifier);
    return Scaffold(
      backgroundColor: c.bgGround,
      body: SafeArea(
        child: Column(
          children: [
            WorkspaceNavBar(
              title: context.strings.dataTables,
              onBack: () =>
                  context.canPop() ? context.pop() : context.go(AppRoutes.home),
              actions: [
                GlassIconButton(
                  icon: LucideIcons.copy,
                  label: context.strings.createFromTemplate,
                  onTap: _showTemplates,
                ),
              ],
            ),
            Expanded(
              child: WorkspaceDockLayer(
                content: (_, clearance) => WorkspaceScopeLayout(
                  items: [
                    for (final type in library.types)
                      WorkspaceScopeItem(
                        id: type.id,
                        label: type.name,
                        count: type.count,
                      ),
                  ],
                  selectedId: library.selectedTypeId,
                  onSelected: controller.selectType,
                  onAdd: _createType,
                  child: ListView(
                    padding: EdgeInsets.fromLTRB(16, 0, 16, clearance),
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
                        child: DefaultTextStyle(
                          style: AppTextStyles.footnote.copyWith(
                            color: c.labelSecondary,
                          ),
                          child: Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            spacing: 12,
                            runSpacing: 4,
                            children: [
                              Text(
                                context.strings.tables(library.tables.length),
                              ),
                              Text(context.strings.recentlyUpdated),
                            ],
                          ),
                        ),
                      ),
                      if (library.tables.isEmpty)
                        ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 240),
                          child: AppEmptyState(
                            icon: filter.query.isNotEmpty
                                ? LucideIcons.search
                                : LucideIcons.table,
                            title: filter.query.isNotEmpty
                                ? context.strings.noMatchingTables
                                : context.strings.noTablesYet,
                            actionLabel: filter.query.isNotEmpty
                                ? context.strings.clearSearch
                                : context.strings.newTable,
                            onAction: filter.query.isNotEmpty
                                ? _clearSearch
                                : () => _createTable(),
                          ),
                        ),
                      for (var i = 0; i < library.tables.length; i++) ...[
                        if (i > 0)
                          Divider(
                            indent: 54,
                            height: 1,
                            thickness: .5,
                            color: c.separator,
                          ),
                        DataTableListTile(summary: library.tables[i]),
                      ],
                    ],
                  ),
                ),
                dock: WorkspaceBottomBar(
                  searchController: _searchController,
                  onSearchChanged: controller.search,
                  onClear: _clearSearch,
                  onAdd: () => _createTable(),
                  addLabel: context.strings.newTable,
                  hint: context.strings.searchTables,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
