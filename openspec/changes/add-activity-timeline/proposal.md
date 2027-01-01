# Proposal

**D3 · 重建操作时间线并提供按期回顾**　《ToWork 架构评审与演进方案》§3.3 L1、§3.5、§3.7 R2–R3

## Why

当前操作回执能说明谁改了什么，却没有按时间浏览、筛选并回到原话的统一入口。长期回顾还需要在删除或撤销后保持可信。

## What Changes

- 从操作日志重建创建、完成、改期、取消事件，处理撤销、删除与跨窗口更新。
- 支持日、周、月浏览、分类过滤、检索、原待办和原话跳转。
- 补充可永久关闭的「那时今日」及按月 Markdown 月记。

## Capabilities

### New Capabilities

- `activity-timeline` 规定事件投影的来源、浏览、清除和月记导出。

### Modified Capabilities

## Impact

涉及 `WorkspaceOperations`、快记原话、全文检索、新增回顾页和应用路由。事件可以重建，已定稿报告数字保持冻结。

建议由数据、回顾负责。前置条件为D2（`index-local-search`）、V1（`capture-todos-offline`）。
