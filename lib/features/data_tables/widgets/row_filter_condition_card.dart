part of 'row_filter_sheet.dart';

/// 单条条件卡片：字段横滑 chips → 操作 chips → 按类型分派的值输入。
class _ConditionCard extends StatefulWidget {
  const _ConditionCard({
    super.key,
    required this.table,
    required this.condition,
    required this.onChanged,
    required this.onRemove,
  });

  final DataTableDef table;
  final RowFilterCondition condition;
  final ValueChanged<_ConditionEdit> onChanged;
  final VoidCallback onRemove;

  @override
  State<_ConditionCard> createState() => _ConditionCardState();
}

class _ConditionCardState extends State<_ConditionCard> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.condition.value is String
        ? widget.condition.value as String
        : '',
  );
  String? _error;

  DataColumnDef? get _column {
    for (final column in widget.table.columns) {
      if (column.id == widget.condition.fieldId) return column;
    }
    return null;
  }

  @override
  void didUpdateWidget(covariant _ConditionCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.condition.fieldId != widget.condition.fieldId) {
      _controller.text = widget.condition.value is String
          ? widget.condition.value as String
          : '';
      _error = null;
    } else if (oldWidget.condition.op != widget.condition.op) {
      final column = _column;
      _error =
          column != null &&
              (column.fieldType == DataFieldType.number ||
                  column.fieldType == DataFieldType.money)
          ? validateRowFilterNumber(
              column,
              widget.condition.op,
              _controller.text,
            )
          : null;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _setValue(Object? value) {
    widget.onChanged((current) => current.withValue(value));
  }

  void _reportText(String text) {
    final column = _column;
    if (column == null) return;
    final trimmed = text.trim();
    String? error;
    if (column.fieldType == DataFieldType.number ||
        column.fieldType == DataFieldType.money) {
      error = validateRowFilterNumber(column, widget.condition.op, trimmed);
    }
    setState(() => _error = error);
    _setValue(trimmed.isEmpty ? null : trimmed);
  }

  Future<void> _pickDate({required bool withTime}) async {
    final picked = await _showDatePickerSheet(
      context,
      withTime: withTime,
      current: widget.condition.value is String
          ? widget.condition.value as String
          : null,
    );
    if (picked != null && mounted) {
      // 日期面板的「清除」以空串返回，这里归一为未选值。
      _setValue(picked.isEmpty ? null : picked);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final column = _column;
    if (column == null) {
      return const SizedBox.shrink();
    }
    final type = column.fieldType;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
      decoration: BoxDecoration(
        color: c.bgPrimary,
        borderRadius: AppRadii.brMd,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 头部：字段横滑 chips。
          SizedBox(
            height: 44,
            child: Row(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final candidate in widget.table.columns)
                          if (candidate.id != null)
                            Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: AppChip(
                                label: candidate.name,
                                selected:
                                    candidate.id == widget.condition.fieldId,
                                onTap: () => widget.onChanged(
                                  (current) => current.fieldId == candidate.id
                                      ? current
                                      : _emptyCondition(candidate),
                                ),
                              ),
                            ),
                      ],
                    ),
                  ),
                ),
                AppPressable(
                  onTap: widget.onRemove,
                  semanticLabel: context.strings.removeCondition,
                  borderRadius: AppRadii.brMd,
                  child: SizedBox(
                    width: 40,
                    height: 44,
                    child: Icon(
                      LucideIcons.x,
                      size: 18,
                      color: c.labelSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
          // 操作选择（bool 仅 eq，不显示 chips）。
          if (type != DataFieldType.boolean) ...[
            const SizedBox(height: 4),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final op in rowFilterOpsFor(column))
                  AppChip(
                    label: rowFilterOpLabels[op]!,
                    selected: widget.condition.op == op,
                    onTap: () =>
                        widget.onChanged((current) => current.withOp(op)),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 10),
          _buildValueEditor(c, column),
        ],
      ),
    );
  }

  Widget _buildValueEditor(AppColors c, DataColumnDef column) {
    final type = column.fieldType;
    switch (type) {
      case DataFieldType.boolean:
        return Container(
          height: 44,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: c.fill1,
            borderRadius: AppRadii.brSm,
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  context.strings.value,
                  style: AppTextStyles.body.copyWith(color: c.labelPrimary),
                ),
              ),
              Switch(
                value: widget.condition.value == true,
                activeTrackColor: c.brand,
                onChanged: _setValue,
              ),
            ],
          ),
        );
      case DataFieldType.selection:
        return Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final option in column.enumOptions)
              AppChip(
                label: option,
                selected: widget.condition.value == option,
                onTap: () => _setValue(option),
              ),
          ],
        );
      case DataFieldType.date || DataFieldType.datetime:
        final raw = widget.condition.value is String
            ? widget.condition.value as String
            : null;
        final parsed = raw == null ? null : DateTime.tryParse(raw);
        final display = raw == null
            ? context.strings.chooseDate
            : (parsed == null
                  ? raw
                  : type == DataFieldType.datetime
                  ? formatDateTime(parsed.toLocal())
                  : formatDate(parsed));
        return Row(
          children: [
            Expanded(
              child: AppPressable(
                onTap: () =>
                    _pickDate(withTime: type == DataFieldType.datetime),
                semanticLabel: context.strings.chooseDate,
                borderRadius: AppRadii.brSm,
                child: Container(
                  height: 44,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    color: c.fill1,
                    borderRadius: AppRadii.brSm,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        LucideIcons.calendar,
                        size: 18,
                        color: c.labelSecondary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          display,
                          style: AppTextStyles.body.copyWith(
                            color: raw == null
                                ? c.labelTertiary
                                : c.labelPrimary,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (raw != null)
              AppPressable(
                onTap: () => _setValue(null),
                semanticLabel: context.strings.clearDate,
                borderRadius: BorderRadius.circular(24),
                child: SizedBox(
                  width: 44,
                  height: 44,
                  child: Icon(
                    LucideIcons.circleX,
                    size: 18,
                    color: c.labelSecondary,
                  ),
                ),
              ),
          ],
        );
      case DataFieldType.number || DataFieldType.money:
        final money = type == DataFieldType.money;
        return TextField(
          controller: _controller,
          keyboardType: const TextInputType.numberWithOptions(
            decimal: true,
            signed: true,
          ),
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'[0-9.\-]')),
          ],
          onChanged: _reportText,
          style: AppTextStyles.body.copyWith(color: c.labelPrimary),
          cursorColor: c.brand,
          decoration: InputDecoration(
            hintText: money
                ? context.strings.eGBackfillhint
                : (column.unit == null
                      ? context.strings.eG
                      : context.strings.eGBuildvalueeditor(
                          column.unit.toString(),
                        )),
            errorText: _error,
          ),
        );
      case DataFieldType.text:
        return TextField(
          controller: _controller,
          onChanged: _reportText,
          style: AppTextStyles.body.copyWith(color: c.labelPrimary),
          cursorColor: c.brand,
          decoration: InputDecoration(hintText: context.strings.enterText),
        );
    }
  }
}
