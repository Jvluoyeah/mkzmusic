# AGENTS.md — 月律 协作与开发约定

本文档面向参与 `Jvluoyeah/mkzmusic` 仓库的开发者与 AI 编程代理，说明架构边界、工程约束、验证标准与协作流程。深入设计细节见 [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) 与 [`docs/INTERFACES.md`](docs/INTERFACES.md)。

## 1. 项目概览

- **项目名称**：月律（Lunote — 跨平台第三方网易云音乐、音乐云盘与本地音乐播放器）
- **代码仓库**：`https://github.com/Jvluoyeah/mkzmusic`（独立仓库，默认分支 `main`）
- **发布官网**：`https://music.mikazsuki.top`（备用入口 `https://mikazsuki.top/music/`）
- **支持平台**：Windows (x64 EXE/ZIP)、macOS (Universal DMG)、Linux x86_64 (DEB/RPM/AppImage)、Android (APK)
- **版本说明**：见 [`release-notes/`](release-notes/) 目录

## 2. 目录与模块职责

| 路径 | 职责 |
| :--- | :--- |
| `lib/core/motion/` | 全局物理动画系统（Motion Design System）：风格与配置 (`motion_style.dart`、`motion_settings.dart`)、弹簧参数与等阻尼比速度公式 (`motion_presets.dart`)、原生曲线 (`motion_curves.dart`)、`MotionTheme` (`motion_theme.dart`)、物理控制器封装 (`motion_controller.dart`) 与复用动效组件 (`motion_widgets.dart`，含 `MotionDragDismissContainer` 与物理吸附底部面板 `MotionSnapSheet` / `showMotionSnapSheet`)；规范见 [`docs/MOTION_DESIGN_SYSTEM.md`](docs/MOTION_DESIGN_SYSTEM.md) |
| `lib/common/` | 核心领域与基础设施层：原生通道契约 (`platform_channels.dart`)、网易云直连域名与 CDN 请求头 (`netease_network.dart`)、跨端代理/VPN 绕过控制 (`direct_network_service.dart`)、统一歌曲下载队列与历史管理 (`download_manager_service.dart`)、歌词时间轴模型 (`lyric_line.dart`)、网易云协议与加解密 (`netease_api_service.dart`、`listen_friends.dart`、`netease_crypto.dart`)、音频播放与续播 (`mikazsuki_music_handler.dart`、`playback_session_store.dart`、`playback_health.dart`、`audio_fader.dart`、`fm_buffer.dart`，含 `MuteMemory` 静音前音量记忆、macOS CoreAudio 兼容配置、无声 AO 自动分级回退、系统原生音频引擎兜底及桌面输出设备选择)、一起听与私信监测 (`listen_together_service.dart`、`together_protocol.dart`、`together_invite.dart`、`invite_monitor.dart`)、桌面与系统歌词 (`desktop_lyrics_service.dart`、`android_media_lyrics.dart`、`lyric_look.dart`)、应用内更新与测速 (`app_update_service.dart`、`update_mirror_speed.dart`、`linux_update.dart`，含 Android 本机 ABI 自动匹配分架构 APK)、主题与皮肤商店 (`theme_settings.dart`、`skin_model.dart`、`skin_service.dart`、`skin_store_service.dart`、`apple_options.dart`)、OBS 直播歌词 (`obs_overlay_service.dart`)、存储与系统桥接 (`music_storage.dart`、`windows_tray.dart`、`windows_preferences.dart`、`player_keys.dart`) |
| `lib/router/` | 纯 Riverpod 3 GoRouter 路由表（`app_router.dart`、`app_pages.dart`、`router.dart`） |
| `lib/pages/` & `lib/widgets/` | 纯 Flutter UI：发现页、搜索、歌单、音乐库、云盘 (`cloud_drive_page.dart`)、下载管理 (`download_manager_page.dart`)、一起听、沉浸播放页 (`desktop_play_page.dart`、`apple_stage.dart`、`apple_words.dart`)、设置与 OBS 页 (`setting_page.dart`、`obs_overlay_page.dart`)、更新弹窗 (`update_dialog.dart`)、液态玻璃体系与滑条 (`md3e_components.dart`、`liquid_glass_control.dart`)、底栏拖动局部放大进度条 (`dock_progress_scrubber.dart`)、皮肤中心 (`skin_section.dart`)、主题与桌面歌词取色器 (`color_picker.dart`、`lyric_color_picker.dart`)、播放弹窗、重载音频与歌单菜单 (`player_sheets.dart`、`song_context_menu.dart`) |
| `windows/runner/` & `windows/installer/` | Win32 原生窗口、任务栏/悬浮歌词（`PixelFormat32bppPARGB` 预乘、高明度描边校准、竖排英数 90° 混排、任务栏翻译同一层并排/两层叠排切换）、系统托盘、全局热键、WASAPI 音频峰值计 (`session_level.h`)、单实例与动态 `NO_PROXY` (`direct_network.h` + `lunote/network`)、Inno Setup 6 安装包脚本 |
| `android/app/src/main/kotlin/com/mikazsuki/playlist/` | Android 应用入口 (`LunoteApplication.kt`)、物理网络 VPN 绕过与防覆盖 `ProxySelector` (`DirectNetworkController.kt`)、悬浮歌词 (`FloatingLyrics.kt`，逐行折行扫词、竖排英数 90° 混排、高明度描边校准、独立渐变配色、后台横屏物理尺寸实时感知与横竖屏独立居中定位)、`MainActivity.kt`（`lunote/network`、SAF 导出 `lunote/storage`、APK 安装与 `supportedAbis` 通道）、系统媒体通知与会话；`android/app/build.gradle` 同步支持 `--target-platform` 严格单架构 `ndk.abiFilters` 打包 |
| `macos/Runner/` | macOS 菜单栏/悬浮歌词、Carbon 原生全局快捷键 (`MainFlutterWindow.swift` + `mikazsuki/player_keys`)、动态 `NO_PROXY` 代理绕过 (`AppDelegate.swift` + `lunote/network`)、安全书签目录授权 (`lunote/storage`) 与原生窗口桥接 |
| `linux/` | Linux GTK Runner（单实例激活、GNOME `GtkHeaderBar` 深浅色同步、MPRIS 媒体控制）、动态 `NO_PROXY` 代理绕过 (`direct_network.h` + `lunote/network`)、悬浮歌词 (`desktop_lyrics_overlay.cc`, X11 + Wayland Layer Shell + GNOME Wayland Toplevel)、托盘 (`tray_manager.cc` + `tray_indicator.cc` 长标题滚动 + `ayatana.cmake`)、C++ 单测 (`linux/test/`) 与 DEB/RPM/AppImage 打包和 X11 冒烟脚本 (`linux/*.sh`) |
| `website/` | 独立静态发布页（`website/index.html`，依次请求 `./api/releases` 与 GitHub Releases API，内置 6 档镜像渠道与后台并发测速自动选优，以及 Android 四架构与 Linux 包格式下拉选择器） |
| `docs/` | 架构、接口、动效、皮肤、一起听、依赖清单 (`DEPENDENCIES.md`)、开发评审规范 (`DEVELOPMENT_STANDARDS.md`)、构建发版与测试开发文档体系 |
| `test/` | 全量 Flutter 单元/组件测试与官网脚本测试 (`test/website.test.cjs`) |
| `.github/` | 四端构建与前置 `verify` 门禁 (`workflows/build.yml`)、PR 与 Issue 模板 |

