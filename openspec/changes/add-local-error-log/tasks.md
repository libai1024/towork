# Tasks

**P3 · 记录并手动导出双入口本机错误**　[设计](design.md) · [验收场景](specs/local-error-log/spec.md)

可独立启动。建议由应用、设置负责。对应方案 §1.4–1.5。

定向回归命令为 `flutter test --no-pub test/app/file_export_test.dart test/quick_assist_panel_test.dart`。

## 1. 本地记录器

- [x] 1.1 在数据层定义按入口轮转的私有日志格式及容量，单测并发追加、单条超限、损坏尾行和淘汰最旧记录，验证文件总量受限。
- [x] 1.2 对堆栈和异常元数据实行白名单，写入含模拟 Key、请求体、本机路径和语音文本的异常，断言文件与导出均不含原值。

## 2. 接入与可恢复性

- [x] 2.1 在 `lib/main.dart` 的 `main` 与 `assistMain` 首个业务等待前接入钩子。分别注入框架异常、异步异常及启动失败，重启后每次异常只有一条记录且原呈现保留。
- [x] 2.2 处理记录器目录只读、磁盘满和钩子自身异常，用故障测试验证无递归写入、无启动阻塞、无网络请求。
- [x] 2.3 在设置页接入查看、清空和用户主动导出，说明诊断范围。实测导出取消无成品，重开后清空仍生效，FC6 备份不包含日志。

**2.3 进度（2026-12-29）**　[设置回归](../../../test/features/settings/local_error_log_sheet_test.dart)和[文件存储测试](../../../test/data/diagnostics/local_error_log_store_test.dart)已核对查看、用户主动导出、取消、清空后重开及普通工作区 JSON 的排除项。另测 92 条记录按需加载，只有损坏尾行时可清空但不能导出空文件。[FC6](../../../docs/free/contracts/FC6-backup-edition.md)已写明独立日志目录。[完整备份](../../../test/data/backup/portable_backup_test.dart)和[替换前恢复点](../../../test/app/workspace_backup_runtime_test.dart)均已核对不含诊断日志和轮转文件，恢复和回退后本机日志保留。
