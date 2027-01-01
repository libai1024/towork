# ToWork iOS 逐页设计审议

2026-12-29 · 基线 `0a5f316` · 首次修订 `45a9732` · iPhone 16 模拟器，iOS 26.5

**优先保障用户能读清、能退出、能找回数据。** 本轮由 Codex 主审，Gemini Carbon High 分三组复核工作区、数据与报告、设置与分发。两方分别走读代码，主审再按 Apple 指南和应用实际行为核对，处理有明确复现路径的问题。下文记录产品取舍和验证范围，尚未经过 Apple 审核或整机无障碍认证。

[路由表](../../lib/shell/router.dart)中共有 20 个命名路由。18 个在 iOS 有可见内容，另外 2 个只核对重定向。按分类查看的待办单独取景，所以每种配色有 19 张页面截图。录音另取暖白底色、冬日暖绒和夏日浪花各一张。页面截图使用隔离的 SQLite 工作区、合成数据和虚构模型账户。录音输入使用可重放的文本与音量事件。

## 采用的设计依据

- 依据 [Apple 的 iOS 设计概览](https://developer.apple.com/design/human-interface-guidelines/designing-for-ios)和[工具栏指南](https://developer.apple.com/design/human-interface-guidelines/toolbars)，保留稳定的导航位置，区分返回上一级与关闭任务。短标题在工具数量不同时尽可能居中，辅助大字号把标题移到按钮下方。
- 按照[字体排印](https://developer.apple.com/design/human-interface-guidelines/typography)和[无障碍指南](https://developer.apple.com/design/human-interface-guidelines/accessibility)，iOS 使用系统字体，设置主行、对话与输入取 17 点，较密集的工作区正文取 16 点。常用按钮优先保留 44 × 44 点触控区。Apple 表中 iOS 默认尺寸为 44 × 44 点，最小值为 28 × 28 点。紧凑模型菜单保留常规字号下的 36 点行高，放大时容器和行高一起增长。
- 对照[面板](https://developer.apple.com/design/human-interface-guidelines/sheets)与[列表](https://developer.apple.com/design/human-interface-guidelines/lists-and-tables)，单层面板把关闭操作放在起始侧，确认放在末侧。下拉关闭经过草稿与写入检查。设置采用分组和物理单像素分隔线，超长值可移到下一行。
- 依照[动效](https://developer.apple.com/design/human-interface-guidelines/motion)与[反馈](https://developer.apple.com/design/human-interface-guidelines/feedback)指南，动效只辅助表达状态。长按语音时框体不缩放，波形、转写和动作提示共同表达录音状态。三套皮肤、手写 W、暖白底、单行输入和横排预览均是 ToWork 自己的设计选择。

使用[配色定义](../../lib/theme/app_colors.dart)按相对亮度验算，暖白底的主文字为 17.50∶1，三级文字为 5.57∶1。深色底分别为 15.80∶1 和 6.98∶1。导出选择框深色勾号换用 `onBrand`，标称对比度从白色勾号的 1.05∶1 提升到 13.65∶1。这些数值仅覆盖上面列出的不透明色对，纹理、半透明材质和高对比度开关另需实机复核。

## 工作区

| 路由 | 本次确认的问题与处理 | 复查重点 |
| --- | --- | --- |
| `home` · 首页、会话 | 深色转写后方透出问候，改用不透明底幕。侧栏和今日总览打开后接收键盘焦点，Esc 关闭后焦点回到原入口，避免重新弹出软键盘。两边遮罩分别播报收起目标。模型菜单在 iOS 大字号下利用横向空间。 | 三套皮肤明暗录音、滑动取消、两侧遮罩、键盘上方模型选择。真机核对 VoiceOver 打开面板后的首焦点。 |
| `todos` · 待办和分类视图 | 分组改为可换行的标题，补展开语义。详情下拉关闭走草稿保存路径。时间滚轮跟随 iOS 时制，月重复不再把日期读成星期日。 | 默认列表和分类两种入口分别取景。检查长名称、折叠、保存失败和「减弱动态效果」。 |
| `categories` · 分类管理 | 分类页和侧栏在排序时都可展开子级。手柄支持拖动、点按和回车，菜单可上移、下移、变更归属和提升为一级。读屏操作和 Option 加上下方向键按当前同级顺序移动。 | 复查首尾边界、跨组后焦点和拖动落点。含归档子项的分类也不能降为子级。 |
| `visualization` · 日程和图表 | 月周切换在窄屏、大字或长译文时独占一行。日历和热力图的待办明细改用固定标题和关闭键。 | 核对选日、周月切换、列表滚动及从明细退出。 |
| `memory` · 记忆库 | 清空原来只能持续长按。键盘和辅助功能激活时显示含数量的二次确认，普通轻点无效。减弱动态效果保留原确认时长。 | 取消不删记录。触摸长按与语义激活分别测试，单条删除仍可撤销。 |

## 数据与报告

| 路由 | 本次确认的问题与处理 | 复查重点 |
| --- | --- | --- |
| `data-tables` · 核心数据 | 归档后原列表找不到表。增加可搜索的「已归档」及恢复操作，日常数量排除归档，空列表提供新建。 | 归档后重新打开数据库再恢复，保持原表和记录。参考[撤销与恢复反馈](https://developer.apple.com/design/human-interface-guidelines/undo-and-redo)。 |
| `data-table-detail` · 表详情 | 筛选结果恢复长按历史、复制和删除，按 ID 找到当前记录。导入要求支持点外部和拖动收键盘。 | 新增必填列时可选日期、时刻、单选项和明确的是或否。超过 499 行直接提示上限。验证切换类型、选项改名、整列撤销和重新打开数据库。 |
| `data-row-detail` · 记录 | 日期快捷项会改变保存值却留下旧滚轮。现在更新选择器，必填日期隐藏清除。无来源图时隐藏入口，单图直开，多图可选。 | [选择器](https://developer.apple.com/design/human-interface-guidelines/pickers)的显示值与保存值应一致。检查筛选日期及编辑日期。 |
| `reports` · 报告 | 同一周期再生成会打开已保存的快照。用户启动总结后，列表和详情共享该份报告的生成状态。 | 打开或返回页面不会发起请求。生成过程中回到列表可见「生成中」，可点按重新进入详情。 |
| `report-detail` · 报告详情 | 保留外发说明和启动时选择的模型。生成按钮原位提供停止操作，等待授权时也可取消。缺少密钥时可打开模型设置。 | 拒绝授权、切换连接或主动停止时保留原快照。新请求成功后，旧响应或错误均不能改写结果。 |

## 设置和分发

| 路由 | 本次确认的问题与处理 | 复查重点 |
| --- | --- | --- |
| `settings` · 设置 | 组名与行首对齐，收紧分隔线，长说明、账户徽标可移到下方。深色导出勾号增强对比度。iOS 隐藏不可用的通知选项。 | 搜索和清除、底部最后一行、语音诊断拒绝授权后的系统设置入口。 |
| `model-accounts` · 模型与额度 | 刷新、更多操作单独分组并带账户名。删除账户用危险色及二次确认。 | 同名账号与长模型名需分得清，自动路由不得标错当前账号。 |
| `model-connection` · 编辑账户 | iOS 文本输入保持左对齐。地址和模型标识关闭智能标点，图标支持单选语义。 | 切换目标地址仍须防止复用旧凭据。保留自定义供应商名称和手动图标。 |
| `model-account-new` · 添加账户 | 小屏、大字或弹出键盘时允许突破半屏高度。目录检索按原文输入。 | 复核键盘出现时字段可滚动、保存和关闭可达。 |
| `local-profile` · 个人资料 | iOS 保存成功后自动收起当前编辑面板。写入失败时保留表单。 | 仅在本面板仍为当前页面时关闭，避免异步返回误关其他页。 |
| `appearance` · 外观 | iOS 恢复左缘返回。顺序为主题、字号、皮肤、语言。三张 390∶844 预览保持等比并支持点按或横滑。 | 常规 iPhone 首屏可见完整预览。大字号可滚动，皮肤选择和系统配色相互独立。 |
| `assistant-preferences` · 助手偏好 | 无草稿时可侧滑返回。有草稿时保留离开确认。顶部保存一并校验说明和未点加号的常用词。 | 重复词不可导致部分写入，写入中防止重复点击。 |
| `update` · 版本历史 | iOS 版本行打开随包历史，过滤补丁，启动和页面都跳过安装控制器。Android 仍沿用自己的更新路径。 | 查看历史无需联网。仅当版本及构建号都匹配时标为当前版本。 |
| `membership` · 会员 | iOS 继续隐藏付费方案选择，直达链接返回设置。共享账户行解决大字号长徽标挤压。 | 在模拟器断言重定向，未执行购买。 |
| `quick-assist` · 快捷唤醒 | Android 专有入口原可通过深链在 iOS 打开。现在重定向回设置，分组改为「输入方式」。 | 未把 Android 半屏快问算作 iOS 功能。 |

## 如何复查

1. 从[路由表](../../lib/app/routes.dart)核对新增页面和弹层。主审与 Gemini 分别标记入口、首屏层级、核心动作、退出路径和异常状态。明确区分规范建议、产品偏好、平台不适用和可复现缺陷。
2. 按[页面与浮层清单](UI-SURFACE-INVENTORY.md)复现优先问题，使用同一组数据比较修改前后。对可造成误操作、丢稿或内容不可达的情况优先补测试。保留真实的平台差异。
3. 先校验离线模型，再运行 `bash tool/check.sh`。同一 checkout 串行运行 Flutter。可用下面的三个场景在指定模拟器复查。取景输出保存在本机，避免提交私有数据和构建产物。

```sh
bash tool/fetch_asr_models.sh
bash tool/check.sh
TOWORK_SCREENSHOT_DIR="$PWD/build/ios-review/pages" flutter drive --no-pub \
  -d "$IOS_SIMULATOR_ID" --driver=test_driver/capture.dart \
  --target=integration_test/full_visual_audit_test.dart --dart-define=AUDIT_ROUTES_ONLY=true
TOWORK_SCREENSHOT_DIR="$PWD/build/ios-review/skins" flutter drive --no-pub \
  -d "$IOS_SIMULATOR_ID" --driver=test_driver/capture.dart \
  --target=integration_test/skin_switch_test.dart
TOWORK_SCREENSHOT_DIR="$PWD/build/ios-review/actions" flutter drive --no-pub \
  -d "$IOS_SIMULATOR_ID" --driver=test_driver/capture.dart \
  --target=integration_test/workspace_interactions_test.dart
```

[导航与字号](../../test/ios_interface_test.dart) · [语音按压](../../test/features/chat/voice_press_feedback_test.dart) · [模型选择](../../test/features/chat/chat_model_picker_test.dart) · [记忆清空](../../test/memory_smoke_test.dart) · [助手偏好](../../test/assistant_preferences_page_test.dart) · [归档恢复](../../test/app/business_ui_commands_test.dart) · [筛选后操作](../../test/features/data_tables/filtered_records_test.dart) · [日期编辑](../../test/features/data_tables/cell_input_test.dart)

[分类排序](../../test/category_reorder_accessibility_test.dart) · [侧栏焦点](../../test/mobile_sidebar_reveal_test.dart) · [必填字段与补值](../../test/features/data_tables/field_management_sheet_test.dart) · [跨页停止](../../test/features/reports/report_page_production_test.dart) · [模型授权和连接复核](../../test/app/report_generation_test.dart)

交互回归使用临时 SQLite 工作区、合成分类和两条记录。测试网关将回复延后至用户停止后，用于检查旧响应不会写回。测试没有调用在线模型，也不能据此推断已发出的请求是否会产生服务商费用。

真机验收仍需覆盖 VoiceOver 连续朗读与焦点返回、真实麦克风和蓝牙切换、触觉反馈、横屏及 iPad 分屏。模拟器的中文明暗截图和控件回归只代表已运行的场景。
