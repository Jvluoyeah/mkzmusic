# 月律（Lunote）全局动画系统开发文档

本文档记录月律统一动画系统（Motion Design System）的架构设计、参数规范、使用约定与性能守则。

## 1. 架构概览

月律采用 **混合物理动画架构**：

- **物理连续交互（`flutter_physics ^0.2.3`, MIT）**：用于播放页展开/下拉收起、桌面悬浮导航胶囊、液态玻璃图标按钮、分段器/卡片形变、收藏弹跳、弹窗与手势释放，支持速度继承与中断反向连续运动。
- **原生曲线与时间同步（Flutter `Curve` / `Tween` / `AnimationController`）**：用于透明度、颜色、专辑封面交叉淡入淡出、列表轻量入场、以及对时间精度敏感的逐字歌词高亮与滚动。
- **统一抽象层（`lib/core/motion/`）**：业务组件仅导入 `package:mikazsukis_playlist/core/motion/motion.dart`，禁止直接依赖底层 `flutter_physics` 实现。

### 模块职责

| 文件 | 职责 |
| :--- | :--- |
| `lib/core/motion/motion_style.dart` | 定义 `MotionStyle`（`natural` / `fluid`）、`ReduceMotionMode` 与 8 个语义场景 `MotionScene` |
| `lib/core/motion/motion_settings.dart` | Riverpod `motionProvider` + `SharedPreferences` 持久化配置（含测试重置 `MotionNotifier.resetForTest()`） |
| `lib/core/motion/motion_presets.dart` | 集中维护 `Natural` / `Fluid` 弹簧刚度、阻尼、基准时长与等阻尼比速度倍率换算 |
| `lib/core/motion/motion_curves.dart` | 集中维护有界/时间敏感场景的原生缓动曲线 |
| `lib/core/motion/motion_theme.dart` | `MotionTheme` `InheritedWidget`，提供 `of(context)`（响应式）与 `maybeOf(context)`（非订阅读取） |
| `lib/core/motion/motion_controller.dart` | 封装 `PhysicsController` 的统一控制器：`animateTo`、`animateWithCurve`、`jumpTo`、`stop` 与速度继承 |
| `lib/core/motion/motion_widgets.dart` | 复用动效组件：`MotionPressScale`、`MotionFavoriteScale`、`MotionScale`、`MotionContainer`、`MotionSlideFadeEntrance`、`MotionDragDismissContainer`、`MotionSnapSheet` / `showMotionSnapSheet`（多档位物理吸附底部面板与内部滚动无缝衔接） |
| `lib/core/motion/motion.dart` | 统一导出入口 |

## 2. 弹簧预设、原生曲线与速度倍率公式

### 2.1 弹簧参数（统一 `mass = 1.0`）

| 场景 (`MotionScene`) | Natural 刚度 / 阻尼 | Fluid 刚度 / 阻尼 |
| :--- | :---: | :---: |
| `playerExpand`（播放页展开） | `220 / 28` | `175 / 19` |
| `navSwitch`（导航栏切换） | `340 / 34` | `250 / 21` |
| `liquidGlass`（液态玻璃交互） | `300 / 30` | `220 / 19` |
| `cardExpand`（卡片与选择器形变） | `260 / 30` | `200 / 20` |
| `buttonFeedback`（按钮反馈） | `500 / 40` | `360 / 25` |
| `favorite`（收藏强调） | `380 / 26` | `290 / 17` |
| `dialog`（弹窗与右键菜单） | `280 / 30` | `210 / 20` |
| `gestureRelease`（手势释放） | `280 / 32` | `210 / 20` |

### 2.2 原生缓动曲线（`MotionCurves`）

| 常量 | 用途 |
| :--- | :--- |
| `MotionCurves.effects` / `effectsFast` | 透明度、颜色、背景、玻璃光晕等有界过渡 |
| `MotionCurves.lyricsScroll` | 歌词自动滚动平滑缓动 |
| `MotionCurves.lyricsFill` | 逐字歌词填充（严格线性，保证时间同步） |
| `MotionCurves.listEntrance` | 歌单/列表项轻量入场 |
| `MotionCurves.coverCrossfade` | 专辑封面切换交叉淡入淡出 |
| `MotionCurves.fadeThrough` | Material 3 页面切换淡入淡出 |

