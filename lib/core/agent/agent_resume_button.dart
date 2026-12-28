import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:towork/l10n/strings.dart';

import '../../app/app_preferences_provider.dart';
import '../../app/chat/chat_view_model.dart';
import '../../app/local_chat_runtime.dart';
import '../../domain/ai/agent_run.dart';
import '../../theme/app_text_styles.dart';

/// Changing a model is never enough to resume an interrupted request. The
/// button identifies which choice the user will authorize for this input.
class AgentResumeButton extends ConsumerWidget {
  const AgentResumeButton({
    super.key,
    required this.run,
    required this.onPressed,
  });

  final AgentRun run;
  final ValueChanged<ResumeModelSelection?>? onPressed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final version = run.canSelectOnResume
        ? ref.watch(
            liveChatConfigurationProvider.select((v) => v.valueOrNull?.version),
          )
        : null;
    final automatic =
        version != null &&
        ref.watch(appPreferencesSnapshotProvider.select((p) => p.autoRoute));
    final changed =
        version != null &&
        version > 0 &&
        (version != run.profile.revision || automatic != run.automaticRouting);
    final selection = changed
        ? (
            runRevision: run.revision,
            modelVersion: version,
            automatic: automatic,
          )
        : null;
    return FilledButton(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 10),
        textStyle: AppTextStyles.footnote,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
      onPressed: onPressed == null ? null : () => onPressed!(selection),
      child: Text(
        selection == null
            ? context.strings.continueLabel
            : automatic
            ? context.strings.continueWithAutoModel
            : context.strings.continueWithCurrentModel,
      ),
    );
  }
}
