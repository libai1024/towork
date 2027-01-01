# Design

## Context

领域仓库 `list_store.dart`、`category_store.dart`、`quota_store.dart`、`data_table_store.dart` 以及分类和报告模型仍有框架依赖。现有测试已限制层间导入和大文件基线。 变更范围见[提案](proposal.md)。

## Goals / Non-Goals

- **目标**　逐个移除领域豁免，用自动化约束新拆分的独立性。
- **范围外**　不整体升级 Riverpod 大版本，不拆多包，不批量重写既有 part。

## Decisions

### 1. 先契约再移动状态

领域保留纯 Dart 模型和读写接口，应用层承接订阅及状态容器。颜色使用已有持久化整数，界面才映射为 `Color`。先以旧库、Provider 替身和组件测试锁定行为，每迁出一处就移除一项例外。触达时评估 Notifier，集中重写会扩大回归面。

### 2. 机器守卫只减

在 `source_rules.dart` 和分层测试中覆盖 import、export、条件导入与 part。登记存量手写分片，禁止新增，生成代码按已有规则排除。与文件大小守卫并行，优先拆出可独立导入和单测的职责。

## Risks / Trade-offs

- [并行改动引起冲突] → 按目录分批合入，先处理未与月报和语音改动冲突的模块，旧 API 的调用方迁完再删除。

## Migration Plan

先引入测试夹具和只减规则，再分模块迁移和收紧。出现问题时保留纯 Dart 契约，通过应用层兼容适配恢复原行为，数据库格式保持不变。
