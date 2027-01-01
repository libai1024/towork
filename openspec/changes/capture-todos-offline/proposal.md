# Proposal

**V1 · 快记离线落库、保留原话与本机指标**　《ToWork 架构评审与演进方案》§2.2、§2.4 P0-1/P0-4、§3.3 L0

## Why

当前语音识别已有本地能力，但快记仍可能卡在账号、网络或额度上。快记入口应在收到有效转写后立即留下可撤销的本地结果。

## What Changes

- 快问语音、磁贴、待办页按住说话和明确的文字快记共享本地提交，保留聊天语音和分享预填行为。
- 保存可删原话、来源和操作号，中文日期、提醒与重复规则能离线解析，不确定时进入待整理。
- 设置页按入口展示耗时、一次成功率、撤销率和失败原因，无上传。

## Capabilities

### New Capabilities

- `offline-todo-capture` 规定快记的提交边界、原话追溯、容错与本机指标。

### Modified Capabilities

## Impact

涉及 `SpeechCaptureController`、快问、待办、FC1 工作区命令及 FC6 恢复。沿用本机识别、已有中断转草稿与版本化撤销，V2 补交互和可选精修。

建议由语音、待办、数据负责。前置条件为M3（`manage-monthly-routines`）、P2（`restore-workspace-backups`）。
