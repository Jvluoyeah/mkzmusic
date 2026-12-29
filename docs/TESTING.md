# 月律（Lunote）自动化测试与验证指南

本文档说明月律的自动化测试分层、全量/定向运行命令、实时目录测试开关与编写测试时的状态隔离规范。

---

## 1. 全量验证命令

提交 PR 或发版前请在仓库根目录运行：

```powershell
# 1. 静态分析（必须 0 error / 0 warning）
dart analyze lib test

# 2. 全量 Flutter 单元与组件测试
flutter test --no-pub --concurrency=2

# 3. 官网脚本与下载解析测试
node --test test/website.test.cjs

# 4. 空白符与换行检查
git diff --check
```

---

## 2. 测试套件领域索引

### 2.1 核心播放、网络、下载、存储与更新
| 测试文件 | 覆盖重点 |
| :--- | :--- |
| `test/playback_session_store_test.dart` | 续播快照持久化、失效本地文件剔除与进度归零保护 |
| `test/playback_link_test.dart` | 本地模拟服务检查播放地址解析、登录失效、超时与服务错误分类、旧版地址回退、切换服务后丢弃旧结果 |
| `test/playback_health_test.dart` | 播放卡顿探测、提前 EOF / 致命错误判定、macOS CoreAudio 异常日志与静默 AO 检测、分级回退参数、设备筛选、弱网恢复与 `ReloadAudioButton` 防连点交互 |
| `test/audio_fader_test.dart` | 音频平滑淡入淡出曲线、增益状态暴露、零增益自愈同步与 `MuteMemory` 静音前音量记忆恢复 |
| `test/fm_and_friends_test.dart` | 私人 FM 自动续曲、去重缓冲与好友列表解析 |
| `test/music_storage_test.dart` | 封面缓存扫描、按天清理与容量统计 |
| `test/download_manager_test.dart` | 歌曲下载进度、并发双击与已下载防重、伴随 `.lrc` 保存、取消与重试、目录失权恢复、重启历史恢复、目录自动扫描与 `DownloadManagerPage` 双栏界面 |
| `test/direct_network_test.dart` | 10 组网易云直连域名、GitHub 路由判定、Android VPN 绕过与系统路由让渡、桌面端开关同步 |
| `test/windows_preferences_test.dart` | Windows 跨进程加锁持久化、坏 JSON 灾备恢复、版本迁移与配置白名单 |
| `test/platform_channels_test.dart` | 8 条原生通道线名稳定性（含 `UpdaterChannel.supportedAbis`）、网易云直连域名判断、封面 URL 规范化 |
| `test/download_source_test.dart` / `test/update_mirror_speed_test.dart` | 更新源优先级、128 KB Range 测速排序、SHA-256 校验约束、强制更新指令解析、Android 分架构 APK 自动匹配与旧版通用包兜底、Windows 更新脚本生成 |
| `test/linux_update_test.dart` | Linux DEB/RPM/AppImage 识别与 AppImage 原子替换 |
| `test/cloud_drive_test.dart` | 音乐云盘列表、文件名解析、上传、下载与删除管理 |
| `test/catalog_test.dart` / `test/catalog_live_test.dart` | 歌手/专辑/MV 目录解析与 **联网冒烟测试**（后者默认跳过，见第 3 节） |

### 2.2 一起听与私信邀请
| 测试文件 | 覆盖重点 |
| :--- | :--- |
| `test/together_protocol_test.dart` | 双人/多人房间链接编解码、重定向安全拦截、推荐人解析、队列分页与时钟补偿 |
| `test/together_sync_test.dart` | 并发 `epoch` 校验、断网拒绝不伪造成功、首播前 2s 防切断、超 30 首分页、删除自己推歌、`failedCode/failedMsg` 透传与切号防死锁 |
| `test/listen_inbox_test.dart` | 私信邀请解析与历史消息发送者二次核验（覆盖自己发出、转发第三方房主链接、好友发来、同会话双向发送与 `generalMsg.nativeUrl`） |
| `test/invite_monitor_test.dart` | 300ms 事件合并、20/40/80/120s 退避轮询与去重 |

