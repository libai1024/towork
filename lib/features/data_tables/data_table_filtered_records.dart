part of 'data_table_detail_page.dart';

/// A filter session owns its pages. Removing the filters disposes it, even
/// when the same filters are applied again before SQLite finishes reading.
class _FilteredRecords extends StatefulWidget {
  const _FilteredRecords({
    required this.table,
    required this.rows,
    required this.onRowActions,
    required this.search,
    required this.query,
    required this.filters,
    required this.sort,
    required this.highlighted,
    required this.empty,
    required this.onClear,
  });

  final DataTableDef table;
  final List<DataRow> rows;
  final ValueChanged<DataRow> onRowActions;
  final BusinessRowSearch search;
  final String query;
  final List<RowFilterCondition> filters;
  final RowOrder sort;
  final Set<String> highlighted;
  final Widget Function() empty;
  final VoidCallback onClear;

  @override
  State<_FilteredRecords> createState() => _FilteredRecordsState();
}

class _FilteredRecordsState extends State<_FilteredRecords> {
  int _generation = 0;
  bool _running = false;
  bool _failed = false;
  List<Map<String, Object?>> _items = const [];
  int _total = 0;
  String? _next;

  @override
  void initState() {
    super.initState();
    _restart();
  }

  @override
  void didUpdateWidget(_FilteredRecords oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.search != oldWidget.search ||
        widget.table.id != oldWidget.table.id ||
        widget.table.version != oldWidget.table.version ||
        widget.table.schemaVersion != oldWidget.table.schemaVersion ||
        widget.filters != oldWidget.filters ||
        widget.query != oldWidget.query ||
        widget.sort != oldWidget.sort ||
        !_sameRows(oldWidget.rows, widget.rows)) {
      _restart();
    }
  }

  // History and unrelated workspace commits can rebuild a projection. A
  // count or sum of versions would miss replacement rows and same-size edits.
  bool _sameRows(List<DataRow> before, List<DataRow> after) {
    if (identical(before, after)) return true;
    if (before.length != after.length) return false;
    for (var i = 0; i < before.length; i++) {
      final a = before[i], b = after[i];
      if (identical(a, b)) continue;
      if (a.id != b.id ||
          a.updatedAt != b.updatedAt ||
          a.version != b.version ||
          a.source != b.source ||
          !mapEquals(a.values, b.values)) {
        return false;
      }
    }
    return true;
  }

  bool get _tooLong => widget.query.length > BusinessQueries.maxQueryLength;

  void _restart() {
    _generation++;
    _items = const [];
    _next = null;
    _total = 0;
    _failed = false;
    if (!_running && !_tooLong) unawaited(_load());
  }

  void _loadPage() {
    if (_running) return;
    setState(() => _failed = false);
    unawaited(_load());
  }

  // Run only one query at a time. Changes during a page read invalidate
  // both its results and its errors, then start the newest first page.
  Future<void> _load() async {
    _running = true;
    while (mounted && !_tooLong) {
      final generation = _generation;
      final token = _next;
      try {
        final result = await widget.search.rows(
          _buildSearchArgs(widget.table, pageToken: token),
          recentFirst: widget.sort == RowOrder.recent,
        );
        if (!mounted) return;
        if (generation != _generation) continue;
        if (token != null && result['error'] == 'cursor_stale') {
          setState(_restart);
          continue;
        }
        final items = (result['items'] as List).cast<Map<String, Object?>>();
        _items = [..._items, ...items];
        _total = result['total'] as int? ?? _total;
        _next = result['next_page_token'] as String?;
      } on Exception {
        if (!mounted) return;
        if (generation != _generation) continue;
        _failed = true;
      }
      break;
    }
    if (mounted) setState(() => _running = false);
  }

  Map<String, Object?> _buildSearchArgs(
    DataTableDef table, {
    String? pageToken,
  }) {
    final fieldIds = [
      for (final column in table.columns)
        if (column.id != null) column.id!,
    ].take(8).toList();
    final firstId = widget.sort == RowOrder.recent || table.columns.isEmpty
        ? null
        : table.columns.first.id;
    return {
      'table_id': table.id,
      if (fieldIds.isNotEmpty) 'field_ids': fieldIds,
      'filters': [
        for (final filter in widget.filters)
          {'field_id': filter.fieldId, 'op': filter.op, 'value': filter.value},
      ],
      if (widget.query.isNotEmpty) 'query': widget.query,
      if (firstId != null) ...{
        'sort_field_id': firstId,
        'sort_desc': widget.sort == RowOrder.firstDesc,
      },
      'limit': 20,
      'page_token': ?pageToken,
    };
  }

  /// SQL 预览值（字段 ID → 原始值）转展示值（列名 → 字符串），
  /// bool 用 'true'/'false' 以复用 formatCellValue。
  Map<String, String> _sqlDisplayValues(
    DataTableDef table,
    Map<String, Object?> values,
  ) => {
    for (final column in table.columns)
      if (column.id != null && values[column.id] != null)
        column.name: values[column.id!] is bool
            ? boolRaw(values[column.id!] as bool)
            : values[column.id!].toString(),
  };

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final table = widget.table;
    if (_tooLong) {
      return AppEmptyState(
        icon: LucideIcons.search,
        title: context.strings.shortenRecordQuery,
        actionLabel: context.strings.clearSearch,
        onAction: widget.onClear,
      );
    }
    if (_items.isEmpty) {
      if (_running) return const Center(child: CupertinoActivityIndicator());
      if (_failed) {
        return AppEmptyState(
          icon: LucideIcons.search,
          title: context.strings.couldntLoadRecords,
          actionLabel: context.strings.retry,
          onAction: _loadPage,
        );
      }
      return widget.empty();
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      itemCount: _items.length + 2,
      itemBuilder: (context, i) {
        if (i == 0) {
          return Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 8),
            child: Text(
              context.strings.results(_total),
              style: AppTextStyles.caption.copyWith(color: c.labelTertiary),
            ),
          );
        }
        if (i == _items.length + 1) {
          if (_next == null) return const SizedBox(height: 4);
          return Padding(
            padding: const EdgeInsets.only(top: 4),
            child: AppButton(
              label: _failed ? context.strings.retry : context.strings.loadMore,
              type: AppButtonType.secondary,
              expand: true,
              loading: _running,
              onPressed: _loadPage,
            ),
          );
        }
        final item = _items[i - 1];
        final rowId = item['id'] as String;
        return _RecordCard(
          table: table,
          values: _sqlDisplayValues(
            table,
            (item['values'] as Map).cast<String, Object?>(),
          ),
          highlighted: widget.highlighted.contains(rowId),
          fromAi: item['source'] == 'ai',
          onTap: () => context.push(AppRoutes.dataRow(table.id, rowId)),
          onLongPress: () {
            // Resolve against the live projection, not a stale SQL page.
            final current = widget.rows
                .where((row) => row.id == rowId)
                .firstOrNull;
            if (current != null) widget.onRowActions(current);
          },
        );
      },
    );
  }
}
