import 'dart:convert';

import 'package:flutter/material.dart' hide DataRow;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../app/chat/business_panel_page.dart';
import '../../../app/providers.dart';
import '../../../core/data_tables/cell_format.dart';
import '../../../core/data_tables/table_navigation.dart';
import '../../../core/widgets/ai_component_card.dart';
import '../../../core/widgets/choice_answer_summary.dart';
import '../../../core/widgets/app_inline_input.dart';
import '../../../core/widgets/app_pressable.dart';
import '../../../domain/chat/business_panel.dart';
import '../../../domain/models/data_table.dart';
import '../../../l10n/strings.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_text_styles.dart';
import '../../../core/widgets/ai_panel_pagination.dart';

class AiBusinessPanel extends ConsumerStatefulWidget {
  const AiBusinessPanel({
    super.key,
    required this.panel,
    required this.onRequest,
    required this.enabled,
    this.answer,
  });
  final BusinessPanel panel;
  final bool enabled;
  final String? answer;
  final Future<bool> Function(String text, String rowId) onRequest;
  @override
  ConsumerState<AiBusinessPanel> createState() => _BusinessPanelState();
}

class _BusinessPanelState extends ConsumerState<AiBusinessPanel> {
  int page = 0;
  String? rowId, _sentAnswer;
  bool busy = false, composing = false, failed = false;
  final draft = TextEditingController();
  @override
  void dispose() {
    draft.dispose();
    super.dispose();
  }

  void open(String? id) {
    setState(() {
      rowId = id;
      composing = false;
      failed = false;
      draft.clear();
    });
  }

  Future<void> request(String text, String id) async {
    if (!widget.enabled || busy || text.trim().isEmpty) return;
    setState(() {
      busy = true;
      failed = false;
    });
    var ok = false;
    try {
      ok = await widget.onRequest(text, id);
    } catch (_) {
      // Keep the selected record and draft available for retry.
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          failed = !ok;
          if (ok) {
            _sentAnswer = text;
            rowId = null;
            composing = false;
            draft.clear();
          }
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.strings, c = AppColors.of(context), panel = widget.panel;
    final bundle = ref.watch(dataTableProvider);
    final table = bundle.tables
        .where((t) => t.id == panel.tableId && !t.archived)
        .firstOrNull;
    final columns = [
      for (final id in panel.fields)
        ?table?.columns.where((col) => col.id == id).firstOrNull,
    ];
    final muted = AppTextStyles.caption.copyWith(color: c.labelSecondary);
    Widget card(List<Widget> body) => AiComponentCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: body,
      ),
    );
    final answer = _sentAnswer ?? widget.answer;
    final summary = answer == null ? null : ChoiceAnswerSummary(answer);
    if (table == null || columns.length != panel.fields.length) {
      return card([?summary, Text(l.recordQueryUnavailable, style: muted)]);
    }
    String value(DataColumnDef column, String? raw) {
      if (raw == null || raw.isEmpty) return '—';
      return formatCellValue(column, raw);
    }

