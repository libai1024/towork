import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:towork/app/free_workspace_bootstrap.dart';
import 'package:towork/app/local_database_provider.dart';
import 'package:towork/app/local_workspace_session.dart';
import 'package:towork/app/recurrence_window.dart';
import 'package:towork/app/recurrence_window_provider.dart';
import 'package:towork/shell/router.dart';
import 'package:towork/app/routes.dart';
import 'package:towork/app/workspace_clock.dart';
import 'package:towork/data/local/app_database.dart';
import 'package:towork/data/local/workspace_command_store.dart';
import 'package:towork/domain/recurrence/recurrence_plans.dart';
import 'package:towork/domain/recurrence/routine_policy.dart';
import 'package:towork/domain/workspace/workspace_commands.dart';
import 'package:towork/domain/workspace/workspace_plans.dart';
import 'package:towork/features/routines/routines_page.dart';
import 'package:towork/main.dart';
import 'package:towork/l10n/strings.dart';
import 'package:towork/features/todo/widgets/recurrence_window_status.dart';

import 'package:towork/app/update/update_provider.dart';

import '../test/support/update_fakes.dart';
import '../test/support/code_update_fake.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'production startup and reopening fill a long history automatically without reviving exceptions',
    (tester) async {
      final folder = await Directory(
        '${(await getApplicationSupportDirectory()).path}/window-${DateTime.now().microsecondsSinceEpoch}',
      ).create();
      final file = File('${folder.path}/db.sqlite');
      var now = DateTime.utc(2026, 9, 24);
      final anchor = DateTime.utc(2024, 9, 24);
      AppDatabase? db;
      ProviderContainer? container;
      late String deletedId;
      Future<void> open({bool seed = false}) async {
        final current = AppDatabase.background(file);
        db = current;
        if (seed) {
          final store = SqliteWorkspaceCommandStore(current);
          await store.execute(
            WorkspaceCommand(
              operationId: 'seed',
              actions: [
                WorkspaceMutation(
                  actionId: 'task',
                  kind: WorkspaceEntityKind.todo,
                  entityId: 'task',
                  mutation: WorkspaceMutationKind.create,
                  patch: {'title': '持续整理', 'due_at': anchor.toIso8601String()},
                ),
              ],
            ),
          );
          await store.execute(
            RecurrencePlans(await store.load(), now: now).start(
              'task',
              rule: 'FREQ=DAILY',
              timezone: 'Asia/Shanghai',
              operationId: 'start',
              through: anchor.add(const Duration(days: 2)),
            ),
          );
          final initial = await store.load();
          final deleted = initial.todos.singleWhere(
            (e) => e.data['occurrence_index'] == 1,
          );
          deletedId = deleted.id;
          await store.execute(
            WorkspaceCommand(
              operationId: 'exceptions',
              actions: [
                WorkspacePlans.update(
                  initial.find(WorkspaceEntityKind.todo, 'task')!,
                  {'status': 'done'},
                ),
                WorkspacePlans.delete(deleted),
              ],
            ),
          );
        }
        container = ProviderContainer(
          overrides: [
            // The update check is independent of this offline workspace.
            updateGatewayProvider.overrideWithValue(
              FakeUpdateGateway()..release = null,
            ),
            codeUpdateGatewayProvider.overrideWithValue(
              FakeCodeUpdateGateway()..offer = null,
            ),
            localDatabaseProvider.overrideWith((ref) async => current),
            workspaceNowProvider.overrideWithValue(() => now),
            initialAppLocationProvider.overrideWithValue(AppRoutes.todos),
          ],
        );
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container!,
            child: const FreeWorkspaceBootstrap(child: ToWorkApp()),
          ),
        );
        final watch = Stopwatch()..start();
        bool ready() =>
            container!.read(recurrenceWindowProvider)?.current.phase ==
            RecurrenceWindowPhase.ready;
        while (!ready() && watch.elapsed < const Duration(seconds: 20)) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        expect(ready(), isTrue);
        await tester.pumpAndSettle();
      }

      Future<void> close() async {
        await tester.pumpWidget(const SizedBox());
        container?.dispose();
        container = null;
        await db?.close();
        db = null;
      }

      void verify() {
        final session = container!.read(localWorkspaceSessionProvider)!;
        final window = container!.read(recurrenceWindowProvider)!.current;
        final total = window.through!.difference(anchor).inDays + 1;
        expect(session.todos.snapshot, hasLength(total - 1));
        expect(session.todos.byId('task')!.completedAt, isNotNull);
        expect(session.todos.byId(deletedId), isNull);
        expect(
          session.snapshot.find(WorkspaceEntityKind.todo, deletedId)!.isDeleted,
          isTrue,
        );
        expect(
          session.todos.snapshot.map((e) => e.occurrenceIndex).toSet(),
          hasLength(total - 1),
        );
        final l = tester.element(find.byType(RecurrenceWindowStatus)).strings;
        final date = window.through!.toLocal();
        expect(
          find.text(
            l.recurringTasksGeneratedThrough(
              date.year,
              date.month,
              date.day,
              date.hour.toString().padLeft(2, '0'),
              date.minute.toString().padLeft(2, '0'),
            ),
          ),
          findsOneWidget,
        );
        expect(find.text(l.generatingRecurringTasksInBatches), findsNothing);
        expect(tester.takeException(), isNull);
      }

      try {
        await open(seed: true);
        verify();
        final firstCount = container!
            .read(localWorkspaceSessionProvider)!
            .todos
            .snapshot
            .length;
        await close();
        now = now.add(const Duration(days: 30));
        await open();
        verify();
        expect(
          container!.read(localWorkspaceSessionProvider)!.todos.snapshot.length,
          firstCount + 30,
        );
      } finally {
        await close();
        await folder.delete(recursive: true);
      }
    },
  );

  testWidgets(
    'monthly routine pause and skip survive database reopen and window advance without reviving skipped or duplicating periods',
    (tester) async {
      final folder = await Directory(
        '${(await getApplicationSupportDirectory()).path}/routine-window-${DateTime.now().microsecondsSinceEpoch}',
      ).create();
      final file = File('${folder.path}/db.sqlite');
      var now = DateTime.utc(2026, 6, 15);
      final seriesId = RecurrencePlans.seriesIdFor('create-hoa');
      AppDatabase? db;
      ProviderContainer? container;

      Future<void> openRoutines({bool seed = false}) async {
        final current = AppDatabase.background(file);
        db = current;
        if (seed) {
          final store = SqliteWorkspaceCommandStore(current, clock: () => now);
          await store.execute(
            RecurrencePlans(await store.load(), now: now).create(
              const {
                'title': '每月交物业费',
                'due_at': '2026-06-10T01:00:00.000Z',
                'status': 'done',
              },
              todoId: 'hoa-0',
              rule: 'FREQ=MONTHLY;BYMONTHDAY=10',
              timezone: 'Asia/Shanghai',
              routine: RoutineConfig(group: '账单'),
              operationId: 'create-hoa',
              through: DateTime.utc(2026, 9, 20),
            ),
          );
          // Skip July (index 1) and pause August (index 2).
          await store.execute(
            RecurrencePlans(await store.load(), now: now).skip(
              seriesId,
              occurrenceIndex: 1,
              through: DateTime.utc(2026, 9, 20),
              operationId: 'skip-july',
            ),
          );
          await store.execute(
            RecurrencePlans(await store.load(), now: now).pause(
              seriesId,
              fromIndex: 2,
              untilIndex: 3,
              operationId: 'pause-august',
            ),
          );
        }
        container = ProviderContainer(
          overrides: [
            // The update check is independent of this offline workspace.
            updateGatewayProvider.overrideWithValue(
              FakeUpdateGateway()..release = null,
            ),
            codeUpdateGatewayProvider.overrideWithValue(
              FakeCodeUpdateGateway()..offer = null,
            ),
            localDatabaseProvider.overrideWith((ref) async => current),
            workspaceNowProvider.overrideWithValue(() => now),
            initialAppLocationProvider.overrideWithValue(AppRoutes.routines),
          ],
        );
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container!,
            child: const FreeWorkspaceBootstrap(child: ToWorkApp()),
          ),
        );
        final watch = Stopwatch()..start();
        bool ready() =>
            container!.read(recurrenceWindowProvider)?.current.phase ==
            RecurrenceWindowPhase.ready;
        while (!ready() && watch.elapsed < const Duration(seconds: 20)) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        expect(ready(), isTrue);
        await tester.pumpAndSettle();
      }

      Future<void> closeRoutines() async {
        await tester.pumpWidget(const SizedBox());
        container?.dispose();
        container = null;
        await db?.close();
        db = null;
      }

      try {
        await openRoutines(seed: true);
        expect(find.byType(RoutinesPage), findsOneWidget);
        expect(find.text('每月交物业费'), findsOneWidget);
        expect(find.text('账单 (1)'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await closeRoutines();
        now = now.add(const Duration(days: 60));
        await openRoutines();

        expect(find.byType(RoutinesPage), findsOneWidget);
        expect(find.text('每月交物业费'), findsOneWidget);
        final snap = await SqliteWorkspaceCommandStore(db!).load();
        final hoaTodos = snap.todos
            .where((e) => e.data['series_id'] == seriesId)
            .toList();
        final indices = hoaTodos
            .map((e) => e.data['occurrence_index'])
            .toList();
        // No duplicate occurrence indices and skipped July (index 1) stays excluded.
        expect(indices.toSet(), hasLength(indices.length));
        expect(indices, isNot(contains(1)));
        // Paused August (index 2) remains marked paused after reopen.
        final aug = hoaTodos.singleWhere(
          (e) => e.data['occurrence_index'] == 2,
        );
        expect(isPausedTodoEntity(snap, aug), isTrue);
        expect(tester.takeException(), isNull);
      } finally {
        await closeRoutines();
        await folder.delete(recursive: true);
      }
    },
  );
}