## 3. 核心工程红线

### 架构与体验
- **纯 Flutter 实现**：禁止引入外挂 Node.js / Python 运行时作为客户端依赖；状态管理统一采用手写 Riverpod 3，禁止重新引入无用的代码生成链或反向依赖（`lib/common/` 不得导入 `lib/pages/` 或 UI 组件）。
- **统一接口契约**：所有跨端原生调用必须通过 `lib/common/platform_channels.dart` 声明的通道常量与对应服务封装；新增用户偏好键必须同步加入 `WindowsPreferences` 备份白名单并补充测试。
- **统一图标与开源协议边界**：全站图标统一采用 Flutter 内置 Material Rounded（`Icons.*_rounded` / 未选中配对 `*_outlined`），避免混用多套第三方图标字体；引入第三方依赖必须核查开源协议与仓库 MIT 协议兼容性（禁止引入 GPL 等传染性协议包）。
- **消费级中文文案**：面向用户的界面文案、提示与错误反馈不得暴露底层开发术语（如 `API`、`Endpoint`、`JSON`、`Token`、`Cookie` 内部错误栈等）。
- **最小改动与聚焦格式化**：只格式化本次修改的 Dart 文件，避免无意义的全局 diff 污染审查。

### 安全与隐私
- **严禁提交敏感信息**：禁止在代码、测试夹具、日志、文档或 PR 中写入服务器密码、SSH 私钥、网易云 Cookie、私信正文、真实邀请链接或个人令牌；详细策略见 [`SECURITY.md`](SECURITY.md)。
- **截图脱敏**：PR 或 Issue 附图必须遮盖账号信息、私信内容和邀请链接。

