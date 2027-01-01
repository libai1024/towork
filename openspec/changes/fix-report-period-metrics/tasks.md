# Tasks

**M1 · 统一周月统计口径与设备时区**　[设计](design.md) · [验收场景](specs/report-period-metrics/spec.md)

可独立启动。建议由共享业务、数据负责。对应方案 §4.1 B3–B5、§4.2。

定向回归命令为 `flutter test --no-pub test/data/local/report_store_test.dart test/app/report_generation_test.dart test/features/visualization/viz_stats_test.dart`。

## 1. 锁定旧问题与 v2 定义

- [x] 1.1 在 `report_store_test.dart` 先写 B3 的失败测试。11 月到期 10 项、当月完成 5 项、下月补做 5 项，断言回看仍为 5/10、结转 5。
- [x] 1.2 在同一夹具加入 B4 的 31 个每日、5 个每月已完成实例和额外 90 天预生成数据。断言本月到期率 36/36，新建不含任何远期实例。
- [x] 1.3 在 `docs/free/contracts/FC5-reports.md` 并列 v1、v2 定义，写明日期归属、无截止、删除、跨期取消和重开局限。用三组明细手算结果与测试期望核对。

## 2. 实现期末判定与兼容读写

- [x] 2.1 为待办模型、编解码、校验及命令增加 `cancelled_at`，补 `workspace_command_store_test.dart` 覆盖取消、改标题、恢复、撤销及旧负载缺字段，验证无关编辑不篡改时间。
- [x] 2.2 更新 `TodoPeriod` 和 `ReportSnapshotBuilder`，对本期、前期和分类使用相同规则。跑通 1.1、1.2，补测期末零时、逾期补做、无截止、空分母与软删除。
- [x] 2.3 让 `ReportMetrics` 兼容缺版本的 v1，新增 v2 口径、结转与分子分母。往返序列化后逐项比较旧快照内容和新口径标签。

## 3. 统一日历与图表

- [x] 3.1 先在 `report_generation_test.dart` 固定时钟复现 B5，再接入设备 IANA 时区和本地自然周月边界。断言冰岛、上海月末 23:30、次月零时及夏令时周各归正确周期。
- [x] 3.2 替换 `kProductionReportTimezone` 的生产调用并保留历史时区读取。以无效时区和旅行后重开两例验证提示与归档边界。
- [x] 3.3 改接 `viz_stats.dart` 与报告展示，用同一明细对比趋势、月报和环比。执行定向回归，确认两边均以百分点展示可比较的变化，分母为零显示「—」。

**验证记录（2026-12-29）**　[FC5](../../../docs/free/contracts/FC5-reports.md) 的三组样例与 Dart、SQLite 结果一致。11 月到期 10 项，12 月补做 5 项后回看 11 月仍为 5/10、结转 5。31 个每日实例加 5 个月度实例为 36/36，额外预生成的 90 天不计入。跨时区测试覆盖本地零时和夏令时。旧报告保持 v1。损坏的操作记录不阻断加载，缺失取消时间且无法追溯时显示估算提示。进行中报告重算和定稿修订由 [M2](../version-period-reports/tasks.md) 跟进。
