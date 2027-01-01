# FC3 · 平台能力与持久化任务

版本 `0.4-draft`。语音与凭据已有生产适配及分层测试；第 017 轮接入持久化任务与系统通知排期，第 018 轮接入 Android WorkManager 本地维护与数据摘要。报告后台调度、实际递送矩阵与渲染仍未完成。语音实测范围见第 009 轮，任务/通知证据见第 017 轮和第 018 轮。

## 接口与状态

| 接口 | 输入 | 输出与失败 |
|---|---|---|
| SpeechInput | inspect/prepare(locale)、start(captureId, locale, onDevice)、stop/cancel(captureId) | available/authorized/locales/onDeviceSupported；listening/partial/finalResult/ended/error |
| KeyVault | credential_ref、write/read/delete | value 或 missing/locked/unavailable；禁止日志输出 value |
| NotificationService | 稳定 notification_id、时区、提醒时间、业务引用 | scheduled/cancelled/permission_denied/unsupported |
| PlatformWakeup | 唯一 job key、最早唤醒时间 | accepted/unsupported；accepted 不等于准时运行 |
| ArtifactRenderer | ReportDocument、模板/字体版本 | 私有产物 ID、尺寸、hash 或 render_failed |
| VoiceShortcutEntry | 平台唤醒与 `takeVoiceCapture` / `acknowledgeVoiceCapture` | `{requestId, source, issuedAtMs, consumed}`；仅 `resumed` 可交互前台消费一次，拒权/取消立即作废，不后台录音 |

生产接口在 `lib/domain/speech/speech_input.dart`，通过 `towork/speech` MethodChannel 接 Android SpeechRecognizer 与 macOS Speech/AVAudioEngine。`inspect` 只读，不请求权限、录音或联网模型；`prepare` 才请求系统权限。语言清单为空表示平台未提供清单，不能解释为全部支持。设备端模式必须严格满足平台能力，不能失败后静默转联网识别。

聊天语音的状态为 `idle → requesting → starting → recording → finalizing → pending → submitting → sent`。失败保留 `draft`，取消为 `cancelled`。收到真正 final 才进入 pending，并提供 2 秒取消/改文字窗口；最多录音 60 秒，启动等待 8 秒、结束等待 final 5 秒。超时保留 partial，绝不升级为 final。原生另有 65 秒资源截止，stop 后仍保留至任务结束，以覆盖 Flutter 卡顿。以上时长是当前实现默认值，不是新增用户确认。

长按在输入栏内启动采集，松开后停止并把同一个控制器交给既有风格的面板；不能在手指按住时推新路由，否则 Flutter 会取消原触摸。长按期间提前得到 final 或触达录音上限也要等待松开再开启发送窗口。点击入口直接展示面板，支持显式结束；退后台或关闭面板停止自动发送。

所有原生监听器闭包绑定独立 captureId，Dart 与 native 均校验归属。成功样例：`{"id":"speech_1","kind":"finalResult","text":"明早九点开会"}`。失败样例：`{"id":"speech_1","kind":"error","error":"permissionDenied"}`。这是当前通道格式，区别于早期概念样例的 speech_final/input_id。该 ID 原样作为 `sendPersisted(inputId: ...)` 的幂等键，同一输入跨重启重试不生成第二个 run。

取消先使 ID 失效再清理资源；上一轮回调、重复 final 不生效。提交前取消不调用模型；提交过程中取消转交 Agent 取消信号，已落库输入和已提交业务不能假装回滚。发送后用户通过聊天停止生成/撤销已有操作。

网络接口探测仅作发送前提示，不证明 Kimi 可达；真实网络错误继续由 Agent 处理。无网络时保留当前页面草稿，恢复联网不静默发送。草稿尚未跨进程持久化。系统 ASR 可能联网，原始录音不保存、不发 Kimi，提交的是转写文字。

Key 替换先成功写入新凭据再切换 profile revision；删除后清理引用和缓存。测试使用假秘密验证存/读/替换/删；不把普通 SQLite 描述成已加密。锁屏/重装/系统备份恢复必须记录真实平台结果。

## Job 协议

输入 `job_id, type, unique_key, due_at, timezone, payload_version, payload`；记录 attempts、next_attempt_at、lease_owner、lease_expires_at、lease_epoch。按唯一键插入，短事务抢占并递增 epoch；网络在事务外。

