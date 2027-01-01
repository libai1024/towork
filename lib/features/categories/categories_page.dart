import 'package:towork/l10n/strings.dart';

import '../../app/routes.dart';

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_pressable.dart';
import '../../core/widgets/workspace_nav_bar.dart';
import '../../core/widgets/app_toast.dart';
import '../../app/providers.dart';
import '../../core/workspace_actions.dart';
import '../../domain/models/models.dart';
import '../../domain/use_cases/category_actions.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_radii.dart';
import '../../theme/app_spacing.dart';
import '../../theme/app_text_styles.dart';
import '../../core/categories/widgets/category_action_sheets.dart';
import '../../core/categories/widgets/category_edit_sheet.dart';
import '../../core/categories/widgets/category_reordering.dart';
import 'widgets/category_row.dart';

part 'category_drop_intent.dart';
part 'category_drag.dart';
part 'category_action_handlers.dart';

/// 分类管理（04-categories.md）：两级分类树 + 统计摘要 + 拖拽排序/升降级 +
/// 归档区 + 空状态示例。分类改动通过工作区命令提交，对话页侧栏实时同步。
class CategoriesPage extends ConsumerStatefulWidget {
  const CategoriesPage({super.key});

  @override
  ConsumerState<CategoriesPage> createState() => _CategoriesPageState();
}

