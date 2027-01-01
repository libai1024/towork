import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart'
    show CustomSemanticsAction, SemanticsService;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../app/providers.dart';
import '../../../domain/models/models.dart';
import '../../../l10n/strings.dart';
import '../../widgets/app_pressable.dart';
import '../../widgets/app_sheet.dart';
import '../../widgets/app_toast.dart';
import '../../workspace_actions.dart';
import 'category_action_sheets.dart';

typedef _Move = ({int delta, String? parent});

/// The sidebar and the management page expose the same moves. Each host owns
/// its focus nodes so a split view can present both lists simultaneously.
mixin CategoryReordering<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  final expandedCategories = <String>{};
  final _handles = <String, FocusNode>{};
  bool get sortingCategories;

  @override
  void dispose() {
    for (final node in _handles.values) {
      node.dispose();
    }
    super.dispose();
  }

  List<Category> _siblings(Category row) {
    final repo = ref.read(categoryListProvider.notifier);
    return row.parentId == null ? repo.roots : repo.childrenOf(row.parentId!);
  }

  Widget categoryMoveHandle(Category row, Widget grip) {
    final t = context.strings;
    final siblings = _siblings(row);
    final index = siblings.indexWhere((item) => item.id == row.id);
    final canUp = index > 0;
    final canDown = index >= 0 && index < siblings.length - 1;
    void up() => _move(row, (delta: -1, parent: row.parentId));
    void down() => _move(row, (delta: 1, parent: row.parentId));
    return CallbackShortcuts(
      bindings: {
        if (canUp)
          const SingleActivator(LogicalKeyboardKey.arrowUp, alt: true): up,
        if (canDown)
          const SingleActivator(LogicalKeyboardKey.arrowDown, alt: true): down,
      },
      child: Semantics(
        container: true,
        value: t.categoryOrderPosition(index + 1, siblings.length),
        customSemanticsActions: {
          if (canUp) CustomSemanticsAction(label: t.moveUp): up,
          if (canDown) CustomSemanticsAction(label: t.moveDown): down,
          if (row.parentId != null)
            CustomSemanticsAction(label: t.promoteCategory): () =>
                _move(row, (delta: 0, parent: null)),
        },
        child: AppPressable(
          focusNode: _handles.putIfAbsent(
            row.id,
            () => FocusNode(debugLabel: 'category-${row.id}'),
          ),
          semanticLabel: t.moveCategoryNamed(row.name),
          onTap: () => showCategoryMoves(row),
          child: SizedBox.square(dimension: 44, child: Center(child: grip)),
        ),
      ),
    );
  }

  Future<void> showCategoryMoves(Category row) async {
    final t = context.strings;
    final repo = ref.read(categoryListProvider.notifier);
    final siblings = _siblings(row);
    final index = siblings.indexWhere((item) => item.id == row.id);
    if (index < 0) return;
    final result = await AppSheet.show<_Move>(
      context,
      title: t.moveCategoryNamed(row.name),
      child: ListView(
        padding: const EdgeInsets.only(bottom: 12),
        shrinkWrap: true,
        children: [
          CategoryActionRow<_Move>(
            icon: LucideIcons.arrowUp,
            label: t.moveUp,
            enabled: index > 0,
            action: (delta: -1, parent: row.parentId),
          ),
          CategoryActionRow<_Move>(
            icon: LucideIcons.arrowDown,
            label: t.moveDown,
            enabled: index < siblings.length - 1,
            action: (delta: 1, parent: row.parentId),
          ),
          if (row.parentId != null)
            CategoryActionRow<_Move>(
              icon: LucideIcons.cornerLeftUp,
              label: t.promoteCategory,
              action: (delta: 0, parent: null),
            ),
          // Archived children still count towards the two-level limit.
          if (repo.subtreeIds(row.id).length == 1)
            for (final target in repo.roots)
              if (target.id != row.id && target.id != row.parentId)
                CategoryActionRow<_Move>(
                  icon: LucideIcons.cornerDownRight,
                  label: t.moveUnder(target.name),
                  action: (delta: 0, parent: target.id),
                ),
        ],
      ),
    );
    if (mounted && sortingCategories && result != null) {
      await _move(row, result);
    }
  }

  Future<void> _move(Category row, _Move move) async {
    final repo = ref.read(categoryListProvider.notifier);
    final current = repo.byId(row.id);
    if (current == null ||
        current.archived ||
        current.version != row.version ||
        current.parentId != row.parentId ||
        current.sortOrder != row.sortOrder) {
      AppToast.show(
        context,
        message: context.strings.recordChangedReopenAndTryAgain,
      );
      return;
    }
    final commands = ref.read(workspaceUiCommandsProvider);
    final parent = move.parent;
    final ok = await workspaceUi(context, () {
      if (move.delta != 0) return commands.moveWithin(row.id, move.delta);
      final end = parent == null
          ? repo.roots.length
          : repo.childrenOf(parent).length;
      return commands.moveCategory(row.id, parent, end);
    });
    if (!mounted || ok == null) return;
    if (!ok) {
      AppToast.show(
        context,
        message: context.strings.recordChangedReopenAndTryAgain,
      );
      return;
    }
    if (!sortingCategories) return;
    if (parent != null) setState(() => expandedCategories.add(parent));
    HapticFeedback.selectionClick();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          !sortingCategories ||
          ModalRoute.isCurrentOf(context) == false) {
        return;
      }
      final node = _handles[row.id];
      final target = node?.context;
      if (target == null || !target.mounted || !node!.canRequestFocus) return;
      node.requestFocus();
      Scrollable.ensureVisible(target, alignment: .5);
      if (!MediaQuery.supportsAnnounceOf(context)) return;
      final moved = ref.read(categoryListProvider.notifier).byId(row.id);
      if (moved == null) return;
      final items = _siblings(moved);
      final position = items.indexWhere((item) => item.id == row.id);
      if (position < 0) return;
      final order = context.strings.categoryOrderPosition(
        position + 1,
        items.length,
      );
      SemanticsService.sendAnnouncement(
        View.of(context),
        '${moved.name}, $order',
        Directionality.of(context),
      );
    });
  }
}
