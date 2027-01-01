# Proposal

**M2 · 支持历史周期、定稿、修订和月报详情**　《ToWork 架构评审与演进方案》§4.1 B1–B2、§4.3–4.4

## Why

生成服务命中周期 ID 后直接返回，月初数字会固定到月底。生产菜单只能选本周和本月，用户无法补看过去的月份。

## What Changes

- 支持本周、上周、本月、上月和指定历史月份，进行中每次打开重算，结束后首次打开定稿。
- 增加 schema 14、修订历史与并发检查，保留 schema 13 旧 ID 和指标。
- 详情依次呈现完成、到期完成率、结转、固定事项、趋势和分类、结转操作、小结与导出。
- 让手动小结绑定指标版本，沿用现有取消与授权流程，补全 PDF。

## Capabilities

### New Capabilities

- `period-report-archive` 规定报告归档、版本切换、手动小结与同版输出。

### Modified Capabilities

## Impact

涉及 `lib/app/report_generation.dart`、`SqliteReportStore`、Drift、报告生产页面和导出。M3 提供暂停与跳过后接入固定事项修正，M4 负责跨入口唤起。

建议由报告、数据负责。前置条件为M1（`fix-report-period-metrics`）。
