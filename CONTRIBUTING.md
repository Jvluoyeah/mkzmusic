# 参与贡献 — 月律

欢迎参与 **月律**（`Jvluoyeah/mkzmusic`）的开发、测试与文档完善！开始前建议一并阅读：
- 工程协作与红线：[`AGENTS.md`](AGENTS.md)
- 按改动选择代码入口、回归场景和验收证据，见[开发与评审规范](docs/DEVELOPMENT_STANDARDS.md)。
- 系统架构与全量接口：[`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md)、[`docs/INTERFACES.md`](docs/INTERFACES.md)
- 构建发版与测试指南：[`docs/BUILD_AND_RELEASE.md`](docs/BUILD_AND_RELEASE.md)、[`docs/TESTING.md`](docs/TESTING.md)
- 安全与隐私策略：[`SECURITY.md`](SECURITY.md)

## 1. 分支与提交规范

- **默认分支**：`main`（保持随时可构建、可发布状态）。
- **分支命名**：从最新 `main` 检出独立分支：
  - 新功能：`feat/<简短描述>`
  - Bug 修复：`fix/<简短描述>`
  - 文档/配置：`docs/<简短描述>`、`chore/<简短描述>`
- **提交信息**：采用 `<type>(<scope>): <description>` 格式，仓库内置提交模板 [`.gitmessage`](.gitmessage)（可在本地执行 `git config commit.template .gitmessage` 启用），常用 `type` 包括 `feat`、`fix`、`ui`、`refactor`、`perf`、`test`、`docs`、`chore`：
  - `fix(together): prevent duplicate queue submission on rapid tap`
  - `feat(tray): add Windows system tray playback menu`
  - `docs(release): update verification checklist [skip ci]`
- **`[skip ci]` 使用规则**：仅纯文档提交可附加 `[skip ci]`，避免触发不必要的构建；任何源码或工作流修改不得携带 `[skip ci]`。
- **行尾与编码约定**：仓库通过 [`.gitattributes`](.gitattributes) 与 [`.editorconfig`](.editorconfig) 统一编码为 UTF-8，源码/脚本统一 LF（仅 Windows 原生脚本 `.ps1`/`.iss`/`.bat`/`.rc` 为 CRLF）。

## 2. 开发与测试流程

### 环境准备
- Flutter stable（Dart 3.10+）
- Windows：Visual Studio（含「使用 C++ 的桌面开发」）
- Android：JDK 21 与 Android SDK
- macOS：Xcode
- Linux：GTK3、`libdbusmenu-glib-dev`、`libgtk-layer-shell-dev`、`libmpv-dev`、`rpm` 等依赖（完整清单见 [`docs/BUILD_AND_RELEASE.md`](docs/BUILD_AND_RELEASE.md) 与 [`.github/workflows/build.yml`](.github/workflows/build.yml)）
- 官网脚本测试：Node.js 18+

### 本地检查
在工作区干净时从最新的远端主分支创建独立分支。以下示例使用一次播放恢复修复作为分支名。

```bash
git status -sb
git fetch origin main
git switch -c fix/playback-recovery origin/main
flutter pub get
```

开发期间按[测试索引](docs/TESTING.md)选最小复现用例。提交 PR 前运行以下检查。CI 的 `verify` 还会核对 Windows Runner 的 ASCII 编码、仓库地址及版本信息。

```bash
dart analyze lib test
flutter test --no-pub --concurrency=2
node --test test/website.test.cjs
git diff --check
git diff --cached --check
```

## 3. PR 审核标准

为了让评审高效顺畅，每个 PR 需满足以下条件：

1. **单一职责**：一个 PR 聚焦解决一个明确问题或功能，避免混入不相关的重构或全仓格式化。
2. **先复现后修复**：修复逻辑缺陷时，优先补充最小自动化回归测试。
3. **模板完整**：如实填写 [`.github/PULL_REQUEST_TEMPLATE.md`](.github/PULL_REQUEST_TEMPLATE.md)，注明复现步骤、覆盖平台与**未测项**。
4. **UI 变更附截图**：涉及界面或布局改动时，提供桌面与窄屏截图，且**必须遮盖账号、私信、邀请链接等隐私信息**。
5. **原生改动必编译**：修改 `windows/`、`android/`、`macos/`、`linux/` 原生代码后，需完成对应平台重新编译与启动验证，不能仅依赖 Flutter 热重载；修改 Windows Runner C++ 代码须保持纯 ASCII。
6. **无敏感信息与产物**：严禁提交构建缓存、安装包、签名密钥、Cookie、Token 或服务器凭据。
7. **CI 通过**：PR 触发的 `verify` 和已启用的平台构建均须通过。普通 PR 默认不构建 Windows。涉及 Windows 原生改动时，附上对应的编译和启动结果。
8. **文档同步**：接口、配置或测试入口发生变化时，按[开发与评审规范](docs/DEVELOPMENT_STANDARDS.md)核对对应文档。正式发版同时更新 README、AGENTS 和受影响的开发文档。

## 4. 问题反馈

提交 [Issue](https://github.com/Jvluoyeah/mkzmusic/issues) 时请按内置表单模板填写：
- 操作系统、系统版本及桌面环境（Linux 注明 `XDG_SESSION_TYPE` 为 X11 或 Wayland）
- 播放器版本号（可在 **设置 → 检查更新与关于** 查看）
- 最小复现步骤、预期行为与实际表现（截图请脱敏）

## 5. 行为与合规

月律 是独立开发的第三方客户端，与网易云音乐官方无隶属关系。请勿在仓库中提交任何破解版权限制、泄露第三方私密凭据或破坏官方接口安全机制的代码。
