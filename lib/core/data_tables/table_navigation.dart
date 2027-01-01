import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/navigation_requests.dart';
import '../../app/providers.dart';
import '../../app/routes.dart';
import '../../l10n/strings.dart';
import '../widgets/app_toast.dart';

/// Quick Ask has no router. It hands the same validated destination to the app.
void openChatTable(
  BuildContext context,
  WidgetRef ref,
  String id, {
  String? rowId,
}) {
  final bundle = ref.read(dataTableProvider);
  final active = bundle.tables.any(
    (table) => table.id == id && !table.archived,
  );
  if (!active ||
      (rowId != null &&
          !bundle.rows.any((row) => row.tableId == id && row.id == rowId))) {
    AppToast.show(
      context,
      message: active
          ? context.strings.recordDeleted
          : context.strings.tableMissingOrArchived,
    );
    return;
  }
  final target = rowId == null
      ? AppRoutes.dataTable(id)
      : AppRoutes.dataRow(id, rowId);
  final router = GoRouter.maybeOf(context);
  if (router == null) {
    ref.read(appNavigationRequestsProvider).go(target);
  } else {
    router.push(target);
  }
}
