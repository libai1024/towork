# FC6 · 备份、恢复与版本边界

版本 `0.2`。免费版无登录和默认自动云同步；商业版依赖独立远程实现。可移植成包、校验与隔离暂存实现见 [`lib/data/backup/portable_backup.dart`](../../../lib/data/backup/portable_backup.dart)，合成往返与故障注入见 [`test/data/backup/portable_backup_test.dart`](../../../test/data/backup/portable_backup_test.dart) 与 [`test/data/backup/portable_backup_failure_test.dart`](../../../test/data/backup/portable_backup_failure_test.dart)。

## 备份输入输出

输入选择范围（`conversations`、`memories`、`captures`）与目标目录；输出版本化可移植 `.zip` 包，内含 `manifest.json`、逻辑白名单表 JSON（`tables/<table>.json`，Deflate 压缩）及私有图片附件（`attachments/<id>.original.{png|jpg}` 与 `attachments/<id>.model.png`，Store 原样存储）。制作期间先持 [`AttachmentStore.withExportLock`](../../../lib/data/local/attachment_store.dart) 固定附件目录，再以单次 SQLite 读事务获取一致业务快照（事务内不做文件 I/O），随后在锁内逐张核验被引用的 `ready` 附件大小与 SHA-256 并写入临时 ZIP，不直接拷贝尚未 checkpoint 的活跃 WAL 主文件。

备份永不包含 API Key、凭据引用秘密（`provider_configurations`、`provider_accounts`、`credential_cleanup` 及 `app_preference_rows` 的 `singleton_id` 2/3/4）、原始调试日志（`local_error_logs/`）、本地调度租约与设备通知注册号（`local_job_rows`、`notification_attempts`）和可自动恢复执行的 pending Agent 动作。对话与长期记忆属于用户可选业务数据；普通 `.zip` 明确标记 `"encrypted": false`，不得误称已加密。既有 `WorkspaceDataExport` 的可读 JSON/CSV 导出独立保留。

主应用和快问的本机错误日志位于独立的 `local_error_logs/` 目录。普通 JSON 导出、工作区备份与恢复点均须排除此目录及其轮转文件。设置中的「导出日志」只生成脱敏诊断文件，不能作为恢复输入。恢复工作区不得导入或覆盖本机日志，包内出现 `local_error_logs/` 路径直接按 `invalid_path` 拒绝。

### `manifest.json` 固定字段（`format_version = 1`）

| 字段 | 类型与约束 | 说明 |
| --- | --- | --- |
| `app` / `format` | `"ToWork"` / `"towork_portable_backup"` | 固定应用与包格式标识 |
| `format_version` | `int`（当前 `1`） | 包容器版本；非 `1` 返回 `unsupported_version` |
| `backup_id` | `String`（`^[A-Za-z0-9_-]{1,128}$`） | 稳定备份包唯一标识，用于恢复去重与审计 |
| `schema_version` | `int`（支持 `13` 至 `20`） | 源库逻辑 schema；低于 `13` 或高于 `20` 返回 `unsupported_version` |
| `app_version` | `String`（1–64 可见字符） | 生成备份时的客户端版本 |
| `created_at` | RFC3339 UTC 字符串 | 一致性快照生成时间 |
| `local_user_id` | `String`（与 `local_profiles` 一致） | 工作区本地身份 ID |
| `encrypted` | `bool`（v1 固定 `false`） | 明示未加密；`true` 返回 `unsupported_version` |
| `credentials_included` | `bool`（固定 `false`） | 明示不含凭据；`true` 返回 `invalid_format` |
| `scope` | `conversations`、`memories` 和自 schema 17 起的 `captures` 布尔值 | 用户导出时勾选的可选业务范围 |
| `counts` | `Map<String, int>`（键为 SQLite 逻辑表名） | 白名单逐表记录数；未选范围对应表固定为 `0` |
| `files` | `Map<String, {"size": int, "sha256": hex64}>` | 除 `manifest.json` 外每个归档条目的精确字节数与 SHA-256 |

### 逻辑表白名单与选区防旁路规则

