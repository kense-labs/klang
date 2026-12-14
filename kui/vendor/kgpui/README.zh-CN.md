# kgpui

[English](README.md) | 简体中文

**kgpui** 是使用 K 语言编写的企业级 GUI 框架，面向 **100% 无缝替换 Rust GPUI** 而设计，零 Rust GPUI 依赖。提供完整的应用运行时、Flexbox / CSS Grid 布局引擎、延迟与锚定浮层、声明式键上下文与动作分发、应用内拖放、富文本与可交互文本、Unicode 17 排版编辑、多窗口编排、辅助功能以及面向 **macOS（Metal + AppKit）**、**Windows（Direct3D 12 + Win32）** 与 **Web（WASI + Chromium）** 的可选原生平台适配层。

核心库包含 **217 个纯 K 模块**，遵循严格 4 层 DDD 架构（`domain` → `application` / `presentation` → 可选 `infrastructure`），由 [verification/layers.k](verification/layers.k) 自动强制校验，并配备 **84 个 TLA+ 形式化模型** 与 **19 项 Z3 SMT 数学证明**。完整对等矩阵与架构说明见 [docs/GPUI_PARITY_GA.md](docs/GPUI_PARITY_GA.md) 与 [ARCHITECTURE.md](ARCHITECTURE.md)。

## 快速开始

安装 K v0.4.1 后在仓库根目录运行：

```sh
k examples/counter.k      # 原生 GPU 计数器示例
k examples/elements.k     # 声明式元素示例
k examples/virtual_list.k # 百万行虚拟列表示例
```

## 核心能力（Rust GPUI 对等）

| 领域 | 核心能力 | 关键模块 |
| --- | --- | --- |
| **应用与响应式状态** | `App<G>`、`Store<T>`、`Entity<T>`、`View<T>`、`ViewEvents`、`GlobalCell<T>`（合批观察）、`WindowAppearance`（Light/Dark/Vibrant）、`use_keyed_state` / `use_state`、`on_next_frame`、`Executor` | `domain/state/*`、`application/{app,view,view_events,globals,frame_callbacks,executor}.k` |
| **声明式元素与布局** | `div` / `flex` / `grid`（`grid_cols`、`col_span`、`row_span`）、物理边距与定位、容器查询、条件子组（`when` / `when_some` / `children`）、父级作用域类型化 `ElementId`、`on_children_prepainted`、`canvas(id, tag)` | `domain/layout/*`、`presentation/{elements,box,composition,identity,keyed,prepaint,styled}.k` |
| **延迟浮层与锚定定位** | `deferred(priority)` / `with_priority`（逃逸祖先 `overflow_hidden` 与滚动裁剪、按 `(priority, seq)` 稳定绘制与命中）、`anchored` / `anchor_corner` / `anchor_position` / `anchor_offset` / `snap_to_window_with_margin` / `anchor_fit`（`SwitchAxis` / `Clamp` / `None`） | `domain/layout/overlay.k`、`presentation/overlay.k` |
| **输入、快捷键与动作分发** | 声明式事件监听（含 `on_mouse_down_out`）、模态焦点作用域、`key_context` 沿焦点链自动派生（不中断多键和弦）、`Keymap` / `KeyRouter`、`capture_action` / `on_action` Capture → Bubble 派发、`FocusHandle`（`focus` / `blur` / `tab_index` / `tab_group`） | `domain/interaction/{keymap,routed,action_dispatch}.k`、`application/{key_router,routed_input,element_input,element_actions}.k`、`presentation/{listeners,actions}.k` |
| **应用内拖放与分组样式** | `on_drag` / `on_drop` / `on_drag_move` / `drag_over`、`can_drop` 动态过滤与阈值检测；命名 `group` + `group_hover` / `group_active` / `group_focus` / `group_drag_over`（最近祖先遮蔽）；占位保留的 `invisible` / `visible`；`underline` / `line_through` | `domain/interaction/drag_drop.k`、`presentation/{drag,styled}.k` |
| **虚拟列表与滚动** | 百万行 `VirtualList` / `Heights`、`ScrollHandle`（`scroll_to_item`、`scroll_to_bottom`、锚点恢复） | `domain/layout/{list,virtual_list,scroll}.k`、`presentation/virtual_rows.k` |
| **文本、富文本与图像渲染** | `StyledText` / `InteractiveText`（UTF-8 分段合并与点击命中）、Unicode 17 BiDi / 断行 / 归一化、OpenType / TrueType / CFF2 塑形与字形图集、IME 预编辑、圆角阴影/渐变/SVG/路径、PNG/APNG/JPEG/GIF/TIFF/BMP/WebP/ICO/PNM 编解码、动画与弹簧物理 | `domain/editing/*`、`domain/typography/*`、`domain/graphics/*`、`presentation/{styled_text,label_flow,quad,box_shadow,decoration,image,scene}.k` |
| **无障碍与确定性测试** | ARIA 语义树（含数值调整、ActiveDescendant）、macOS VoiceOver、浏览器 DOM/WASI 语义桥接、`TestDriver` 确定性全栈测试驱动 | `domain/accessibility/semantics.k`、`presentation/accessibility.k`、`application/{accessible_actions,test_harness}.k` |

