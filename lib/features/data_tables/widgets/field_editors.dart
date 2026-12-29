import 'package:towork/l10n/strings.dart';

import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/app_chip.dart';
import '../../../core/widgets/app_pressable.dart';
import '../../../core/widgets/app_sheet.dart';
import '../../../domain/data_tables/business_validation.dart';
import '../../../domain/models/models.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_text_styles.dart';
import 'formatters.dart';
import 'repository_command.dart';
import '../../../core/widgets/sheet_form_guard.dart';

part 'text_cell_editor.dart';

/// 按字段类型分派的单元格编辑器（07-data-tables.md §3.3）。
/// 返回值：null = 取消；'' = 清除该字段；其他 = 新值（原始字符串）。
/// bool 类型不走这里，在行详情内直接 Switch 即时保存。
Future<String?> showFieldEditor(
  BuildContext context, {
  required DataColumnDef column,
  String? current,
  bool editingName = false,
  FutureOr<void> Function(String)? onSave,
}) {
  final editor = switch (column.fieldType) {
    DataFieldType.number || DataFieldType.money => _NumberEditorSheet(
      column: column,
      current: current,
      money: column.fieldType == DataFieldType.money,
      onSave: onSave,
    ),
    DataFieldType.date || DataFieldType.datetime => _DateEditorSheet(
      current: current,
      withTime: column.fieldType == DataFieldType.datetime,
      canClear: !column.isRequired,
      onSave: onSave,
    ),
    DataFieldType.selection => _EnumEditorSheet(
      column: column,
      current: current,
      onSave: onSave,
    ),
    DataFieldType.text || DataFieldType.boolean => _TextEditorSheet(
      current: current,
      onSave: onSave,
      editingName: editingName,
    ),
  };
  return AppSheet.show<String>(
    context,
    title: column.name,
    guarded: true,
    compactForKeyboard: true,
    child: _SavingEditor(child: SingleChildScrollView(child: editor)),
  );
}

class _SavingEditor extends StatefulWidget {
  const _SavingEditor({required this.child});
  final Widget child;
  @override
  State<_SavingEditor> createState() => _SavingEditorState();
}

class _SavingEditorState extends State<_SavingEditor> {
  bool busy = false;
  bool edited = false;
  Future<void> save(
    String value,
    FutureOr<void> Function(String)? callback,
  ) async {
    if (busy || ModalRoute.of(context)?.isCurrent != true) return;
    setState(() => busy = true);
    final saved = await runDataCommand(context, () async {
      await callback?.call(value);
    });
    if (!mounted) return;
    setState(() => busy = false);
    if (saved) Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) => SheetFormGuard(
    isSaving: () => busy,
    hasChanges: () => edited,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (busy) const LinearProgressIndicator(),
        Flexible(child: widget.child),
      ],
    ),
  );
}

// ---------------------------------------------------------------------------
// number / money：数值输入，数字键盘，¥ 前缀 / unit 后缀
// ---------------------------------------------------------------------------

class _NumberEditorSheet extends StatefulWidget {
  const _NumberEditorSheet({
    required this.column,
    this.current,
    required this.money,
    this.onSave,
  });

  final DataColumnDef column;
  final String? current;
  final FutureOr<void> Function(String)? onSave;
  final bool money;

  @override
  State<_NumberEditorSheet> createState() => _NumberEditorSheetState();
}

class _NumberEditorSheetState extends State<_NumberEditorSheet> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.current,
  );
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _save() {
    final parsed = parseNumericCell(widget.column, _controller.text);
    final error = parsed.value.isEmpty && widget.column.isRequired
        ? context.strings.required
        : parsed.error;
    if (error != null) {
      setState(() => _error = error);
      HapticFeedback.heavyImpact();
      return;
    }
    _saveField(context, parsed.value, widget.onSave);
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final unit = widget.money ? '¥' : widget.column.unit;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _controller,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(
              decimal: true,
              signed: true,
            ),
            style: tabularStyle(
              AppTextStyles.body.copyWith(color: c.labelPrimary),
            ),
            decoration: InputDecoration(
              hintText: '0',
              prefixText: widget.money ? '¥ ' : null,
              suffixText: widget.money ? null : unit,
              errorText: _error,
              errorMaxLines: 3,
            ),
            onChanged: (value) {
              _markChanged(context, value != (widget.current ?? ''));
              if (_error != null) setState(() => _error = null);
            },
            onSubmitted: (_) => _save(),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              AppButton(
                label: context.strings.cancel,
                type: AppButtonType.ghost,
                onPressed: () => Navigator.of(context).maybePop(),
              ),
              const Spacer(),
              AppButton(label: context.strings.save, onPressed: _save),
            ],
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// date / datetime：快捷 chip + 系统滚轮选择器
// ---------------------------------------------------------------------------

class _DateEditorSheet extends StatefulWidget {
  const _DateEditorSheet({
    this.current,
    required this.withTime,
    required this.canClear,
    this.onSave,
  });
  final bool canClear;

  final String? current;
  final FutureOr<void> Function(String)? onSave;
  final bool withTime;

