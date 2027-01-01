# Tasks

**P2 · 提供可校验、可回滚的整库备份恢复**　[设计](design.md) · [验收场景](specs/workspace-backup-restore/spec.md)

可独立启动。建议由数据、设置负责。对应方案 §1.4、§2.4 P0-3、§3.6 R1。

定向回归命令为 `flutter test --no-pub test/data/local/workspace_data_export_test.dart test/features/settings/data_export_test.dart test/app/file_export_test.dart test/app/engine_sync_test.dart`。

## 1. 可恢复的包

- [x] 1.1 在 FC6 固定 `manifest.json` 字段、每类记录与可选范围，提供含报告、附件、会话和记忆的合成样包，逐项核对条数和 SHA-256。
- [x] 1.2 保留现有 `WorkspaceDataExport`，另接一致性读取和附件版本固定。并发更新时包内附件与业务引用仍一致，凭据、日志、系统登记号和待执行动作均缺席。
- [x] 1.3 实现临时成包、回读校验、原子发布。注入缺附件、写满磁盘、用户取消，确认没有半成品显示为成功，原 JSON/CSV 测试仍通过。

## 2. 预检与恢复

- [x] 2.1 实现版本、大小、解压膨胀比、条数、路径、链接、校验值、外键及类型检查。用损坏附件、越界路径和未来版本夹具断言拒绝原因及原库未变。
- [x] 2.2 在设置页区分普通导出与完整备份，展示范围、未加密提示、目标身份、计数及替换后果。逐步验证确认前取消零写入，非空库没有合并选项。
- [x] 2.3 在隔离暂存目录恢复数据库和附件，模拟旧 schema 迁移和无效引用。只有重开并逐类对账通过的暂存版本才可提交。
- [x] 2.4 协调主窗口、快问和后台维护暂停写入、关闭连接，非空目标先自动保存并核验恢复点。测试有窗口拒绝退出或备份失败时停止切换。
- [x] 2.5 实现持久切换与导入 ID 去重，在每个提交断点终止进程并重启。验证旧库可恢复、新旧附件不混用、同包重试数量不变。

## 3. 换机与后续维护

- [x] 3.1 恢复后使模型凭据待配置、运行标为中断、重建提醒和可用索引。隔离库执行导出→清空→导入→重开，逐类核对内容摘要、数量和零自动外发。
- [ ] 3.2 提供可关闭的定期导出提示。核对 `backup_rules.xml`、`data_extraction_rules.xml` 和 iOS 设备实际备份范围，按实测更新隐私说明，记录提醒开关回归。

## 验收记录（2026-12-29）

- [合成往返](../../../test/data/backup/portable_backup_test.dart)覆盖两版报告、自定义报告、附件、对话、记忆、凭据与诊断排除、未完成操作中断、旧包迁移及并发写入。测试使用 `--dart-define=BACKUP_REVIEW_DIRECTORY=<绝对目录>` 时另存未加密的合成 ZIP，默认不留成品。
- [异常包](../../../test/data/backup/portable_backup_failure_test.dart)覆盖清单缺项、未来版本、路径与链接、膨胀限制、损坏文件和无效引用。缺少周期入口、修订缺失或旧版串期也会拒绝发布。[文件保存](../../../test/app/file_export_test.dart)覆盖取消、写入中断与清理私有副本。
- [工作区切换](../../../test/app/workspace_backup_runtime_test.dart)验证同条数改名后预览失效、只有设置仍需确认、空库导入、非空库恢复点、重复导入不覆盖后续改动、回退后保留本机日志。旧通知先注销，按新设备权限重新登记。两端[集成测试](../../../integration_test/report_backup_roundtrip_test.dart)在 iOS 26.5 和 Android 16 模拟器上使用本机 SQLite，选择文件和偏好存储使用替身。
- [独占与回滚](../../../test/data/backup/workspace_generations_test.dart)覆盖其他引擎占用和恢复点写入失败。运行 `dart run tool/probe_workspace_switch.dart` 在持锁、恢复点校验后、写指针后和事务提交后强制退出。前三次重开均为旧库和旧附件，最后一次为新库和新附件。
- **3.2 未完成。** [备份页](../../../test/features/settings/workspace_backup_test.dart)已核对本机 14 天提醒、关闭与取消。Android 两套排除规则已静态核对，见 [FC6](../../../docs/free/contracts/FC6-backup-edition.md)。iOS 仍需在隔离真机上备份并还原，逐项确认工作库、附件、恢复点、偏好、日志与凭据范围，再同步隐私说明。
