# Tasks

**E1 · 更新产品现状并替换 Markdown 依赖**　[设计](design.md) · [范围](proposal.md)

可独立启动。建议由客户端维护负责。对应方案 §1.4–1.5 稳定性维护。

定向回归命令为 `flutter test --no-pub test/features/chat/reply_rendering_test.dart test/features/chat/chat_selection_test.dart test/features/reports/report_markdown_table_test.dart`。

## 1. 核对文档现状

- [x] 1.1 更新 `PRODUCT.md` 的持久化、Agent、语音与三端现状，将历史演示描述移入带日期的历史说明。逐项对照 `docs/ARCHITECTURE.md` 和双端计划核验当前证据。
- [x] 1.2 校正产品文档中的仓库内链接，标出尚待真机验证的能力。执行 `python3 tool/check_upgrade_docs.py` 并另逐条核对 `PRODUCT.md` 新链接可达。

## 2. 保留 Markdown 行为

- [x] 2.1 在定向用例中补齐代码复制、跨消息选择、链接、表格和长中文换行的行为基线，确认当前实现通过后再切换依赖。
- [x] 2.2 在 `pubspec.yaml` 和两个直接使用控件替换为 `flutter_markdown_plus`，审查 `pubspec.lock` 差异。用固定 SDK 运行 `flutter pub get --enforce-lockfile` 并验证无旧导入。
- [x] 2.3 执行定向回归并在窄屏、大字号和桌面布局检查选择与复制，记录迁移前后效果一致的证据。

## 2026-12-29 验收记录

替换前后同一组 12 项渲染、链接、选择和复制用例通过，覆盖 320 像素宽、两倍字号和 1100 像素宽。锁定 flutter_markdown_plus 2.0.2 和 markdown 7.4.0，执行 flutter pub get --enforce-lockfile 通过。PRODUCT.md 内部链接及升级说明检查通过。
