import 'package:towork/l10n/strings.dart';

import 'dart:ui' as ui show Gradient;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/widgets/app_avatar.dart';
import '../../../core/widgets/app_pressable.dart';
import '../../../core/widgets/glass_surface.dart';
import '../../../core/widgets/plush_edge.dart';
import '../../../core/membership/membership_badge.dart';
import '../../../core/widgets/work_mark.dart';
import '../../../domain/models/settings.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_text_styles.dart';
import '../../../theme/winter_home_palette.dart';
import '../../../theme/app_skin_theme.dart';

/// The sidebar uses the same local glass as the conversation header.
double _tint(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark ? .54 : .68;

/// Both widths of the desktop sidebar replace the phone's menu button.
class SidebarHomeToolbar extends StatelessWidget {
  const SidebarHomeToolbar({
    super.key,
    required this.child,
    this.expanded = false,
  });

  final Widget child;
  final bool expanded;

  @override
  Widget build(BuildContext context) {
    if (!PlushEdgeScope.referenceHomeOf(context) &&
        !AppSkinTheme.summerOf(context)) {
      return child;
    }
    return GlassSurface(
      key: const ValueKey('sidebar-home-toolbar'),
      homeSurface: HomeSurface.rail,
      radius: 24,
      padding: expanded
          ? const EdgeInsets.symmetric(horizontal: 6)
          : EdgeInsets.zero,
      child: child,
    );
  }
}

class SidebarHeader extends StatelessWidget {
  const SidebarHeader({
    super.key,
    required this.user,
    required this.desktop,
    required this.height,
    required this.onProfile,
    required this.onTier,
    required this.onNew,
    this.onCollapse,
    this.collapseFocus,
  });

  final UserProfile user;
  final bool desktop;
  final double height;
  final VoidCallback onProfile, onTier, onNew;
  final VoidCallback? onCollapse;
  final FocusNode? collapseFocus;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final felt = PlushEdgeScope.referenceHomeOf(context);
    final winter = desktop && felt;
    final darkWinter =
        winter && Theme.of(context).brightness == Brightness.dark;
    final tint = _tint(context);
    final controls = Row(
      children: [
        if (desktop) ...[
          WorkMark(
            size: winter ? 32 : 29,
            backgroundColor: darkWinter ? c.bgGround : null,
            foregroundColor: darkWinter ? c.labelPrimary : null,
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              'ToWork',
              style: AppTextStyles.subhead.copyWith(
                fontWeight: FontWeight.w600,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          IconButton(
            focusNode: collapseFocus,
            tooltip: context.strings.collapseSidebar,
            onPressed: onCollapse,
            icon: Icon(
              LucideIcons.panelLeftClose,
              size: 18,
              color: c.labelSecondary,
            ),
          ),
        ] else
          Expanded(
            child: LayoutBuilder(
              builder: (context, bounds) => Align(
                alignment: Alignment.centerLeft,
                child: GlassSurface(
                  key: const ValueKey('sidebar-profile'),
                  homeSurface: felt ? HomeSurface.rail : null,
                  radius: height / 2,
                  opacity: tint,
                  blur: 18,
                  elevated: false,
                  child: SizedBox(
                    height: height,
                    child: Padding(
                      padding: const EdgeInsets.only(left: 6, right: 8),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: AppPressable(
                              semanticLabel: context.strings.avatar,
                              onTap: onProfile,
                              borderRadius: BorderRadius.circular(height / 2),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  // On narrow phones reserve the space for
                                  // the name and the separate plan action.
                                  if (bounds.maxWidth >=
                                      MediaQuery.textScalerOf(context)
                                                  .scale(16) *
                                              5 +
                                          100) ...[
                                    AppAvatar(
                                      nickname: user.displayName(
                                        context.strings.defaultNickname,
                                      ),
                                      size: 30,
                                    ),
                                    const SizedBox(width: 7),
                                  ],
                                  Flexible(
                                    child: Text(
                                      user.displayName(
                                        context.strings.defaultNickname,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: AppTextStyles.body.copyWith(
                                        color: c.labelPrimary,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          ConstrainedBox(
                            constraints: BoxConstraints(
                              maxWidth: bounds.maxWidth * .56,
                            ),
                            // Let the badge size itself to its caption inside its
                            // existing 44-point hit target.
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                MembershipBadge(tier: user.tier, onTap: onTier),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        const SizedBox(width: 8),
        if (winter)
          IconButton(
            key: const ValueKey('sidebar-new-conversation'),
            tooltip: context.strings.newChatBuild,
            onPressed: onNew,
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
            icon: Icon(
              LucideIcons.messageCirclePlus,
              size: 21,
              color: c.labelPrimary,
            ),
          )
        else
          GlassIconButton(
            key: const ValueKey('sidebar-new-conversation'),
            homeSurface: felt ? HomeSurface.rail : null,
            icon: LucideIcons.messageCirclePlus,
            label: context.strings.newChatBuild,
            size: 44,
            iconSize: 20,
            opacity: tint,
            blur: 18,
            elevated: false,
            onTap: onNew,
          ),
      ],
    );
    return desktop
        ? SidebarHomeToolbar(expanded: true, child: controls)
        : controls;
  }
}

class SidebarCategoryHeader extends StatelessWidget {
  const SidebarCategoryHeader({
    super.key,
    required this.open,
    required this.sorting,
    required this.toggle,
    required this.onSort,
    this.sortFocus,
    required this.onCreate,
  });

  final bool open, sorting;
  final VoidCallback toggle, onCreate;
  final ValueChanged<bool> onSort;
  final FocusNode? sortFocus;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final labels = context.strings;
    final large = MediaQuery.textScalerOf(context).scale(14) > 19;
    const done = ValueKey('sidebar-sort-done');
    return Row(
      children: [
        Expanded(
          child: AppPressable(
            semanticLabel: open
                ? labels.collapseCategories
                : labels.expandCategories,
            onTap: toggle,
            child: ExcludeSemantics(
              child: Row(
                children: [
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      labels.category,
                      maxLines: large ? 2 : 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.footnote.copyWith(
                        color: c.labelSecondary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 5),
                  Icon(
                    open ? LucideIcons.chevronDown : LucideIcons.chevronRight,
                    size: 12,
                    color: c.labelTertiary,
                  ),
                ],
              ),
            ),
          ),
        ),
        if (!sorting)
          IconButton(
            focusNode: sortFocus,
            tooltip: labels.reorderCategoriesBuild,
            onPressed: open ? () => onSort(true) : null,
            icon: Icon(
              LucideIcons.arrowUpDown,
              size: 16,
              color: c.labelTertiary,
            ),
          )
        else if (large)
          IconButton(
            key: done,
            focusNode: sortFocus,
            tooltip: labels.complete,
            onPressed: () => onSort(false),
            icon: Icon(LucideIcons.check, size: 20, color: c.accentText),
          )
        else
          TextButton(
            key: done,
            focusNode: sortFocus,
            onPressed: () => onSort(false),
            child: Text(labels.complete),
          ),
        IconButton(
          tooltip: labels.newCategory,
          onPressed: onCreate,
          icon: Icon(LucideIcons.folderPlus, size: 16, color: c.labelTertiary),
        ),
      ],
    );
  }
}

class SidebarSearchBar extends StatelessWidget {
  const SidebarSearchBar({
    super.key,
    required this.desktop,
    required this.height,
    required this.onSearch,
    required this.onToggleTheme,
  });
  final bool desktop;
  final double height;
  final VoidCallback onSearch, onToggleTheme;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final tint = _tint(context);
    final winter = desktop && PlushEdgeScope.referenceHomeOf(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final palette = WinterHomePalette.of(context);
    final content = AppPressable(
      onTap: onSearch,
      borderRadius: BorderRadius.circular(height / 2),
      child: SizedBox(
        height: height,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(
            children: [
              Icon(
                LucideIcons.search,
                size: 17,
                color: winter ? palette.secondary : c.labelSecondary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  context.strings.search,
                  style: AppTextStyles.footnote.copyWith(
                    color: winter ? palette.secondary : c.labelSecondary,
                  ),
                ),
              ),
              if (desktop)
                Text(
                  '⌘ K',
                  style: AppTextStyles.caption.copyWith(
                    color: winter ? palette.secondary : c.labelTertiary,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    return Row(
      children: [
        Expanded(
          child: winter
              ? DecoratedBox(
                  key: const ValueKey('sidebar-search'),
                  decoration: BoxDecoration(
                    color: palette.searchBar,
                    borderRadius: BorderRadius.circular(height / 2),
                    boxShadow: dark
                        ? null
                        : [
                            BoxShadow(
                              color: palette.warmMarker.withValues(alpha: .10),
                              blurRadius: 8,
                              offset: const Offset(0, 2),
                            ),
                          ],
                  ),
                  child: content,
                )
              : GlassSurface(
                  key: const ValueKey('sidebar-search'),
                  radius: height / 2,
                  opacity: tint,
                  blur: 18,
                  child: content,
                ),
        ),
        if (!desktop) ...[
          const SizedBox(width: 8),
          GlassIconButton(
            icon: Theme.of(context).brightness == Brightness.dark
                ? LucideIcons.sun
                : LucideIcons.moon,
            label: context.strings.toggleLightOrDarkTheme,
            iconSize: 19,
            opacity: tint,
            blur: 18,
            onTap: onToggleTheme,
          ),
        ],
      ],
    );
  }
}

/// Softens only the ends of the scrolling list, before the glass is painted.
class SidebarEdgeFade extends CustomPainter {
  const SidebarEdgeFade({
    required this.color,
    required this.extent,
    required this.showTop,
  });
  final Color color;
  final double extent;
  final bool showTop;

  @override
  void paint(Canvas canvas, Size size) {
    final depth = extent.clamp(0.0, size.height / 2);
    if (depth <= 0) return;
    final colors = [
      color,
      color.withValues(alpha: .90),
      color.withValues(alpha: .45),
      color.withValues(alpha: 0),
    ];
    final paint = Paint();
    void fade(double start, double end) {
      paint.shader = ui.Gradient.linear(
        Offset(0, start),
        Offset(0, end),
        colors,
        const [0, .20, .60, 1],
      );
      canvas.drawRect(
        Rect.fromLTRB(
          0,
          start < end ? start : end,
          size.width,
          start < end ? end : start,
        ),
        paint,
      );
    }

    if (showTop) fade(0, depth);
    fade(size.height, size.height - depth);
  }

  @override
  bool shouldRepaint(SidebarEdgeFade old) =>
      old.color != color || old.extent != extent || old.showTop != showTop;
}
