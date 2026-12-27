import 'package:towork/l10n/strings.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart' hide DataRow;
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/app_chip.dart';
import '../../../core/widgets/app_pressable.dart';
import '../../../core/widgets/app_sheet.dart';
import '../../../domain/data_tables/business_validation.dart';
import '../../../domain/models/models.dart';
import '../../../domain/workspace/workspace_commands.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_radii.dart';
import '../../../theme/app_text_styles.dart';
import 'formatters.dart';

part 'row_filter_date_picker.dart';
part 'row_filter_condition_card.dart';

/// 行级筛选条件（本地库 SQL 查询模式）。[fieldId] 是工作区字段 ID；
/// [value] 已按类型规范化——text/enum/date/datetime 为 String、bool 为 bool、
/// number/money 为十进制字符串（eq 用 canonical 形式）。
class RowFilterCondition {
  const RowFilterCondition({
    required this.fieldId,
    required this.op,
    this.value,
  });

  final String fieldId;

  /// eq | contains | gt | ge | lt | le（按字段类型受限，见 [rowFilterOpsFor]）。
  final String op;
  final Object? value;

  RowFilterCondition withOp(String op) =>
      RowFilterCondition(fieldId: fieldId, op: op, value: value);

  RowFilterCondition withValue(Object? value) =>
      RowFilterCondition(fieldId: fieldId, op: op, value: value);
}

/// 操作的中文名（面板展示用）。
Map<String, String> get rowFilterOpLabels => <String, String>{
  'eq': strings.equals,
  'contains': strings.containsRowFilterSheet,
  'gt': strings.greaterThan,
  'ge': strings.atLeast,
  'lt': strings.lessThan,
  'le': strings.atMost,
};

/// 与 sqlite_row_query 的校验保持一致：text/enum → eq|contains，
/// number/money/date/datetime → 区间比较，bool → 仅 eq。
List<String> rowFilterOpsFor(DataColumnDef column) =>
    switch (column.fieldType) {
      DataFieldType.text || DataFieldType.selection => const ['eq', 'contains'],
      DataFieldType.boolean => const ['eq'],
      _ => const ['eq', 'gt', 'ge', 'lt', 'le'],
    };

/// 数字/金额输入校验：空串视为未填（返回 null）；eq 要求 canonical 十进制
/// （金额不超过精度位小数），区间比较只要求能解析为有限数字。
String? validateRowFilterNumber(DataColumnDef column, String op, String text) {
  if (text.isEmpty) return null;
  final money = column.fieldType == DataFieldType.money;
  if (op == 'eq') {
    try {
      canonicalBusinessDecimal(text, scale: money ? column.scale : null);
      return null;
    } on WorkspaceFailure {
      return money
          ? strings.enterANumberWithUpToDecimal(column.scale)
          : strings.enterANumber;
    }
  }
  final parsed = double.tryParse(text);
  return parsed != null && parsed.isFinite ? null : strings.enterANumber;
}

/// 打开行筛选面板（风格同字段管理面板）。应用时回调完整条件；
/// 清除筛选同样走 [onApply]，只是回调空列表。
Future<void> showRowFilterSheet(
  BuildContext context, {
  required DataTableDef table,
  required List<RowFilterCondition> initialConditions,
  required ValueChanged<List<RowFilterCondition>> onApply,
}) {
  return AppSheet.show<void>(
    context,
    title: context.strings.filter,
    compactForKeyboard: true,
    child: ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * .75,
      ),
      child: _RowFilterSheet(
        table: table,
        initialConditions: initialConditions,
        onApply: onApply,
      ),
    ),
  );
}

class _RowFilterSheet extends StatefulWidget {
  const _RowFilterSheet({
    required this.table,
    required this.initialConditions,
    required this.onApply,
  });

  final DataTableDef table;
  final List<RowFilterCondition> initialConditions;
  final ValueChanged<List<RowFilterCondition>> onApply;

  @override
  State<_RowFilterSheet> createState() => _RowFilterSheetState();
}

