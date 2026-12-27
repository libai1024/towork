import 'package:towork/l10n/strings.dart';

import '../../app/business_row_search_provider.dart';
import '../../app/business_ui_commands.dart';
import '../../app/exports.dart';
import '../../app/local_workspace_session.dart';
import '../../app/routes.dart';

import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter/material.dart' hide DataRow;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_empty_state.dart';
import '../../core/widgets/app_pressable.dart';
import '../../core/widgets/app_sheet.dart';
import '../../core/widgets/app_toast.dart';
import '../../core/widgets/workspace_nav_bar.dart';
import '../../app/providers.dart';
import '../../domain/models/models.dart';
import '../../domain/data_tables/business_queries.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_radii.dart';
import '../../theme/app_text_styles.dart';
import 'widgets/add_row_sheet.dart';
import 'application/ai_write_policy.dart';
import 'application/record_projection.dart';
import 'widgets/ai_confirm_sheet.dart';
import 'widgets/ai_write_feedback.dart';
import 'widgets/badges.dart';
import 'widgets/confirm_dialog.dart';
import 'widgets/field_management_sheet.dart';
import 'widgets/formatters.dart';
import 'widgets/field_editors.dart';
import 'widgets/repository_command.dart';
import 'widgets/history_sheet.dart';
import 'widgets/row_filter_sheet.dart';
import 'widgets/screenshot_flow_page.dart';
import 'widgets/data_table_type_sheet.dart';
import 'data_table_export.dart';

part 'data_table_record_card.dart';
part 'data_table_filtered_records.dart';

/// 表格视图页（07-data-tables.md §3.2，移动端 = 卡片式记录流）。
class DataTableDetailPage extends ConsumerStatefulWidget {
  const DataTableDetailPage({super.key, required this.tableId});

  final String tableId;

  @override
  ConsumerState<DataTableDetailPage> createState() =>
      _DataTableDetailPageState();
}

class _DataTableDetailPageState extends ConsumerState<DataTableDetailPage> {
  final _searchController = TextEditingController();
  final Set<String> _highlighted = {};
  final List<Timer> _timers = [];

  String _query = '';
  RowOrder _sort = RowOrder.recent;
  DataChangeSource? _filter;
  bool _pushShown = false;

  // SQL 结果模式（已应用行筛选条件时启用）。
  List<RowFilterCondition> _filters = const [];
  final _projection = RecordProjection();

  @override
  void initState() {
    super.initState();
    // 模拟收到 AI 批次：700ms 后按当前权限分配自动写入和人工确认。
    _timers.add(
      Timer(const Duration(milliseconds: 700), () {
        if (!mounted || _pushShown) return;
        // A row deep link also builds this parent offstage. Do not cover its
        // active child with the parent's simulated update dialog.
        if (ModalRoute.of(context)?.isCurrent != true) return;
        final repo = ref.read(dataTableProvider.notifier);
        final batches = repo.batchesOf(widget.tableId);
        if (batches.isEmpty) return;
        _pushShown = true;
        _receiveAiBatch(batches.first);
      }),
    );
  }

  @override
  void dispose() {
    for (final t in _timers) {
      t.cancel();
    }
    _searchController.dispose();
    super.dispose();
  }

  // -------------------------------------------------------------------------
  // AI 写入确认
  // -------------------------------------------------------------------------

  void _receiveAiBatch(PendingAiBatch batch) {
    AiWriteResult? result;
    final repo = ref.read(dataTableProvider.notifier);
    final policy = ref.read(dataTableAiPolicyProvider);
    final succeeded = runRepositoryCommand(context, () {
      result = policy.receive(batch.id, ref.read(aiWritePermissionProvider));
    });
    if (!succeeded) {
      // A rejected automatic write leaves the whole proposed subset pending.
      _openConfirmSheet(batch);
      return;
    }
    if (result!.hasWrites) {
      HapticFeedback.mediumImpact();
      _highlight(result!.affectedRowIds);
      showAiWriteFeedback(context, repo, result!);
    }
    final pending = result!.pendingBatch;
    if (pending != null) _openConfirmSheet(pending);
  }