- **记忆审核**（schema 18 起）随记忆选区带上 `memory_reviews` 和 `memory_entities`。仅导出未删除记忆的关联，每条记忆必须有审核状态。恢复保留待确认、未知发生时间和过期时间，未选快记时移除原话引用。旧版有效记忆回填为已确认。
- **快记原话**（schema 17 起）独立勾选，默认关闭。仅转移已提交的 `capture_log` 与 `capture_todo_links`，校验来源操作、待办和删除状态。清除或撤销后原文为空。音频、暂存命令、未提交草稿和本机指标不入包。待处理草稿会阻止替换。恢复点保留已保存的原话。
- **核心必选表（schema 14 起共 13 张；schema 13 无 `report_periods`、`report_revisions` 共 11 张）**：`local_profiles`（仅 `singleton_id = 1`）、`app_preference_rows`（仅 `singleton_id = 1` 便携业务偏好）、`work_categories`、`work_todo_series`、`work_todos`、`work_table_types`、`work_data_tables`、`work_data_rows`、`workspace_operations`（按 `rowid` 保序以维持撤销与表格变更历史因果链）、`local_reports`、`report_periods`、`report_revisions`、`local_attachments`（仅 `state = 'ready'`）。
- **会话可选表（`scope.conversations = true` 时导出）**：`chat_conversations`（排除已软删除会话）、`chat_turns`、`agent_run_rows`、`agent_run_events`。导出时所有非终态运行（`queued`、`generating`、`ready`、`awaitingConfirmation`）统一转为 `interrupted`，所有待执行或残留 `proposal` 清空并补齐 `not_executed` 工具结果配对，包内与暂存库均无任何可重放提案。
- **记忆可选表（`scope.memories = true` 时导出）**：`local_memories`（排除已删除与已被替换的记录）、`local_memory_state`。schema 20 增加记忆主题、范围、别名、常驻、召回统计与候选更正所依据的版本。
- **关闭选区后的防旁路保证**：
  - `conversations = false` 时，4 张会话/Agent 表不写入归档且计数为 `0`；纯聊天图片（`table_id == ''`）与已绑定会话轮次的图片附件一并排除，仅保留未进入会话的业务表附件；若同时勾选 `memories = true`，记忆行的 `source_message_id` 与 `source_session_id` 清空为 `null`，避免悬挂外键或反向泄露。
  - `memories = false` 时，`local_memories` 与 `local_memory_state` 不写入归档且计数为 `0`。

成功示例：

```json
{
  "app": "ToWork",
  "format": "towork_portable_backup",
  "format_version": 1,
  "backup_id": "backup_01",
  "schema_version": 14,
  "app_version": "1.3.2+28",
  "created_at": "2026-12-29T03:30:00.000000Z",
  "local_user_id": "local_user_01",
  "encrypted": false,
  "credentials_included": false,
  "scope": {"conversations": true, "memories": true},
  "counts": {"work_todos": 12, "local_reports": 1, "local_attachments": 1, "local_memories": 3},
  "files": {
    "tables/work_todos.json": {"size": 4096, "sha256": "..."},
    "attachments/image_01.original.png": {"size": 18432, "sha256": "..."},
    "attachments/image_01.model.png": {"size": 9216, "sha256": "..."}
  }
}
```

成包采用同目录独占 `.part` 临时文件写入并 `flushSync`，经 `PortableBackup.inspect` 完整回读核验后原子重命名为最终 `.zip`；缺附件、校验不符、磁盘写失败或中途取消均清理 `.part`，绝不留下看似完整的半成品包。

## 恢复预检、隔离暂存与失败码

`selected → validating → preview → user_confirmed → staging → committing → completed / failed`。导入包视为非可信输入，绝不执行外部 SQL：

- **归档安全限额**：单包最大 512 MiB、最多 4,096 个条目、总解压上限 512 MiB、单条目上限（`manifest.json` 4 MiB、表文件 128 MiB、原图 10 MiB、模型副本 4 MiB）以及单条目/整包 100 倍膨胀比保护（含解压流实时字节守卫）。
- **路径与链接拒绝**：拒绝符号链接源文件/目标目录、ZIP 内符号链接或特殊设备节点、路径穿越（`..`、`.`）、绝对路径、反斜杠、驱动器前缀、重复中央目录条目及白名单命名空间外的任何路径。
- **结构、外键与领域核验**：逐表核对白名单列集合、主键唯一性、领域字段格式（状态枚举、十进制金额字符串、严格日历日期、IANA 时区、报告摘要哈希、图片 PNG/JPEG 文件头、`proposal == null`）以及跨表外键与附件双向引用。
- **旧版 schema 兼容（13 → 14）**：`schema_version = 13` 的备份按 11 列白名单写入新建的当前版本暂存库 `local_reports`，再调用 [`rebuildReportPeriods`](../../../lib/data/local/report_archive_migration.dart) 补齐 `metrics_hash`、`metrics_version`、`summary_hash`、`summary_revision` 并重建 `report_periods` 周期唯一索引。
- **隔离暂存与重开对账（`PortableBackup.stage`）**：仅接受空的 `emptyDestination`，写入 `towork-free.sqlite` 与 `attachments/`，执行 WAL `TRUNCATE` checkpoint 并关闭连接后，重新打开独立 `AppDatabase` 核验 `PRAGMA integrity_check`、`user_version == 20`、全部白名单表计数、全部排除表为 `0`、模型凭据为空、无未中断或带提案的 Agent 运行以及磁盘附件逐文件长度与 SHA-256。任一步失败立即清理暂存目录，不改动当前活动工作区。

