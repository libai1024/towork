# Tasks

**M4 · 接通月初卡片、每月提醒与语音回顾**　[设计](design.md) · [验收场景](specs/monthly-review-entry/spec.md)

依赖 M2、M3、P1。建议由应用、Agent、通知负责。对应方案 §4.3、§4.8 第 4 项。

定向回归命令为 `flutter test --no-pub test/app/notification_coordinator_test.dart test/agent/agent_prompt_test.dart test/features/reports/report_page_production_test.dart`。

## 1. 页面与跨端契约

- [x] 1.1 给 FC3、FC5 和路由契约增加带任务 ID、代次、目标年月的回顾请求。通过旧待办负载、新回顾、错代次、非法年月四类解析测试。
- [x] 1.2 在待办页接入上月回顾和本月固定事项数量。注入 1、7、8 日及跨年时钟，验证仅当月 1–7 日可见，忽略后当月不再出现，次月恢复。

## 2. 通知与工具

- [x] 2.1 把每月 1 日通知加入同一 `reminderPlans` 和共享配额。用模拟通知服务证明开启、关闭、跨月补排均无重复，预排阶段零报告生成、零小结调用。
- [x] 2.2 通过 `AppNavigationRequests` 消费有效任务，点击后调用 M2。测跨月延迟点击、冷启动重复回调、拒权后手动进入均指向原目标。
- [x] 2.3 在 `lib/agent/` 登记月度报告工具，更新提示词版本与工具规范。脚本模型验证「总结一下上个月」返回有效进度和链接，失败可重试，未直接调用 AI 小结。
- [x] 2.4 在 Android 主界面与快问同时触发，再从 iPhone 已登记通知进入。核对同工作区仅一份当前报告，保留平台点击、月份和额外模型请求数证据。

## 2027-01-01 验收记录

Android 与 iOS 模拟器验证 2026 年 12 月回顾。主界面与快问并发打开后，重复注入系统登记负载只打开一次。两端各保留一份当前报告，额外总结调用为零。锁屏送达另见 P1。 [验收范围与测试依据](../../../docs/design/VERSION-ACCEPTANCE.md)
