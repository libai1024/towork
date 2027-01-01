import 'package:flutter/cupertino.dart'
    show CupertinoDatePicker, CupertinoDatePickerMode;
import 'package:flutter/material.dart';

import '../../l10n/strings.dart';
import '../widgets/app_button.dart';
import '../widgets/app_sheet.dart';

/// Both creation and editing commit the wheel selection only on confirmation.
Future<DateTime?> pickTodoTime(BuildContext context, DateTime date) {
  final day = date.toLocal();
  var selection = day;
  return AppSheet.show<DateTime>(
    context,
    title: context.strings.setTime,
    child: Builder(
      builder: (sheet) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              height: 164,
              child: CupertinoDatePicker(
                mode: CupertinoDatePickerMode.time,
                use24hFormat:
                    Theme.of(sheet).platform != TargetPlatform.iOS ||
                    MediaQuery.alwaysUse24HourFormatOf(sheet),
                initialDateTime: day,
                onDateTimeChanged: (value) => selection = value,
              ),
            ),
            AppButton(
              label: context.strings.ok,
              onPressed: () => Navigator.pop(
                sheet,
                selection.hour == day.hour && selection.minute == day.minute
                    ? day
                    : DateTime(
                        day.year,
                        day.month,
                        day.day,
                        selection.hour,
                        selection.minute,
                      ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
