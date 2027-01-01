import 'package:flutter/material.dart';
import 'package:towork/l10n/strings.dart';

import '../../domain/models/todo.dart';
import '../../domain/recurrence/recurrence_rule.dart';
import '../../domain/recurrence/recurrence_schedule.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_text_styles.dart';
import '../widgets/app_button.dart';
import '../widgets/app_chip.dart';
import '../widgets/app_sheet.dart';
import 'recurrence_preview.dart';
import 'todo_editor_controls.dart';
import 'todo_utils.dart';

typedef CreateRepeatSelection = ({
  String? rule,
  String timezone,
  DateTime? dueAt,
});

Future<CreateRepeatSelection?> showCreateTodoRepeatSheet(
  BuildContext context, {
  required String? initialRule,
  required String initialTimezone,
  required DateTime? currentDueAt,
  required DateTime now,
}) => AppSheet.show<CreateRepeatSelection>(
  context,
  title: context.strings.repeat,
  child: _CreateTodoRepeatSheet(
    initialRule: initialRule,
    initialTimezone: initialTimezone,
    currentDueAt: currentDueAt,
    now: now,
  ),
);

class _CreateTodoRepeatSheet extends StatefulWidget {
  const _CreateTodoRepeatSheet({
    required this.initialRule,
    required this.initialTimezone,
    required this.currentDueAt,
    required this.now,
  });

  final String? initialRule;
  final String initialTimezone;
  final DateTime? currentDueAt;
  final DateTime now;

  @override
  State<_CreateTodoRepeatSheet> createState() => _CreateTodoRepeatSheetState();
}

class _CreateTodoRepeatSheetState extends State<_CreateTodoRepeatSheet> {
  late bool _enabled;
  late RepeatSpec _spec;
  late String _timezone;

  @override
  void initState() {
    super.initState();
    _timezone = widget.initialTimezone;
    final refDate = (widget.currentDueAt ?? widget.now).toLocal();
    if (widget.initialRule != null) {
      _enabled = true;
      _spec =
          RepeatSpec.fromRrule(widget.initialRule!) ??
          RepeatSpec(
            freq: RepeatFreq.monthly,
            monthDay: refDate.day,
            weekdays: {refDate.weekday},
          );
    } else {
      _enabled = false;
      _spec = RepeatSpec(
        freq: RepeatFreq.monthly,
        monthDay: refDate.day,
        monthlyWeekday: refDate.weekday,
        weekdays: {refDate.weekday},
      );
    }
  }

  DateTime _previewAnchor() {
    final base = widget.currentDueAt ?? defaultTodoDeadline(widget.now);
    final parsed = RecurrenceRule.tryParse(_spec.toRrule());
    if (parsed == null) return base;
    return RecurrenceSchedule.alignAnchor(
      rule: parsed,
      reference: base,
      now: widget.now,
      timezone: _timezone,
    ).toLocal();
  }

