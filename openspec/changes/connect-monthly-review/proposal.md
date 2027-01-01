# Proposal

**M4 · 接通月初卡片、每月提醒与语音回顾**　《ToWork 架构评审与演进方案》§4.3、§4.8 第 4 项

## Why

月初回顾应能从待办页、通知和对话进入同一份报告，避免各入口独立计算或误触发付费小结。

## What Changes

- 每月 1–7 日展示可忽略的上月回顾和本月固定事项数量。
- 为每月 1 日预排本地通知，点击后按目标周期打开，应用未运行时无需先生成报告。
- 新增带周期校验的 Agent 报告工具，复用归档并呈现真实任务状态。

## Capabilities

### New Capabilities

- `monthly-review-entry` 规定月初卡片、通知和语音工具的周期路由及幂等行为。

### Modified Capabilities

## Impact

涉及 `todo_list_page.dart`、`lib/app/routes.dart`、`NotificationCoordinator`、FC3、FC5 和 `lib/agent/`。扩展通知目标类型，保持旧待办链接。

建议由应用、Agent、通知负责。前置条件为M2（`version-period-reports`）、M3（`manage-monthly-routines`）、P1（`enable-ios-reminders`）。