  @override
  State<_DateEditorSheet> createState() => _DateEditorSheetState();
}

class _DateEditorSheetState extends State<_DateEditorSheet> {
  late final DateTime _initial = _parse(widget.current) ?? _currentMinute();

  static DateTime _currentMinute() {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day, now.hour, now.minute);
  }

  late DateTime _selected = _initial;
  int _preset = 0;
  void _select(DateTime value) {
    _selected = value;
    _markChanged(context, value != _initial);
  }

  static DateTime? _parse(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    return DateTime.tryParse(raw.replaceAll(' ', 'T'))?.toLocal();
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    var toMonday = (DateTime.monday + 7 - today.weekday) % 7;
    if (toMonday == 0) toMonday = 7;
    final nextMonday = DateTime(now.year, now.month, now.day + toMonday);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final (label, day) in [
                  (context.strings.today, today),
                  (
                    context.strings.tomorrow,
                    DateTime(now.year, now.month, now.day + 1),
                  ),
                  (context.strings.nextMonday, nextMonday),
                ])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: AppChip(
                      label: label,
                      onTap: () => setState(() {
                        _preset++;
                        _select(
                          DateTime(
                            day.year,
                            day.month,
                            day.day,
                            _selected.hour,
                            _selected.minute,
                          ),
                        );
                      }),
                    ),
                  ),
                if (widget.canClear)
                  AppChip(
                    label: context.strings.clear,
                    onTap: () => _saveField(context, '', widget.onSave),
                  ),
              ],
            ),
          ),
          SizedBox(
            height: 180,
            child: CupertinoDatePicker(
              key: ValueKey(_preset),
              mode: widget.withTime
                  ? CupertinoDatePickerMode.dateAndTime
                  : CupertinoDatePickerMode.date,
              initialDateTime: _selected,
              use24hFormat:
                  Theme.of(context).platform != TargetPlatform.iOS ||
                  MediaQuery.alwaysUse24HourFormatOf(context),
              onDateTimeChanged: _select,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              AppButton(
                label: context.strings.cancel,
                type: AppButtonType.ghost,
                onPressed: () => Navigator.of(context).maybePop(),
              ),
              const Spacer(),
              AppButton(
                label: context.strings.save,
                onPressed: () => _saveField(
                  context,
                  widget.current != null && _parse(widget.current) == _selected
                      ? widget.current!
                      : widget.withTime
                      ? _selected.toUtc().toIso8601String()
                      : formatDate(_selected),
                  widget.onSave,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 单选项较少且能完整显示时使用胶囊，否则用可换行的列表。
// ---------------------------------------------------------------------------

bool showInlineChoices(BuildContext context, List<String> options) =>
    options.isNotEmpty &&
    options.length <= 5 &&
    options.every(
      (s) =>
          s.runes.length <= 12 &&
          s.runes.length *
                  MediaQuery.textScalerOf(context)
                      .scale(AppTextStyles.footnote.fontSize!) <=
              MediaQuery.sizeOf(context).width - 96,
    );

class _EnumEditorSheet extends StatelessWidget {
  const _EnumEditorSheet({required this.column, this.current, this.onSave});

  final DataColumnDef column;
  final String? current;
  final FutureOr<void> Function(String)? onSave;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final options = column.enumOptions;
    final canClear = !column.isRequired && (current?.isNotEmpty ?? false);
    final clear = AppButton(
      label: context.strings.clear,
      type: AppButtonType.ghost,
      icon: LucideIcons.circleX,
      onPressed: () => _saveField(context, '', onSave),
    );
    if (showInlineChoices(context, options)) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final option in options)
              AppChip(
                label: option,
                height: 32,
                selected: option == current,
                onTap: () => _saveField(context, option, onSave),
              ),
            if (canClear) clear,
          ],
        ),
      );
    }
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.5,
      ),
      child: ListView.builder(
        shrinkWrap: true,
        itemCount: options.length + (canClear ? 1 : 0),
        itemBuilder: (context, i) {
          if (canClear && i == 0) {
            return Align(alignment: Alignment.centerLeft, child: clear);
          }
          final option = options[canClear ? i - 1 : i];
          final selected = option == current;
          return Semantics(
            container: true,
            selected: selected,
            inMutuallyExclusiveGroup: true,
            child: AppPressable(
              onTap: () => _saveField(context, option, onSave),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          option,
                          style: AppTextStyles.body.copyWith(
                            color: c.labelPrimary,
                            fontWeight: selected
                                ? FontWeight.w600
                                : FontWeight.w400,
                          ),
                        ),
                      ),
                      if (selected)
                        Icon(LucideIcons.check, size: 18, color: c.brand),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

void _markChanged(BuildContext context, bool changed) {
  context.findAncestorStateOfType<_SavingEditorState>()!.edited = changed;
}

Future<void> _saveField(
  BuildContext context,
  String value,
  FutureOr<void> Function(String)? onSave,
) => context.findAncestorStateOfType<_SavingEditorState>()!.save(value, onSave);
