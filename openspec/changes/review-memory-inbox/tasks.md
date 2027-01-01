# Tasks

**D4 · 记忆收件箱、实体关联与来源核验**　[设计](design.md) · [验收场景](specs/memory-review/spec.md)

依赖 D2、V1。建议由记忆、Agent负责。对应方案 §3.3 L2、§3.5、§3.7 R2。

定向回归命令为 `flutter test --no-pub test/data/local/memory_persistence_test.dart test/data/local/memory_context_test.dart test/agent/delayed_memory_write_test.dart test/features/memory`。

## 1. 数据与审核契约

- [x] 1.1 更新 FC4 及迁移，引入发生时间、审核状态和 `memory_entities`。旧库与 FC6 往返确认有效存量已确认，缺失时间保持未知，过期状态不丢。
- [x] 1.2 在 `memory_persistence.dart` 和 `agent_memory_execution.dart` 分离用户保存与 AI 候选。测试未确认候选只进收件箱，已有记忆仍可查看。
- [x] 1.3 统一 D2 搜索、模型注入和实体联查的可见性。分别构造待确认、已确认、过期、丢弃四种状态，只有有效已确认内容可作为事实返回。

## 2. 用户操作与竞态

- [x] 2.1 在记忆页提供收件箱、发生时间、关联实体和来源跳转。组件测试核对原消息、原待办、原话及来源失效四种路径。
- [x] 2.2 实现按版本批量确认与丢弃。用选中两条、其中一条被并发修改的夹具验证整批拒绝并刷新，重新选择后只改变目标项。
- [x] 2.3 测试暂停、新增、删除、清空、旧 epoch 回包和索引重建的组合，证明暂停时无新增，历史抽取任务无法恢复已清理的内容。

## 2027-01-01 验收记录

待确认内容不参与事实检索。批量冲突不部分提交，暂停和清空后旧任务不能恢复内容。单条与多条丢弃另有键盘和语义树测试。 [验收范围与测试依据](../../../docs/design/VERSION-ACCEPTANCE.md)
