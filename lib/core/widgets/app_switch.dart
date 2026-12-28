import 'package:flutter/cupertino.dart';

import '../../theme/app_colors.dart';
import 'app_pressable.dart';

/// Cupertino-shaped switches remain consistent on the Android preview too.
class AppSwitch extends StatelessWidget {
  const AppSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    this.semanticLabel,
  });

  final bool value;

  /// 传 null 时渲染为禁用态（行级 enabled=false）。
  final ValueChanged<bool>? onChanged;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Semantics(
      label: semanticLabel,
      child: CupertinoSwitch(
        value: value,
        onChanged: onChanged,
        thumbColor: value ? c.onBrand : c.bgPrimary,
        activeTrackColor: c.brand,
        inactiveThumbColor: c.bgPrimary,
        inactiveTrackColor: c.fill3,
        applyTheme: false,
      ),
    );
  }
}

/// One named switch for assistive technologies and a single keyboard stop.
/// Keep the native switch interactive so its thumb can still be dragged.
class AppSwitchRow extends StatelessWidget {
  const AppSwitchRow({
    super.key,
    required this.label,
    required this.style,
    required this.value,
    required this.onChanged,
    this.minSize = 44,
    this.padding = EdgeInsets.zero,
  });

  final String label;
  final TextStyle style;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final double minSize;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final toggle = onChanged == null ? null : () => onChanged!(!value);
    return Semantics(
      container: true,
      excludeSemantics: true,
      label: label,
      toggled: value,
      enabled: toggle != null,
      onTap: toggle,
      child: AppPressable(
        minSize: minSize,
        onTap: toggle,
        child: Padding(
          padding: padding,
          child: Row(
            children: [
              Expanded(child: Text(label, style: style)),
              const SizedBox(width: 6),
              ExcludeFocus(
                child: AppSwitch(value: value, onChanged: onChanged),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
