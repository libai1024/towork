import 'package:towork/l10n/strings.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/widgets/glass_surface.dart';
import '../../../core/widgets/plush_edge.dart';
import '../../../theme/app_colors.dart';

class ChatHeader extends StatelessWidget {
  const ChatHeader({
    super.key,
    required this.desktop,
    required this.onMenu,
    required this.onSearch,
    required this.onOverview,
    required this.onNew,
    this.onOptions,
  });

  final bool desktop;
  final VoidCallback onMenu, onSearch, onOverview, onNew;
  final VoidCallback? onOptions;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final reference = PlushEdgeScope.referenceHomeOf(context);
    final winter = desktop && reference;
    const target = 44.0;
    final opacity = Theme.of(context).brightness == Brightness.dark ? .45 : .62;
    Widget action(
      IconData icon,
      String label,
      VoidCallback onTap,
    ) => IconButton(
      tooltip: label,
      onPressed: onTap,
      constraints: reference
          ? BoxConstraints.tightFor(width: winter ? 46 : target, height: target)
          : const BoxConstraints(minWidth: target, minHeight: target),
      icon: Icon(icon, size: reference ? 20 : 19, color: colors.labelPrimary),
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(16, winter ? 22 : 8, winter ? 22 : 16, 8),
      child: Row(
        children: [
          if (!desktop)
            GlassIconButton(
              key: const ValueKey('chat-header-menu'),
              winterSurface: reference ? WinterSurface.rail : null,
              size: 48,
              icon: LucideIcons.menu,
              iconSize: 20,
              label: context.strings.openMenu,
              onTap: onMenu,
              floatingRail: true,
              elevated: false,
              opacity: opacity,
              blur: 18,
            ),
          const Spacer(),
          GlassSurface(
            key: const ValueKey('chat-header-glass'),
            winterSurface: WinterSurface.rail,
            padding: winter
                ? const EdgeInsets.symmetric(horizontal: 10, vertical: 3)
                : reference
                ? const EdgeInsets.symmetric(horizontal: 5)
                : EdgeInsets.zero,
            radius: reference ? 25 : 24,
            floatingRail: true,
            elevated: false,
            opacity: opacity,
            blur: 18,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                action(
                  LucideIcons.search,
                  context.strings.searchChatsAndTasks,
                  onSearch,
                ),
                action(
                  LucideIcons.listTodo,
                  context.strings.openDailyOverview,
                  onOverview,
                ),
                action(
                  LucideIcons.squarePen,
                  context.strings.newChatBuild,
                  onNew,
                ),
                if (onOptions != null)
                  action(
                    LucideIcons.ellipsis,
                    context.strings.chatOptions,
                    onOptions!,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Fade the history itself, leaving the floating controls and their shadows
/// unmodified. Do not let a tap in the gap between the rails approve an
/// obscured action. The lower, transparent edge still passes gestures through.
class ChatHeaderFade extends StatelessWidget {
  const ChatHeaderFade({super.key, required this.desktop});
  final bool desktop;

  static double extent(bool winterDesktop) => winterDesktop ? 98 : 76;

  @override
  Widget build(BuildContext context) {
    final winter = desktop && PlushEdgeScope.referenceHomeOf(context);
    final ground = AppColors.of(context).bgGround;
    final contrast = MediaQuery.highContrastOf(context);
    return SizedBox(
      height: extent(winter),
      child: Stack(
        fit: StackFit.expand,
        children: [
          IgnorePointer(
            child: DecoratedBox(
              key: const ValueKey('chat-header-fade'),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    ground,
                    ground.withValues(alpha: contrast ? 1 : .96),
                    ground.withValues(alpha: contrast ? 1 : .80),
                    ground.withValues(alpha: 0),
                  ],
                  stops: const [0, .42, .69, 1],
                ),
              ),
            ),
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: winter ? 70 : 54,
            child: const AbsorbPointer(child: SizedBox.expand()),
          ),
        ],
      ),
    );
  }
}
