<h1 align="center">
  <a href="https://music.mikazsuki.top/"><img src="docs/lunote.png" width="100%" alt="月律，前往官网下载"></a>
</h1>

<p align="center">
  <strong>「你那边也看得见月亮吗？」</strong><br>
  「看不见。倒是听见你切歌了。」
</p>

<p align="center">
  月律 是一款支持网易云音乐和本地曲库的跨平台播放器。<br>
  用私人 FM 找歌，跟着双语歌词听，或邀请用网易云官方客户端的朋友一起听。
</p>

<p align="center">
  <a href="https://music.mikazsuki.top/"><strong>官网下载</strong></a>　·　
  <a href="https://github.com/Jvluoyeah/mkzmusic/releases/latest">最新版本</a><br>
  <a href="#screens">界面预览</a>　·　
  <a href="#guide">使用指南</a>　·　
  <a href="https://github.com/Jvluoyeah/mkzmusic/issues">反馈问题</a>
</p>

![Windows 沉浸模式下播放米津玄師的《春が灯り - When Spring Glows》，左侧是唱片封面和播放控件，右侧是同步滚动的双语歌词](docs/screenshots/fullscreen.png)

## 第壹话　按下播放之前

**已经安装过 Mikazsuki's Playlist？** 它现在叫「月律」。在 **设置 → 检查更新与关于** 里直接升级即可。下载文件名保留了旧名字。

