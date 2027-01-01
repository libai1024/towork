# ToWork 架构演进任务总览

**2027-01-01 已完成 126/130 项。** 18 个变更中有 14 个完成全部任务。余下 4 项需实体设备。详见[本版验收记录](../docs/design/VERSION-ACCEPTANCE.md)及[万条数据测量](../docs/design/WORKSPACE-SCALE.md)。本次只记录开发与验收进度，发布另行安排。

全量测试 2,354 项通过，静态分析无问题，OpenSpec 严格校验 18/18。Android、iOS 模拟器各通过 13 项集成测试，macOS 调试构建通过。

| 范围 | 任务进度 | 验收结果 |
| --- | --- | --- |
| 月度报告与固定事项 | [M1 · 9/9](changes/fix-report-period-metrics/tasks.md)、[M2 · 12/12](changes/version-period-reports/tasks.md)、[M3 · 10/10](changes/manage-monthly-routines/tasks.md)、[M4 · 6/6](changes/connect-monthly-review/tasks.md) | 按到期周期统计，草稿重算、定稿修订。固定事项支持暂停、跳过与补记。月初三个入口共用同一份报告 |
| 提醒、恢复与诊断 | [P1 · 5/6](changes/enable-ios-reminders/tasks.md)、[P2 · 9/10](changes/restore-workspace-backups/tasks.md)、[P3 · 5/5](changes/add-local-error-log/tasks.md) | 模拟器完成锁屏点按、撤权与补排、完整备份往返、恢复点和本机日志排除。iPhone 实际锁屏递送、系统备份范围待验 |
| 语音与文字快记 | [V1 · 8/9](changes/capture-todos-offline/tasks.md)、[V2 · 7/7](changes/improve-voice-task-preview/tasks.md)、[V3 · 4/5](changes/add-system-voice-shortcuts/tasks.md) | 双端 28 条标注文本全部匹配。20 条合成语音均可保存并重开，19 条解析匹配。iOS 模拟器快捷指令可见，点按唤起失败。实体录音与快捷操作待验 |
| 历史、搜索与记忆 | [D1 · 6/6](changes/project-todo-history/tasks.md)、[D2 · 6/6](changes/index-local-search/tasks.md)、[D3 · 6/6](changes/add-activity-timeline/tasks.md)、[D4 · 6/6](changes/review-memory-inbox/tasks.md)、[D5 · 6/6](changes/answer-sourced-recalls/tasks.md) | 万条负载、中文检索、活动时间线、记忆收件箱和可追溯问答已验收。失效来源不再显示摘录 |
| 工程维护 | [E1 · 5/5](changes/refresh-client-maintenance/tasks.md)、[E2 · 6/6](changes/isolate-domain-state/tasks.md) | Markdown 迁移、独立库拆分与依赖守卫通过，原六个领域文件的框架豁免清零 |
| 界面文案 | [C1 · 10/10](changes/simplify-interface-copy/tasks.md) | [三语审阅](../docs/design/INTERFACE-COPY-REVIEW.md)覆盖报告、提醒、恢复、语音和数据。写入前后、取消、撤销和不可恢复操作分别核对 |

本次依据《ToWork 架构评审与演进方案》（2026-12-28，13 页，评审提交 `4d40f87`）拆分，以 `b867277` 为初始代码基线，已复核至 `fb45fbd`，其中 `a4c0667` 已支持跨页面取消总结。**18 个变更，130 项任务，55 条需求，78 个验收场景。** 清单中的勾选框只跟踪实际交付。评审中的静态推断、界面示例和移植脚本结果需要用 Dart、SQLite 或真机验证。

编号仅用于本页导航。M、P、V、D、E、C 分别表示月度功能、并行保障、语音、数据、工程维护与界面文案。原方案优先级仍按 §1.4、§2.4 读取，旧双端计划 P0–P12 另有编号。前置列表示建议集成顺序，契约与测试样例可以先行。S、M、L 表示相对范围，细分项为本次估算，未排日历工期。

## 跨批次 · 界面文案审阅与精简

[C1 文案任务清单](changes/simplify-interface-copy/tasks.md)包含 **10 项**，来自本轮补充需求。首轮已对照 [8 组原文与拟稿](changes/simplify-interface-copy/design.md) 完成[逐屏审阅](../docs/design/INTERFACE-COPY-REVIEW.md)。新文案随对应功能进入验收，按 [提案](changes/simplify-interface-copy/proposal.md) 和 [7 个验收场景](changes/simplify-interface-copy/specs/interface-copy/spec.md) 核对。下面的任务已计入 C1，功能清单不重复计数。

