# AGENTS.md — 月律 协作与开发约定

本文档面向参与 `Jvluoyeah/mkzmusic` 仓库的开发者与 AI 编程代理，说明架构边界、工程约束、验证标准与协作流程。

## 1. 项目概览

- **项目名称**：月律（跨平台第三方网易云音乐与本地音乐播放器）
- **代码仓库**：`https://github.com/Jvluoyeah/mkzmusic`（独立仓库，默认分支 `main`）
- **发布官网**：`https://music.mikazsuki.top`（备用入口 `https://mikazsuki.top/music/`）
- **支持平台**：Windows (x64 EXE/ZIP)、macOS (Universal DMG)、Linux x86_64 (DEB/RPM/AppImage)、Android (APK)
- **版本说明**：见 [`release-notes/`](release-notes/) 目录

## 2. 目录与模块职责

| 路径 | 职责 |
| :--- | :--- |
| `lib/core/motion/` | 全局物理动画系统（Motion Design System）：风格与配置 (`motion_style.dart`、`motion_settings.dart`)、弹簧参数与等阻尼比速度公式 (`motion_presets.dart`)、原生曲线 (`motion_curves.dart`)、`MotionTheme` (`motion_theme.dart`)、物理控制器封装 (`motion_controller.dart`) 与复用动效组件 (`motion_widgets.dart`)；开发规范见 [`docs/MOTION_DESIGN_SYSTEM.md`](docs/MOTION_DESIGN_SYSTEM.md) |
| `lib/common/` | 核心服务层：网易云请求 (`netease_api_service.dart`)、音频播放 (`mikazsuki_music_handler.dart`)、一起听状态与协议 (`listen_together_service.dart`、`together_protocol.dart`)、应用内更新与强制更新指令 (`app_update_service.dart`)、主题与皮肤 (`theme_settings.dart`、`skin_model.dart`、`skin_service.dart`)、OBS 直播歌词 (`obs_overlay_service.dart`)、Windows 托盘 (`windows_tray.dart`)、快捷键 (`player_keys.dart`) |
| `lib/pages/` & `lib/widgets/` | 纯 Flutter UI、播放页、设置页、取色器 (`color_picker.dart`)、歌单与歌词弹窗 (`player_sheets.dart`) |
| `windows/runner/` & `windows/installer/` | Win32 原生窗口、任务栏/悬浮歌词、系统托盘、Inno Setup 6 安装包脚本 |
| `android/app/src/main/kotlin/com/mikazsuki/playlist/` | Android 悬浮歌词 (`FloatingLyrics.kt`)、系统媒体通知与会话、应用内 APK 安装通道 |
| `macos/Runner/` | macOS 菜单栏/悬浮歌词与原生窗口桥接 |
| `linux/` | Linux GTK Runner 与 DEB、RPM、AppImage 打包脚本 (`linux/package-*.sh`) |
| `website/index.html` | 独立静态发布页（依次请求 `./api/releases` 与 GitHub Releases API） |
| `test/` | Flutter 单元/组件测试与官网脚本测试 (`test/website.test.cjs`) |
| `.github/workflows/` | 四端构建与发版流水线 (`build.yml`) |

## 3. 核心工程红线

### 架构与体验
- **纯 Flutter 实现**：禁止引入外挂 Node.js / Python 运行时作为客户端依赖。
- **消费级中文文案**：面向用户的界面文案、提示与错误反馈不得暴露底层开发术语（如 `API`、`Endpoint`、`JSON`、`Token`、`Cookie` 内部错误栈等）。
- **最小改动与聚焦格式化**：只格式化本次修改的 Dart 文件，避免无意义的全局 diff 污染审查。

### 安全与隐私
- **严禁提交敏感信息**：禁止在代码、测试夹具、日志、文档或 PR 中写入服务器密码、SSH 私钥、网易云 Cookie、私信正文、真实邀请链接或个人令牌。
- **截图脱敏**：PR 或 Issue 附图必须遮盖账号信息、私信内容和邀请链接。

### 动画系统、液态玻璃与性能规范
- **统一动效抽象层**：业务组件统一导入 `lib/core/motion/motion.dart`（`MotionTheme`、`MotionController`、`MotionWidgets`），禁止在业务页面直接引入 `flutter_physics` 或散落硬编码弹簧参数。
- **Element 树稳定红线**：在 `AnimatedBuilder` 内严禁根据动画值条件切换 `return child` 与 `return Transform.scale(child: child)`，否则按下瞬间会卸载重建内部 `InkWell` / 手势识别器导致点击丢失。
- **有界属性与歌词同步保护**：透明度、模糊半径、颜色渐变一律使用 `MotionCurves` 原生曲线并做边界 clamp，禁止施加欠阻尼弹簧；全局动画速度倍率（`0.5×–2.0×`）严禁影响音频播放、进度条或逐字歌词时间同步。
- **液态玻璃渲染隔离**：`Md3eLiquidGlass` 内外层、底栏与波浪进度条必须保留 `RepaintBoundary` 隔离，禁止在页面外壳监听整块 `playbackStateProvider` 触发高频重建；禁止对长列表项单独创建物理控制器。

