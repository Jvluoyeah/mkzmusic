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
2. **平台构建与 `verify` 并行执行**。普通 PR 和主分支推送默认构建 Android、macOS、Linux。正式标签构建四端。手动运行非标签任务时按勾选的平台构建。
   - `build-android`：通过 `--target-platform` 与 `android/app/build.gradle` 的 `ndk.abiFilters` 收敛，连续构建 4 份共享统一 `versionCode` 的 Release APK（Universal + `arm64-v8a` + `armeabi-v7a` + `x86_64`），并用 `aapt2` 验证系统媒体通知图标资源完整、版本号一致及单架构包无多余原生 ABI 泄露。
   - `build-macos`：构建 Universal Release `.app`、`lipo` 双架构校验并打包 `.dmg`。
   - `build-windows`（打标签或手动 `workflow_dispatch` 勾选时执行）：构建 Release、打包含 VC++ CRT DLL 的便携 `.zip` 与 Inno Setup `Setup.exe`。
   - `build-linux`：构建 Release、运行 C++ `tray_indicator_test` 单元测试、打包 `.deb`/`.rpm`/`.AppImage`，并在 Xvfb/Openbox X11 环境下对 AppImage 与已安装 DEB 执行冒烟截图测试（`linux/smoke-x11.sh`）。
3. **`release`** 等待验证与已启用的平台构建完成。PR 不发布。推送或手动运行时，`v*` 标签校验全部 10 份非空附件（含 4 份 Android APK）并自动生成各平台 Shields.io 快捷下载菜单后发布正式版，非标签任务会更新 `latest` 预发布快照。手动构建前留意这个发布副作用。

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
4. **复核并提交**。只暂存本次发版涉及的文件，包括新增的版本说明和相关文档。检查 `git status --short`、`git diff --cached` 和 `git diff --cached --check`。正式发版提交严禁附加 `[skip ci]`。
5. **从已合入主分支的发版提交打标签**。以下命令在仓库根目录执行。先将示例版本号替换为本次发布版本，确认远端主分支顶端就是已通过验证的提交，再执行第二段。

   ```powershell
   $tag = 'vX.Y.Z'
   git fetch --no-tags origin main
   if ($LASTEXITCODE) { throw '同步失败，请检查远端状态' }
   $commit = git rev-parse --verify origin/main
   git log -1 --oneline $commit
   $version = git show "${commit}:pubspec.yaml" | Select-String '^version:'
   $version
   ```

   ```powershell
   if ($tag -notmatch '^v\d+\.\d+\.\d+$') { throw '请填写正式版本号' }
   if ("$version" -notmatch ('^version:\s+' + [regex]::Escape($tag.Substring(1)) + '\+\d+\s*$')) {
     throw '标签与待发布提交的版本不一致'
   }
   git tag -a $tag $commit -m "月律 $tag"
   if ($LASTEXITCODE) { throw '未创建新标签，请核对已有标签' }
   git push origin "refs/tags/$tag"
   ```

   只推送已确认的新标签。推送失败时先核对远端标签和流水线状态，不要强推覆盖已有正式版。

---

## 4. 官网原子部署与双域名核验

线上发布页源码位于 [`website/`](../website/)（独立静态目录，线上路径 `/var/www/mikazsuki-music`）。更新线上页面或媒体资源时必须遵守原子部署流程：

1. **先备份**：备份线上原 `index.html`（如 `index.html.before-vXYZ-YYYYMMDD`），涉及静态媒体更新时先备份整目录。
2. **校验后原子替换**。涉及反代配置时一并备份原配置。上传至目标文件系统的临时路径，校验 SHA-256 与仓库常量 `const REPO = 'Jvluoyeah/mkzmusic'`。替换前用 `caddy validate --config <配置路径>` 验证将要使用的配置。先更新媒体资源，最后原子替换首页。
3. **双域名核验**。确认以下入口均返回 `HTTP 200`。静态首页对比部署文件的 SHA-256，动态清单对比最新正式标签、附件名、大小和摘要。若缓存尚未刷新，稍后复查。
   - `https://music.mikazsuki.top/` 与 `https://music.mikazsuki.top/api/releases`
   - `https://mikazsuki.top/music/` 与 `https://mikazsuki.top/music/api/releases`
