# Mikazsuki's Playlist 项目交接文档

> 最后更新：2026-12-15  
> 当前开发版本：`v1.1.15+17`，已发布版本：`v1.1.15+17`

## 1.1.15 发布记录

- Windows、Android、Kubuntu 由 GitHub Actions 分批发布，macOS 通过 codex/staged-release-115 分支单独补发到同一标签。以 Release 文件列表为准。
- 官网按平台选取最近可用版本。已验证 Windows 1.1.14 能检测到更新并选择 EXE，APK 签名与上版相同。
- 多人房投票以网易云队列顺序为准。连点去重、延迟回传和曲尾同步已覆盖模拟测试，真实多人房投票、Android 悬浮窗及 Plasma Wayland 仍需实机验证。
- Windows 托盘默认关闭。取色器支持色轮、色码、应用页面与图片。

以下早期记录保留作历史参考。

---

## 1. 项目概览

**Mikazsuki's Playlist** 是一款纯 Flutter / Dart 构建的跨平台网易云音乐播放器，面向普通用户开箱即用（无需外部自建 API 服务），原生支持 **Windows**、**Android** 与 **macOS**。

| 项目信息 | 说明 |
| --- | --- |
| 应用名称 | Mikazsuki's Playlist（Windows 可执行名：`MikazsukisPlaylist.exe`） |
| Dart 包名 | `mikazsukis_playlist`（`pubspec.yaml`） |
| Android / macOS / Linux 包名 | `com.mikazsuki.playlist` |
| 当前版本 | `1.1.7+9`（`pubspec.yaml` 与 `AppUpdateService.currentVersion` 保持同步） |
| 代码仓库 | `https://github.com/Jvluoyeah/bujuan`（默认开发分支：`feature/new-ui`） |
| 官方发布页 | `https://music.mikazsuki.top`（同源备用：`https://mikazsuki.top/music/`） |
| GitHub Releases | `https://github.com/Jvluoyeah/bujuan/releases` |

---

## 2. 技术架构与核心能力

### 2.1 核心技术栈
- **UI 框架**：Flutter 3.50.1 / Dart 3.14.0、Riverpod 3、GoRouter 17、Material 3 Expressive 风格
- **双音频引擎**（`lib/common/mikazsuki_music_handler.dart`）：
  - **Android / iOS**：`just_audio`（原生 ExoPlayer / AVPlayer）+ `audio_service` + `audio_session`，原生接入系统媒体中心、锁屏封面、耳机拔出暂停、来电音频焦点与蓝牙线控
  - **Windows / macOS / Linux**：`media_kit`（libmpv）+ ffmpeg 自动断线重连（`reconnect=1,reconnect_streamed=1,reconnect_on_network_error=1`）+ 64MB 预缓冲
- **内置纯 Dart 网易云接口**（`lib/common/netease_crypto.dart`、`lib/common/netease_api_service.dart`）：
  - 完整实现 `weapi`（双层 AES-128-CBC + RSA）与 `eapi`（MD5 + AES-128-ECB），支持自动游客 `MUSIC_A`、二维码/手机号验证码/Cookie 登录、易盾反作弊实时令牌 `fetchCheckTokenV3`
  - 已彻底移除上游旧依赖 `bujuan_music_api`
- **Windows 原生桌面/任务栏歌词**（`windows/runner/desktop_lyrics_overlay.h/.cpp`）：
  - Win32 + GDI+ 分层透明窗口：无黑框描边悬浮歌词（悬停浮现控制条）与 `SetParent(..., Shell_TrayWnd)` 真任务栏内嵌歌词
- **社交与统计**：
  - 官方双人一起听（`/api/listen/together/*`）与官方多人一起听（`/api/listen/together/multi/*`）
  - 播放时长与历史记录上报（`clientlog.music.163.com/eapi/feedback/weblog`，计入最近播放、听歌排行、私人雷达口味与年度报告）

### 2.2 关键目录与文件索引

