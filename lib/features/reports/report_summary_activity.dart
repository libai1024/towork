import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/local_workspace_session.dart';
import '../../app/report_generation.dart';
import '../../core/ai/brand_logos.dart';
import '../../domain/ai/model_gateway.dart';
import '../../domain/reports/report_documents.dart';

typedef ReportModelTarget = ({int version, String? label, AiBrand brand});
typedef SummaryActivity = ({ReportModelTarget target, bool Function() stop});

/// Only already-started work survives navigation. No model calls on page open.
final reportSummaryActivities =
    StateNotifierProvider<
      ReportSummaryActivities,
      Map<String, SummaryActivity>
    >((ref) {
      ref.watch(localWorkspaceSessionProvider);
      return ReportSummaryActivities();
    });

class ReportSummaryActivities
    extends StateNotifier<Map<String, SummaryActivity>> {
  ReportSummaryActivities() : super(const {});

  Future<void> start(
    ReportGenerationService service,
    ReportDocument report,
    ReportModelTarget target,
  ) async {
    final id = report.id;
    if (state.containsKey(id)) return;
    state = {
      ...state,
      id: (target: target, stop: () => service.cancelSummary(id)),
    };
    try {
      await service.summarize(report, expectedVersion: target.version);
    } on ModelFailure catch (error) {
      if (error.code != ModelFailureCode.cancelled) rethrow;
    } finally {
      if (mounted) state = {...state}..remove(id);
    }
  }

  @override
  void dispose() {
    for (final task in state.values) {
      task.stop();
    }
    super.dispose();
  }
}
