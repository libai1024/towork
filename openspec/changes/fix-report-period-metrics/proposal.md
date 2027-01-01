# Proposal

**M1 · 统一周月统计口径与设备时区**　《ToWork 架构评审与演进方案》§4.1 B3–B5、§4.2

## Why

期末仍未完成的待办会随今天的状态消失，提前生成的未来实例又会压低完成率。生产报告用上海时区划分所有人的周和月。

## What Changes

- **BREAKING** 同步修订 FC5 为 v2，到期完成率、完成数、新建数与结转分别计算，旧报告保留原定义。
- 为取消事件保存时间，用设备时区划定周期，图表和报告共享计算。
- 用原生 Dart 用例复现跨期补做、超前实例和月末错位。

## Capabilities

### New Capabilities

- `report-period-metrics` 规定自然周期、截止归属、历史状态和统计版本的可复算规则。

### Modified Capabilities

## Impact

涉及 `TodoPeriod`、`ReportSnapshotBuilder`、`viz_stats.dart`、工作区编解码及设备时区适配。此处只扩展兼容负载，报告表迁移统一交给 M2。

建议由共享业务、数据负责，可独立启动。
