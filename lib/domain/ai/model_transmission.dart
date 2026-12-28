import 'dart:async';

import 'model_gateway.dart';

/// Checks permission to send model content to one exact HTTPS origin.
typedef AuthorizeModelTransmission = Future<void> Function(
  String origin,
  String provider,
);

Future<void> authorizeModelRequest(
  AuthorizeModelTransmission authorize,
  ModelProfile profile,
  ModelCancellation? cancellation,
) => prepareModelTransmission(
  cancellation,
  () => authorize(profile.completionsUri.origin, profile.descriptor.label),
);

/// Consent and attachment reads may finish after the user leaves. Stop
/// waiting immediately, keeping an error handler on the losing future.
Future<T> prepareModelTransmission<T>(
  ModelCancellation? cancellation,
  Future<T> Function() prepare,
) async {
  if (cancellation == null) return prepare();
  cancellation.checkCancelled();
  final stopped = Completer<T>();
  final detach = cancellation.onCancel(() {
    stopped.completeError(const ModelFailure(ModelFailureCode.cancelled));
  });
  try {
    final value = await Future.any([Future<T>.sync(prepare), stopped.future]);
    cancellation.checkCancelled();
    return value;
  } finally {
    detach();
  }
}
