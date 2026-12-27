import 'package:flutter/material.dart' hide DataRow;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/app_preferences_provider.dart';
import 'package:towork/app/providers.dart';
import 'package:towork/app/routes.dart';
import 'package:towork/core/widgets/app_pressable.dart';
import 'package:towork/core/widgets/workspace_bottom_bar.dart';
import 'package:towork/data/repositories/data_table_repository.dart';
import 'package:towork/data/repositories/memory_repository.dart';
import 'package:towork/domain/models/models.dart';
import 'package:towork/domain/settings/app_preferences.dart';
import 'package:towork/main.dart';
import 'package:towork/shell/router.dart';

final _day = DateTime(2026, 12, 3, 12);
const _lastMemory = ValueKey('memory-23');
const _lastTable = 'Table 23';

void main() {
  for (final memory in [true, false]) {
    testWidgets('last library action clears the dock (memory=$memory)', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(560, 780);
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final memories = MemoryRepository(
        initial: [
          for (var i = 0; i < 24; i++)
            MemoryEntry(
              id: 'memory-$i',
              content: 'Memory $i',
              type: MemoryType.fact,
              source: MemorySource.manual,
              createdAt: _day,
              updatedAt: _day.subtract(Duration(days: i)),
            ),
        ],
      );
      final tables = DataTableRepository(
        initial: DataTableBundle(
          tables: [
            for (var i = 0; i < 24; i++)
              DataTableDef(
                id: 'table-$i',
                name: 'Table $i',
                columns: [DataColumnDef(id: 'name', name: '名称', type: 'text')],
                createdAt: _day.subtract(Duration(days: i)),
              ),
          ],
          rows: const [],
          logs: const [],
        ),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            memoryListProvider.overrideWith((_) => memories),
            dataTableProvider.overrideWith((_) => tables),
            appPreferencesSnapshotProvider.overrideWith(
              (_) => const AppPreferences(language: 'zh'),
            ),
            initialAppLocationProvider.overrideWithValue(
              memory ? AppRoutes.memory : AppRoutes.dataTables,
            ),
          ],
          child: const ToWorkApp(),
        ),
      );
      await tester.pumpAndSettle();
      final scrollable = find
          .byWidgetPredicate(
            (widget) =>
                widget is Scrollable &&
                widget.axisDirection == AxisDirection.down,
          )
          .first;
      final target = memory
          ? find.byKey(_lastMemory)
          : find.ancestor(
              of: find.text(_lastTable),
              matching: find.byType(AppPressable),
            );
      for (final scale in [1.0, 4.0]) {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        await tester.pumpAndSettle();
        if (target.evaluate().isEmpty) {
          await tester.scrollUntilVisible(target, 220, scrollable: scrollable);
        }
        final position = tester.state<ScrollableState>(scrollable).position;
        for (var i = 0; i < 3; i++) {
          position.jumpTo(position.maxScrollExtent);
          await tester.pumpAndSettle();
        }
        final dock = tester.getRect(find.byType(WorkspaceBottomBar));
        final row = tester.getRect(target);
        expect(
          dock.top - row.bottom,
          greaterThanOrEqualTo(15),
          reason: 'Dock height: ${dock.height} at $scale',
        );
        expect(target.hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    });
  }
}
