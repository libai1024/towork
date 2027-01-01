# Proposal

**D5 · 区分快记、记忆和带来源的回顾问答**　《ToWork 架构评审与演进方案》§2.4 P2-1、§3.4–3.7 R3

## Why

「上次体检是什么时候」需要可靠来源，查询本身不能新建待办或改写记忆。已有时间线、已确认记忆与定稿报告可以提供不同粒度的证据。

## What Changes

- 分流新建、记忆、回顾查询和月度总结，多义输入先澄清。
- 回顾答案附可打开来源，缺少证据时明确告知，已删来源立即失效。
- 以固定问题集评测证据准确性，并保留无模型包时的本地关键词路径。

## Capabilities

### New Capabilities

- `sourced-recall` 规定按意图区分读写、回答证据与无结果反馈。

### Modified Capabilities

## Impact

涉及 `lib/agent/`、回顾查询、报告跳转、模型授权和对话来源组件。可选向量增强另按 FC4 条件评估，基础问答可独立验收。

建议由Agent、检索负责。前置条件为D3（`add-activity-timeline`）、D4（`review-memory-inbox`）、M4（`connect-monthly-review`）。
