# Mikazsuki's Playlist 开发与发布交接

更新于 2026-12-15 · 正式版 **v1.1.15+17** · 独立仓库 `Jvluoyeah/mkzmusic`（默认分支 `main`）

[官网](https://music.mikazsuki.top/) · [正式安装包](https://github.com/Jvluoyeah/mkzmusic/releases/tag/v1.1.15) · [版本说明](release-notes/v1.1.15.md) · [协作指南](AGENTS.md) · [早期架构、运维和历次验收](HANDOVER-history.md)

**最终状态** 四个平台、五个文件已全部上线。Mac 主程序通过 x86_64 与 arm64 架构校验，DMG 从官网回下载成功。三个更新接口都返回五项，补发后重新验证了更新检测和五种页面宽度，原四项摘要未变。

## 接手先读

应用是 Flutter 客户端，播放与房间同步集中在 `lib/common`，平台窗口和悬浮层由各端原生代码负责。官网是独立静态页，下载清单跟随 GitHub Release。更新客户端、发布制品、部署首页是三个独立步骤。

- **仓库迁移** 2026-12-15 已脱离原 fork 仓库 `Jvluoyeah/bujuan`，整体迁移至独立仓库 [Jvluoyeah/mkzmusic](https://github.com/Jvluoyeah/mkzmusic)（默认分支 `main`），`v1.1.15` 五个正式安装包及官网/Caddy 代理均已同步指向新仓库。下方 1.1.15 原始构建日志链接仍指向迁移前 fork 流水线，仅供历史追溯。
- **代码基线** [0e7b64c](https://github.com/Jvluoyeah/mkzmusic/commit/0e7b64c738ad57175de0dc45a1cebe486b44cb9f) 对应标签 `v1.1.15`。用 `git diff v1.1.14..v1.1.15 --stat` 查范围，再按文件读具体改动。主分支后续包含文档与迁移提交。
- **发布记录** [原始构建](https://github.com/Jvluoyeah/bujuan/actions/runs/49341836618) 的 Windows、Android、Kubuntu 成功。macOS ARM 机器排队超时，取消重试后用[分批任务](https://github.com/Jvluoyeah/bujuan/actions/runs/49347778992)发布四个文件。该任务的 Mac 校验命令参数顺序写错，已在[单独补发任务](https://github.com/Jvluoyeah/bujuan/actions/runs/49351154984)修正。排查时查看各 job 和 Release 文件，单看整条流水线状态会误判。
- **版本衔接** 上一正式版 [v1.1.14+16](release-notes/v1.1.14.md) 对应 `1dbe814`，修复私信中自己发出的链接被识别为收到的邀请。回归时分别测试自己发出、好友发来、同一会话双向发送三种情况，避免改动房间协议时重新引入误判，本轮开发前默认分支为 `d91b550`，1.1.15 首次把 Kubuntu 纳入常规标签构建。历史文档中的版本、路径和安装方式仅供追溯。

## 本次具体改动

### 多人一起听

入口见 [房间状态与同步](lib/common/listen_together_service.dart)、[协议模型](lib/common/together_protocol.dart)、[网易云请求](lib/common/netease_api_service.dart)、[待播界面](lib/pages/together/together_page.dart)。

1. **曲尾回跳**。服务器有时提前一轮把进度清零。时长至少 10 秒、播放器处在最后 3 秒且远端位置小于 3 秒时，同条目忽略这次归零。收到本地 ENDED 后用 `_multiEnded` 阻止旧心跳重新拉起播放。换歌或两次有效的 bizId 不同才视为新条目。这样同曲连续两次被房间安排播放也能正常起播。修改异步加载时保留 epoch 检查，防止上个房间的结果写回。
2. **重复点歌**。播放器里的 `roomRequest` 进入 `_request`。按歌曲 ID 检查正在播放、待播以及最近 30 秒已确认提交的请求。`_operationPending` 串行保护点歌、投票和切歌，忙时另一次操作会被忽略。退出时清理缓存。当前待播请求只读前 30 项，超长队列和多客户端同时提交仍需服务端保障，后续可补游标分页。
3. **UP 投票**。`_multiSongOperation` 共用官方接口，点歌、投票、切歌的 operate 分别为 1、2、4。投票传房间 ID、歌曲 ID 和该队列条目的 bizId。读取 upCnt 和 uped，拒绝无有效条目或已投票的请求。收到成功回执后暂存票数，再拉取队列。排序由网易云决定，客户端不强行置顶。拒绝或断网时不伪造成功。
4. **回归**。[同步测试](test/together_sync_test.dart) 模拟同曲换条目、曲尾延迟、快速连点与旧队列回传。真实验收用两个独立账号，依次检查连点只出现一次、对方给待播条目投票、两端刷新后顺序一致、曲尾无重播、退房后本地播放恢复。不要在日志或测试夹具保存 Cookie、邀请链接和私信。

### 外观与原生窗口

| 功能 | 代码入口 | 行为与容易遗漏的边界 |
| --- | --- | --- |
| 自定义主题色 | [选择器](lib/widgets/color_picker.dart)、[主题状态](lib/common/theme_settings.dart)、[页面采样边界](lib/main.dart) | 色轮调色相与饱和度，滑块调明度。支持 #RGB、#RRGGBB 和 0xRRGGBB。取色范围是应用画面或选入图片。确认写入原有预设键，关闭跟随封面，单色模式切为 tonalSpot。取消应保留旧设置。 |
| 取色入口 | [主页面](lib/pages/main/main_page.dart)、[设置](lib/pages/setting/setting_page.dart)、[歌词设置](lib/widgets/player_sheets.dart) | 主题与歌词颜色复用选择器。弹窗内取色区域固定高度，避免 LayoutBuilder 参与固有尺寸计算。用 [小屏测试](test/custom_color_test.dart) 检查 350×640，另需手测软键盘、极长图片和切换页面。 |
| Windows 托盘 | [Dart 通道](lib/common/windows_tray.dart)、[原生窗口](windows/runner/flutter_window.cpp) | 默认关闭，偏好键 windowsTray。开启后只有成功添加图标才拦截 WM_CLOSE。左键恢复，右键按当前播放状态生成原生菜单，复用快捷键动作。退出先移除图标再关闭。资源管理器重启时重新注册，失败恢复窗口。验证迷你和全屏下返回设置、重启偏好、关闭开关后的退出行为。 |
| Android 桌面歌词 | [FloatingLyrics.kt](android/app/src/main/kotlin/com/mikazsuki/playlist/FloatingLyrics.kt) | 首帧前视图已有 parent，频繁刷新可能重复 addView。现在复用已挂载视图，按系统版本使用窗口上下文，授权返回后复查权限。临时异常按 200、400、800 毫秒退避，隐藏时取消重试。实机覆盖首次授权、已授权重启、拒绝授权、撤销权限、横竖切换和锁屏恢复。 |
| Kubuntu 24.04 KDE | [构建工作流](.github/workflows/kubuntu.yml)、[官网](website/index.html) | amd64 DEB 包含菜单入口、图标和运行依赖。安装用 `sudo apt install ./MikazsukisPlaylist-kubuntu-24.04-amd64.deb`。CI 在 X11 下检查进程和可见窗口。WSLg 基础启动不能替代 Plasma Wayland 真机验证。 |

## 日常开发流程

从干净的默认分支创建独立分支。工作区有未提交改动时先确认归属，避免覆盖。下面用 PowerShell 举例，替换示例分支名。

```powershell
git status -sb
git fetch origin --tags
git switch main
git pull --ff-only
git switch -c codex/room-queue-pagination
flutter doctor -v
flutter pub get
flutter test test/together_sync_test.dart test/custom_color_test.dart
dart analyze lib test
flutter test --no-pub --concurrency=2
git diff --check
```

先写能复现问题的最小用例，再改对应层。仅格式化改动的 Dart 文件。提交前用 `git diff --cached` 检查是否带入构建目录、签名材料或个人数据。在 PR 里注明复现步骤、修复原理、覆盖平台和未测项。界面改动附窄屏及桌面截图。原生修改必须重新编译，热重载无法验证 Runner。

- Windows 使用带桌面 C++ 工具链的 Visual Studio。执行 `flutter build windows --debug`，从 `build/windows/x64/runner/Debug/MikazsukisPlaylist.exe` 启动。分发调试包保留整个 Debug 目录。链接器提示文件占用时先关闭对应运行实例。
- Android 使用 JDK 21 和 Android SDK。执行 `flutter build apk --release`，输出 `build/app/outputs/flutter-apk/app-release.apk`。用 `apksigner verify --print-certs` 比较上一正式版证书。保持包名和签名连续，递增 versionCode。
- macOS 在配有 Xcode 的 Mac 执行 `flutter build macos --release`。验证主程序用 `lipo "$BIN" -verify_arch x86_64 arm64`，输入文件必须放在参数之前。DMG 制作后在两种芯片上分别检查启动、播放和菜单栏歌词。架构校验不证明公证或真机可用。
- Linux 使用 Ubuntu 24.04 环境，按工作流安装 GTK、mpv 等依赖。验证安装、应用菜单、音频输出、缩放、窗口恢复。记录 `XDG_SESSION_TYPE` 以区分 X11 和 Wayland。

## 正式发布流程

### 1. 冻结版本与复核

在 [pubspec.yaml](pubspec.yaml) 同时更新显示版本和构建号，在 [更新服务](lib/common/app_update_service.dart) 同步 currentVersion。按 `release-notes/vX.Y.Z.md` 编写面向用户的说明，分清平台、默认开关、迁移要求和已知限制。检查安装脚本、README、官网有无过时硬编码。确认待发提交与审核通过的代码一致，记录 SHA。

### 2. 标签与构建

确认已获得发布授权并完成合并。下列命令中的版本仅作示例，执行前替换并检查远端没有同名标签、草稿或正式版。

```powershell
$tag = 'vX.Y.Z'
git status -sb
git rev-parse HEAD
git ls-remote origin "refs/tags/$tag"
git tag -a $tag -m "Release $tag"
git push origin "refs/tags/$tag"
```

[主工作流](.github/workflows/build.yml) 在版本标签上启动四个平台任务。普通分支构建和手动触发可能更新 latest 预发布，不能代替正式标签。常规发布要求五个非空文件且版本一致。

| 制品文件名（统一加前缀 `MikazsukisPlaylist-`） | 检查内容 |
| --- | --- |
| windows-x64-Setup.exe | ProductVersion、覆盖安装、启动和卸载 |
| windows-x64.zip | EXE、flutter_windows.dll、data 及插件齐全 |
| android.apk | 包名 com.mikazsuki.playlist、版本号、证书指纹、通知图标资源 |
| macos.dmg | 镜像可挂载、Applications 快捷方式、架构、启动 |
| kubuntu-24.04-amd64.deb | amd64、依赖、菜单、安装和启动 |

### 3. 平台失败或延迟

- 先从 Actions 日志区分排队、网络、编译和打包错误。相同提交的临时故障可重试失败任务。修改源码后重新构建，禁止混用不同版本制品。
- 只有明确决定分批发布时才走例外流程。确认原始 run 的 head_sha 与正式标签一致，按任务 ID 取回成功的 artifact，核对摘要、文件数量和文件名。先发可用文件，在说明里标明缺少的平台。官网会逐平台回退到有安装包的最近版本。旧客户端可能先提示新版本却找不到对应包，需要检查这一状态。
- Mac 补发示例见 [本次独立工作流](https://github.com/Jvluoyeah/bujuan/blob/0c8565fb28facaf9fc349d09ed3052d4052e03de/.github/workflows/staged-115.yml)。它固定指向本次版本，只用于复盘。补发前比对源码差异，确保只有工作流改变。使用 `gh release upload <标签> <缺少的文件>`，不加覆盖参数。成功后更新说明，检查原有四个 SHA-256 没变。不要重跑创建同名 Release 的步骤。
- 已发布的标签与安装包保持不变。若客户端存在严重缺陷，先通知用户、停止推荐受影响版本，再从可用提交修复并递增版本和构建号。撤回下载不能自动降级已安装的客户端。Android 不能依靠同签名低 versionCode 覆盖新版。

### 4. 官网与自动更新

[官网首页](website/index.html) 读取发布列表。仅更换安装包通常无需部署 HTML。新增平台或调整页面时备份线上文件和 SHA-256，上传临时文件，确认旧文件未被他人修改，再在同一文件系统内原子替换。验证远端摘要和两个域名，异常时按同样方式恢复备份。服务器地址和凭据从受控环境取得。

应用依次尝试 [主站接口](https://music.mikazsuki.top/api/releases)、[备用接口](https://mikazsuki.top/music/api/releases)、[GitHub Releases](https://api.github.com/repos/Jvluoyeah/mkzmusic/releases?per_page=10)。镜像下载路径为 `gh-dl/<标签>/<文件名>`。官网 Windows 主按钮优先 EXE，应用内当前取第一个匹配的 Windows EXE 或 ZIP，发版时要检查实际顺序。建议后续显式优先安装器。

每次发布后都应完成以下检查并记录结果。

1. 核对正式版标签、附件数量、上传状态和更新说明。分别从镜像和源站核对可用性，下载后用 `Get-FileHash -Algorithm SHA256 <文件>` 对比 Release 资产 digest。摘要一致只能证明下载内容一致。
2. 用上版更新逻辑确认旧版能选中新版的对应安装包，用新版自身确认没有循环提示。检查镜像与原始下载选项，区分检测到更新和实际覆盖安装。
3. 在 320、390、830、1024、1440 像素宽度检查横向溢出、平台识别、镜像和直链、历史记录折叠。接口缓存未刷新时先对比三个返回结果，避免重复发版。
4. 在交接文档记录版本、SHA、工作流链接、已验证范围、失败恢复过程和遗留项。只提交源码、测试、文档和必要配置。文档单独提交可用 `[skip ci]` 避免再次打包，发布提交不要带该标记。

## 1.1.15 验收与后续优先级

- **本地** 65 项 Flutter 测试通过，6 项跳过。静态分析没有 error 或 warning，仍有 info 提示。Windows Debug 编译成功。模拟测试覆盖多人曲尾、重复提交和 UP 回执，未连接真实多人房投票。
- **线上** 四个首发文件从主站下载后摘要一致。APK versionCode 为 17，证书 SHA-256 与 1.1.14 相同。Windows 1.1.14 更新检测选中 Setup.exe，新版不重复提示。官网五种宽度均无横向溢出。分批期间 Mac 链接正确回退到 1.1.14。
- **实机待验** 优先验证 Android 授权返回及后台恢复、网易云双方投票和长队列、Windows 托盘退出与资源管理器重启，再检查两类 Mac 的安装启动、Plasma Wayland 的音频与缩放。记录系统版本、复现步骤、预期和实际结果，截图隐去账号信息。

### 发布文件 SHA-256

以下为 2026-12-15 从官网下载并与 GitHub Release 核对的结果。

```text
4F2448FEC64059BF457D6393462BEFA2C9D81D3DC74D898DBA8BDB3A524B4DD6  MikazsukisPlaylist-android.apk
C7A103E29B261663203F3F418D4B2A64C2D12F1EACF4B1362809087BBEE93F27  MikazsukisPlaylist-kubuntu-24.04-amd64.deb
D77545E1A477853601E6C059019656B6416463B8FF8E586A4DBFA3BE0C15FAD8  MikazsukisPlaylist-macos.dmg
8324182BD03683583490A4546100DFF070C0757107E72BB7BF8D772288CEBCD0  MikazsukisPlaylist-windows-x64-Setup.exe
26F957BC64178A4DBA53E3976ED359029B1C8BF2FE95D24F3B9B70C952F011B6  MikazsukisPlaylist-windows-x64.zip
```