### 2.3 全局动效、液态玻璃、外观与皮肤
| 测试文件 | 覆盖重点 |
| :--- | :--- |
| `test/motion_system_test.dart` / `test/cover_lyrics_physics_test.dart` | Natural/Fluid 弹簧预设、速度倍率公式、减少动态效果、`MotionDragDismissContainer` 拖拽区域拦截与非不透明路由关闭、`MotionSnapSheet` 多档位吸附/滚动协同/减少动态效果降级、封面歌词翻页物理与手势回弹 |
| `test/dock_progress_scrubber_test.dart` | 底栏进度条拖动局部放大镜、精细调节切换、松手提交进度以及长按中断/取消必收起回归 |
| `test/liquid_glass_control_test.dart` | Apple 风格液态玻璃预览与滑条、档位唤醒持久化、Toast 非响应式隔离 |
| `test/md3e_components_test.dart` | 液态玻璃组件、连续圆角（Squircle）与 `AppLayoutMetrics` 响应式 Token、四级色阶单调亮度对比、顶部提示胶囊无黄色下划线、`Md3eConnectedButtonGroup` 窄屏等分适配与越界裁切、`Md3eFloatingToolbar` Android 边缘返回避让、玻璃面板/菜单局部主题继承 |
| `test/custom_color_test.dart` / `test/style_picker_test.dart` | 自定义取色器（含色轮纵向拖动不被弹窗抢占）、对比度校验与窄屏/桌面卡片排版 |
| `test/skin_system_test.dart` | 皮肤 Schema v1 解析、路径穿越拦截、`.zip` 限制、重导入遮蔽清理与商店管理凭证 |
| `test/app_name_test.dart` | 多语言应用名展示 |

### 2.4 播放页、歌词、OBS 与桌面交互
| 测试文件 | 覆盖重点 |
| :--- | :--- |
| `test/linux_mpris_test.dart` | Linux 媒体控制的相对跳转、越界处理、音量换算与静音恢复。独立会话集成测试还覆盖曲目标识、过期定位请求及信号通知 |
| `test/linux_tray_test.dart` | Linux 托盘默认开启，手动关闭后重新加载偏好仍保持关闭 |
| `test/player_keys_test.dart` | 多尺寸播放页布局（320px–1440px）、全屏 `Esc` 退出、程序内/全局快捷键独立开关、分作用域冲突与重置、双标签设置弹窗及媒体键映射 |
| `test/apple_stream_test.dart` / `test/apple_now_playing_test.dart` | Apple 沉浸模式背景帧率、逐字景深歌词排版与主题缓存 |
| `test/lyric_parser_test.dart` / `test/lyric_look_test.dart` | LRC/YRC 逐字解析、罗马音与译文对齐、悬浮/菜单栏外观持久化 |
| `test/desktop_lyrics_color_test.dart` / `test/desktop_lyrics_progress_test.dart` | 桌面歌词独立配色与双色渐变预设、高明度描边防刺眼校准 `calibrateLyricOutline`、实时扫词预览、YRC 逐字宽度加权进度与长间奏截断 |
| `test/taskbar_lyrics_test.dart` | 桌面/任务栏歌词模式切换、竖排英数与标点混排分段 `segmentVerticalLyricRuns`、Windows 任务栏翻译同一层/两层排布切换、尺寸边界与持久化 |
| `test/obs_overlay_test.dart` | 本地 HTTP/SSE 路由、端口切换、断连容错与 `ObsOverlayPage` 组件交互 |
| `test/window_header_test.dart` / `test/dice_tabs_test.dart` / `test/music_ui_test.dart` | 桌面标题栏、骰子/导航标签、UI 回归 |
| `test/discovery_refresh_test.dart` / `test/mobile_recovery_test.dart` / `test/search_suggestions_test.dart` | 发现页雷达刷新与头图随机歌词抽句过滤、移动端状态恢复、搜索建议流 |
| `test/widget_test.dart` | 歌手拆分、`SleepTimer` 定时器、本地曲库扫描与相邻歌词加载 |

