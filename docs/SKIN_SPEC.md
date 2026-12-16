# Mikazsuki's Playlist 皮肤开发规范（v1）

本规范定义 **Mikazsuki's Playlist** 的自定义皮肤包格式（`schemaVersion: 1`），让开发者与创作者可以在**不改动任何底层播放、账号、一起听或同步逻辑**的前提下，自由定制全平台（Windows / macOS / Linux / Android）的视觉风格。

---

## 1. 设计边界与安全原则

- **纯声明式外观**：皮肤包仅包含 JSON 配置与静态图片资源，不包含可执行脚本，不访问网络，也不干预任何播放或业务流程。
- **跨平台一致**：同一份皮肤包可直接导入 Windows、macOS、Linux（Debian/Ubuntu）和 Android 客户端。
- **严格校验与安全回退**：
  - 导入和启动扫描时会自动校验版本、标识、颜色格式与数值边界；
  - 所有图片路径必须位于皮肤目录内，禁止绝对路径、`..` 上级跳转或盘符路径；
  - 若当前启用的皮肤被删除或损坏，播放器会自动回退至内置「默认皮肤」，不会闪退或白屏。

---

## 2. 皮肤包组织方式

播放器支持两种分发与导入形态：

### 方式 A：单文件皮肤（适合纯配色与圆角主题）
直接分享单个 `.json` 文件（推荐命名 `<skin-id>.mkzskin.json` 或 `skin.json`），在播放器 **设置 → 皮肤中心 → 导入皮肤文件** 即可应用。

### 方式 B：压缩包 / 文件夹皮肤（推荐，适合带自定义背景图的主题）
```text
my-skin-id/
├── skin.json          # 必填：皮肤主配置文件
└── assets/
    └── background.jpg # 可选：背景图（支持 .png / .jpg / .jpeg / .webp）
```
将上述目录打包为 `.zip`（支持根目录直接放 `skin.json` 或包含一层子文件夹），即可在 **设置 → 皮肤中心** 直接点击 **导入皮肤包 (.zip/.json)** 或 **上传皮肤到商店**，无需手动解压；桌面端本地调试时也可直接选择「导入文件夹」。

---

## 3. `skin.json` 完整字段说明

完整示例可参考 [`docs/examples/midnight-vinyl/skin.json`](examples/midnight-vinyl/skin.json)。

### 3.1 顶层元数据

| 字段 | 类型 | 必填 | 默认值 | 说明 |
| :--- | :--- | :---: | :--- | :--- |
| `schemaVersion` | `int` | 是 | — | 规范版本，当前固定为 `1` |
| `id` | `string` | 是 | — | 皮肤唯一标识，正则 `^[a-z0-9][a-z0-9_-]{1,47}$`；不可使用保留名 `default` |
| `name` | `string` | 是 | — | 皮肤显示名称（建议 2–12 字） |
| `version` | `string` | 否 | `"1.0.0"` | 语义化版本号 |
| `author` | `string` | 否 | `"匿名作者"` | 作者署名 |
| `description` | `string` | 否 | `""` | 简短介绍（设置页卡片展示，建议不超过 36 字） |
| `mode` | `string` | 否 | — | 切换皮肤时的推荐明暗模式：`light`、`dark` 或 `system`（切换后用户仍可自由更改） |

### 3.2 色彩系统 `palette`

颜色值支持 `#RGB`、`#RRGGBB`、`#AARRGGBB`、`0xRRGGBB`、`0xAARRGGBB`（不区分大小写）。

| 字段 | 类型 | 说明 |
| :--- | :--- | :--- |
| `palette.seed` | `color` | 主题种子色，用于自动派生整套 Material 3 色板 |
| `palette.scheme` | `string` | 色板算法：`expressive`（灵动表现）、`vibrant`（鲜明撞色）、`tonalSpot`（柔和雅致）、`monochrome`（极简黑白） |
| `palette.light` | `object` | 浅色模式下的精准颜色覆写（可选） |
| `palette.dark` | `object` | 深色模式下的精准颜色覆写（可选） |

`palette.light` 与 `palette.dark` 均支持以下覆写键：

| 键名 | 作用区域 |
| :--- | :--- |
| `primary` | 主强调色（按钮、选中态、进度条） |
| `onPrimary` | 主强调色上的文字与图标色 |
| `secondary` | 次强调色与辅助徽标 |
| `surface` | 页面主背景色 |
| `surfaceContainer` | 卡片与面板底色 |
| `surfaceContainerHigh` | 输入框、标签、次级容器底色 |
| `onSurface` | 主文字颜色 |
| `onSurfaceVariant` | 次要说明文字与未选中图标色 |
| `outline` | 卡片与输入框描边色 |

