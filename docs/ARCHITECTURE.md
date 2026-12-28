# 月律（Lunote）系统架构文档

本文档面向参与 `Jvluoyeah/mkzmusic` 仓库的开发者与维护者，阐述月律的整体分层架构、启动流程、状态管理边界、网络直连设计以及液态玻璃与皮肤渲染管线。

> 配套文档：[开发与评审规范](DEVELOPMENT_STANDARDS.md) · [全量接口与原生通道手册](INTERFACES.md) · [全局动画系统](MOTION_DESIGN_SYSTEM.md) · [皮肤规范](SKIN_SPEC.md) · [依赖清单](DEPENDENCIES.md) · [构建与发版指南](BUILD_AND_RELEASE.md) · [测试指南](TESTING.md)

---

## 1. 目录与分层边界

```text
lib/
├── main.dart                     # 启动编排、代理直连覆盖、根部 ProviderScope 与 _AppLiveScopes
├── splash.dart                   # 启动过渡页
├── core/
│   └── motion/                   # 统一物理动画抽象层（唯一允许导入 flutter_physics 的目录）
├── common/                       # 领域服务与基础设施层（严禁反向依赖 lib/pages/ 或 UI 组件）
│   ├── platform_channels.dart    # 全量 8 条原生 MethodChannel 统一契约
│   ├── netease_network.dart      # 10 组网易云直连域名表、CDN 请求头、GitHub 代理优先判定
│   ├── direct_network_service.dart # 四端代理直连开关、Android VPN 状态与 GitHub 路由让渡
│   ├── download_manager_service.dart # 统一歌曲下载队列、实时进度、历史持久化与目录扫描
│   ├── lyric_line.dart           # 歌词时间轴数据模型（LyricLine / LyricWord / lyricIndexAt）
│   ├── netease_api_service.dart  # 纯 Dart WEAPI/EAPI 网易云服务（part: listen_friends.dart）
│   ├── netease_crypto.dart       # AES-CBC / RSA / MD5 协议加解密
│   ├── mikazsuki_music_handler.dart # 跨端音频播放调度（Android: just_audio / 桌面: media_kit；含 macOS CoreAudio 兼容参数、静默 AO 分级回退、macOS 原生引擎切换、桌面输出设备选择、提前 EOF 恢复与手动 reloadCurrent）
│   ├── listen_together_service.dart # 双人/多人一起听状态机（epoch 并发守卫、全量待播分页、自推删除 operate=7 与推送人解析）
│   ├── together_protocol.dart    # 房间曲目、播放进度与时钟模型
│   ├── together_invite.dart      # 邀请链接解析与安全短链跳转展开
│   ├── invite_monitor.dart       # 前台私信邀请防抖与退避轮询器
│   ├── desktop_lyrics_service.dart # 四端桌面/任务栏/菜单栏/悬浮歌词调度（含竖排英数混排分段与 Windows 任务栏双层/单层翻译状态）
│   ├── android_media_lyrics.dart # Android 锁屏与流体云歌词（CompositeAudioHandler）
│   ├── lyric_look.dart           # Android / macOS 悬浮与菜单栏歌词外观配置
│   ├── obs_overlay_service.dart  # 桌面端 OBS 本机 HTTP/SSE 直播歌词服务
│   ├── app_update_service.dart   # 应用内更新检查、Android 本机 ABI 自动匹配分架构 APK、多源测速下载、SHA-256 校验与强制更新指令
│   ├── update_mirror_speed.dart  # 128 KB Range 镜像测速器
│   ├── linux_update.dart         # Linux 包类型识别与 AppImage 原子替换
│   ├── theme_settings.dart       # 外观、色板、液态玻璃、桌面歌词设置（appearanceProvider）
│   ├── skin_model.dart           # 皮肤 Schema v1 解析与安全路径校验
│   ├── skin_service.dart         # 本地皮肤扫描、导入与回退（skinProvider）
│   ├── skin_store_service.dart   # 线上皮肤商店拉取、上传、更新与下架
│   ├── apple_options.dart        # Apple 沉浸播放页细粒度选项（appleOptionsProvider）
│   ├── music_storage.dart        # 跨端下载目录、SAF/Bookmark 与缓存清理
│   ├── player_keys.dart          # 应用内与 Windows 全局快捷键、光效与歌词动效开关
│   ├── windows_tray.dart         # Windows / Linux 系统托盘桥接
│   ├── windows_preferences.dart  # Windows 跨进程加锁原子 JSON 配置存储与备份迁移
│   ├── playback_session_store.dart # 播放队列与续播进度原子持久化
│   ├── audio_fader.dart / fm_buffer.dart / playback_health.dart / app_name.dart # 音量淡入淡出与静音记忆 MuteMemory / 私人 FM 缓冲 / 播放健康自愈 / 应用名
│   └── values/                   # AppImages、AppTheme（带缓存的主题构建器）
├── router/                       # GoRouter 配置（app_router.dart / app_pages.dart / router.dart）
├── pages/                        # 业务页面与页面级 Provider（含下载管理 download_manager_page.dart）
└── widgets/                      # 可复用 UI 组件（液态玻璃、更新弹窗 update_dialog.dart、底栏局部放大进度条 dock_progress_scrubber.dart、桌面歌词配色器 lyric_color_picker.dart、播放弹窗、重载音频按钮与歌单菜单等）
```

