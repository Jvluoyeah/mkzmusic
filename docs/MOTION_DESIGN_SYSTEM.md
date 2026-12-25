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
| `lib/core/motion/motion_settings.dart` | Riverpod `motionProvider` + `SharedPreferences` 持久化配置 |
| `lib/core/motion/motion_presets.dart` | 集中维护 `Natural` / `Fluid` 弹簧刚度、阻尼、基准时长与等阻尼比速度倍率换算 |
| `lib/core/motion/motion_curves.dart` | 集中维护有界/时间敏感场景的原生缓动曲线（透明度、歌词、封面淡入、列表入场） |
| `lib/core/motion/motion_theme.dart` | `MotionTheme` `InheritedWidget`，统一融合用户偏好与系统无障碍减少动态效果 |
| `lib/core/motion/motion_controller.dart` | 封装 `PhysicsController` 的统一控制器，自动处理速度继承、中断与生命周期释放 |
| `lib/core/motion/motion_widgets.dart` | 复用动效组件：`MotionPressScale`、`MotionFavoriteScale`、`MotionScale`、`MotionContainer`、`MotionSlideFadeEntrance`、`MotionDragDismissContainer` |
| `lib/core/motion/motion.dart` | 统一导出入口 |

## 2. 弹簧预设与速度倍率公式

统一质量 `mass = 1.0`：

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

### 动画速度倍率（`0.5×` – `2.0×`）

为在不改变回弹质感的前提下精确缩放弹簧速度，对任意速度倍率 $s$ 按如下公式变换刚度 $k$ 与阻尼 $c$：

$$k' = k \cdot s^2, \qquad c' = c \cdot s$$

由此自然频率 $\omega_n' = s \cdot \omega_n$ 精确加速 $s$ 倍，同时阻尼比 $\zeta' = \frac{c'}{2\sqrt{k'}} = \zeta$ 保持严格不变，绝不强行截断动画。

> **时间同步红线**：全局动画速度倍率绝不作用于音频播放、进度条或逐字歌词时间同步；`MotionThemeData.lyricsScrollDuration` 与 `speedScale` 保持严格解耦。

## 3. 组件接入与性能守则

1. **禁止对有界属性使用欠阻尼弹簧**：透明度、颜色渐变与模糊半径一律使用 `MotionCurves.effects` / `MotionCurves.coverCrossfade`，并做 `clamp(0.0, 1.0)` 保护。
2. **禁止在长列表项中创建独立物理控制器**：歌单与歌曲列表仅使用轻量的 `MotionSlideFadeEntrance` 或零控制器渲染。
3. **保护液态玻璃渲染边界**：`Md3eLiquidGlass` 内外层与波浪进度条保持 `RepaintBoundary` 隔离；所有 `MotionController` 均在弹簧收敛至容差后自动停止，静止状态零后台 Ticker。
4. **减少动态效果模式**：当 `MotionTheme.of(context).isReduced` 为 `true` 时，自动关闭手势物理回弹、禁用位移与过冲，仅保留克制的短时淡入淡出反馈。