| 模块 | 文件路径 | 职责 |
| --- | --- | --- |
| 应用入口 | `lib/main.dart` | 全局异常保护、字体与主题预初始化、`AudioService` 启动、桌面窗口配置 |
| 播放引擎 | `lib/common/mikazsuki_music_handler.dart` | 双引擎播放调度、队列管理、失败自动重试/降级、听歌时长秒表上报、安卓本地封面防 403 缓存 |
| 网易云服务 | `lib/common/netease_api_service.dart` | 登录、雷达/推荐歌单、搜索候选、多音质音源与文件大小、双语歌词、评论、一起听、听歌打卡、Dio 自动重试 |
| 加密协议 | `lib/common/netease_crypto.dart` | 纯 Dart `weapi` / `eapi` / 匿名设备编码 |
| 主题与记忆 | `lib/common/theme_settings.dart`、`lib/common/values/app_theme.dart` | 8 主题色、4 色彩风格、3 界面圆角样式、动态封面取色、歌词翻译与桌面歌词偏好持久化 |
| 应用内更新 | `lib/common/app_update_service.dart` | 版本比对、香港节点优先拉取 Release、带进度下载、调用原生安装器（Android APK / Windows 自动解压重启 / macOS DMG） |
| 桌面歌词桥接 | `lib/common/desktop_lyrics_service.dart`、`windows/runner/desktop_lyrics_overlay.*` | Dart ↔ Win32 MethodChannel 通信与原生 GDI+ 渲染 |
| 一起听状态 | `lib/common/listen_together_service.dart`、`lib/pages/together/together_page.dart` | 官方双人/多人房间创建、匹配、私信邀请扫描、聊天与同步轮询 |
| 右键/长按菜单与直链 | `lib/widgets/song_context_menu.dart` | 歌曲与歌单右键/长按/`⋮` 菜单、下载歌曲+`.lrc`、多音质「获取音频直链」弹窗 |
| 主框架与导航 | `lib/pages/main/main_page.dart`、`lib/router/app_pages.dart` | 桌面侧栏与移动端底栏、手势迷你播放条、严格先隐后显 Fade-Through 页面切换动画 |
| 全屏播放页 | `lib/pages/play/desktop_play_page.dart` | 桌面左右分栏（封面控制 + 自动滚动双语歌词）与手机竖屏沉浸双视图（下滑关闭、封面/歌词滑动切换） |
| Android 原生 | `android/app/src/main/kotlin/com/mikazsuki/playlist/MainActivity.kt`、`android/app/src/main/AndroidManifest.xml` | `STREAM_MUSIC` 音量键路由、Android 13+ 通知权限申请、`FileProvider` APK 原生安装器、`appCategory="audio"` 声明 |
| 发布页前端 | `website/index.html` | `music.mikazsuki.top` 介绍与下载页（自动识别平台、实时同步 GitHub Releases、极光动效与无障碍暂停开关） |
| CI 打包配置 | `.github/workflows/build.yml` | GitHub Actions 自动构建 Android APK、macOS DMG（推送版本标签时一并构建 Windows ZIP） |

---

## 3. 本地开发环境与构建指南

### 3.1 本机工具链路径
- **工作目录**：`e:\claude\bujuan`
- **Flutter SDK**：`E:\flutter\bin\flutter.bat`（未加入默认 PATH，PowerShell 中请完整调用）
- **Android SDK**：`E:\AndroidStudio`（已安装 `platforms/android-33,34,35,36`、`build-tools/34.0.0,36.0.0,36.1.0`、`ndk/28.2.13676358`）
- **JDK**：`C:\Program Files\Eclipse Adoptium\jdk-21.0.8.9-hotspot`（Gradle 9.5 + AGP 9.3.1 需要 JDK 21）
- **Visual Studio**：`D:\Program Files\Microsoft Visual Studio\2022\Community`（Windows C++ 构建）
- **Shell 注意**：本机为 Windows PowerShell 5.1，命令分隔请使用 `;` 而非 `&&`。

