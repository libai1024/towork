# 语音与仓库基础整理验证

基线：`319a1173cb90235ace92f529eb2000410bd97d5e`，ToWork 1.2.1+19。日期 2026-12-02 UTC。独立 Mac checkout，无签名、无真实模型或生产数据库。两份原工作区保留不动，本轮没有推送、合并或发布。

| 检查 | 结果 |
| --- | --- |
| `bash tool/fetch_asr_models.sh` + `flutter pub get --offline --enforce-lockfile` | PASS；现有公开 SenseVoice 和 Silero VAD 文件 SHA-256 符合清单，本地缓存解析锁文件 |
| 基线 `flutter test --no-pub test/app_localization_test.dart test/features/chat/chat_input_bar_voice_test.dart` | 25 PASS |
| 修复前新增 `voice control and floating feedback inherit the route scope` | FAIL（预期），日语控件找不到日语读屏标签 |
| `flutter test --no-pub --reporter expanded test/features/chat/chat_input_bar_voice_test.dart test/app_localization_test.dart test/quick_assist_panel_test.dart test/architecture` | 51 PASS；包括同一交互路径的局部语言/主题、按住与取消、快问遮罩范围。快问有两个非致命的拖柄测试点击位置警告 |
| `flutter analyze --no-pub --fatal-infos lib/features/chat/widgets/chat_voice_control.dart lib/features/chat/widgets/chat_voice_feedback.dart lib/features/chat/widgets/chat_voice_overlay.dart test/features/chat/chat_input_bar_voice_test.dart test/architecture` | PASS，无报告问题 |
| `python3 tool/check_upgrade_docs.py` 与 `git diff --check` | PASS；新导航和接口已纳入链接检查 |

未跑全量质量门和真机。本轮未声称真人麦克风、系统权限、后台、不同尺寸手机、手表、发行渠道或独立语音语言已经验收。[页面与浮层清单](../design/UI-SURFACE-INVENTORY.md)列出后续验收。需要回退时，不合并该分支，或回退相应提交；无需变更 SQLite/schema。

## Android 今日待办启动器入口

原始候选补丁 SHA-256：`e994d503ce48ba33624175f08971a2a54d1d0be89b3472f83327453640bcc531`；隔离分支复核后调整色板、补充温启动路由测试，并将待办入口事件从大页面拆到独立职责文件。

- 8 个原生 XML 解析通过。隔离构建用 Gradle 9.3.1 离线执行 `:app:processDebugResources :app:compileDebugKotlin`，265 个任务、构建成功。改动的 8 个 Dart 文件使用 `flutter analyze --no-pub --fatal-infos` 检查，无问题。
- `flutter test --no-pub --reporter expanded test/data/platform/android_today_widget_entry_test.dart test/routing_test.dart test/architecture`：21 PASS。工作区生产资料、真实启动器点击、安装和签名发行均未在本批测试。
- P0 只是打开 App 的今日筛选，不显示实际任务、没有写入口，未实现 iOS/macOS WidgetKit、watchOS 或 Wear OS。

## 冬日软绒（只改原有外沿）

隔离分支保留两种亮度、原有色板、布局、圆角、填充、阴影、文字、按压和录音语义。可从「外观 → 皮肤」开关；高对比和辅助导航不绘制。没有重新着色或修改工作区数据库。

- `flutter test --no-pub --reporter expanded test/appearance_skin_test.dart test/core/widgets/plush_edge_raster_test.dart test/app_localization_test.dart test/features/chat/chat_input_bar_voice_test.dart test/quick_assist_panel_test.dart test/architecture`：55 PASS；快问拖柄的两条非致命命中警告单列不当失败。
- `flutter analyze --no-pub --fatal-infos`：波及的 15 个文件/目录无问题。`python3 tool/check_upgrade_docs.py`：17 份文档引用有效。
- 实际 `AppButton` 合成场景对照：输出图 1860×258，每半 930×258；1,329/239,940（0.55%）像素不同，全部局限于原轮廓约 4 个逻辑像素邻域。按钮位置、尺寸、文字和有效点击区域一致；另验证切皮肤和开高对比保持编辑状态与语义。此为 Flutter 测试渲染，不是整机或各页视觉验收。`screenshots/foundation/winter-plush-comparison.png` 保存在本地，不进 Git。
- [其余边缘设计](../design/EDGE-SKINS.md)仅草案，未开启；手表/Wear OS、桌面组件实际任务快照、真人语音和整机回归仍需后续验收。

