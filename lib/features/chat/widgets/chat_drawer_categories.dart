part of 'chat_drawer.dart';

extension _ChatDrawerCategories on _ChatDrawerState {
  BorderRadius get _badgeRadius => BorderRadius.circular(
    widget.desktop && PlushEdgeScope.referenceHomeOf(context) ? 14 : 8,
  );

  Widget _row(
    AppColors c, {
    IconData? icon,
    required String label,
    required VoidCallback onTap,
    bool selected = false,
    bool muted = false,
    String? trailing,
  }) {
    final winter = PlushEdgeScope.referenceHomeOf(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final palette = WinterHomePalette.of(context);
    return AppPressable(
      semanticLabel: label,
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Container(
        constraints: BoxConstraints(minHeight: widget.desktop ? 44 : 48),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? (winter ? palette.selected : c.fill1) : null,
          boxShadow: selected && winter && !dark
              ? [
                  BoxShadow(
                    color: palette.warmMarker.withValues(alpha: .16),
                    blurRadius: 8,
                    spreadRadius: -1,
                    offset: const Offset(0, 2),
                  ),
                ]
              : null,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: [
            if (icon != null) ...[
              Icon(icon, size: 18, color: c.labelSecondary),
              const SizedBox(width: 8),
            ],
            Expanded(
              child: Text(
                label,
                style: AppTextStyles.body.copyWith(
                  color: muted ? c.labelTertiary : c.labelPrimary,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (trailing != null)
              Text(
                trailing,
                style: AppTextStyles.caption.copyWith(color: c.labelTertiary),
              ),
          ],
        ),
      ),
    );
  }

  String _group(DateTime date) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final days = today
        .difference(DateTime(date.year, date.month, date.day))
        .inDays;
    return days <= 0
        ? context.strings.today
        : days == 1
        ? context.strings.yesterdayGroup
        : days < 7
        ? context.strings.lastDays
        : context.strings.earlier;
  }

  Widget _feature(
    AppColors c,
    IconData icon,
    String label,
    String path,
    bool selected,
  ) {
    final winter = widget.desktop && PlushEdgeScope.referenceHomeOf(context);
    return AppPressable(
      semanticLabel: label,
      borderRadius: BorderRadius.circular(10),
      onTap: () => _go(path),
      child: Container(
        decoration: BoxDecoration(
          color: selected ? c.fill2 : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 21,
              color: selected
                  ? c.labelPrimary
                  : winter
                  ? c.labelPrimary.withValues(alpha: .88)
                  : c.labelSecondary,
            ),
            const SizedBox(height: 7),
            Text(
              label,
              maxLines: 2,
              textAlign: TextAlign.center,
              overflow: TextOverflow.ellipsis,
              style: (winter ? AppTextStyles.body : AppTextStyles.caption)
                  .copyWith(
                    color: selected
                        ? c.labelPrimary
                        : winter
                        ? WinterHomePalette.of(context).secondary
                        : c.labelSecondary,
                    fontWeight: winter ? FontWeight.w500 : null,
                  ),
            ),
          ],
        ),
      ),
    );
  }
}