### 核心依赖方向约束

1. `lib/core/motion/` 是**唯一**允许直接导入 `package:flutter_physics` 的目录；业务层统一从 `package:mikazsukis_playlist/core/motion/motion.dart` 导入。
2. `lib/common/` 不得反向依赖 `lib/pages/`，核心数据模型与网络常量（`lyric_line.dart`、`netease_network.dart`、`platform_channels.dart`、`download_manager_service.dart`、`direct_network_service.dart`）下沉至 `lib/common/`。
3. 四端原生实现（`android/`、`windows/`、`macos/`、`linux/`）仅通过 `lib/common/platform_channels.dart` 中声明的 8 条 `MethodChannel` 与 Dart 层通信。

---

## 2. 应用启动时序（`lib/main.dart`）

```mermaid
flowchart TD
  A["WidgetsFlutterBinding & LiquidGlassWidgets.initialize()"] --> B["Windows: WindowsPreferences.install()"]
  B --> C["注册全局 FlutterError / PlatformDispatcher 兜底"]
  C --> D["HttpOverrides.global = _NeteaseHttpOverrides() & DirectNetworkService().init()"]
  D --> E["MediaKit.ensureInitialized()"]
  E --> F["并行/顺序加载 Appearance, Motion, AppleOptions, Skin"]
  F --> G["initWindow() (桌面窗口配置 / Android 高刷)"]
  G --> H["playerKeys.init() & NeteaseApiService().init()"]
  H --> I["initMedia(): AudioService.init + MikazsukiMusicHandler().init()"]
  I --> J["DesktopLyricsService().start() & ObsOverlayService().init()"]
  J --> K["runApp(ProviderScope(child: MyApp())) & MusicStorage.maintain()"]
```

- **高频更新隔离（`_AppLiveScopes`）**：`MaterialApp.router` 外层仅监听主题色板、皮肤与明暗模式；将 `motionProvider`（动效配置）与 `liquidGlassTint`（连续滑条值）下沉到 `MaterialApp.builder` 内部的 `_AppLiveScopes`，确保拖动液态玻璃滑条或切换动效预设时**不会重建 `MaterialApp` 或重新计算 `ThemeData`**。

---

## 3. 状态管理与导航架构

### 状态管理规范（纯 Riverpod 3，无代码生成）

项目统一使用手写 Riverpod 3 Provider（已移除 `riverpod_annotation` / `build_runner` 与历史 `.g.dart`），并按职责划分为两类：

| 类型 | 典型实例 | 适用场景 |
| :--- | :--- | :--- |
| **Riverpod Provider** | `appearanceProvider`、`skinProvider`、`motionProvider`、`appleOptionsProvider`、`listenTogetherProvider`、`likedSongsProvider`、`routerProvider`、`mediaItemProvider`、`playbackStateProvider`、`dynamicColorProvider` | 驱动 UI 响应式重建，结合 `.select()` 精确收敛局部刷新范围 |
| **核心领域单例 / `ValueNotifier` / `ChangeNotifier`** | `MikazsukiMusicHandler`、`NeteaseApiService`（含 `sessionRevision`、`audioLevelNotifier`）、`DirectNetworkService`、`DownloadManagerService`、`DesktopLyricsService`、`ObsOverlayService`、`PlayerKeys`、`lyricLook`、`trayEnabled`、`systemLyricsEnabled` | 跨页面、跨原生回调、长生命周期音频/网络/下载队列/本地服务器引擎 |

> **性能红线**：`playbackStateProvider` 内置 `.distinct()` 过滤，仅在播放态、循环/随机/骰子模式、队列下标或处理态变化时发射事件；高频播放进度与缓冲一律走 `MikazsukiMusicHandler.positionStream` / `durationStream`，严禁在页面外壳直接监听整块播放流。

### 路由结构（`lib/router/`）

| 路径常量 | 路径 | 容器层级 | 携带参数 (`state.extra`) | 说明 |
| :--- | :--- | :--- | :--- | :--- |
| `AppRouter.splash` | `/splash` | Root | 无 | 初始路由，加载完成后切换至首页 |
| `AppRouter.home` | `/` | Shell (`MainPage`) | 无 | 发现页（私人雷达、推荐歌单、热门歌手、私人 FM） |
| `AppRouter.search` | `/search` | Shell | `String?`（初始搜索词） | 综合搜索（歌曲/歌单/专辑/歌手/MV） |
| `AppRouter.playlist` | `/playlist` | Shell | `int`（歌单 ID，带类型兜底） | 歌单详情与歌单内搜索 |
| `AppRouter.user` | `/user` | Shell | 无 | 个人音乐库、自建/收藏歌单、云盘与本地曲库入口 |
| `AppRouter.together` | `/together` | Shell | 无 | 双人 / 多人一起听房间与好友邀请 |
| `AppRouter.setting` | `/setting` | Shell | 无 | 全部外观、液态玻璃、动效、歌词、存储、代理与更新设置 |
| `AppRouter.play` | `/play` | 桌面 Shell / 移动 Root | 无 | 沉浸式播放页（`DesktopPlayPage`，弹簧上滑与手势下拉收起） |
| `AppRouter.login` | `/login` | Root | 无 | 二维码 / 短信 / Cookie 登录 |
| `AppRouter.mv` | `/mv` | Root | `int`（MV ID，带类型兜底） | `media_kit_video` MV 播放器 |

