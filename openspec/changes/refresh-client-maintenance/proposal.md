# Proposal

**E1 · 更新产品现状并替换 Markdown 依赖**　《ToWork 架构评审与演进方案》§1.4–1.5 稳定性维护

## Why

`PRODUCT.md` 仍把客户端描述为内存演示，容易误导后续协作。两个共享控件还依赖方案建议替换的 Markdown 包。

## What Changes

- 据当前架构和实测记录更新产品文档，标清平台差异和未实现项。
- 将 `flutter_markdown` 切换为 `flutter_markdown_plus`，以选择、链接、代码块和表格的现有行为作回归边界。

## Capabilities

### New Capabilities

本变更仅整理文档和替换等价依赖，保留已有行为，按 OpenSpec 跳过规格增量。

### Modified Capabilities

## Impact

涉及 `PRODUCT.md`、`pubspec.yaml`、锁文件和 `lib/core/widgets/ai_{markdown,code_block}.dart`，文档和依赖分开提交。

建议由客户端维护负责，可独立启动。