### 网易云接口、网络直连与一起听协议
- **CDN 请求头**：访问 `music.126.net` / `126.net` 封面与音频资源时，必须保留合规的 `Referer` 与 `User-Agent`。
- **代理环境下网易云直连**：Dart `_NeteaseHttpOverrides`、Android `MainActivity` 进程级 `ProxySelector`、Windows `NO_PROXY` 与 libmpv `http-proxy` 均需对网易云域名（`163.com`、`126.net`、`127.net`、`netease.com`、`163yun.com`）保持直连，同时不破坏 GitHub 更新源的代理访问。
- **并发与状态一致性**：修改一起听异步请求时必须保留 `epoch` 校验，防止旧房间回调覆盖新状态；操作被服务端拒绝或断网时，严禁在本地伪造成功状态。
- **私信邀请防误判**：私信邀请识别必须严格排除自己发出的链接，回归测试需覆盖自己发出、好友发来、同一会话双向发送三种场景。

### 平台原生与构建约束
- **Windows (MSVC)**：构建开启 `/W4 /WX`；`windows/runner/` 下的 C++ 代码必须保持纯 ASCII（注释与字符串亦然），避免代码页警告导致构建失败。原生修改必须重新编译验证，热重载不会更新 Runner。
- **Android**：包名固定为 `com.mikazsuki.playlist`；正式发布必须沿用统一签名证书并递增 `pubspec.yaml` 中的 `versionCode`（`+N`），禁止破坏覆盖升级兼容性。
- **macOS**：校验通用架构时必须将二进制文件路径放在参数之前：`lipo "$BIN" -verify_arch x86_64 arm64`。
- **Linux**：验证时需记录 `XDG_SESSION_TYPE`（区分 X11 与 Wayland），WSLg 基础启动不可替代真机桌面环境验收。

### 发版与官网运维
- **版本三处同步**：发版前必须同步 `pubspec.yaml`（`version: X.Y.Z+N`）、`lib/common/app_update_service.dart`（`currentVersion`）与 `release-notes/vX.Y.Z.md`。
- **仓库链接校验**：`.github/workflows/build.yml` 会强制校验 `app_update_service.dart` 与 `website/index.html` 中的仓库地址与 `$GITHUB_REPOSITORY` 一致。
- **官网原子部署**：更新线上静态页或反代配置前必须先备份原文件，验证配置合法后再原子替换并校验双域名（`music.mikazsuki.top` 与 `mikazsuki.top/music/`）。
- **`[skip ci]` 规范**：仅纯文档提交可附加 `[skip ci]`；任何代码改动或正式发版提交禁止附加 `[skip ci]`。

## 4. 本地验证命令

提交 PR 前，请根据改动范围运行对应检查：

```powershell
# 静态分析（无 error / warning）
dart analyze lib test

# Flutter 单元与组件测试
flutter test --no-pub --concurrency=2

# 官网下载逻辑测试（改动 website/ 时必跑）
node --test test/website.test.cjs

# 检查空白符与换行问题
git diff --check
```

若涉及特定模块，建议先运行对应定向测试：
- 全局物理动画系统：`flutter test test/motion_system_test.dart`
- 播放页布局与歌词动效：`flutter test test/player_keys_test.dart test/apple_stream_test.dart`
- 多人一起听：`flutter test test/together_sync_test.dart`
- 自定义颜色与小屏布局：`flutter test test/custom_color_test.dart`
- 更新与下载源切换：`flutter test test/download_source_test.dart`

## 5. 分支、Commit 与 PR 要求

- 始终从最新的 `main` 分支拉取特性/修复分支（如 `feat/<topic>`、`fix/<topic>`、`docs/<topic>`）。
- **Commit 规范**：采用 `<type>(<scope>): <description>` 格式（参见 [`.gitmessage`](.gitmessage)），常用 `type` 包括 `feat`、`fix`、`ui`、`refactor`、`perf`、`test`、`docs`、`chore`；仅纯文档提交可附加 `[skip ci]`。
- 优先补充能复现问题的最小自动化用例，再实施修复。
- 提交 PR 时完整填写 [`.github/PULL_REQUEST_TEMPLATE.md`](.github/PULL_REQUEST_TEMPLATE.md)，详见 [`CONTRIBUTING.md`](CONTRIBUTING.md)。