### 2.3 动画速度倍率（`0.5×` – `2.0×`）

为在不改变回弹质感的前提下精确缩放弹簧速度，对任意速度倍率 $s$ 按如下公式变换刚度 $k$ 与阻尼 $c$：

$$k' = k \cdot s^2, \qquad c' = c \cdot s$$

由此自然频率 $\omega_n' = s \cdot \omega_n$ 精确加速 $s$ 倍，同时阻尼比 $\zeta' = \frac{c'}{2\sqrt{k'}} = \zeta$ 保持严格不变，绝不强行截断动画。

> **时间同步红线**：全局动画速度倍率绝不作用于音频播放、进度条或逐字歌词时间同步；`MotionThemeData.lyricsScrollDuration` 与 `speedScale` 保持严格解耦。

## 3. 设置入口与作用域隔离

- **设置界面**（**设置 → 动画与交互**）：提供动画风格（自然 / 流体）、动画速度滑条（`0.5×–2.0×`）、减少动态效果（跟随系统 / 开启 / 关闭）、歌词过渡动画开关、手势物理反馈开关，全部实时生效且持久化（同步纳入 `WindowsPreferences` 备份白名单）。
- **`_AppLiveScopes` 隔离**（[`lib/main.dart`](../lib/main.dart)）：`MotionTheme` 与 `Md3eGlassScope` 挂载在 `MaterialApp.builder` 内部，切换动效设置不会导致根 `MaterialApp` 重建或主题重算。

## 4. 组件接入与性能红线

1. **Element 树稳定红线**：在 `AnimatedBuilder` 内严禁按动画值条件切换 `return child` 与 `return Transform.scale(child: child)`（必须始终保持 `Transform.scale` 挂载），否则按下瞬间会卸载重建内部 `InkWell` / 手势识别器导致点击丢失。
2. **`of` vs `maybeOf` 订阅约定**：`build()` 内使用 `MotionTheme.of(context)` 响应实时切换；点击回调、手势回调或 `didUpdateWidget` 中优先使用不建立依赖的 `MotionTheme.maybeOf(context)`。
3. **禁止对有界属性使用欠阻尼弹簧**：透明度、颜色渐变与模糊半径一律使用 `MotionCurves.effects` / `MotionCurves.coverCrossfade`，并做 `clamp(0.0, 1.0)` 保护。
4. **禁止在长列表项中创建独立物理控制器**：歌单与歌曲列表仅使用轻量的 `MotionSlideFadeEntrance` 或零控制器渲染。
5. **保护液态玻璃渲染边界**：`Md3eLiquidGlass` 内外层与波浪进度条保持 `RepaintBoundary` 隔离；所有 `MotionController` 均在弹簧收敛至容差后自动停止，静止状态零后台 Ticker。
6. **减少动态效果模式**：当 `MotionTheme.of(context).isReduced` 为 `true` 时，自动关闭手势物理回弹、禁用位移与过冲（含顶部毛玻璃提示气泡过渡与底栏局部放大镜），仅保留克制的瞬时或短时状态反馈。
7. **底栏局部放大进度条（[`lib/widgets/dock_progress_scrubber.dart`](../lib/widgets/dock_progress_scrubber.dart)）**：
   - 使用 3 组 `MotionController.unbounded`（`MotionScene.liquidGlass` / `navSwitch` / `dialog`）与独立有界 `_opacityCtrl`（`MotionCurves.effects`）驱动放大镜弹起/收起、水平惯性跟随、拖动速度微倾斜以及上滑切换「精细调节 / 超精调节」时的光学视野缩放（`36s ↔ 18s ↔ 10s`），全部在独立 `AnimatedBuilder` 中重绘，不触发页面重建。
   - 外层包裹原始 `Listener` 并在拖动期挂载全局 `GestureBinding.instance.pointerRouter` 与生命周期监听，彻底避免 Android 手势竞技场或 `LongPressGestureRecognizer` 取消丢事件导致浮层残留。
8. **测试支持**：测试中可用 `MotionNotifier.resetForTest()` 重置静态缓存，完整用例见 [`test/motion_system_test.dart`](../test/motion_system_test.dart) 与 [`test/dock_progress_scrubber_test.dart`](../test/dock_progress_scrubber_test.dart)。
