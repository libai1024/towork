import 'package:flutter/widgets.dart';

import '../../../core/widgets/workspace_nav_bar.dart';
import '../../../l10n/strings.dart';

/// A blank cell is distinct from an explicit false in storage and filters.
class OptionalBooleanField extends StatelessWidget {
  const OptionalBooleanField({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final String? value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    const values = ['', 'true', 'false'];
    final selected = values.indexOf(value ?? '');
    return WorkspaceSegmentedControl(
      labels: [context.strings.notSet, context.strings.yes, context.strings.no],
      selectedIndex: selected,
      onChanged: (index) {
        if (index != selected) onChanged(values[index]);
      },
    );
  }
}