### 3.2 常用构建命令

**1. 静态检查**
```powershell
& "E:\flutter\bin\flutter.bat" analyze --no-pub lib
```

**2. 编译 Android Release APK（使用统一正式签名）**
```powershell
$env:JAVA_HOME = "C:\Program Files\Eclipse Adoptium\jdk-21.0.8.9-hotspot"
$env:ANDROID_HOME = "E:\AndroidStudio"
$env:ANDROID_SDK_ROOT = "E:\AndroidStudio"
& "E:\flutter\bin\flutter.bat" build apk --release
Copy-Item "build\app\outputs\flutter-apk\app-release.apk" "build\app\outputs\flutter-apk\MikazsukisPlaylist-android.apk" -Force
```

**3. 编译 Windows Release 与打包 ZIP**
> 注意：编译前必须先关闭正在运行的 `MikazsukisPlaylist.exe`，否则链接器会报 `LNK1104`。
```powershell
Stop-Process -Name "MikazsukisPlaylist" -Force -ErrorAction SilentlyContinue
& "E:\flutter\bin\flutter.bat" build windows --release
Compress-Archive -Path "build\windows\x64\runner\Release\*" -DestinationPath "build\MikazsukisPlaylist-windows-x64.zip" -Force
```

---

## 4. 发版与升级流程

### 4.1 标准发版步骤
1. **同步递增版本号**：
   - 修改 `pubspec.yaml` 的 `version: X.Y.Z+N`
   - 修改 `lib/common/app_update_service.dart` 中的 `static const String currentVersion = 'X.Y.Z';`
2. **本地编译双端产物**：按 3.2 生成 `MikazsukisPlaylist-android.apk` 与 `MikazsukisPlaylist-windows-x64.zip`。
3. **提交并推送代码**：`git push origin feature/new-ui`（同时触发 GitHub Actions 构建 macOS DMG 与校验）。
4. **发布 GitHub Release**：创建新 Tag（如 `v1.1.6`）并上传 `MikazsukisPlaylist-android.apk`、`MikazsukisPlaylist-windows-x64.zip`（如已就绪也可附带 `MikazsukisPlaylist-macos.dmg`）。
5. **自动生效**：
   - `https://music.mikazsuki.top` 通过服务器 Caddy 代理 `/api/releases` 实时拉取 GitHub Releases，**无需手动修改网页**即可展示新版本、更新日志与下载按钮；
   - 已安装客户端（`v1.1.4+`）通过设置页「检查更新」或启动静默检测即可一键下载并直接安装升级。

### 4.2 Android 统一签名说明
- 正式签名密钥位于：`android/app/mikazsuki-release.jks`（配置在 `android/app/build.gradle` 的 `signingConfigs.release`）。
- 本地构建与 GitHub Actions 共享同一签名密钥，确保 `com.mikazsuki.playlist` 从 `v1.1.4` 起任意渠道构建的新版本均可无损覆盖升级，不丢登录态与本地配置。

---

## 5. 发布页服务器与运维信息

| 项目 | 详情 |
| --- | --- |
| 服务器 | HK-Ubuntu（Ubuntu 24.04 ARM64，香港节点） |
| 源站 IP | `20.24.64.164` |
| SSH 用户 | `ubuntu`（密码请见内部运维凭据） |
| Web 服务 | Caddy（监听 `80` / `443`，自动签发与续期 Let's Encrypt HTTPS 证书） |
| 网站静态目录 | `/var/www/mikazsuki-music/`（含 `index.html`、`logo.png`） |
| Caddy 配置文件 | `/etc/caddy/Caddyfile`（修改前已备份至 `/etc/caddy/Caddyfile.before-music-20261208`） |

