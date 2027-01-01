# Tasks

**D2 · 中文二元组全文检索与回退**　[设计](design.md) · [验收场景](specs/local-text-search/spec.md)

依赖 D1。建议由数据、检索负责。对应方案 §3.4、§3.7 R1。

定向回归命令为 `flutter test --no-pub test/data/local/memory_persistence_test.dart test/data/local/memory_context_test.dart test/data/local/mobile_migration_test.dart`。

## 1. 设备能力与召回

- [x] 1.1 在 Android、iOS 实际打包的 SQLite 上运行 FTS5 建表、写入、查询探针，macOS 做回归。记录系统和库版本，并在禁用能力时验证正常启动。
- [x] 1.2 构建中文二元组与 `unicode61` 索引，测试「房租」「过敏」「咖啡」「开题报告」都能命中目标，单字、空白、特殊字符及缺扩展回退路径均有断言。
- [x] 1.3 实现 bm25、时间衰减和类型权重排序，输出引用及有界摘录。用同分、分页和多来源样例验证固定顺序、去重和结果上限。

## 2. 一致性和性能

- [x] 2.1 接入待办与记忆的增量更新、清空、撤销和恢复后重建，注入回填中断及并发删除。验证旧索引无法找回已删内容，重建结果与源记录一致。
- [x] 2.2 在普通检索和 `chat_prompt_context.dart` 复核来源、过期与审核状态。测试权限变化和暂停边界，注入仍最多 5 条、每条最多 120 字且不含原话。
- [x] 2.3 复用 D1 万条库在双端对比 LIKE 和全文检索，固定首屏目标集，记录 p50/p95、首屏召回和慢帧。对照 1.2 的四词结果和 D1 预算归档实测值。

## 2026-12-29 验收记录

[固定四词、双端和 macOS 对照](../../../docs/design/WORKSPACE-SCALE.md)覆盖 SQLite 3.53.4、禁用全文、单字和强制回退。local_text_search_test.dart 与 capture_scope_test.dart 同时验证重建、恢复、原话隔离及跨连接删除。
