part of 'data_table_detail_page.dart';

/// 记录卡片（07-data-tables.md §3.2）：首字段为标题，至多 4 个摘要字段。
/// 投影列表与 SQL 结果模式共用；[updatedAt] 为空（SQL 预览无时间戳）时不显示更新时间。
class _RecordCard extends StatelessWidget {
  const _RecordCard({
    required this.table,
    required this.values,
    required this.highlighted,
    required this.fromAi,
    required this.onTap,
    this.updatedAt,
    this.onLongPress,
  });

  final DataTableDef table;

  /// 列名 → 原始字符串值（bool 用 'true'/'false'，经 formatCellValue 展示）。
  final Map<String, String> values;
  final bool highlighted;
  final bool fromAi;
  final DateTime? updatedAt;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final firstField = table.columns.isEmpty ? null : table.columns.first;
    final title = firstField == null
        ? context.strings.recordBuild
        : shortenLabel(values[firstField.name] ?? '', 120);
    final summaryColumns = table.columns.skip(1).take(4).toList();

    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: AnimatedContainer(
        // 高亮反馈在减弱动态效果时瞬时出现/消失。
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 300),
        curve: Curves.easeOut,
        decoration: BoxDecoration(
          color: highlighted ? c.accentSoft : Colors.transparent,
          border: Border(
            bottom: BorderSide(
              color: highlighted ? c.accentText : c.separator,
              width: highlighted ? 1 : .5,
            ),
          ),
        ),
        child: AppPressable(
          onTap: onTap,
          onLongPress: onLongPress,
          borderRadius: AppRadii.brPanel,
          semanticLabel: title,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 15),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        title.isEmpty ? context.strings.untitled : title,
                        style: AppTextStyles.displaySmall.copyWith(
                          color: c.labelPrimary,
                          fontWeight: FontWeight.w500,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (fromAi) const AiBadge(),
                    const SizedBox(width: 8),
                    Icon(
                      LucideIcons.chevronRight,
                      size: 16,
                      color: c.labelSecondary,
                    ),
                  ],
                ),
                if (summaryColumns.isNotEmpty) const SizedBox(height: 12),
                for (final column in summaryColumns)
                  _RecordValue(column: column, raw: values[column.name]),
                if (updatedAt != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    context.strings.updated(relativeTime(updatedAt!)),
                    style: AppTextStyles.caption.copyWith(
                      color: c.labelTertiary,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// With large accessibility text, the value gets a complete line. In the
/// standard layout the numeric column shares its right edge across cards.
class _RecordValue extends StatelessWidget {
  const _RecordValue({required this.column, required this.raw});
  final DataColumnDef column;
  final String? raw;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final style = AppTextStyles.body.copyWith(color: c.labelPrimary);
    final label = Text(
      column.name,
      style: AppTextStyles.footnote.copyWith(color: c.labelSecondary),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
    final display = shortenLabel(formatCellValue(column, raw), 120);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: LayoutBuilder(
        builder: (context, box) {
          final stack =
              box.maxWidth < MediaQuery.textScalerOf(context).scale(16) * 16 ||
              column.name.length > 10 ||
              display.length > 18;
          final value = Text(
            display,
            style: isNumericColumn(column) ? tabularStyle(style) : style,
            textAlign: stack ? TextAlign.start : TextAlign.end,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          );
          return stack
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [label, const SizedBox(height: 2), value],
                )
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 2, child: label),
                    const SizedBox(width: 12),
                    Expanded(flex: 3, child: value),
                  ],
                );
        },
      ),
    );
  }
}
