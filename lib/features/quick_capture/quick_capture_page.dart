import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:towork/l10n/strings.dart';

import '../../app/capture/quick_capture_entry.dart';
import '../../core/capture/quick_capture_sheet.dart';
import '../../core/widgets/workspace_nav_bar.dart';
import '../../domain/capture/capture_models.dart';
import '../../theme/app_colors.dart';

export '../../app/capture/quick_capture_entry.dart'
    show
        QuickCaptureConsumeResult,
        QuickCaptureEntryController,
        QuickCaptureEntryState,
        QuickCaptureIntent,
        quickCaptureEntryProvider;
export '../../core/capture/quick_capture_sheet.dart'
    show QuickCaptureHoldSignal, QuickCaptureSheet, showQuickCaptureSheet;

/// Shared standalone feature page for explicit offline quick capture and V3
/// system shortcuts (iOS App Intents / Action Button / Control Center and
/// Android home screen / quick tile).
class QuickCapturePage extends ConsumerStatefulWidget {
  const QuickCapturePage({
    super.key,
    this.defaultSource = CaptureSource.systemShortcut,
    this.autoStartVoice = false,
    this.initialText = '',
    this.categoryId,
    this.onClose,
  });

  final CaptureSource defaultSource;
  final bool autoStartVoice;
  final String initialText;
  final String? categoryId;
  final VoidCallback? onClose;

  @override
  ConsumerState<QuickCapturePage> createState() => _QuickCapturePageState();
}

class _QuickCapturePageState extends ConsumerState<QuickCapturePage>
    with WidgetsBindingObserver {
  QuickCaptureIntent? _claimed;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _syncLifecycle(WidgetsBinding.instance.lifecycleState);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _tryClaimIntent();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _syncLifecycle(state);
    if (state == AppLifecycleState.resumed) _tryClaimIntent();
  }

  void _syncLifecycle(AppLifecycleState? lifecycle) {
    final interactive =
        lifecycle == null || lifecycle == AppLifecycleState.resumed;
    ref.read(quickCaptureEntryProvider.notifier).setInteractive(interactive);
  }

  void _tryClaimIntent() {
    final next = ref.read(quickCaptureEntryProvider.notifier).claimPending();
    if (next != null && mounted) {
      setState(() => _claimed = next);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<QuickCaptureEntryState>(quickCaptureEntryProvider, (prev, next) {
      if (next.canDispatchNow) _tryClaimIntent();
    });
    final c = AppColors.of(context);
    final active = _claimed;
    final sheetKey = ValueKey(active?.requestId ?? 'default-quick-capture');

    return Scaffold(
      backgroundColor: c.bgGround,
      body: SafeArea(
        child: Column(
          children: [
            WorkspaceNavBar(
              title: context.strings.quickCaptureSheetTitle,
              onBack: () {
                ref
                    .read(quickCaptureEntryProvider.notifier)
                    .cancelPending(active?.requestId);
                if (widget.onClose != null) {
                  widget.onClose!();
                } else {
                  Navigator.of(context).maybePop();
                }
              },
            ),
            Expanded(
              child: Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 600),
                  child: QuickCaptureSheet(
                    key: sheetKey,
                    source: active?.source ?? widget.defaultSource,
                    autoStartVoice:
                        active?.autoStartVoice ?? widget.autoStartVoice,
                    initialText: active?.initialText ?? widget.initialText,
                    categoryId: active?.categoryId ?? widget.categoryId,
                    requestId: active?.requestId,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
