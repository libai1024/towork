String _stripComments(String text) {
  // Keep quoted strings intact while blanking comments so examples in comments
  // cannot become dependencies. Import URIs cannot contain triple-quoted text.
  final tokens = RegExp(
    r'''//[^\n]*|/\*[\s\S]*?\*/|'(?:\\.|[^'\\])*'|"(?:\\.|[^"\\])*"''',
  );
  return text.replaceAllMapped(tokens, (match) {
    final token = match[0]!;
    return token.startsWith('//') || token.startsWith('/*')
        ? token.replaceAll(RegExp(r'[^\n]'), ' ')
        : token;
  });
}

/// Import/export URIs, including conditional and part directives.
Iterable<String> localDirectives(String text) sync* {
  final source = _stripComments(text);
  final directives = RegExp(
    r'^\s*(?:import|export|part)\s+(?!of\b)([^;]+);',
    multiLine: true,
  );
  final strings = RegExp(r'''['"]([^'"]+)['"]''');
  for (final directive in directives.allMatches(source)) {
    for (final uri in strings.allMatches(directive[1]!)) {
      yield uri[1]!;
    }
  }
}

/// Direct `part '...'` URIs (excluding comments and `part of`).
Iterable<String> partDirectives(String text) sync* {
  final source = _stripComments(text);
  final directives = RegExp(r'^\s*part\s+(?!of\b)([^;]+);', multiLine: true);
  final strings = RegExp(r'''['"]([^'"]+)['"]''');
  for (final directive in directives.allMatches(source)) {
    for (final uri in strings.allMatches(directive[1]!)) {
      yield uri[1]!;
    }
  }
}

/// Whether [text] declares `part of ...;` outside comments.
bool hasPartOfDirective(String text) => RegExp(
  r'^\s*part\s+of\b[^;]+;',
  multiLine: true,
).hasMatch(_stripComments(text));

/// Recognizes machine-generated Dart sources (`*.g.dart` and `gen_l10n`).
bool isGeneratedDartFile(String path, {String? content}) {
  final normalized = path.replaceAll('\\', '/');
  final relative = normalized.startsWith('lib/')
      ? normalized.substring('lib/'.length)
      : normalized;
  if (relative.endsWith('.g.dart')) return true;
  if (relative.startsWith('l10n/generated/app_localizations')) {
    return content == null || content.contains('class AppLocalizations');
  }
  return false;
}

