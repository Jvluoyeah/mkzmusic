# 月律（Lunote）全量接口与协议规范

本文档汇总月律全部 **跨端原生平台通道（MethodChannel）**、**本地 HTTP/SSE 服务接口**、**官网与商店 HTTP 契约** 以及 **核心持久化配置键规范**，作为四端原生与 Flutter 侧协作的唯一事实来源。

---

## 1. 原生平台通道（`lib/common/platform_channels.dart`）

项目共维护 **8 条** `MethodChannel`（无 `EventChannel` / `BasicMessageChannel`）。所有通道名、方法名与动作名均集中在 [`lib/common/platform_channels.dart`](../lib/common/platform_channels.dart) 声明，线协议名称保持长期向后兼容。

### 1.1 `mikazsuki/desktop_lyrics` — 桌面 / 任务栏 / 菜单栏 / 悬浮歌词

- **Dart 侧调用方**：[`DesktopLyricsService`](../lib/common/desktop_lyrics_service.dart)
- **原生实现**：
  - Windows：[`windows/runner/flutter_window.cpp`](../windows/runner/flutter_window.cpp) + [`desktop_lyrics_overlay.cpp`](../windows/runner/desktop_lyrics_overlay.cpp)
  - Android：[`android/.../FloatingLyrics.kt`](../android/app/src/main/kotlin/com/mikazsuki/playlist/FloatingLyrics.kt)
  - macOS：[`macos/Runner/MainFlutterWindow.swift`](../macos/Runner/MainFlutterWindow.swift)
  - Linux：[`linux/runner/desktop_lyrics_overlay.cc`](../linux/runner/desktop_lyrics_overlay.cc)

| 方向 | 方法名 | 参数 | 返回值 | Win | Mac | Linux | Android | 说明 |
| :---: | :--- | :--- | :--- | :---: | :---: | :---: | :---: | :--- |
| D→N | `capabilities` | `null` | `Map{supported: bool, backend: 'x11'\|'wayland'\|'none'}` | — | — | ✅ | — | 探测 Linux 桌面环境是否支持悬浮歌词 |
| D→N | `listFonts` | `null` | `List<String>` | ✅ | ✅ | Stub(`[]`) | ✅ | 枚举系统字体（Linux 改用 `fc-list` 命令获取） |
| D→N | `pickFont` | `String`（当前字体名） | `String?` | — | — | ✅ | — | 打开 GTK 系统字体选择器 |
| D→N | `permission` | `null` | `bool` | — | — | — | ✅ | 检查并请求 Android `SYSTEM_ALERT_WINDOW` 悬浮窗权限 |
| D→N | `show` | `null` | `void` | ✅ | No-op | ✅ | No-op | 显示桌面歌词窗口（Android/macOS 在首次 `update` 时自动展示） |
| D→N | `hide` | `null` | `void` | ✅ | ✅ | ✅ | ✅ | 隐藏并释放悬浮/任务栏/菜单栏歌词 |
| D→N | `update` | `Map<String, dynamic>`（见下表） | `void` | ✅ | ✅ | ✅ | ✅ | 推送歌词文本、译文、进度、模式与样式 |
| D→N | `setPosition` | `Map{x?, y?, vx?, vy?, taskbarX?: int}` | `void` | ✅ | No-op | ✅ (`x,y,vx,vy`) | No-op | 恢复横排、竖排及任务栏坐标 |
| D→N | `getPosition` | `null` | `Map{x?, y?, vx?, vy?, taskbarX?: int}?` | ✅ | `null` | ✅ | `null` | 读取当前坐标用于退出前持久化 |
| D→N | `resetPosition` | `null` | `void` | — | ✅ | ✅ | ✅ | 重置悬浮窗/菜单栏位置至默认值 |
| N→D | `onAction` | `String` | `void` | ✅ | ✅ | ✅ | — | 原生浮层交互回调：`prev`、`toggle`、`next`、`toggleMode`、`menuTranslation`（macOS）、`lock`、`close`、`moved` |

