# Tasks

**D1 · 测量万条负载并拆分活跃与历史查询**　[设计](design.md) · [验收场景](specs/todo-history-projection/spec.md)

依赖 M2。建议由数据、性能负责。对应方案 §1.4、§3.7 R1。

定向回归命令为 `flutter test --no-pub test/data/local/workspace_command_store_test.dart test/app/engine_sync_test.dart test/data/local/mobile_migration_test.dart`。

## 1. 先建立性能对照

- [x] 1.1 生成相同活跃集、分别含 0 和 1 万条历史的固定种子库，覆盖软删除、同刻完成和跨期记录。重复生成并核对条数及预期报告一致。
- [x] 1.2 在相同设备与构建测冷启、改一行表格、完成一项和跨引擎刷新，记录 SQL、解码行数、重建次数、慢帧、p50/p95。依据结果写明热数据天数 N、分页量和回归预算。

## 2. 索引与读取分流

- [x] 2.1 新增包含状态、截止、完成、取消、删除和版本的投影及时间索引。用迁移中断、回填重试和查询计划确认无漏项且范围查询命中索引。
- [x] 2.2 在 FC1 提交和撤销事务更新投影，测试人工、Agent、恢复与故障回滚后逐行对照原始负载，过期版本不能覆盖新投影。
- [x] 2.3 让 `LocalWorkspaceSession` 保留活跃数据，早期历史按时间及 ID 翻页，测试同刻边界、跨页更新、外部提交和 `EngineSync` 刷新失败重试。
- [x] 2.4 保留报告、提醒和写入校验的完整视图，复跑 1.2 四条路径并用全量读取作对照，验证数字一致、活跃解码量不随一万条历史等比例增长。

## 2026-12-29 验收记录

[双端与 macOS 对照](../../../docs/design/WORKSPACE-SCALE.md)记录四条读写路径。万条库开库解码从 10,034 行降到 34 行。历史详情按 ID 临时加载，关闭后释放。迁移、事务回滚、同刻翻页和跨窗口变更见 todo_history_test.dart。
