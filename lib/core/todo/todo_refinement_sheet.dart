import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:towork/l10n/strings.dart';

import '../../app/model_settings_provider.dart';
import '../../app/providers.dart';
import '../../app/routes.dart';
import '../../app/todo/todo_refinement_service.dart';
import '../../domain/capture/capture_models.dart';
import '../../domain/models/todo.dart';
import '../../domain/todo/todo_refinement.dart';
import '../../domain/workspace/workspace_commands.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_radii.dart';
import '../../theme/app_spacing.dart';
import '../../theme/app_text_styles.dart';
import '../widgets/app_button.dart';
import '../widgets/app_sheet.dart';
import '../widgets/app_toast.dart';
import 'todo_refinement_proposal_card.dart';

export 'todo_refinement_proposal_card.dart' show todoRefinementErrorMessage;

Future<TodoRefinementAdoptionResult?> showTodoRefinementSheet(
  BuildContext context, {
  required CaptureRefinementTarget target,
  TodoRefinementKind initialKind = TodoRefinementKind.category,
}) => AppSheet.show<TodoRefinementAdoptionResult>(
  context,
  title: context.strings.todoRefineTitle,
  child: TodoRefinementSheet(
    target: target,
    initialKind: initialKind,
    closeOnAdopted: true,
  ),
);

/// Standalone optional task refinement component (V2 2.1 / 2.2).
class TodoRefinementSheet extends ConsumerStatefulWidget {
  const TodoRefinementSheet({
    super.key,
    required this.target,
    this.initialKind = TodoRefinementKind.category,
    this.closeOnAdopted = false,
    this.onAdopted,
  });

  final CaptureRefinementTarget target;
  final TodoRefinementKind initialKind;
  final bool closeOnAdopted;
  final ValueChanged<TodoRefinementAdoptionResult>? onAdopted;

  @override
  ConsumerState<TodoRefinementSheet> createState() =>
      _TodoRefinementSheetState();
}

class _TodoRefinementSheetState extends ConsumerState<TodoRefinementSheet> {
  late CaptureRefinementTarget _target = widget.target;
  late TodoRefinementKind _kind = widget.initialKind;
  TodoRefinementService? _cachedService;
  String? _activeRequestId;
  TodoRefinementSuggestion? _suggestion;
  Set<String> _selectedCallIds = const {};
  TodoRefinementFailureReason? _failure;
  bool _rejectedNotice = false;
  bool _adopting = false;

  bool get _requesting => _activeRequestId != null;
  bool get _busy => _requesting || _adopting;

  @override
  void dispose() {
    final reqId = _activeRequestId;
    if (reqId != null) _cachedService?.cancelRequest(reqId);
    super.dispose();
  }

  void _selectKind(TodoRefinementKind next) {
    if (_busy || _kind == next) return;
    final previous = _suggestion;
    final svc = _cachedService;
    if (previous != null && svc != null) {
      unawaited(
        svc
            .rejectSuggestion(
              previous,
              expectedSuggestionId: previous.suggestionId,
              expectedProposalDigest: previous.proposalDigest,
            )
            .catchError((Object _) {}),
      );
    }
    setState(() {
      _kind = next;
      _suggestion = null;
      _selectedCallIds = const {};
      _failure = null;
      _rejectedNotice = false;
    });
  }

  CaptureRefinementTarget? _refreshTargetFromStore() {
    final reader = ref.read(todoListProvider.notifier);
    final items = <CaptureRefinementItem>[];
    for (final old in _target.items) {
      final current = reader.byId(old.todoId);
      if (current == null ||
          current.status == TodoStatus.done ||
          current.status == TodoStatus.cancelled) {
        continue;
      }
      items.add(
        CaptureRefinementItem(
          todoId: current.id,
          expectedVersion: current.version,
          title: current.title,
          dueAt: current.dueAt,
          categoryId: current.categoryId,
        ),
      );
    }
    if (items.isEmpty) return null;
    return CaptureRefinementTarget(
      captureId: _target.captureId,
      operationId: _target.operationId,
      items: items,
    );
  }