### 5.1 路由与代理机制
`music.mikazsuki.top` 与 `mikazsuki.top/music/*` 共享同一套路由：
- `/` → 静态托管 `/var/www/mikazsuki-music/`
- `/api/releases` → Caddy 反向代理至 `https://api.github.com/repos/Jvluoyeah/bujuan/releases?per_page=10`（解决国内直连 GitHub API 不稳定问题）
- `/gh-dl/*` → `302` 重定向至 `https://github.com/Jvluoyeah/bujuan/releases/download/*`

### 5.2 运维注意事项
- **SSH 必须直连 IP `20.24.64.164`**：`mikazsuki.top` 域名开启了 Cloudflare 代理（橙云）或本机代理 Fake-IP，直接 `ssh ubuntu@mikazsuki.top` 会导致 SSH 协议握手失败（`Error reading SSH protocol banner`）。
- **更新网页流程**：修改本地 `website/index.html` 后，通过 SFTP 上传覆盖 `/var/www/mikazsuki-music/index.html`（静态文件无需重启 Caddy，立即生效）。

---

## 6. 重要踩坑记录与开发约束

1. **纯 Flutter / Dart 架构**：禁止引入 Electron 等桌面套壳方案。
2. **面向普通用户的 UI 文案**：界面中严禁露出 `api-enhanced`、`MD3E`、`/api/...`、`roomId`、`code=...`、`0xffffff99` 等开发/底层报错术语。
3. **网易云图片 CDN 403**：`p1.music.126.net` 拒绝默认 Dart/Java `User-Agent`，所有图片与音频请求必须携带 `kNeteaseMediaHeaders`（浏览器 `User-Agent` + `Referer: https://music.163.com/`）；Android 锁屏封面通过本地 `file://` 缓存绕过系统 `AudioService` 403，`CachedImage` 已兼容 `file://` 与 `https://`。
4. **Windows C++ 编码与警告**：`windows/CMakeLists.txt` 开启 `/W4 /WX` 且中文系统代码页为 GBK(936)，`windows/runner/` 下所有 `.h/.cpp` 必须保持纯 ASCII（禁止中文或破折号 `—` 注释，否则触发 `C4819`），整型窄化必须显式 `static_cast`。
5. **Android Gradle 9.5 + Kotlin 2.4.20 兼容性**：
   - `android/gradle.properties` 必须保留 `android.newDsl=false`、`android.builtInKotlin=false` 与 `kotlin.incremental=false`（解决跨盘符 Pub 缓存导致的 Kotlin 增量缓存关闭失败）；
   - `android/build.gradle` 必须保留 `subprojects` 统一 `compileSdk 36` 逻辑（解决 `fluttertoast` 等旧插件 `checkReleaseAarMetadata` 报错）。
6. **多人一起听与验证码登录风控**：
   - 多人一起听写接口必须实时调用 `fetchCheckTokenV3()` 获取易盾令牌，响应从 `data.multiLtRoomSnapshot` 读取；
   - 手机号验证码登录需走 `/weapi/w/login/cellphone`（附带设备指纹 Cookie 与反作弊令牌，失败回退 EAPI）。

---

## 7. v1.1.6 更新内容及验证

- 在首页、每日推荐、搜索、歌单、队列或播放页点击歌手名进入作品页。合作歌曲会先列出各位歌手。可切换歌曲与专辑，查看简介、打开专辑、播放曲目。歌曲菜单中提供歌手、专辑和 MV 入口，后两项随曲目数据显示。
- 设置页可扫描本地音乐文件夹或选择音频文件。按本应用下载时的「歌名 - 歌手」格式读取文件名，尝试加载同名 `.lrc`。文件路径不参与一起听同步和播放记录上报。
- 设置页或歌曲菜单可设睡眠定时器，到时暂停音乐。Windows 桌面歌词设置新增字体与描边色，悬浮和任务栏模式共用。
- Windows 切换到视频版 media_kit 后，若复用旧构建目录，需先清理或移走旧的 `build/windows/x64/libmpv` 缓存再编译。旧音频库同名，可能造成编译成功但没有画面。
- 运行 `flutter test --no-pub` 做离线回归。使用 `flutter test --no-pub --dart-define=LIVE_CATALOG=true test/catalog_live_test.dart` 单独验证网易云公开曲库，游客访问可能需要验证。
- 推送版本标签会构建三端，检查版本号及安装包，再上传对应 Release。仓库仍为 `Jvluoyeah/bujuan`。若更名，请同步更新客户端、下载页及服务器 Caddy 代理。工作流检查仓库内的链接，无法检查服务器配置。

