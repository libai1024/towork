# Tasks

**M2 · 支持历史周期、定稿、修订和月报详情**　[设计](design.md) · [验收场景](specs/period-report-archive/spec.md)

依赖 M1。建议由报告、数据负责。对应方案 §4.1 B1–B2、§4.3–4.4。

定向回归命令为 `flutter test --no-pub test/app/report_generation_test.dart test/data/local/report_store_test.dart test/data/local/mobile_migration_test.dart test/features/reports`。

## 1. 复现与归档迁移

- [x] 1.1 先在生成服务和生产页面分别写 B1、B2 失败测试，固定本月 3 日 2 项、31 日 40 项、跨年上月、上周和历史月份，记录当前返回旧值与菜单缺项。
- [x] 1.2 扩展报告领域契约及 FC5，定义 `period_state`、`revision`、`metrics_hash`、`metrics_version` 与小结来源，测试旧文档与新文档互读，区分草稿和小结状态。
- [x] 1.3 为 `app_database.dart` 和迁移库实现 13→14，增加当前周期唯一映射和修订历史。更新 Drift 生成文件并留存 schema 14 夹具，新库与升级库结构比对一致。
- [x] 1.4 从 `test/fixtures/local/schema_v13.sql` 注入旧周月报、同月历史 ID 和小结。双连接同时升级后逐条核对数量、原 ID、指标和原文，模拟中断确认版本及数据回滚。

## 2. 统一打开与修订

- [x] 2.1 给 `ReportGenerationService` 增加按周首或年月打开的入口。用 1.1 证明进行中重开会重算，次月首次打开后补做、删除或改分类均不修改定稿。
- [x] 2.2 为 `SqliteReportStore` 增加带预期版本的发布与旧版查询。两连接同时首次打开和同时修订时分别验证只有一份当前版，失败可回看旧版，同请求重试仅增一版。
- [x] 2.3 让小结的发起、缓存、失败和最终写入都核对目标指标与修订。保留取消、账户切换及防重复请求测试，新增迟到响应、数据变化标过期和自动请求数为零三例。

## 3. 生产页和同版输出

- [x] 3.1 更新 `production_reports_view.dart` 与详情路由，提供本周、上周、本月、上月及年月选择。用 `report_page_production_test.dart` 验证未来月禁选、跨年、空月和重开直达。
- [x] 3.2 为详情快照补齐按周趋势、分类、按月系列达成及结转证据。按 §4.3 顺序渲染并提供修订切换，用中英日、大字号与深浅主题测试核对版本和布局。
- [x] 3.3 接通逐项顺延与放弃，提交前核对记录版本。验证取消、冲突、撤销只影响当前选中待办，定稿数字保持不变。
- [x] 3.4 在 `report_export.dart` 增加本地 PDF 分页，复用 Markdown 和 PNG 的同版数据。扩充 `report_export_test.dart`，核对长中文、空月、跨页、取消与渲染失败重试均不触发模型。
- [x] 3.5 以两个隔离连接完成生成、定稿、修订、重启、旧链接查看及三种导出，留存同一修订数字比对记录，复跑定向回归。

## 验收记录（2026-12-29）

- [生成服务](../../../test/app/report_generation_test.dart)和[生产页面](../../../test/features/reports/report_page_production_test.dart)先复现旧快照与缺少历史入口，再核对进行中重开、跨年选月、空月、禁选未来月、历史版只读和过期总结。按钮用「生成新版本」，与「生成总结」分开。
- [迁移](../../../test/data/local/mobile_migration_test.dart)和[双连接](../../../test/data/local/report_store_test.dart)核对 13→14、同月旧链接、并发发布、回滚与重试。[结转](../../../test/app/report_carry_commands_test.dart)按选中待办的当前版本执行，原定稿不变。
- [重开与导出](../../../test/features/reports/report_reopen_export_test.dart)两版到期完成率为 1/2 与 2/3。[11 月样例](../../../test/features/reports/report_pdf_test.dart)第 1 版为 3/5、结转 2 项，第 2 版为 4/5、结转 1 项。补录按完成日归周，各周之和与月合计一致。核对 Markdown、PNG 与 PDF，长中文样例 3 页，导出期间模型请求为 0。
- 生成上述合成样例时给两个测试传入 `--dart-define=REPORT_REVIEW_DIRECTORY=<绝对目录>` 和 `--dart-define=REPORT_REVIEW_FONT=<本机中文字体路径>`。普通回归使用临时目录。
