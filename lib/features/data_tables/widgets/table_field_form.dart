import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/app_chip.dart';
import '../../../core/widgets/app_field_label.dart';
import '../../../domain/data_tables/business_validation.dart';
import '../../../domain/models/data_table.dart';
import '../../../domain/workspace/workspace_commands.dart';
import '../../../l10n/strings.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_radii.dart';
import '../../../theme/app_text_styles.dart';
import 'formatters.dart';
import 'repository_command.dart';
import '../../../core/widgets/sheet_form_guard.dart';

List<(String, String)> get _typeChoices => [
  (strings.text, 'text'),
  (strings.number, 'number'),
  (strings.currency, 'money'),
  (strings.date, 'date'),
  (strings.dateAndTime, 'datetime'),
  (strings.singleSelect, 'enum'),
  (strings.boolean, 'bool'),
];

/// New tables and existing tables use the same field definitions. Default
/// values apply only to visible, required fields with existing rows.
class TableFieldForm extends StatefulWidget {
  const TableFieldForm({
    super.key,
    required this.columns,
    required this.rowCount,
    required this.onSubmit,
    required this.onCancel,
  });

  final List<DataColumnDef> columns;
  final int rowCount;
  final Future<void> Function(DataColumnDef, String?) onSubmit;
  final VoidCallback onCancel;

  @override
  State<TableFieldForm> createState() => _TableFieldFormState();
}

class _TableFieldFormState extends State<TableFieldForm> {
  bool _saving = false;

  final _name = TextEditingController();
  final _options = TextEditingController();
  final _unit = TextEditingController();
  final _backfill = TextEditingController();
  String _type = 'text';
  bool _required = false;
  int _scale = 2;
  String? _nameError;
  String? _optionsError;
  String? _backfillError;

  @override
  void dispose() {
    _name.dispose();
    _options.dispose();
    _unit.dispose();
    _backfill.dispose();
    super.dispose();
  }

  String? _unitError;
  final _nameKey = GlobalKey();
  final _optionsKey = GlobalKey();
  final _unitKey = GlobalKey();
  final _backfillKey = GlobalKey();

  bool get _numeric => _type == 'number' || _type == 'money';
  bool get _needsBackfill => _required && widget.rowCount > 0;

  List<String> get _parsedOptions => [
    for (final part in _options.text.split(RegExp(r'[，,\n]')))
      if (part.trim().isNotEmpty) part.trim(),
  ];

  String get _backfillHint => switch (_type) {
    'bool' => 'true/false',
    'date' => '2026-09-24',
    'datetime' => '2026-09-24T12:00:00Z',
    'enum' =>
      _parsedOptions.isEmpty
          ? context.strings.enterOneOfTheOptions
          : context.strings.enterAnOptionEG(_parsedOptions.first),
    'number' => context.strings.eG,
    'money' => context.strings.eGBackfillhint,
    _ => context.strings.defaultForExistingRecords,
  };

  String? _validateOptions(String name, List<String> options) {
    final t = context.strings;
    if (_type != 'enum') return null;
    if (options.isEmpty) return t.provideAtLeastOneCommaSeparatedOption;
    if (options.length > BusinessTableLimits.options) {
      return t.tableOptionLimit(BusinessTableLimits.options);
    }
    if (options.toSet().length != options.length) {
      return t.optionsForMustBeUnique(name);
    }
    if (options.any((v) => v.length > BusinessTableLimits.optionLength)) {
      return t.tableOptionLength(BusinessTableLimits.optionLength);
    }
    return null;
  }