// Identity follows the draft across removals. Apply each edit to the latest
// value, including when IME input and a chip tap arrive in the same frame.
class _FilterDraft {
  _FilterDraft(this.value);
  RowFilterCondition value;
}

RowFilterCondition _emptyCondition(DataColumnDef column) => RowFilterCondition(
  fieldId: column.id!,
  op: 'eq',
  value: column.fieldType == DataFieldType.boolean ? false : null,
);

typedef _ConditionEdit = RowFilterCondition Function(RowFilterCondition);

class _RowFilterSheetState extends State<_RowFilterSheet> {
  static const maxConditions = 4;

  late final _conditions = [
    for (final condition in widget.initialConditions)
      if (_columnOf(condition.fieldId) != null) _FilterDraft(condition),
  ];

  List<DataColumnDef> get _columns => [
    for (final column in widget.table.columns)
      if (column.id != null) column,
  ];

  DataColumnDef? _columnOf(String fieldId) {
    for (final column in _columns) {
      if (column.id == fieldId) return column;
    }
    return null;
  }

  void _addCondition() {
    if (_conditions.length >= maxConditions || _columns.isEmpty) return;
    final column = _columns.first;
    setState(() => _conditions.add(_FilterDraft(_emptyCondition(column))));
  }

  Future<void> _apply() async {
    final applied = <RowFilterCondition>[];
    for (final draft in _conditions) {
      final condition = draft.value;
      final column = _columnOf(condition.fieldId);
      if (column == null) continue;
      if (column.fieldType == DataFieldType.boolean) {
        applied.add(condition.withValue(condition.value == true));
        continue;
      }
      final value = condition.value;
      if (value is! String || value.trim().isEmpty) continue;
      final text = value.trim();
      if (column.fieldType == DataFieldType.number ||
          column.fieldType == DataFieldType.money) {
        if (validateRowFilterNumber(column, condition.op, text) != null) {
          // 面板内的输入校验已实时提示；这里兜底阻止提交。
          HapticFeedback.heavyImpact();
          return;
        }
        final money = column.fieldType == DataFieldType.money;
        applied.add(
          condition.withValue(
            condition.op == 'eq' && money
                ? canonicalBusinessDecimal(text, scale: column.scale)
                : condition.op == 'eq'
                ? canonicalBusinessDecimal(text)
                : text,
          ),
        );
        continue;
      }
      applied.add(condition.withValue(text));
    }
    widget.onApply(applied);
    Navigator.of(context).pop();
  }

  // -------------------------------------------------------------------------
  // 构建
  // -------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Flexible(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 4, bottom: 8),
                child: Text(
                  _conditions.isEmpty
                      ? context.strings.addUpToFourFieldConditions
                      : context.strings.conditions(_conditions.length),
                  style: AppTextStyles.caption.copyWith(color: c.labelTertiary),
                ),
              ),
              for (final draft in _conditions)
                _ConditionCard(
                  key: ObjectKey(draft),
                  table: widget.table,
                  condition: draft.value,
                  onChanged: (edit) =>
                      setState(() => draft.value = edit(draft.value)),
                  onRemove: () => setState(() => _conditions.remove(draft)),
                ),
              if (_columns.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    context.strings.noFilterableFieldsInThisTable,
                    style: AppTextStyles.body.copyWith(color: c.labelTertiary),
                  ),
                )
              else if (_conditions.length < maxConditions)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: AppButton(
                    label: context.strings.addCondition,
                    icon: LucideIcons.plus,
                    type: AppButtonType.secondary,
                    expand: true,
                    onPressed: _addCondition,
                  ),
                )
              else
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    context.strings.upToConditions(maxConditions),
                    style: AppTextStyles.caption.copyWith(
                      color: c.labelQuaternary,
                    ),
                  ),
                ),
              const SizedBox(height: 8),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: AppButton(
                  label: context.strings.clearFilters,
                  type: AppButtonType.ghost,
                  onPressed: () {
                    widget.onApply(const []);
                    Navigator.of(context).pop();
                  },
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: AppButton(
                  label: context.strings.applyFilters,
                  onPressed: _apply,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
