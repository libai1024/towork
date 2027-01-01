# FC5 · 多视图、统计、报告与产物

版本 `0.1-draft`。统计和产物均以本地记录为证据；模型仅负责文字总结。

## 输入与统计

输入 `period_start, period_end_exclusive, timezone, category_scope, filters, generation_revision`。选择一级分类默认含子分类，保存解析后的范围与快照；无记录明确输出 0/无数据，不虚构完成率。

### 统计版本

| 指标 | v1 既有归档 | v2 新快照和趋势 |
| --- | --- | --- |
| 新建 | 全部按创建时间 | 普通事项按创建时间，系列实例按到期时间，无截止时回到创建时间 |
| 完成 | 周期内完成，快照仍为完成 | 同左，包括补做和无截止事项 |
| 取消 | 按最后更新时间近似 | 按进入取消状态的提交时间 |
| 完成率 | 完成数 ÷（完成数 + 快照中仍未完成且期末前创建的事项数） | 本期到期且期末前完成的事项数 ÷ 本期到期且期末前未取消的事项数 |
| 期末未完成 / 结转 | 以生成时状态判定 | 期末前已产生、未完成且未取消的事项计未完成，其中截止时间早于期末的计结转，含更早周期的逾期项 |

按设备 IANA 时区取当地周一或月首零时，起点含、下期起点不含。分别换算两端的 UTC 微秒，夏令时切换周不强制为 168 小时。归档沿用原时区、边界、版本、数值与说明。缺少版本视为 v1。分母为零显示「—」。仅当两期都有值且版本相同时，用未取整的百分比相减后四舍五入，单位为百分点。

v2 排除已删除、期末尚未创建的事项。重复实例按所属到期日计新建，远期预生成不增加未完成数。提前完成计入实际完成期，在到期周期仍算按期完成。无截止只参与新建、完成和未完成。期末零时完成或取消归下期，不能冲减上期结转。取消时间优先取 `cancelled_at`，旧负载只从连续的操作记录追溯。无法确认的取消不分配到具体日期，暂按已取消处理，单列缺失数并标记估算。不得以最后编辑时间代替。重开、改期、删除后不重放全部历史，重算只反映现有证据。

趋势展示近 4、8 或 12 个自然周，含截至当前时刻的本周。比较区间取首周之前紧邻的相同周数。分类分布的近 90 天从本地日期往前第 89 天零时起，统计到当前时刻。分类、热力图和报告使用相同的新增与完成日期。

### 自然周期与版本（schema 14）

- 周期键取报告时区的周一日期或年月。同一键只有一个当前 ID，时区变化不移动已有边界。升级前同月有多个 ID 时，按更新时间、ID 降序选中当前版，其余原链接仍可读。未标版本的归档按 v1 定稿读取，保留历史原文。
- `period_state` 取 `draft` 或 `finalized`。用户打开进行中的周期时重算，结束后首次打开定稿。定稿只读，主动「生成新版本」才保存旧版并增加 `revision`，起始为 1。修订按操作 ID 去重，比较原修订、内容摘要和更新时间，失败时旧版仍可读。
- `metrics_version` 表示统计口径。`metrics_hash` 来自周期、时区、分类范围和稳定序列化的指标及证据，不含生成时间。快照保留按周新增与完成、按月系列、分类及结转条目版本。补录事项按实际完成日计入对应周，各周完成数之和等于月合计。处理当前待办时另行核验版本，不能修改定稿。
- 小结状态 `status` 单独表示尚未生成、生成成功或请求失败。`summary_hash` 与 `summary_revision` 指向生成所用数据。任一不同则提示过期。手动请求、外发和落库均核对目标，不因刷新或导出自动调用模型。

### 验收明细

| 明细 | 手算结果 |
| --- | --- |
| 11 月到期 10 项，当月完成 5 项，12 月补做 5 项 | 11 月完成 5，到期完成率 5/10 = 50%，结转 5。12 月完成 5，无其他到期项时显示「—」 |
| 12 月到期且完成 31 个每日实例、5 个月度实例，另生成未来 90 个实例 | 12 月新建 36，完成 36，到期完成率 36/36 = 100%，结转 0 |
| 11 月到期 3 项，分别于 11 月 30 日取消、12 月 1 日零时取消、同一零时完成。另有 1 项无截止且 11 月完成 | 11 月取消 1，完成 1，到期完成率 0/2 = 0%，结转 2。12 月取消 1，完成 1 |

