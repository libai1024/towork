import 'package:flutter/widgets.dart';

import '../../../l10n/strings.dart';
import 'confirm_dialog.dart';

/// Pair with AppSheet's guarded drag. Read controllers when leaving so even
/// a final keypress before the next frame participates in the decision.
class TableFormGuard extends StatefulWidget {
  const TableFormGuard({
    super.key,
    required this.isSaving,
    required this.hasChanges,
    required this.child,
    this.onClose,
  });

  final bool Function() isSaving;
  final bool Function() hasChanges;
  final VoidCallback? onClose;
  final Widget child;

  @override
  State<TableFormGuard> createState() => _TableFormGuardState();
}

class _TableFormGuardState extends State<TableFormGuard> {
  bool _asking = false;

  Future<void> _requestClose() async {
    final route = ModalRoute.of(context);
    if (_asking || widget.isSaving() || route == null || !route.isCurrent) {
      return;
    }
    if (widget.hasChanges()) {
      _asking = true;
      final strings = context.strings;
      final discard = await showAppConfirmDialog(
        context,
        title: strings.discardTableEditsTitle,
        message: strings.discardTableEditsNote,
        confirmLabel: strings.discardEdits,
        cancelLabel: strings.continueTableEditing,
        destructive: true,
      );
      _asking = false;
      if (!discard || !mounted || widget.isSaving() || !route.isCurrent) return;
    }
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
      canPop: false,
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
