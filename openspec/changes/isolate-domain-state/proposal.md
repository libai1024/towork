# Proposal

**E2 · 收紧领域依赖与手写库拆分规则**　《ToWork 架构评审与演进方案》§1.2、§1.4–1.5 工程治理

## Why

领域层仍有六个文件直接依赖 Flutter、Riverpod 或 UI 类型，按行数机械拆分也会留下共享私有状态。当前架构测试可逐步收紧。

## What Changes

- 把状态容器移到应用层，让领域契约只暴露纯 Dart 数据和行为，逐项移除豁免。
- 手写新库按职责独立导入，禁止新增机械拆分，继续执行 500 行限制与存量只减。
- 触达模块按测试证据逐步迁移 Notifier，保持数据格式与页面行为。

## Capabilities

### New Capabilities

- `domain-boundaries` 规定持续集成对领域外向依赖和手写库拆分的判定。

### Modified Capabilities

## Impact

涉及 `lib/domain/repositories/`、分类和报告模型、`lib/app/`、`test/architecture/`。保留 Flutter 单包结构，跨端桥生成试点另排。

建议由架构、应用负责，可独立启动。
