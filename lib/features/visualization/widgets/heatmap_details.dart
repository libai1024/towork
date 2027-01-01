part of 'heatmap_card.dart';

/// An accessible alternative to selecting an individual cell in the grid.
class _ActivityList extends StatelessWidget {
  const _ActivityList({required this.window});

  final HeatmapWindow window;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final dates = window.activity.entries.toList(growable: false);
    final labels = MaterialLocalizations.of(context);
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.6,
      ),
      child: ListView.separated(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        itemCount: dates.length,
        separatorBuilder: (_, _) => Divider(color: c.separator),
        itemBuilder: (context, index) {
          final date = dates[index].key;
          final count = dates[index].value;
          return AppPressable(
            onTap: () => AppSheet.finish(context, date),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                      color: _levelColor(c, heatLevel(count, window.metric)),
                      borderRadius: BorderRadius.circular(AppRadii.xs),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: OverflowBar(
                      alignment: MainAxisAlignment.spaceBetween,
                      spacing: 8,
                      overflowAlignment: OverflowBarAlignment.start,
                      children: [
                        Text(
                          labels.formatMediumDate(date),
                          style: AppTextStyles.body.copyWith(
                            color: c.labelPrimary,
                          ),
                        ),
                        Text(
                          '$count ${window.metric.unitFor(count)}',
                          style: AppTextStyles.subhead.copyWith(
                            color: c.labelSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  Icon(
                    LucideIcons.chevronRight,
                    size: 16,
                    color: c.labelTertiary,
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _DataRowsSheet extends ConsumerWidget {
  const _DataRowsSheet({required this.ids, required this.title});

  final Set<String> ids;
  final String title;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = AppColors.of(context);
    final bundle = ref.watch(dataTableProvider);
    final rows = bundle.rows.where((r) => ids.contains(r.id)).toList()
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    final tables = {for (final table in bundle.tables) table.id: table};
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.6,
      ),
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        shrinkWrap: true,
        itemCount: rows.isEmpty ? 2 : rows.length + 1,
        separatorBuilder: (_, index) => index == 0
            ? const SizedBox(height: 8)
            : Divider(color: c.separator),
        itemBuilder: (context, index) {
          if (index == 0) {
            return Semantics(
              header: true,
              child: Text(
                context.strings.rowsAdded(title, rows.length),
                style: AppTextStyles.subhead.copyWith(
                  color: c.labelPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            );
          }
          if (rows.isEmpty) {
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 32),
              child: Text(
                context.strings.noActivityThisDay,
                style: AppTextStyles.body.copyWith(color: c.labelSecondary),
                textAlign: TextAlign.center,
              ),
            );
          }
          final row = rows[index - 1];
          final table = tables[row.tableId];
          final tableName = table?.name ?? context.strings.tablesTablename;
          final value =
              row.values[table?.columns.firstOrNull?.name]?.trim() ?? '';
          final added = row.createdAt.toLocal();
          final time = TimeOfDay.fromDateTime(added).format(context);
          return AppPressable(
            key: ValueKey(row.id),
            onTap: () => AppSheet.finish(context, row),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  Icon(LucideIcons.table, size: 16, color: c.labelTertiary),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          value.isEmpty ? context.strings.recordDetails : value,
                          style: AppTextStyles.body.copyWith(
                            color: c.labelPrimary,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          '$tableName  $time',
                          style: AppTextStyles.footnote.copyWith(
                            color: c.labelSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    LucideIcons.chevronRight,
                    size: 16,
                    color: c.labelTertiary,
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