## iOS WidgetKit / 共用今日入口

- 输入补丁 SHA-256 `e847dd875d536266f819d6ee433dd94ba50ee0772fe96d91576ef15ddfc964ea` 校验通过。6 个 Xcode 工程、plists 与三语文案文件 `plutil -lint` 通过。
- `flutter analyze --no-pub --fatal-infos` 对入口 Dart 修改的 4 个目标无问题。`flutter test --no-pub --reporter expanded test/data/platform/today_widget_entry_test.dart test/routing_test.dart test/architecture`：25 PASS，包含双通道冷/热、旧宿主和非布尔值的替身测试，及已开页面转今日筛选。
- `flutter build ios --simulator --debug --no-codesign --no-pub`：PASS，Xcode 用时 128.6 秒。验证宿主 `build/ios/iphonesimulator/Runner.app` 内实际存在 `PlugIns/ToWorkTodayWidget.appex`、其二进制和 Info.plist，嵌入扩展 Bundle ID 为 `com.towork.towork.today-widget`。这不是单独扩展 typecheck，也不是安装或点击。
- 未安装到模拟器或真机，未验证系统组件库添加、实机冷/热点击、商店签名、上架、macOS、手表或任务快照。候选宿主只提供今日入口，按[伴侣端清单](../design/COMPANION-ROADMAP.md)分别验收。

## 本地通知能力提示

设置和诊断先查宿主是否实现本地通知。当前 iOS（以及其他未实现宿主）提示不支持，不再显示看似可用的开关或系统跳转。不会把已有开关重置或请求权限。支持宿主即使权限尚未开放，原提醒规则仍可配置。通知设置组拆为独立职责文件，设置主页低于 500 行后撤掉存量行数豁免。

- `flutter test --no-pub --reporter expanded test/settings_notification_capability_test.dart test/settings_test.dart test/data/notifications/native_notification_service_test.dart test/app/notification_coordinator_test.dart test/architecture`：25 PASS；包含 iOS 未实现时不调用插件、隐藏开关且不更改已存偏好、已支持宿主保留开关和计划回归。
- 变更所及 7 个分析目标无问题。不声称已启用 iOS 本地通知。

## 全量普通回归与共享今日数量

- `888ca9b` 上离线 `flutter test --no-pub --reporter expanded` 1,241 PASS，91 秒。是普通 Dart/Flutter 套件，不含物理设备/真实服务商。
- 其后的共享今日数量改动仅增加本地 `TodayCountSnapshot` 与应用投影，无启动注册、平台 I/O、权限、组件 UI 或手表实现。`flutter test --no-pub --reporter expanded test/app/today_count_snapshot_test.dart test/daily_overview_test.dart test/architecture` 17 PASS，改动的 3 个目标静态分析无问题。固定夹具覆盖今天已逾期和未到期均计入、排除历史/未来/已完/取消、真实零、次日本地午夜失效和 wire 字段白名单。

## 原生运行验收边界

尝试使用已安装的 iOS 26.5 创建独立 iPhone 17 Pro 夹具，未复用原有的授权测试、日语截图或任何真机。首次启动超过 3 分钟仍停在系统位置服务数据迁移，已确认只关闭新建夹具；安装未完成、冷/热 URL 未执行，记为 NOT_RUN，而不是 App 逻辑失败。仍需在独立已就绪的设备上分开验证固定 URL 打开与从系统桌面真实点击。Android 只验证离线原生编译、Dart 入口和路由；也未安装或点桌面。没有使用生产资料、签名凭据、真实服务商或商店发布。