### 动画系统、液态玻璃与性能规范
- **统一动效抽象层**：业务组件统一导入 `lib/core/motion/motion.dart`（`MotionTheme`、`MotionController`、`MotionWidgets`），禁止在业务页面直接引入 `flutter_physics` 或散落硬编码弹簧参数。
- **Element 树稳定红线**：在 `AnimatedBuilder` 内严禁根据动画值条件切换 `return child` 与 `return Transform.scale(child: child)`，否则按下瞬间会卸载重建内部 `InkWell` / 手势识别器导致点击丢失。
- **有界属性与歌词同步保护**：透明度、模糊半径、颜色渐变一律使用 `MotionCurves` 原生曲线并做边界 clamp，禁止施加欠阻尼弹簧；全局动画速度倍率（`0.5×–2.0×`）严禁影响音频播放、进度条或逐字歌词时间同步。
- **液态玻璃渲染隔离**：`Md3eLiquidGlass` 内外层、底栏与波浪进度条必须保留 `RepaintBoundary` 隔离，高频动效与 `Md3eGlassScope`（`liquidGlassTint`）保留在 `MaterialApp.builder` 内的 `_AppLiveScopes` 中；禁止在页面外壳监听整块 `playbackStateProvider` 触发高频重建；禁止对长列表项单独创建物理控制器。

### 网易云接口、网络直连与一起听协议
- **CDN 请求头**：访问 `music.126.net` / `126.net` 封面与音频资源时，必须复用 `lib/common/netease_network.dart` 中的 `kNeteaseMediaHeaders`。
- **代理环境下网易云直连**：Dart `_NeteaseHttpOverrides`（调用 `isDirectNeteaseHost`）、Android `DirectNetworkController`（物理网卡绑定 + 进程级 `ProxySelector` + 更新回退 `withSystemRouting`）以及 Windows / macOS / Linux 启动与运行时 `lunote/network` 动态 `NO_PROXY`/`no_proxy`（覆盖 `libmpv`/FFmpeg）均需对 10 组网易云域名后缀（`163.com`、`126.net`、`127.net`、`netease.com`、`163yun.com`、`126.com`、`163.cn`、`163jiasu.com`、`166cdn.com`、`ydstatic.com`）保持直连并支持开关实时还原，同时不破坏 GitHub 更新源的代理访问。
- **下载管理接口复用**：歌曲下载与下载管理必须复用既有 `NeteaseApiService`（`songPlayInfo` / `songLyric`）、`MusicStorage`（`lunote/storage`）与 `showMd3eGlassToast`，统一由 `DownloadManagerService` 编排，禁止为下载另起独立接口。
- **并发与状态一致性**：修改一起听异步请求时必须保留 `epoch` 校验与账号会话校验，防止旧房间或切换账号后的回调覆盖/锁死状态；操作被服务端拒绝或断网时，严禁在本地伪造成功状态。
- **私信邀请防误判**：私信邀请识别必须严格排除自己发出的链接，回归测试需覆盖自己发出、好友发来、同一会话双向发送三种场景。

### 平台原生与构建约束
- **Windows (MSVC)**：构建开启 `/W4 /WX`；`windows/runner/` 下的 C++ 代码必须保持纯 ASCII（注释与字符串亦然），避免代码页警告导致构建失败。原生修改必须重新编译验证，热重载不会更新 Runner。
- **Android**：包名固定为 `com.mikazsuki.playlist`；正式发布必须沿用统一签名证书并递增 `pubspec.yaml` 中的 `versionCode`（`+N`），禁止破坏覆盖升级兼容性。
- **macOS**：校验通用架构时必须将二进制文件路径放在参数之前：`lipo "$BIN" -verify_arch x86_64 arm64`。默认输出变化由 CoreAudio 经 `lunote/audio_output` 通知播放器，联调时区分系统跟随、手动指定与设备断开，验收步骤见 `docs/TESTING.md` 第 5 节。
- **Linux**：验证时需记录 `XDG_SESSION_TYPE`（区分 X11 与 Wayland），WSLg 基础启动不可替代真机桌面环境验收。

