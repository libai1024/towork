# Proposal

**M3 · 在现有重复引擎上管理每月固定事项**　《ToWork 架构评审与演进方案》§4.5–4.6

## Why

每月规则和预生成窗口已经存在，但新建时无法选重复，日常列表也会显示远期实例。用户还需要管理整组系列并保留每期记录。

## What Changes

- 新建和语音确认展示未来三次，支持月末、最后工作日与第几个周几。
- 按月系列自动进入固定事项管理，提供分组、近六期、暂停、跳过、恢复、范围编辑和补记策略。
- 保留 90 天生成窗口，分离默认可见性、排期和计分，同步月报固定事项明细。

## Capabilities

### New Capabilities

- `monthly-routines` 规定月度系列的日期、操作、可见性、提醒与统计。

### Modified Capabilities

## Impact

复用 `lib/domain/recurrence/`、`seriesDefaults`、`RecurrenceWindow` 和 FC1 回执。接入 `create_todo_sheet.dart`、待办列表、新增 `lib/features/routines/`、提醒和报告投影。

建议由待办、日历负责。前置条件为M2（`version-period-reports`）。