| 何时处理 | C1 任务 | 需要看清的信息 |
| --- | --- | --- |
| 首轮已完成 | 1.1–1.3 | 逐屏看标题、按钮和反馈是否重复。记录原句、建议稿、删改理由和必须保留的信息 |
| [月报](changes/version-period-reports/tasks.md)与[固定事项](changes/manage-monthly-routines/tasks.md) | 2.1 | 报告能否刷新、当前版本、AI 总结发送范围、重复操作影响哪几期 |
| [提醒](changes/enable-ios-reminders/tasks.md)、[备份](changes/restore-workspace-backups/tasks.md)和[诊断](changes/add-local-error-log/tasks.md) | 2.2 | 通知是否实际送达，普通导出能否恢复，替换会覆盖哪些内容，日志含哪些信息 |
| [语音快记](changes/capture-todos-offline/tasks.md)与[精修](changes/improve-voice-task-preview/tasks.md) | 2.3 | 当前是录音、草稿、已记下还是已发送，能否撤销，是否涉及模型额度 |
| [检索](changes/index-local-search/tasks.md)、[记忆](changes/review-memory-inbox/tasks.md)和[回顾](changes/answer-sourced-recalls/tasks.md) | 2.4 | 区分无匹配与来源失效，说明确认、丢弃和清空的数量及后果 |
| 各批合入前 | 3.1–3.3 | 中文先审，涉及的英文、日文同步校对。用窄屏、大字号、读屏和前后截图核对，保留用户原文 |

## 第一批 · 月度总结与固定事项

按 §4.8 保留四个可独立评审的变更，共 37 项。M1 与 M2 合计处理 B1–B5。新统计先落在兼容的快照内容，只有 M2 负责 schema 14。

| 编号 | 任务清单 | 前置 | 量级 | 项数 | 完成标志 | 评审材料 |
| --- | --- | --- | --- | ---: | --- | --- |
| M1 | [统一周月统计口径与设备时区](changes/fix-report-period-metrics/tasks.md) | 无 | S | 9 | 11 月到期 10 项、完成 5 项，次月补做后仍为 50% | [提案](changes/fix-report-period-metrics/proposal.md) · [设计](changes/fix-report-period-metrics/design.md) · [规格](changes/fix-report-period-metrics/specs/report-period-metrics/spec.md) |
| M2 | [支持历史周期、定稿、修订和月报详情](changes/version-period-reports/tasks.md) | M1 | M | 12 | 本月重开更新，期后定稿，旧修订始终可读 | [提案](changes/version-period-reports/proposal.md) · [设计](changes/version-period-reports/design.md) · [规格](changes/version-period-reports/specs/period-report-archive/spec.md) |
| M3 | [在现有重复引擎上管理每月固定事项](changes/manage-monthly-routines/tasks.md) | M2 | M | 10 | 建系列、暂停、跳过、恢复，列表不堆积 | [提案](changes/manage-monthly-routines/proposal.md) · [设计](changes/manage-monthly-routines/design.md) · [规格](changes/manage-monthly-routines/specs/monthly-routines/spec.md) |
| M4 | [接通月初卡片、每月提醒与语音回顾](changes/connect-monthly-review/tasks.md) | M2、M3、P1 | M | 6 | 卡片、通知和对话打开同一份上月报告 | [提案](changes/connect-monthly-review/proposal.md) · [设计](changes/connect-monthly-review/design.md) · [规格](changes/connect-monthly-review/specs/monthly-review-entry/spec.md) |

## 第一批并行 · 提醒、数据恢复与诊断

共 21 项。三项都能独立开工。P1 与 M4 共用通知队列，P2 与 M2 在报告版本字段确定后交叉验证，P3 的诊断文件从备份排除。