  Future<void> _generate({
    required int? expectedConfigVersion,
    bool refreshStaleTarget = false,
  }) async {
    if (_busy) return;
    var activeTarget = _target;
    if (refreshStaleTarget) {
      final refreshed = _refreshTargetFromStore();
      if (refreshed == null) {
        setState(() {
          _suggestion = null;
          _failure = TodoRefinementFailureReason.sourceUndone;
        });
        return;
      }
      activeTarget = _target = refreshed;
    }

    final reqId = newWorkspaceId('refine');
    setState(() {
      _activeRequestId = reqId;
      _suggestion = null;
      _selectedCallIds = const {};
      _failure = null;
      _rejectedNotice = false;
    });

    try {
      final service = await ref.read(todoRefinementServiceProvider.future);
      if (!mounted || _activeRequestId != reqId) return;
      if (service == null) {
        setState(() {
          _activeRequestId = null;
          _failure = TodoRefinementFailureReason.storageFailure;
        });
        return;
      }
      _cachedService = service;
      final suggestion = await service.requestSuggestion(
        target: activeTarget,
        kind: _kind,
        expectedConfigVersion: expectedConfigVersion,
        requestId: reqId,
      );
      if (!mounted || _activeRequestId != reqId) return;
      setState(() {
        _activeRequestId = null;
        _suggestion = suggestion;
        _selectedCallIds = suggestion.toolCallIds.toSet();
      });
    } on TodoRefinementException catch (error) {
      if (!mounted || _activeRequestId != reqId) return;
      setState(() {
        _activeRequestId = null;
        if (error.reason != TodoRefinementFailureReason.cancelled) {
          _failure = error.reason;
        }
      });
    } on Object {
      if (!mounted || _activeRequestId != reqId) return;
      setState(() {
        _activeRequestId = null;
        _failure = TodoRefinementFailureReason.storageFailure;
      });
    }
  }

  void _stop() {
    final reqId = _activeRequestId;
    if (reqId == null) return;
    _cachedService?.cancelRequest(reqId);
    setState(() => _activeRequestId = null);
  }

  Future<void> _adopt() async {
    final suggestion = _suggestion;
    if (_busy || suggestion == null || _selectedCallIds.isEmpty) return;
    setState(() {
      _adopting = true;
      _failure = null;
    });
    try {
      final service =
          _cachedService ??
          await ref.read(todoRefinementServiceProvider.future);
      if (!mounted || service == null) return;
      _cachedService = service;
      final orderedSelected = [
        for (final id in suggestion.toolCallIds)
          if (_selectedCallIds.contains(id)) id,
      ];
      final result = await service.adoptSuggestion(
        suggestion,
        expectedSuggestionId: suggestion.suggestionId,
        expectedProposalDigest: suggestion.proposalDigest,
        selectedToolCallIds: orderedSelected,
      );
      if (!mounted) return;
      final l10n = context.strings;
      AppToast.show(
        context,
        message: l10n.todoRefineAppliedToast,
        actionLabel: l10n.undo,
        duration: const Duration(seconds: 6),
        onAction: () {
          unawaited(
            service.undoAdoption(result.receipt).catchError((Object _) {}),
          );
        },
      );
      widget.onAdopted?.call(result);
      if (widget.closeOnAdopted) {
        AppSheet.finish<TodoRefinementAdoptionResult>(context, result);
        return;
      }
      final refreshed = _refreshTargetFromStore();
      setState(() {
        _adopting = false;
        _suggestion = null;
        _selectedCallIds = const {};
        if (refreshed != null) _target = refreshed;
      });
    } on TodoRefinementException catch (error) {
      if (!mounted) return;
      setState(() {
        _adopting = false;
        _suggestion = null;
        _selectedCallIds = const {};
        _failure = error.reason;
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _adopting = false;
        _failure = TodoRefinementFailureReason.storageFailure;
      });
    }
  }

