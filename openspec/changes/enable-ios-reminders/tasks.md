# Tasks

**P1 · 接通 iOS 本地提醒与滚动补排**　[设计](design.md) · [验收场景](specs/ios-reminders/spec.md)

可独立启动。建议由iOS、通知负责。对应方案 §1.4、§2.4 P0-2。

定向回归命令为 `flutter test --no-pub test/data/notifications/native_notification_service_test.dart test/app/notification_coordinator_test.dart test/settings_notification_capability_test.dart`。

## 1. 权限与原生适配

- [x] 1.1 在 FC3 增补 iOS 能力和授权状态表，用插件替身验证初始化零弹窗、主动授权、拒绝、撤回与恢复均返回预期状态。
- [x] 1.2 在 `NativeNotificationService` 和 `ios/Runner/` 接好初始化、权限、系统设置、排期、读取及取消。回归 Android 精确权限和 macOS 路径，确认两端调用不变。
- [x] 1.3 把授权状态和重试接入设置及提醒编辑页。组件测试确认拒绝时规则仍在且不显示登记成功，返回前台可重新检查。

## 2. 滚动窗口与点击

- [x] 2.1 在 `notification_coordinator_test.dart` 构造 70 条候选和 30 日外规则，含摘要和同刻顺序。断言登记最近 60 条，最早 10 条失效后补足且不超限。
- [x] 2.2 接入冷启动与运行中点击，核验任务代次和目标。测试改期、删除、失效负载和重复回调，正常目标只打开一次。
- [ ] 2.3 扩充 `integration_test/free_notifications_test.dart` 的 iOS 分支。在 iPhone 真机记录锁屏到点、点击、撤权、补排及应用重启结果，分列系统登记与实际递送，模拟器单独标明。

## 模拟器与真机记录

2026-12-29 在隔离模拟器执行 [原生通知集成测试](../../../integration_test/free_notifications_test.dart)。未授权时保留 1 条本地规则，操作后保留 2 条，系统登记为 0。授权时人为移除一条系统登记，刷新后使用新编号补排。完成后队列清空，重新打开待办和重建应用会话后恢复到 2 条。用系统队列返回的负载注入点击回调，验证详情只打开一次。

| 测试环境 | 权限与系统登记 | 实际递送 |
| --- | --- | --- |
| iPhone 17 Pro 模拟器，iOS 26.5 | 首次未授权 0 条。独立运行中主动调起系统弹窗，选择允许后 2 条。没有 Android 精确闹钟入口 | 未测锁屏 |
| iPhone 17 Pro Max 模拟器，iOS 26.5，2027-01-01 | 隔离测试包登记 2 条，撤权后 0 条。第一条过期后恢复权限，回前台及重启均只剩 1 条 | 从系统锁屏分别打开后台和已终止的应用，每次到达对应详情一次。使用模拟器系统界面，未注入点击回调 |
| Pixel 7 模拟器，Android 16 | 拒权 0 条，已授权且没有精确闹钟权限时 2 条 | 未测锁屏 |
| iPhone 17 Pro Max 真机，iOS 26.6.2 | 已确认配对和开发模式。现有描述文件不包含设备，独立测试包等待 Xcode 团队登录签名 | 未安装本轮构建，仍待锁屏、撤权、补排和重启实测 |

2027-01-01 复测发现，关闭通知时系统可能隐藏已登记的提醒，重新授权后旧登记再次出现。修复前，同一条未来提醒在模拟器锁屏显示两次。现在按系统编号、任务编号和租约代次核对已取消记录，清理待排队列与通知中心后再补排。在系统设置中恢复授权的瞬间，系统仍可能先展示已过期的横幅。应用在回到前台后移除对应旧通知，不再补发过期项。见[协调器测试](../../../test/app/notification_coordinator_test.dart)。

默认运行不申请授权。全新 iOS 测试设备可在 `flutter test --no-pub -d <设备> integration_test/free_notifications_test.dart` 中加 `--dart-define=NOTIFICATIONS_REQUEST_PERMISSION=true` 主动验证系统请求，另加 `--dart-define=NOTIFICATIONS_REQUIRE_GRANTED=true` 要求走授权分支。70 条候选、30 日外规则、共用 60 条上限和同刻排序另由[协调器测试](../../../test/app/notification_coordinator_test.dart)覆盖。