/// Shrink-only inventory of existing handwritten `part` splits (`lib/`-relative).
/// New code must extract independently importable libraries instead of `part`.
const Map<String, Set<String>> legacyHandwrittenParts = {
  'app/chat/chat_view_model.dart': {'app/chat/chat_generation_state.dart'},
  'app/chat/live_chat_view_model.dart': {'app/chat/live_chat_routing.dart'},
  'core/categories/widgets/category_edit_sheet.dart': {
    'core/categories/widgets/category_appearance_picker.dart',
  },
  'core/todo/todo_detail_sheet.dart': {
    'core/todo/todo_detail_source.dart',
    'core/todo/todo_detail_fields.dart',
    'core/todo/todo_detail_choices.dart',
  },
  'core/todo/todo_utils.dart': {'core/todo/todo_recurrence_labels.dart'},
  'core/widgets/app_toast.dart': {'core/widgets/app_toast_anchor.dart'},
  'core/widgets/glass_surface.dart': {'core/widgets/winter_glass.dart'},
  'core/widgets/plush_edge.dart': {
    'core/widgets/plush_edge_clearance.dart',
    'core/widgets/plush_edge_felt.dart',
    'core/widgets/plush_edge_geometry.dart',
    'core/widgets/plush_edge_quick_assist.dart',
  },
  'data/local/agent_tool_executor.dart': {
    'data/local/agent_memory_execution.dart',
    'data/local/agent_image_scope.dart',
  },
  'data/local/app_database.dart': {'data/local/credential_queue.dart'},
  'data/local/chat_persistence.dart': {
    'data/local/chat_prompt_context.dart',
    'data/local/chat_row_decoder.dart',
  },
  'features/categories/categories_page.dart': {
    'features/categories/category_drop_intent.dart',
    'features/categories/category_drag.dart',
    'features/categories/category_action_handlers.dart',
  },
  'features/chat/chat_page.dart': {'features/chat/chat_home_greeting.dart'},
  'features/chat/widgets/chat_drawer.dart': {
    'features/chat/widgets/chat_drawer_categories.dart',
    'features/chat/widgets/chat_drawer_history.dart',
  },
  'features/chat/widgets/chat_input_bar.dart': {
    'features/chat/widgets/chat_attachment_chip.dart',
    'features/chat/widgets/chat_input_attachments.dart',
    'features/chat/widgets/chat_input_voice.dart',
    'features/chat/widgets/chat_text_attachment.dart',
  },
  'features/chat/widgets/chat_voice_feedback.dart': {
    'features/chat/widgets/voice_transcript.dart',
  },
  'features/chat/widgets/workspace_search.dart': {
    'features/chat/widgets/workspace_search_row.dart',
  },
  'features/data_tables/data_table_detail_page.dart': {
    'features/data_tables/data_table_record_card.dart',
    'features/data_tables/data_table_filtered_records.dart',
  },
  'features/data_tables/widgets/field_editors.dart': {
    'features/data_tables/widgets/text_cell_editor.dart',
  },
  'features/data_tables/widgets/field_management_sheet.dart': {
    'features/data_tables/widgets/field_management_row.dart',
  },
  'features/data_tables/widgets/local_image_import_page.dart': {
    'features/data_tables/widgets/local_image_viewer.dart',
  },
  'features/data_tables/widgets/row_filter_sheet.dart': {
    'features/data_tables/widgets/row_filter_date_picker.dart',
    'features/data_tables/widgets/row_filter_condition_card.dart',
  },
  'features/data_tables/widgets/screenshot_flow_page.dart': {
    'features/data_tables/widgets/screenshot_progress.dart',
  },
  'features/memory/memory_page.dart': {
    'features/memory/memory_list_content.dart',
  },
  'features/reports/report_detail_page.dart': {
    'features/reports/report_incomplete_banner.dart',
  },
  'features/reports/widgets/generate_report_sheet.dart': {
    'features/reports/widgets/report_scope_chips.dart',
  },
  'features/reports/widgets/report_markdown.dart': {
    'features/reports/widgets/report_markdown_blocks.dart',
  },
  'features/settings/model_accounts_page.dart': {
    'features/settings/model_account_card.dart',
  },
  'features/settings/model_connection_page.dart': {
    'features/settings/model_connection_pickers.dart',
    'features/settings/model_connection_draft.dart',
  },
  'features/settings/settings_page.dart': {
    'features/settings/settings_morning_time.dart',
    'features/settings/settings_notification_group.dart',
    'features/settings/settings_appearance_group.dart',
  },
  'features/todo/todo_list_page.dart': {
    'features/todo/todo_board_view.dart',
    'features/todo/todo_list_actions.dart',
    'features/todo/todo_entry_navigation.dart',
  },
  'features/visualization/widgets/calendar_card.dart': {
    'features/visualization/widgets/calendar_grid.dart',
  },
  'features/visualization/widgets/heatmap_card.dart': {
    'features/visualization/widgets/heatmap_painter.dart',
    'features/visualization/widgets/heatmap_details.dart',
  },
};

/// Rejects new handwritten `part` splits while allowing generated `.g.dart`.
String? handwrittenPartViolation(
  String source,
  String target, {
  String? targetContent,
}) {
  if (isGeneratedDartFile(source) ||
      isGeneratedDartFile(target, content: targetContent)) {
    return null;
  }
  if (legacyHandwrittenParts[source]?.contains(target) ?? false) return null;
  return 'extract an independent library instead of adding handwritten part splits';
}