下一检查点：固定 URL 冷/热启动与桌面添加/点击（两个平台分开）；可选的数量显示先做宿主保护与用户同意（当前未接入）；Apple Watch/Wear 各自做配对只读快照、锁屏、过期与时区测试再开实现，不跳过验收。语音真实设备、日期与翻译显示一致性、底部浮层间距和其他边缘纹理也保持独立回归；不为这些任务重画当前界面。

## 设置页底部工具条试点

旧固定 80 点配置用实际工具条在 4× 系统字号复现：高度 116 点，末项覆盖 36 点。新共享浮层按渲染高度留足，标准/大字均验证末行留 16 点、可点击，无浮层时无多余底部距离。保留原 UI 不改报告、日程或未迁移的页面。

`flutter test --no-pub --reporter expanded test/core/widgets/workspace_dock_layer_test.dart test/settings_test.dart test/settings_notification_capability_test.dart test/architecture`：14 PASS。改动的 4 个分析目标无问题。

## 待办页工具条续做

以实际手机宽度，分别验证主列表、分类列表、主看板和分类看板。原固定 96 点在 4× 系统字号下配到 116 点的工具条，遮住末任务 20、19.5、12、12 点；标准字号无此问题。新布局按真实高度加原 24 点视觉留白，四种视图的末任务在标准与大字均可见、可触。验证看板仍可横扫换列，列表长按进入批量模式、隐藏工具条、退出后恢复，末项可打开详情；补跑键盘避让和分类搜索。

`flutter test --no-pub --reporter expanded test/todo_dock_clearance_test.dart test/category_workspace_test.dart test/bottom_input_layout_test.dart test/todo_quick_filter_bar_test.dart test/architecture`：23 PASS。3 个受影响分析目标无问题，待办页旧行数上限从 1,232 收紧至 1,229。

## Android 数量解码（未接线）

仅新增纯 JVM 解码器和独立夹具，未改变桌面组件文字、权限、数据传输或缓存。解码器拒绝未知字段（含标题）、缺失或非整数数量、错误版本、未来或过期时间、日期/时区不符；0 与不可用分开。另用 25 小时的夏令时切换日验证过期以本地午夜为准。

- `bash tool/test_android_widget_count.sh`：20 PASS，JDK 17，未装新依赖或接设备。
- `flutter test --no-pub --reporter expanded test/app/today_count_snapshot_test.dart test/data/platform/today_widget_entry_test.dart test/architecture`：16 PASS。
- Gradle 9.3.1 `--offline --no-daemon :app:compileDebugJavaWithJavac`：PASS，171 个任务；确认 Android 调试 Java 输出包含解码器 class。未装包、签名或变更设备。Android 小组件仍只打开应用内今日筛选；下次才讨论用户开关、缓存刷新、撤权和系统桌面内容。

## 记忆隐私开关一致性

旧版设置页只写应用偏好，与实际拦截 Agent 记忆写入的本地记忆表不同；现在设置和记忆页面都读写同一个暂停状态。若旧应用偏好已开启暂停，启动在同一事务里先保留暂停再消费旧标记。已有真实暂停、记忆和其他设置保留；旧的另一个进程快照不能在用户恢复后再暂停。升级无需变更数据库格式。暂停拒绝新增写入，已有内容依然可查看，不等于删除或安全擦除。

`flutter analyze --no-pub --fatal-infos` 对 7 个分析目标无问题。 `flutter test --no-pub --reporter expanded test/data/local/app_preferences_store_test.dart test/data/local/memory_persistence_test.dart test/memory_pause_surfaces_test.dart test/features/memory/memory_page_production_test.dart test/memory_smoke_test.dart test/settings_test.dart test/architecture`：46 PASS；覆盖真实 SQLite AI 写入拒绝、双连接升级、原 App 设置/记忆路由互相同步。无需凭据或生产数据库。本次未改变已执行 Agent 请求的跨运行 epoch 约束。

