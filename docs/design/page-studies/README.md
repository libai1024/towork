# ToWork 移动端逐页设计评审

评审覆盖 28 个用户场景。三名设计代理分别从信息顺序、操作方式、内容排版出发，独立完成同一组场景。每页可并排查看 A、B、C 三稿，合计 84 张静态设计稿。稿件中的日期、账号和记录均为示意数据。只有「Android 实测」中的图片来自 Flutter 应用。

场景覆盖路由表中全部 22 条命名路由，另含侧栏、对话审批、草稿菜单、离线快记、分类待办和待确认记忆。应用中的日常流程还包含许多中间状态，例如相机授权、网络错误和系统键盘。评审范围不包含这些系统或异常画面的所有组合。

## 参考画面与取舍

- [Claude iPhone 应用内操作记录](https://screensdesign.com/apps/claude-by-anthropic/) 包括引导、订阅、对话、模型选单、语音、项目、侧栏及设置。对话首页取自单个标识和问候语上下排列的状态。对话正文使用衬线字体，功能菜单、标签和控件使用界面字体。
- [iPhone 用户的使用记录](https://note.com/kurasi_lab/n/n078d9351ab3b) 展示了四档订阅选择器和页面导航。它与引导中的三档选择器及从设置进入的纵向升级页都值得对照。ToWork 保留自己的四档名称、价格和积分。
- [Android 手机上的实际操作](https://9to5google.com/2026/11/23/claude-android-material-3-update/) 用于核对键盘弹出、模型选择和历史会话的布局。手机采用单列侧栏，平板和桌面保留紧凑的分栏入口。
- 待办、日程、月度事项、数据表和周期报告按 ToWork 的业务推演。它们沿用清楚的标题、靠近内容的操作和少量分隔线。参考资料中的第三方截图没有打包进评审文件。

## 从订阅页开始

| 方向 | 先看什么 | 适用场景 |
| --- | --- | --- |
| A · 页面结构 | 四档纵向对照，展开当前所选档的价格 | 想一次看全各档权益 |
| B · 组件交互 | 一次看一档，比较周期和积分差额 | 窄屏快速切换、对照现有方案 |
| C · 内容排版 | 先看乐章标识和方案主卡，再查下方对照表 | 需要同时呈现品牌与方案差异 |

Flutter 版本从 B 的分档选择开始，结合 A 的月付、年付总额，用乐章符号延续 ToWork 的视觉。年省金额等于月付金额乘 12 减去年付金额。当前方案、正在浏览的方案和确认后的结果分别呈现。关闭选择器会放弃预选，确认仅影响当前运行期间显示的会员信息。不会创建订单、扣费或改写真实账号和模型额度。Apple 发行渠道继续使用原有的会员展示限制。

「Android 实测」可切换默认预选、Free、Beta、Pro 月付、Max 月付、年付、完成、重新打开。上一版只在有对应截图的场景显示。上一版与本轮合成数据的时间可能不同。评审页里的推荐方案是继续设计的起点，实际控件以实测截图为准。

## 本轮已落地的交互

| 场景 | 在应用中复查 |
| --- | --- |
| 对话与草稿 | 手机首页的 W 位于问候上方。多项审批把选框与内容对齐。带草稿打开附件菜单可看到文字摘要，关闭后继续编辑。 |
| 侧栏与弹层 | 手机侧栏按单列排列，平板与桌面保留原布局。普通手机弹层把关闭放在左侧，标题居中。 |
| 待办与日程 | 分类范围与期限计数分开，月报与固定事项入口缩短。检查近六期的展开与收起，以及窄屏月历最后一天能否点中。 |
| 时间轴与分类 | 时间列与事项对齐，来源入口保留已清除标记。分类下的未完成数、完成率可各自换行。 |
| 数据与记忆 | 表内以分隔线区分记录，记录详情保留首字段编辑。待确认记忆可勾选，来源原话与正文分开。 |
| 报告与设置 | 周报名称与起止日期各占一行，详情优先显示完成率及分母。设置分组使用浅底，模型和资料弹层沿用统一导航。 |

## 使用评审页

打开离线 HTML 即可逐页查看。电脑可用左右方向键换页，A、B、C 键聚焦单稿，0 键恢复三稿并排。手机横滑换稿，顶部下拉框切换场景。选择方案和填写笔记只修改本机浏览器存储。可用「导出偏好」下载 Markdown，在禁用本地存储时应在关闭前导出。

## 生成与复查

在仓库根目录运行。生成器使用 Flutter 依赖缓存中的 Lucide 图标和项目图片。无需额外的 npm 包。

```sh
node docs/design/page-studies/compile.cjs
node docs/design/page-studies/compile.cjs proof ABC membership 1 3
```

首条命令生成 `build/studies/ToWork.html`。第二条命令输出单页并排校样。参数中的场景标识见 `catalog.cjs`。

实测用 Android 16 模拟器，分辨率 1080 × 2400，分别使用 420 dpi 和 540 dpi，系统字体缩放分别为 100% 和 130%。截图截取 Flutter 的应用内容，系统状态栏、系统键盘及设备外框不在采集范围内。所有数据来自隔离的本地数据库和测试模型。对话审批停在等待确认状态，测试会验证草稿保留和没有写入待办。

先校验离线模型，再运行项目检查。同一副本内的 Flutter 命令串行执行。

```sh
bash tool/fetch_asr_models.sh
bash tool/check.sh
```

在专用 Android 测试环境中逐个运行以下测试入口。首个入口覆盖 25 个主场景及 7 个额外会员状态，第二个入口补齐对话审批、草稿菜单、待确认记忆。两组均采集浅色与深色。只将命名符合 `audit-android-<场景>-<light|dark>.png` 的合成画面汇入各尺寸目录。

```sh
flutter test integration_test/full_visual_audit_test.dart -d "$DEVICE" \
  --dart-define=AUDIT_ROUTES_ONLY=true --dart-define=AUDIT_LANGUAGE=zh \
  --dart-define=AUDIT_SCENES=true --dart-define=DEVICE_SCREENSHOTS=true
flutter test integration_test/design_review_states_test.dart -d "$DEVICE" \
  --dart-define=DEVICE_SCREENSHOTS=true
node docs/design/page-studies/compile.cjs \
  --before=build/paper-android/zhFinal \
  --phone=build/studies/normalFinal --small=build/studies/smallFinal \
  --out=screenshots/foundation/claude-studies-20270101/ToWork-Design.html
```

可省略 `--before`。两组 Android 目录各有 70 张截图，上一版另有 50 张，完整文件内嵌 190 张应用画面。