/// Rejects new handwritten `part of` files not covered by the legacy inventory.
String? handwrittenPartOfViolation(String source, {String? content}) {
  if (isGeneratedDartFile(source, content: content)) return null;
  for (final targets in legacyHandwrittenParts.values) {
    if (targets.contains(source)) return null;
  }
  return 'extract an independent library instead of adding handwritten part-of files';
}

/// Evaluates handwritten file line counts against the 500-line / shrink-only baseline.
List<String> evaluateFileSizeBaseline(
  Map<String, int> handwrittenLineCounts,
  Map<String, int> baseline, {
  int maxNewFileLines = 500,
}) {
  final violations = <String>[];
  final remaining = {...baseline};
  for (final entry in handwrittenLineCounts.entries) {
    final path = entry.key;
    final lines = entry.value;
    final limit = baseline[path] ?? maxNewFileLines;
    if (lines > limit) violations.add('$path: $lines > $limit');
    if (baseline.containsKey(path) &&
        (lines != limit || lines <= maxNewFileLines)) {
      violations.add('$path: reduce/remove its baseline to match $lines lines');
    }
    remaining.remove(path);
  }
  for (final path in remaining.keys) {
    violations.add('$path: remove the obsolete baseline entry');
  }
  return violations;
}

/// Domain and Agent contracts accept only pure Dart libraries; all legacy
/// UI/Riverpod exemptions have been eliminated.
String? externalDependencyViolation(String source, String uri) {
  if (!source.startsWith('domain/') && !source.startsWith('agent/')) {
    return null;
  }
  if (uri.startsWith('dart:') &&
      !const {
        'dart:io',
        'dart:ui',
        'dart:ffi',
        'dart:html',
        'dart:js_interop',
      }.contains(uri)) {
    return null;
  }
  if (uri.startsWith('package:') &&
      const {
        'characters',
        'crypto',
        'timezone',
        'lunar',
      }.contains(Uri.parse(uri).pathSegments.first)) {
    return null;
  }
  return 'keep UI, storage and host dependencies in adapters';
}

String? dependencyViolation(String source, String target) {
  final outerLayers = [
    'app/',
    'data/',
    'features/',
    'shell/',
    'core/',
    'theme/',
  ];
  if ((source.startsWith('domain/') || source.startsWith('agent/')) &&
      target.startsWith('l10n/')) {
    return 'keep generated Flutter catalogs out of domain and Agent';
  }
  if (source.startsWith('agent/') && outerLayers.any(target.startsWith)) {
    return 'Agent decisions depend on domain contracts';
  }
  if (source.startsWith('data/ai/') && target.startsWith('data/platform/')) {
    return 'model transport must receive its host policy from composition';
  }
  if (source.startsWith('domain/') &&
      (outerLayers.any(target.startsWith) || target.startsWith('agent/'))) {
    return 'domain must not depend on outer layers';
  }
  if (source.startsWith('data/') &&
      [
        'app/',
        'features/',
        'shell/',
        'core/',
        'theme/',
      ].any(target.startsWith)) {
    return 'data must not depend on presentation';
  }
  if (source.startsWith('app/') &&
      ['features/', 'shell/'].any(target.startsWith)) {
    return 'app must not depend on features or shell';
  }
  if (source.startsWith('features/')) {
    if (['data/', 'shell/'].any(target.startsWith)) {
      return 'features must use injected contracts';
    }
    if (target.startsWith('features/') &&
        source.split('/')[1] != target.split('/')[1]) {
      return 'compose features in shell or share a core component';
    }
  }
  if (source.startsWith('core/') &&
      ['features/', 'shell/', 'data/'].any(target.startsWith)) {
    return 'shared UI must not import feature pages or data implementations';
  }
  if (!source.startsWith('mock/') && target.startsWith('mock/')) {
    return 'legacy mock imports are forbidden';
  }
  return null;
}
