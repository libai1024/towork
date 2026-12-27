import 'package:towork/l10n/strings.dart';

import '../../../app/routes.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../app/workspace_state.dart';
import '../../../core/widgets/app_empty_state.dart';
import '../../../core/widgets/app_pressable.dart';
import '../../../core/widgets/app_inline_input.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../core/widgets/glass_surface.dart';
import '../../../core/workspace_actions.dart';
import '../../../domain/models/models.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_text_styles.dart';
import '../../../core/todo/todo_detail_sheet.dart';
import '../../../core/todo/todo_utils.dart';
import '../view_models/workspace_search_results.dart';
import 'chat_messages.dart' show formatRelative;

part 'workspace_search_row.dart';

/// History stays on its own surface; only the bottom search controls float.
/// Capture the router before opening because a mobile drawer can close while
/// this route is visible and its original BuildContext can be disposed.
Future<void> showWorkspaceSearch(BuildContext context) async {
  final router = GoRouter.of(context);
  final container = ProviderScope.containerOf(context, listen: false);
  final location = await showGeneralDialog<ChatLocation>(
    context: context,
    barrierDismissible: true,
    barrierLabel: context.strings.closeSearch,
    barrierColor: AppColors.of(context).scrim.withValues(alpha: .2),
    transitionDuration: const Duration(milliseconds: 240),
    pageBuilder: (context, animation, secondaryAnimation) =>
        const _WorkspaceSearch(),
    transitionBuilder: (context, animation, secondaryAnimation, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      );
      if (MediaQuery.disableAnimationsOf(context)) return child;
      return FadeTransition(
        opacity: curved,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, .025),
            end: Offset.zero,
          ).animate(curved),
          child: child,
        ),
      );
    },
  );
  if (location == null) return;
  location.select(container);
  router.go(AppRoutes.home);
}

class _WorkspaceSearch extends ConsumerStatefulWidget {
  const _WorkspaceSearch();

  @override
  ConsumerState<_WorkspaceSearch> createState() => _WorkspaceSearchState();
}

