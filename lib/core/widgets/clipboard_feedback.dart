import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../l10n/strings.dart';
import 'app_toast.dart';

/// Resolve messages and the overlay before a sheet can close. Never report
/// success until the platform accepts the write or surface its raw error.
Future<void> copyTextWithFeedback(
  BuildContext context,
  String text, {
  String? success,
}) async {
  final messages = context.strings;
  final notify = AppToast.presenter(context);
  try {
    await Clipboard.setData(ClipboardData(text: text));
  } on PlatformException {
    notify(messages.copyTextFailed);
    return;
  } on MissingPluginException {
    notify(messages.copyTextFailed);
    return;
  }
  notify(success ?? messages.copied);
}
