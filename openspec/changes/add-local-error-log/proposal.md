# Proposal

**P3 · 记录并手动导出双入口本机错误**　《ToWork 架构评审与演进方案》§1.4–1.5

## Why

主应用和 Android 快问分属不同 Flutter 引擎，目前都没有统一记录未处理错误的入口。偶发异常在重启后难以定位。

## What Changes

- 两个入口尽早记录框架异常和未处理的异步错误，保留框架原有呈现。
- 本机按容量轮转，导出前脱敏，用户可查看、清空和主动导出。
- 覆盖并发写、重启、磁盘异常和导出取消。

## Capabilities

### New Capabilities

- `local-error-log` 规定本机异常留存、隐私限制和手动导出。

### Modified Capabilities

## Impact

涉及 `lib/main.dart`、本机文件适配与设置页。独立于工作区和 FC6 备份，无远端上报，不承诺记录进程被强杀或原生崩溃。

建议由应用、设置负责，可独立启动。