| 编号 | 任务清单 | 前置 | 量级 | 项数 | 完成标志 | 评审材料 |
| --- | --- | --- | --- | ---: | --- | --- |
| P1 | [接通 iOS 本地提醒与滚动补排](changes/enable-ios-reminders/tasks.md) | 无 | M | 6 | iPhone 锁屏观察到提醒，70 条候选可滚动补排 | [提案](changes/enable-ios-reminders/proposal.md) · [设计](changes/enable-ios-reminders/design.md) · [规格](changes/enable-ios-reminders/specs/ios-reminders/spec.md) |
| P2 | [提供可校验、可回滚的整库备份恢复](changes/restore-workspace-backups/tasks.md) | 无 | M | 10 | 在隔离库完成备份往返，数量及校验值一致 | [提案](changes/restore-workspace-backups/proposal.md) · [设计](changes/restore-workspace-backups/design.md) · [规格](changes/restore-workspace-backups/specs/workspace-backup-restore/spec.md) |
| P3 | [记录并手动导出双入口本机错误](changes/add-local-error-log/tasks.md) | 无 | S | 5 | 两入口异常重启可查，手动导出不含业务原文 | [提案](changes/add-local-error-log/proposal.md) · [设计](changes/add-local-error-log/design.md) · [规格](changes/add-local-error-log/specs/local-error-log/spec.md) |

## 第二批 · 快速语音待办

共 21 项。V1 覆盖 §2.4 P0-1 和 P0-4，将 §3.3 的 L0 原话记录提前到首次快记提交。P0-2、P0-3 分别由 P1、P2 交付。V2、V3 在 V1 稳定后可并行。

| 编号 | 任务清单 | 前置 | 量级 | 项数 | 完成标志 | 评审材料 |
| --- | --- | --- | --- | ---: | --- | --- |
| V1 | [快记离线落库、保留原话与本机指标](changes/capture-todos-offline/tasks.md) | M3、P2 | L | 9 | 飞行模式、无 Key，20 条录音全部落库且可追溯 | [提案](changes/capture-todos-offline/proposal.md) · [设计](changes/capture-todos-offline/design.md) · [规格](changes/capture-todos-offline/specs/offline-todo-capture/spec.md) |
| V2 | [语音预览、改口、多任务与可选精修](changes/improve-voice-task-preview/tasks.md) | V1 | L | 7 | 明确样本零追问，改口不留重复项，精修不覆盖原话 | [提案](changes/improve-voice-task-preview/proposal.md) · [设计](changes/improve-voice-task-preview/design.md) · [规格](changes/improve-voice-task-preview/specs/voice-task-preview/spec.md) |
| V3 | [增加 iOS 系统快记与 Android 录音组件](changes/add-system-voice-shortcuts/tasks.md) | V1 | M | 5 | 可用设备上 iOS 锁屏两步内、Android 桌面一步开麦 | [提案](changes/add-system-voice-shortcuts/proposal.md) · [设计](changes/add-system-voice-shortcuts/design.md) · [规格](changes/add-system-voice-shortcuts/specs/voice-shortcuts/spec.md) |

## 第三批 · 长期数据与记忆

共 30 项。按 §3.7，R1 包含已提前安排的 P2 和 D1、D2，万条基线可先采集。R2 的 D3 与 D4 在快记原话和索引可用后并行。R3 的 D5 使用已核实来源，D3 的「那时今日」可随 R3 启用。L3 周月快照由 M2 提供。

| 编号 | 任务清单 | 前置 | 量级 | 项数 | 完成标志 | 评审材料 |
| --- | --- | --- | --- | ---: | --- | --- |
| D1 | [测量万条负载并拆分活跃与历史查询](changes/project-todo-history/tasks.md) | M2 | M | 6 | 万条历史下活跃读取不全量解码，历史结果与全量一致 | [提案](changes/project-todo-history/proposal.md) · [设计](changes/project-todo-history/design.md) · [规格](changes/project-todo-history/specs/todo-history-projection/spec.md) |
| D2 | [中文二元组全文检索与回退](changes/index-local-search/tasks.md) | D1 | M | 6 | 短词命中、单字回退，两端安装包完成实测 | [提案](changes/index-local-search/proposal.md) · [设计](changes/index-local-search/design.md) · [规格](changes/index-local-search/specs/local-text-search/spec.md) |
| D3 | [重建操作时间线并提供按期回顾](changes/add-activity-timeline/tasks.md) | D2、V1 | L | 6 | 回放幂等，来源可查，删除后无残留，月记可导出 | [提案](changes/add-activity-timeline/proposal.md) · [设计](changes/add-activity-timeline/design.md) · [规格](changes/add-activity-timeline/specs/activity-timeline/spec.md) |
| D4 | [记忆收件箱、实体关联与来源核验](changes/review-memory-inbox/tasks.md) | D2、V1 | M | 6 | 确认前不注入，清空后旧任务无法恢复内容 | [提案](changes/review-memory-inbox/proposal.md) · [设计](changes/review-memory-inbox/design.md) · [规格](changes/review-memory-inbox/specs/memory-review/spec.md) |
| D5 | [区分快记、记忆和带来源的回顾问答](changes/answer-sourced-recalls/tasks.md) | D3、D4、M4 | M | 6 | 问题集的事实答案都有有效来源，无记录时明确说明 | [提案](changes/answer-sourced-recalls/proposal.md) · [设计](changes/answer-sourced-recalls/design.md) · [规格](changes/answer-sourced-recalls/specs/sourced-recall/spec.md) |