  Future<void> _reject() async {
    final suggestion = _suggestion;
    if (_busy || suggestion == null) return;
    final service =
        _cachedService ?? await ref.read(todoRefinementServiceProvider.future);
    if (service != null) {
      _cachedService = service;
      try {
        await service.rejectSuggestion(
          suggestion,
          expectedSuggestionId: suggestion.suggestionId,
          expectedProposalDigest: suggestion.proposalDigest,
        );
      } on Object {
        // Rejection makes zero mutations; still clear the local preview.
      }
    }
    if (!mounted) return;
    setState(() {
      _suggestion = null;
      _selectedCallIds = const {};
      _failure = null;
      _rejectedNotice = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(todoListProvider);
    final c = AppColors.of(context);
    final s = context.strings;
    final models = ref.watch(todoRefinementModelTargetProvider);
    final unavailable = models != null && models.hasError && !models.isLoading;
    final modelTarget = models?.asData?.value;
    final missingKey =
        modelTarget != null && modelTarget.label == null && !unavailable;
    final suggestion = _suggestion;
    final canRetryWithRefresh =
        _failure == TodoRefinementFailureReason.versionConflict ||
        _failure == TodoRefinementFailureReason.configurationChanged;

    return SingleChildScrollView(
      key: const ValueKey('todo-refinement-sheet'),
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.xs,
        AppSpacing.md,
        AppSpacing.md,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(AppSpacing.sm),
            decoration: BoxDecoration(
              color: c.bgSecondary,
              borderRadius: AppRadii.brLg,
            ),
            child: Text(
              _target.items.length == 1
                  ? _target.items.single.title
                  : s.todoRefineTargetCount(_target.items.length),
              style: AppTextStyles.subhead.copyWith(color: c.labelPrimary),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            children: [
              for (final option in TodoRefinementKind.values)
                AppButton(
                  key: ValueKey('todo-refine-kind-${option.name}'),
                  label: todoRefinementKindLabel(s, option),
                  icon: todoRefinementKindIcon(option),
                  type: _kind == option
                      ? AppButtonType.secondary
                      : AppButtonType.chip,
                  selected: _kind == option,
                  enabled: !_busy,
                  maxLabelLines: null,
                  onPressed: () => _selectKind(option),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          if (_rejectedNotice && suggestion == null && _failure == null) ...[
            Semantics(
              liveRegion: true,
              child: Text(
                s.todoRefineRejectedNotice,
                key: const ValueKey('todo-refine-rejected-notice'),
                style: AppTextStyles.footnote.copyWith(color: c.labelSecondary),
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
          if (_failure case final reason?) ...[
            Semantics(
              liveRegion: true,
              container: true,
              child: Container(
                key: const ValueKey('todo-refine-error'),
                width: double.infinity,
                padding: const EdgeInsets.all(AppSpacing.sm),
                decoration: BoxDecoration(
                  color: c.overdueSurface,
                  borderRadius: AppRadii.brLg,
                ),
                child: Text(
                  todoRefinementErrorMessage(s, reason),
                  style: AppTextStyles.footnote.copyWith(color: c.red),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
          TodoRefinementModelBar(
            modelTarget: modelTarget,
            unavailable: unavailable,
            missingKey: missingKey,
            modelsLoading: models?.isLoading == true,
            requesting: _requesting,
            hasSuggestion: suggestion != null,
            hasFailure: _failure != null,
            onStop: _stop,
            onOpenModels: () =>
                GoRouter.maybeOf(context)?.push(AppRoutes.modelAccounts),
            onReloadModels: () => ref.invalidate(modelAccountsProvider),
            onGenerate: () => _generate(
              expectedConfigVersion: modelTarget?.version,
              refreshStaleTarget: canRetryWithRefresh,
            ),
          ),
          if (suggestion != null) ...[
            const SizedBox(height: AppSpacing.sm),
            TodoRefinementProposalCard(
              suggestion: suggestion,
              selectedCallIds: _selectedCallIds,
              busy: _busy,
              adopting: _adopting,
              onToggleCall: (id, checked) => setState(() {
                _selectedCallIds = checked
                    ? {..._selectedCallIds, id}
                    : _selectedCallIds.difference({id});
              }),
              onReject: _reject,
              onAdopt: _adopt,
            ),
          ],
        ],
      ),
    );
  }
}
