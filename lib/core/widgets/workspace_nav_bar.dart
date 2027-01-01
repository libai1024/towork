import 'package:towork/l10n/strings.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../theme/app_colors.dart';
import '../../theme/app_radii.dart';
import '../../theme/app_text_styles.dart';
import 'app_pressable.dart';
import 'app_inline_input.dart';
import 'glass_surface.dart';

/// Floating navigation sits above content without enclosing the content in glass.
class WorkspaceNavBar extends StatelessWidget {
  const WorkspaceNavBar({
    super.key,
    required this.title,
    required this.onBack,
    this.backLabel,
    this.actions = const [],
  });

  final String title;
  final VoidCallback onBack;
  final String? backLabel;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final ios = Theme.of(context).platform == TargetPlatform.iOS;
    final route = ModalRoute.of(context);
    final close = ios && route is PageRoute && route.fullscreenDialog;
    final label =
        backLabel ?? (close ? context.strings.close : context.strings.back);
    final android = Theme.of(context).platform == TargetPlatform.android;
    final back = android
        ? Tooltip(
            message: label,
            excludeFromSemantics: true,
            child: AppPressable(
              minSize: 48,
              semanticLabel: label,
              onTap: onBack,
              borderRadius: AppRadii.brFull,
              child: Center(
                widthFactor: 1,
                heightFactor: 1,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: AppColors.of(context).bgPrimary,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Icon(
                      LucideIcons.arrowLeft,
                      size: 20,
                      color: AppColors.of(context).labelPrimary,
                    ),
                  ),
                ),
              ),
            ),
          )
        : GlassIconButton(
            icon: close
                ? CupertinoIcons.xmark
                : ios
                ? CupertinoIcons.back
                : LucideIcons.chevronLeft,
            iconSize: ios ? 22 : 20,
            elevated: false,
            label: label,
            onTap: onBack,
          );
    // A landscape keyboard may leave only one toolbar row visible.
    final short =
        MediaQuery.sizeOf(context).height -
                MediaQuery.viewInsetsOf(context).bottom <
            240 ||
        MediaQuery.sizeOf(context).height < 400;
    final large = !short && MediaQuery.textScalerOf(context).scale(17) > 23;
    final heading = Semantics(
      header: true,
      child: Text(
        title,
        textAlign: !large && (android || ios)
            ? TextAlign.center
            : TextAlign.start,
        maxLines: large || android && !short ? 2 : 1,
        overflow: TextOverflow.ellipsis,
        style: AppTextStyles.title3.copyWith(
          fontSize: android && !large ? 17 : null,
          color: AppColors.of(context).labelPrimary,
        ),
      ),
    );
    final trailing = [
      for (final action in actions) ...[const SizedBox(width: 6), action],
    ];
    // Keep short titles on the screen centre, even with unequal tool groups.
    // At accessibility sizes the title gets its own line below the controls.
    final Widget content;
    if (large) {
      content = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              back,
              if (trailing.isNotEmpty)
                Expanded(
                  child: Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      primary: false,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: trailing,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Padding(
            padding: EdgeInsetsDirectional.only(start: android ? 12 : 0),
            child: heading,
          ),
        ],
      );
    } else if (!ios && !android) {
      content = Row(
        children: [
          back,
          SizedBox(width: android ? 4 : 8),
          Expanded(child: heading),
          ...trailing,
        ],
      );
    } else {
      content = SizedBox(
        height: android ? (short ? 48 : 50) : 44,
        child: NavigationToolbar(
          leading: back,
          middle: heading,
          middleSpacing: 6,
          trailing: actions.isEmpty
              ? null
              : Row(mainAxisSize: MainAxisSize.min, children: trailing),
        ),
      );
    }
    return Padding(
      padding: android
          ? const EdgeInsets.fromLTRB(12, 3, 12, 3)
          : const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: content,
    );
  }
}

