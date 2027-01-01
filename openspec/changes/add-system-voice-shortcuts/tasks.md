# Tasks

**V3 · 增加 iOS 系统快记与 Android 录音组件**　[设计](design.md) · [验收场景](specs/voice-shortcuts/spec.md)

依赖 V1。建议由iOS、Android负责。对应方案 §2.4 P1-1/P1-4。

定向回归命令为 `flutter test --no-pub test/data/platform/assist_channel_test.dart test/data/platform/today_widget_entry_test.dart test/quick_assist_panel_test.dart`。

## 1. 一次唤起协议

- [x] 1.1 为系统快记定义来源、一次性请求 ID、权限和消费状态，在平台契约文档中补齐支持矩阵。用替身验证冷启、热启和重复回调只消费一次。
- [x] 1.2 应用层接入 V1，测拒绝、系统弹窗返回、主动取消、宿主重建和旧宿主降级。断言未获权限不录音，事后授权不自动续录。

## 2. 平台交付

- [x] 2.1 在 `ios/Runner/` 接入「语音记一条」App Intent 和快捷指令，在系统支持时提供操作按钮与控制中心入口。验证三种入口都显示录音反馈、可立即取消并能离线保存。
- [x] 2.2 在 Android 新增可独立放置的录音组件，复用快问语音启动。组件与原今日入口分别点击，核对前者一次开麦、后者只进入待办列表。
- [ ] 2.3 在实体 iPhone 和 Android 设备记录版本、解锁要求、入口动作数与最终落库数，验证支持条件下 iOS 锁屏两步内、Android 桌面一步及连点去重，列明不支持的硬件。

## 2027-01-01 验收记录

在 Android 模拟器分别放置并点击两个桌面组件。iOS 直接调用原生操作，并用 Flutter 替身覆盖快捷指令和控制中心的录音反馈、保存与取消。操作按钮复用快捷指令。

iPhone 17 Pro Max 模拟器（iOS 26.5）的系统「快捷指令」中可见「语音记一条」。点按时应用在后台或已终止均提示「无法运行 App 快捷指令」。Xcode 直接构建的测试包与独立的 SwiftUI 对照应用也出现 `linkd` 的 `requiresValidBundle` 拒绝和 `Couldn't find AppShortcutsProvider`。本轮只确认入口展示。真机的唤起、解锁、动作数与最终保存仍由 2.3 核对。见[验收记录](../../../docs/design/VERSION-ACCEPTANCE.md)。