### 声明式浮层、动作与富文本示例

```k
// 1. 延迟锚定浮层（逃逸裁剪 + 视口边缘自动翻转/贴边 + 外部点击关闭）
let popup = draft.child(trigger,
    kgpui::div(4)
        .deferred(2)
        .anchored()
        .anchor_corner(kgpui::AnchorCorner.TopLeft)
        .anchor_offset(0, 32)
        .snap_to_window_with_margin(8)
        .w(180).h(120)
        .on_mouse_down_out(99));

// 2. 键上下文 + 动作派发 + 拖放 + 命名分组样式
let editor = draft.child(root,
    kgpui::div(11)
        .group("pane")
        .track_focus()
        .on_action(500, 5001)
        .on_drop(1, 120)
        .drag_over(kgpui::rgb(0x2563eb), 1));
assert(draft.key_context(editor, "Workbench > Editor mode=normal"));

// 3. 富文本与可交互链接分段
let lbl = draft.child(root, kgpui::div(13).w(140).h(24), "Read docs!");
assert(draft.styled_text(lbl, [
    kgpui::TextHighlight { 5, 9, kgpui::HighlightStyle { has_color: true, color: kgpui::rgb(0x2563eb).ink, underline: true, tag: 33, .. } },
]));
```

## 原生平台适配层

- **桌面 GPU（`kgpui.desktop`）**：基于 K 工具链 `gfx`/`ui` 包，支持 macOS Metal 与 Windows Direct3D 12 离屏回读与多帧复用。
- **多窗口（`kgpui.windows`）**：每窗口独立进程 + 本地回环二进制帧协议，支持跨窗口剪贴板、菜单、IME、无障碍与文件拖放。
- **macOS 原生（`kgpui.macos`、`kgpui.macos_ime`、`kgpui.macos_windows`）**：纯 K FFI 调用 AppKit，提供原生剪贴板（含 SeaHash 元数据与图像）、主菜单/Dock 菜单、VoiceOver 无障碍、文件拖放、SDL3 预编辑候选区定位与窗口几何/遮挡采样。
- **Windows 原生（`kgpui.win32`）**：纯 K FFI 调用 `user32.dll` / `kernel32.dll`（10 条严格审计跳板），提供 UTF-8 ↔ UTF-16LE 代理对编解码、锁内 `GetClipboardSequenceNumber` 防竞态系统剪贴板、主显示器 DPI/几何、窗口可见性采样与原生 `HMENU` 构建销毁。
- **浏览器（`kgpui.browser`）**：WASI 渲染命令流 + DOM 无障碍语义发布。

## 企业级 GA 验证与形式化证明

| 验证维度 | 覆盖范围 | 实测状态 |
| --- | --- | --- |
| **架构与格式化（`make check`）** | 217 个库模块严格 DDD 依赖检查 + 无基础设施隔离探针 + `k format --check` | macOS / Linux / Windows 全绿 |
| **单元测试与标准语料（`make test`）** | 95 套单元测试、5 项浏览器快照、1,677 万 RGB8↔HSLA 往返、Unicode 17（19,338 断行 / 861,948 BiDi / 1,094,978 归一化）与全套图像参考语料 | macOS / Windows 4090 全绿 |
| **GPU 像素回读（`make desktop`）** | 48 项 Metal / Direct3D 12 像素回读、多窗口进程与示例冒烟（含 10 子系统联合 `enterprise_e2e_gpu`） | Apple Silicon Metal + RTX 4090 D3D12 全绿 |
| **OS 原生端到端** | macOS `make macos` + `make macos-desktop`（10 项 AppKit+SDL）；Windows `win32_native` + Console Session 1 多窗口 | macOS + Windows 4090 全绿 |
| **浏览器端到端** | `make browser-accessibility` + `make browser-composition`（WASI + 真实 Chromium 回放） | 全绿 |
| **形式化证明** | **84 个 TLA+ 模型**（TLC 全状态 0 错误，队列清零）+ **19 项 Z3 SMT 数学证明**（全部 `unsat`） | CI 与本地全绿 |

### 本地复现验证命令

```sh
make check                                      # 217 模块依赖边界 + 格式化
make test                                       # 全量单元测试 + Unicode 17 & 图像语料
make desktop                                    # 全量 GPU 像素回读 + 多窗口 + 示例冒烟
make formal TLA2TOOLS_JAR=/path/to/tla2tools.jar # 全部 84 个 TLA+ 模型
make formal-overlay formal-drag formal-styled-text formal-win32 # Z3 SMT 证明（共 19 项）
make bench                                      # 性能基准

# macOS 原生套件
make macos K_MACOS=k
make macos-desktop K_MACOS=k GFX_PACKAGE=/path/to/klang/packages/gfx

# WASI + Chromium 浏览器无障碍与组合测试
make browser-accessibility browser-composition

# Windows 原生 Win32 适配层测试
k --debug tests/win32_native.k
```

## 开源许可

本项目采用 [MIT 协议](LICENSE) 发布。Unicode 衍生属性表与一致性测试夹具遵循 [Unicode 许可协议](UNICODE-LICENSE.txt)。
