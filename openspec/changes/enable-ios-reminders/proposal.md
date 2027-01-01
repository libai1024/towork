# Proposal

**P1 · 接通 iOS 本地提醒与滚动补排**　《ToWork 架构评审与演进方案》§1.4、§2.4 P0-2

## Why

`NativeNotificationService.supported` 只覆盖 Android 和 macOS。iPhone 保存了提醒规则却不能在锁屏时收到提醒。

## What Changes

- 增加 iOS 初始化、按需授权、权限复查、设置跳转、排期、取消与点击处理。
- 让 iOS 参与共用滚动窗口，前台恢复补排，区分已登记、延后和已送达。
- 用 iPhone 和其他平台回归验证冷启动、锁屏、撤权与大量提醒。

## Capabilities

### New Capabilities

- `ios-reminders` 规定iOS 提醒的授权、滚动登记与打开行为。

### Modified Capabilities

## Impact

涉及 `ios/Runner/`、现有 `flutter_local_notifications`、`NotificationService`、FC3 和设置页。iOS 后台维护仅评估可行性，准时性验收依靠预排与真机观察。

建议由iOS、通知负责，可独立启动。
