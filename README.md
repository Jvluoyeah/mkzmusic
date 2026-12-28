<h1 align="center">
  <a href="https://music.mikazsuki.top/"><img src="docs/lunote.png" width="100%" alt="月律，前往官网下载"></a>
</h1>

<p align="center">
  <strong>「你那边也看得见月亮吗？」</strong><br>
  「看不见。倒是听见你切歌了。」
</p>

<p align="center">
  月律（Lunote）是一款支持网易云音乐、音乐云盘与本地曲库的跨平台播放器。<br>
  用私人 FM 找歌，跟着逐字双语歌词听，或邀请使用网易云官方客户端的朋友一起听。
</p>

<p align="center">
  <a href="https://music.mikazsuki.top/"><strong>官网下载</strong></a>　·　
  <a href="https://github.com/Jvluoyeah/mkzmusic/releases/latest">最新版本</a><br>
  <a href="#screens">界面预览</a>　·　
  <a href="#guide">使用指南</a>　·　
  <a href="#dev">开发文档</a>　·　
  <a href="https://github.com/Jvluoyeah/mkzmusic/issues">反馈问题</a>
</p>

![Windows 沉浸模式下播放米津玄師的《春が灯り - When Spring Glows》，左侧是唱片封面和播放控件，右侧是同步滚动的双语歌词](docs/screenshots/fullscreen.png)

## 第壹话　按下播放之前

[v1.4.2 更新说明](release-notes/v1.4.2.md) · 修复部分在线歌曲无法播放的问题。Mac 用户可以在「设置 → 播放与交互 → 音频输出设备」选择「自动跟随系统」，让月律跟随系统切换耳机、音箱或声卡。

**已经安装过 Mikazsuki's Playlist？** 它现在叫「月律」。在 **设置 → 检查更新与关于** 里直接升级即可，下载文件名沿用原命名以保持平滑升级。