  ({String value, String? error}) _validatedBackfill(DataColumnDef field) {
    if (!_needsBackfill) return (value: '', error: null);
    final t = context.strings;
    final text = _backfill.text.trim();
    if (widget.rowCount >= WorkspaceCommand.maxActions) {
      return (
        value: '',
        error: t.tableBackfillLimit(WorkspaceCommand.maxActions - 1),
      );
    }
    if (text.isEmpty) {
      return (value: '', error: t.provideAValueForExistingRecordsBefore);
    }
    if (_numeric) return parseNumericCell(field, text);
    final error = switch (_type) {
      'enum' when !field.enumOptions.contains(text) => t.enterOneOfTheOptions,
      'bool' when !const {'true', 'false'}.contains(text) => _backfillHint,
      'text' when text.length > BusinessTableLimits.textLength =>
        t.tableInputTooLong(BusinessTableLimits.textLength),
      _ => null,
    };
    return (value: text, error: error);
  }

  Future<void> _submitAdd() async {
    if (_saving) return;
    final t = context.strings;
    final name = _name.text.trim();
    final options = _type == 'enum' ? _parsedOptions : <String>[];
    final unit = _numeric ? _unit.text.trim() : '';
    final field = DataColumnDef(
      name: name,
      type: _type,
      isRequired: _required,
      enumOptions: options,
      unit: unit.isEmpty ? null : unit,
      scale: _type == 'money' ? _scale : 2,
    );
    final backfill = _validatedBackfill(field);
    _nameError = switch (name) {
      '' => t.fieldNameIsRequired,
      _ when name.length > BusinessTableLimits.nameLength =>
        t.tableInputTooLong(BusinessTableLimits.nameLength),
      _ when widget.columns.any((column) => column.name == name) =>
        t.fieldNamesMustBeUnique,
      _ when widget.columns.length >= BusinessTableLimits.fields =>
        t.tableColumnLimit(BusinessTableLimits.fields),
      _ => null,
    };
    _optionsError = _validateOptions(name, options);
    _unitError = unit.length > BusinessTableLimits.unitLength
        ? t.tableInputTooLong(BusinessTableLimits.unitLength)
        : null;
    _backfillError = backfill.error;
    for (final (error, key) in [
      (_nameError, _nameKey),
      (_optionsError, _optionsKey),
      (_unitError, _unitKey),
      (_backfillError, _backfillKey),
    ]) {
      if (error == null) continue;
      HapticFeedback.heavyImpact();
      setState(() {});
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final target = key.currentContext;
        if (target != null) Scrollable.ensureVisible(target, alignment: 0.5);
      });
      return;
    }
    setState(() => _saving = true);
    await runDataCommand(
      context,
      () => widget.onSubmit(
        field,
        backfill.value.isEmpty ? null : backfill.value,
      ),
    );
    if (mounted) setState(() => _saving = false);
  }

  @override
  Widget build(BuildContext context) {
    return SheetFormGuard(
      isSaving: () => _saving,
      hasChanges: () =>
          _name.text.isNotEmpty ||
          _type != 'text' ||
          _required ||
          _options.text.isNotEmpty ||
          _unit.text.isNotEmpty ||
          _backfill.text.isNotEmpty ||
          _scale != 2,
      onClose: widget.onCancel,
      child: _buildAddForm(AppColors.of(context)),
    );
  }

  Widget _buildAddForm(AppColors c) {
    final rowCount = widget.rowCount;
    final isEnum = _type == 'enum';
    final isNumber = _type == 'number';
    final isMoney = _type == 'money';
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AppFieldLabel(
                  key: _nameKey,
                  label: context.strings.fieldNameBuildaddform,
                  child: TextField(
                    controller: _name,
                    enabled: !_saving,
                    autofocus: true,
                    textInputAction: TextInputAction.next,
                    onChanged: (_) {
                      if (_nameError != null) setState(() => _nameError = null);
                    },
                    style: AppTextStyles.body.copyWith(color: c.labelPrimary),
                    decoration: InputDecoration(
                      errorMaxLines: 4,
                      errorText: _nameError,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                _formLabel(c, context.strings.type),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final (label, value) in _typeChoices)
                      AppChip(
                        label: label,
                        selected: _type == value,
                        onTap: () => setState(() {
                          _type = value;
                          _optionsError = null;
                          _unitError = null;
                          _backfillError = null;
                        }),
                      ),
                  ],
                ),
                if (isEnum) ...[
                  const SizedBox(height: 10),
                  AppFieldLabel(
                    key: _optionsKey,
                    label: context.strings.options,
                    child: TextField(
                      controller: _options,
                      maxLines: 4,
                      minLines: 1,
                      enabled: !_saving,
                      onChanged: (_) => setState(() {
                        _optionsError = null;
                        _backfillError = null;
                      }),
                      style: AppTextStyles.body.copyWith(color: c.labelPrimary),
                      decoration: InputDecoration(
                        hintText: context.strings.tableOptionSeparators,
                        errorMaxLines: 4,
                        errorText: _optionsError,
                      ),
                    ),
                  ),
                  if (_optionsError == null && _parsedOptions.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      context.strings.optionsBuildaddform(
                        _parsedOptions.length,
                      ),
                      style: AppTextStyles.caption.copyWith(
                        color: c.labelTertiary,
                      ),
                    ),
                  ],
                ],
                if (isNumber || isMoney) ...[
                  const SizedBox(height: 10),
                  AppFieldLabel(
                    key: _unitKey,
                    label: context.strings.unitOptional,
                    child: TextField(
                      controller: _unit,
                      onChanged: (_) {
                        if (_unitError != null) {
                          setState(() => _unitError = null);
                        }
                      },
                      enabled: !_saving,
                      style: AppTextStyles.body.copyWith(color: c.labelPrimary),
                      decoration: InputDecoration(
                        hintText: context.strings.eGSharesMinutes,
                        errorMaxLines: 4,
                        errorText: _unitError,
                      ),
                    ),
                  ),
                ],
                if (isMoney) ...[
                  const SizedBox(height: 10),
                  _formLabel(c, context.strings.decimalPlaces),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final value in [0, 1, 2, 3, 4, 5, 6])
                        AppChip(
                          label: '$value',
                          selected: _scale == value,
                          onTap: () => setState(() {
                            _scale = value;
                            _backfillError = null;
                          }),
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: 10),
                Container(
                  constraints: const BoxConstraints(minHeight: 44),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    color: c.fill1,
                    borderRadius: AppRadii.brSm,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          context.strings.required,
                          style: AppTextStyles.body.copyWith(
                            color: c.labelPrimary,
                          ),
                        ),
                      ),
                      Switch(
                        value: _required,
                        activeTrackColor: c.brand,
                        onChanged: _saving
                            ? null
                            : (v) => setState(() {
                                _required = v;
                                _backfillError = null;
                              }),
                      ),
                    ],
                  ),
                ),
                if (_needsBackfill) ...[
                  const SizedBox(height: 10),
                  AppFieldLabel(
                    key: _backfillKey,
                    label: context.strings.setADefaultForExistingRecords,
                    child: TextField(
                      controller: _backfill,
                      keyboardType: _numeric
                          ? const TextInputType.numberWithOptions(
                              decimal: true,
                              signed: true,
                            )
                          : TextInputType.text,
                      enabled: !_saving,
                      onChanged: (_) {
                        if (_backfillError != null) {
                          setState(() => _backfillError = null);
                        }
                      },
                      style: AppTextStyles.body.copyWith(color: c.labelPrimary),
                      decoration: InputDecoration(
                        hintText: _backfillHint,
                        errorMaxLines: 4,
                        errorText: _backfillError,
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    context.strings.appliesToAllExistingRows(rowCount),
                    style: AppTextStyles.caption.copyWith(
                      color: c.labelTertiary,
                    ),
                  ),
                ],

                const SizedBox(height: 8),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: AppButton(
                  label: context.strings.cancel,
                  type: AppButtonType.ghost,
                  onPressed: _saving
                      ? null
                      : () => Navigator.of(context).maybePop(),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: AppButton(
                  label: context.strings.addBuild,
                  loading: _saving,
                  onPressed: _submitAdd,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _formLabel(AppColors c, String text) => Text(
    text,
    style: AppTextStyles.footnote.copyWith(color: c.labelSecondary),
  );
}