class _CategoriesPageState extends ConsumerState<CategoriesPage>
    with CategoryReordering<CategoriesPage>, _CategoryDrag {
  final _scrollController = ScrollController();

  bool _archiveExpanded = false;
  bool _scrolled = false;
  bool _entranceAnim = false;

  @override
  WorkspaceUiCommands get _categoryActions =>
      ref.read(workspaceUiCommandsProvider);

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(() {
      final scrolled = _scrollController.offset > 8;
      if (scrolled != _scrolled) setState(() => _scrolled = scrolled);
    });
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // 构建
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    ref.watch(categoryListProvider);
    ref.watch(todoListProvider);
    final repo = ref.read(categoryListProvider.notifier);
    final roots = repo.roots;
    final archivedRoots = repo.archivedRoots;

    return CallbackShortcuts(
      bindings: {
        if (_sortMode)
          const SingleActivator(LogicalKeyboardKey.escape): _exitSortMode,
      },
      child: Scaffold(
        backgroundColor: c.bgGround,
        body: SafeArea(
          child: Column(
            children: [
              _navBar(roots.isNotEmpty),
              AnimatedOpacity(
                opacity: _scrolled ? 1 : 0,
                duration: AppMotion.tabSwitch,
                child: Container(height: 0.5, color: c.separator),
              ),
              Expanded(
                child: roots.isEmpty && archivedRoots.isEmpty
                    ? _buildEmpty(c)
                    : _buildList(c, roots, archivedRoots),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _navBar(bool canSort) => WorkspaceNavBar(
    title: context.strings.category,
    backLabel: _sortMode
        ? context.strings.exitReorderMode
        : context.strings.back,
    onBack: _sortMode ? _exitSortMode : () => context.popOrGo(AppRoutes.home),
    actions: [
      WorkspaceToolbarGroup(
        children: [
          if (!_sortMode && canSort)
            WorkspaceToolbarAction(
              icon: LucideIcons.arrowDownUp,
              label: context.strings.reorderCategories,
              onTap: _enterSortMode,
            ),
          WorkspaceToolbarAction(
            label: _sortMode
                ? context.strings.finishReordering
                : context.strings.newCategory,
            text: _sortMode ? context.strings.complete : null,
            icon: _sortMode ? LucideIcons.check : LucideIcons.plus,
            onTap: _sortMode ? _exitSortMode : _createCategory,
          ),
        ],
      ),
    ],
  );

  Widget _buildList(
    AppColors c,
    List<Category> roots,
    List<Category> archivedRoots,
  ) {
    return ListView(
      controller: _scrollController,
      padding: const EdgeInsets.only(bottom: 32),
      children: [
        if (roots.isNotEmpty) ...[
          if (archivedRoots.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: Text(
                context.strings.inUse,
                style: AppTextStyles.caption.copyWith(color: c.labelTertiary),
              ),
            )
          else
            const SizedBox(height: 4),
          _maybeEntranceAnimated(_buildActiveCard(c, roots)),
        ] else
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Text(
              context.strings.allCategoriesArchived,
              style: AppTextStyles.footnote.copyWith(color: c.labelTertiary),
            ),
          ),
        if (archivedRoots.isNotEmpty) _buildArchiveSection(c, archivedRoots),
        if (_sortMode) _buildSortHint(c),
      ],
    );
  }

  /// 空状态（04 §3.5）：图标 + 主文案 + 双按钮 + 预置示例说明。
  Widget _buildEmpty(AppColors c) {
    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(LucideIcons.folderTree, size: 32, color: c.labelTertiary),
                const SizedBox(height: 8),
                Text(
                  context.strings.noCategories,
                  style: AppTextStyles.title3.copyWith(color: c.labelSecondary),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: 240,
                  child: AppButton(
                    label: context.strings.createSampleCategories,
                    expand: true,
                    onPressed: _createSamples,
                  ),
                ),
                const SizedBox(height: 8),
                AppButton(
                  label: context.strings.newCategory,
                  type: AppButtonType.ghost,
                  onPressed: _createCategory,
                ),
                const SizedBox(height: 4),
                Text(
                  context.strings.createsInvestingArchivesAndFamily,
                  style: AppTextStyles.caption.copyWith(
                    color: c.labelQuaternary,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// 示例创建后的整表进入动效（04 §3.5：200ms ease-out 淡入 + translateY 8→0）。
  Widget _maybeEntranceAnimated(Widget child) {
    if (!_entranceAnim) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: AppMotion.tabSwitch,
      curve: Curves.easeOut,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, 8 * (1 - t)),
          child: child,
        ),
      ),
      child: child,
    );
  }

  /// 活动分类按层级缩进。
  Widget _buildActiveCard(AppColors c, List<Category> roots) {
    final repo = ref.read(categoryListProvider.notifier);
    final children = <Widget>[];
    for (var i = 0; i < roots.length; i++) {
      final root = roots[i];
      final kids = repo.childrenOf(root.id);
      if (_sortMode) {
        children.add(_gapIndicator(c, null, i, kCategoryRowLeft));
      }
      if (i > 0) children.add(_separator(c, kRootSeparatorIndent));
      children.add(_activeRow(c, root, isChild: false));
      if (kids.isNotEmpty) {
        children.add(_buildChildren(c, root, kids));
      }
    }
    if (_sortMode) {
      children.add(_gapIndicator(c, null, roots.length, kCategoryRowLeft));
    }
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: c.bgPrimary,
        borderRadius: AppRadii.brPanel,
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(children: children),
    );
  }

  /// 子分类块：与父级之间不画线，子分类之间画线（左缩进 44+24+12）。
  Widget _buildChildren(AppColors c, Category root, List<Category> kids) {
    final expanded = expandedCategories.contains(root.id);
    final rows = <Widget>[];
    for (var j = 0; j < kids.length; j++) {
      if (_sortMode) {
        rows.add(_gapIndicator(c, root.id, j, kChildRowIndent));
      }
      if (j > 0) rows.add(_separator(c, kChildSeparatorIndent));
      rows.add(_activeRow(c, kids[j], isChild: true));
    }
    if (_sortMode) {
      rows.add(_gapIndicator(c, root.id, kids.length, kChildRowIndent));
    }
    return AnimatedSize(
      key: ValueKey('children-${root.id}'),
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : AppMotion.tabSwitch,
      curve: Curves.easeOut,
      child: expanded
          ? Column(children: rows)
          : const SizedBox(width: double.infinity, height: 0),
    );
  }

  Widget _activeRow(AppColors c, Category category, {required bool isChild}) {
    final repo = ref.read(categoryListProvider.notifier);
    final stats = ref.watch(categoryStatsProvider(category.id));
    final hasChildren = !isChild && repo.childrenOf(category.id).isNotEmpty;
    final row = CategoryRow(
      category: category,
      stats: stats,
      isChild: isChild,
      hasChildren: hasChildren,
      expanded: expandedCategories.contains(category.id),
      sortMode: _sortMode,
      dropHighlighted: _dropIntent?.demoteTargetId == category.id,
      dragging: _draggingId == category.id,
      onTap: _sortMode
          ? () => showCategoryMoves(category)
          : () => _openEdit(category),
      moveHandle: _sortMode
          ? categoryMoveHandle(
              category,
              Icon(LucideIcons.gripVertical, size: 17, color: c.labelSecondary),
            )
          : null,
      onLongPress: _enterSortMode,
      onToggleExpand: () => setState(() {
        if (expandedCategories.contains(category.id)) {
          expandedCategories.remove(category.id);
        } else {
          expandedCategories.add(category.id);
        }
      }),
      onMore: () => _openActions(category),
      onDragStarted: () => setState(() => _draggingId = category.id),
      onDragEnded: _onDragEnded,
    );
    if (!_sortMode) return row;
    return _rowDropTarget(category, isChild: isChild, child: row);
  }

  /// 已归档区（04 §3.2）：默认收起，标题行 44；归档行灰化、停止统计完成率。
  Widget _buildArchiveSection(AppColors c, List<Category> archivedRoots) {
    final repo = ref.read(categoryListProvider.notifier);
    final motion = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : AppMotion.tabSwitch;
    final section = Column(
      children: [
        AppPressable(
          onTap: () => setState(() => _archiveExpanded = !_archiveExpanded),
          behavior: HitTestBehavior.opaque,
          semanticLabel: _archiveExpanded
              ? context.strings.archivedTapToCollapse
              : context.strings.archivedTapToExpand,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  Icon(LucideIcons.archive, size: 16, color: c.labelTertiary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      context.strings.archived(archivedRoots.length),
                      style: AppTextStyles.footnote.copyWith(
                        color: c.labelTertiary,
                      ),
                    ),
                  ),
                  AnimatedRotation(
                    turns: _archiveExpanded ? 0.25 : 0,
                    duration: motion,
                    child: Icon(
                      LucideIcons.chevronRight,
                      size: 16,
                      color: c.labelTertiary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        AnimatedSize(
          duration: motion,
          curve: Curves.easeOut,
          child: !_archiveExpanded
              ? const SizedBox(width: double.infinity, height: 0)
              : Container(
                  margin: const EdgeInsets.symmetric(horizontal: 16),
                  decoration: BoxDecoration(
                    color: c.bgPrimary,
                    borderRadius: AppRadii.brPanel,
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    children: [
                      for (var i = 0; i < archivedRoots.length; i++) ...[
                        if (i > 0) _separator(c, kRootSeparatorIndent),
                        _archivedRow(c, archivedRoots[i], repo),
                      ],
                    ],
                  ),
                ),
        ),
      ],
    );
    if (!_sortMode) return section;
    // 拖到「已归档」区 = 非法落点（04 §5.6）。
    return DragTarget<Category>(
      onWillAcceptWithDetails: (_) => true,
      onMove: (_) =>
          _setDragState(intent: null, illegal: true, illegalAnchor: '_archive'),
      onLeave: (_) {
        if (_illegalAnchorId == '_archive') {
          _setDragState(intent: null, illegal: false);
        }
      },
      onAcceptWithDetails: (_) => _onRowDragAccept(null),
      builder: (context, candidateData, rejectedData) => section,
    );
  }

  Widget _archivedRow(AppColors c, Category category, CategoryStore repo) {
    final stats = ref.watch(categoryStatsProvider(category.id));
    final kids = repo.archivedChildrenOf(category.id);
    return Column(
      children: [
        CategoryRow(
          category: category,
          stats: stats,
          archived: true,
          hasChildren: kids.isNotEmpty,
          expanded: expandedCategories.contains(category.id),
          onTap: () => _openArchivedActions(category),
          onToggleExpand: () => setState(() {
            if (expandedCategories.contains(category.id)) {
              expandedCategories.remove(category.id);
            } else {
              expandedCategories.add(category.id);
            }
          }),
        ),
        if (kids.isNotEmpty && expandedCategories.contains(category.id))
          for (var j = 0; j < kids.length; j++) ...[
            if (j > 0) _separator(c, kChildSeparatorIndent),
            CategoryRow(
              category: kids[j],
              stats: ref.watch(categoryStatsProvider(kids[j].id)),
              isChild: true,
              archived: true,
              onTap: () => _openArchivedActions(kids[j]),
            ),
          ],
      ],
    );
  }

  Widget _separator(AppColors c, double indent) => Container(
    margin: EdgeInsets.only(left: indent, right: 14),
    height: 1 / MediaQuery.devicePixelRatioOf(context),
    color: c.separator,
  );

  void _showChildren(String id) => setState(() => expandedCategories.add(id));

  /// 空状态示例（04 §8.5 预置常量）：炒股/档案馆/家庭。
  Future<void> _createSamples() async {
    final c = AppColors.of(context);
    final saved = await workspaceUi(
      context,
      () => _categoryActions.run((t, repo) {
        repo.createCategory(
          name: context.strings.investing,
          colorValue: c.categoryPalette[0].toARGB32(),
          iconKey: 'trending-up',
        );
        repo.createCategory(
          name: context.strings.archives,
          colorValue: c.categoryPalette[1].toARGB32(),
          iconKey: 'archive',
        );
        repo.createCategory(
          name: context.strings.family,
          colorValue: c.categoryPalette[2].toARGB32(),
          iconKey: 'home',
        );
        return true;
      }),
    );
    if (!mounted || saved == null) return;
    setState(() => _entranceAnim = true);
  }
}
