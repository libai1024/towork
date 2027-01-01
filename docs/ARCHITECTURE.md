# ToWork 客户端架构

当前客户端使用 Flutter、Riverpod、go_router、Drift/SQLite。生产数据通过本地工作区装配，页面依赖注入的契约与响应式投影。模型请求由用户配置的账户直连服务商，Agent 循环在本机运行。免费版范围见 [方案总览](free/README.md)，视觉规则见 [DESIGN.md](../DESIGN.md)。

## 目录与依赖

| 目录 | 责任与约束 |
| --- | --- |
| `lib/domain` | 不可变模型、仓库和平台契约、权限与业务规则。依赖保持朝内 |
| `lib/agent` | 提示词、上下文、工具注册与执行循环，依赖 domain 契约 |
| `lib/data` | SQLite、HTTP、凭据、文件与平台通道。实现 domain/Agent 契约 |
| `lib/app` | 依赖装配、数据库生命周期、工作区投影、共享 ViewModel、跨业务命令 |
| `lib/features` | 单个功能的页面与局部交互，使用 app 注入和 domain 契约 |
| `lib/core` | 跨页面复用的 UI。模型品牌/额度、分类编辑、待办详情/卡片、Agent 回执分别放在 `ai`、`categories`、`todo`、`agent` 子目录 |
| `lib/shell` | 主应用路由、导航与跨功能界面组合，包含快问窗口和字体/系统栏外框 |
| `lib/theme` | 颜色、字阶、间距、圆角与系统栏 token |

`app/chat` 的 ChatViewModel 供聊天、图片导入与快问共同使用，`app/todo` 的过滤和命令供待办、日程与总览共同使用。`shell/quick_assist_panel.dart` 组合聊天组件和快捷面板容器。分类和待办的页面专用部件继续放在对应 feature。

机器守卫检查 import、export、part 与条件导入。domain/data 的向外依赖、app 到 features/shell、跨 feature 引用、feature 到 data/shell、core 到 features/shell/data，以及新代码对 `mock/` 的引用都会失败。共享 UI 通过注入的 app/domain 契约访问数据。`lib/mock` 为历史兼容导出。检查位于 `test/architecture/layer_dependencies_test.dart`。

架构测试检查 domain 和 Agent 的外部导入。原六个领域文件的框架导入豁免已清零。状态订阅与平台展示类型留在应用层和界面层，领域规则依赖 Dart 与纯 Dart 库。Agent 的决定逻辑只依赖领域契约。页面持有 TextEditingController、FocusNode、动画与滚动控制器，退出时释放。跨业务异步过程归 app 的 ViewModel 或 use case。

## 数据与操作

生产工作区由 `FreeWorkspaceBootstrap` 读入本地身份、偏好、工作区和会话，再挂载页面。加载失败显示可重试状态。工作区使用 [schema 20](../lib/data/local/workspace_evolution.dart)。以报告版本库 v14 为起点，v15–19 依次引入待办历史、本地搜索、快记、记忆审核和活动时间线。v20 为记忆增加主题、范围、别名、常驻标记、召回统计和待确认更正的原版本。迁移时按表结构区分报告版和记忆版两种 v14，给记忆版补齐报告表并保留原有规则。拿到 SQLite 写锁后重读版本，在同一事务内安装并提交。未恢复过的工作区沿用应用支持目录中的 `towork-free.sqlite` 和 `attachments/`。恢复后由 [WorkspaceLease](../lib/data/backup/workspace_generations.dart) 选择同一目录下的数据库与附件。测试通过 ProviderScope 和独立 SQLite 文件注入替身。

固定事项的月度规则、仅本次例外、暂停区间与补记策略由主应用和快问共用。旧宿主缺少新规则的执行能力和系统入口，当前版本需安装新宿主。升级前保留可恢复副本。回退须使用旧版兼容的升级前副本，禁止让旧版热更代码写入已迁移工作区。

[周月报告](free/contracts/FC5-reports.md)按本地周一或年月索引。进行中重开会重算，周期结束后首次打开定稿。用户主动生成新版本时，事务内保存上一版并校验预期修订。旧链接和历史原文保留。AI 总结绑定统计摘要与修订号，数据改变时标为过期。查看、修订与本地三种导出都不自动请求模型。

