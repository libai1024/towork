# 移动端发布

Android 使用 `TOWORK_DRY_RUN=1 bash tool/publish_android.sh "更新说明"` 生成签名候选、基础包与旧版本 APK 差量。在原安装上验证升级与数据保留，记录 Git 提交、签名、SHA-256 和设备结果。兼容代码变更沿用 `tool/publish_code_patch.sh`，宿主或原生改动提升基础版本。保存既有补丁编译基线。签名配置参见 [Android 签名](../ANDROID-RELEASE.md)。

默认从最近三份本地发布清单生成差量。若需要同时照顾线上旧版和独立体验包，可在构建和发布时都传入 `TOWORK_ANDROID_DELTA_BASES`，在 macOS 和 Linux 上用冒号分隔一至三个旧 APK 路径。每份来源必须与目标签名、包名、架构一致，安装编号互异且低于新版。脚本会逐一还原并核对目标 APK。预览包可以作为差量来源，正式发布目标仍须通过正式版本校验。

官网部署使用维护者的 SSH 别名及专属目录。配置 `TOWORK_HOST`、`TOWORK_SITE_DIR` 和 `TOWORK_DOWNLOAD_DIR` 后运行 `tool/deploy_website.sh` 或 Android 发布脚本。SSH 密钥与补丁签名密钥保存在发布机。目录尾部须分别是 `/towork` 与 `/towork-dl`。

iOS 从同一提交的 `lib/main.dart` 归档。分别记录开发签名、TestFlight 和商店分发状态。公开下载记录由 [官网](https://zhaozhaoyue.top/towork/) 提供。

## Android 外观回归

暖白为唯一的标准浅色。使用主窗口与快问验证浅色、深色和跟随系统，核对升级前的皮肤选择和草稿。旧的暖白开关与试用开关不再参与配色。切回标准浅色时应直接显示暖白。

如需生成带 `-preview` 版本后缀的本地验收包，仍可在已配置签名的发布机运行 `bash tool/build_android_light_preview.sh`。此脚本仅区分产物，应用与正式包使用同一套外观。产物和校验文件保存在 `build/previews/<版本+编号>/`，稳定发布校验继续拒绝预览版本名。
