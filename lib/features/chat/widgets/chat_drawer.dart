import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:towork/l10n/strings.dart';

import '../../../app/app_preferences_provider.dart';
import '../../../app/providers.dart';
import '../../../app/routes.dart';
import '../../../app/workspace_clock.dart';
import '../../../core/categories/category_catalog.dart';
import '../../../core/categories/widgets/category_action_sheets.dart';
import '../../../core/categories/widgets/category_edit_sheet.dart';
import '../../../core/categories/widgets/category_reordering.dart';
import '../../../core/membership/membership_badge.dart';
import '../../../core/widgets/app_avatar.dart';
import '../../../core/widgets/app_pressable.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../core/widgets/plush_edge.dart';
import '../../../core/workspace_actions.dart';
import '../../../domain/models/models.dart';
import '../../../domain/use_cases/category_actions.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_text_styles.dart';
import '../../../theme/winter_home_palette.dart';
import '../view_models/chat_drafts.dart';
import 'sidebar_controls.dart';
import 'sidebar_quota_strip.dart';
import 'workspace_search.dart';

part 'chat_drawer_categories.dart';
part 'chat_drawer_history.dart';

List<(IconData, String, String)> get workspaceEntries => [
  (LucideIcons.listTodo, strings.task, AppRoutes.todos),
  (LucideIcons.calendarDays, strings.schedule, AppRoutes.visualization),
  (LucideIcons.fileText, strings.report, AppRoutes.reports),
  (LucideIcons.table2, strings.data, AppRoutes.dataTables),
  (LucideIcons.brain, strings.memory, AppRoutes.memory),
  (LucideIcons.settings2, strings.settings, AppRoutes.settings),
];

/// Named destinations on phones and a compact grid on desktop.
class ChatDrawer extends ConsumerStatefulWidget {
  const ChatDrawer({
    super.key,
    required this.currentSessionId,
    required this.onSessionSelected,
    required this.onNewSession,
    this.desktop = false,
    this.onCollapse,
    this.collapseFocus,
    this.onDismiss,
  });
  final String? currentSessionId;
  final ValueChanged<String> onSessionSelected;
  final VoidCallback onNewSession;
  final bool desktop;
  final VoidCallback? onCollapse;
  final FocusNode? collapseFocus;
  final VoidCallback? onDismiss;

  @override
  ConsumerState<ChatDrawer> createState() => _ChatDrawerState();
}

