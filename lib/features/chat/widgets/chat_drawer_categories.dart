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
              Icon(
                icon,
                size: widget.desktop ? 18 : 20,
                color: muted ? c.labelSecondary : c.labelPrimary,
              ),
              SizedBox(width: widget.desktop ? 8 : 14),
            ],
            Expanded(
              child: Text(
                label,
                style: AppTextStyles.body.copyWith(
                  color: muted ? c.labelTertiary : c.labelPrimary,
                ),
                maxLines: widget.desktop ? 1 : null,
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

  Widget _destinations(AppColors c, Uri route, bool winter) {
    if (!widget.desktop) {
      return Column(
        key: const ValueKey('sidebar-destinations'),
        children: [
          for (final (icon, label, path) in workspaceEntries)
            _row(
              c,
              icon: icon,
              label: label,
              onTap: () => _go(path),
              selected: route.path.startsWith(path),
            ),
        ],
      );
    }
    final style = winter ? AppTextStyles.body : AppTextStyles.footnote;
    final size = MediaQuery.textScalerOf(context).scale(style.fontSize!);
    // Reserve two *scaled* lines plus the icon, gap and vertical breathing room.
    final extent = (winter ? 34 : 32) + (size * style.height!).ceil() * 2;
    return GridView.count(
      key: const ValueKey('sidebar-feature-grid'),
      padding: winter ? const EdgeInsets.only(top: 12) : EdgeInsets.zero,
      crossAxisCount: 3,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: winter ? 8 : 2,
      crossAxisSpacing: 4,
      mainAxisExtent: extent.toDouble(),
      children: [
        for (final (icon, label, path) in workspaceEntries)
          _feature(c, icon, label, path, route.path.startsWith(path)),
      ],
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
          color: selected
              ? c.fill2
              : winter
              ? Colors.transparent
              : c.bgSecondary,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 22,
              color: selected
                  ? c.labelPrimary
                  : winter
                  ? c.labelPrimary.withValues(alpha: .88)
                  : c.labelSecondary,
            ),
            const SizedBox(height: 6),
            Text(
              label,
              maxLines: 2,
              textAlign: TextAlign.center,
              overflow: TextOverflow.ellipsis,
              style: (winter ? AppTextStyles.body : AppTextStyles.footnote)
                  .copyWith(
                    color: selected
                        ? c.labelPrimary
                        : winter
                        ? WinterHomePalette.of(context).secondary
                        : c.labelPrimary,
                    fontWeight: winter ? FontWeight.w500 : null,
                  ),
            ),
          ],
        ),
      ),
    );
  }
}