`scheduled → running → succeeded / retry_wait / failed / cancelled`；前置条件不足可 waiting_network/waiting_key。提交必须同时匹配 owner、epoch 和未取消状态；旧 worker 的成功回包不可覆盖新结果。最长执行时间与有限指数退避带抖动，预算不足/鉴权失败不自动高频重试。

成功样例：`{"job_id":"j1","lease_epoch":3,"status":"succeeded","artifact_id":"image1"}`。

拒绝样例：旧 epoch=2 回包得到 `{"code":"lease_lost","committed":false}`。本地发布幂等不代表远程请求只计费一次。

## 平台责任与验收

### 第 017 轮实际协议

- 数据库 v8 新增 `local_job_rows`、`notification_attempts`；v1–v7 顺序迁移，已有同名外来表拒绝迁移并回滚。通用 API 为 `enqueue/claim/renew/complete/fail/cancel/cancelLease/wake`；日期以 UTC 毫秒保存，通知 payload 的 `schema` 为 1。后续报告仍须定义自己的时区和快照字段。
- 实际状态名使用 Dart camelCase：`scheduled/running/succeeded/retryWait/failed/cancelled/waitingNetwork/waitingKey/waitingPermission`。`unique_key` 唯一；相同输入不重建任务，输入变化或取消后重新启用递增 epoch。领取用单条 `UPDATE … RETURNING`；默认 30 秒租约，续租最多到本次领取后 5 分钟。
- 本地结果发布与成功标记同事务，提交前后核验 owner、epoch、未过期及 running 状态；callback 只允许同库写入。失效领取只能取消自己的租约，不能撤销较新的执行。默认最多 5 次尝试，指数退避从 30 秒开始、上限一小时并加抖动；等待条件不会轮询消耗尝试次数，失败重试需显式唤醒。
- 业务提醒键由 todo ID 与规则 ID 组成；每次租约另分配持久化 OS 整数 ID，避免迟到执行者取消新提醒。排期不在 SQLite 事务内；不承诺外部副作用恰好一次。对账清理无效尝试，系统待排列表丢失或 payload 不匹配则重建。
- 普通和重复实例共用规则：绝对时间或相对截止偏移，同一待办同一时刻去重；完成、删除、关闭全局提醒、改期或规则变化使旧排期失效。旧 `remind_at` 映射为可见的绝对规则，编辑规则时清理旧字段。没有规则的截止待办不自动获得提醒。
- 前台启动、恢复、业务变更和每分钟检查，登记未来 30 天内最近 60 项；更远任务保留业务数据并显示等待排期，已过时的提醒不集中补发。每日摘要预排最多 7 个本地日历日，目前是进入今日待办的提示，尚未实现动态摘要内容。
- `NotificationService` 实际方法为 `initialize/inspect/requestPermission/requestExactPermission/openSettings/pending/schedule/cancel`。初始化不弹权限；设置页和提醒编辑提示提供手动授权。普通 Android 提醒允许系统延迟，精确权限另行请求且仅用于截止提醒。权限失败保留待办与提醒规则。
- 通知 payload 使用 `towork/job_id/epoch/todo_id/kind`，待办、今日摘要和上月回顾分别进入对应详情、今天筛选和指定月份。目标已删除时给出提示，非法负载忽略。排期成功只记 `registered`，不记录为已经递送。M4 扩展 `kind: "monthly_review"`，附带 `target_month`（`YYYY-MM`）与可选 IANA `timezone`（`todo_id` 必须为空），同时兼容省略 `kind` 的旧待办负载。
- 当前未接入 WorkManager、macOS 后台唤醒或报告处理器；隐藏/暂停期间不运行新的 Dart 对账循环，已经登记的 OS 通知由系统负责。租约上限约束提交资格，不等同于强制终止平台调用。全库对账和旧任务清理还需性能验证。

Android 区分退后台、普通进程回收、force-stop；macOS 区分隐藏窗口、仍运行、完全退出。已登记系统通知与运行模型/渲染海报是不同能力。启动与恢复时补跑，错过计划时间展示实际生成时间。海报渲染需要 Flutter engine 时单独排队等待可用前台/渲染环境。

### 第 018 轮增量