## v1.1.7 正式发布（2026-12-12）

- 客户端源码位于标签 [v1.1.7](https://github.com/Jvluoyeah/bujuan/releases/tag/v1.1.7)（提交 `9883122`）。Android 和 Windows 使用本地正式包，macOS 使用同一提交的 GitHub Actions 产物。三个文件均已核对 SHA-256。
- [官网](https://music.mikazsuki.top/) 和 [备用站](https://mikazsuki.top/music/) 已切换新版首页。页面依赖同目录的 logo.png，唱片封套是内嵌 SVG。通过相对路径读取 api/releases 并使用 gh-dl 代理下载。正式版列表排除草稿、预发布和非版本号标签。
- 已用 v1.1.6 的更新服务请求线上接口，识别 v1.1.7 和 Windows 更新包。v1.1.7 自检无重复升级提示。实际覆盖安装需在各平台另行验证。
- 发布时注意，GitHub 创建新版本标签后可能触发第二次三端构建并上传同名资产。本次保留已核验的正式包，取消了重复构建。

### 一起听互通验收（2026-12-12）

- 使用两个网易云账号联调。Windows 测试程序使用项目播放器及一起听服务，另一端使用官方客户端。两种模式都验证了官方建房、Windows 加入和 Windows 建房、官方加入。多人房实测为两个账号，未验证三人以上同时在线。
- 双人房由官方房间状态确认成员。实测 Windows 的前进和下一首能在官方端跟随，官方端暂停后 Windows 停在相同位置。晚加入时手机曾从旧进度开始，新增房主检测到第二人后补发进度，并通过模拟测试。该补偿未再次跨设备计时。
- 多人房读取心跳的 roomPlaySongInfo 和待播列表 songLists。实测官方切歌后 Windows 跟随，Windows 推歌成功后从官方队列回读确认。注意业务层 result 可能为 false，即使 HTTP 请求返回 200。
- 采用轮询，双人间隔 1.5 秒，多人 2 秒，实际延迟还包含网络、缓冲和解码。房间曲目按各自账号播放权限解析。双人同步最多取 200 首，多人待播显示前 30 条。聊天、陌生人匹配和长时间后台保活未做完整互通验收。
- test/together_protocol_test.dart 和 test/together_sync_test.dart 覆盖邀请、响应解析、延迟补偿、网络异常后的重试、跨房间隔离和退出后忽略旧请求。构建入口使用 lib/main.dart，build 下的联调程序不参与分发。
- 复查两人同时在线的日志，双人房的 32 次采样曲目均一致。多人房的 56 次采样有 55 次曲目一致，1 次在官方端刚切歌时短暂不同，下一次采样已追上。采样比较的是曲目 ID，不表示毫秒级进度同步。
- 多人房在单人留房阶段出现一次同步中断，下一次采样（约 4 秒后）恢复，曲目仍匹配。自动化测试另覆盖断网期间换歌、恢复后跟随最新暂停状态、房主中途迎接好友时仅补发一次进度。

## 2026-12-13 · v1.1.8+10 正式发布

- Git 标签 v1.1.8，提交 c752b65。GitHub Actions 49066399772 完成 Windows、Android、macOS 构建与正式发布。官网两条更新源均返回 v1.1.8。实测 v1.1.7 更新逻辑能选中 Windows 包，新版不会提示重复更新。
- 从官网回下载三端安装包并核对 GitHub SHA-256，保存于 build/v1.1.8，校验文件为 SHA256SUMS.txt。Android 版本码 10，签名与上版一致。本机另行编译的包在 local 子目录。
- 播放页支持铺满封面、歌词动效与独立光效。快捷键和设置分别在 lib/common/player_keys.dart 与 lib/pages/setting/player_options.dart。Windows 全局热键由 runner 注册。Android 悬浮歌词按需申请权限，位置由 FloatingLyrics.kt 分模式保存。
- Flutter 默认回归 42 项通过、6 项跳过，另跑真实歌词测试。歌曲 2148656051 解析到 32 行双语歌词。手机已覆盖小屏和横竖屏布局测试，仍需 Android 真机验证系统悬浮权限、跨应用拖动和后台播放。

- 同一 v1.1.8 Release 已补发 Windows x64 安装向导 MikazsukisPlaylist-windows-x64-Setup.exe，保留原便携 ZIP。官网默认选 EXE，旧版更新逻辑实测在当前列表顺序下选中 EXE。已在隔离目录验证静默安装、同版本重装、快捷方式、文件一致性和卸载。无 Authenticode 签名。
- 后续 Windows 构建由 windows/installer/package.ps1 调用 Inno Setup 6 的 ISCC.exe，使用 windows/installer/player.iss。保持 AppId 不变，确保安装路径可沿用。官网和 GitHub Release 已回下载核对 SHA-256。

## 2026-12-13 · v1.1.9+11 正式发布

- 标签 v1.1.9，提交 67f07eb，GitHub Actions 49077069478。Windows 桌面歌词与 Android 悬浮歌词增加竖排和字体选择。Windows 从 GDI+ 读取字体，Android 使用可用的系统字体族。Android 未做真机验收。
- 官网五种宽度和两条更新源通过验证，v1.1.8 更新逻辑选中 Windows EXE。四份安装包已从官网回下载校验，Android 签名延续上版。文件和 SHA256SUMS.txt 位于 build/v1.1.9。

## 2026-12-13 · v1.1.10+12

- 正式提交 c47c3bc，Actions 49104550320。音频淡入淡出默认开启，可在设置中关闭。桌面和悬浮歌词按方向独立保存宽高和字号。
- 49 项客户端和 4 项网站测试通过。v1.1.9 更新器在主源握手失败后通过备用源识别新版 EXE。两条源复查均成功。官网代理下载偶有中断，四份文件经主站、备用站或 GitHub 回下载校验，见 build/v1.1.10/SHA256SUMS.txt。

## 2026-12-13 · v1.1.11+13

- 正式提交 c419c6f，Actions 49114287656。设置和更新弹窗可选择自动、仅官网镜像、仅 GitHub 原版。选择针对安装包下载，版本查询仍自动回退。
- v1.1.10 更新检测、官网五种宽度和两条更新源均验证通过。四份文件从官网回下载，核对 GitHub 摘要、客户端校验逻辑和 Android 签名。文件见 build/v1.1.11。

## 2026-12-14 · v1.1.12+14

- 提交 13e926a，Actions 49135527371。手机竖屏播放控件上移。保留 Android 系统媒体通知资源，切歌时保持媒体会话，划掉任务时保留正在播放的服务。
- 官网回下载四份文件，校验摘要、签名、Android 服务声明和全部 8 个通知图标。旧版更新检测及五种官网布局通过，文件见 build/v1.1.12。锁屏控制及长时间后台播放尚未真机验证。

## 2026-12-14 · v1.1.13+15

- 正式标签指向 c6bad8c，Actions 49311906203 三端构建和发布成功。私人 FM 自动补歌、互关好友私信邀请、macOS 标题栏与菜单栏歌词、Android 单行浮条及可选歌词通知。
- 官网主备更新源均返回 v1.1.13。主站回下载四个文件与 GitHub 摘要一致，APK 与上版证书一致。v1.1.12 更新检测选中 Setup.exe，新版不会重复提示。验证文件位于 build/v1.1.13。
- 未实机验证 macOS 和 Android 显示效果，未向真实好友发送邀请。
