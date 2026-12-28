# 移动端发布

Android 使用 `TOWORK_DRY_RUN=1 bash tool/publish_android.sh "更新说明"` 生成签名候选、基础包与旧版本 APK 差量。在原安装上验证升级与数据保留，记录 Git 提交、签名、SHA-256 和设备结果。兼容代码变更沿用 `tool/publish_code_patch.sh`，宿主或原生改动提升基础版本。保存既有补丁编译基线。签名配置参见 [Android 签名](../ANDROID-RELEASE.md)。

默认从最近三份本地发布清单生成差量。若需要同时照顾线上旧版和独立体验包，可在构建和发布时都传入 `TOWORK_ANDROID_DELTA_BASES`，在 macOS 和 Linux 上用冒号分隔一至三个旧 APK 路径。每份来源必须与目标签名、包名、架构一致，安装编号互异且低于新版。脚本会逐一还原并核对目标 APK。预览包可以作为差量来源，正式发布目标仍须通过正式版本校验。

官网部署使用维护者的 SSH 别名及专属目录。配置 `TOWORK_HOST`、`TOWORK_SITE_DIR` 和 `TOWORK_DOWNLOAD_DIR` 后运行 `tool/deploy_website.sh` 或 Android 发布脚本。SSH 密钥与补丁签名密钥保存在发布机。目录尾部须分别是 `/towork` 与 `/towork-dl`。

iOS 从同一提交的 `lib/main.dart` 归档。分别记录开发签名、TestFlight 和商店分发状态。公开下载记录由 [官网](https://zhaozhaoyue.top/towork/) 提供。

## Android 浅色对比包

在签名已配置的发布机运行 `bash tool/build_android_light_preview.sh`。脚本校验离线语音模型，沿用正常发布的 arm64 更新宿主、签名和信任策略。产物和校验文件写入 `build/previews/<版本+编号>/`。安装包名称带 Git 提交及摘要前缀，Android 版本名带 `-preview`。稳定发布流程要求版本名与 `pubspec.yaml` 完全一致，会拒绝对比包。

1. 对比已安装版本与候选的证书指纹，确认新包编号更高。保留应用数据，覆盖安装。回查首次安装时间、原有待办与皮肤。
2. 在「设置 → 外观」选「浅色」和「暖纸墨迹」。用「Claude 白预览」切换，检查首页左右按钮、输入框、录音层与识别结果。重启后确认选择保留。深色和冬日软绒保持各自样式。
3. 仅分享独立 APK 链接。重新下载并核对 SHA-256，确认稳定版 `latest.json` 未变化。后续正式版使用更高的安装编号，按常规流程重新构建。普通构建不读取预览开关。正式版的「暖白底色」默认关闭。覆盖升级时检查两种开关互相独立，切换后重启并确认主窗口和快问配色一致。

Flutter 开发运行可用 `--dart-define=TOWORK_LIGHT_PREVIEW=true`。对比包脚本只为构建更新宿主的子进程设置 `TOWORK_ANDROID_LIGHT_PREVIEW=1`，由 Gradle 在保留已有 Dart 定义的同时补上同一个开关。
