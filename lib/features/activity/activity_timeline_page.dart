import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:towork/l10n/strings.dart';

import '../../app/activity/activity_providers.dart';
import '../../app/exports.dart';
import '../../app/providers.dart';
import '../../app/routes.dart';
import '../../app/workspace_clock.dart';
import '../../core/todo/todo_detail_sheet.dart';
import '../../core/widgets/app_toast.dart';
import '../../core/widgets/workspace_nav_bar.dart';
import '../../domain/local_calendar.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_spacing.dart';
import 'widgets/activity_event_list.dart';
import 'widgets/activity_filter_header.dart';
import 'widgets/activity_sheets.dart';

class ActivityTimelinePage extends ConsumerStatefulWidget {
  const ActivityTimelinePage({
    super.key,
    this.initialUnit,
    this.initialDate,
    this.initialCategoryId,
  });

  final String? initialUnit;
  final String? initialDate;
  final String? initialCategoryId;

  @override
  ConsumerState<ActivityTimelinePage> createState() =>
      _ActivityTimelinePageState();
}

class _ActivityTimelinePageState extends ConsumerState<ActivityTimelinePage> {
  final _searchCtrl = TextEditingController();
  late ActivityPeriodUnit _unit;
  late DateTime _anchor;
  late String _categorySelection;
  ActivityEventKind? _kindFilter;
  String _searchQuery = '';

  final _events = <ActivityEvent>[];
  ActivityCursor? _cursor;
  ActivityPeriodSummary _summary = const ActivityPeriodSummary(
    created: 0,
    completed: 0,
    rescheduled: 0,
    cancelled: 0,
  );
  OnThisDaySummary? _onThisDay;
  bool _loading = false;
  bool _exporting = false;
  Object? _error;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _unit = switch (widget.initialUnit) {
      'day' => ActivityPeriodUnit.day,
      'week' => ActivityPeriodUnit.week,
      _ => ActivityPeriodUnit.month,
    };
    final now = ref.read(workspaceNowProvider)();
    final parsed = widget.initialDate == null
        ? null
        : DateTime.tryParse(widget.initialDate!);
    _anchor = dayOnly(parsed ?? now);
    _categorySelection = (widget.initialCategoryId?.isNotEmpty ?? false)
        ? widget.initialCategoryId!
        : activityCategoryAll;
    _reload(reset: true);
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  bool get _hasActiveFilters =>
      _searchQuery.trim().isNotEmpty ||
      _kindFilter != null ||
      _categorySelection != activityCategoryAll;

  ({Set<String>? categoryIds, bool uncategorizedOnly}) _resolveCategoryScope() {
    if (_categorySelection == activityCategoryAll) {
      return (categoryIds: null, uncategorizedOnly: false);
    }
    if (_categorySelection == activityCategoryUncategorized) {
      return (categoryIds: null, uncategorizedOnly: true);
    }
    final subtree = ref
        .read(categoryListProvider.notifier)
        .subtreeIds(_categorySelection);
    return (
      categoryIds: subtree.isEmpty ? {_categorySelection} : subtree,
      uncategorizedOnly: false,
    );
  }

  Future<void> _reload({bool reset = false}) async {
    if (_loading && !reset) return;
    final token = ++_generation;
    setState(() {
      if (reset) {
        _events.clear();
        _cursor = null;
      }
      _loading = true;
      _error = null;
    });
    try {
      final store = await ref.read(activityQueryStoreProvider.future);
      final bounds = activityPeriodBounds(_anchor, _unit);
      final cat = _resolveCategoryScope();
      final page = await store.queryPage(
        start: bounds.start,
        end: bounds.end,
        kinds: _kindFilter == null ? null : {_kindFilter!},
        categoryIds: cat.categoryIds,
        uncategorizedOnly: cat.uncategorizedOnly,
        searchQuery: _searchQuery,
        includeUndone: _kindFilter == null,
        after: reset ? null : _cursor,
      );
      ActivityPeriodSummary? summary;
      OnThisDaySummary? memories;
      if (reset) {
        summary = await store.summarizePeriod(
          start: bounds.start,
          end: bounds.end,
          categoryIds: cat.categoryIds,
          uncategorizedOnly: cat.uncategorizedOnly,
        );
        final today = ref.read(workspaceNowProvider)();
        memories = await store.loadOnThisDay(today);
      }
      if (!mounted || token != _generation) return;
      setState(() {
        _events.addAll(page.items);
        _cursor = page.next;
        if (summary != null) _summary = summary;
        if (memories != null) _onThisDay = memories;
        _loading = false;
      });
    } on Object catch (error) {
      if (!mounted || token != _generation) return;
      setState(() {
        _loading = false;
        _error = error;
      });
    }
  }

