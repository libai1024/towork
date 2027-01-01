# Proposal

**D4 · 记忆收件箱、实体关联与来源核验**　《ToWork 架构评审与演进方案》§3.3 L2、§3.5、§3.7 R2

## Why

AI 提取的记忆与用户认可的记忆需要区分。现有来源、暂停和版本机制可支撑审核，同时避免被删内容重新进入模型上下文。

## What Changes

- 增补发生时间、实体和审核状态，旧存量按已确认读取。
- 自动提取进入待确认收件箱，批量确认、丢弃、查看原话与编辑。
- 统一约束检索、注入和索引，复核暂停、来源、过期时间和纪元。

## Capabilities

### New Capabilities

- `memory-review` 规定记忆的审核流转、来源和可检索范围。

### Modified Capabilities

## Impact

涉及 `MemoryPersistence`、`agent_memory_execution.dart`、`lib/features/memory/`、FC4 和备份。保留显式用户操作与自动提取的区别。

建议由记忆、Agent负责。前置条件为D2（`index-local-search`）、V1（`capture-todos-offline`）。
