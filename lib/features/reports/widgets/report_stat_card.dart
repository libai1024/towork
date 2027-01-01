import 'package:flutter/material.dart';

import '../../../theme/app_colors.dart';
import '../../../theme/app_spacing.dart';
import '../../../theme/app_text_styles.dart';

/// 同一行的数字卡共享高度，说明可随系统字号换行。
class ReportStatCard extends StatelessWidget {
  const ReportStatCard({
    super.key,
    required this.value,
    required this.label,
    this.sub,
    this.emphasized = false,
  });

  final String value;
  final String label;
  final String? sub;
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.xs,
        vertical: AppSpacing.sm,
      ),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.separator, width: .5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: AppTextStyles.title1.copyWith(
              color: emphasized ? c.overdueForeground : c.labelPrimary,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            style: AppTextStyles.footnote.copyWith(color: c.labelPrimary),
          ),
          if (sub != null) ...[
            const SizedBox(height: 4),
            Text(
              sub!,
              style: AppTextStyles.caption.copyWith(color: c.labelSecondary),
            ),
          ],
        ],
      ),
    );
  }
}
