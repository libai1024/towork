import 'package:flutter/material.dart';

import '../../../theme/app_spacing.dart';

/// Keep a complete label and value on the same line when space permits.
/// Long translations and large text move to their own line without clipping.
class ReportPair extends StatelessWidget {
  const ReportPair({
    super.key,
    required this.label,
    required this.value,
    this.leading,
    this.align = WrapAlignment.spaceBetween,
  });

  final Widget? leading;
  final Widget label;
  final Widget value;
  final WrapAlignment align;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: Wrap(
      alignment: align,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: AppSpacing.xs,
      runSpacing: AppSpacing.xxs,
      children: [
        if (leading == null)
          label
        else
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              leading!,
              const SizedBox(width: AppSpacing.xs),
              Flexible(child: label),
            ],
          ),
        value,
      ],
    ),
  );
}

/// Three or four values at normal scale, two per row on compact displays, and a
/// single column if even a pair would squeeze the values into individual digits.
class ReportMetricsLayout extends StatelessWidget {
  const ReportMetricsLayout({
    super.key,
    required this.children,
    this.cards = false,
    this.wideFirst = false,
  }) : assert(children.length == 4 || children.length == 3);

  final List<Widget> children;
  final bool cards;
  final bool wideFirst;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final em = MediaQuery.textScalerOf(context).scale(12);
      final width = constraints.maxWidth / em;
      final columns = children.length == 3
          ? (width >= 22 ? 3 : 1)
          : !cards && width >= (wideFirst ? 24 : 20)
          ? 4
          : width >= (cards ? 17 : 10)
          ? 2
          : 1;
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (int row = 0; row < children.length; row += columns) ...[
            if (row > 0) const SizedBox(height: AppSpacing.xs),
            if (columns == 1)
              SizedBox(width: double.infinity, child: children[row])
            else if (cards)
              IntrinsicHeight(child: _row(row, columns))
            else
              _row(row, columns),
          ],
        ],
      );
    },
  );

  Widget _row(int row, int columns) => Row(
    crossAxisAlignment: cards
        ? CrossAxisAlignment.stretch
        : CrossAxisAlignment.start,
    children: [
      for (int i = 0; i < columns; i++) ...[
        if (i > 0) const SizedBox(width: AppSpacing.xs),
        Expanded(
          flex: wideFirst && columns == 4 && i == 0 ? 2 : 1,
          child: children[row + i],
        ),
      ],
    ],
  );
}
