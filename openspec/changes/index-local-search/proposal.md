# Proposal

**D2 · 中文二元组全文检索与回退**　《ToWork 架构评审与演进方案》§3.4、§3.7 R1

## Why

长期记忆使用中文二元组和 LIKE 扫描。数据增长后，用户仍需快速找到「房租」等短词，也要能在缺少全文能力的设备上查找。

## What Changes

- 为授权来源构建可重建的中文二元组索引和有界排序，覆盖待办与可用记忆。
- 确认实际打包数据库能力，单字及不可用时回退关键词匹配。
- 同步处理变更、删除、过期、暂停、重建及恢复，保留模型上下文限制。

## Capabilities

### New Capabilities

- `local-text-search` 规定本地搜索的中文短词召回、排序、回退和可见性。

### Modified Capabilities

## Impact

涉及 `memory_persistence.dart`、本机搜索服务和 `chat_prompt_context.dart`。D3、D4 增加时间线与审核过滤。向量属于单独的条件项。

建议由数据、检索负责。前置条件为D1（`project-todo-history`）。