**`update` 载荷字段约定**：
- **基础字段**：`text` (`String`)、`translation` (`String`)、`mode` (`'floating' | 'taskbar' | 'vertical'`)、`showTranslation` (`bool`)、`locked` (`bool`)、`playing` (`bool`)、`progress` (`double`, `0.0..1.0`)、`fontSize` (`double`)、`taskbarFontPercent` (`int`, `30..60`)、`taskbarStackedTranslation` (`bool`，Windows 任务栏模式下 `false` 为同一层并排、`true` 为原文上层/译文下层双行叠排)、`widthPercent` (`int`, `0..100`)、`crossSize` (`int`, `0..360`)、`font` (`String`)、`outline` (`int` ARGB，Windows 同时兼容 `int32_t`/`int64_t`)、`accentColor` (`int` ARGB)。
- **桌面歌词配色与渐变字段**：`playedStart` (`int` ARGB)、`playedEnd` (`int` ARGB；与 `playedStart` 相等时绘制纯色，不等时绘制双色线性渐变)、`unplayedStart` (`int` ARGB)、`unplayedEnd` (`int` ARGB)、`gradientVertical` (`bool`，`true` 为上下渐变、`false` 为左右渐变)、`customLyricColors` (`bool`，标识当前使用独立桌面歌词配色方案而非跟随主题)。
- **Android / macOS 扩展外观字段**（由 `lyricLook.values(...)` 合并）：`ink`、`paper`、`opacity`、`radius`、`bold`、`align`、`notify`（Android）。

---

### 1.2 `mikazsuki/tray` — 桌面系统托盘（Windows / Linux）

- **Dart 侧封装**：[`lib/common/windows_tray.dart`](../lib/common/windows_tray.dart)（`configureTray`、`showWindowsTrayMenu`、`updateLinuxTrayMenu`、`quitTray`）与 `MainPage` 回调注册。
- **原生实现**：Windows [`flutter_window.cpp`](../windows/runner/flutter_window.cpp)、Linux [`tray_manager.cc`](../linux/runner/tray_manager.cc)。

| 方向 | 方法名 | 参数 | 返回值 | Win | Linux | 说明 |
| :---: | :--- | :--- | :--- | :---: | :---: | :--- |
| D→N | `enable` | `bool` | `bool` | ✅ | ✅ | 开启或关闭托盘常驻，返回是否成功 |
| D→N | `menu` | `List<String>`（空串为分隔线） | `int`（选中下标或 `-1`） | ✅ | — | Windows 拉取模式：弹出 Win32 托盘右键菜单 |
| D→N | `updateMenu` | `List<Map{label: String, action: String}>` | `void` | — | ✅ | Linux 推送模式：更新 `libayatana-appindicator-glib` 菜单项 |
| D→N | `setWindowTheme` | `'dark' \| 'light' \| 'system'` | `void` | — | ✅ | Linux GTK3 同步 `gtk-application-prefer-dark-theme`，使 GNOME `GtkHeaderBar` 跟随应用深浅色 |
| D→N | `quit` | `null` | `void` | ✅ | ✅ | 移除托盘图标并安全退出进程 |
| N→D | `requestMenu` | `null` | `void` | ✅ | — | Windows 右键点击托盘图标时请求 Dart 构造菜单 |
| N→D | `onAction` | `String` | `void` | — | ✅ | Linux 点击托盘菜单/恢复窗口回调：`restored`、`show`、`previous`、`play`、`next`、`like`、`loop`、`mini`、`screen`、`lyrics`、`settings`、`quit` |

---

### 1.3 `mikazsuki/player_keys` — 全局快捷键与媒体键（Windows / macOS）

- **Dart 侧**：[`PlayerKeys`](../lib/common/player_keys.dart)（独立管理 `ShortcutScope.inApp` 程序内开关 `keys.localEnabled` 与 `ShortcutScope.global` 全局开关 `keys.enabled`）
- **原生实现**：Windows [`flutter_window.cpp`](../windows/runner/flutter_window.cpp)（Win32 `RegisterHotKey` + 硬件媒体键）、macOS [`MainFlutterWindow.swift`](../macos/Runner/MainFlutterWindow.swift)（Carbon `RegisterEventHotKey`）