### 发版与官网运维
- **版本三处同步**：发版前必须同步 `pubspec.yaml`（`version: X.Y.Z+N`）、`lib/common/app_update_service.dart`（`currentVersion`）与 `release-notes/vX.Y.Z.md`。
- **发版同步更新文档**：每次正式发版时，必须顺带同步本版本新增特性、模块、接口与测试变动至 `README.md`、`AGENTS.md` 以及 `docs/` 下的相关开发文档（`ARCHITECTURE.md`、`INTERFACES.md`、`MOTION_DESIGN_SYSTEM.md`、`TESTING.md` 等），一并纳入发版提交，避免文档与代码漂移。
- **仓库链接校验**：`.github/workflows/build.yml` 的 `verify` 与 `release` 任务会强制校验 `app_update_service.dart` 与 `website/index.html` 中的仓库地址与 `$GITHUB_REPOSITORY` 一致。
- **官网原子部署**：更新线上静态页或反代配置前必须先备份原文件，验证配置合法后再原子替换并校验双域名（`music.mikazsuki.top` 与 `mikazsuki.top/music/`）。
- **`[skip ci]` 规范**：仅纯文档提交可附加 `[skip ci]`；任何代码改动或正式发版提交禁止附加 `[skip ci]`。

## 4. 本地验证命令

提交 PR 前，请根据改动范围运行对应检查（完整测试索引见 [`docs/TESTING.md`](docs/TESTING.md)）：

```powershell
# 静态分析（无 error / warning）
dart analyze lib test

# Flutter 全量单元与组件测试
flutter test --no-pub --concurrency=2

# 官网下载逻辑测试（改动 website/ 时必跑）
node --test test/website.test.cjs

# 检查空白符与换行问题
git diff --check
```

常用定向测试：

- 播放地址解析、失败重试与音频输出设备切换：`flutter test test/playback_link_test.dart test/playback_health_test.dart test/platform_channels_test.dart`
- 全局物理动画系统：`flutter test test/motion_system_test.dart`
- 液态玻璃与滑条 / 底栏放大进度条：`flutter test test/liquid_glass_control_test.dart test/md3e_components_test.dart test/dock_progress_scrubber_test.dart`
- 播放页布局与歌词动效 / 配色 / 逐字同步：`flutter test test/player_keys_test.dart test/apple_stream_test.dart test/apple_now_playing_test.dart test/desktop_lyrics_color_test.dart test/desktop_lyrics_progress_test.dart`
- 多人一起听与私信邀请：`flutter test test/together_sync_test.dart test/listen_inbox_test.dart test/invite_monitor_test.dart`
- 皮肤系统与 OBS 直播歌词：`flutter test test/skin_system_test.dart test/obs_overlay_test.dart`
- 通道、代理直连、下载管理与 Windows 持久化：`flutter test test/platform_channels_test.dart test/direct_network_test.dart test/download_manager_test.dart test/windows_preferences_test.dart test/playback_session_store_test.dart`
- 更新与下载源切换：`flutter test test/download_source_test.dart test/linux_update_test.dart`

## 5. 分支、Commit 与 PR 要求

- 始终从最新的 `main` 分支拉取特性/修复分支（如 `feat/<topic>`、`fix/<topic>`、`docs/<topic>`）。
- **Commit 规范**：采用 `<type>(<scope>): <description>` 格式（参见 [`.gitmessage`](.gitmessage)），常用 `type` 包括 `feat`、`fix`、`ui`、`refactor`、`perf`、`test`、`docs`、`chore`；仅纯文档提交可附加 `[skip ci]`。
- 优先补充能复现问题的最小自动化用例，再实施修复。
- 提交 PR 时完整填写 [`.github/PULL_REQUEST_TEMPLATE.md`](.github/PULL_REQUEST_TEMPLATE.md)，详见 [`CONTRIBUTING.md`](CONTRIBUTING.md)。
