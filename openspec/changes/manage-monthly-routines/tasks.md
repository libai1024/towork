# Tasks

**M3 · 在现有重复引擎上管理每月固定事项**　[设计](design.md) · [验收场景](specs/monthly-routines/spec.md)

依赖 M2。建议由待办、日历负责。对应方案 §4.5–4.6。

定向回归命令为 `flutter test --no-pub test/domain/recurrence test/data/local/recurrence_commands_test.dart test/app/recurrence_window_test.dart test/agent/recurrence_agent_test.dart`。

## 1. 复用月度规则与实例身份

- [x] 1.1 给 `seriesDefaults` 增加可选 `routine`，记录分组、暂停区间、补记策略与提前天数。用旧系列、非法字段、无效区间和撤销回读验证兼容性，并同步 FC1 负载说明。
- [x] 1.2 扩展 `RecurrenceRule` 与 `RecurrenceSchedule` 的月度 BYDAY、BYSETPOS 子集，测试月末 28/29/30/31 日、第几个周几、最后工作日、调休与未知年份回退提示。
- [x] 1.3 让新建预览、Agent 确认和真实生成调用相同算法。对照前三次日期及跨时区实例 ID，重复补齐或两个窗口同时执行均无副本。

## 2. 管理系列而不重写历史

- [x] 2.1 用 `RecurrencePlans` 实现暂停区间、恢复、跳过本期和两种范围编辑。断言连续暂停两个月保留旧实例，恢复后首期只生成一次，跳过期不会补回。
- [x] 2.2 在 `RecurrenceWindow` 实现逐期补记与仅留最近一期。用同组账单和习惯模拟缺三期、前后台连续补齐，分别得到三项逾期和一项待办加两期跳过。
- [x] 2.3 在 `todo_utils.dart` 及列表投影接入提前显示，测试月度第 7/8 天、每日今明两天、普通项及逾期。核实日历仍能看 90 天窗口。
- [x] 2.4 让提醒、摘要和报告共同应用暂停与跳过规则，通知协调器监听系列变化。测试已登记提醒撤销、恢复重排、暂停不计分和定稿数值不变。

## 3. 打开与操作

- [x] 3.1 给 `create_todo_sheet.dart` 增加重复标签和三次日期预览，扩展语音确认卡。用「每个月 10 号提醒我交房租」核对两入口结果及取消零写入。
- [x] 3.2 接入固定事项路由与待办页入口，新建 `lib/features/routines/`，覆盖分组、下次日期、近六期、暂停、跳过与编辑。用组件测试核对旧系列自动出现、读屏和窄屏行为。
- [x] 3.3 在 `integration_test/free_recurrence_window_test.dart` 和系列旅程覆盖双窗口重开。记录旧宿主读取新字段与热更回退结论，无法兼容时注明需新宿主。

## 2027-01-01 验收记录

双端已复查跨窗口重开、跳过和暂停。旧宿主不能完整执行新规则，本版需新宿主。回退使用升级前兼容副本，见[工作区版本说明](../../../docs/ARCHITECTURE.md)。 [验收范围与测试依据](../../../docs/design/VERSION-ACCEPTANCE.md)
