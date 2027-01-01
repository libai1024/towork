import 'package:intl/intl.dart';

import '../../domain/data_tables/business_validation.dart';
import '../../domain/models/data_table.dart';
import '../../domain/workspace/workspace_commands.dart';
import '../../l10n/strings.dart';

String _decimalDisplay(String raw, {int? scale}) {
  try {
    final value = canonicalBusinessDecimal(raw, scale: scale);
    final parts = value.split('.');
    final whole = parts.first.replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+(?!\d))'),
      (_) => ',',
    );
    return '$whole${parts.length == 2 ? '.${parts.last}' : ''}';
  } on WorkspaceFailure {
    return raw;
  }
}

/// 按字段类型渲染值：money 千分位 + ¥ 前缀，number 带单位，bool 是/否。
String formatCellValue(DataColumnDef column, String? raw) {
  if (raw == null || raw.isEmpty) return '';
  switch (column.fieldType) {
    case DataFieldType.money:
      return '¥${_decimalDisplay(raw, scale: column.scale)}';
    case DataFieldType.number:
      final display = _decimalDisplay(raw);
      return column.unit == null ? display : '$display ${column.unit}';
    case DataFieldType.boolean:
      return raw == 'true' ? strings.yes : strings.no;
    case DataFieldType.text:
    case DataFieldType.date:
    case DataFieldType.selection:
      return raw;
    case DataFieldType.datetime:
      final parsed = DateTime.tryParse(raw);
      return parsed == null ? raw : formatDateTime(parsed.toLocal());
  }
}

String formatDateTime(DateTime d) => DateFormat('yyyy-MM-dd HH:mm').format(d);
