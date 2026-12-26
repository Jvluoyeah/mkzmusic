# 月律开发与评审规范

从你要改的行为开始，先找负责它的模块，再选能证明改动有效的测试。本文列出评审时需要核对的行为。分支与提交格式见[贡献指南](../CONTRIBUTING.md)，完整工程约束见 [AGENTS.md](../AGENTS.md)。

## 先确定谁负责这次变化

| 改动 | 从这里开始 | 验收时重点观察 |
| --- | --- | --- |
| 新增设置 | [外观状态示例](../lib/common/theme_settings.dart)、[Windows 设置备份](../lib/common/windows_preferences.dart) | 首次启动、重启、旧值迁移、配置损坏恢复 |
| 播放、断流、切歌 | [播放控制](../lib/common/mikazsuki_music_handler.dart)、[播放健康检测](../lib/common/playback_health.dart) | 暂停后不自行复播，旧曲重试不打断新曲 |
| 一起听与邀请 | [房间服务](../lib/common/listen_together_service.dart)、[邀请验收](LISTEN_INVITE.md) | 退出、换房、切账号后旧请求失效，拒绝时不显示成功 |
| 下载歌曲 | [下载管理](../lib/common/download_manager_service.dart)、[存储](../lib/common/music_storage.dart) | 重复点击、取消重试、目录失权、重启后历史记录 |
| 下载更新 | [版本与安装包](../lib/common/app_update_service.dart)、[测速](../lib/common/update_mirror_speed.dart) | 平台选包、手动指定、镜像失败、文件校验及覆盖升级 |
| 系统功能 | [通道常量](../lib/common/platform_channels.dart)、[接口契约](INTERFACES.md) | 支持平台、拒绝权限、旧端缺少方法时的表现 |
| 播放界面与动效 | [应用作用域](../lib/main.dart)、[统一动效入口](../lib/core/motion/motion.dart)、[动效规范](MOTION_DESIGN_SYSTEM.md) | 窄屏布局、单击、连续拖动、减少动态效果、歌词同步 |

### 代码放在哪里

- 页面和组件负责展示、手势与用户提示。把可单独测试的规则放到领域模型或服务中。新增的 `lib/common/` 代码不导入页面或界面组件。服务返回状态或结果，由界面决定如何提示。
- 新的共享状态用手写 Riverpod 3 Provider。局部展开、焦点和拖动进度留在组件内。事件回调用 `ref.read` 发出操作，构建时用 `ref.watch` 订阅所需值。多个界面使用同一设置时，共享状态来源，避免各自维护副本。
- 顶层壳层与主路由在 [lib/router/](../lib/router/) 统一注册；二级工具与详情子页（如本地音乐、下载管理、云盘、OBS 设置、歌手/专辑详情等）按需通过 `Navigator.push` 压栈。页面只订阅自身所需字段，播放进度等高频变化由局部组件处理。不要让整页或 `MaterialApp` 跟着每次进度更新重建。
- 优先复用已有服务。新增依赖前说明现有能力缺在哪里、会影响哪些平台、怎样验证。客户端保持纯 Flutter，不引入额外的 Node.js 或 Python 运行环境。

## 四种容易漏测的改动

### 1. 新增一个需要跨重启保留的开关

以“记住某项视觉效果”为例，评审时沿着一次读写过程检查。

1. 在所属配置模型定义默认值、存储键和类型。旧版本没有该键时使用默认值。修改枚举名或值类型时，说明老数据怎样转换。
2. 在已有设置服务中统一读写。切换后立即检查当前界面和另一个使用该配置的入口，重启后再确认一次。
3. 在 `WindowsPreferences` 按类型核对 `_flags`、`_strings`、`_integers`、`_doubles`。只备份长期用户偏好，排除登录凭据、私信和临时任务状态。
4. 在 [Windows 设置测试](../test/windows_preferences_test.dart) 补充写入与恢复断言。特别检查显式保存的 `false`、`0` 和现有选择不会被默认值覆盖。

### 2. 修改有并发请求的操作

开始前记下操作属于哪个账号、房间、曲目或任务。异步返回后，在写状态、触发播放、覆盖文件或清除等待标记之前复核归属。界面的 `mounted` 只能证明组件尚在，不能证明结果仍属于当前会话。

| 复现顺序 | 应有结果 |
| --- | --- |
| A 曲断流，用户切到 B，A 的重试才返回 | B 继续播放，进度、歌词和媒体通知不回到 A |
| 在旧房发起操作，退出并进入新房，旧请求最后失败 | 旧错误不覆盖新房，旧请求的清理逻辑不解除新操作的等待状态。保留房间 epoch 和账号会话校验 |
| 同一首歌、子目录和音质连续点两次下载 | 运行中任务只执行一次。界面能区分“已在下载”和“已下载完成” |
| 接口拒绝、超时或用户取消授权 | 不显示成功，不留下永久加载状态。用户能重试或重新选择目录 |