| 平台 | 最新正式版 | 安装方式 |
| --- | --- | --- |
| Windows x64 | [安装版 EXE](https://github.com/Jvluoyeah/mkzmusic/releases/latest/download/MikazsukisPlaylist-windows-x64-Setup.exe) · [便携版 ZIP](https://github.com/Jvluoyeah/mkzmusic/releases/latest/download/MikazsukisPlaylist-windows-x64.zip) | 双击安装包，或完整解压便携版后运行 EXE。 |
| macOS | [磁盘映像 DMG](https://github.com/Jvluoyeah/mkzmusic/releases/latest/download/MikazsukisPlaylist-macos.dmg) | 打开磁盘映像，将播放器拖入「应用程序」。 |
| Debian / Ubuntu amd64 | [安装包 DEB](https://github.com/Jvluoyeah/mkzmusic/releases/latest/download/MikazsukisPlaylist-linux-amd64.deb) | 在下载目录运行 `sudo apt install ./MikazsukisPlaylist-linux-amd64.deb`。 |
| Android | [安装包 APK](https://github.com/Jvluoyeah/mkzmusic/releases/latest/download/MikazsukisPlaylist-android.apk) | 在手机上打开安装包，按系统提示安装。 |

GitHub 下载慢时，可以用[官网镜像](https://music.mikazsuki.top/#download)，也可以在播放器的更新页面切换下载源。

<a id="screens"></a>

## 第贰话　v1.3.0 · 灵动更新与光学界面

**v1.3.0 · 灵动更新**　全新重构全局物理动画系统（Motion Design System），支持在 **设置 → 动画与交互** 中实时切换 **自然（默认）/ 流体** 两种风格、无极调节 `0.5×–2.0×` 动画速度与减少动态效果；移动端播放页支持 1:1 跟手下拉收起与速度继承，桌面悬浮胶囊导航栏、歌单搜索胶囊与卡片按压均具备连续物理动量；逐字歌词升级为柔光羽化前沿、单字随光轻盈起伏与逐行错开弹性波浪滚动，并支持桌面端悬停去模糊聚焦。

**v1.2.0 · 光学更新**　引入真实光学折射液态玻璃材质，支持在 **设置 → 外观与配色** 中实时切换「无 / 标准 / 极致」三档强度；移动端悬浮底栏支持左右拖动的水滴放大镜折射与果冻回弹，迷你播放条与连续波浪进度条等宽衔接，顶部液态玻璃提示胶囊不挡手。

![月律 v1.2.0 光学更新演示：液态玻璃折射悬浮播放栏、波浪进度条、可拖动水滴放大镜底栏与顶部玻璃提示胶囊](docs/screenshots/optical-update.webp)

**桌面 · 大封面**　把专辑图铺满左侧，右侧留给歌词。想把播放控件也放在手边，可以切到页首展示的沉浸模式。

![大封面播放页，专辑画面在歌词下方逐渐隐入暗色背景](docs/screenshots/desktop.png)

**手机 · 封面与歌词**　左右滑动就能换页。点一下「译」收起译文，再点一下恢复。切歌和拖动进度的按钮始终留在下方。

<p align="center">
  <img src="docs/screenshots/mobile-cover.png" width="37%" alt="手机封面页，底部显示音质、进度和播放控件">　
  <img src="docs/screenshots/mobile-lyrics.png" width="37%" alt="手机歌词页，原文下方显示翻译，当前行高亮">
</p>

<p align="center"><sub>示例曲目：<a href="https://music.apple.com/jp/album/6843904842?i=6843905102">米津玄師《春が灯り - When Spring Glows》</a>。首图为 Windows 实机截图，其余三图由月律界面渲染，歌词时间仅作演示。</sub></p>

<a id="guide"></a>

## 第叁话　今天听什么？

### 继续听自己的收藏

登录网易云账号后，在 **音乐库** 里打开歌单和喜欢的音乐。碰到喜欢的声音，点歌手名就能继续找这位歌手的其他歌曲和专辑。

本地收藏从 **音乐库 → 本地音乐 → 扫描文件夹** 导入，子文件夹也会扫描。把音频和同名歌词放在一起，例如 `春が灯り.flac` 和 `春が灯り.lrc`，播放时就能读到歌词。

### 把下一首交给私人 FM

在 **发现** 页点 **私人 FM**。先从第一批推荐开始听，队列快播完时会自动补歌并过滤重复曲目。换到其他歌单后，FM 就停止补歌。

### 分一只耳机给朋友

1. 打开 **一起听**，创建双人房或多人房。
2. 点 **邀请网易云好友**，搜索互相关注的好友，核对昵称与 UID 后确认发送。也可以复制房间链接或展示二维码。
3. 朋友在网易云官方客户端打开邀请就能加入。收到朋友的邀请时，也可以把链接粘贴到本播放器的「一起听」页面。

## 第肆话　把歌词留在桌面上

打开 **设置 → 桌面歌词**，选横排或竖排，拖到合适的位置再锁定。锁定后，鼠标或手指可以直接点到歌词下面的窗口。

| 平台 | 收起播放页之后 |
| :--- | :--- |
| Windows | 把歌词嵌进任务栏，原文和译文并排显示，字号随任务栏高度调整。 |
| macOS | 把歌词放进菜单栏，点击歌词即可暂停、继续或切歌。 |
| Android | 将单行浮条拖到屏幕边缘，也可以打开「同步到通知栏」。 |

<details>
<summary><strong>调整歌词动效、播放过渡和快捷键</strong></summary>

- **歌词动效与光效**　淡入和上浮可以叠加。封面、歌词、进度条的光效可以分别关闭。
- **音频淡入淡出**　开启后，切歌、暂停和恢复播放时音量会逐渐变化。
- **快捷键**　Windows 可分别设置应用内和全局按键。遇到占用提示时，点选对应输入框，按下新的组合键。

</details>

<details>
<summary><strong>歌词拖不动，或者在其他应用上看不到？</strong></summary>

先在「桌面歌词」里解除位置锁定。Android 浮条需要「显示在其他应用上层」权限，歌词通知还需要允许应用发送通知。macOS 菜单栏空间不足时，可以试着调小字号或缩短歌词显示宽度。

</details>

---

## 开发与反馈

想为播放器定制外观或参与动效开发？可在 **设置 → 皮肤中心** 导入自定义皮肤包，相关规范见 [皮肤开发规范](docs/SKIN_SPEC.md)、[示例皮肤](docs/examples/midnight-vinyl/skin.json) 与 [全局动画系统开发文档](docs/MOTION_DESIGN_SYSTEM.md)。

<details>
<summary><strong>从源码运行</strong></summary>

需要 Flutter stable（Dart 3.10 或更高的 3.x 版本）和目标平台的构建工具。Windows 需要 Visual Studio 的「使用 C++ 的桌面开发」，Android 构建使用 JDK 21 和 Android SDK，macOS 需要 Xcode。

```sh
flutter doctor
flutter pub get
flutter test
flutter run -d windows
```

在 Mac 上把最后一条换成 `flutter run -d macos`。Android 手机开启 USB 调试并连接后，用 `flutter devices` 查看设备 ID，再运行 `flutter run -d <设备ID>`。

</details>

[提交问题](https://github.com/Jvluoyeah/mkzmusic/issues)时，请附上系统版本、播放器版本和复现步骤。截图前请遮住账号、私信和邀请链接。

## 鸣谢

本项目早期代码基线源自开源项目 [bujuan](https://github.com/2697a/bujuan)（作者 [@2697a / sixbugs](https://github.com/2697a)），特此致谢原作者的开源贡献与 MIT 协议授权。

月律 是独立开发的第三方播放器，与网易云音乐官方无隶属关系。歌曲、音质和歌词的可用性取决于曲库、账号权限和地区。

[MIT 许可证](LICENSE) · [历次更新](https://github.com/Jvluoyeah/mkzmusic/releases) · [项目主页](https://music.mikazsuki.top/)