- Android 生产启动登记唯一 `towork.local-maintenance.v1` 周期任务，请求 15 分钟间隔与首次延迟，使用 update 保留已有调度；它是系统可延期工作，不是准点承诺，不请求前台服务或持续保活。注册结果在通知设置中显示，失败可重试。
- 后台回调只接受固定任务名，忽略 inputData，打开既有固定业务库；库缺失不创建替代库。不读取模型凭据、不请求模型、不执行遗留 Agent 指令。应用层负责装配，数据层不反向依赖应用协调器。
- 每 15 分钟时间槽复用一个 `local_maintenance` 业务任务，三次尝试上限、五分钟领取租约；跨连接竞争只保留有效领取。一次扫描采用 90 秒协作式预算，以及原有 8 次事务/32 个重复计划与 60 条通知上限；预算在步骤间检查，不代表能强制终止已经挂起的平台调用。
- 重复规划从上次成功扫描的 `last_series` 之后开始轮转，输入中保留起点；相同槽位不因成功结果改变而重新入队。进入本轮时发现 15 秒内有人工/Agent 提交则暂缓重复补齐，通知仍可更新。这是启动时的保护，不是跨进程界面确认窗口互斥；并发编辑仍由业务版本检查保护。
- 后台维护回执记录实际完成时间、剩余系列、系列问题数、通知登记及失败数。维护扫描成功不等于所有提醒已登记或已送达。WorkManager 回调不另开无限失败重试，后续周期读取持久化任务状态。
- 每日摘要按目标本地日历日统计 pending/inProgress 待办，排除已删/完成/取消、无日期；含当日到期数、此前未完成数和最多三个标题，按优先级及截止排序。未来日期明确标注“预排快照”，数据变化/后台机会/前台恢复时更新；点击进入当前“今天”筛选。没有模型生成，数字不依赖模型推测。
- 后台通知初始化不抢占同 isolate 已有前台点击回调，不处理启动导航，也不弹权限。macOS 当前继续使用前台维护；虽 workmanager 的依赖包含 Apple 实现，本轮没有开启其后台调度，更没有退出后执行保证。

### iOS 提醒能力与授权状态

- `NativeNotificationService.supported` 覆盖 Android、iOS 与 macOS。iOS 通过 `flutter_local_notifications` 的 `IOSFlutterLocalNotificationsPlugin` 对接 `UNUserNotificationCenter`，并在 `ios/Runner/AppDelegate.swift` 的 `application(_:didFinishLaunchingWithOptions:)` 中绑定 `UNUserNotificationCenter.current().delegate`，确保前台展示以及冷启动/运行中点击回调均能送达插件。
- iOS 沿用共享滚动窗口：未来 30 天内最多登记最近 60 条（低于 iOS 64 条系统队列上限，预留余量），截止提醒与每日摘要共用同一排序队列 `(at, key)`；超出 60 条或 30 天外的规则继续保留在本地数据库，并在前台启动、返回前台、数据变更和定时对账时滚动补排。已过时提醒不集中补发。
- iOS 不请求也不复制 Android 精确闹钟权限（`NotificationAccess.exact` 恒为 `true`，`requestExactPermission()` 为无操作）；后台维护保持 `MaintenanceRegistration.foregroundOnly`，不依赖后台周期唤醒承诺准点投递。
- 区分本机登记与实际递送：排期成功仅表示写入系统待排队列并记录 `registered`，不等同于锁屏实际弹出；锁屏到点、专注/勿扰模式与系统退后台策略以真机观察为准。点击回调（冷启动启动参数与运行中响应）共用 `job_id`、`epoch`、已分配尝试记录与目标待办校验，同一 `(job_id, epoch)` 仅消费一次；已改期或已完成目标忽略，已删除的合法目标走受控提示且不建任务，非法或伪造负载忽略。