  Future<void> _pickDate() async {
    final now = ref.read(workspaceNowProvider)();
    final chosen = await showDatePicker(
      context: context,
      firstDate: DateTime(1970),
      lastDate: DateTime(now.year + 50, 12, 31),
      initialDate: _anchor,
    );
    if (chosen == null || !mounted) return;
    setState(() => _anchor = dayOnly(chosen));
    await _reload(reset: true);
  }

  Future<void> _openTodoById(String todoId, {String? eventId}) async {
    try {
      final store = await ref.read(activityQueryStoreProvider.future);
      if (eventId != null) {
        final check = await store.inspectEventSource(eventId);
        if (!mounted) return;
        if (!check.todoAvailable) {
          AppToast.show(
            context,
            message: context.strings.activityTimelineSourceDeletedNotice,
          );
          await _reload(reset: true);
          return;
        }
      }
      if (!mounted) return;
      await showTodoDetailSheet(context, todoId);
      if (mounted) await _reload(reset: true);
    } on Object {
      if (mounted) {
        AppToast.show(
          context,
          message: context.strings.activityTimelineLoadFailed,
        );
      }
    }
  }

  Future<void> _inspectSource(ActivityEvent event) async {
    try {
      final store = await ref.read(activityQueryStoreProvider.future);
      final inspection = await store.inspectEventSource(event.eventId);
      if (!mounted) return;
      if (inspection.status == ActivitySourceStatus.sourceDeleted) {
        AppToast.show(
          context,
          message: context.strings.activityTimelineSourceDeletedNotice,
        );
        await _reload(reset: true);
        return;
      }
      await showActivitySourceSheet(
        context,
        ref,
        inspection: inspection,
        onOpenTodo: (id) => _openTodoById(id),
        onClearTranscript: (captureId) async {
          await store.clearEventTranscript(captureId);
          if (mounted) await _reload(reset: true);
        },
      );
    } on Object {
      if (mounted) {
        AppToast.show(
          context,
          message: context.strings.activityTimelineLoadFailed,
        );
      }
    }
  }

  Future<void> _dismissOnThisDay() async {
    final store = await ref.read(activityQueryStoreProvider.future);
    await store.setOnThisDayDismissed(true);
    if (!mounted) return;
    setState(() {
      _onThisDay = OnThisDaySummary(
        dismissed: true,
        lastMonthDate: _onThisDay?.lastMonthDate,
        lastYearDate: _onThisDay?.lastYearDate,
      );
    });
  }