### 3.3 形状与边框 `shape`

| 字段 | 类型 | 范围 / 可选值 | 说明 |
| :--- | :--- | :--- | :--- |
| `cardRadius` | `number` | `0` – `40` | 卡片、输入框圆角半径（dp） |
| `itemRadius` | `number` | `0` – `32` | 列表项与小控件圆角半径（dp） |
| `buttonStyle` | `string` | `pill` / `rounded` | 按钮与导航指示器形态：胶囊形或圆角矩形 |
| `buttonRadius` | `number` | `0` – `32` | `buttonStyle` 为 `rounded` 时的按钮圆角 |
| `showBorder` | `bool` | `true` / `false` | 是否显示卡片与输入框边框 |
| `borderWidth` | `number` | `0` – `3` | 边框线宽（dp） |

### 3.4 背景层与材质 `surface`

| 字段 | 类型 | 范围 / 可选值 | 默认值 | 说明 |
| :--- | :--- | :--- | :--- | :--- |
| `backgroundImage` | `string` | 皮肤目录内相对路径 | — | 全局背景图（如 `"background.jpg"` 或 `"assets/bg.webp"`） |
| `backgroundFit` | `string` | `cover` / `contain` / `fill` / `fitWidth` / `fitHeight` | `"cover"` | 背景图铺放方式 |
| `backgroundOpacity` | `number` | `0.0` – `1.0` | `0.24` | 背景图不透明度，建议 `0.15`–`0.35` 以保证文字可读性 |
| `backgroundBlur` | `number` | `0` – `40` | `0` | 高斯模糊半径（sigma），建议 `8`–`18` |
| `cardOpacity` | `number` | `0.25` – `1.0` | `1.0` | 卡片不透明度（配合背景图时建议 `0.82`–`0.92`） |
| `overlayScrim` | `color` | 颜色值 | — | 背景图之上的柔光/压暗遮罩色 |
| `overlayOpacity` | `number` | `0.0` – `0.85` | `0.0` | 遮罩不透明度 |

### 3.5 字体与歌词 `typography` & `lyrics`

| 字段 | 类型 | 说明 |
| :--- | :--- | :--- |
| `typography.fontFamily` | `string` | 字体家族名（需系统已安装或为内置 `NotoSansSC`） |
| `typography.titleWeight` | `int` | 标题字重（如 `500`、`600`、`700`、`800`） |
| `lyrics.activeColor` | `color` | 当前高亮歌词推荐色 |
| `lyrics.inactiveColor` | `color` | 非当前行歌词推荐色 |
| `lyrics.outlineColor` | `color` | 歌词描边色（支持带透明通道 `#AARRGGBB`） |

---

## 4. 本地开发与热重载流程

1. 打开播放器 **设置 → 皮肤中心**，点击 **导出皮肤模板**，快速生成一份基于当前外观的 `skin.json`。
2. 桌面端点击 **打开皮肤目录**，在本地 `skins/<你的皮肤ID>/` 下编辑 `skin.json` 并放入背景图（如需要）。
3. 保存修改后，点击「皮肤中心」右上角的 **重新扫描** 图标即可实时预览效果，无需重启应用。
4. 调试完成后，可点击 **上传皮肤到商店** 将作品直接发布到线上皮肤商店（单次上传含背景图不超过 5 MB，背景图片不超过 3 MB，需使用未占用的 `id`）。上传成功后本设备会自动保存该皮肤的管理凭证，后续可在「线上商店」卡片右上角直接点击 **发布新版更新**（保持相同 `id`、递增 `version`）或 **从商店下架**，已下载旧版的用户也会自动看到「更新」按钮。

---

## 5. 发布与分享前自查

- [ ] `id` 使用小写字母、数字、`-` 或 `_`，未与内置皮肤（`default`、`phase-39`、`phase-39-lite`）重名；
- [ ] 同时检查 **浅色** 与 **深色** 模式下的文字对比度（尤其是 `onSurface` 与 `surface` / `surfaceContainer`）；
- [ ] 若包含背景图，分辨率控制在 2560px 以内、体积建议小于 2 MB，且在 350px 窄屏与 1440px 宽屏下均清晰可读；
- [ ] 皮肤包内不含隐私截图、Cookie 或无关系统文件（如 `.DS_Store`、`Thumbs.db`）。