次级子页（`LocalMusic`、`DownloadManagerPage`、`CloudDrivePage`、`ObsOverlayPage`、歌手/专辑详情页）以命令式 `Navigator.push` 压栈展示。

---

## 4. 代理环境下网易云四端直连架构

为避免系统代理或 VPN 工具（如 Clash / FlClash）导致音频流卡顿、消耗代理流量或封面加载缓慢，同时**保持 GitHub / 官网更新源正常走代理**，全端共享同一组 10 个网易云域名后缀（`163.com`、`126.net`、`127.net`、`netease.com`、`163yun.com`、`126.com`、`163.cn`、`163jiasu.com`、`166cdn.com`、`ydstatic.com`）并通过 `DirectNetworkService` 与 `lunote/network` 通道联动：

1. **Dart HTTP 层**：`lib/main.dart` 注册 `_NeteaseHttpOverrides`，当 `DirectNetworkService().directBypassEnabled` 开启且命中 `isDirectNeteaseHost()` 时返回 `'DIRECT'`，其余走系统环境代理。
2. **Android 物理网络 + JVM 层**：`LunoteApplication.kt` + `DirectNetworkController.kt` 在应用启动（含后台音频服务拉起）时即安装抗覆盖的 `DirectNeteaseProxySelector`，并监听 `ConnectivityManager` 在系统 VPN 活跃且允许绕过时通过 `bindProcessToNetwork(physicalNetwork)` 直连物理网卡；检查/下载 GitHub 更新回退时由 `DirectNetworkService().withSystemRouting(...)` 临时引用计数让渡回系统路由。
3. **Windows / macOS / Linux 进程环境层**：
   - Windows（`windows/runner/direct_network.h` + `main.cpp` + `flutter_window.cpp`）：同步写入 `SetEnvironmentVariableA` 与 `_putenv_s`；
   - macOS（`macos/Runner/AppDelegate.swift` + `MainFlutterWindow.swift`）：在 `applicationWillFinishLaunching` 通过 `setenv` 注入；
   - Linux（`linux/runner/direct_network.h` + `main.cc` + `my_application.cc`）：在 `main()` 早期通过 `setenv` 注入。
   - 三端均保存进程启动前的原始 `NO_PROXY` / `no_proxy`，响应 `lunote/network` 的 `setDirectBypass(bool)` 实时启用直连或还原原始代理环境变量（覆盖 `libmpv`/FFmpeg 与 Dart）。
4. **桌面虚拟网卡（TUN）边界**：桌面操作系统未提供非特权进程级 VPN 绕过接口，若用户开启代理软件的全局虚拟网卡接管，需在代理软件规则中放行网易云域名或进程。

播放地址查询由 `NeteaseApiService.songPlayInfo` 统一处理。单次查询总预算为 18 秒，连接失败时内置服务改用另一个网易云官方域名重试一次，自定义服务只在原地址重试。缺少可用音源时尝试标准音质及旧版接口，登录失效或服务明确拒绝时直接返回失败原因。切换账号或服务后丢弃旧结果。

---

## 5. 主题、皮肤与液态玻璃渲染栈

```text
AppTheme.buildLight / buildDark (缓存 ThemeData + AppSkinTheme 扩展)
  └── LiquidGlassWidgets.wrap (按 LiquidGlassLevel 选 ios26 / ios27 折射参数)
        └── MaterialApp.router
              └── _AppLiveScopes (MotionTheme + Md3eGlassScope[level, tint])
                    └── _SkinBackdropShell (全局皮肤背景图 + 模糊 + 压暗遮罩)
                          └── MainPage (侧边栏 / 悬浮胶囊底栏 / 迷你播放条 / 页面内容)
```

- `Md3eLiquidGlass` 内外层、悬浮底栏与连续波浪进度条均保留 `RepaintBoundary` 隔离。
- `showMd3eGlassToast` 通过 `getInheritedWidgetOfExactType<Md3eGlassScope>()` 非响应式读取玻璃档位，确保弹窗提示不引起宿主页面重建。
- Android 播放页采用 `AndroidLoadControl` 缓冲滞回参数 + 30 秒非阻塞续播快照 + `buildAppleNowPlayingTheme` 静态缓存，确保高刷新率设备稳定流畅。
