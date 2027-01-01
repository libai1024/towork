import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:towork/agent/agent_runner.dart';
import 'package:towork/agent/report_agent_tools.dart';
import 'package:towork/app/free_workspace_bootstrap.dart';
import 'package:towork/app/local_database_provider.dart';
import 'package:towork/app/notification_provider.dart';
import 'package:towork/app/report_generation.dart';
import 'package:towork/app/routes.dart';
import 'package:towork/app/workspace_clock.dart';
import 'package:towork/data/local/agent_run_store.dart';
import 'package:towork/data/local/agent_tool_executor.dart';
import 'package:towork/data/local/app_database.dart';
import 'package:towork/data/local/app_preferences_store.dart';
import 'package:towork/data/local/report_store.dart';
import 'package:towork/data/local/workspace_command_store.dart';
import 'package:towork/data/notifications/native_notification_service.dart';
import 'package:towork/data/platform/device_time_zone.dart';
import 'package:towork/domain/ai/agent_run.dart';
import 'package:towork/domain/ai/model_gateway.dart';
import 'package:towork/domain/recurrence/recurrence_plans.dart';
import 'package:towork/domain/recurrence/recurrence_schedule.dart';
import 'package:towork/domain/settings/model_settings_service.dart';
import 'package:towork/domain/workspace/workspace_commands.dart';
import 'package:towork/features/reports/widgets/production_report_detail_view.dart';
import 'package:towork/main.dart';
import 'package:towork/shell/router.dart';

import '../test/support/free/fake_model_gateway.dart';

import 'package:towork/app/update/update_provider.dart';

import '../test/support/update_fakes.dart';
import '../test/support/code_update_fake.dart';

class _ObservedNativeNotifications extends NativeNotificationService {
  void Function(String?)? open;

  @override
  Future<void> initialize(void Function(String?) onOpen) async {
    open = onOpen;
    await super.initialize(onOpen);
  }
}

class _ZeroSummaryGateway implements ModelGateway {
  int summaryRequests = 0;

  @override
  Stream<ModelEvent> stream(
    ModelRequest request, {
    required String apiKey,
    ModelCancellation? cancellation,
  }) async* {
    summaryRequests++;
    throw StateError('AI summary must never be invoked automatically');
  }
}

class _ScriptedQuickAssistGateway implements ModelGateway {
  int calls = 0;