| 方向 | 方法名 | 参数 | 返回值 | Windows | macOS | 说明 |
| :---: | :--- | :--- | :--- | :---: | :---: | :--- |
| D→N | `replace` | `Map<String, int>`（槽位 ID → 打包的修饰键与虚拟键码） | `List<String>`（注册冲突的槽位列表） | ✅ | ✅ | 全量替换已注册的全局热键（Windows 另含硬件媒体键） |
| N→D | `pressed` | `String`（槽位 ID、`'stop'` 或 `'media.<action>'`） | `void` | ✅ | ✅ | 触发对应播放控制或窗口模式动作 |

---

### 1.4 `lunote/storage` — 跨端下载目录与文件导出（Android / macOS）

- **Dart 侧封装**：[`MusicStorage`](../lib/common/music_storage.dart)（`pick`、`display`、`exportToTree`、`programBytes`）
- **原生实现**：Android [`MainActivity.kt`](../android/app/src/main/kotlin/com/mikazsuki/playlist/MainActivity.kt)、macOS [`MainFlutterWindow.swift`](../macos/Runner/MainFlutterWindow.swift)

| 方向 | 方法名 | 参数 | 返回值 | Android | macOS | 说明 |
| :---: | :--- | :--- | :--- | :---: | :---: | :--- |
| D→N | `pick` | `null` | `String?` | ✅ (SAF Tree URI) | ✅ (Base64 Bookmark) | 调起系统目录选择器并持久化访问授权 |
| D→N | `resolve` | `String` (Bookmark) | `String?` (POSIX 路径) | — | ✅ | 解析 macOS Security-Scoped Bookmark |
| D→N | `appSize` | `null` | `int` (字节) | ✅ | — | 统计 Android 安装包与原生库占用空间 |
| D→N | `export` | `Map{tree: String, group: String, path: String}` | `void` | ✅ | — | 将临时下载的音频/歌词文件导出至用户选定 SAF 目录 |

---

### 1.5 `lunote/session_level` — Windows 音频会话律动峰值

- **Dart 侧**：[`AppleFluidBackdrop`](../lib/widgets/apple_now_playing_backdrop.dart)
- **原生实现**：Windows [`flutter_window.cpp`](../windows/runner/flutter_window.cpp) + [`session_level.h`](../windows/runner/session_level.h)（WASAPI `IAudioMeterInformation`）

| 方向 | 方法名 | 参数 | 返回值 | 说明 |
| :---: | :--- | :--- | :--- | :--- |
| D→N | `peak` | `null` | `double` (`0.0..1.0`) | 读取当前进程音频会话的实时峰值电平，用于背景随音乐律动 |

---

### 1.6 `com.mikazsuki.playlist/updater` — Android 浏览器打开与应用内安装

- **Dart 侧**：[`AppUpdateService`](../lib/common/app_update_service.dart)
- **原生实现**：Android [`MainActivity.kt`](../android/app/src/main/kotlin/com/mikazsuki/playlist/MainActivity.kt)

| 方向 | 方法名 | 参数 | 返回值 | 说明 |
| :---: | :--- | :--- | :--- | :--- |
| D→N | `openUrl` | `Map{url: String}` | `bool` | 使用系统浏览器打开已校验的 HTTP(S) 链接 |
| D→N | `installApk` | `Map{path: String}` | `String` | 通过 `FileProvider` 拉起系统安装器；返回 `'launched'`、`'need_permission'`、`'missing_file'`、`'invalid_path'`、`'permission_error'` 或 `'launch_failed'` |
| D→N | `supportedAbis` | `null` | `List<String>` | 按系统优先级返回当前 Android 设备的 `Build.SUPPORTED_ABIS`（如 `["arm64-v8a", "armeabi-v7a"]`），用于应用内更新自动匹配对应架构 APK |

---

### 1.7 `lunote/network` — 跨端网易云直连与代理/VPN 绕过控制