class _ChatDrawerState extends ConsumerState<ChatDrawer>
    with CategoryReordering<ChatDrawer> {
  bool _categoriesOpen = true;
  bool _sorting = false;
  final _sortControl = FocusNode(debugLabel: 'sidebar-category-sort');

  @override
  bool get sortingCategories => _sorting;

  @override
  void dispose() {
    _sortControl.dispose();
    super.dispose();
  }

  void _setSorting(bool value) {
    setState(() => _sorting = value);
    if (!value) _sortControl.requestFocus();
  }

  void _close() {
    if (!widget.desktop) widget.onDismiss?.call();
  }

  void _go(String route) {
    _close();
    widget.desktop ? context.go(route) : context.push(route);
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final winter = widget.desktop && PlushEdgeScope.referenceHomeOf(context);
    final user = ref.watch(userProfileProvider);
    final sessions = ref.watch(sessionListProvider);
    final route = GoRouterState.of(context).uri;
    final categories = ref.watch(categoryListProvider);

    final controlHeight = math.max(
      widget.desktop ? 44.0 : 48.0,
      MediaQuery.textScalerOf(context).scale(14) * (20 / 14) + 8,
    );
    final header = SidebarHeader(
      desktop: widget.desktop,
      user: user,
      height: controlHeight,
      onProfile: () => _go(AppRoutes.settings),
      onTier: () => _go(AppRoutes.membership),
      onNew: () {
        _close();
        widget.onNewSession();
      },
      onCollapse: widget.onCollapse,
      collapseFocus: widget.collapseFocus,
    );
    final content = _sidebarList(
      c,
      sessions,
      route,
      padding: EdgeInsets.fromLTRB(
        winter ? 19 : 12,
        widget.desktop ? (winter ? 7 : 4) : controlHeight + 14,
        winter ? 14 : 12,
        controlHeight + 16,
      ),
      leading: [
        SidebarQuotaStrip(onNavigate: _go),
        _destinations(c, route, winter),
        SizedBox(height: widget.desktop ? 14 : 6),
        const Divider(indent: 8, endIndent: 8),
        const SizedBox(height: 4),
        SidebarCategoryHeader(
          open: _categoriesOpen,
          sorting: _sorting,
          sortFocus: _sortControl,
          toggle: () => setState(() {
            _categoriesOpen = !_categoriesOpen;
            if (!_categoriesOpen) _sorting = false;
          }),
          onSort: _setSorting,
          onCreate: () => CategoryEditSheet.showCreate(context),
        ),
        if (_categoriesOpen) ...[
          _categoryList(c, categories, route, null),
          _row(
            c,
            icon: LucideIcons.plus,
            label: context.strings.newCategory,
            muted: true,
            onTap: () => CategoryEditSheet.showCreate(context),
          ),
        ],
        SizedBox(height: winter ? 22 : 10),
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
          child: Text(
            context.strings.chatHistory,
            style: AppTextStyles.footnote.copyWith(
              color: c.labelSecondary,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ],
    );
    return CallbackShortcuts(
      bindings: {
        if (_sorting)
          const SingleActivator(LogicalKeyboardKey.escape): () =>
              _setSorting(false),
      },
      child: Material(
        color: c.bgSecondary,
        child: SafeArea(
          child: Column(
            children: [
              if (widget.desktop)
                Padding(
                  padding: EdgeInsets.fromLTRB(winter ? 19 : 14, 8, 14, 6),
                  child: header,
                ),
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    content,
                    IgnorePointer(
                      child: CustomPaint(
                        painter: SidebarEdgeFade(
                          color: c.bgSecondary,
                          extent: controlHeight + 8,
                          showTop: !widget.desktop,
                        ),
                      ),
                    ),
                    if (!widget.desktop)
                      Positioned(top: 6, left: 14, right: 14, child: header),
                    Positioned(
                      bottom: 8,
                      left: 14,
                      right: 14,
                      child: SidebarSearchBar(
                        desktop: widget.desktop,
                        height: controlHeight,
                        onToggleTheme: _toggleTheme,
                        onSearch: () {
                          _close();
                          showWorkspaceSearch(context);
                        },
                      ),
                    ),
                  ],
                ),
              ),
              if (widget.desktop)
                Padding(
                  padding: EdgeInsets.fromLTRB(16, 2, 12, winter ? 38 : 12),
                  child: Row(
                    children: [
                      AppAvatar(
                        nickname: user.displayName(
                          context.strings.defaultNickname,
                        ),
                        size: 32,
                        onTap: () => _go(AppRoutes.settings),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: AppPressable(
                          onTap: () => _go(AppRoutes.settings),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                user.displayName(
                                  context.strings.defaultNickname,
                                ),
                                style: AppTextStyles.footnote,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 4),
                              MembershipBadge(
                                tier: user.tier,
                                onTap: () => _go(AppRoutes.membership),
                              ),
                            ],
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: context.strings.toggleLightOrDarkTheme,
                        onPressed: _toggleTheme,
                        icon: Icon(
                          Theme.of(context).brightness == Brightness.dark
                              ? LucideIcons.sun
                              : LucideIcons.moon,
                          size: 18,
                          color: c.labelSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _toggleTheme() {
    savePreferences(context, ref, {
      'theme': Theme.of(context).brightness == Brightness.dark
          ? 'light'
          : 'dark',
    });
  }

  Widget _categoryList(
    AppColors c,
    List<Category> all,
    Uri route,
    String? parentId,
  ) {
    final siblings =
        all.where((e) => e.parentId == parentId && !e.archived).toList()
          ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    return ReorderableListView.builder(
      key: ValueKey('sidebar-categories-${parentId ?? 'root'}'),
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      buildDefaultDragHandles: false,
      padding: EdgeInsets.zero,
      itemCount: siblings.length,
      onReorderItem: (oldIndex, newIndex) {
        workspaceUi(
          context,
          () => ref
              .read(workspaceUiCommandsProvider)
              .moveCategory(siblings[oldIndex].id, parentId, newIndex),
        );
      },
      proxyDecorator: (child, index, animation) => Material(
        color: c.bgPrimary,
        elevation: 5,
        borderRadius: BorderRadius.circular(12),
        child: child,
      ),
      itemBuilder: (context, index) {
        final cat = siblings[index];
        final hasChildren = all.any((e) => e.parentId == cat.id && !e.archived);
        return Column(
          key: ValueKey('sidebar-category-${cat.id}'),
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                color: route.queryParameters['categoryId'] == cat.id
                    ? c.fill2
                    : null,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: AppPressable(
                      minSize: 44,
                      onLongPress: () {
                        HapticFeedback.selectionClick();
                        setState(() => _sorting = true);
                      },
                      onTap: () => _sorting
                          ? _editCategory(cat)
                          : _go(AppRoutes.todosForCategory(cat.id)),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Row(
                          children: [
                            Container(
                              width: 28,
                              height: 28,
                              decoration: BoxDecoration(
                                color: c.categorySurface(cat.color),
                                borderRadius: _badgeRadius,
                              ),
                              child: Icon(
                                categoryIconFor(cat.iconKey),
                                size: 17,
                                color: c.categoryForeground,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                cat.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTextStyles.body,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (_sorting) ...[
                    IconButton(
                      tooltip: context.strings.editCategorylist(cat.name),
                      onPressed: () => _editCategory(cat),
                      icon: Icon(
                        LucideIcons.penLine,
                        size: 16,
                        color: c.labelSecondary,
                      ),
                    ),
                  ],
                  if (hasChildren)
                    IconButton(
                      tooltip: expandedCategories.contains(cat.id)
                          ? context.strings.collapseSubcategoriesOf(cat.name)
                          : context.strings.expandSubcategoriesOf(cat.name),
                      onPressed: () => setState(
                        () => expandedCategories.contains(cat.id)
                            ? expandedCategories.remove(cat.id)
                            : expandedCategories.add(cat.id),
                      ),
                      icon: Icon(
                        expandedCategories.contains(cat.id)
                            ? LucideIcons.chevronDown
                            : LucideIcons.chevronRight,
                        size: 14,
                        color: c.labelTertiary,
                      ),
                    ),
                  if (_sorting)
                    ReorderableDragStartListener(
                      key: ValueKey('category-drag-${cat.id}'),
                      index: index,
                      child: categoryMoveHandle(
                        cat,
                        Icon(
                          LucideIcons.gripHorizontal,
                          size: 18,
                          color: c.labelSecondary,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            if (expandedCategories.contains(cat.id))
              Padding(
                padding: const EdgeInsets.only(left: 20),
                child: _categoryList(c, all, route, cat.id),
              ),
          ],
        );
      },
    );
  }

  Future<void> _editCategory(Category category) async {
    final result = await CategoryEditSheet.showEdit(context, category);
    if (result != 'delete' || !mounted) return;
    final categories = ref.read(categoryListProvider.notifier);
    final subtree = categories.subtreeIds(category.id);
    final todos = ref.read(todoListProvider);
    final preview = ref
        .read(workspaceUiCommandsProvider)
        .previewCategoryDelete(category.id);
    final release = ref
        .read(workspaceUiCommandsProvider)
        .session
        ?.holdAutomaticWork();
    CategoryDeleteStrategy? strategy;
    try {
      strategy = await showCategoryDeleteConfirm(
        context,
        name: category.name,
        todoCount: todos
            .where((todo) => subtree.contains(todo.categoryId))
            .length,
        childCount: subtree.length - 1,
        seriesCount: preview.seriesCount,
        detachedCount: preview.detachedCount,
      );
    } finally {
      release?.call();
    }
    if (strategy != null && mounted) {
      try {
        final undo = await ref
            .read(workspaceUiCommandsProvider)
            .deleteCategory(
              category.id,
              preview: preview,
              policy: strategy == CategoryDeleteStrategy.deleteAll
                  ? CategoryDeletionPolicy.deleteSubtree
                  : CategoryDeletionPolicy.keepTodosAndChildren,
            );
        if (!mounted) {
          undo.dispose();
          return;
        }
        showCategoryUndo(
          context,
          undo,
          message: context.strings.deletedEditcategory(undo.categoryName),
          actionLabel: context.strings.restore,
        );
      } catch (error) {
        if (mounted) {
          AppToast.show(context, message: workspaceErrorMessage(error));
        }
      }
    }
  }
}