## 工程维护 · 按模块合入

共 11 项。E1 归入 §1.5 的稳定性维护，原有行为保持不变，按 OpenSpec 使用 `skip_specs`。E2 从未与首批争用的模块开始，按触达范围迁移。

| 编号 | 任务清单 | 前置 | 量级 | 项数 | 完成标志 | 评审材料 |
| --- | --- | --- | --- | ---: | --- | --- |
| E1 | [更新产品现状并替换 Markdown 依赖](changes/refresh-client-maintenance/tasks.md) | 无 | S | 5 | 文档与实现一致，替换依赖后选择、复制和表格正常 | [提案](changes/refresh-client-maintenance/proposal.md) · [设计](changes/refresh-client-maintenance/design.md) |
| E2 | [收紧领域依赖与手写库拆分规则](changes/isolate-domain-state/tasks.md) | 无 | M | 6 | 移除六处框架依赖豁免，禁止新增手写分片 | [提案](changes/isolate-domain-state/proposal.md) · [设计](changes/isolate-domain-state/design.md) · [规格](changes/isolate-domain-state/specs/domain-boundaries/spec.md) |

## 原方案验收追踪

下表可从 §4.1 的现象或 §4.7 的验收动作直接定位到任务。任务编号以对应变更内的 `tasks.md` 为准。

| 来源 | 需要核对的结果 | 对应任务 |
| --- | --- | --- |
| B1、§4.7 第 1 项 | 本月 3 日完成 2 项，31 日重开显示 40 项，只有一份当前版 | [M2](changes/version-period-reports/tasks.md) 1.1、2.1 |
| B2 | 生产环境可选上周、上月及任意历史月份，跨年及空月正确 | [M2](changes/version-period-reports/tasks.md) 1.1、3.1 |
| B3、§4.2 | 跨月补做不改变上月 5/10，未设截止、取消、零分母分别验证 | [M1](changes/fix-report-period-metrics/tasks.md) 1.1、2.1–2.3 |
| §4.7 第 2 项 | 首次打开已结束周期后定稿，此后处理结转不改原数字 | [M2](changes/version-period-reports/tasks.md) 2.1、3.3 |
| B4、§4.7 第 3 项 | 31 个每日实例加 5 个每月实例，当期 36/36，未来项不计入 | [M1](changes/fix-report-period-metrics/tasks.md) 1.2、2.2 和 [M3](changes/manage-monthly-routines/tasks.md) 2.3–2.4 |
| §4.7 第 4 项 | 每月 31 日跨平年二月、闰年二月和四月依次取 28、29、30 日 | [M3](changes/manage-monthly-routines/tasks.md) 1.2–1.3 |
| B5、§4.7 第 5 项 | 雷克雅未克与上海各自的月末 23:30 均属于本地当月 | [M1](changes/fix-report-period-metrics/tasks.md) 3.1–3.3 |
| §4.7 第 6 项 | 暂停两个月后恢复，期间无列表项、提醒与计分 | [M3](changes/manage-monthly-routines/tasks.md) 2.1、2.4 |
| §4.7 第 7 项 | 主界面和快问同时生成同一份报告 | [M2](changes/version-period-reports/tasks.md) 2.2 和 [M4](changes/connect-monthly-review/tasks.md) 2.4 |
| §4.7 第 8 项 | 两连接从 13 升到 14，数量相同、旧 ID 与原始快照可读 | [M2](changes/version-period-reports/tasks.md) 1.3–1.4 |

## 跨变更约定

