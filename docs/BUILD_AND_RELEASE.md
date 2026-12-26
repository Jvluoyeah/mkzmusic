# 构建、打包、发版与官网部署指南

本文档说明月律在 Windows、macOS、Linux、Android 四端的本地构建要求、CI 流水线门禁、正式发版流程与官网原子部署规范。

---

## 1. 本地开发环境要求

- **Flutter SDK**：`stable` 频道（Dart `>= 3.10.0 < 4.0.0`）
- **Node.js**：`18+`（用于运行官网测试 `test/website.test.cjs`）

### 各平台原生依赖

| 平台 | 工具链与依赖 | 运行 / 构建命令 |
| :--- | :--- | :--- |
| **Windows (x64)** | Visual Studio（含「使用 C++ 的桌面开发」与 MSVC）、打包安装器需 Inno Setup 6 | `flutter run -d windows`<br>`flutter build windows --release --no-pub`<br>`./windows/installer/package.ps1 -ReleaseDir build/windows/x64/runner/Release` |
| **Android (APK)** | JDK 21、Android SDK（Platform & Build-Tools） | `flutter run -d <device>`<br>`flutter build apk --release --no-pub` |
| **macOS (Universal)** | Xcode + CocoaPods（通用架构 `x86_64` + `arm64`） | `flutter run -d macos`<br>`flutter build macos --release --no-pub`<br>`lipo "$BIN" -verify_arch x86_64 arm64` |
| **Linux (x86_64)** | `clang cmake ninja-build pkg-config libgtk-3-dev libdbusmenu-glib-dev libgirepository1.0-dev libgtk-layer-shell-dev libmpv-dev libepoxy-dev liblzma-dev imagemagick desktop-file-utils rpm rpm2cpio cpio` | `flutter run -d linux`<br>`flutter build linux --release --no-pub`<br>`bash linux/package-deb.sh`<br>`bash linux/package-rpm.sh`<br>`bash linux/package-appimage.sh ./linuxdeploy` |

### 平台专项构建注意事项

- **Windows (MSVC `/W4 /WX`)**：`windows/runner/` 下所有 `.h` / `.cpp` / `.cc` / `.c` 必须保持**纯 ASCII**（包括注释与字符串字面量），避免代码页警告中断构建。便携版压缩包需随 `Release` 目录一并打包当前 MSVC x64 CRT 运行库（`Microsoft.VC*.CRT\*.dll`）。
- **Linux (`linux/ayatana.cmake`)**：CMake 配置阶段会拉取并编译 `libayatana-appindicator-glib`（GPL-3.0-only）以提供现代托盘协议支持；打包产物涵盖 `.deb`、`.rpm` 与 `.AppImage`。验收时务必记录 `XDG_SESSION_TYPE`（区分 X11 与 Wayland）。
- **macOS**：校验通用二进制架构时文件路径必须位于参数之前：`lipo "$BIN" -verify_arch x86_64 arm64`。
- **Android 签名延续性**：包名固定为 `com.mikazsuki.playlist`，正式发版必须递增 `pubspec.yaml` 的 `+N` (`versionCode`) 并沿用同一签名证书以保证用户无缝覆盖升级；禁止向仓库新增未加密的新密钥文件。

---

## 2. GitHub Actions CI 流水线（[`.github/workflows/build.yml`](../.github/workflows/build.yml)）

流水线遵循最小权限原则（顶层 `contents: read`，仅 `release` 任务授予 `contents: write`），包含以下阶段：

1. **`verify`（每次 PR / push / tag 必跑，15 分钟超时）**：
   - Windows Runner 纯 ASCII 字节校验
   - 仓库链接一致性与 `pubspec.yaml` / `app_update_service.dart` 版本同步校验（打 `v*` 标签时同时强制校验 `release-notes/vX.Y.Z.md` 非空存在）
   - `dart analyze lib test`
   - `flutter test --no-pub --concurrency=2`
   - `node --test test/website.test.cjs`
2. **四端并行构建**：
   - `build-android`：构建 Release APK 并用 `aapt2` 验证系统媒体通知图标资源完整。
   - `build-macos`：构建 Universal Release `.app`、`lipo` 双架构校验并打包 `.dmg`。
   - `build-windows`（打标签或手动 `workflow_dispatch` 勾选时执行）：构建 Release、打包含 VC++ CRT DLL 的便携 `.zip` 与 Inno Setup `Setup.exe`。
   - `build-linux`：构建 Release、运行 C++ `tray_indicator_test` 单元测试、打包 `.deb`/`.rpm`/`.AppImage`，并在 Xvfb/Openbox X11 环境下对 AppImage 与已安装 DEB 执行冒烟截图测试（`linux/smoke-x11.sh`）。
3. **`release`**：仅在 `verify` 与所有已启用平台均成功时发布 GitHub Release（`v*` 标签发布正式版并校验全部 7 份平台产物完整；`main` 推送更新 `latest` 预发布快照）。

---

## 3. 正式发版流程

1. **三处版本严格同步**：
   - [`pubspec.yaml`](../pubspec.yaml)：递增 `version: X.Y.Z+N`（`+N` 严格递增）。
   - [`lib/common/app_update_service.dart`](../lib/common/app_update_service.dart)：同步 `static const String currentVersion = 'X.Y.Z';`（同时保留仓库 GitHub URL 原始字面量供 CI 校验）。
   - [`release-notes/vX.Y.Z.md`](../release-notes/)：撰写消费级中文更新说明（不暴露底层开发术语）；如需强制旧版本升级，在文件首部或末尾加入 `<!-- force-update -->` 或 `<!-- force-update-from: A.B.C -->`。
2. **顺带同步相关开发文档与 README**：
   - 核对本版本新增或变更的特性、模块职责、原生通道/HTTP 接口、动效规范与测试套件，同步更新 [`README.md`](../README.md)、[`AGENTS.md`](../AGENTS.md) 以及 [`docs/`](.) 下受影响的文档（`ARCHITECTURE.md`、`INTERFACES.md`、`MOTION_DESIGN_SYSTEM.md`、`TESTING.md` 等），与发版提交一并合入。
3. **发版前全量本地校验**：
   ```powershell
   dart analyze lib test
   flutter test --no-pub --concurrency=2
   node --test test/website.test.cjs
   git diff --check
   ```
4. **提交、打标签并推送**（**严禁**附加 `[skip ci]`）：
   ```powershell
   git add -A
   git commit -m "chore(release): bump to vX.Y.Z ..."
   git tag -a vX.Y.Z -m "月律 vX.Y.Z"
   git push origin main vX.Y.Z
   ```

---

## 4. 官网原子部署与双域名核验

线上发布页源码位于 [`website/`](../website/)（独立静态目录，线上路径 `/var/www/mikazsuki-music`）。更新线上页面或媒体资源时必须遵守原子部署流程：

1. **先备份**：备份线上原 `index.html`（如 `index.html.before-vXYZ-YYYYMMDD`），涉及静态媒体更新时先备份整目录。
2. **校验后原子替换**：上传到临时暂存路径，校验 SHA-256 与关键仓库常量 `const REPO = 'Jvluoyeah/mkzmusic'` 无误后，先替换媒体资源、最后通过 `install` + `mv -f` 原子替换 `index.html`。
3. **双域名核验**：同时验证以下入口均返回 `HTTP 200` 且校验和与本地一致：
   - `https://music.mikazsuki.top/` 与 `https://music.mikazsuki.top/api/releases`
   - `https://mikazsuki.top/music/` 与 `https://mikazsuki.top/music/api/releases`
