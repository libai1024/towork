import 'package:towork/l10n/repository_messages.dart';
import 'package:towork/l10n/strings.dart';

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../app/memory_persistence_provider.dart';
import '../../app/providers.dart';
import '../../app/workspace_clock.dart';
import '../../app/memory_type_providers.dart';
import '../../app/routes.dart';
import '../../core/widgets/app_confirm_dialog.dart';
import '../../core/widgets/app_empty_state.dart';
import '../../core/widgets/app_pressable.dart';
import '../../core/widgets/app_skeleton.dart';
import '../../core/widgets/app_toast.dart';
import '../../core/widgets/clipboard_feedback.dart';
import '../../core/widgets/workspace_bottom_bar.dart';
import '../../core/widgets/workspace_dock_layer.dart';
import '../../core/widgets/workspace_nav_bar.dart';
import '../../core/widgets/workspace_scope_rail.dart';
import '../../domain/models/models.dart';
import '../../domain/repositories/memory_persistence.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_text_styles.dart';
import 'view_models/memory_library.dart';
import 'widgets/memory_detail_sheet.dart';
import 'widgets/memory_edit_sheet.dart';
import 'widgets/memory_inbox_view.dart';
import 'widgets/memory_kind_label.dart';
import 'widgets/memory_list_row.dart';
import 'widgets/memory_sheets.dart';
import 'widgets/memory_source_navigation.dart';
import 'widgets/memory_type_sheet.dart';

part 'memory_list_content.dart';

/// Narrow type index, compact grouped records, and floating search controls.
class MemoryPage extends ConsumerStatefulWidget {
  const MemoryPage({super.key});
  @override
  ConsumerState<MemoryPage> createState() => _MemoryPageState();
}

class _MemoryPageState extends ConsumerState<MemoryPage> {
  final _searchController = TextEditingController();
  final _searchFocus = FocusNode();
  Timer? _debounce;
  String _query = '';
  String _typeFilter = 'all';
  MemorySource? _sourceFilter;
  MemoryExpiryFilter _expiryFilter = MemoryExpiryFilter.all;

  /// 生产模式（SQLite 持久化）下的控制器与页面侧镜像；演示模式恒为 null。
  MemoryVaultController? _vault;
  void Function()? _detachVault;
  List<MemoryEntry> _vaultEntries = const [];
  bool _vaultSynced = false;
  final Set<String> _selectedPending = <String>{};
  MemoryBatchConflictBannerData? _reviewConflict;
  bool _reviewingBatch = false;