仓库拥有已提交业务数据，页面和 ViewModel 保存过滤、选择、生成等过程状态。集合构造时复制并冻结，业务更新经过统一 workspace commands。批量 Agent 操作先准备和校验，用户授权后事务提交。撤销按操作回执和版本检查恢复受影响记录。

待办页面从 `todoListProvider` 读取不可变列表，按 ID 查询使用 `TodoReadStore`。生产投影只由 `LocalWorkspaceSession` 接受已提交的状态。手动创建从 `AsyncTodoCommands.create` 进入，以表单的操作 ID 构造一条 `AppendTodo`。SQLite 在首次提交时确定排序、完成时间与回执，相同请求重试可取回原回执。完成、切换完成状态和改期按 ID 从已提交快照取版本，只生成受影响字段的补丁。撤销绑定本次回执。分类子树等复合编辑沿用工作区草稿比较。快问经 Agent 工具提案和授权写入，共用工作区字段校验、事务与可撤销回执。页面级错误提示位于 `core/workspace_actions.dart`。

`app/model_transmission.dart` 装配模型传输授权。聊天、报告和连接测试共用设置服务拥有的网关，按最终 HTTPS origin 授权。iOS 和 Mac App Store 外发前询问，Android 和官网下载的 macOS 客户端沿用直接发送。授权等待中的请求可取消。

`agent/agent_tool_decision.dart` 校验提案身份、选择与版本。SQLite 执行器在事务内重读配置和授权，业务变更、工具事件与回执一起提交。

模型账户保存凭据引用，实际 Key 由系统安全存储管理。界面错误通过稳定错误码映射。长期记忆、上下文裁剪、权限和工具协议见 [Agent 工具规范](standards/AGENT-TOOLS.md)。

日期和统计使用明确的本地时区。只有日期的截止值按本地 18 时解释。SQLite 时间写入和读取遵循各 DTO 契约，禁止把 UTC 日期截断当作本地日边界。

## 双引擎与并发

Android 主 Activity 与透明 AssistActivity 各自创建 Flutter engine，快问使用 `assistMain` 入口。两引擎共用数据库文件，各自持有 `AppDatabase.background` 连接。

主窗口、快问和后台维护各自持有 `workspace-selector.sqlite` 的读事务。该文件使用回滚日志。工作区数据文件仍使用 WAL。[完整备份](free/contracts/FC6-backup-edition.md)从同一次读事务获取业务数据，在附件锁内逐张核验并打包。恢复先隔离暂存、重开对账，再卸载原工作区。如果其他连接仍在使用，拒绝切换。拿到独占锁后重新核对目标，非空时先保存并校验本机恢复点。活动目录、导入标识、摘要与恢复点一起提交。进程中断后按已提交的目录重开。

两个窗口按同一份本地设置发送消息。引擎首次同步和检测到外部提交时刷新偏好，发送、重试和自动换用前再确认路由选择。账户列表、当前连接、图标和名称在同一读取事务中取得。保存时按打开编辑页时的账户内容检查冲突，后台额度刷新不影响编辑。

写入系统凭据前，先在同一事务登记清理项和两分钟的写入保护。`app_preference_rows` 第 4 行仅记录随机引用和到期时间，提交或失败后释放。另一引擎只回收未被账户引用且保护已过期的项。到期后返回的写入不能绑定到账户。整个过程不跨系统弹窗持有 SQLite 写锁。[凭据清理](../lib/data/local/credential_queue.dart)和[并发测试](../test/data/local/model_account_race_test.dart)

代码补丁运行时按进程加载主入口。主引擎由 `MainFlutterEngine` 在进程内复用，Activity 重建时重新绑定平台通道，维持已加载的代码和工作区。主引擎存活计数跟随进程，快问引擎计数跟随自身销毁，后台主引擎仍被视为可能执行中的同伴。

