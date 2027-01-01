# 应用内与平台接口索引

这是维护接口的导航，不是对外 REST API。ToWork 的工作区由本地 SQLite 管理；模型服务是可配置的外部依赖。契约以源码、代表性测试和实际宿主为准，不从数据库表结构绕过授权或用例。

| 边界 | 读写/参数约定 | 验证入口 |
| --- | --- | --- |
| 工作区命令 | [WorkspaceCommandStore](../../lib/domain/workspace/workspace_commands.dart) 提供 `load`、`watch`、`execute`、`undo`。带命令 ID 和预期版本；相同请求重试取原回执，变化的请求不得复用 ID。撤销引用原回执并重查受影响版本。运行时 UI 和 Agent 不直接写 SQLite。 | [命令存储](../../test/data/local/workspace_command_store_test.dart)、[迁移](../../test/data/local/mobile_migration_test.dart) |
| 模型目录和对话 | [ModelGateway / ModelDirectory](../../lib/domain/ai/model_gateway.dart) 以事件流返回模型文本和完成状态，支持取消。外发策略由[装配点](../../lib/app/model_transmission.dart)注入；Apple 商店渠道按最终 HTTPS 来源授权。取消、拒绝或授权失败不能开启内容请求。日志不得输出 Key、会话原文或原始供应商错误。 | [兼容网关](../../test/data/ai/openai_compatible_http_test.dart)、[Apple 授权](../../test/data/ai/apple_consent_test.dart) |
| 语音 | [SpeechInput](../../lib/domain/speech/speech_input.dart) 首先 `inspect(locale)` 或 `prepare(locale)`；只有明确录音动作才走授权/启动。用 `captureId` 串联 `start`、`stop`、`cancel` 和事件；`level`、`partial` 是反馈，不是可提交结果。晚到及其他 ID 的事件不可影响当前会话。页面将稳定状态与错误映射为当前语言的文案，绝不展示原始异常。 | [控制器](../../test/features/chat/speech_capture_controller_test.dart)、[真实 ASR WAV 回放](../../integration_test/asr_streaming_test.dart) |
| Android 快问 | [AssistHost / AssistEntries / EnginePeers](../../lib/domain/assist/quick_assist.dart) 由 [towork/assist](../../lib/data/platform/assist_channel.dart) 适配。快捷语音进入听写，划词/分享只填入草稿；主引擎刷新后接收一次交接。宿主取消或缺能力时不假报成功。 | [通道测试](../../test/data/platform/assist_channel_test.dart)、[快问验证步骤](../upgrade/QUICK-ASSIST.md) |
| Agent 工具 | [工具规范](AGENT-TOOLS.md) 定义查询、结构化回执及提案审批。写入前校验实体和版本，政策要求审批的操作在获准之后才进事务。对话显示的是已提交回执或明确标记的提案，不用模型描述代替状态。 | [Agent 测试](../../test/agent/)、[审批集成](../../integration_test/free_agent_approval_ui_test.dart) |
| 路由与系统入口 | [AppRoutes](../../lib/app/routes.dart) 负责命名和编码，不能把业务内容、凭据或敏感参数塞进系统 Intent/deep link。快问、桌面组件或手表触发复用本地用例；原生层传受控意图，不复制数据库写入规则。平台目标未实现时，不在文档或界面误报已支持。 | [路由测试](../../test/routing_test.dart)、[工作区原生回归](TESTING.md#移动端重启与授权) |

## 兼容性与协议细节

- **SQLite**：当前 schema 为 13，生产工作区存放在应用支持目录。Android 主应用和快问持不同连接；迁移在写锁内重读版本，将数据和版本一同提交。迁移或重启验证用独立数据库和上一版结构夹具，不拿生产资料试跑。数据库 schema、应用版本、命令 schema 和补丁 schema 分开演进。
- **工作区操作**：回复超时而事务结果未知时，原样重试同一操作 ID。`idempotencyMismatch` 表示请求内容变更或 ID 被复用，应停止；`versionConflict` 刷新后由用户决定是否重做；撤销不能覆盖后来编辑。内部命令示例是本地 JSON，不是 HTTP 请求：

```json
{"schema_version":1,"operation_id":"example_complete_01","source":"manual","actions":[{"action_id":"a_0","kind":"todo","entity_id":"example_task_01","mutation":"update","expected_version":4,"patch":{"status":"done"}}]}
```

- **上游模型**：OpenAI 兼容适配器使用 `POST …/chat/completions` 读取 SSE，用 `GET …/models` 拉取目录。文本增量可显示，不等于模型请求成功，未收到完整结束标记或工具参数不完整时不可进入业务写入。模型账户目录与额度只传所需凭据，不携带对话内容。外发同意、超时、取消、异常终止和额度应分别测试。[协议实现](../../lib/data/ai/openai_compatible_gateway.dart)
- **原生宿主与更新**：通道方法、调用和错误码在 Dart 适配器和宿主成对维护。Android 现有 `towork/assist`、`towork/update` 和 `towork/code_update` 不因新增入口而改变既有消费方式。APK 清单、签名、ABI、差量和完整性依照[发布说明](../release/README.md)；官网发行历史只作展示，不用它推断是否已安装或更新安全。
- **桌面组件/手表（规划，不是已发布 API）**：先给只读入口，再评估最小今日快照。锁屏默认不显示正文；扩展不读工作区数据库、模型凭据、聊天或记忆。若增加写入，手机只接受信任来源、有限动作与版本化请求，采用稳定操作 ID 和原工作区回执；收到消息不等于提交成功。验证冷启动、离线重试、版本冲突、权限回收和隐私后再上线，不能用模拟器替代设备行为。

### Android 启动器今日入口（P0 候选）

宿主小组件仅显示「今日待办 / 打开 ToWork」，不读取或展示任务数量、标题、正文，也不创建或完成待办。点击发送固定、不可变的 PendingIntent。`towork/android-today-widget-entry` 的 `openTodayAvailable` 仅作为唤醒信号；`takeOpenToday` 返回布尔值并清掉待处理请求。主 Flutter 引擎统一发起 `/todos?todayEntry=唯一值`，选中今日过滤并清除上一轮分类、选择和搜索。无该通道的旧宿主按未触发处理。

已用 Dart 通道替身验证冷启动和再次唤起，用页面测试验证已打开待办时清掉搜索并切至今日；均非启动器真机证据。需要 Android 宿主基础包，不能仅发 Dart 补丁。上线前逐项验收启动器添加、冷/热点击、添加多份后移除其中一份、三语和明暗，以及主入口与快问不受影响。

### iOS WidgetKit 今日入口（P0 候选）

iPhone/iPad 的小尺寸桌面组件同样只有「在 ToWork 查看今日待办」入口。扩展未使用 App Group，也不读本地数据库、模型或记忆。只接受固定的 `towork-widget://today`，不从 URL 解析任意查询、数据或动作。主宿主将事件放入单次 inbox，经 `towork/ios-today-widget-entry` 用与 Android 相同的 signal / bool drain 契约通知 Flutter。旧宿主无通道时不发起导航。

候选只要求打开 App，未接入锁屏详情、macOS 扩展、watchOS 或 Wear OS。硬件与发行检查见[伴侣端验收清单](../design/COMPANION-ROADMAP.md)。

### 待接入的共享今日数量

`todayCountSnapshotProvider` 从已有今日总览投影生成只读 v1 候选，只含 `schema_version`、`local_day`、`generated_at_utc`、`expires_at_utc`、`remaining_due_today`。计数只含今天到期且未完成的任务（含今天早些时候已逾期），不会把历史结转、已经完成、取消、无截止或未来待办算入。真实零用 0，下个本地午夜起拒绝当作今日新数据。没有 ID、标题、备注或本地凭据。

Dart 本地契约没有订阅或接入宿主。Android 新增未接线的纯 JVM 解码器：只接受恰好五个字段和正确类型，拒绝带标题、未来生成、过期、日期/时区不符及非本地午夜失效的载荷。解码失败返回不可用，不伪造零。用 `bash tool/test_android_widget_count.sh` 运行无设备、无 Gradle 依赖的 JDK 17 夹具。仍没有发布、缓存、共享目录、系统权限、可穿戴目标或额外 UI。宿主接入前需明确用户同意、锁屏默认和刷新/撤权语义。见[伴侣端验收清单](../design/COMPANION-ROADMAP.md)。

### 系统语音快记入口与一次消费契约（V3）

系统级语音快记通过独立的一次性意图契约 [VoiceShortcutRequest / VoiceShortcutConsumeLedger](../../lib/domain/voice_shortcuts/voice_shortcut.dart) 与平台桥接 [VoiceShortcutEntry](../../lib/data/platform/voice_shortcut_entry.dart) 接入离线快记，不复用普通路由，也不改动既有「今日待办」桌面组件或对话快问磁贴。

- **通道与载荷**：iOS 使用 `towork/ios-voice-shortcut-entry`，Android 备用拉取通道为 `towork/android-voice-shortcut-entry`，Android 桌面录音小组件经 `AssistActivity`（`com.towork.towork.action.QUICK_CAPTURE_VOICE`）走 `towork/assist` 的 `launch` / `relaunch` 与 `acknowledgeLaunch`。有效请求仅含受控字段 `{"requestId":"<1..128 ASCII token>","source":"ios_app_intent|ios_control_center|android_widget|android_quick_tile|android_quick_ask_voice","issuedAtMs":1700000000000,"consumed":false}`，绝不从外部 URL 或 Intent 接收任意路径、预设任务文本或凭据。
- **一次消费与去重**：消费状态固定为 `accepted`、`queuedUntilInteractive`、`duplicate`、`cancelled`、`permissionDenied`、`unsupportedHost`、`invalid`。冷启动拉取、暖启动 `voiceCaptureAvailable` 唤醒、重复系统回调、Android `Activity` 重建（`savedInstanceState` + 进程级 [VoiceCaptureLaunchLedger](../../android/app/src/main/java/com/towork/towork/VoiceCaptureLaunchLedger.java) 900 ms 连点合并与历史任务过滤）以及 iOS [VoiceCaptureInbox](../../ios/Runner/VoiceCaptureEntry.swift) 均保证同一 `requestId` 最多触发一次开麦。
- **前台可交互与权限边界**：故意不使用后台录音协议（如 `AudioRecordingIntent`）。锁屏或非 `resumed` 生命周期到达的请求保持 `queuedUntilInteractive`，解锁并进入可交互前台后才调用 `SpeechInput.prepare` 检查或申请麦克风权限。未授权时绝不调用 `SpeechInput.start`；用户拒绝权限、主动取消或宿主缺少识别能力时立即作废待处理请求并提供离线文字快记兜底。从系统设置开启权限返回应用后不会擅自续录，须由用户主动点击重新说话或改用文字记下。

| 平台与入口 | 目标名 / 宿主位置 | 系统与硬件支持条件 | 解锁与前后台行为 | 验证入口与真机边界 |
| --- | --- | --- | --- | --- |
| iOS 快捷指令 / Siri「语音记一条」 | `Runner`（[VoiceCaptureShortcuts.swift](../../ios/Runner/VoiceCaptureShortcuts.swift) `VoiceCaptureAppIntent`） | iOS 16.0+（`AppIntent`）；iOS 17.0+ 自动注册 `AppShortcutsProvider` | `openAppWhenRun = true` 且 `requiresAuthentication`，锁屏触发先完成系统解锁再打开前台界面 | [通道测试](../../test/data/platform/voice_shortcut_entry_test.dart)、[协调器测试](../../test/app/voice_shortcut_coordinator_test.dart)、[流程测试](../../test/features/voice_shortcuts/voice_shortcut_flow_test.dart)；真机锁屏步数待实体 iPhone 验证 |
| iOS 操作按钮（Action Button） | `Runner`（`ToWorkAppShortcuts`）及 `ToWorkTodayWidget`（iOS 18+ Controls） | iOS 17.0+ 且具备实体操作按钮的机型（iPhone 15 Pro 系列、iPhone 16 系列、iPhone 17 系列及后续机型）；静音拨片旧机型与无该按键的 iPad 不支持硬件操作按钮 | 按下后按系统要求解锁并唤起 ToWork 前台录音弹层，显示停止与取消按钮 | 代码与本地化（`zh-Hans` / `en` / `ja`）就绪；操作按钮硬件手势待支持机型真机核对 |
| iOS 控制中心与锁屏底部控件 | `Runner` + `ToWorkTodayWidget`（[ToWorkTodayWidget.swift](../../ios/ToWorkTodayWidget/ToWorkTodayWidget.swift) `ToWorkVoiceCaptureControl`） | iOS 18.0+（`ControlWidget`）；iOS 15–17 不展示控制中心控件，保留 `com.towork.towork.today` 今日小组件 | 点击后解锁并拉起 `Runner` 执行 `ControlCenterVoiceCaptureIntent`，不在扩展或后台采音 | `RunnerTests.swift` 校验 URL 与单次消费；真机控制中心与锁屏控件待 iOS 18+ 设备核对 |
| Android 独立桌面录音小组件 | `app`（[VoiceCaptureWidgetProvider.kt](../../android/app/src/main/kotlin/com/towork/towork/VoiceCaptureWidgetProvider.kt)、`AssistActivity`） | Android API 24+ 支持桌面 AppWidget 的启动器；与原 [TodayWidgetProvider.kt](../../android/app/src/main/kotlin/com/towork/towork/TodayWidgetProvider.kt) 并存且互不干扰 | 桌面点按一步拉起半屏离线快记并开麦；原「今日待办」仍只进今日列表 | `bash tool/test_android_voice_capture_ledger.sh`、[Assist 通道测试](../../test/data/platform/assist_channel_test.dart)、[流程测试](../../test/features/voice_shortcuts/voice_shortcut_flow_test.dart)；多桌面与连点待实体 Android 设备验证 |
| 旧宿主或无识别器环境 | Dart 适配层（`MissingPluginException` / `SpeechCapabilities.available == false`） | 未包含新原生入口的旧基础包或无可用语音识别服务的设备 | 无通道时静默忽略唤醒；无识别器时不启动麦克风，直接展示离线文字快记输入框 | [通道降级测试](../../test/data/platform/voice_shortcut_entry_test.dart)、[无识别器回退测试](../../test/features/voice_shortcuts/voice_shortcut_flow_test.dart) |

## 记忆演进边界

现有[本地记忆](../free/contracts/FC4-data-memory.md)及 [memory 工具](../../lib/agent/memory_agent_tools.dart)保持 SQLite 为权威来源，保留显式暂停、编辑、删除及版本/权限保护。「设置」和「记忆」共用保存在 `local_memory_state` 的暂停状态；升级时若旧设置已暂停，会先原子合并再加载工作区。暂停拒绝新的记忆写入，不删除也不隐藏已有记录。 Agent turn 开始时记录仅在本地使用的写入 epoch；暂停、删除或清空后，前一 epoch 的模型回复只得到 `memory_epoch_changed`，不能再新增或更新；恢复不会补授权。旧 run 无 epoch 可继续读和完成非记忆操作，但不能写记忆。如有检索痛点，先用合成语料对比现在的匹配和 SQLite FTS5，再记录命中、误召回、延时与删改一致性。通过真实基准并获得明确同意后再考虑在同一契约后接可关闭的自托管适配器；不能因为接入适配器就默认导出对话、待办或用户资料。本轮没有替换存储或开启联网记忆。
