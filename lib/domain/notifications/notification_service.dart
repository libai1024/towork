class NotificationAccess {
  const NotificationAccess({
    required this.enabled,
    required this.exact,
    this.supported = true,
  });
  final bool enabled, exact, supported;
}

class PendingNotice {
  const PendingNotice(this.id, this.payload);
  final int id;
  final String? payload;
}

abstract interface class NotificationService {
  /// Whether this host implements local notification scheduling, regardless
  /// of the user's current OS permission.
  bool get supported;

  Future<void> initialize(void Function(String?) onOpen);
  Future<NotificationAccess> inspect();
  Future<void> requestPermission();
  Future<void> requestExactPermission();
  Future<void> openSettings();
  Future<List<PendingNotice>> pending();

  /// Visible notifications with a payload, for retiring obsolete requests.
  /// These are separate from pending requests and do not count as receipts.
  Future<Map<int, String>> deliveredPayloads();
  Future<void> schedule({
    required int id,
    required DateTime at,
    required String title,
    required String body,
    required String payload,
    required bool exact,
  });
  Future<void> cancel(int id);
}
