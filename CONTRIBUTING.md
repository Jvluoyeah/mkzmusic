# 参与贡献 — Mikazsuki's Playlist

欢迎参与 **Mikazsuki's Playlist**（`Jvluoyeah/mkzmusic`）的开发、测试与文档完善！如果你使用 AI 编程助手协作，请同时阅读仓库根目录的 [`AGENTS.md`](AGENTS.md)。

## 1. 分支与提交规范

- **默认分支**：`main`（保持随时可构建、可发布状态）。
- **分支命名**：从最新 `main` 检出独立分支：
  - 新功能：`feat/<简短描述>`
  - Bug 修复：`fix/<简短描述>`
  - 文档/配置：`docs/<简短描述>`、`chore/<简短描述>`
- **提交信息**：采用 `<type>(<scope>): <description>` 格式，仓库内置提交模板 [`.gitmessage`](.gitmessage)（可在本地执行 `git config commit.template .gitmessage` 启用），常用 `type` 包括 `feat`、`fix`、`ui`、`refactor`、`perf`、`test`、`docs`、`chore`：
  - `fix(together): prevent duplicate queue submission on rapid tap`
  - `feat(tray): add Windows system tray playback menu`
  - `docs: update release verification checklist [skip ci]`
- **`[skip ci]` 使用规则**：仅纯文档提交可附加 `[skip ci]`，避免触发不必要的构建；任何源码或工作流修改不得携带 `[skip ci]`。

## 2. 开发与测试流程

### 环境准备
- Flutter stable（Dart 3.10+）
- Windows：Visual Studio（含「使用 C++ 的桌面开发」）
- Android：JDK 21 与 Android SDK
- macOS：Xcode
- Linux：Ubuntu / Kubuntu 24.04 及 GTK3、libmpv 开发依赖（参考 `.github/workflows/kubuntu.yml`）
- 官网脚本测试：Node.js 18+

### 本地检查
在提交 PR 前，请务必运行：

```bash
git fetch origin
git switch main
git pull --ff-only
# 在你的功能分支开发完成后：
dart analyze lib test
flutter test --no-pub --concurrency=2
node --test test/website.test.cjs
git diff --check
```

## 3. PR 审核标准

为了让评审高效顺畅，每个 PR 需满足以下条件：

1. **单一职责**：一个 PR 聚焦解决一个明确问题或功能，避免混入不相关的重构或全仓格式化。
2. **先复现后修复**：修复逻辑缺陷时，优先补充最小自动化回归测试。
3. **模板完整**：如实填写 [`.github/PULL_REQUEST_TEMPLATE.md`](.github/PULL_REQUEST_TEMPLATE.md)，注明复现步骤、覆盖平台与**未测项**。
4. **UI 变更附截图**：涉及界面或布局改动时，提供桌面与窄屏截图，且**必须遮盖账号、私信、邀请链接等隐私信息**。
5. **原生改动必编译**：修改 `windows/`、`android/`、`macos/`、`linux/` 原生代码后，需完成实际编译与启动验证，不能仅依赖 Flutter 热重载。
6. **无敏感信息与产物**：严禁提交构建缓存、安装包、签名密钥、Cookie、Token 或服务器凭据。
7. **CI 通过**：PR 触发的自动化构建/检查需全部通过后方可合并。

## 4. 问题反馈

提交 [Issue](https://github.com/Jvluoyeah/mkzmusic/issues) 时请附上：
- 操作系统及版本（Linux 请注明 `XDG_SESSION_TYPE` 为 X11 或 Wayland）
- 播放器版本号（可在 **设置 → 检查更新与关于** 查看）
- 最小复现步骤、预期行为与实际表现（截图请脱敏）

## 5. 行为与合规

Mikazsuki's Playlist 是独立开发的第三方客户端，与网易云音乐官方无隶属关系。请勿在仓库中提交任何破解版权限制、泄露第三方私密凭据或破坏官方接口安全机制的代码。