在 Linux 下运行以下命令可额外启用独立 D-Bus 会话测试。测试使用无音频输出的播放器，避免影响桌面上正在播放的音乐。

```bash
dbus-run-session -- flutter test --no-pub --dart-define=TEST_MPRIS_BUS=true test/linux_mpris_test.dart
```

### 2.5 非 Dart 测试
- **官网发布页脚本**：`node --test test/website.test.cjs`（共 11 项测试：覆盖 `./api/releases` 解析、多平台资产匹配、Android 四架构下拉选择与切换记忆、注释剥离、6 档下载镜像并发测速自动选优、手动切源持久化与离线回退）。
- **Linux 桌面联调**：记录 `XDG_SESSION_TYPE`。在支持 AppIndicator 的 GNOME 桌面上展开托盘菜单，确认短标题静止，长标题停留 2 秒后滚动，关闭再打开时从头显示。播放歌曲后检查系统媒体面板的标题、暂停与切歌操作，可用 `busctl --user list | grep org.mpris.MediaPlayer2.com.mikazsuki.playlist` 检查服务注册。
- **Linux 原生托盘单元测试**：`linux/test/tray_indicator_test.cc`（在 CI `build-linux` 中通过 `dbus-run-session` 运行）。
- **Linux X11 冒烟测试**：`linux/smoke-x11.sh`（验证 AppImage 与安装后的 DEB 在 Xvfb + Openbox 下正常启动渲染）。

---

## 3. 联网实时目录测试（默认跳过）

`test/catalog_live_test.dart` 默认跳过以避免离线/CI 环境抖动；如需实测网易云线上接口连通性，可显式开启：

```powershell
flutter test --dart-define=LIVE_CATALOG=true test/catalog_live_test.dart
```

---

## 4. 编写测试时的隔离规范

1. **Mock `SharedPreferences`**：每个依赖持久化的测试在 `setUp` 中调用 `SharedPreferences.setMockInitialValues({...})`。
2. **重置单例与静态缓存**：
   - 动效测试结束后调用 `MotionNotifier.resetForTest()`。
   - 下载管理测试在 `setUp` / `tearDown` 中调用 `DownloadManagerService().resetForTesting()` 并注入临时目录与索引文件覆盖。
   - 代理直连与更新架构测试在 `tearDown` 中重置 `DirectNetworkService().platformIsAndroidOverride`、`supportsNativeNetworkChannelOverride`、`AppUpdateService.resetAndroidAbiCacheForTest()`，并清除对应通道 mock handler。
   - 皮肤文件系统测试使用 `SkinNotifier.setSkinsDirectoryForTest(tempDir)` 指向临时目录并在 `tearDown` 清理。
   - OBS 服务测试使用 `ObsOverlayService.startForTest(...)` 绑定随机端口 `0`，并在 `tearDown` 中 `await service.stop()`。
3. **FakeAsync 兼容**：涉及 `testWidgets` 的服务（如 `ObsOverlayService`）在空闲状态不得遗留未完成 `Timer` 或常驻异步队列，防止 `tearDown` 死锁。
4. **隐私红线**：所有测试夹具一律使用合成数据，严禁硬编码真实账号 UID、Cookie、私信正文或真实一起听链接。

## 5. macOS 输出设备切换验收

1. 使用重新编译的 macOS 客户端，关闭「系统原生音频引擎」，选择「自动跟随系统」。播放本地测试音频，在两个已连接的输出间切换系统默认设备，确认声音跟随且进度连续。
2. 在月律中指定耳机，切换系统默认输出，确认耳机仍有声。断开耳机后确认输出回到系统默认。重复测试 USB 声卡和蓝牙耳机。
3. 暂停后切换设备，确认不会自动播放。恢复后确认进度与音量正常。快速切换设备并切歌，确认旧设备的恢复操作不会让上一首歌重新播放。
4. 启用「系统原生音频引擎」后重复系统切换测试，确认没有重复播放或重复报错。
