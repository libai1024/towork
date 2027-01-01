# Tasks

**E2 · 收紧领域依赖与手写库拆分规则**　[设计](design.md) · [验收场景](specs/domain-boundaries/spec.md)

可独立启动。建议由架构、应用负责。对应方案 §1.2、§1.4–1.5 工程治理。

定向回归命令为 `flutter test --no-pub test/architecture test/app/workspace_ui_commands_test.dart test/data/local/report_store_test.dart`。

## 1. 守卫与存量

- [x] 1.1 在 `test/architecture/` 记录现有框架导入与手写 part 基线，增加 import、export、条件导入和新增手写分片的反例。验证合法生成文件与独立库通过，反例能定位路径。
- [x] 1.2 在编码规范中写明独立库拆分和 500 行基线规则，测试新增超限、调高基线和移除已降至 500 行以内条目三种结果。

## 2. 分模块迁移

- [x] 2.1 提取 `list_store.dart` 与 `quota_store.dart` 的纯 Dart 接口，把订阅移至 `lib/app/`。用 Provider 替身验证初始化、更新、销毁均只有一份有效订阅，删除对应豁免。
- [x] 2.2 迁移 `category_store.dart`、分类和报告模型中的颜色依赖。以旧 ARGB 样例验证工作区与报告读写值和页面颜色一致，移除对应豁免。
- [x] 2.3 迁移 `data_table_store.dart` 的状态管理，验证行编辑、撤销和跨窗刷新。触达模块按测试覆盖逐步改用 Notifier，记录暂缓项及原因。
- [x] 2.4 复跑定向回归并收紧架构基线，验证原六个领域文件的外部框架豁免清零、无新增手写分片，`tool/check_size_baseline.py` 检查不放宽已有额度。

## 2027-01-01 验收记录

架构测试 10 项通过。原六个领域文件的框架豁免清零，迁移和报告统计使用独立库。文件大小基线检查通过，无新增手写分片。 [验收范围与测试依据](../../../docs/design/VERSION-ACCEPTANCE.md)
