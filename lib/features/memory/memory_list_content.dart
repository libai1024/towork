part of 'memory_page.dart';

extension _MemoryListContent on _MemoryPageState {
  Future<void> _onLongPressMenu(MemoryEntry entry) async {
    HapticFeedback.mediumImpact();
    final action = await showMemoryActionSheet(context);
    if (action == null || !mounted) return;
    switch (action) {
      case MemoryCardAction.edit:
        await _openEditor(existing: entry);
      case MemoryCardAction.copy:
        await copyTextWithFeedback(context, entry.content);
      case MemoryCardAction.delete:
        await _deleteEntry(entry);
    }
  }

  Future<void> _openEditor({MemoryEntry? existing}) async {
    final vault = _vault;
    if (existing == null) {
      if (await _memoryPaused()) {
        if (mounted) {
          AppToast.show(
            context,
            message: context.strings.resumeMemoryToAddAnItem,
          );
        }
        return;
      }
    }
    if (!mounted) return;
    final production = vault != null;
    final draft = await showMemoryEditSheet(
      context,
      existing: existing,
      // 生产模式仅内建 4 类；自定义类型是演示目录的能力。
      kinds: vault == null ? ref.read(memoryTypesProvider) : MemoryKind.builtIn,
      initialKindId: (_typeFilter == 'all' || _typeFilter == 'inbox')
          ? null
          : _typeFilter,
      onSave: production ? (value) => _saveVaultDraft(existing, value) : null,
    );
    if (draft == null || !mounted) return;
    // 生产模式已在 onSave 内落库并提示；此处只服务演示内存 store。
    if (production) return;
    final repo = ref.read(memoryListProvider.notifier);
    if (existing == null) {
      repo.addManual(
        content: draft.content,
        type: draft.type,
        customTypeId: draft.customTypeId,
        pinned: draft.pinned,
        occurredAt: draft.occurredAt,
        expiresAt: draft.expiresAt,
      );
      AppToast.show(context, message: context.strings.remembered);
    } else {
      repo.updateEntry(
        existing.copyWith(
          content: draft.content,
          type: draft.type,
          customTypeId: draft.customTypeId,
          pinned: draft.pinned,
          occurredAt: draft.occurredAt,
          expiresAt: draft.expiresAt,
          updatedAt: DateTime.now(),
        ),
      );
      AppToast.show(context, message: context.strings.updatedOpeneditor);
    }
  }

  /// 生产模式保存：成功后弹层才关闭；失败由弹层保留输入并已弹出提示。
  Future<bool> _saveVaultDraft(MemoryEntry? existing, MemoryDraft draft) {
    return _runVault(
      (v) => existing == null
          ? v.addManual(
              content: draft.content,
              type: draft.type,
              customTypeId: draft.customTypeId,
              pinned: draft.pinned,
              occurredAt: draft.occurredAt,
              expiresAt: draft.expiresAt,
            )
          : v.updateEntry(
              existing.copyWith(
                content: draft.content,
                type: draft.type,
                customTypeId: draft.customTypeId,
                pinned: draft.pinned,
                occurredAt: draft.occurredAt,
                expiresAt: draft.expiresAt,
                updatedAt: DateTime.now(),
              ),
            ),
      successMessage: existing == null
          ? context.strings.remembered
          : context.strings.updatedOpeneditor,
    );
  }

  /// Opens the detail sheet and dispatches confirm, discard, edit, copy,
  /// delete, or re-verified source navigation on the selected record.
  Future<void> _openDetail(MemoryEntry entry) async {
    final kinds = _vault == null
        ? ref.read(memoryTypesProvider)
        : MemoryKind.builtIn;
    final action = await showMemoryDetailSheet(
      context,
      entry: entry,
      paused: ref.read(memoryPausedViewProvider).valueOrNull ?? true,
      typeLabel: memoryEditorKind(kinds, existing: entry).displayLabel,
    );
    if (!mounted || action == null) return;
    switch (action) {
      case MemoryDetailAction.edit:
        await _openEditor(existing: entry);
      case MemoryDetailAction.delete:
        await _deleteEntry(entry);
      case MemoryDetailAction.source:
        await openMemorySource(context, ref, entry, vault: _vault);
      case MemoryDetailAction.copy:
        await copyTextWithFeedback(context, entry.content);
      case MemoryDetailAction.confirm:
        await _reviewEntries([entry], MemoryReviewDecision.confirm);
      case MemoryDetailAction.discard:
        await _reviewEntries([entry], MemoryReviewDecision.discard);
    }
  }

  Future<void> _deleteEntry(MemoryEntry entry) async {
    final confirmed = await showDeleteMemoryConfirm(context);
    if (!confirmed || !mounted) return;
    HapticFeedback.mediumImpact();
    final vault = _vault;
    if (vault == null) {
      final repository = ref.read(memoryListProvider.notifier);
      final removed = repository.removeById(entry.id);
      if (removed == null) return;
      AppToast.show(
        context,
        message: context.strings.deleted,
        actionLabel: context.strings.undo,
        duration: const Duration(seconds: 5),
        onAction: () {
          if (repository.mounted) repository.insertAt(removed.$2, removed.$1);
        },
      );
      return;
    }
    final deleted = await _runVault((v) => v.remove(entry.id));
    if (!deleted || !mounted) return;
    // 生产撤销 = 重新记住内容（新 ID），由 addManual 走完整写入校验。
    AppToast.show(
      context,
      message: context.strings.deleted,
      actionLabel: context.strings.rememberAgain,
      duration: const Duration(seconds: 5),
      onAction: () => unawaited(() async {
        try {
          await vault.addManual(
            content: entry.content,
            type: entry.type,
            customTypeId: entry.customTypeId,
            expiresAt: entry.expiresAt,
            occurredAt: entry.occurredAt,
            entities: entry.entities,
            topicKey: entry.topicKey,
            scope: entry.scope,
            aliases: entry.aliases,
            pinned: entry.pinned,
          );
        } on MemoryPersistenceFailure catch (failure) {
          if (mounted) {
            AppToast.show(context, message: _vaultFailureMessage(failure));
          }
        }
      }()),
    );
  }

