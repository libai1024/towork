# Proposal

**V3 · 增加 iOS 系统快记与 Android 录音组件**　《ToWork 架构评审与演进方案》§2.4 P1-1/P1-4

## Why

现有桌面组件进入「今日」，尚缺 iOS 系统快记和 Android 桌面一键录音。系统重复投递也可能让一次动作开始多次录音。

## What Changes

- 提供 iOS「语音记一条」快捷指令、操作按钮和受支持的控制中心入口。
- 新增 Android 快记组件，保留「今日」与现有磁贴行为。
- 共享一次消费、权限拒绝、宿主重建和不支持时的回退规则。

## Capabilities

### New Capabilities

- `voice-shortcuts` 规定系统入口的权限、唤醒、去重与录音反馈。

### Modified Capabilities

## Impact

涉及 `ios/Runner/`、`ios/ToWorkTodayWidget/`、Android 宿主、`AssistLaunch` 和应用装配。仅在可交互状态采音，真机核对锁屏限制。

建议由iOS、Android负责。前置条件为V1（`capture-todos-offline`）。
