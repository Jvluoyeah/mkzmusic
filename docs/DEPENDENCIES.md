# 月律（Lunote）Flutter 依赖库清单

本文档记录月律在 [`pubspec.yaml`](../pubspec.yaml) 中声明的全部直接 Flutter / Dart 依赖库及 [`pubspec.lock`](../pubspec.lock) 当前锁定版本（SDK 要求：`Dart >=3.10.0 <4.0.0`）。

---

## 1. 运行时依赖（`dependencies`）

### 1.1 架构、状态管理与路由

| 库名 | 声明约束 | 锁定版本 | 用途说明 |
| :--- | :--- | :--- | :--- |
| `flutter_riverpod` | `^3.0.3` | `3.0.3` | 纯手写 Riverpod 3 全局与页面状态管理 |
| `go_router` | `^17.0.1` | `17.0.1` | 跨端声明式路由与页面转场管理 |
| `rxdart` | `^0.28.0` | `0.28.0` | 播放状态与事件流的响应式组合处理 |

### 1.2 音视频播放与媒体会话

| 库名 | 声明约束 | 锁定版本 | 用途说明 |
| :--- | :--- | :--- | :--- |
| `just_audio` | `^0.10.5` | `0.10.5` | Android 音频播放引擎（ExoPlayer） |
| `media_kit` | `^1.2.6` | `1.2.6` | Windows / macOS / Linux 桌面端音频与媒体播放引擎（libmpv） |
| `media_kit_video` | `^2.0.0` | `2.0.1` | MV 视频画面渲染组件 |
| `media_kit_libs_video` | `^1.0.6` | `1.0.7` | `media_kit` 跨端原生 libmpv / FFmpeg 依赖库 |
| `audio_service` | `^0.18.18` | `0.18.18` | 系统后台音频服务、锁屏/通知栏媒体控制与 `MediaItem` 模型 |
| `audio_service_mpris` | `^0.2.1` | `0.2.1` | Linux 桌面媒体控制，通过 MPRIS 发布播放状态与歌曲信息（MIT） |
| `dbus` | `^0.7.11` | `0.7.11` | Linux MPRIS 会话注册、属性读写与信号通知。沿用原间接依赖，未修改库源码（MPL-2.0） |
| `audio_session` | `^0.2.2` | `0.2.2` | 音频焦点管理、来电打断与蓝牙/耳机拔出事件监听 |

### 1.3 UI 视觉、动效与交互组件

| 库名 | 声明约束 | 锁定版本 | 用途说明 |
| :--- | :--- | :--- | :--- |
| `liquid_glass_widgets` | `^1.33.0` | `1.33.0` | 真实光学折射液态玻璃材质与可拖动悬浮胶囊底栏 |
| `flutter_physics` | `^0.2.3` | `0.2.3` | 物理弹簧模拟引擎（统一封装于 `lib/core/motion/`） |
| `cached_network_image` | `^3.4.1` | `3.4.1` | 专辑封面与歌单图片的磁盘/内存缓存加载 |
| `scrollable_positioned_list` | `^0.3.8` | `0.3.8` | 按索引精准定位的滚动歌词与长列表控制 |
| `qr_flutter` | `^4.1.0` | `4.1.0` | 网易云扫码登录与一起听邀请二维码生成 |

### 1.4 网络、加解密与字符编码

| 库名 | 声明约束 | 锁定版本 | 用途说明 |
| :--- | :--- | :--- | :--- |
| `dio` | `^5.8.0` | `5.8.0+1` | HTTP 客户端（网易云接口请求、歌曲/安装包下载、皮肤商店通信） |
| `connectivity_plus` | `^6.1.5` | `6.1.5` | 网络连接与 Wi-Fi / 移动流量状态监测（用于移动流量独立音质） |
| `crypto` | `^3.0.6` | `3.0.6` | MD5 / SHA-256 哈希计算（协议签名与更新包完整性校验） |
| `pointycastle` | `^3.9.1` | `3.9.1` | AES / RSA 密码学实现（纯 Dart 网易云 WEAPI / EAPI 协议加解密） |
| `charset` | `^2.0.1` | `2.0.1` | 本地 GBK / Shift-JIS 等非 UTF-8 歌词文件编码识别与解码 |

### 1.5 存储、文件系统与系统桥接

| 库名 | 声明约束 | 锁定版本 | 用途说明 |
| :--- | :--- | :--- | :--- |
| `shared_preferences` | `^2.3.0` | `2.5.4` | 跨端键值配置持久化 |
| `shared_preferences_platform_interface` | `^2.4.1` | `2.4.1` | Windows 自定义带锁原子备份存储（`WindowsPreferences`）实现的平台接口 |
| `path_provider` | `^2.1.5` | `2.1.5` | 获取系统文档、下载、缓存与应用支持目录 |
| `path` | `^1.9.0` | `1.9.1` | 跨平台路径拼接与规范化 |
| `file_picker` | `^10.3.0` | `10.3.10` | 本地音乐扫描、下载目录选择、云盘上传与皮肤/取色图片选择 |
| `archive` | `^4.0.0` | `4.7.1` | `.zip` 皮肤包安全解压与导出打包 |
| `window_manager` | `^0.5.0` | `0.5.0` | 桌面端无边框窗口、全屏切换、迷你模式与窗口状态控制 |
| `flutter_displaymode` | `^0.7.0` | `0.7.0` | Android 高刷新率显示模式启用 |

---

## 2. 开发与测试依赖（`dev_dependencies`）

| 库名 | 声明约束 | 锁定版本 | 用途说明 |
| :--- | :--- | :--- | :--- |
| `flutter_test` | SDK 内置 | SDK 内置 | Flutter 单元与组件测试框架 |
| `flutter_lints` | `^5.0.0` | `5.0.0` | Dart / Flutter 静态代码规范规则集 |

---

## 3. 附：平台侧外部原生依赖

- **Linux 系统托盘**：`libayatana-appindicator-glib`（通过 [`linux/ayatana.cmake`](../linux/ayatana.cmake) 集成，配合 `libgtk-layer-shell` 实现 Wayland 悬浮歌词层）。
- **其他跨端系统能力**（桌面/任务栏/菜单栏/悬浮歌词、Windows 系统托盘与全局热键、WASAPI 音频峰值计、Android 物理网络 VPN 绕过、SAF/macOS 安全书签目录授权等）均为项目自研原生代码，未额外引入第三方 Flutter 插件。
