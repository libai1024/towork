import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/exports.dart';
import '../../app/providers.dart';
import '../../core/widgets/app_toast.dart';
import '../../l10n/strings.dart';

export '../../app/exports.dart' show exportDataTableCsv;

/// The list and the detail view export the same table. Read both the schema
/// and its rows from one committed bundle, before any asynchronous work.
Future<void> exportTableRecords(
  BuildContext context,
  WidgetRef ref,
  String tableId,
) async {
  final show = AppToast.presenter(context);
  final strings = context.strings;
  try {
    final snapshot = ref.read(dataTableProvider);
    final table = snapshot.tables.firstWhere((table) => table.id == tableId);
    final rows = snapshot.rows
        .where((row) => row.tableId == tableId)
        .toList(growable: false);
    final route = ModalRoute.of(context);
    final receipt = await ref
        .read(fileExportProvider)
        .save(
          (directory) => exportDataTableCsv(
            table: table,
            rows: rows,
            directory: directory,
          ),
          active: () => context.mounted && route?.isCurrent != false,
        );
    if (receipt != null) {
      show(
        receipt.picked
            ? strings.exportRowsSaved(rows.length)
            : strings.exportedRowsTo(rows.length, receipt.name),
      );
    }
  } on Object {
    show(strings.exportFailedTryAgain);
  }
}