  Widget _pausedBanner(AppColors c) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
    child: Row(
      children: [
        Icon(LucideIcons.shieldOff, size: 16, color: c.labelSecondary),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            context.strings.memoryIsOffNewChatsWontAdd,
            style: AppTextStyles.footnote.copyWith(
              color: c.labelSecondary,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
        AppPressable(
          semanticLabel: context.strings.resumeMemory,
          onTap: () => _togglePaused(true),
          child: Center(
            child: Text(
              context.strings.close,
              style: AppTextStyles.footnote.copyWith(color: c.labelPrimary),
            ),
          ),
        ),
      ],
    ),
  );

  Widget _list(
    MemoryLibrary library,
    bool empty,
    bool paused,
    double clearance,
  ) {
    final filtered =
        _query.isNotEmpty ||
        (_typeFilter != 'all' && _typeFilter != 'inbox') ||
        _sourceFilter != null ||
        _expiryFilter != MemoryExpiryFilter.all;

    if (_typeFilter == 'inbox') {
      return MemoryInboxView(
        entries: library.inboxEntries,
        totalPendingCount: library.totalPendingCount,
        selectedIds: _selectedPending,
        paused: paused,
        busy: _reviewingBatch,
        filtered: _query.isNotEmpty || _expiryFilter != MemoryExpiryFilter.all,
        query: _query,
        clearance: clearance,
        conflict: _reviewConflict,
        onDismissConflict: _dismissConflict,
        onToggleSelect: _togglePendingSelection,
        onToggleSelectAll: () => _toggleSelectAllPending(library.inboxEntries),
        onBatchConfirm: () =>
            _reviewSelected(library.inboxEntries, MemoryReviewDecision.confirm),
        onBatchDiscard: () =>
            _reviewSelected(library.inboxEntries, MemoryReviewDecision.discard),
        onConfirmOne: (entry) =>
            _reviewEntries([entry], MemoryReviewDecision.confirm),
        onDiscardOne: (entry) =>
            _reviewEntries([entry], MemoryReviewDecision.discard),
        onEdit: (entry) => _openEditor(existing: entry),
        onOpenDetail: _openDetail,
        onOpenSource: (entry) =>
            openMemorySource(context, ref, entry, vault: _vault),
        onClearFilters: _clearFilters,
      );
    }

    if (library.visible.isEmpty) {
      final hasPendingOnly =
          !empty && library.totalPendingCount > 0 && !filtered;
      return Padding(
        padding: EdgeInsets.fromLTRB(16, 0, 16, clearance),
        child: Column(
          children: [
            if (library.totalPendingCount > 0)
              MemoryInboxBanner(
                pendingCount: library.totalPendingCount,
                onOpenInbox: _openInbox,
              ),
            Expanded(
              child: AppEmptyState(
                icon: (empty || hasPendingOnly)
                    ? LucideIcons.brain
                    : LucideIcons.searchX,
                title: (empty || hasPendingOnly)
                    ? context.strings.noMemoriesYet
                    : context.strings.noMatchingMemories,
                actionLabel: filtered ? context.strings.clearFilters : null,
                onAction: filtered ? _clearFilters : null,
              ),
            ),
          ],
        ),
      );
    }

    final items = <Object>[
      if (library.totalPendingCount > 0) library.totalPendingCount,
      for (final group in library.groups) ...[group, ...group.entries],
    ];
    final c = AppColors.of(context);
    return ListView.builder(
      key: const ValueKey('memory-record-list'),
      padding: EdgeInsets.fromLTRB(16, 0, 16, clearance),
      itemCount: items.length,
      itemBuilder: (context, index) {
        final item = items[index];
        if (item is int) {
          return MemoryInboxBanner(pendingCount: item, onOpenInbox: _openInbox);
        }
        if (item is MemoryGroup) {
          final isFirstGroup = index == 0 || (index == 1 && items.first is int);
          return Padding(
            padding: EdgeInsets.only(top: isFirstGroup ? 8 : 18, bottom: 4),
            child: Text(
              '${item.kind.displayLabel} ${item.entries.length}',
              style: AppTextStyles.footnote.copyWith(
                color: c.labelSecondary,
                fontWeight: FontWeight.w500,
              ),
            ),
          );
        }
        final entry = item as MemoryEntry;
        return MemoryListRow(
          key: ValueKey(entry.id),
          entry: entry,
          now: library.now,
          highlight: _query,
          onTap: () => _openDetail(entry),
          onLongPress: () => _onLongPressMenu(entry),
        );
      },
    );
  }

  Widget _skeleton(double clearance) => ListView.builder(
    padding: EdgeInsets.fromLTRB(8, 4, 16, clearance),
    itemCount: 6,
    itemBuilder: (context, index) => const Padding(
      padding: EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppSkeleton(height: 15),
          SizedBox(height: 8),
          AppSkeleton(height: 12, width: 112),
        ],
      ),
    ),
  );
}
