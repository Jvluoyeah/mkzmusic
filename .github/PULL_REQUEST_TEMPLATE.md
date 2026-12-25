## 改动摘要

<!-- 简要说明本次 PR 解决了什么问题或新增了什么功能，关联相关 Issue（如 Fixes #123） -->

## 根因与方案

<!-- 若为 Bug 修复，请说明根因与修复思路；若为新功能，请简述设计取舍 -->

## 影响范围

- [ ] Windows (x64)
- [ ] macOS (Universal)
- [ ] Linux x86_64 (DEB / RPM / AppImage)
- [ ] Android (APK)
- [ ] 官网 (`website/`)
- [ ] 文档 / CI / 构建脚本

## 复现与验证步骤

1. 
2. 
3. 

### 实机验证与未测项

- **已验证环境**：<!-- 例如 Windows 11 23H2 / Android 14 / Ubuntu 24.04 (X11/Wayland) -->
- **未测项 / 已知限制**：<!-- 明确说明未覆盖的平台或场景，不要留空或含糊带过 -->

## 界面截图（如涉及 UI 改动）

<!-- 请同时附上桌面端与窄屏（如 350px–390px）截图，并确保遮盖账号、私信与邀请链接 -->

## 提交前自查清单

- [ ] 已运行 `dart analyze lib test`，无新增 error / warning
- [ ] 已运行 `flutter test --no-pub --concurrency=2`，所有用例通过
- [ ] 如修改 `website/`，已运行 `node --test test/website.test.cjs`
- [ ] 如修改原生代码（`windows/`、`android/`、`macos/`、`linux/`），已完成对应平台重新编译验证（非仅热重载）
- [ ] 已检查 `git diff --cached`：无构建目录产物、无签名密钥/密码/Cookie/私信或个人数据
- [ ] 仅格式化本次改动的文件，未引入无关 diff
- [ ] 代码改动提交未误加 `[skip ci]`
