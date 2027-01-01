# Proposal

**D1 · 测量万条负载并拆分活跃与历史查询**　《ToWork 架构评审与演进方案》§1.4、§3.7 R1

## Why

工作区当前会联合读取六类实体并解码负载。多年历史会放大启动和跨引擎刷新成本，需要先有万条基线才能决定保留哪些热数据。

## What Changes

- 用同设备、同合成库记录基线，接入状态、到期、完成和取消时间的可重建投影及索引。
- 活跃待办保持可观察，较早完成项按需查询，保留全历史报告和写入校验能力。
- 对照全量结果验证后台补齐、撤销、跨窗口刷新与恢复。

## Capabilities

### New Capabilities

- `todo-history-projection` 规定历史读取的可见性、完整性与可测的读取边界。

### Modified Capabilities

## Impact

涉及 `SqliteWorkspaceCommandStore`、`LocalWorkspaceSession`、`EngineSync`、SQLite 迁移和查询消费者。保留权威工作区事务。

建议由数据、性能负责。前置条件为M2（`version-period-reports`）。
