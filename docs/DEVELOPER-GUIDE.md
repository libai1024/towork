# ToWork 开发导航

ToWork 是本地优先的 Flutter 应用。Android、iOS/iPadOS 和 macOS 共用业务规则和数据；平台权限、后台、快捷入口和发布留在宿主。先保住一个可维护的应用，不为目录整齐拆成服务或多个仓库。[详细架构](ARCHITECTURE.md) / [贡献指南](../CONTRIBUTING.md)

## 从哪里开始

| 要改什么 | 入口和代码归属 | 首轮验证 |
| --- | --- | --- |
| 主窗口与跨页导航 | [main.dart](../lib/main.dart)、[路由常量](../lib/app/routes.dart)、[路由装配](../lib/shell/router.dart) | [路由测试](../test/routing_test.dart) |
| 对话、输入和语音 | [chat](../lib/features/chat/)、[chat ViewModel](../lib/app/chat/)、[语音契约](../lib/domain/speech/speech_input.dart) | [语音交互](../test/features/chat/chat_input_bar_voice_test.dart)、[语音控制器](../test/features/chat/speech_capture_controller_test.dart) |
| Android 快问 | [快问外壳](../lib/shell/quick_assist_app.dart)、[适配器](../lib/data/platform/assist_channel.dart)、[Android 宿主](../android/app/src/main/) | [快问界面](../test/quick_assist_panel_test.dart)、[跨引擎刷新](../test/app/engine_sync_test.dart) |
| 待办、分类与日程 | [待办](../lib/features/todo/)、[分类](../lib/features/categories/)、[日程和统计](../lib/features/visualization/)、[待办用例](../lib/app/todo/) | [工作区集成](../integration_test/free_workspace_ui_test.dart)、[日程](../test/schedule_workspace_test.dart) |
| 表格、报告与记忆 | [数据表](../lib/features/data_tables/)、[报告](../lib/features/reports/)、[记忆](../lib/features/memory/) | [表格](../integration_test/free_business_ui_test.dart)、[本地记忆](../test/data/local/memory_persistence_test.dart) |
| 外观、语言、模型与设置 | [设置](../lib/features/settings/)、[主题 token](../lib/theme/)、[三语词库](../lib/l10n/)、[模型和外发装配](../lib/app/model_transmission.dart) | [语言切换](../test/app_localization_test.dart)、[Apple 外发授权](../test/data/ai/apple_consent_test.dart) |
| iOS、macOS 与发布 | [iOS Runner](../ios/Runner/)、[macOS Runner](../macos/Runner/)、[发布说明](release/README.md) | [设备和发布矩阵](standards/TESTING.md) |
| 官网 | [website](../website/)，不作为 Flutter 客户端运行入口 | 先核对隐私/支持页和发行记录，再检查布局 |

- **单功能 UI** 在 `lib/features/<feature>/`；跨多个功能复用的控件才进 `lib/core/`。跨功能页面和路由在 `lib/shell/` 组装。UI 从 `lib/app/` 取得请求、状态和命令，不越过它直接读库。
- **规则与接入**：`lib/domain/` 定义规则和契约，`lib/agent/` 维护工具和用例推理，`lib/data/` 实现存储、网关和平台通道。Flutter 字词目录不进入 domain/Agent；在 UI 映射稳定错误码、枚举和状态。需要生成的资源仍由现有 Flutter/Drift 工具再生。
- **文档与命令**：`docs/design/` 放交互决策；`docs/standards/` 放规则和操作契约；`docs/release/` 放发行状态；`docs/upgrade/` 保留历史交接。启动和质量门仍用 `tool/` 下原有入口，不为分类重命名脚本。开发详情见[应用内和平台接口](standards/INTEGRATION-CONTRACTS.md)及[页面/浮层清单](design/UI-SURFACE-INVENTORY.md)。
- **材料归档**：本地 `screenshots/`、`.impeccable/` 属验收产物，不提交；正式文档插图放对应文档，产品资源放 `assets/`。截图、UI 树、录屏及日志只用合成账号和数据，先检查脱敏再归档；签名材料、生产数据、可下载模型和构建缓存不入源码。

## 仓库文件归属

基线 `319a117` 的 `git ls-files` 共 984 项。以下分类覆盖所有追踪路径，数量是基线快照，不是以后新增文件的上限。

| 范围 | 基线文件数 | 整理决定 |
| --- | ---: | --- |
| `lib/` | 452 | 维护现有分层；生成的 Drift/本地化文件按生成器更新，不手改 |
| `test/`、`integration_test/`、`test_driver/` | 245 | 区分普通、设备与驱动层；历史 schema 夹具和合成输入保留 |
| `android/`、`ios/`、`macos/` | 141 | 保留 Gradle/Xcode/Runner 约定位置；原生入口改动单列回归 |
| `tool/`、`.github/`、`.githooks/` | 51 | 构建、CI、签名及发布工具保留路径，审查引用后再移动 |
| `assets/`、`website/` | 56 | 字体、品牌、许可与产品图保留；关注客户端还引用官网发行历史 |
| `docs/` 与根目录文件 | 39 | 维护活跃导航并留历史；保留 Flutter/生成器必需的根目录文件 |

不能只查 Dart import 来判断一个文件能否移动；还需核对 `pubspec.yaml` 资源清单、Xcode 工程、Android XML、CI 与发布脚本指向。单纯迁移和行为改动分开提交。版本化文件想弃用时先给出替代与测试入口，不用删除历史来表示整理完毕。

## 快速验证

工具链使用 Flutter 3.47.5 / Dart 3.13.4。同一 checkout 中串行运行 Flutter 命令。改动前看分支和状态；有未提交文件时先比较它们与本地历史，再从选定的提交起隔离分支，不覆盖现有工作区。普通测试优先注入替身和隔离数据库，真实模型与系统麦克风不是普通质量门。

```sh
bash tool/fetch_asr_models.sh
flutter pub get --enforce-lockfile
flutter test --no-pub test/architecture
flutter test --no-pub test/features/chat/chat_input_bar_voice_test.dart test/app_localization_test.dart test/quick_assist_panel_test.dart
# 候选集成前再跑完整质量门
bash tool/check.sh
```

依赖或语音模型已经缓存时，可先用 `flutter pub get --offline --enforce-lockfile` 解析相同锁文件；没有缓存时不要伪造通过。主应用从 `flutter run --target lib/main.dart` 启动；Android 快问由其宿主启动 `assistMain`。分别记录静态/普通测试、模拟器、真机和发行验证，不把它们互相代替。 [本轮记录](upgrade/FOUNDATION-2026-12-02.md)。