| OS | Download | 安装方式 |
| :--- | :--- | :--- |
| **Android** | [![APK ARMv8](https://img.shields.io/badge/APK-ARMv8-2E7D32?logo=android&logoColor=3DDC84)](https://github.com/Jvluoyeah/mkzmusic/releases/latest/download/MikazsukisPlaylist-android_arm64-v8a.apk)<br>[![APK ARMv7](https://img.shields.io/badge/APK-ARMv7-43A047?logo=android&logoColor=3DDC84)](https://github.com/Jvluoyeah/mkzmusic/releases/latest/download/MikazsukisPlaylist-android_armeabi-v7a.apk)<br>[![APK x86_64](https://img.shields.io/badge/APK-x86__64-66BB6A?logo=android&logoColor=3DDC84)](https://github.com/Jvluoyeah/mkzmusic/releases/latest/download/MikazsukisPlaylist-android_x86_64.apk)<br>[![APK Universal](https://img.shields.io/badge/APK-Universal-3DDC84?logo=android&logoColor=3DDC84)](https://github.com/Jvluoyeah/mkzmusic/releases/latest/download/MikazsukisPlaylist-android.apk) | 现代 64 位手机推荐 `ARMv8`；旧款 32 位选 `ARMv7`；模拟器/x86 平板选 `x86_64`；不确定架构选 `Universal` 通用版。应用内更新会自动匹配本机架构。 |
| **Windows** | [![Setup x64](https://img.shields.io/badge/Setup-x64-2B8AC6?logo=windows11&logoColor=white)](https://github.com/Jvluoyeah/mkzmusic/releases/latest/download/MikazsukisPlaylist-windows-x64-Setup.exe)<br>[![Portable x64](https://img.shields.io/badge/Portable-x64-5BA4CF?logo=windows11&logoColor=white)](https://github.com/Jvluoyeah/mkzmusic/releases/latest/download/MikazsukisPlaylist-windows-x64.zip) | 双击安装程序，或完整解压便携版（内含运行库）后直接运行 EXE。 |
| **macOS** | [![DMG Universal](https://img.shields.io/badge/DMG-Universal-111111?logo=apple&logoColor=white)](https://github.com/Jvluoyeah/mkzmusic/releases/latest/download/MikazsukisPlaylist-macos.dmg) | 打开磁盘映像，将播放器拖入「应用程序」（原生支持 Apple Silicon 与 Intel）。 |
| **Linux** | [![AppImage x64](https://img.shields.io/badge/AppImage-x64-E95420?logo=linux&logoColor=FCC624)](https://github.com/Jvluoyeah/mkzmusic/releases/latest/download/MikazsukisPlaylist-linux-x86_64.AppImage)<br>[![DebPackage x64](https://img.shields.io/badge/DebPackage-x64-E68A5C?logo=debian&logoColor=white)](https://github.com/Jvluoyeah/mkzmusic/releases/latest/download/MikazsukisPlaylist-linux-amd64.deb)<br>[![RpmPackage x64](https://img.shields.io/badge/RpmPackage-x64-E0B030?logo=redhat&logoColor=white)](https://github.com/Jvluoyeah/mkzmusic/releases/latest/download/MikazsukisPlaylist-linux-x86_64.rpm) | 通用发行版赋予执行权限运行 AppImage；Debian/Ubuntu 用 `sudo apt install ./MikazsukisPlaylist-linux-amd64.deb`；Fedora/openSUSE 安装 RPM。 |

GitHub 下载较慢时，可使用[官网多镜像测速下载](https://music.mikazsuki.top/#download)（备用入口 [mikazsuki.top/music/](https://mikazsuki.top/music/)，自动并发测速官网主备镜像、GH-Proxy 与 GitHub 线路并择优切换），或在播放器的更新页面切换测速选源与多镜像下载。

<a id="screens"></a>

## 第贰话　光学界面与灵动动效（v1.3 系列）

- **实时液态玻璃调节（v1.3.1+）**：在 **设置 → 液态玻璃** 中提供仿 Apple 风格的实景预览卡与连续通透度滑条（`0%` 清透折射 ～ `100%` 柔雾磨砂），并联动「无 / 标准 / 极致」三档质感，作用于全站卡片、悬浮底栏、按钮与播放页胶囊。
- **全局物理动画、手势交互、连续圆角与底栏局部放大（v1.3.0–v1.3.9）**：在 **设置 → 动画与交互** 中支持实时切换 **自然（默认）/ 流体** 风格、`0.5×–2.0×` 动效倍率与减少动态效果；全站采用连续圆角与四级明暗色阶层次，底部面板统一升级为支持多档位吸附与列表滚动衔接的物理吸附弹窗；移动端播放页支持整页跟手下拉透出底层页面与速度继承，迷你播放条支持上滑展开与左右横滑切歌，全面避让系统边缘返回手势，底部进度条支持直接拖动弹出物理弹簧驱动的液态玻璃局部放大镜（上滑可切换精细/超精调节）；逐字歌词具备柔光羽化前沿、无裁切光效出血区、单字轻盈起伏与错开波浪滚动；全站统一采用 Material Rounded 圆角图标与紧凑移动端留白体系。
- **桌面歌词独立配色、双色渐变、竖排混排与防眩光描边（v1.3.4–v1.4.1）**：桌面/悬浮歌词支持脱离主题独立配色，内置 9 套配色预设、已播放/未播放纯色与双色线性渐变（支持上下/左右方向与实时扫词预览），以及按字号自适应与高明度防眩光校准描边；四端竖排歌词均支持中日韩直立 + 英数与竖排标点顺时针 90° 侧排；Android 悬浮歌词同时支持逐行折行顺序扫词、逐字时间轴精准同步，以及后台横屏实时物理尺寸感知与横竖屏独立位置记忆。
- **全端代理直连与 Android VPN 智能绕过（v1.3.5）**：Android 端开启系统 VPN（如 FlClash）时可自动绑定物理网络直连网易云并在更新回退 GitHub 时自动让渡路由；Windows / macOS / Linux 三端同步支持代理直连开关实时切换与还原。

![月律光学界面演示：液态玻璃折射悬浮播放栏、波浪进度条、可拖动水滴放大镜底栏与顶部玻璃提示胶囊](docs/screenshots/optical-update.webp)

**桌面 · 大封面**　把专辑图铺满左侧，右侧留给歌词。想把播放控件也放在手边，可以切换到页首展示的沉浸模式。

![大封面播放页，专辑画面在歌词下方逐渐隐入暗色背景](docs/screenshots/desktop.png)

**手机 · 封面与歌词**　左右滑动就能换页。点一下「译」收起译文，再点一下恢复。切歌、音质和拖动进度始终留在下方。

<p align="center">
  <img src="docs/screenshots/mobile-cover.png" width="37%" alt="手机封面页，底部显示音质、进度和播放控件">　
  <img src="docs/screenshots/mobile-lyrics.png" width="37%" alt="手机歌词页，原文下方显示翻译，当前行高亮">
</p>

<p align="center"><sub>示例曲目：<a href="https://music.apple.com/jp/album/6843904842?i=6843905102">米津玄師《春が灯り - When Spring Glows》</a>。首图为 Windows 实机截图，其余三图由月律界面渲染，歌词时间仅作演示。</sub></p>

<a id="guide"></a>

## 第叁话　核心功能一览

### 音乐库、下载管理、音乐云盘与本地曲库

- 登录网易云账号后，在 **音乐库** 浏览自建/收藏歌单、红心歌曲、**下载管理** 与 **音乐云盘**（支持云盘歌曲播放与本地上传）。点击歌手名可直达歌手热门作品与专辑页。
- **下载管理** 支持「已下载单曲 / 正在下载」双视图，自动扫描下载目录历史歌曲，提供一键播放全部、关键词搜索、实时下载进度/取消/重试、打开或更改下载目录，以及全链路统一的顶部液态玻璃下载提示。
- 支持移动流量独立音质、睡眠定时器、听歌打卡（Scrobble）、启动自动恢复上次播放进度，以及自定义取色器与封面动态取色。
- 本地曲库可在 **音乐库 → 本地音乐 → 扫描文件夹** 中递归扫描导入，与音频同名的 `.lrc` 歌词文件会自动匹配加载。

### 私人雷达与私人 FM

- **发现页** 每日自动刷新私人雷达封面与推荐歌单（支持手动一键刷新），顶部卡片每次打开自动从推荐列表随机展示一句歌词并支持点击直达播放。
- 点开 **私人 FM** 后队列快播完时会自动续曲并去重，切回普通歌单后自动停止补歌。

### 多人 / 双人一起听

1. 打开 **一起听**，创建双人房或多人房。
2. 点击 **邀请网易云好友**，搜索互相关注好友并核对昵称与 UID 后发送邀请；也可复制链接、展示二维码或直接「从网易云接回房间」。
3. 多人房间支持完整分页浏览待播队列（不再受限于 30 首）、删除自己推送的待播歌曲，并在「正在同步」卡片与待播列表展示每首歌的推送人。
4. 收到好友发来的邀请时，前台经消息发送者严格核验后自动弹出提醒，也可直接粘贴链接加入。

### 个性皮肤与线上皮肤商店

- 在 **设置 → 皮肤中心** 中可切换内置皮肤（含 `月相 39` 系列）、导入本地 `.zip` / `.json` 皮肤包或文件夹。
- 内置 **线上皮肤商店**，支持在线浏览、一键下载应用、上传原创皮肤，并在本机直接发布新版更新或下架。

### OBS 直播歌词与系统托盘

- **OBS 直播歌词组件**（桌面端 **设置 → 媒体与工具 → OBS 直播歌词组件**）：启动仅本机访问的 HTTP/SSE 浏览器源，内置黑胶唱片、毛玻璃、极简悬浮条、纯双语歌词、赛博霓虹 5 套透明样式，样式与歌词实时同步。
- **Windows / Linux 系统托盘与媒体控制**：支持关闭窗口最小化到托盘继续播放（Linux 首次启动默认开启，托盘长歌名自动滚动展示，并接入 GNOME/Linux MPRIS 系统媒体控制面板与锁屏播放控制），通过托盘菜单快速切歌、切模式、切换桌面歌词或退出。

## 第肆话　把歌词留在桌面上

打开 **设置 → 桌面歌词**，自由选择横排、竖排或系统栏模式，拖到合适的位置后锁定即可穿透点击。

| 平台 | 系统级歌词形态 |
| :--- | :--- |
| Windows | 横排/竖排悬浮歌词（英数自动 90° 侧排），以及嵌入系统任务栏的双语歌词（支持按任务栏高度自适应字号，并可自由切换翻译同一层并排或两层叠排）。 |
| macOS | 横排/竖排悬浮歌词与菜单栏歌词，点击即可暂停、继续、切歌或切换译文。 |
| Linux | 横排/竖排悬浮歌词（兼容 X11、支持 Layer Shell 的 Wayland 桌面如 KDE Plasma，以及 GNOME Wayland 透明悬浮模式）。 |
| Android | 屏幕悬浮歌词、通知栏同步，以及 **锁屏与流体云歌词**（可在 **设置 → 播放与交互** 开启）。 |

<details>
<summary><strong>调整歌词动效、播放过渡和快捷键</strong></summary>

- **歌词动效与光效**　淡入和上浮可以叠加，封面、歌词、进度条的光效可分别开关。
- **音频淡入淡出、输出设备与手动重载**　开启淡入淡出后，切歌、暂停和恢复播放时音量会平滑过渡；桌面端支持在 **设置 → 播放与交互** 选择「音频输出设备」，macOS 另提供「系统原生音频引擎」切换与无声自动兜底恢复；遇到网络波动或偶发无声时，也可在播放页、歌曲 `⋮` 菜单或桌面底栏一键点击「重载音频」原地刷新音源。
- **程序内与全局快捷键**　Windows 与 macOS 均支持分别开关和配置「程序内快捷键」与「全局快捷键」（Windows 另支持硬件媒体键），支持按作用域单独重置与实时冲突提示。

</details>

<details>
<summary><strong>歌词拖不动，或者在其他应用上看不到？</strong></summary>

先在「桌面歌词」中解除位置锁定。Android 浮条需授予「显示在其他应用上层」权限；Linux 请确认当前会话为 X11 或支持 Layer Shell 的 Wayland 桌面；macOS 菜单栏空间不足时可适当调小字号或显示宽度。

</details>

---

<a id="dev"></a>

## 开发文档与协作

欢迎参与贡献！提交 PR 前请先阅读协作与开发约定文档：

| 文档 | 内容说明 |
| :--- | :--- |
| [开发与评审规范](docs/DEVELOPMENT_STANDARDS.md) | 按改动查找代码入口、常见故障、回归用例和验收要求 |
| [架构文档](docs/ARCHITECTURE.md) | 目录分层、启动时序、Riverpod 3 状态边界、路由表、四端代理直连与渲染栈 |
| [全量接口手册](docs/INTERFACES.md) | 8 条四端原生 MethodChannel 完整矩阵、OBS HTTP/SSE、下载与官网多镜像接口、配置持久化白名单 |
| [全局动画系统](docs/MOTION_DESIGN_SYSTEM.md) | Natural / Fluid 弹簧预设、等阻尼比速度公式、底栏放大镜物理交互、Element 树稳定红线与性能守则 |
| [皮肤开发规范](docs/SKIN_SPEC.md) | `skin.json` v1 字段说明、`.zip` 导入安全限制、线上商店接口与 [示例皮肤](docs/examples/midnight-vinyl/skin.json) |
| [一起听邀请互通](docs/LISTEN_INVITE.md) | 网易云官方端邀请互通验证协议、前台私信轮询与防误判规则 |
| [依赖清单](docs/DEPENDENCIES.md) | 客户端 Flutter / Dart 直接与开发依赖、四端原生系统库与许可协议索引 |
| [构建与发版指南](docs/BUILD_AND_RELEASE.md) | 四端原生工具链、CI 门禁、三处版本同步流程与官网原子部署 |
| [自动化测试指南](docs/TESTING.md) | 44 套 Flutter 测试 + 11 项官网脚本测试索引、定向命令、联网冒烟开关与测试隔离模式 |
| [贡献指南](CONTRIBUTING.md) · [AI 协作规范](AGENTS.md) · [安全策略](SECURITY.md) | 分支提交规范、PR 审核清单、工程红线与安全隐私政策 |

<details>
<summary><strong>从源码快速运行</strong></summary>

需要 Flutter stable（Dart 3.10+）与对应平台工具链（Windows：Visual Studio C++；Android：JDK 21 + Android SDK；macOS：Xcode；Linux：GTK3 / `libdbusmenu-glib-dev` / `libgtk-layer-shell-dev` / `libmpv-dev` 等，完整清单见 [构建与发版指南](docs/BUILD_AND_RELEASE.md)）。

```sh
flutter doctor
flutter pub get
dart analyze lib test
flutter test --no-pub --concurrency=2
node --test test/website.test.cjs
flutter run -d windows   # 或 macos / linux / <android-device-id>
```

</details>

[提交问题](https://github.com/Jvluoyeah/mkzmusic/issues)时请按模板填写系统版本、播放器版本（Linux 注明 `XDG_SESSION_TYPE`）与复现步骤，并务必遮盖账号、私信与邀请链接。

## 鸣谢

本项目早期代码基线源自开源项目 [bujuan](https://github.com/2697a/bujuan)（作者 [@2697a / sixbugs](https://github.com/2697a)），特此致谢原作者的开源贡献与 MIT 协议授权。

月律 是独立开发的第三方播放器，与网易云音乐官方无隶属关系。歌曲、音质和歌词的可用性取决于曲库、账号权限和地区。

[MIT 许可证](LICENSE) · [历次更新](https://github.com/Jvluoyeah/mkzmusic/releases) · [项目主页](https://music.mikazsuki.top/)