## 延迟的模型回复不能恢复旧记忆

冻结演示基线 `b30d122` 后，在单独分支用实际 AgentRunner、两条 SQLite 连接和受控延迟网关复现：旧模型回复在暂停→恢复、清空后仍能新建；在暂停中发起的轮次恢复后也能新建；版本仍相同的条目仍能被旧回复编辑（四项 RED）。修复把本地写入 epoch 记录在运行的可选 JSON 字段，在同一提案事务拦住过期的新增/编辑。缺字段的旧 run 仍可读取，不补权限。暂停依然只停止写入；未改变记忆读取、页面、SQLite schema 或模型请求。

`flutter test --no-pub --reporter expanded test/agent test/data/local test/memory_pause_surfaces_test.dart test/architecture`：362 PASS，含上述四项、单条删除、旧运行拒写和新轮正常创建。涉及的 9 项分析无问题。既有执行器文件上限 595 降至 526。独立夹具仅使用合成内容和本地库，无凭据或网络服务。

## 冬日软绒二版：互动外沿

按反馈将初版细斜纹替换成不规则短绒和轻柔叠层，仅落在原外沿内；原有按钮填充、文字、尺寸、焦点线、触控范围和语音操作保留。按住时接触区域短绒被压短，放开 185ms 回弹，空闲无周期动画。系统减少动态效果使用静态绒边，高对比和辅助导航无绒边。录音主控和可见转写胶囊分别复用现有按住/松手状态，语音替身验证送出一次、取消不发送。玻璃表面和看板的既有接入仍为静态。

- `flutter test --no-pub --reporter expanded test/core/widgets/plush_edge_motion_test.dart test/core/widgets/plush_edge_raster_test.dart test/features/chat/chat_input_bar_voice_test.dart test/appearance_skin_test.dart test/settings_switch_semantics_test.dart test/architecture`：36 PASS；同时开启两个截图开关复跑通过，8 项严格静态分析及 18 份文档检查通过。
- 检查了正常尺寸和放大渲染；静态样本 15,411/239,940 个像素变化，均在既有外沿邻域，文字与内部无差异。标准版按压原透明度动作不变；回弹时只有软绒边缘多出位移，稳定后两边逐像素回到对应原位。53 帧原始 Flutter 渲染重复生成 SHA-256 一致，按压第 6 帧、松手第 28 帧、第 39 帧已稳定。对照及录制只用合成数据，不表示设备性能或麦克风验收。运行和缓存路径见[皮肤说明](../design/EDGE-SKINS.md)。

## 冬日软绒三版：按钮只向外

实心 `AppButton` 以原来的圆角轮廓为毛根，只在现有外侧留白画短绒，最大约 4.5 点，不再往按钮里画。受压后外绒缩短并沿轮廓偏伏，185ms 回弹始终向外。既有按钮底色、文字、边缘抗锯齿、尺寸、布局、阴影和交互不变；狭窄的相邻空间裁掉外绒，不扩大可点击区域或拆掉平台/滚动裁剪。无填充边的纯文字按钮不加凭空描边。语音、玻璃和看板不是本次修改范围。

- 38 项离线定向测试通过，7 项严格静态分析和 18 份文档链接检查通过。实心按钮 1×/3× 静态渲染与 53 张 3× 动态帧逐像素匹配相同状态的标准版，轮廓内零差异。3× 静止样本外侧变化 13,798/239,940 像素，约 5.75%。邻接矩形、裁剪、外部点击不触发、焦点及减少动作有单独验证。
- 旧版与新版的 53 个标准版左半图解码逐帧一致；可诚实使用旧版向内右半与新版向外右半对比。复跑截图所有 PNG SHA-256 一致；文件清单 SHA-256 为 `4d0919dc14d65477527c89043a81ffa20a9605e4dc42cfa3f95d0840e7f88435`。真实 Flutter 组件用合成文字捕捉，证据不代表手机 GPU 性能或各页验收。
