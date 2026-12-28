import 'package:flutter/material.dart' hide DataRow;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../app/providers.dart';
import '../../domain/chat/local_chat.dart';
import '../../domain/models/data_table.dart';
import '../../domain/text_limits.dart';
import '../../l10n/strings.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_text_styles.dart';
import '../data_tables/cell_format.dart';
import '../data_tables/table_navigation.dart';
import '../widgets/ai_component_card.dart';
import '../widgets/ai_panel_pagination.dart';
import '../widgets/app_pressable.dart';

/// A write may include a schema change and many row changes. Use a single
/// current table heading, then only the records actually committed.
class AgentTableResults extends StatelessWidget {
  const AgentTableResults({super.key, required this.changes});
  final List<ChatTableChange> changes;

  @override
  Widget build(BuildContext context) {
    final grouped = <String, List<ChatTableChange>>{};
    for (final change in changes) {
      (grouped[change.tableId] ??= []).add(change);
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 6,
      children: [
        for (final item in grouped.entries)
          _TableResult(
            key: ValueKey(item.key),
            tableId: item.key,
            changes: item.value,
          ),
      ],
    );
  }
}

class _TableResult extends ConsumerStatefulWidget {
  const _TableResult({super.key, required this.tableId, required this.changes});
  final String tableId;
  final List<ChatTableChange> changes;

  @override
  ConsumerState<_TableResult> createState() => _TableResultState();
}

class _TableResultState extends ConsumerState<_TableResult> {
  int page = 0;

  String _label(DataTableDef table, DataRow row) {
    final values = <String>[];
    for (final col in table.columns) {
      final raw = row.values[col.name];
      if (raw == null || raw.trim().isEmpty) continue;
      final value = shortenLabel(formatCellValue(col, raw), 48);
      values.add(
        col.fieldType == DataFieldType.text
            ? value
            : context.strings.approvalFieldValue(col.name, value),
      );
      if (values.length == 2) break;
    }
    return values.isEmpty ? context.strings.thisRow : values.join('  ');
  }

  @override
  Widget build(BuildContext context) {
    final bundle = ref.watch(dataTableProvider);
    final s = context.strings;
    final c = AppColors.of(context);
    final id = widget.tableId;
    final table = bundle.tables
        .where((t) => t.id == id && !t.archived)
        .firstOrNull;
    final muted = AppTextStyles.caption.copyWith(color: c.labelSecondary);
    if (table == null) {
      return AiComponentCard(
        child: Text(s.tableMissingOrArchived, style: muted),
      );
    }
    final entries = widget.changes
        .where((change) => change.rowId != null)
        .toList();
    const size = AiPanelPagination.pageSize;
    final current = entries.isEmpty
        ? 0
        : page.clamp(0, (entries.length - 1) ~/ size);
    final visible = entries.skip(current * size).take(size);
    final ids = visible.map((change) => change.rowId).toSet();
    final rows = {
      if (ids.isNotEmpty)
        for (final row in bundle.rows)
          if (row.tableId == id && ids.contains(row.id)) row.id: row,
    };
    final schema = widget.changes
        .where((change) => change.rowId == null)
        .firstOrNull;
    final note = entries.isNotEmpty
        ? s.resultRecordCount(entries.length)
        : schema?.deleted == true
        ? s.restored
        : schema?.created == true
        ? s.created
        : s.updatedOpeneditor;
    return AiComponentCard(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppPressable(
            key: ValueKey('result-table-$id'),
            semanticLabel: s.openResultTable(table.name),
            onTap: () => openChatTable(context, ref, id),
            child: Row(
              children: [
                Icon(LucideIcons.table2, color: c.labelSecondary, size: 17),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    table.name,
                    style: AppTextStyles.subhead,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 4),
                Text(note, style: muted),
                Icon(
                  LucideIcons.chevronRight,
                  color: c.labelSecondary,
                  size: 16,
                ),
              ],
            ),
          ),
          for (final entry in visible) ...[
            Divider(height: 1, thickness: .5, color: c.separator),
            if (rows[entry.rowId] case final row?)
              _row(table, row, entry)
            else
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 9),
                child: Text(s.recordDeleted, style: muted),
              ),
          ],
          if (entries.length > size)
            AiPanelPagination(
              count: entries.length,
              page: current,
              onPage: (i) => setState(() => page = i),
            ),
        ],
      ),
    );
  }

  Widget _row(DataTableDef table, DataRow row, ChatTableChange change) {
    final c = AppColors.of(context);
    final s = context.strings;
    final label = _label(table, row);
    return AppPressable(
      key: ValueKey('result-row-${row.id}'),
      semanticLabel: s.openResultRow(label),
      onTap: () => openChatTable(context, ref, table.id, rowId: row.id),
      child: Row(
        children: [
          Icon(
            change.deleted
                ? LucideIcons.undo2
                : change.created
                ? LucideIcons.plus
                : LucideIcons.pencil,
            size: 14,
            color: c.labelSecondary,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              label,
              style: AppTextStyles.footnote.copyWith(color: c.labelPrimary),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Icon(LucideIcons.chevronRight, size: 15, color: c.labelTertiary),
        ],
      ),
    );
  }
}