  @override
  Stream<ModelEvent> stream(
    ModelRequest request, {
    required String apiKey,
    ModelCancellation? cancellation,
  }) async* {
    calls++;
    if (calls == 1) {
      yield ModelCompleted(
        assistantMessage: {
          'role': 'assistant',
          'content': null,
          'tool_calls': [
            {
              'id': 'qa_monthly_1',
              'type': 'function',
              'function': {
                'name': ReportAgentTools.name,
                'arguments': jsonEncode(const {'month': 'previous_month'}),
              },
            },
          ],
        },
        finishReason: 'tool_calls',
        usage: const {'total_tokens': 14},
      );
      return;
    }
    yield ModelCompleted(
      assistantMessage: {'role': 'assistant', 'content': '上月月报已就绪，点击卡片即可打开。'},
      finishReason: 'stop',
      usage: {'total_tokens': 10},
    );
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  WidgetController.hitTestWarningShouldBeFatal = true;

  testWidgets(
    'monthly review card, Quick Assist agent tool and native notification converge on one archive with zero extra summary calls',
    (tester) async {
      final deviceZone = await readDeviceTimeZone();
      expect(RecurrenceTimeZones.location(deviceZone).name, deviceZone);

      final dir = await Directory(
        '${(await getApplicationSupportDirectory()).path}/m4-review-${DateTime.now().microsecondsSinceEpoch}',
      ).create();
      final dbFile = File('${dir.path}/fixture.sqlite');
      final mainDb = AppDatabase.background(dbFile);
      final assistDb = AppDatabase.background(dbFile);
      final service = _ObservedNativeNotifications();
      final summarySpy = _ZeroSummaryGateway();
      ProviderContainer? container;

      var clockNow = DateTime.now().toUtc();
      // Compute the next real 1st-of-month relative to actual wall time so the
      // real OS notification center accepts a future trigger timestamp.
      final civilReal = RecurrenceTimeZones.civil(clockNow, deviceZone);
      final firstCandidate = DateTime.utc(civilReal.year, civilReal.month, 1);
      final nextMonthCivil = civilReal.day == 1 && civilReal.hour < 8
          ? firstCandidate
          : DateTime.utc(civilReal.year, civilReal.month + 1, 1);
      // Start inside the 30-day queue even on the first day of a long month.
      clockNow = nextMonthCivil.subtract(const Duration(days: 4));
      final targetYear = nextMonthCivil.month == 1
          ? nextMonthCivil.year - 1
          : nextMonthCivil.year;
      final targetMonth = nextMonthCivil.month == 1
          ? 12
          : nextMonthCivil.month - 1;
      final targetYm =
          '${targetYear.toString().padLeft(4, '0')}-${targetMonth.toString().padLeft(2, '0')}';

      await mainDb.customStatement(
        "INSERT INTO sqlite_sequence(name, seq) VALUES ('notification_attempts', ?)",
        [1300000000 + DateTime.now().millisecondsSinceEpoch % 300000000],
      );
      final prefs = SqliteAppPreferencesStore(mainDb);
      final p0 = await prefs.loadOrCreate();
      await prefs.update({
        'notify_due': false,
        'notify_morning': false,
        'notify_report': true,
        'language': 'zh',
      }, expectedVersion: p0.version);

      final seedTime = DateTime.utc(targetYear, targetMonth, 10, 8);
      final store = SqliteWorkspaceCommandStore(mainDb, clock: () => seedTime);
      await store.execute(
        WorkspaceCommand(
          operationId: 'seed_m4_fixture',
          actions: [
            WorkspaceMutation(
              actionId: 'done_item',
              kind: WorkspaceEntityKind.todo,
              entityId: 'm4_done_todo',
              mutation: WorkspaceMutationKind.create,
              patch: {
                'title': '完成月度对账',
                'status': 'done',
                'due_at': seedTime.toIso8601String(),
                'completed_at': seedTime.toIso8601String(),
              },
            ),
            WorkspaceMutation(
              actionId: 'routine_item',
              kind: WorkspaceEntityKind.todo,
              entityId: 'm4_monthly_routine',
              mutation: WorkspaceMutationKind.create,
              patch: {'title': '每月固定归档', 'due_at': seedTime.toIso8601String()},
            ),
          ],
        ),
      );
      await store.execute(
        RecurrencePlans(await store.load(), now: seedTime).start(
          'm4_monthly_routine',
          rule: 'FREQ=MONTHLY;BYMONTHDAY=10',
          timezone: deviceZone,
          operationId: 'start_m4_routine',
          through: nextMonthCivil.add(const Duration(days: 60)),
        ),
      );

      Future<void> waitUntil(bool Function() condition) async {
        final sw = Stopwatch()..start();
        while (!condition() && sw.elapsed < const Duration(seconds: 10)) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        expect(condition(), isTrue);
      }

      try {
        final settings = ModelSettingsService(
          mainDb,
          FakeKeyVault(),
          summarySpy,
        );
        container = ProviderContainer(
          overrides: [
            // The update check is independent of this offline workspace.
            updateGatewayProvider.overrideWithValue(
              FakeUpdateGateway()..release = null,
            ),
            codeUpdateGatewayProvider.overrideWithValue(
              FakeCodeUpdateGateway()..offer = null,
            ),
            localDatabaseProvider.overrideWith((ref) async => mainDb),
            notificationServiceProvider.overrideWithValue(service),
            workspaceNowProvider.overrideWithValue(() => clockNow),
            workspaceTimeZoneProvider.overrideWithValue(() async => deviceZone),
            reportGenerationProvider.overrideWith(
              (ref) async => ReportGenerationService(
                mainDb,
                settings,
                gateway: summarySpy,
                clock: () => clockNow,
                deviceTimezone: () async => deviceZone,
              ),
            ),
            initialAppLocationProvider.overrideWithValue(AppRoutes.todos),
          ],
        );

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const FreeWorkspaceBootstrap(child: ToWorkApp()),
          ),
        );
        await tester.pumpAndSettle();
        await waitUntil(
          () => container!.read(notificationCoordinatorProvider) != null,
        );

        // 1. Pre-schedule phase: zero report archives and zero summary calls.
        final coordinator = container.read(notificationCoordinatorProvider)!;
        await coordinator.refresh();
        if (Platform.isIOS &&
            const bool.fromEnvironment('NOTIFICATIONS_REQUEST_PERMISSION') &&
            !(await service.inspect()).enabled) {
          await coordinator.requestPermission().timeout(
            const Duration(minutes: 1),
          );
        }
        final access = await service.inspect();
        if (const bool.fromEnvironment('NOTIFICATIONS_REQUIRE_GRANTED')) {
          expect(access.enabled, isTrue);
        }
        expect(await SqliteReportStore(mainDb).list(), isEmpty);
        expect(summarySpy.summaryRequests, 0);

        String? registeredPayload;
        if (access.enabled) {
          final ownIds =
              (await mainDb.select(mainDb.notificationAttempts).get())
                  .map((a) => a.id)
                  .toSet();
          final pending = (await service.pending()).where(
            (p) =>
                ownIds.contains(p.id) &&
                p.payload?.contains('"kind":"monthly_review"') == true,
          );
          expect(pending, hasLength(1));
          if (pending.isNotEmpty) {
            registeredPayload = pending.first.payload;
            final decoded =
                jsonDecode(registeredPayload!) as Map<String, Object?>;
            expect(decoded['target_month'], targetYm);
          }
        }

        // 2. Advance logical review clock to the 2nd of nextMonthCivil so the
        //    early-month card (days 1-7) and Quick Assist both target `targetYm`.
        clockNow = DateTime.utc(
          nextMonthCivil.year,
          nextMonthCivil.month,
          2,
          12,
        );
        container.read(workspaceClockProvider.notifier).refresh();
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('monthly-review-card')),
          findsOneWidget,
        );