- **统计与历史**　采用 §4.2 建议的 v2 到期口径，普通事项按创建时间计新增，重复实例按到期周期归属。采用 §4.4 的周期结束后首次打开定稿。v1 不改写，缺失精确事件的重开与恢复历史注明限制。
- **兼容与恢复**　M2 将 13 升到 14。D1、D2、V1、D4、D3 依次升到 15–19。双连接迁移在写锁内重读版本，失败回滚。升级和回退范围见[架构说明](../docs/ARCHITECTURE.md)。P2 首版支持空库导入及替换前自动备份，不做合并。每个后续变更同步维护可恢复内容与派生重建清单。
- **复用现有实现**　保留小结请求取消与去重、Markdown/PNG 导出、90 天预生成、30 日内最近 60 条提醒、录音中断仅留草稿。评审里提到的 64 条用于设计超限测试，iOS 实际递送另取真机证据。
- **隐私与权限**　快记是用户主动提交，聊天语音仍走 Agent。精修和小结遵守外发同意与现有账户限制。删除源后同步处理原话、事件、索引及实体关系，避免恢复或旧请求重新引入。保持历史定稿的统计数字，失效来源不再可打开。
- **协作与验证**　同一 checkout 的 Flutter 命令串行。变更各自列出定向回归，合入前先运行 `bash tool/fetch_asr_models.sh`，再运行 `bash tool/check.sh`。共享变化核对 Android、iOS 和 macOS。设备测试用合成数据和独立库，分别记录脚本模型、模拟器与真机证据。

## 有触发条件的后续工作

以下暂不计入 130 项。确认触发条件后再建独立变更，可按表中结果判断是否继续投入。

| 来源与方向 | 启动条件 | 需要交付的证据 |
| --- | --- | --- |
| §1.4 iOS 后台维护 | 前台补排实测仍有缺口 | BGTask 小规模试验，记录成功、未获调度、超时和前台补偿。提醒准时性仍靠预排 |
| §1.5 Pigeon | 有新通道或双端签名漂移 | 选一条通道对比生成接口、旧宿主回退与双端契约测试 |
| §1.4 离线模型按需分发 | 目标渠道有包体压力 | 复用已有安装与下载能力，对比首录耗时、磁盘占用、完整性校验、断点恢复和离线体验 |
| §1.4 商店渠道 | 决定发布 Google Play 版本 | 独立渠道构建，验证商店包关闭自更新和热更，官网包行为不变 |
| §2.4 P2-2 Android AppFunctions | 确定目标系统及支持设备 | 给出能力调研和单项新建原型，验证明确授权、重复请求和回退 |
| §2.4 P2-3 手表与位置提醒 | 快记 P0、P1 达标且有对应设备 | 分别评估一次成功率、权限、设备负载与真实提醒可靠性 |
| §3.4、§3.7 可选向量 | D2 与 D5 固定样本确认关键词召回缺口 | 对照中文召回、模型许可与校验、体积和内存，验证模型版本切换、索引重建、源删除与缺包回退 |
| §3.6 可选口令加密 | 决定提供加密备份并明确口令恢复边界 | 版本化格式往返、错误口令、损坏包和旧包兼容测试，失败不更改活动库 |

按 §2.4 暂缓数据表新增能力、可视化扩张、多端同步与协作。保留单 Flutter 应用和已有分层。

## 使用与校验

每行的任务名称直接打开可勾选清单，提案说明范围，设计记录兼容与回退，规格给出可复核场景。规划阶段仅写入变更目录，当前正式规格保留为空。可在仓库根目录用以下命令查看和校验。

```sh
openspec list
openspec status --change fix-report-period-metrics
openspec validate --all --strict --no-interactive
```

拆分时已通过 OpenSpec 严格校验，并核对任务编号、依赖和文档链接。初始基线 `b867277` 在隔离副本中通过模型校验和 `bash tool/check.sh`。基线验证和本轮实施分开记录。最新结果见[本版验收记录](../docs/design/VERSION-ACCEPTANCE.md)，未完成的真机场景继续保留在各自任务清单。

仓库依据包括[架构](../docs/ARCHITECTURE.md)、[双端计划](../docs/DUAL-PLATFORM-DEVELOPMENT-PLAN.md)、[贡献指南](../CONTRIBUTING.md)及 [FC1–FC6 契约](../docs/free/contracts/README.md)。