测试可用两个 `Completer` 控制返回先后，先完成新请求，再让旧请求成功或失败。断言最终状态与副作用次数。一起听私信还要分别测试自己发出、好友发来、同一会话双向发送，夹具使用合成数据。

### 3. 改动播放界面、歌词或手势

- 使用统一动效入口。按下前后保持手势组件在树中的位置稳定。缩放回到原值时保留 `Transform.scale`，只把倍率设为 1。测试一次完整按下和松开恰好触发一次操作，拖动结束不误触点击。
- 透明度、模糊和渐变使用 `MotionCurves` 并限制取值。保留液态玻璃、底栏、波浪进度条的 `RepaintBoundary`。高频配置保留在 `_AppLiveScopes`，长列表不为每一行单独创建物理控制器。
- 在 0.5×、1×、2× 动效倍率及减少动态效果下对照同一播放时间。逐字歌词、音频进度、拖动定位应一致。截图能说明布局，手势丢失和时间漂移还需交互测试或录屏。
- 界面文案告诉用户发生了什么、下一步能做什么。例如目录授权丢失时提示“无法写入所选文件夹，请重新选择下载位置”。原始异常、服务地址和凭据不出现在提示或截图中。

### 4. 跨平台、网络与文件操作

- 新的原生调用先约定方法名、参数与单位、返回值、取消和失败行为。在通道常量、服务封装、原生处理器、[接口文档](INTERFACES.md)及[通道测试](../test/platform_channels_test.dart)中同步。原生变更要在相应平台重新编译并启动。
- 网易云媒体请求复用 [kNeteaseMediaHeaders](../lib/common/netease_network.dart)。直连规则改动对照 [DirectNetworkService](../lib/common/direct_network_service.dart) 与各端实现，检查全部域名后缀、子域名和仅名称相似的无关域名。验证开关往返、原代理恢复、Android 更新使用系统路由，以及 GitHub 更新仍可访问。
- 下载歌曲由 `DownloadManagerService` 调用现有 `songPlayInfo`、`songLyric` 和 `MusicStorage`。界面沿用 `showMd3eGlassToast`。下载更新和歌曲下载分开处理，不能把歌曲地址、身份信息交给安装包镜像。
- 应用更新与官网各有测速实现。客户端检查附件来源、摘要、分段响应和最终文件，官网另外验证浏览器跨域限制、手动切换与主按钮联动。测速成功不等于整包可安装。

## 怎样提交验证结果

先按改动选择[定向测试](TESTING.md)，再按[贡献指南](../CONTRIBUTING.md)完成提交前检查。以下示例可从仓库根目录直接运行。

```powershell
flutter test --no-pub test/playback_health_test.dart test/mobile_recovery_test.dart
flutter test --no-pub test/download_manager_test.dart test/music_storage_test.dart
flutter test --no-pub test/download_source_test.dart test/update_mirror_speed_test.dart test/linux_update_test.dart
```

在 [PR 模板](../.github/PULL_REQUEST_TEMPLATE.md) 写清触发条件、旧行为、新行为、实际运行的检查和未测项。区分模拟测试、编译成功和真机验证。下面是一种写法，仅示范如何记录证据。

> 断网后切到下一首，再让上一首的请求返回。测试确认当前曲目和进度未被覆盖。尚未验证 Android 锁屏下从 Wi-Fi 切到移动网络的行为。

Linux 实测注明 `XDG_SESSION_TYPE`。X11 冒烟结果不代表 Wayland。Windows 普通 PR 默认不构建安装包，改动 Runner 时附上本地编译及启动结果。界面截图与录屏先脱敏，详见[安全策略](../SECURITY.md)。

## 文档随行为一起维护

| 变化 | 同步位置 |
| --- | --- |
| 用户可见功能、安装入口 | [README](../README.md) 和对应[发布说明](../release-notes/) |
| 模块职责、依赖方向、协作约束 | [AGENTS.md](../AGENTS.md) 和[架构](ARCHITECTURE.md) |
| 通道、持久化、网络或同步协议 | [接口契约](INTERFACES.md)，一起听另核对[邀请文档](LISTEN_INVITE.md) |
| 动效、皮肤格式 | [动效系统](MOTION_DESIGN_SYSTEM.md)、[皮肤规范](SKIN_SPEC.md) |
| 测试入口、构建或部署流程 | [测试索引](TESTING.md)、[构建与发布](BUILD_AND_RELEASE.md) |

正式发版时将 README、AGENTS 和相关开发文档的更新一并纳入发版提交。版本号与附件检查由工作流执行，文档是否准确反映行为仍需人工核对。