### `BackupFormatException.code` 稳定错误码

| 错误码 | 触发条件 |
| --- | --- |
| `unsupported_version` | `format_version != 1`、`schema_version` 超出 `13–20`、包标记 `encrypted: true` 或 ZIP 条目加密 |
| `size_limit` | 归档大小、条目数、单文件字节数、总解压字节数或解压膨胀比超限 |
| `invalid_path` | 路径穿越/绝对路径/反斜杠、非允许命名空间（含 `local_error_logs/`、`.lock`、`.tmp`）、符号链接或非空暂存目标目录 |
| `checksum` | ZIP CRC32、`manifest.files` 的长度/SHA-256、`local_attachments` 记录哈希或暂存重开对账不一致 |
| `missing_attachment` | 导出时磁盘缺少已就绪附件，或归档内缺少 `local_attachments` 声明的原图/模型副本 |
| `invalid_reference` | 分类父级、待办分类/系列、表格类型/所属表、操作撤销链、会话轮次/回执/图片、记忆来源、报告周期/修订外键缺失或孤立附件文件 |
| `invalid_format` | 非法 ZIP/JSON、未知表或列、计数不符、关闭会话/记忆后夹带数据、含未清除 `proposal` 或运行中状态、领域字段或图片魔数非法 |
| `backup_write_failed` | 目标文件冲突或底层文件系统写入/重命名失败 |

## 切换、恢复点与换机边界

[恢复服务](../../../lib/app/workspace_backup_runtime.dart)先复制所选文件到应用临时目录，预览绑定文件摘要、目标身份和业务数据摘要。取消或结束预览时删除私有副本，异常退出时下次冷启动清理。确认后在独立目录导入并重开对账。即使记录数相同，预览后有改名等变更也需重新预览。普通 JSON、CSV 和诊断导出不能用于恢复。

[切换协调](../../../lib/data/backup/workspace_generations.dart)在当前工作区卸载后申请选择库的独占事务。快问或后台仍持有读事务时停止切换。独占期间再次校验目标。仅修改过偏好、身份或记忆开关的工作区也视为非空。非空时先创建包含对话和记忆的本机恢复点，校验成功才提交活动目录。只允许空库导入或整体替换。当前工作区再次导入相同 ID 和文件摘要时保留后续修改，同 ID 不同摘要拒绝。只展示最近一次恢复点，旧目录保留在本机，连续替换会额外占用空间。

导入后的模型密钥需重新配置。提案从运行中移除，历史事件不携带提案编号和摘要。未结束的运行转为 `interrupted`，不会自动请求模型。重新挂载后刷新重复事项与提醒。待注销的通知编号仅由目标设备旧库提供，重排按本机权限执行。schema 14 的周期映射必须覆盖每个自然周或月，修订从第 1 版连续保存，历史版必须与当前版属于同一周期。历史投影（15）和检索引用（16）由导入触发器重建。时间线（19）从有效操作记录重建。检索索引不入包，恢复时按设备能力分批重建，未完成前回退到本地关键词。

### 本机提醒与系统备份

设置页在尚未备份或距成功保存满 14 天时提示，可关闭。取消或失败不更新时间。此开关不自动上传，也不修改系统设置。完整 ZIP 和本机恢复点均未加密。

Android [清单](../../../android/app/src/main/AndroidManifest.xml)关闭 `allowBackup`。[旧版规则](../../../android/app/src/main/res/xml/backup_rules.xml)和[云备份与设备迁移规则](../../../android/app/src/main/res/xml/data_extraction_rules.xml)均排除根目录、文件、数据库、偏好与外部目录。这里只核对了配置。iOS 模拟器无法证明实际设备备份包含哪些目录。换机请先另存完整备份，待真机备份和还原后再更新范围说明。

## Edition 与商业迁移

在应用装配层选择 Local/Remote 仓库与 Agent Gateway，页面复用。商业权限必须服务器核验，客户端 `isPro` 不是权益凭证。免费昵称为本地展示名；升级才进入明确账户映射与同步流程。

迁移输入是用户确认的数据包及目标账户；先预览范围，再上传/核验/对账，最后切换数据源；保留本地备份。稳定 source/import ID 防重复，不自动把不同账户数据合并。Key 不上传，待执行指令不迁移执行。降级通过导出/恢复，不承诺因此删除云端数据。

验收：损坏附件、路径穿越、未来版本、解压炸弹、写满磁盘、关闭选区防泄露、旧 schema 13 升级、重复导入、切换中断均不能破坏原数据；离线手动功能不依赖订阅服务。