    final current = bundle.rows
        .where((r) => r.id == rowId && r.tableId == table.id)
        .firstOrNull;
    if (rowId != null) {
      final back = Align(
        alignment: Alignment.centerLeft,
        child: AppPressable(
          onTap: busy ? null : () => open(null),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(LucideIcons.chevronLeft, size: 15, color: c.labelSecondary),
              Flexible(child: Text(table.name, style: muted)),
            ],
          ),
        ),
      );
      if (current == null) return card([back, Text(l.recordQueryUnavailable)]);
      final title = value(columns.first, current.values[columns.first.name]);
      final action = table.columns
          .where((col) => col.id == panel.actionField)
          .firstOrNull;
      final target = panel.actionValue?.toString();
      final canSuggest =
          action != null &&
          target != null &&
          current.values[action.name] != target &&
          (action.fieldType == DataFieldType.selection &&
                  action.enumOptions.contains(target) ||
              action.fieldType == DataFieldType.boolean &&
                  panel.actionValue is bool);
      final next = canSuggest ? value(action, target) : '';
      return card([
        back,
        AppPressable(
          key: ValueKey('open-business-row-${current.id}'),
          semanticLabel: l.openResultRow(title),
          onTap: busy
              ? null
              : () => openChatTable(context, ref, table.id, rowId: current.id),
          child: Row(
            children: [
              Expanded(child: Text(title, style: AppTextStyles.subhead)),
              Icon(LucideIcons.arrowUpRight, size: 16, color: c.labelSecondary),
            ],
          ),
        ),
        for (final col in table.columns.where((f) => f != columns.first))
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 2, child: Text(col.name, style: muted)),
                const SizedBox(width: 6),
                Expanded(
                  flex: 3,
                  child: Text(
                    value(col, current.values[col.name]),
                    style: AppTextStyles.footnote,
                    textAlign: TextAlign.end,
                  ),
                ),
              ],
            ),
          ),
        Divider(height: 8, color: c.separator),
        if (composing)
          TextField(
            key: const ValueKey('business-question'),
            controller: draft,
            autofocus: true,
            maxLines: 3,
            minLines: 1,
            decoration: appInlineInput(
              hintText: l.addToYourAnswer,
              hintStyle: muted,
            ),
            onChanged: (_) => setState(() {}),
          ),
        Wrap(
          alignment: WrapAlignment.end,
          spacing: 12,
          children: [
            AppPressable(
              onTap:
                  widget.enabled &&
                      !busy &&
                      (!composing || draft.text.trim().isNotEmpty)
                  ? () => composing
                        ? request('$title\n${draft.text.trim()}', current.id)
                        : setState(() => composing = true)
                  : null,
              child: Text(
                composing ? l.send : l.askAi,
                style: AppTextStyles.footnote,
              ),
            ),
            if (canSuggest && !composing)
              AppPressable(
                key: const ValueKey('business-propose'),
                onTap: widget.enabled && !busy
                    ? () => request(
                        l.changeRecordField(action.name, next, title),
                        current.id,
                      )
                    : null,
                child: Text(
                  l.markRecordField(action.name, next),
                  style: AppTextStyles.controlTitle,
                ),
              ),
          ],
        ),
        if (failed) Text(l.notSentTryAgain, style: muted),
      ]);
    }
    final key = (query: jsonEncode(panel.query), page: page);
    final provider = businessPanelPageProvider(key);
    final data = ref.watch(provider);
    final result = data.valueOrNull;
    final criteria = (panel.query['filters'] as List? ?? const [])
        .whereType<Map<String, Object?>>()
        .map((f) {
          final name = table.columns
              .where((col) => col.id == f['field_id'])
              .firstOrNull;
          if (name == null) return '';
          final op =
              const {
                'eq': '=',
                'gt': '>',
                'lt': '<',
                'ge': '≥',
                'le': '≤',
                'contains': '⊃',
              }[f['op']] ??
              '=';
          return '${name.name} $op ${value(name, f['value']?.toString())}';
        })
        .where((s) => s.isNotEmpty);
    final search = panel.query['query'] as String?;
    final labels = [if (search?.isNotEmpty == true) search!, ...criteria];
    final byId = {
      for (final r in bundle.rows.where(
        (r) => r.tableId == table.id && (result?.ids.contains(r.id) ?? false),
      ))
        r.id: r,
    };
    final visiblePage = result == null || result.total == 0
        ? 0
        : page.clamp(0, (result.total - 1) ~/ 5);
    if (result != null && visiblePage != page) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && page != visiblePage) setState(() => page = visiblePage);
      });
    }
    Widget cells(List<String> texts, {bool header = false}) => Row(
      children: [
        for (final (i, txt) in texts.indexed)
          Expanded(
            flex: i == 0 ? 3 : 2,
            child: Padding(
              padding: EdgeInsets.only(right: i == texts.length - 1 ? 0 : 5),
              child: Text(
                txt,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: i != 0 && i == texts.length - 1
                    ? TextAlign.end
                    : TextAlign.start,
                style: header ? muted : AppTextStyles.footnote,
              ),
            ),
          ),
      ],
    );
    return card([
      AppPressable(
        key: ValueKey('open-business-table-${table.id}'),
        semanticLabel: l.openResultTable(table.name),
        onTap: busy ? null : () => openChatTable(context, ref, table.id),
        child: Row(
          children: [
            Icon(LucideIcons.table2, size: 16, color: c.labelSecondary),
            const SizedBox(width: 5),
            Expanded(child: Text(table.name, style: AppTextStyles.subhead)),
            if (result != null)
              Text(l.resultRecordCount(result.total), style: muted),
            const SizedBox(width: 4),
            Icon(LucideIcons.arrowUpRight, size: 16, color: c.labelSecondary),
          ],
        ),
      ),
      ?summary,
      if (labels.isNotEmpty) Text(labels.join('，'), style: muted),
      if (data.hasError)
        AppPressable(
          onTap: () => ref.invalidate(provider),
          child: Text(l.retry),
        )
      else if (result == null)
        const LinearProgressIndicator(minHeight: 1)
      else if (result.total == 0)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Text(l.noResults, style: muted),
        )
      else ...[
        const SizedBox(height: 5),
        cells(columns.map((col) => col.name).toList(), header: true),
        for (final id in result.ids)
          if (byId[id] case final row?) ...[
            Divider(height: 1, color: c.separator),
            AppPressable(
              key: ValueKey('business-row-$id'),
              onTap: () => open(id),
              child: cells([
                for (final col in columns) value(col, row.values[col.name]),
              ]),
            ),
          ],
        if (result.total > 5)
          AiPanelPagination(
            count: result.total,
            page: visiblePage,
            onPage: (p) => setState(() => page = p),
          ),
      ],
    ]);
  }
}