- **Dart 侧封装**：[`DirectNetworkService`](../lib/common/direct_network_service.dart)
- **原生实现**：
  - Android：[`LunoteApplication.kt`](../android/app/src/main/kotlin/com/mikazsuki/playlist/LunoteApplication.kt) + [`DirectNetworkController.kt`](../android/app/src/main/kotlin/com/mikazsuki/playlist/DirectNetworkController.kt) + [`MainActivity.kt`](../android/app/src/main/kotlin/com/mikazsuki/playlist/MainActivity.kt)
  - Windows：[`windows/runner/direct_network.h`](../windows/runner/direct_network.h) + [`main.cpp`](../windows/runner/main.cpp) + [`flutter_window.cpp`](../windows/runner/flutter_window.cpp)
  - macOS：[`macos/Runner/AppDelegate.swift`](../macos/Runner/AppDelegate.swift) + [`MainFlutterWindow.swift`](../macos/Runner/MainFlutterWindow.swift)
  - Linux：[`linux/runner/direct_network.h`](../linux/runner/direct_network.h) + [`main.cc`](../linux/runner/main.cc) + [`my_application.cc`](../linux/runner/my_application.cc)

| 方向 | 方法名 | 参数 | 返回值 | Win | Mac | Linux | Android | 说明 |
| :---: | :--- | :--- | :--- | :---: | :---: | :---: | :---: | :--- |
| D→N | `setDirectBypass` | `bool` | Android 返回状态 Map，桌面端返回 `null` | ✅ | ✅ | ✅ | ✅ | Android 开关 `ProxySelector` 与物理网卡绑定；桌面端动态写入或还原进程 `NO_PROXY`/`no_proxy`（覆盖 libmpv 与 Dart） |
| D→N | `getStatus` | `null` | `Map{enabled, vpnActive, vpnBypassed, vpnBypassBlocked, physicalTransport}` | — | — | — | ✅ | 查询当前 Android VPN 检测状态、绕过是否生效以及物理网络类型 |
| D→N | `beginSystemRoute` | `null` | `void` | — | — | — | ✅ | 引用计数暂停物理网卡绑定，允许 GitHub 更新回退请求走系统 VPN |
| D→N | `endSystemRoute` | `null` | `void` | — | — | — | ✅ | 减少引用计数并在归零后恢复物理网卡直连 |

### 1.8 `lunote/audio_output` — macOS 默认输出设备

| 方向 | 方法名 | 参数 | 返回值 | Win | Mac | Linux | Android | 说明 |
| :---: | :--- | :--- | :--- | :---: | :---: | :---: | :---: | :--- |
| N→D | `defaultOutputChanged` | `null` | `void` | — | ✅ | — | — | CoreAudio 的默认播放设备已变化 |

[`AudioOutputObserver`](../macos/Runner/MainFlutterWindow.swift) 在主队列通知 [`MikazsukiMusicHandler`](../lib/common/mikazsuki_music_handler.dart)。使用 media_kit 时，播放器合并 600 ms 内的设备列表变化与默认输出通知。自动模式重新绑定系统输出，手动指定的设备仍在线时保留选择。系统原生引擎自行跟随默认输出。

### 1.9 Linux 系统媒体会话（MPRIS）

[`LinuxMpris`](../lib/common/linux_mpris.dart) 复用 `audio_service_mpris` 的 D-Bus 接口，在会话总线上注册 `org.mpris.MediaPlayer2.com.mikazsuki.playlist.instance<PID>`，对象路径为 `/org/mpris/MediaPlayer2`。Linux 直接连接播放器，避免重复注册。会话总线不可用时仍可在应用内播放。

- `Seek` 按微秒相对当前进度跳转，早于开头则回到起点，超过已知时长则请求下一首。`SetPosition` 忽略上一首的定位请求。跳转成功后发送 `Seeked`。
- `Volume` 在系统的 0–1 与播放器的 0–100 之间换算。写入复用播放器的音量保存和静音记忆逻辑，应用内调整会发送 `PropertiesChanged`。

---

## 2. 本机 HTTP / SSE 接口（OBS 直播歌词组件）

由 [`ObsOverlayService`](../lib/common/obs_overlay_service.dart) 在桌面端启动，**仅绑定 `127.0.0.1:<port>`**（默认端口 `23338`，可在设置中调整）。

| 路由 | 方法 | Content-Type | 说明 |
| :--- | :--- | :--- | :--- |
| `/` 或 `/index.html` | `GET` | `text/html; charset=utf-8` | 返回自包含的透明背景 OBS 浏览器源页面（支持 5 套主题样式） |
| `/state` | `GET` | `application/json` | 返回 `{ "track": ObsTrackSnapshot, "settings": ObsOverlaySettings }` |
| `/events` | `GET` | `text/event-stream` | SSE 长连接；连接后立即推送初始快照，随后实时推送切歌、进度与样式变更 |
| `/cover` | `GET` | `image/*` | 代理当前曲目封面（本地文件直接读取，远端通过 `Dio` 附带 `kNeteaseMediaHeaders` 获取并内存缓存） |

