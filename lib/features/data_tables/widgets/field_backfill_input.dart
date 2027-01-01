import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/widgets/app_chip.dart';
import '../../../core/widgets/app_pressable.dart';
import '../../../domain/models/data_table.dart';
import '../../../l10n/strings.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_radii.dart';
import '../../../theme/app_text_styles.dart';
import 'field_editors.dart';
import 'formatters.dart';

/// Values are drafts until the parent commits the field and all rows together.
/// An unanswered boolean is distinct from an explicit false.
class FieldBackfillInput extends StatelessWidget {
  const FieldBackfillInput({
    super.key,
    required this.field,
    required this.controller,
    required this.error,
    required this.enabled,
    required this.onChanged,
  });

  final DataColumnDef field;
  final TextEditingController controller;
  final String? error;
  final bool enabled;
  final VoidCallback onChanged;

  void _choose(String raw) {
    FocusManager.instance.primaryFocus?.unfocus();
    controller.text = raw;
    onChanged();
  }

  Future<void> _pick(BuildContext context) async {
    FocusScope.of(context).unfocus();
    final raw = await showFieldEditor(
      context,
      column: field.copyWith(
        name: context.strings.setADefaultForExistingRecords,
      ),
      current: controller.text.isEmpty ? null : controller.text,
    );
    if (context.mounted && raw != null) _choose(raw);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.strings;
    final c = AppColors.of(context);
    final type = field.fieldType;
    if (type == DataFieldType.text || isNumericColumn(field)) {
      return TextField(
        controller: controller,
        enabled: enabled,
        keyboardType: isNumericColumn(field)
            ? const TextInputType.numberWithOptions(decimal: true, signed: true)
            : TextInputType.text,
        onChanged: (_) {
          if (error != null) onChanged();
        },
        onTapOutside: (_) => FocusScope.of(context).unfocus(),
        style: AppTextStyles.body.copyWith(color: c.labelPrimary),
        decoration: InputDecoration(
          hintText: switch (type) {
            DataFieldType.number => t.eG,
            DataFieldType.money => t.eGBackfillhint,
            _ => t.defaultForExistingRecords,
          },
          errorMaxLines: 4,
          errorText: error,
        ),
      );
    }

    final options = type == DataFieldType.boolean
        ? const ['true', 'false']
        : field.enumOptions;
    final inline =
        type == DataFieldType.boolean || showInlineChoices(context, options);
    final value = formatCellValue(field, controller.text);
    final hint = switch (type) {
      DataFieldType.date => t.chooseDate,
      DataFieldType.datetime => t.chooseDateAndTime,
      _ => t.selectLabel(t.options),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (inline)
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final option in options)
                Semantics(
                  container: true,
                  inMutuallyExclusiveGroup: true,
                  child: AppChip(
                    label: formatCellValue(field, option),
                    selected: controller.text == option,
                    onTap: enabled ? () => _choose(option) : null,
                  ),
                ),
            ],
          )
        else
          AppPressable(
            key: const ValueKey('field-default-picker'),
            onTap: enabled ? () => _pick(context) : null,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: c.fill1,
                borderRadius: AppRadii.brSm,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      value.isEmpty ? hint : value,
                      style: AppTextStyles.body.copyWith(
                        color: value.isEmpty
                            ? c.labelSecondary
                            : c.labelPrimary,
                      ),
                    ),
                  ),
                  if (enabled)
                    Icon(
                      type == DataFieldType.selection
                          ? LucideIcons.chevronsUpDown
                          : LucideIcons.calendarDays,
                      size: 17,
                      color: c.labelSecondary,
                    ),
                ],
              ),
            ),
          ),
        if (error != null)
          Semantics(
            liveRegion: true,
            child: Text(
              error!,
              style: AppTextStyles.footnote.copyWith(
                color: c.overdueForeground,
              ),
            ),
          ),
      ],
    );
  }
}