/// Related toolbar actions share one material instead of stacking glass surfaces.
class WorkspaceToolbarGroup extends StatelessWidget {
  const WorkspaceToolbarGroup({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final row = Row(mainAxisSize: MainAxisSize.min, children: children);
    if (Theme.of(context).platform == TargetPlatform.android) return row;
    return GlassSurface(elevated: false, child: row);
  }
}

class WorkspaceToolbarAction extends StatelessWidget {
  const WorkspaceToolbarAction({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.text,
    this.active = false,
  });
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final String? text;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final color = onTap == null ? c.labelTertiary : c.labelPrimary;
    return Tooltip(
      message: label,
      excludeFromSemantics: true,
      child: Semantics(
        selected: active ? true : null,
        child: AppPressable(
          semanticLabel: label,
          borderRadius: BorderRadius.circular(24),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Center(
              widthFactor: 1,
              heightFactor: 1,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: active ? c.fill2 : Colors.transparent,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 6,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(icon, size: 20, color: color),
                      if (text != null) ...[
                        const SizedBox(width: 5),
                        Text(
                          text!,
                          style: AppTextStyles.body.copyWith(color: color),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The same capsule search grammar is used in each business workflow.
class WorkspaceSearchField extends StatelessWidget {
  const WorkspaceSearchField({
    super.key,
    required this.controller,
    required this.hint,
    required this.onChanged,
    required this.onClear,
    this.clearLabel,
    this.focusNode,
    this.autofocus = false,
    this.literal = false,
  });
  final TextEditingController controller;
  final String hint;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;
  final String? clearLabel;
  final FocusNode? focusNode;
  final bool autofocus;
  final bool literal;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return GlassSurface(
      radius: 24,
      opacity: .98,
      blur: 6,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Row(
          children: [
            const SizedBox(width: 16),
            Icon(LucideIcons.search, size: 19, color: c.labelSecondary),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: controller,
                focusNode: focusNode,
                autofocus: autofocus,
                autocorrect: !literal,
                enableSuggestions: !literal,
                smartDashesType: literal ? SmartDashesType.disabled : null,
                smartQuotesType: literal ? SmartQuotesType.disabled : null,
                style: AppTextStyles.body.copyWith(color: c.labelPrimary),
                cursorColor: c.brand,
                textInputAction: TextInputAction.search,
                decoration: appInlineInput(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  hintText: hint,
                  hintStyle: AppTextStyles.body.copyWith(
                    color: c.labelTertiary,
                  ),
                ),
                onChanged: onChanged,
              ),
            ),
            if (controller.text.isNotEmpty)
              AppPressable(
                semanticLabel: clearLabel ?? context.strings.clearSearch,
                onTap: onClear,
                borderRadius: BorderRadius.circular(24),
                child: Icon(
                  LucideIcons.circleX,
                  size: 18,
                  color: c.labelSecondary,
                ),
              )
            else
              const SizedBox(width: 16),
          ],
        ),
      ),
    );
  }
}

class WorkspaceSegmentedControl extends StatelessWidget {
  const WorkspaceSegmentedControl({
    super.key,
    required this.labels,
    required this.selectedIndex,
    required this.onChanged,
  });
  final List<String> labels;
  final int selectedIndex;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final contrast = MediaQuery.highContrastOf(context);
    return DecoratedBox(
      decoration: ShapeDecoration(color: c.fill1, shape: AppRadii.surface(15)),
      child: Row(
        children: [
          for (var i = 0; i < labels.length; i++)
            Expanded(
              child: Semantics(
                selected: selectedIndex == i,
                child: AppPressable(
                  semanticLabel: labels[i],
                  borderRadius: AppRadii.brXl,
                  onTap: () => onChanged(i),
                  child: AnimatedContainer(
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 180),
                    margin: const EdgeInsets.all(3),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 5,
                    ),
                    constraints: const BoxConstraints(minHeight: 38),
                    alignment: Alignment.center,
                    decoration: ShapeDecoration(
                      color: selectedIndex == i
                          ? c.bgPrimary
                          : Colors.transparent,
                      shape: AppRadii.surface(
                        AppRadii.field,
                        side: BorderSide(
                          color: selectedIndex != i
                              ? Colors.transparent
                              : contrast
                              ? c.labelPrimary
                              : c.separator,
                          width: contrast ? 1 : .7,
                        ),
                      ),
                    ),
                    child: ExcludeSemantics(
                      child: Text(
                        labels[i],
                        textAlign: TextAlign.center,
                        style: AppTextStyles.footnote.copyWith(
                          fontWeight: selectedIndex == i
                              ? FontWeight.w600
                              : FontWeight.w400,
                          color: selectedIndex == i
                              ? c.labelPrimary
                              : c.labelSecondary,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
