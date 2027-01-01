# Design

## Context

`TodayWidgetProvider`、`TodayWidgetEntryBridge` 和 iOS 的 `WidgetOpenTodayEntry` 面向今日列表。Android 另有快问 Activity、磁贴和 `AssistHub`。 变更范围见[提案](proposal.md)。

## Goals / Non-Goals

- **目标**　跨端共用一个可消费的快记意图，沿用 V1 的写入与取消。
- **范围外**　不改「今日」主操作，不把后台回调直接当成麦克风会话。

## Decisions

### 1. 先定义入口协议

为明确的语音快记建立来源、请求 ID 与消费结果，应用层去重，平台负责唤醒及前台就绪。冷启、热启、宿主重建都等到可交互且授权才开麦，取消立即清除待处理意图。复用普通路由无法表达一次性录音。

### 2. 按平台接入

iOS 使用 App Intents 与快捷指令暴露动作，按可用性接入操作按钮和控制中心，必要时解锁并打开应用。Android 独立组件动作进入现有快问语音流程。缺能力可退到手动快记。

## Risks / Trade-offs

- [旧宿主与锁屏] → 按系统版本和硬件分开记录支持、拒绝和解锁动作数，未授权时绝不启动录音。

## Migration Plan

先交付 Dart 契约和两端替身，再接各宿主与本地化。停用新增入口仍保留现有今日组件、磁贴和已写入记录。