  void _openConfirmSheet(PendingAiBatch batch) {
    final repo = ref.read(dataTableProvider.notifier);
    final table = repo.tableById(widget.tableId);
    if (table == null) return;
    // Explicit review and unselected changes never become background writes.
    ref.read(dataTableAiPolicyProvider).requireReview(batch.id);
    AppSheet.show<void>(
      context,
      child: AiConfirmSheet(
        table: table,
        batch: batch,
        onApply: (ids) {
          final affected = repo.applyPendingBatch(batch.id, ids);
          if (affected.isEmpty) return;
          HapticFeedback.mediumImpact();
          _highlight(affected);
          showAiWriteFeedback(
            context,
            repo,
            AiWriteResult(
              affectedRowIds: affected,
              appliedChanges: batch.changes
                  .where((change) => ids.contains(change.id))
                  .toList(),
            ),
          );
        },
        onDiscard: () {
          repo.discardPendingBatch(batch.id);
          AppToast.show(context, message: context.strings.analysisDiscarded);
        },
      ),
    );
  }

  void _highlight(List<String> rowIds) {
    setState(() => _highlighted.addAll(rowIds));
    _timers.add(
      Timer(const Duration(milliseconds: 1200), () {
        if (mounted) setState(() => _highlighted.removeAll(rowIds));
      }),
    );
  }

  // -------------------------------------------------------------------------
  // 截图导入 / 新增行 / 表设置
  // -------------------------------------------------------------------------