class _WorkspaceSearchState extends ConsumerState<_WorkspaceSearch> {
  final _controller = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();
  String _query = '';

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _changeQuery(String value) {
    setState(() => _query = value.trim());
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void _clearQuery() {
    _controller.clear();
    _changeQuery('');
    _focus.requestFocus();
  }

  /// 空态/无结果的出口动作：关掉搜索回到对话页，让用户直接说一句。
  void _exitToConversation() {
    final router = GoRouter.of(context);
    Navigator.of(context).pop();
    router.go(AppRoutes.home);
  }

  void _openTodo(Todo todo) {
    _focus.unfocus();
    showTodoDetailSheet(
      context,
      todo.id,
      onOpenSession: (location) {
        if (mounted) Navigator.of(context).pop(location);
      },
      onDeleted: (deleted) async {
        final change = await workspaceUi(
          context,
          () => ref
              .read(workspaceUiCommandsProvider)
              .run((t, c) => t.removeById(deleted.id)),
        );
        if (!mounted || change == null) return;
        AppToast.show(
          context,
          message: context.strings.deleted,
          actionLabel: context.strings.undo,
          onAction: () => workspaceUi(context, change.undo),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final media = MediaQuery.of(context);
    final desktop = media.size.width >= desktopBreakpoint;
    final results = ref.watch(workspaceSearchResultsProvider(_query));
    final sessions = results.sessions;
    final todos = results.todos;
    final hasResults = sessions.isNotEmpty || todos.isNotEmpty;
    final horizontal = desktop ? 24.0 : 16.0;
    final bottomInset = media.viewInsets.bottom > 0
        ? 0.0
        : media.viewPadding.bottom;

    final surface = Material(
      key: const ValueKey('workspace-search-surface'),
      color: c.bgSecondary,
      borderRadius: desktop ? BorderRadius.circular(32) : BorderRadius.zero,
      clipBehavior: Clip.antiAlias,
      child: SafeArea(
        top: !desktop,
        bottom: false,
        child: Stack(
          children: [
            CustomScrollView(
              key: const ValueKey('workspace-search-results'),
              controller: _scroll,
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              slivers: [
                if (sessions.isNotEmpty || _query.isEmpty)
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(
                      horizontal + 4,
                      desktop ? 20 : 16,
                      horizontal + 4,
                      6,
                    ),
                    sliver: SliverToBoxAdapter(
                      child: Semantics(
                        header: true,
                        child: Text(
                          context.strings.chatHistory,
                          style: AppTextStyles.subhead.copyWith(
                            color: c.labelPrimary,
                          ),
                        ),
                      ),
                    ),
                  ),
                if (!hasResults)
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(
                      horizontal + 4,
                      16,
                      horizontal + 4,
                      0,
                    ),
                    sliver: SliverToBoxAdapter(
                      child: AppEmptyState(
                        icon: LucideIcons.search,
                        title: _query.isEmpty
                            ? context.strings.noChatsYet
                            : context.strings.noResults,
                        actionLabel: context.strings.goToChat,
                        onAction: _exitToConversation,
                      ),
                    ),
                  ),
                SliverPadding(
                  padding: EdgeInsets.symmetric(horizontal: horizontal),
                  sliver: SliverList.builder(
                    itemCount: sessions.length,
                    itemBuilder: (context, index) {
                      final hit = sessions[index];
                      final session = hit.session;
                      return _SearchResultRow(
                        key: ValueKey('search-session-${session.id}'),
                        title: session.title,
                        excerpt: hit.excerpt,
                        metadata: _query.isEmpty
                            ? const []
                            : [formatRelative(session.updatedAt)],
                        desktop: desktop,
                        onTap: () =>
                            Navigator.of(context)
                                .pop(ChatLocation(session.id, hit.messageId)),
                      );
                    },
                  ),
                ),
                if (todos.isNotEmpty) ...[
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(
                      horizontal + 4,
                      sessions.isEmpty ? 16 : 12,
                      horizontal + 4,
                      4,
                    ),
                    sliver: SliverToBoxAdapter(
                      child: Semantics(
                        header: true,
                        child: Text(
                          context.strings.task,
                          style: AppTextStyles.body.copyWith(
                            color: c.labelSecondary,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ),
                  ),
                  SliverPadding(
                    padding: EdgeInsets.symmetric(horizontal: horizontal),
                    sliver: SliverList.builder(
                      itemCount: todos.length,
                      itemBuilder: (context, index) {
                        final hit = todos[index];
                        final todo = hit.todo;
                        return _SearchResultRow(
                          key: ValueKey('search-todo-${todo.id}'),
                          title: todo.title,
                          excerpt: hit.excerpt,
                          metadata: [
                            todo.status.label,
                            if (todo.dueAt != null)
                              dueBadgeLabel(todo, DateTime.now())
                            else
                              context.strings.noDueDate,
                          ],
                          desktop: desktop,
                          onTap: () => _openTodo(todo),
                        );
                      },
                    ),
                  ),
                ],
                SliverToBoxAdapter(child: SizedBox(height: 80 + bottomInset)),
              ],
            ),
            Positioned(
              left: desktop ? 28 : 14,
              right: desktop ? 28 : 14,
              bottom: (desktop ? 24 : 16) + (desktop ? 0 : bottomInset),
              child: Row(
                key: const ValueKey('workspace-search-controls'),
                children: [
                  Expanded(
                    child: GlassSurface(
                      key: const ValueKey('workspace-search-capsule'),
                      radius: 30,
                      padding: const EdgeInsets.only(left: 14, right: 4),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 48),
                        child: Row(
                          children: [
                            Icon(
                              LucideIcons.search,
                              size: 18,
                              color: c.labelSecondary,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Semantics(
                                label: context.strings.searchChatsAndTasks,
                                child: TextField(
                                  key: const ValueKey('workspace-search-input'),
                                  controller: _controller,
                                  focusNode: _focus,
                                  autofocus: desktop,
                                  onChanged: _changeQuery,
                                  onSubmitted: (_) => _focus.unfocus(),
                                  textInputAction: TextInputAction.search,
                                  keyboardAppearance: Theme.of(context)
                                      .brightness,
                                  style: AppTextStyles.body.copyWith(
                                    color: c.labelPrimary,
                                  ),
                                  decoration: appInlineInput(
                                    hintText: context.strings.search,
                                    hintStyle: AppTextStyles.body.copyWith(
                                      color: c.labelTertiary,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            if (_controller.text.isNotEmpty)
                              IconButton(
                                key: const ValueKey('workspace-search-clear'),
                                tooltip: context.strings.clearSearch,
                                icon: Icon(
                                  LucideIcons.circleX,
                                  color: c.labelSecondary,
                                  size: 18,
                                ),
                                onPressed: _clearQuery,
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  GlassIconButton(
                    key: const ValueKey('workspace-search-close'),
                    icon: LucideIcons.x,
                    label: context.strings.closeSearch,
                    size: 48,
                    onTap: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.of(context).pop(),
      },
      child: Focus(
        autofocus: !desktop,
        child: AnimatedPadding(
          duration: media.disableAnimations
              ? Duration.zero
              : const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
          child: desktop
              ? SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          maxWidth: 920,
                          maxHeight: 720,
                        ),
                        child: surface,
                      ),
                    ),
                  ),
                )
              : surface,
        ),
      ),
    );
  }
}
