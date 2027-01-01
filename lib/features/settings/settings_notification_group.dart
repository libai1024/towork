part of 'settings_page.dart';

extension _NotificationSettings on _SettingsPageState {
  Widget _buildNotificationSettings() {
    if (!ref.watch(notificationServiceProvider).supported) {
      return SettingsGroupCard(
        flat: true,
        children: [
          SettingsRow(
            compact: true,
            icon: LucideIcons.bellOff,
            title:
                context.strings.localNotificationsAreUnavailableOnThisPlatform,
          ),
        ],
      );
    }
    final notifyDue = ref.watch(notifyDueEnabledProvider);
    final notifyMorning = ref.watch(notifyMorningEnabledProvider);
    final (morningH, morningM) = ref.watch(notifyMorningTimeProvider);
    final notifyReport = ref.watch(notifyReportEnabledProvider);
    final morningTime =
        '${morningH.toString().padLeft(2, '0')}:${morningM.toString().padLeft(2, '0')}';

    final worker = ref.watch(notificationCoordinatorProvider);

    Widget buildCard({String? statusValue, Widget? footer}) =>
        SettingsGroupCard(
          flat: true,
          footer: footer,
          children: [
            SettingsSwitchRow(
              compact: true,
              icon: LucideIcons.alarmClock,
              title: context.strings.dueReminders,
              value: notifyDue,
              onChanged: (v) =>
                  savePreferences(context, ref, {'notify_due': v}),
            ),
            // 行点按 = 打开时间选择/开启，与开关切换是两个不同操作，
            // 保持复合语义但开关播报名区分开，避免与行按钮完全重复。
            SettingsRow(
              compact: true,
              icon: LucideIcons.sunrise,
              title: context.strings.morningDigest,
              value: notifyMorning ? morningTime : context.strings.off,
              showChevron: notifyMorning,
              onTap: notifyMorning
                  ? _pickMorningTime
                  : () =>
                        savePreferences(context, ref, {'notify_morning': true}),
              trailing: SettingsSwitch(
                value: notifyMorning,
                onChanged: (v) =>
                    savePreferences(context, ref, {'notify_morning': v}),
                semanticLabel: context.strings.morningDigestSwitch,
              ),
            ),
            SettingsSwitchRow(
              compact: true,
              icon: LucideIcons.fileText,
              title: context.strings.reportReadyNotifications,
              value: notifyReport,
              onChanged: (v) =>
                  savePreferences(context, ref, {'notify_report': v}),
            ),
            SettingsRow(
              compact: true,
              icon: LucideIcons.circleHelp,
              title: context.strings.notificationSettings,
              value: statusValue,
              showChevron: true,
              onTap: () => showNotificationDiagnostics(context),
            ),
          ],
        );

    if (worker == null) return buildCard();
    // Keep the group itself searchable while its permission status changes.
    final state =
        ref.watch(notificationStateProvider).valueOrNull ?? worker.current;
    final access = state.access;
    final status = access == null
        ? state.error
              ? context.strings.failed
              : context.strings.checkingPermissions
        : access.enabled
        ? context.strings.systemNotificationsEnabled
        : context.strings.off;
    final needsAttention =
        access?.supported != false &&
        (access?.enabled == false || state.failed > 0 || state.error);
    return buildCard(
      statusValue: status,
      footer: needsAttention ? const NotificationPermissionHint() : null,
    );
  }
}