  void _openCameraActions() {
    if (ref.read(localWorkspaceSessionProvider) != null) {
      _openScreenshotFlow();
      return;
    }
    final c = AppColors.of(context);
    AppSheet.show<void>(
      context,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (icon, label) in [
            (LucideIcons.camera, context.strings.takePhoto),
            (LucideIcons.images, context.strings.chooseFromPhotos),
          ])
            AppPressable(
              onTap: () {
                Navigator.of(context).pop();
                _openScreenshotFlow();
              },
              semanticLabel: label,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    Icon(icon, size: 20, color: c.labelSecondary),
                    const SizedBox(width: 12),
                    Text(
                      label,
                      style: AppTextStyles.body.copyWith(color: c.labelPrimary),
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }

  Future<void> _openScreenshotFlow() async {
    final result = await Navigator.of(context).push<AiWriteResult>(
      MaterialPageRoute(
        builder: (_) => ScreenshotFlowPage(tableId: widget.tableId),
        fullscreenDialog: true,
      ),
    );
    if (result == null || !result.hasWrites || !mounted) return;
    HapticFeedback.mediumImpact();
    _highlight(result.affectedRowIds);
    showAiWriteFeedback(context, ref.read(dataTableProvider.notifier), result);
  }

  Future<void> _openAddRow(DataTableDef table) async {
    final row = await showAddRowSheet(context, table);
    if (row == null || !mounted) return;
    _highlight([row.id]);
    AppToast.show(context, message: context.strings.rowAdded);
  }

  /// 导出 CSV：表头 + 全部行（按更新时间升序）；带 BOM 便于 Excel 直接打开。
  Future<void> _exportCsv(DataTableDef table) async {
    try {
      final rows =
          ref.read(dataTableProvider.notifier).rowsOf(table.id).toList()
            ..sort((a, b) => a.updatedAt.compareTo(b.updatedAt));
      final directory = await ref.read(exportsDirectoryProvider.future);
      final file = await exportDataTableCsv(
        table: table,
        rows: rows,
        directory: directory,
      );
      if (!mounted) return;
      AppToast.show(
        context,
        message: context.strings.exportedRowsTo(
          rows.length,
          file.uri.pathSegments.last,
        ),
      );
    } catch (_) {
      if (mounted) {
        AppToast.show(context, message: context.strings.exportFailedTryAgain);
      }
    }
  }

  void _openTableSettings(DataTableDef table) {
    final c = AppColors.of(context);
    AppSheet.show<void>(
      context,
      title: table.name,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _settingsAction(
            c,
            LucideIcons.pencil,
            context.strings.rename,
            () async {
              Navigator.of(context).pop();
              await _renameTable(table);
            },
          ),
          _settingsAction(
            c,
            LucideIcons.folder,
            context.strings.changeType,
            () async {
              Navigator.of(context).pop();
              final selected = await showDataTableTypePicker(
                context,
                selectedId: table.typeId,
              );
              if (selected == null || !mounted) return;
              await runDataCommand(
                context,
                () => ref
                    .read(businessUiCommandsProvider)
                    .assignType(table, selected.id),
              );
            },
          ),
          _settingsAction(
            c,
            LucideIcons.listTree,
            context.strings.manageFields,
            () {
              Navigator.of(context).pop();
              showFieldManagementSheet(context, ref, table);
            },
          ),
          _settingsAction(c, LucideIcons.upload, context.strings.exportCsv, () {
            Navigator.of(context).pop();
            _exportCsv(table);
          }),
          _settingsAction(
            c,
            LucideIcons.archive,
            context.strings.archive,
            color: c.labelPrimary,
            () async {
              Navigator.of(context).pop();
              final confirmed = await showAppConfirmDialog(
                context,
                title: context.strings.archiveThisTable,
                message: context.strings.archivedTablesAreHiddenFromTheList,
                confirmLabel: context.strings.archive,
                destructive: true,
              );
              if (!confirmed || !mounted) return;
              await runDataCommand(context, () async {
                await ref.read(businessUiCommandsProvider).archiveTable(table);
                if (!mounted) return;
                context.pop();
              });
            },
          ),
          _settingsAction(
            c,
            LucideIcons.trash2,
            context.strings.deleteTable,
            color: c.red,
            () async {
              Navigator.of(context).pop();
              final rowCount = ref
                  .read(dataTableProvider.notifier)
                  .rowsOf(table.id)
                  .length;
              final confirmed = await showAppConfirmDialog(
                context,
                title: context.strings.deleteThisTable,
                message: rowCount == 0
                    ? context.strings.youCanUndoTheDeletion
                    : context.strings.alsoDeletesRowsYouCanUndoThe(rowCount),
                confirmLabel: context.strings.deleteLabel,
                destructive: true,
              );
              if (!confirmed || !mounted) return;
              // Stay on this page: it turns into an empty state after the
              // delete, and the undo toast can restore it in place.
              await runDataCommand(context, () async {
                final change = await ref
                    .read(businessUiCommandsProvider)
                    .deleteTable(table);
                if (!mounted) return;
                AppToast.show(
                  context,
                  message: context.strings.deletedEditcategory(table.name),
                  actionLabel: context.strings.undo,
                  onAction: () => runDataCommand(context, change.undo),
                );
              });
            },
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }

  Widget _settingsAction(
    AppColors c,
    IconData icon,
    String label,
    VoidCallback onTap, {
    Color? color,
  }) {
    return AppPressable(
      onTap: onTap,
      semanticLabel: label,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Icon(icon, size: 20, color: color ?? c.labelSecondary),
            const SizedBox(width: 12),
            Text(
              label,
              style: AppTextStyles.body.copyWith(
                color: color ?? c.labelPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _renameTable(DataTableDef table) async {
    final name = await showFieldEditor(
      context,
      column: DataColumnDef(name: context.strings.rename, type: 'text'),
      current: table.name,
      onSave: (value) =>
          ref.read(businessUiCommandsProvider).renameTable(table, value),
    );
    if (name != null && name != table.name && mounted) {
      AppToast.show(context, message: context.strings.renamedTo(name));
    }
  }

  // -------------------------------------------------------------------------
  // 筛选 / 排序
  // -------------------------------------------------------------------------

  /// 来源筛选只作用于内存投影列表，SQL 条件模式下不生效。
  void _openSourceSheet() {
    AppSheet.show<void>(
      context,
      title: context.strings.source,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (mode, label) in [
            (null, context.strings.allLabel),
            (DataChangeSource.manual, context.strings.addedByMe),
            (DataChangeSource.ai, context.strings.addedByAi),
          ])
            _optionRow(label, _filter == mode, () {
              setState(() => _filter = mode);
              Navigator.of(context).pop();
            }),
          const SizedBox(height: 8),
        ],
      ),
    );
  }

  void _openRowFilterSheet(DataTableDef table) {
    showRowFilterSheet(
      context,
      table: table,
      initialConditions: _filters,
      onApply: _applyRowFilters,
    );
  }

  void _applyRowFilters(List<RowFilterCondition> conditions) {
    if (!mounted) return;
    setState(() {
      _filters = List.unmodifiable(conditions);
      // The SQL filter sheet and the local source menu are mutually exclusive.
      if (conditions.isNotEmpty) _filter = null;
    });
  }

  void _clearSearch() {
    _searchController.clear();
    setState(() => _query = '');
  }

  Widget _noMatches() {
    final strings = context.strings;
    final word = _query.characters.take(42).toString();
    return AppEmptyState(
      icon: LucideIcons.search,
      title: _query.isEmpty
          ? strings.noMatchingRecords
          : strings.noResultsFor(
              word.length == _query.length ? word : '$word…',
            ),
      message: strings.adjustTheFiltersOrTryAnotherKeyword,
      actionLabel: _query.isEmpty ? strings.clearFilters : strings.clearSearch,
      onAction: _query.isNotEmpty
          ? _clearSearch
          : () => setState(() {
              _filters = const [];
              _filter = null;
            }),
    );
  }

  void _openSortSheet() {
    AppSheet.show<void>(
      context,
      title: context.strings.reorder,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (mode, label) in [
            (RowOrder.recent, context.strings.recentlyUpdatedFirst),
            (RowOrder.firstAsc, context.strings.firstFieldAZ),
            (RowOrder.firstDesc, context.strings.firstFieldZA),
          ])
            _optionRow(label, _sort == mode, () {
              setState(() => _sort = mode);
              Navigator.of(context).pop();
            }),
          const SizedBox(height: 8),
        ],
      ),
    );
  }

  Widget _optionRow(String label, bool selected, VoidCallback onTap) {
    final c = AppColors.of(context);
    return AppPressable(
      onTap: onTap,
      semanticLabel: label,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: AppTextStyles.body.copyWith(
                  color: c.labelPrimary,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
            ),
            if (selected) Icon(LucideIcons.check, size: 18, color: c.brand),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    ref.watch(dataTableProvider);
    final repo = ref.read(dataTableProvider.notifier);
    final table = repo.tableById(widget.tableId);

    if (table == null || table.archived) {
      return Scaffold(
        backgroundColor: c.bgGround,
        body: SafeArea(
          child: Column(
            children: [
              WorkspaceNavBar(
                title: context.strings.data,
                onBack: () => context.popOrGo(AppRoutes.dataTables),
              ),
              Expanded(
                child: AppEmptyState(
                  icon: LucideIcons.table,
                  title: context.strings.tableUnavailable,
                  message: context.strings.itMayHaveBeenArchivedOrDeleted,
                  actionLabel: context.strings.backToList,
                  onAction: () => context.popOrGo(AppRoutes.dataTables),
                ),
              ),
            ],
          ),
        ),
      );
    }

    final allRows = _projection.read(repo, table.id);
    final pending = repo.pendingCountOf(table.id);
    final session = ref.watch(localWorkspaceSessionProvider);
    final search = session == null
        ? null
        : ref.watch(businessRowSearchProvider);
    final sqlMode = _filters.isNotEmpty;

    return Scaffold(
      backgroundColor: c.bgGround,
      body: SafeArea(
        child: Column(
          children: [
            WorkspaceNavBar(
              title: table.name,
              onBack: () => context.popOrGo(AppRoutes.dataTables),
              actions: [
                WorkspaceToolbarGroup(
                  children: [
                    WorkspaceToolbarAction(
                      icon: LucideIcons.moreHorizontal,
                      label: context.strings.tableSettings,
                      onTap: () => _openTableSettings(table),
                    ),
                    WorkspaceToolbarAction(
                      icon: LucideIcons.camera,
                      label: context.strings.importScreenshot,
                      onTap: _openCameraActions,
                    ),
                    WorkspaceToolbarAction(
                      icon: LucideIcons.plus,
                      label: context.strings.newRow,
                      onTap: () => _openAddRow(table),
                    ),
                  ],
                ),
              ],
            ),
            Expanded(child: _buildBody(table, allRows, search)),
            // 状态条为待确认入口保留 44 点触控区。
            Container(
              height: pending > 0 ? 44 : 24,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  Text(
                    context.strings.rows(allRows.length),
                    style: AppTextStyles.caption.copyWith(
                      color: c.labelTertiary,
                    ),
                  ),
                  const Spacer(),
                  if (pending > 0)
                    AppPressable(
                      onTap: () {
                        final batches = repo.batchesOf(table.id);
                        if (batches.isNotEmpty) {
                          _openConfirmSheet(batches.first);
                        }
                      },

                      behavior: HitTestBehavior.translucent,
                      semanticLabel: context.strings.aiChangesAwaitingReview,
                      child: PendingBadge(count: pending),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: Row(
                children: [
                  Expanded(
                    child: WorkspaceSearchField(
                      controller: _searchController,
                      hint: context.strings.searchRows,
                      onChanged: (value) =>
                          setState(() => _query = value.trim()),
                      onClear: _clearSearch,
                    ),
                  ),
                  const SizedBox(width: 8),
                  WorkspaceToolbarGroup(
                    children: [
                      if (!sqlMode)
                        WorkspaceToolbarAction(
                          icon: LucideIcons.slidersHorizontal,
                          label: context.strings.source,
                          active: _filter != null,
                          onTap: _openSourceSheet,
                        ),
                      if (search?.valueOrNull != null)
                        WorkspaceToolbarAction(
                          icon: LucideIcons.filter,
                          label: context.strings.filter,
                          active: sqlMode,
                          onTap: () => _openRowFilterSheet(table),
                        ),
                      WorkspaceToolbarAction(
                        icon: LucideIcons.arrowUpDown,
                        label: context.strings.reorder,
                        active: _sort != RowOrder.recent,
                        onTap: _openSortSheet,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(
    DataTableDef table,
    List<DataRow> allRows,
    AsyncValue<BusinessRowSearch?>? source,
  ) {
    if (_filters.isNotEmpty) {
      final search = source?.valueOrNull;
      if (search != null) {
        return _FilteredRecords(
          search: search,
          table: table,
          rows: allRows,
          query: _query,
          sort: _sort,
          filters: _filters,
          highlighted: _highlighted,
          empty: _noMatches,
          onClear: _clearSearch,
        );
      }
      if (source?.isLoading == true) {
        return const Center(child: CupertinoActivityIndicator());
      }
      return AppEmptyState(
        icon: LucideIcons.search,
        title: context.strings.couldntLoadRecords,
        actionLabel: context.strings.clearFilters,
        onAction: () => _applyRowFilters(const []),
      );
    }
    if (allRows.isEmpty) {
      return AppEmptyState(
        icon: LucideIcons.table,
        title: context.strings.noDataYet,
        actionLabel: context.strings.createARow,
        onAction: () => _openAddRow(table),
      );
    }
    final rows = RecordProjection.visible(
      allRows,
      table,
      query: _query,
      order: _sort,
      source: _filter,
    );
    if (rows.isEmpty) return _noMatches();
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      itemCount: rows.length,
      itemBuilder: (context, i) {
        final row = rows[i];
        return _RecordCard(
          table: table,
          values: row.values,
          highlighted: _highlighted.contains(row.id),
          fromAi: row.source == DataChangeSource.ai,
          updatedAt: row.updatedAt,
          onTap: () => context.push(AppRoutes.dataRow(table.id, row.id)),
          onLongPress: () => _showRowContext(table, row),
        );
      },
    );
  }

  void _showRowContext(DataTableDef table, DataRow row) {
    final c = AppColors.of(context);
    AppSheet.show<void>(
      context,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _settingsAction(
            c,
            LucideIcons.history,
            context.strings.changeHistory,
            () {
              Navigator.of(context).pop();
              showRowHistorySheet(context, table: table, row: row);
            },
          ),
          _settingsAction(c, LucideIcons.copy, context.strings.copyRow, () {
            runDataCommand(context, () async {
              final copy = await ref
                  .read(businessUiCommandsProvider)
                  .addRow(table, Map.of(row.values));
              if (!mounted) return;
              Navigator.of(context).pop();
              _highlight([copy.id]);
              AppToast.show(context, message: context.strings.rowCopied);
            });
          }),
          _settingsAction(
            c,
            LucideIcons.trash2,
            context.strings.deleteLabel,
            color: c.labelPrimary,
            () async {
              Navigator.of(context).pop();
              final confirmed = await showAppConfirmDialog(
                context,
                title: context.strings.deleteThisRow,
                message: context.strings.willBeDeletedYouCanReviewIt(
                  row.values[table.columns.first.name] ?? '',
                ),
                confirmLabel: context.strings.deleteLabel,
                destructive: true,
              );
              if (!confirmed || !mounted) return;
              await runDataCommand(context, () async {
                final change = await ref
                    .read(businessUiCommandsProvider)
                    .deleteRow(row);
                if (!mounted) return;
                HapticFeedback.mediumImpact();
                AppToast.show(
                  context,
                  message: context.strings.deleted,
                  actionLabel: context.strings.undo,
                  onAction: () => runDataCommand(context, change.undo),
                );
              });
            },
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}