- 每条后台连接设置五秒 busy timeout 和 WAL。首次 WAL 切换遇到 SQLITE_BUSY 时在五秒范围内重试。
- 快问提出月报操作前先读取设备时区，再进入事务核对会话版本和月报定稿状态。主窗口与快问争用写锁时，Agent 和报告仓库只在事务开始前对 SQLITE_BUSY 做有限重试。事务主体或提交失败时不重放操作。[并发测试](../test/data/local/workspace_database_lock_test.dart)
- 建库和升级使用 `BEGIN IMMEDIATE`。拿到写锁后重新读取 `user_version`，schema 变更和版本号一起提交，失败回滚。两个引擎同时首次打开时，后获得锁的一方读取已完成的版本。
- 本地身份和初始偏好使用冲突忽略的单次插入，然后重新读取唯一记录。
- Kotlin `AssistHub` 统计当前进程的活跃引擎并存放最新交接。启动恢复仅在没有其他活跃引擎时中断遗留生成。
- `EngineSync` 在回到前台时比较 `PRAGMA data_version`。另一个引擎存活时，每两秒继续比较。外部提交会触发 `markTablesUpdated` 和会话投影刷新。
- 刷新失败保留待刷状态并在前台重试。交接刷新成功后才送达，首次检查也刷新一次交接会话。自身空闲且没有其他引擎时才恢复遗留运行。
- `ChatPersistence.prepare` 拒绝同一会话叠加生成。模型请求有取消信号、请求序号与配置版本检查，迟到回包无法覆盖新状态。
- 主窗口与快问共用离线语音模型。每个模型目录旁有一个独立的 SQLite 锁文件，安装、下载和删除按目录串行，工作区数据库在此期间仍可读写。写入方使用独立的临时目录，校验长度和 SHA-256 后才替换正式文件。旧版本模型首次使用时在后台校验，内容正确就原地复用。后续按文件大小、修改时间、状态变更时间与已验证摘要判断是否需要重新校验。

快问关闭时保留正在生成的引擎，完成后退出，三分钟超时取消。后台生命周期受系统调度影响。分享和划词文字仅预填，语音入口主动启动听写。入口说明与模拟器复跑步骤见 [快捷唤醒](upgrade/QUICK-ASSIST.md)。

## 路由与界面状态

`shell/router.dart` 创建随作用域释放的 GoRouter。业务地址集中在 `AppRoutes` / `AppRouteNames`，动态 ID 通过 URI 编码。详情缺失和未知地址使用受控页面，返回通过 `popOrGo` 处理无历史栈的情况。

页面之间的导航和快问向主应用的导航经 `AppNavigationRequests` 传递。会话交接在投影中找到记录后选择。主应用选择会话时收起侧栏，使消息流可见。

系统字号与应用偏好倍数由 `AppFrame` 统一叠加。共享控件处理键盘、触控目标、键盘焦点、深色、高对比与减少动画。

## 文件体积

手写 `lib/**/*.dart` 新文件最多 500 行，生成的 `*.g.dart` 单独排除。已有大文件记录在 `test/architecture/file_size_baseline.json`。改小后同步降低基线，低于 501 行后移除条目。删除文件时清理条目。基线代表本轮接手的存量，增加基线或新增豁免需要明确评审。

`file_size_test.dart` 检查当前树，CI 的 `tool/check_size_baseline.py` 对比 Git 基线，拒绝提高限额和新增大文件豁免。拆分保持职责完整，避免仅为行数拆出没有独立职责的碎片。

## 验证与发布

固定 Flutter 3.47.5 / Dart 3.13.4，提交 pubspec.lock。所有 Flutter 命令串行执行。

```sh
bash tool/fetch_asr_models.sh
bash tool/check.sh
flutter test test/architecture
```

质量门覆盖 lockfile、格式、严格静态分析、架构和普通测试。平台集成使用独立数据库和脚本模型，真实模型、麦克风、设备后台调度单独记录证据。测试矩阵见 [测试规范](standards/TESTING.md)。

CI 根据修改路径运行 Android、iOS 设备作业和 macOS 构建，`mobile-quality` 汇总必跑作业。tag 流程复用完整质量门，验证版本和签名并生成 Android 发布产物。当前官网通过 `tool/publish_android.sh` 上传 APK 和原子更新清单。签名与共享服务器路径见 [发布手册](release/README.md)。
