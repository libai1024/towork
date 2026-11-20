# 验证记录

每次提交的共享、Android、iOS 与 macOS 作业见 [GitHub Actions](https://github.com/libai1024/towork/actions)。本地复跑使用[测试规范](../standards/TESTING.md)中的命令。模拟器、真机与商店分发分别记录。

## 2026-11-20 对话写入确认

在 390 × 844 逻辑像素的 Android 36 模拟器使用隔离数据库和脚本模型，对照新建待办、批量修改采购金额、增改表结构、追加步骤、重复系列展开。新建「整理项目方案」的确认卡从 290 缩到 109 逻辑像素，批量修改两条记录从 280 缩到 212。六个组件测试覆盖有意义的字段、清空与删除、业务名称、重复系列展开，以及英文 1.6 倍字号下的窄屏按钮。[组件回归](../../test/features/chat/agent_approval_preview_test.dart)

安卓设备回归走正式对话入口，覆盖部分接受、重开会话后拒绝、跨批撤销、重复待办版本冲突后刷新、限定范围删除与撤销。两组用例均通过。[审批](../../integration_test/free_agent_approval_ui_test.dart)、[重复系列](../../integration_test/free_agent_recurrence_ui_test.dart)
