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
            if (trailing != null) ...[
              const SizedBox(width: 6),
              Text(
                trailing,
                style: AppTextStyles.caption.copyWith(color: c.accentText),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _featureGrid(AppColors c, Uri route, bool winter) {
    final style = winter ? AppTextStyles.body : AppTextStyles.caption;
    final size = MediaQuery.textScalerOf(context).scale(style.fontSize!);
    // Reserve two *scaled* lines plus the icon, gap and vertical breathing room.
    final extent = (winter ? 34 : 32) + (size * style.height!).ceil() * 2;
    return LayoutBuilder(
      builder: (context, bounds) => GridView.count(
        key: const ValueKey('sidebar-feature-grid'),
        padding: winter ? const EdgeInsets.only(top: 12) : EdgeInsets.zero,
        crossAxisCount: !widget.desktop && bounds.maxWidth / 3 < size * 4
            ? 2
            : 3,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: winter ? 8 : 4,
        crossAxisSpacing: 4,
        mainAxisExtent: extent.toDouble(),
        children: [
          for (final (icon, label, path) in workspaceEntries)
            _feature(c, icon, label, path, route.path.startsWith(path)),
        ],
      ),
    );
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