| iOS 场景 / 原生状态 | 触发时机 | `inspect()` 返回的 `NotificationAccess` | 对账与界面行为 |
|---|---|---|---|
| 首次初始化（`notDetermined`） | 启动 / `initialize()`（所有 `request*Permission` 为 `false`） | `supported: true, enabled: false, exact: true` | 零权限弹窗；保留本地规则，任务置为 `waitingPermission`，不显示已登记 |
| 用户主动授权并允许（`authorized`） | 设置页或提醒编辑页点击「开启系统通知」 | `supported: true, enabled: true, exact: true` | 唤醒 `waitingPermission` 并登记窗口内最近 60 条；不展示 Android 精确提醒入口 |
| 用户主动授权但拒绝（`denied`） | 系统授权框点「不允许」 | `supported: true, enabled: false, exact: true` | 保留待办与提醒规则，不重复弹窗，不显示已登记；展示「系统通知设置」与「检查并重试」 |
| 系统设置中撤回权限（`denied`） | 之前已授权，用户在 iOS 设置关闭通知后返回前台 | `supported: true, enabled: false, exact: true` | 请求取消已有登记，保留本地规则，仍在窗口内的任务转回 `waitingPermission`。此时系统可能隐藏登记 |
| 系统设置中恢复权限（`authorized`） | 曾拒绝或撤回，用户在 iOS 设置开启通知后返回前台 | `supported: true, enabled: true, exact: true` | 复查待排队列和通知中心。系统编号、`job_id`、`epoch` 均匹配本机已取消记录时清理旧通知，再补排有效的未来规则。回到应用前，系统可能已经展示旧提醒 |
| 插件查询返回空或异常 | 原生通道不可用或返回 `null` | `supported: true, enabled: false, exact: true`（异常由协调器标记 `error`） | 保留业务规则，不误报已登记，界面提供「检查并重试」 |

### 每月 1 日回顾提醒（M4）

- 用户开启 `notify_report` 后，`reminderPlans` 仅按月预排下一个本地每月 1 日 09:00 的 `monthly_review:<YYYY-MM>` 提醒（目标为上一自然月 `target_month`），与截止提醒、每日摘要共享未来 30 天与最多 60 条滚动队列，不申请 Android 精确闹钟权限（`exact: false`），不另设无限队列。
- 预排与后台维护阶段零报告生成、零模型请求，不在未生成的报告 ID 上构造通知。已到点投递的回顾任务在 `notify_report` 开启期间保留在 `local_job_rows`，跨月延迟点击仍解析原 `target_month` 与 `timezone`。
- 点击回调由 `NotificationOpenHandler` 校验 `towork == 1`、`job_id`、`epoch`、未取消的 `notification_attempts`、通知权限与 `target_month` 格式（拒绝错代次、非法年月、未来月份及撤权状态），同一 `(job_id, epoch)` 冷启动与运行中仅消费一次，经 `AppNavigationRequests` 跳转 `/reports?reviewMonth=<YYYY-MM>&jobId=<id>&epoch=<n>` 后再调用同一报告归档服务打开或首次定稿。

UI/原生集成者负责权限、entitlements、系统备份排除、快捷键与菜单栏；核心负责状态与幂等。测试必须覆盖双端 release 的实际启动和重启，不把编译成功算运行通过；用户最终人工验收语音，自动测试仍覆盖取消/重复回调/无权限。

## 系统语音快记

| 入口 | 可用条件 | 来源及限制 |
| --- | --- | --- |
| iOS「语音记一条」 | iOS 16 起支持 App Intent，17 起注册 App Shortcuts | `ios_app_intent`，操作按钮需支持该按钮的机型并由用户绑定快捷指令 |
| iOS 控制中心、锁屏控制 | iOS 18 起，用户添加控件 | `ios_control_center`，要求解锁并打开应用，不通过外部 URL 请求录音 |
| Android 桌面语音组件 | 桌面支持 AppWidget | `android_widget`，独立放置。原今日组件只打开今日待办 |
| Android 快记磁贴 | API 24 起，需用户添加 | `android_quick_tile`，保留原快问磁贴的对话行为 |
| Android 快问语音快记 | 用户明确选择快记 | `android_quick_ask_voice`，分享与划词只预填 |

iOS 在 `towork/ios-voice-shortcut-entry` 上取出并确认请求。Android 通过快问入口交付 `quickCapture`、`voice`、来源、请求号和消费标志。两端按同一请求号去重。请求号限 1–128 个 ASCII 字母、数字或 `._:-`，时间为毫秒。宿主已消费的请求、无效来源和重复 ID 均不再开麦。

只有应用处于可交互前台才可领取请求。锁屏或后台等待前台。拒权、取消和不支持时结束此次请求，事后授权需用户重新触发。旧宿主缺失通道时继续支持手动入口。录音反馈、取消、预览与回执复用 [FC1](FC1-local-commands.md) 的本地快记路径。入口支持与实体机操作步数分开验收。

快记单独管理录音时限。准备授权最多 1 分钟，开始录音最多等 8 秒，录音上限 60 秒，停止后最多等 15 秒取得最终转写。按住时在当前页面展示反馈，收到松手事件才允许提交。点按入口使用「完成并记下」。准备和识别中均可取消，过期结果不得写入。