---

## 3. 官网、更新源与线上皮肤商店 HTTP 契约

主域名 `https://music.mikazsuki.top` 与备用入口 `https://mikazsuki.top/music/` 共享同一套后端反代接口。

### 3.1 应用更新与下载镜像（[`AppUpdateService`](../lib/common/app_update_service.dart) & [`website/index.html`](../website/index.html)）

| 路径 | 方法 | 用途与回退顺序 |
| :--- | :--- | :--- |
| `/api/releases` | `GET` | 缓存的 GitHub Releases 列表（兼容 GitHub REST Schema）；失败后自动回退至备用域名与 `https://api.github.com/repos/Jvluoyeah/mkzmusic/releases?per_page=10` |
| `/gh-dl/<tag>/<asset>` | `GET`（支持 `Range`） | 官网主/备镜像加速下载代理；客户端 `UpdateMirrorSpeed` 通过 128 KB Range 探针测速选源 |
| `https://gh-proxy.org/<url>` / `https://gh-proxy.com/<url>` | `GET`（支持 `Range` 与 CORS） | 第三方加速镜像；客户端仅当 Release 资产具备合法 `sha256:` 摘要时允许启用，官网同时提供 6 档渠道（`自动测速` / `官网主镜像` / `官网备用镜像` / `GH-Proxy · org` / `GH-Proxy · com` / `GitHub 原版`）并发测速自动选优（优先 64 KB CORS Range 吞吐实测，非跨域跳转源降级为 `HEAD no-cors` 延迟探测，失败安全回退 `./gh-dl/`） |

**Android 分架构资产匹配约定**：
- Release 同时提供 `MikazsukisPlaylist-android.apk`（Universal）以及 `MikazsukisPlaylist-android_arm64-v8a.apk`、`MikazsukisPlaylist-android_armeabi-v7a.apk`、`MikazsukisPlaylist-android_x86_64.apk`（共享同一 `versionCode`，且因 ASCII `.` < `_` 保证通用包在 GitHub Releases 字母序中排首以兼容 `<= 1.3.9` 旧客户端）。
- 客户端 `AppUpdateService` 启动更新检查时通过 `UpdaterChannel.supportedAbis` 读取 `Build.SUPPORTED_ABIS`（异常时回退解析 `Platform.version`），按优先级精确匹配对应架构包，未命中时回退至 Universal 包；官网 Android 卡片同步提供架构下拉选择器（默认结合 UA 识别，不确定时安全默认 Universal）。

**更新说明内置控制指令**（位于 `release-notes/vX.Y.Z.md` 的 HTML 注释中，界面与官网展示前自动剥离）：
- `<!-- force-update -->`：强制所有低于该版本的客户端升级。
- `<!-- force-update-from: X.Y.Z -->`：仅强制版本号 `<= X.Y.Z` 的客户端升级。

### 3.2 线上皮肤商店（[`SkinStoreService`](../lib/common/skin_store_service.dart)）

基准地址统一复用 `AppUpdateService.releasePageUrl` 与 `AppUpdateService.fallbackReleasePageUrl`：

| 路径 | 方法 | 鉴权 / 载荷 | 返回说明 |
| :--- | :--- | :--- | :--- |
| `/api/skins` | `GET` | 无 | `{ "skins": RemoteSkinItem[] }` 线上皮肤目录 |
| `/api/skins` | `POST` | JSON `{ manifest, backgroundBase64? }` | 上传新皮肤，返回 `{ skin, manageToken }`（设备自动持久化该皮肤的管理凭证） |
| `/api/skins/<id>/manifest` | `GET` | 无 | 获取指定皮肤的原始 `skin.json` |
| `/api/skins/<id>/download` | `POST` | 无 | 上报下载计数 |
| `/api/skins/<id>` | `PUT` | Header `X-Manage-Token` | 更新已发布皮肤（若返回 `404` 会自动清理失效凭证以便重新发布） |
| `/api/skins/<id>` | `DELETE` | Header `X-Manage-Token` | 从线上商店下架本人发布的皮肤 |

