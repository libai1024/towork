import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../l10n/strings.dart';
import 'app_confirm_dialog.dart';
import 'navigation_guard.dart';

/// Pair with AppSheet's guarded drag. Read controllers when leaving so even
/// a final keypress before the next frame participates in the decision.
class SheetFormGuard extends StatefulWidget {
  const SheetFormGuard({
    super.key,
    required this.isSaving,
    required this.hasChanges,
    required this.child,
    this.onClose,
    this.allowCleanPop = false,
  });

  final bool Function() isSaving;
  final bool Function() hasChanges;
  final VoidCallback? onClose;

  /// A page with a parent route can keep iOS edge-back enabled while clean.
  /// Such pages must rebuild whenever a field changes.
  final bool allowCleanPop;
  final Widget child;

  @override
  State<SheetFormGuard> createState() => _SheetFormGuardState();
}

class _SheetFormGuardState extends State<SheetFormGuard>
    with GuardExternalNavigation<SheetFormGuard> {
  bool _asking = false;

  @override
  FutureOr<bool> canLeaveForNavigation() {
    if (_asking || widget.isSaving()) return false;
    if (!widget.hasChanges()) return true;
    final route = ModalRoute.of(context);
    if (route == null || !route.isCurrent) return false;
    return _confirm(route);
  }

  Future<bool> _confirm(ModalRoute<dynamic> route) async {
    _asking = true;
    try {
      final strings = context.strings;
      final discard = await showAppConfirmDialog(
        context,
        title: strings.discardEditsTitle,
        message: strings.discardEditsNote,
        confirmLabel: strings.discardEdits,
        cancelLabel: strings.continueEditing,
        destructive: true,
      );
      return discard && mounted && !widget.isSaving() && route.isCurrent;
    } finally {
      _asking = false;
    }
  }

  Future<void> _requestClose() async {
    final route = ModalRoute.of(context);
    if (route == null || !route.isCurrent) return;
    final result = canLeaveForNavigation();
    final allowed = result is bool ? result : await result;
    if (!allowed || !mounted || !route.isCurrent) return;
    final close = widget.onClose;
    if (close != null) {
      close();
    } else {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final busy = widget.isSaving();
    return PopScope<Object?>(
      canPop: widget.allowCleanPop && !busy && !_asking && !widget.hasChanges(),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _requestClose();
      },
      child: ExcludeFocus(
        excluding: busy,
        child: AbsorbPointer(absorbing: busy, child: widget.child),
      ),
    );
  }
}