        // 3. Trigger Quick Assist ("总结一下上个月") on peer SQLite connection
        //    concurrently with tapping the Main App's early-month review card.
        final assistGateway = _ScriptedQuickAssistGateway();
        final assistRunner = AgentRunner(
          gateway: assistGateway,
          store: SqliteAgentRunStore(assistDb),
          tools: SqliteAgentToolExecutor(
            assistDb,
            clock: () => clockNow,
            deviceTimezone: () async => deviceZone,
          ),
        );
        final assistFuture = assistRunner.start(
          AgentRun(
            id: 'qa_m4_run',
            sessionId: 'qa_m4_session',
            inputId: 'qa_m4_input',
            profile: ModelProfile(
              model: 'scripted-fixture',
              product: ProviderKind.kimiCode,
            ),
            history: const [
              {'role': 'user', 'content': '总结一下上个月'},
            ],
          ),
          apiKey: 'synthetic-key',
        );
        await tester.tap(find.byKey(const ValueKey('monthly-review-open')));
        final assistRun = await assistFuture;
        await tester.pumpAndSettle();

        expect(assistRun.status, AgentRunStatus.succeeded);
        expect(find.byType(ProductionReportDetailView), findsOneWidget);

        var reports = await SqliteReportStore(mainDb).list();
        expect(reports, hasLength(1));
        final canonicalId = reports.single.id;
        expect(summarySpy.summaryRequests, 0);

        // 4. If OS notifications are authorized and registered in the native
        //    queue, inject a duplicate tap callback from the real OS payload
        //    and verify it opens the exact same canonical report once.
        var tapVerified = false;
        if (registeredPayload != null) {
          container.read(appRouterProvider).go(AppRoutes.home);
          await tester.pumpAndSettle();
          service.open!(registeredPayload);
          service.open!(registeredPayload);
          await waitUntil(
            () => find.byType(ProductionReportDetailView).evaluate().isNotEmpty,
          );
          await tester.pumpAndSettle();
          reports = await SqliteReportStore(mainDb).list();
          expect(reports, hasLength(1));
          expect(reports.single.id, canonicalId);
          expect(summarySpy.summaryRequests, 0);
          tapVerified = true;
        }

        debugPrint(
          'm4 monthly review [${Platform.operatingSystem}]: '
          'target_month=$targetYm, report_id=$canonicalId, '
          'current_reports=${reports.length}, '
          'os_permission=${access.enabled}, '
          'os_payload_tap_verified=$tapVerified, '
          'extra_summary_model_requests=${summarySpy.summaryRequests}',
        );
      } finally {
        final coordinator = container?.read(notificationCoordinatorProvider);
        coordinator?.setActive(false);
        await coordinator?.refresh();
        for (final row
            in await mainDb.select(mainDb.notificationAttempts).get()) {
          await service.cancel(row.id);
        }
        await tester.pumpWidget(const SizedBox.shrink());
        container?.dispose();
        await assistDb.close();
        await mainDb.close();
        await dir.delete(recursive: true);
      }
    },
  );
}