---

## 4. 核心领域服务与并发约定

- **网易云服务（`NeteaseApiService`）**：
  - 支持纯 Dart 内置 WEAPI/EAPI 加密直连与可选外部服务地址；所有 CDN 封面与音频请求必须附带 `kNeteaseMediaHeaders`（`Referer: https://music.163.com/` 与合规 `User-Agent`）。
  - 通过 `sessionRevision`（`ValueNotifier<int>`）驱动全应用账号切换/登出清理：`LikedSongsNotifier`、`_playInfoCache`、`ListenTogetherNotifier`、`InviteMonitor` 均监听或校验 `sessionRevision`，杜绝跨账号数据残留。
  - 通过 `audioLevelNotifier`（`ValueNotifier<String>`）实现设置页、桌面底栏与移动播放页三处音质实时同步。
- **一起听服务（`ListenTogetherNotifier`）**：
  - 每次进入/离开/切换房间递增 `_epoch`，异步回调必须校验 `epoch` 与账号有效性（`_abortIfSessionInvalid`），失败或断网严禁本地伪造成功状态。
  - 多人一起听待播队列通过 `/api/listen/together/multi/match/wait/song/list` 沿 `data.page.more/cursor` 自动全量分页拉取并按 `bizId` 去重；删除自己推送的待播歌曲通过 `/api/listen/together/multi/match/song/operate`（`operate = 7`）核实 `rcmdUid` 后调用，并在当前播放卡片与待播列表解析展示推送人（缺失时显示「系统推荐」）。
  - 私信邀请识别与互通细则见 [`docs/LISTEN_INVITE.md`](LISTEN_INVITE.md)。
- **下载管理服务（`DownloadManagerService`）**：
  - 复用既有 `NeteaseApiService`（`songPlayInfo` / `songLyric`）与 `MusicStorage`（`folder` / `display` / `exportToTree`），提供统一并发去重、实时字节进度、取消/重试、伴随 `.lrc` 歌词导出与本地下载目录自动扫描；所有下载入口（单曲菜单、歌单批量下载、音质直链弹窗、云盘下载、播放页下载）均经由 `DownloadManagerService` 与 `showMd3eGlassToast` 统一反馈。
- **跨端直连服务（`DirectNetworkService`）**：
  - 协调四端 `lunote/network` 开关与 Android `withSystemRouting(...)` 临时系统路由让渡，保证网易云直连与 GitHub 更新源回退互不冲突。

---

## 5. 本地持久化与 Windows 配置备份白名单

- **常规键值存储**：`SharedPreferences`（Windows 端由 [`WindowsPreferences`](../lib/common/windows_preferences.dart) 接管，采用 `%APPDATA%\Mikazsuki\Lunote\shared_preferences.json` + 文件锁 `settings.lock` + 原子写 + `settings.backup.json` 自动灾备）。
- **新增用户偏好键同步约束**：在任何模块新增长期用户偏好键（例如静音前音量记忆 `player_volume_before_mute`、任务栏翻译叠排 `ui_taskbar_stacked_translation`）时，必须同步将其加入 `WindowsPreferences` 的 `_strings` / `_flags` / `_integers` / `_doubles` 白名单并补充 [`test/windows_preferences_test.dart`](../test/windows_preferences_test.dart) 断言，避免在崩溃恢复或版本迁移时丢失（账号 Cookie、私密凭据与临时状态禁止进入备份白名单）。
- **独立文件与浏览器存储**：
  - 播放队列与续播进度：`<AppSupport>/playback_session.json`（[`PlaybackSessionStore`](../lib/common/playback_session_store.dart)）
  - 已下载歌曲元数据索引：`<AppSupport>/lunote_downloads.json`（[`DownloadManagerService`](../lib/common/download_manager_service.dart)，每次刷新自动与本地下载目录双向对账）
  - 本地自定义皮肤目录：`<AppSupport>/skins/`（[`SkinNotifier`](../lib/common/skin_service.dart)）
  - 官网下载渠道偏好：浏览器 `localStorage['lunote_download_channel']`（[`website/index.html`](../website/index.html)）