  @override
  void dispose() {
    _debounce?.cancel();
    _detachVault?.call();
    _detachVault = null;
    _vault = null;
    _searchController.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  /// 控制器 state 不在 Riverpod 树内（且为受保护成员），页面用监听镜像保持
  /// UI 同步：初次绑定由 fireImmediately 回填字段，后续变更走 setState。
  void _bindVault(MemoryVaultController? vault) {
    if (identical(vault, _vault)) return;
    _detachVault?.call();
    _detachVault = null;
    _vault = vault;
    _vaultEntries = const [];
    _vaultSynced = false;
    _selectedPending.clear();
    _reviewConflict = null;
    if (vault != null) {
      _detachVault = vault.addListener((entries) {
        if (!mounted) return;
        _selectedPending.retainWhere(
          (id) => entries.any((e) => e.id == id && e.isPendingReview),
        );
        if (_vaultSynced) {
          setState(() => _vaultEntries = entries);
        } else {
          _vaultEntries = entries;
          _vaultSynced = true;
        }
      }, fireImmediately: true);
    }
  }

  String _vaultFailureMessage(MemoryPersistenceFailure failure) =>
      switch (failure.code) {
        MemoryPersistenceFailureCode.paused =>
          context.strings.memoryIsPausedResumeItInSettings,
        MemoryPersistenceFailureCode.sourceUnavailable =>
          context.strings.memorySourceUnavailable,
        MemoryPersistenceFailureCode.validation =>
          context.strings.invalidContentOrType,
        _ => context.strings.couldntSaveTryAgain,
      };

  /// 生产命令包装：失败弹轻提示并返回 false（调用方保留输入/弹层）。
  Future<bool> _runVault(
    Future<void> Function(MemoryVaultController vault) command, {
    String? successMessage,
  }) async {
    final vault = _vault;
    if (vault == null) return false;
    try {
      await command(vault);
    } on MemoryPersistenceFailure catch (failure) {
      if (mounted) {
        AppToast.show(context, message: _vaultFailureMessage(failure));
      }
      return false;
    }
    if (mounted && successMessage != null) {
      AppToast.show(context, message: successMessage);
    }
    return true;
  }

  Future<bool> _memoryPaused() async {
    try {
      return await ref.read(memoryPausedViewProvider.future);
    } catch (_) {
      // Fail closed if the workspace pause state cannot be read.
      return true;
    }
  }

  void _clearSearch() {
    _debounce?.cancel();
    _searchController.clear();
    setState(() => _query = '');
  }

  void _clearFilters() {
    _clearSearch();
    setState(() {
      _typeFilter = 'all';
      _sourceFilter = null;
      _expiryFilter = MemoryExpiryFilter.all;
    });
  }

  Future<void> _addType() async {
    final name = await showMemoryTypeSheet(
      context,
      ref.read(memoryTypesProvider),
    );
    if (name == null || !mounted) return;
    try {
      final kind = ref.read(memoryTypesProvider.notifier).add(name);
      setState(() => _typeFilter = kind.id);
    } on RepositoryException catch (error) {
      AppToast.show(context, message: repositoryErrorMessage(error));
    }
  }

  void _dismissConflict() => setState(() => _reviewConflict = null);
  void _openInbox() => setState(() => _typeFilter = 'inbox');

  void _togglePendingSelection(String id) {
    setState(() {
      if (!_selectedPending.remove(id)) _selectedPending.add(id);
    });
  }

  void _toggleSelectAllPending(List<MemoryEntry> visible) {
    setState(() {
      final allSelected =
          visible.isNotEmpty &&
          visible.every((entry) => _selectedPending.contains(entry.id));
      if (allSelected) {
        for (final entry in visible) {
          _selectedPending.remove(entry.id);
        }
      } else {
        for (final entry in visible) {
          _selectedPending.add(entry.id);
        }
      }
    });
  }

  Future<void> _reviewSelected(
    List<MemoryEntry> visible,
    MemoryReviewDecision decision,
  ) async {
    final targets = [
      for (final entry in visible)
        if (_selectedPending.contains(entry.id)) entry,
    ];
    if (targets.isEmpty) return;
    await _reviewEntries(targets, decision);
  }

  Future<void> _reviewEntries(
    List<MemoryEntry> targets,
    MemoryReviewDecision decision,
  ) async {
    final vault = _vault;
    if (vault == null || _reviewingBatch || targets.isEmpty) return;
    if (decision == MemoryReviewDecision.discard) {
      final l = context.strings;
      final accepted = await showAppConfirmDialog(
        context,
        title: l.memoryReviewDiscardTitle(targets.length),
        message: l.memoryReviewDiscardWarning,
        confirmLabel: l.memoryReviewDiscardCount(targets.length),
        destructive: true,
      );
      if (!accepted || !mounted || _reviewingBatch || vault != _vault) return;
    }
    final beforeById = {for (final entry in targets) entry.id: entry.content};
    final versionTargets = <MemoryVersionTarget>[
      for (final entry in targets)
        (id: entry.id, expectedVersion: entry.version),
    ];
    setState(() {
      _reviewingBatch = true;
      _reviewConflict = null;
    });
    try {
      await vault.reviewBatch(versionTargets, decision);
      if (!mounted) return;
      setState(() {
        _reviewingBatch = false;
        for (final entry in targets) {
          _selectedPending.remove(entry.id);
        }
      });
      final l = context.strings;
      AppToast.show(
        context,
        message: decision == MemoryReviewDecision.confirm
            ? l.memoryReviewConfirmedToast(targets.length)
            : l.memoryReviewDiscardedToast(targets.length),
      );
    } on MemoryPersistenceFailure catch (failure) {
      if (!mounted) return;
      if (failure.code == MemoryPersistenceFailureCode.versionConflict ||
          failure.code == MemoryPersistenceFailureCode.sourceUnavailable ||
          failure.code == MemoryPersistenceFailureCode.epochChanged) {
        setState(() {
          _reviewingBatch = false;
          _selectedPending.clear();
          _reviewConflict = MemoryBatchConflictBannerData(
            epochChanged:
                failure.code == MemoryPersistenceFailureCode.epochChanged,
            items: [
              for (final item in failure.conflicts)
                (
                  id: item.id,
                  before: beforeById[item.id] ?? item.id,
                  reason: item.reason,
                  after: item.currentContent,
                ),
            ],
          );
        });
        return;
      }
      setState(() => _reviewingBatch = false);
      AppToast.show(context, message: _vaultFailureMessage(failure));
    }
  }

  Future<void> _togglePaused(bool paused) async {
    if (!paused) {
      final confirmed = await showPauseMemoryConfirm(context);
      if (!confirmed || !mounted) return;
    }
    if (!mounted) return;
    try {
      await ref.read(setMemoryPausedProvider)(!paused);
    } catch (_) {
      if (mounted) {
        AppToast.show(context, message: context.strings.couldntSaveTryAgain);
      }
      return;
    }
    if (mounted && paused) {
      AppToast.show(context, message: context.strings.memoryRestored);
    }
  }

  Future<void> _clearAll(int total) async {
    final confirmed = await showClearAllConfirm(context, total);
    if (!confirmed || !mounted) return;
    HapticFeedback.heavyImpact();
    if (_vault == null) {
      ref.read(memoryListProvider.notifier).clearAll();
      AppToast.show(context, message: context.strings.memoryCleared);
      return;
    }
    await _runVault(
      (v) => v.clearAll(),
      successMessage: context.strings.memoryCleared,
    );
  }

  /// Opens source and retention filters and applies changes if confirmed.
  Future<void> _openMoreFilters() async {
    final result = await showMoreFilterSheet(
      context,
      initialSource: _sourceFilter,
      initialExpiry: _expiryFilter,
    );
    if (result != null && mounted) {
      setState(() {
        _sourceFilter = result.$1;
        _expiryFilter = result.$2;
      });
    }
  }

  /// Dispatches library-wide filter, rules, and hold-to-clear actions.
  Future<void> _openMore() async {
    final action = await showMemoryLibraryMenu(context);
    if (!mounted) return;
    if (action == 'filter') {
      await _openMoreFilters();
    } else if (action == 'rules') {
      await showMemoryRules(context);
    } else if (action == 'clear') {
      await _clearAll(
        _vault == null
            ? ref.read(memoryListProvider).length
            : _vaultEntries.length,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final vaultAsync = ref.watch(memoryVaultProvider);
    final ready = vaultAsync.hasValue && !vaultAsync.hasError;
    final vault = ready ? vaultAsync.value : null;
    _bindVault(vault);
    final all = !ready
        ? const <MemoryEntry>[]
        : vault == null
        ? ref.watch(memoryListProvider)
        : _vaultEntries;
    final kinds = vault == null
        ? ref.watch(memoryTypesProvider)
        : MemoryKind.builtIn;
    final pauseView = ref.watch(memoryPausedViewProvider);
    final paused = pauseView.valueOrNull ?? false;
    final library = MemoryLibrary(
      entries: all,
      kinds: kinds,
      now: ref.watch(workspaceClockProvider).now,
      selectedId: _typeFilter,
      query: _query,
      source: _sourceFilter,
      expiry: _expiryFilter,
    );
    return Scaffold(
      backgroundColor: c.bgGround,
      body: SafeArea(
        child: Column(
          children: [
            WorkspaceNavBar(
              title: context.strings.memoryLibrary,
              onBack: () =>
                  context.canPop() ? context.pop() : context.go(AppRoutes.home),
              actions: [
                WorkspaceToolbarGroup(
                  children: [
                    WorkspaceToolbarAction(
                      icon: paused ? LucideIcons.shieldOff : LucideIcons.brain,
                      label: context.strings.memoryOffModeIs(
                        paused
                            ? context.strings.onLabel
                            : context.strings.close,
                      ),
                      active: paused,
                      onTap: ready && pauseView.hasValue && !pauseView.hasError
                          ? () => _togglePaused(paused)
                          : null,
                    ),
                    WorkspaceToolbarAction(
                      icon: LucideIcons.ellipsis,
                      label: context.strings.moreActions,
                      active:
                          _sourceFilter != null ||
                          _expiryFilter != MemoryExpiryFilter.all,
                      onTap: ready ? _openMore : null,
                    ),
                  ],
                ),
              ],
            ),
            Expanded(
              child: WorkspaceDockLayer(
                content: (_, clearance) => Column(
                  children: [
                    if (paused) _pausedBanner(c),
                    Expanded(
                      child: WorkspaceScopeLayout(
                        items: [
                          if (vault != null || library.totalPendingCount > 0)
                            WorkspaceScopeItem(
                              id: 'inbox',
                              label: context.strings.memoryInboxTab,
                              count: library.counts['inbox'],
                            ),
                          WorkspaceScopeItem(
                            id: 'all',
                            label: context.strings.allLabel,
                            count: library.counts['all'],
                          ),
                          for (final kind in kinds)
                            WorkspaceScopeItem(
                              id: kind.id,
                              label: kind.displayLabel,
                              count: library.counts[kind.id],
                            ),
                        ],
                        selectedId: _typeFilter,
                        onSelected: (id) => setState(() => _typeFilter = id),
                        onAdd: ready && vault == null ? _addType : null,
                        child: vaultAsync.hasError
                            ? AppEmptyState(
                                icon: LucideIcons.cloudOff,
                                title: context.strings.couldntLoadMemories,
                                actionLabel: context.strings.retry,
                                onAction: () =>
                                    ref.invalidate(memoryVaultProvider),
                              )
                            : !vaultAsync.hasValue
                            ? _skeleton(clearance)
                            : _list(library, all.isEmpty, paused, clearance),
                      ),
                    ),
                  ],
                ),
                dock: WorkspaceBottomBar(
                  searchController: _searchController,
                  focusNode: _searchFocus,
                  hint: context.strings.searchMemories,
                  addLabel: context.strings.newMemory,
                  onAdd: ready ? _openEditor : null,
                  onClear: _clearSearch,
                  onSearchChanged: (value) {
                    setState(() {});
                    _debounce?.cancel();
                    _debounce = Timer(const Duration(milliseconds: 250), () {
                      if (mounted) setState(() => _query = value);
                    });
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