报告输入先固化 `snapshot_id, captured_at, record_versions, metrics, evidence[]`；AI 回答不得覆盖本地数字。ReportDocument 含版本、标题、周期、昵称快照、分类范围、指标、总结段落、来源引用和模板 ID/版本。

```json
{"schema_version":1,"report_id":"report1","snapshot_id":"s1","period":{"start":"2026-09-14","end_exclusive":"2026-09-21","timezone":"Asia/Shanghai"},"metrics":{"completed":7},"sections":[{"title":"本周进展","text":"完成了七项任务。","evidence_ids":["e1"]}],"template_id":"weekly-simple","template_version":1}
```

## 状态、重试与接口

`queued → snapshot_ready → summary_ready → render_pending → completed`，任一步可 failed/cancelled。产物失败只重试渲染；总结已成功落盘不再次调用模型。未知模型响应是否完成时，费用仍可能发生，不能承诺取消必定不计费。

`report.generate` 返回 `job_id,report_id,status`，会话展示任务进度和报告入口，不等待到任意超时后谎报完成。定时与手动使用相同任务核心；同周默认自动唯一，手动重新生成提升 revision，旧版在新版完成前仍可用。

成功：`{"report_id":"report1","status":"completed","artifacts":[{"type":"png","id":"image1"},{"type":"pdf","id":"pdf1"}]}`。

失败：`{"report_id":"report1","status":"render_pending","last_error":"font_unavailable","retry_step":"render"}`。没有图片不能显示保存成功。

## 输出与验收

首版保留周/月/自定义周期；AI 写总结 + 用户可选海报模板；正文、Markdown、PDF、PNG 保存/分享与重新生成。PNG/PDF 共用结构化文档与本地字体，长中文、换页、无数据、深浅主题分别验证。分享由用户点击系统分享面板触发。

后台补跑仍统计原周期，保存 planned_at/generated_at；没有准时生成能力时清楚显示待补跑。通知链接仅指向已存在的报告或任务状态。

### 月初回顾入口、周期路由与对话工具（M4）

- **月初卡片**　待办页在设备时区每月 1–7 日展示可忽略的上月回顾入口与本月固定事项数量。展示阶段仅读取已有归档或内存快照统计，不提前写库；忽略状态按工作区与 `target_month`（`YYYY-MM`）保存在本地偏好，仅当轮有效，次月 1–7 日恢复新周期提示，且不影响从报告页访问历史月份。
- **受控周期路由**　`AppRoutes.monthlyReview` 生成 `/reports?reviewMonth=<YYYY-MM>&jobId=<id>&epoch=<n>&timezone=<iana>&notice=<token>`。路由层与 `ProductionReportsView` 二次校验 `YYYY-MM`、可选 `(jobId, epoch)` 租约与非未来边界后，统一调用 `PeriodReports.open(ReportPeriodKind.monthly, ...)` 获取或首次定稿该自然月唯一当前报告（`monthly:<YYYY-MM>`），延迟到次月点击仍打开原定 `target_month`。
- **Agent 月报工具**　`report_monthly(month, timezone?)` 支持明确的 `YYYY-MM`、`previous_month` 与 `current_month`。已有定稿归档直接只读返回；新建或更新草稿归档经 `SqliteAgentToolExecutor` 遵守 Agent 开关、记录/图片作用域与 `AiWritePermission`（`askAll` 下先经卡片确认），与月初卡片和通知共用 `SqlitePeriodReports`。返回本地统计、`period_state`、`revision`、`summary_status` 与交互入口卡片（主对话路由跳转、快问经 `AppNavigationRequests` 交接主应用），不自动调用 AI 总结；异常可重试且不得谎报完成。

验收 fixture 固定时区、时间、分类树和实例版本；从明细重算每个统计值，校验归档报告不会因当前昵称/分类改名而默默重写。AI 总结出错可以重生成，但数字始终以 snapshot 为准。