  void _confirm() {
    if (!_enabled) {
      AppSheet.finish<CreateRepeatSelection>(context, (
        rule: null,
        timezone: _timezone,
        dueAt: widget.currentDueAt,
      ));
      return;
    }
    final rule = _spec.toRrule();
    AppSheet.finish<CreateRepeatSelection>(context, (
      rule: rule,
      timezone: _timezone,
      dueAt: _previewAnchor(),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final s = context.strings;
    final unit = switch (_spec.freq) {
      RepeatFreq.daily => s.days,
      RepeatFreq.weekly => s.week,
      RepeatFreq.monthly => s.month,
      RepeatFreq.yearly => s.year,
    };
    final anchor = _enabled ? _previewAnchor() : widget.currentDueAt;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              AppChip(
                label: s.doesNotRepeat,
                selected: !_enabled,
                onTap: () => setState(() => _enabled = false),
              ),
              for (final (label, freq) in [
                (s.dailyBuild, RepeatFreq.daily),
                (s.weeklyBuild, RepeatFreq.weekly),
                (s.monthlyBuild, RepeatFreq.monthly),
                (s.yearly, RepeatFreq.yearly),
              ])
                AppChip(
                  label: label,
                  selected: _enabled && _spec.freq == freq,
                  onTap: () => setState(() {
                    _enabled = true;
                    _spec.freq = freq;
                  }),
                ),
            ],
          ),
          if (_enabled) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  s.every,
                  style: AppTextStyles.body.copyWith(color: c.labelSecondary),
                ),
                TodoEditorStepper(
                  label: s.repeatInterval,
                  value: _spec.interval,
                  min: 1,
                  max: 99,
                  onChanged: (v) => setState(() => _spec.interval = v),
                ),
                Text(
                  unit,
                  style: AppTextStyles.body.copyWith(color: c.labelSecondary),
                ),
              ],
            ),
            if (_spec.freq == RepeatFreq.weekly) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (var d = 1; d <= 7; d++)
                    AppChip(
                      label: RepeatSpec.weekdayNames[d - 1],
                      selected: _spec.weekdays.contains(d),
                      onTap: () => setState(() {
                        if (_spec.weekdays.contains(d)) {
                          if (_spec.weekdays.length > 1) {
                            _spec.weekdays.remove(d);
                          }
                        } else {
                          _spec.weekdays.add(d);
                        }
                      }),
                    ),
                ],
              ),
            ],
            if (_spec.freq == RepeatFreq.monthly) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final (label, mode) in [
                    (s.routineModeSpecificDay, MonthlyRepeatMode.dayOfMonth),
                    (s.routineModeMonthEnd, MonthlyRepeatMode.monthEnd),
                    (s.routineModeLastWorkday, MonthlyRepeatMode.lastWorkday),
                    (s.routineModeNthWeekday, MonthlyRepeatMode.nthWeekday),
                  ])
                    AppChip(
                      label: label,
                      selected: _spec.monthlyMode == mode,
                      onTap: () => setState(() {
                        _spec.monthlyMode = mode;
                        if (mode == MonthlyRepeatMode.monthEnd) {
                          _spec.monthDay = 31;
                        }
                      }),
                    ),
                ],
              ),
              if (_spec.monthlyMode == MonthlyRepeatMode.dayOfMonth) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      s.monthlyDayPrefix,
                      style: AppTextStyles.footnote.copyWith(
                        color: c.labelSecondary,
                      ),
                    ),
                    TodoEditorStepper(
                      label: s.dayOfMonth,
                      value: _spec.monthDay,
                      min: 1,
                      max: 31,
                      onChanged: (v) => setState(() => _spec.monthDay = v),
                    ),
                    if (s.monthlyDaySuffix.isNotEmpty)
                      Text(
                        s.monthlyDaySuffix,
                        style: AppTextStyles.body.copyWith(
                          color: c.labelSecondary,
                        ),
                      ),
                  ],
                ),
              ],
              if (_spec.monthlyMode == MonthlyRepeatMode.nthWeekday) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    for (final ord in RepeatSpec.supportedOrdinals)
                      AppChip(
                        label: RepeatSpec.ordinalLabel(ord),
                        selected: _spec.monthlyOrdinal == ord,
                        onTap: () => setState(() => _spec.monthlyOrdinal = ord),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    for (var d = 1; d <= 7; d++)
                      AppChip(
                        label: RepeatSpec.weekdayNames[d - 1],
                        selected: _spec.monthlyWeekday == d,
                        onTap: () => setState(() => _spec.monthlyWeekday = d),
                      ),
                  ],
                ),
              ],
            ],
            const SizedBox(height: 12),
            Text(
              _spec.summary(),
              style: AppTextStyles.footnote.copyWith(color: c.labelPrimary),
            ),
            const SizedBox(height: 8),
            RecurrencePreview(
              rule: _spec.toRrule(),
              anchor: anchor,
              timezone: _timezone,
              includeAnchor: true,
            ),
          ],
          const SizedBox(height: 16),
          AppButton(
            key: const ValueKey('todo-create-repeat-confirm'),
            label: s.complete,
            expand: true,
            onPressed: _confirm,
          ),
        ],
      ),
    );
  }
}