  Future<void> _exportMonthly() async {
    if (_exporting) return;
    final chosen = await showActivityExportMonthSheet(
      context,
      initialYear: _anchor.year,
      initialMonth: _anchor.month,
    );
    if (chosen == null || !mounted) return;
    setState(() => _exporting = true);
    try {
      final store = await ref.read(activityQueryStoreProvider.future);
      if (!mounted) return;
      final exporter = ref.read(fileExportProvider);
      final categories = {
        for (final c in ref.read(categoryListProvider)) c.id: c.name,
      };
      final l10n = context.strings;
      final receipt = await exportActivityMonthMarkdown(
        exporter: exporter,
        store: store,
        year: chosen.year,
        month: chosen.month,
        categoryNames: categories,
        l10n: l10n,
        active: () => mounted,
      );
      if (!mounted || receipt == null) return;
      AppToast.show(
        context,
        message: receipt.picked
            ? l10n.exportFileSaved
            : l10n.exported(receipt.name),
      );
    } on Object {
      if (mounted) {
        AppToast.show(context, message: context.strings.exportFailedTryAgain);
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(activityRevisionProvider, (prev, next) {
      if (prev?.valueOrNull != null && next.valueOrNull != prev?.valueOrNull) {
        _reload(reset: true);
      }
    });
    final c = AppColors.of(context);
    final s = context.strings;
    final categories = ref.watch(categoryListProvider);
    final categoryNames = {for (final item in categories) item.id: item.name};
    final now = ref.watch(workspaceClockProvider).now;
    final showOnThisDay =
        _searchQuery.trim().isEmpty &&
        (_onThisDay?.hasVisibleMemories ?? false);

    return Scaffold(
      backgroundColor: c.bgGround,
      body: SafeArea(
        child: Column(
          children: [
            WorkspaceNavBar(
              title: s.activityTimelineTitle,
              onBack: () => context.popOrGo(AppRoutes.home),
              actions: [
                WorkspaceToolbarGroup(
                  children: [
                    WorkspaceToolbarAction(
                      key: const ValueKey('activity-export-monthly-btn'),
                      icon: LucideIcons.download,
                      label: s.activityTimelineExportMonthlyAction,
                      onTap: _exporting ? null : _exportMonthly,
                    ),
                  ],
                ),
              ],
            ),
            ActivityTimelineFilterHeader(
              unit: _unit,
              anchor: _anchor,
              now: now,
              summary: _summary,
              categorySelection: _categorySelection,
              kindFilter: _kindFilter,
              categories: categories,
              categoryNames: categoryNames,
              onUnitChanged: (nextUnit) {
                setState(() => _unit = nextUnit);
                _reload(reset: true);
              },
              onPrevPeriod: () {
                setState(
                  () => _anchor = shiftActivityAnchor(_anchor, _unit, -1),
                );
                _reload(reset: true);
              },
              onNextPeriod: () {
                setState(
                  () => _anchor = shiftActivityAnchor(_anchor, _unit, 1),
                );
                _reload(reset: true);
              },
              onPickDate: _pickDate,
              onJumpCurrent: () {
                setState(() => _anchor = dayOnly(now));
                _reload(reset: true);
              },
              onCategoryChanged: (next) {
                setState(() => _categorySelection = next);
                _reload(reset: true);
              },
              onKindChanged: (kind) {
                setState(() => _kindFilter = kind);
                _reload(reset: true);
              },
            ),
            Expanded(
              child: ActivityTimelineEventList(
                events: _events,
                onThisDay: _onThisDay,
                showOnThisDay: showOnThisDay,
                hasActiveFilters: _hasActiveFilters,
                loading: _loading,
                hasMore: _cursor != null,
                error: _error,
                categoryNames: categoryNames,
                onRefresh: () => _reload(reset: true),
                onLoadMore: _reload,
                onClearFilters: () {
                  _searchCtrl.clear();
                  setState(() {
                    _searchQuery = '';
                    _kindFilter = null;
                    _categorySelection = activityCategoryAll;
                  });
                  _reload(reset: true);
                },
                onOpenEventTodo: (ev) =>
                    _openTodoById(ev.entityId, eventId: ev.eventId),
                onInspectEventSource: _inspectSource,
                onJumpToDate: (date) {
                  setState(() {
                    _unit = ActivityPeriodUnit.day;
                    _anchor = dayOnly(date);
                  });
                  _reload(reset: true);
                },
                onDismissOnThisDay: _dismissOnThisDay,
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.md,
                AppSpacing.xs,
                AppSpacing.md,
                AppSpacing.sm,
              ),
              child: WorkspaceSearchField(
                key: const ValueKey('activity-search-field'),
                controller: _searchCtrl,
                hint: s.activityTimelineSearchHint,
                literal: true,
                onChanged: (value) {
                  setState(() => _searchQuery = value);
                  _reload(reset: true);
                },
                onClear: () {
                  _searchCtrl.clear();
                  setState(() => _searchQuery = '');
                  _reload(reset: true);
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
