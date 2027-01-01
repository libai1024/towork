# Proposal

**P2 · 提供可校验、可回滚的整库备份恢复**　《ToWork 架构评审与演进方案》§1.4、§2.4 P0-3、§3.6 R1

## Why

当前按模块导出的可读 JSON 不含完整对话、附件或恢复协议。换机或卸载后缺少经过校验的本地恢复方式。

## What Changes

- 按 FC6 发布含清单、业务数据和附件的版本化备份，保留原有 JSON/CSV 导出。
- 增加校验、预览、确认、暂存、原子切换和失败恢复，支持空库导入与替换前自动备份。
- 提供定期导出提醒，核对系统备份范围，恢复后重新配置凭据并重建派生数据。

## Capabilities

### New Capabilities

- `workspace-backup-restore` 规定备份范围、校验、切换、恢复点和导入幂等性。

### Modified Capabilities

## Impact

涉及 `lib/app/backup_export.dart`、`WorkspaceDataExport`、数据库生命周期、附件、设置页和平台文件选择。首版排除跨库合并、云同步和自动恢复待执行动作。

建议由数据、设置负责，可独立启动。
