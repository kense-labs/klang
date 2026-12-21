<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/logo/kense-mark-dark.svg">
  <img src="docs/logo/kense-mark-light.svg" alt="K 编程语言的 Kense 标志" width="96" height="96">
</picture>

<a id="the-k-programming-language"></a>
# K 编程语言

[<picture><source media="(prefers-color-scheme: dark)" srcset="docs/logo/badge-k-language-zh-dark.svg"><img src="docs/logo/badge-k-language-zh-light.svg" alt="K 语言 (.k)" height="28"></picture>](docs/zh/reference.md)

[![CI](https://github.com/kense-labs/klang/actions/workflows/ci.yml/badge.svg)](https://github.com/kense-labs/klang/actions/workflows/ci.yml)
[![Coverage (100% Gate)](https://github.com/kense-labs/klang/actions/workflows/coverage.yml/badge.svg)](https://github.com/kense-labs/klang/actions/workflows/coverage.yml)
[![Pages](https://github.com/kense-labs/klang/actions/workflows/pages.yml/badge.svg)](https://github.com/kense-labs/klang/actions/workflows/pages.yml)
[![Release](https://img.shields.io/github/v/release/kense-labs/klang?label=release)](https://github.com/kense-labs/klang/releases/latest)

[English](README.md) · 简体中文

[快速开始](#快速开始) · [核心价值](#核心价值) ·
[对比极致优化 Rust](#对比极致优化-rust-实测数据) ·
[形式化验证与四端覆盖率](#形式化验证与四端覆盖率) ·
[架构](#核心架构) · [安装](#安装发行版) ·
[KStudio IDE](#ide-kstudio) · [构建](#从源码构建) · [WebAssembly](#构建-webassembly-可执行程序) ·
[变更日志](CHANGELOG.md) · [路线图](docs/zh/roadmap.md)

K 是一门 **100% 纯 K 自举**的内存安全系统编程语言：编译器静态检查引用生命周期与所有权，可增长的值存放在地址稳定的数据栈上并在作用域退出时确定性回收，**无 GC 停顿**且可显式控制内存布局。K 支持生成原生可执行文件（C11 后端与实验性 Apple Silicon 纯 K AArch64 Mach-O 原生机器码后端）、WASI WebAssembly 模块与进程内 TinyCC JIT。命令行工具为 `k`，源文件扩展名为 `.k`。

K 面向系统工具、主机服务和本机应用，提供显式的资源管理和可移植的构建路径。

<a id="core-architecture"></a>
## 核心架构

[![K 核心架构。100% 纯 K 自举编译器驱动本机 C/AArch64 构建、WASI 命令模块和 TinyCC 进程内执行，可选解耦 Cordis 微内核按锁选择宿主服务。](docs/diagrams/svg/zh/core-architecture.svg)](docs/diagrams/svg/zh/core-architecture.svg)

编译器本身 **100% 使用 K 自举实现**（`src/k/`），通过纯 C11 引导种子（`bootstrap/k_selfhost.{c,h}`）实现三阶段逐字节不动点自举，负责定义语法、类型、生命周期和检查后的程序表示。本机 C 构建（`--backend=c`，默认）、WASI 与 TinyCC JIT 共用检查器与生成的 C；在 Apple Silicon macOS 上，实验性纯 K AArch64 Mach-O 后端（`k build --backend=native`，阶段一）可直接生成自签名原生可执行文件，无需外部 C 编译器、链接器或 `codesign`。K 运行时（`src/runtime/`）提供地址稳定数据栈、任务帧、共享 `kqueue`/`epoll` OS Reactor、工作线程与 C ABI 钩子。

[Cordis](docs/zh/design/cordis_microkernel.md) 是位于 `extensions/cordis/` 的可选 **100% 纯 K** 微内核扩展，
仅通过动态 C-ABI 扩展钩子（`src/k/lsp_io.k`，仅在 `-DK_ENABLE_CORDIS=ON` 时启用）与 K 核心单向解耦。各宿主通过版本化
C-ABI 接口选择服务，经验证的锁文件将依赖图绑定到提供者版本和受跟踪输入。Cordis 既可完全独立构建
（`cmake -S extensions/cordis`，生成纯 K 的 `k-cordis` CLI 与原生宿主），也可按需集成进 `k`
（`-DK_ENABLE_CORDIS=ON`）。可选宿主支持原生诊断、有界 TCP 流和队列策略。
[架构说明](docs/zh/architecture.md) ·
[Cordis 设计](docs/zh/design/cordis_microkernel.md) ·
[Cordis CLI 框架](docs/zh/cordis_cli.md) ·
[模块性能评测](bench/MODULE_PERF.md)

<a id="dependencies-and-context-map"></a>
## 依赖关系与上下文映射

[![K 依赖关系。CLI 和编辑器共用加载器和检查器。WASI 宿主运行 WebAssembly 产物，可选宿主通过 Cordis 装配服务。](docs/diagrams/svg/zh/context-map.svg)](docs/diagrams/svg/context-map.svg)

黑色实线表示调用或编译产物，靛蓝虚线表示 Cordis 选择与服务接口，灰色点线表示
生成程序共用的运行时支持。编辑器将未保存的文档覆盖到分析快照中并离线解析包。
可选的源码驱动将生成的 K 交给常规编译入口。
WASI 宿主运行 WebAssembly 命令模块，并通过预开放目录等方式授予资源访问权限。
[子系统边界](docs/zh/architecture.md#domain-boundaries-in-the-code)

<a id="module-architecture"></a>
<details>
<summary>子系统与模块架构索引（点击展开 —— 全部 18 张高清 SVG 见 <code>docs/zh/diagrams.md</code>）</summary>

| 子系统 | 实现位置 | 架构图 SVG | 文档 |
| :--- | :--- | :--- | :--- |
| **依赖上下文映射** | CLI、`k lsp`、WASI 宿主、可选 Cordis | [`context-map.svg`](docs/diagrams/svg/zh/context-map.svg) | [领域边界](docs/zh/architecture.md#domain-boundaries-in-the-code) |
| **编译器前端** | `src/k/compiler/{program,lexer,parser,resolve}.k` | [`compiler-front-end.svg`](docs/diagrams/svg/zh/compiler-front-end.svg) | [前端实现](docs/zh/implementation.md#2-front-end) |
| **语义分析与生命周期** | `src/k/compiler/tc_*.k`（泛型、生命周期、闭包、异步） | [`semantic-analysis.svg`](docs/diagrams/svg/zh/semantic-analysis.svg) | [类型检查器](docs/zh/implementation.md#3-the-typechecker) |
| **优化器、BCE 与后端** | `src/k/compiler/{opt,bce,cg_*,native_*}.k` | [`c-backend.svg`](docs/diagrams/svg/zh/c-backend.svg) · [`optimization-bce-pipeline.svg`](docs/diagrams/svg/zh/optimization-bce-pipeline.svg) | [编译流水线](docs/zh/implementation.md#1-pipeline) · [BCE](docs/zh/implementation.md#5-bounds-check-elimination) |
| **目标运行时与 OS Reactor** | `src/runtime/runtime_{impl,tasks,threads,os,ext}.h` | [`target-runtime.svg`](docs/diagrams/svg/zh/target-runtime.svg) · [`data-stacks-memory.svg`](docs/diagrams/svg/zh/data-stacks-memory.svg) | [运行时实现](docs/zh/implementation.md#7-the-runtime) |
| **WebAssembly（WASI Preview 1）** | `k build --target wasm32-wasip1` | [`webassembly-target.svg`](docs/diagrams/svg/zh/webassembly-target.svg) | [WASM 设计](docs/zh/design/wasm.md#wasi-command-target) |
| **C ABI 互操作** | `extern`、`extern ptr fn`、`export [raw] fn` | [`c-interop.svg`](docs/diagrams/svg/zh/c-interop.svg) | [C 句柄](docs/zh/reference.md#owning-c-handles) · [动态 extern](docs/zh/design/dynamic_externs.md) |
| **CLI、构建、包管理与 DAP** | `src/k/{cli_main,build,packages,project_tasks,dap}.k` | [`toolchain.svg`](docs/diagrams/svg/zh/toolchain.svg) | [命令行](docs/zh/command_line.md) · [包管理](docs/zh/packages.md) · [DAP 调试](docs/zh/design/debugging.md) |
| **语言服务器（`k lsp`）** | `src/k/compiler/lsp_{server,workspace,analysis,features}.k` | [`language-server.svg`](docs/diagrams/svg/zh/language-server.svg) | [编辑器接入](docs/zh/editors.md) · [LSP 设计](docs/zh/design/language_server.md) |
| **标准库与原生包** | `stdlib/**/*.k`（141 个纯 K 模块）· `packages/`（`gfx`/`audio`/`ui`/`physics`） | [`libraries.svg`](docs/diagrams/svg/zh/libraries.svg) | [标准库](docs/zh/stdlib.md) · [原生包](docs/zh/packages.md) |
| **可选 Cordis 与客座语言** | `extensions/cordis/`（纯 K：`k-cordis`、TCP、ONNX、CPython/QuickJS/TS） | [`cordis.svg`](docs/diagrams/svg/zh/cordis.svg) · [`guest-languages.svg`](docs/diagrams/svg/zh/guest-languages.svg) · [`hosted-providers.svg`](docs/diagrams/svg/zh/hosted-providers.svg) | [Cordis 设计](docs/zh/design/cordis_microkernel.md) · [嵌入式语言](docs/zh/design/embedded_languages.md) |
| **对比极致 Rust 基准** | `bench/paired/run.py --extreme-rust` | [`benchmark-architecture.svg`](docs/diagrams/svg/zh/benchmark-architecture.svg) | [v0.7.0 报告](https://github.com/kense-labs/klang/blob/main/verification/perf-v070/README.md) |

<a id="compiler-front-end"></a>
### 编译器前端

[![编译器前端。程序加载、词法分析、解析和名字解析生成带源码位置的 AST。](docs/diagrams/svg/zh/compiler-front-end.svg)](docs/diagrams/svg/compiler-front-end.svg)

`src/k/compiler/program.k` 加载导入并确定全局变量的初始化顺序。词法分析器和解析器（`lexer.k`、`parser.k`）保留源码位置。
`src/k/compiler/resolve.k` 在程序命名空间中解析类型名称。CLI 和语言服务器共用同一套纯 K 前端。
[前端实现](docs/zh/implementation.md#2-front-end)

<a id="semantic-analysis"></a>
### 语义分析

[![语义分析。类型与泛型、存储与所有权以及语言结构的检查产生特化函数体和诊断。](docs/diagrams/svg/zh/semantic-analysis.svg)](docs/diagrams/svg/semantic-analysis.svg)

检查器为泛型函数生成特化，验证引用根和所有权转移，并检查闭包捕获、类型化装饰器
以及跨挂起点存活的值。后续阶段使用检查后的函数体及其类型和生命周期信息。
[类型检查器](docs/zh/implementation.md#3-the-typechecker) ·
[异步与装饰器](docs/zh/design/async_and_decorators.md)

<a id="optimization-and-c-backend"></a>
### 优化与 C 后端

[![C 后端。优化已检查的函数体，证明边界安全，生成 C，再选择本机 C 编译器、WASI SDK 或 TinyCC。](docs/diagrams/svg/zh/c-backend.svg)](docs/diagrams/svg/c-backend.svg)

优化器处理已检查的特化代码。边界检查消除依赖控制流和别名信息。
C 生成器负责值布局、调用与任务状态机，并在无法证明安全的位置生成运行时检查。
[编译流水线](docs/zh/implementation.md#1-pipeline) ·
[边界检查消除](docs/zh/implementation.md#5-bounds-check-elimination)

<a id="webassembly-target"></a>
### WebAssembly 目标

[![WebAssembly 目标。K 按 32 位布局检查程序，生成包含数据栈检查的 C，再调用 WASI SDK 的 Clang 和链接器。所得 .wasm 导出 _start，由 WASI Preview 1 宿主运行。](docs/diagrams/svg/zh/webassembly-target.svg)](docs/diagrams/svg/webassembly-target.svg)

`k build --target wasm32-wasip1` 生成内含 K 运行时的 `.wasm` 命令模块。
数据栈在线性内存中使用地址稳定的固定区域，编译器和运行时在写入前检查剩余容量。
当前支持协作式异步任务、标准输入输出、命令行参数、时钟和预开放目录内的文件访问。
包的 `.build` 文件声明的普通 C 源码使用同一 WASI 工具链编译并链接进模块；包缓存按目标
和工具链隔离。工作线程、动态 `extern` 库、CMake 与内建本机包、浏览器和组件模型宿主仍在路线图上。
[WebAssembly 设计](docs/zh/design/wasm.md#wasi-command-target) ·
[WASI 集成测试](docs/zh/testing.md#wasi-command-target)

<a id="target-runtime"></a>
### 目标运行时

[![目标运行时。数据栈存储可增长的值，任务帧管理挂起和清理，本机工作线程使用类型化队列通信。](docs/diagrams/svg/zh/target-runtime.svg)](docs/diagrams/svg/target-runtime.svg)

可增长的局部值使用地址稳定的数据栈，存储可在作用域退出时回退。
任务帧保存 `await` 所需的状态，并在取消时执行清理。
本机构建支持隔离的工作线程以及线程间的类型化消息队列。
[运行时实现](docs/zh/implementation.md#7-the-runtime) ·
[词法任务作用域](docs/zh/design/async_and_decorators.md#lexical-task-scopes)

<a id="c-interoperability"></a>
### C 互操作

[![C 互操作。K 的 extern 和 export 声明定义 C 签名、资源所有权和库绑定。](docs/diagrams/svg/zh/c-interop.svg)](docs/diagrams/svg/c-interop.svg)

`extern` 和 `export fn` 连接 K 与本机 C ABI。借用和拥有句柄明确表达资源转移。
C 库可以在构建时链接，也可以通过动态 `extern` 声明加载。
[拥有 C 句柄](docs/zh/reference.md#owning-c-handles) · [动态 extern](docs/zh/design/dynamic_externs.md)

<a id="cli-builds-and-packages"></a>
### CLI、构建与包管理

[![工具链。CLI 分发命令、解析包输入，并选择本机或 WASI 构建。](docs/diagrams/svg/zh/toolchain.svg)](docs/diagrams/svg/toolchain.svg)

`k` 集成了项目初始化（`init`/`new`）、检查、运行、测试（`test`）、构建、源码级调试（`dap`）、
文档生成（`doc`）、格式化（`format`）、环境诊断（`doctor`）、自升级（`update`）、Shell 补全
（`completion`）、手册页（`help --man`）以及包与缓存管理（`fetch`、`cache stats|prune|clean`）。
包解析提供本地目录或缓存的 Git 源码及本机构建信息。`--target` 用于选择本机或 WASI 构建。
构建输入、目标和工具链共同决定受管产物的缓存标识，闲置产物可以按预算回收或一键清理。以 `-DK_ENABLE_CORDIS=ON`
构建时，`k` 额外提供 `k cordis` 子命令与锁定的提供者选项；独立 Cordis 构建提供 `k-cordis`。
[命令行](docs/zh/command_line.md) · [包管理](docs/zh/packages.md) ·
[源码级调试（DAP）](docs/zh/design/debugging.md)

<a id="language-server"></a>
### 语言服务器

[![语言服务器。文档覆盖层进入离线编译分析，为索引、导航、补全和 Cordis 诊断提供依据。](docs/diagrams/svg/zh/language-server.svg)](docs/diagrams/svg/language-server.svg)

`k lsp` 通过标准输入输出提供 JSON-RPC。工作区用打开的缓冲区覆盖磁盘文本，
复用编译器分析，并按文档修订发布诊断。以 `-DK_ENABLE_CORDIS=ON` 构建时，项目可通过
显式选择的 Cordis 提供者补充诊断。
[编辑器接入](docs/zh/editors.md) · [语言服务器设计](docs/zh/design/language_server.md)

<a id="cordis-microkernel"></a>
### Cordis 微内核（可选扩展）

[![Cordis 生命周期。解析服务图，验证锁，激活兼容的提供者，并在请求期间保留其代际。](docs/diagrams/svg/zh/cordis.svg)](docs/diagrams/svg/cordis.svg)

可选的 Cordis 扩展位于 `extensions/cordis/`，为每项服务解析已选提供者，并检查依赖版本和能力。
宿主验证摘要、检查服务 ABI，在发布前启动候选提供者。请求保留启动时使用的服务代际直至完成。
替换失败时，原代际继续服务。
[依赖图解析](docs/zh/design/cordis_microkernel.md#resolving-a-provider-graph) ·
[服务生命周期](docs/zh/design/cordis_microkernel.md#shared-native-service-lifecycle)

<a id="hosted-providers"></a>
### 宿主服务

[![宿主服务。应用宿主从锁定的依赖图激活 TCP 流与队列策略。](docs/diagrams/svg/zh/hosted-providers.svg)](docs/diagrams/svg/hosted-providers.svg)

可选的应用宿主从已验证的依赖图激活 TCP 流和队列策略。流的队列容量控制读取背压，替换提供者时，活跃的读取器和任务保留原有代际，直到排空并释放。
[有界 TCP 流](docs/zh/design/cordis_microkernel.md#bounded-tcp-streams)

<a id="libraries-and-native-packages"></a>
### 标准库与本机包

[![标准库与本机包。K 模块提供标准库以及由本机依赖支持的图形、音频、UI 和物理接口。](docs/diagrams/svg/zh/libraries.svg)](docs/diagrams/svg/libraries.svg)

`stdlib/` 提供基础工具、集合、I/O 和本机接口辅助函数。`packages/` 提供可选的图形、
音频、UI 和物理 API，使用 `.build` 文件描述本机构建输入。
[标准库](docs/zh/stdlib.md) · [本机包依赖](docs/zh/packages.md)

<a id="project-status"></a>
## 项目状态

当前最新稳定版本为 **[`v0.4.1`](https://github.com/kense-labs/klang/releases/tag/v0.4.1)**（[变更日志](CHANGELOG.md)），提供经 `SHA256SUMS` 校验的 macOS（`arm64` / `x64`）、Linux（`x64` / `arm64`）与 Windows（`x64`）预构建发行包。

从 `v0.4.0` 起，K 编译器、CLI 工具链、语言服务器（`k lsp`）、调试适配器（`k dap`）与可选 Cordis 微内核扩展（`extensions/cordis/`）已全面实现 **100% 纯 K 自举且全仓零 C++**，通过三阶段逐字节不动点验证（`bootstrap/k_selfhost.{c,h}` == Stage-1 == Stage-2），纯 C11 宿主垫片缩减 54.5%（`src/k_host.c` 仅 `1,044` 行），新增纯 K 系统级 FFI（`extern ptr fn`、`export raw`、`c_fn_ptr`）与 Apple Silicon 阶段一纯 K 原生 AArch64 Mach-O 机器码后端（`k build --backend=native` — 零 C/clang/ld/codesign，热构建加速 **2.1×**）。

K 支持泛型、带标签的枚举与模式匹配（含 `.Variant` 前导点简写）、结构体更新（`..base`）、解构绑定、可选链（`?.`）与空合并（`??`）、具名函数实参、具体闭包、特化高阶函数、受检查的动态可调用值、类型化装饰器、`defer` / `errdefer` / `using` 确定性资源清理、无 `main` 直接执行的顶层脚本（含 `async fn main()`、顶级 `await` 与 `async { ... }` 任务块）、结构化任务作用域、可取消异步文件/TCP I/O 与类型化通道、C 回调门禁与跨线程异步桥、DLPack v0.8/v1.0 张量 C ABI 互操作，以及基于 DAP 的源码级调试（`k dap`）。有界 TCP 流是 Cordis 的宿主参考工作负载。WASI 命令模块已在 Wasmtime 上验证。

默认构建（`K_ENABLE_CORDIS=OFF`）只包含 K 核心。CI 覆盖 Linux、macOS、Windows 和 WASI，并配置了按子系统统计的源码行覆盖率门禁。
[开发路线图](docs/zh/roadmap.md#milestones) ·
[测试与 99% 覆盖率门禁](docs/zh/testing.md#source-based-coverage-and-99-gate)

<a id="build-from-source"></a>
## 从源码构建

使用 CMake 3.27 或更新版本、支持 C11 的编译器和 Git（包括可选纯 K Cordis 扩展在内，全仓均无需 C++ 编译器）。运行测试还需要 Python 3。
在仓库根目录执行以下命令。

```sh
cmake -S . -B build -DCMAKE_BUILD_TYPE=Release
cmake --build build --config Release --parallel
```

配置时加入 `-DK_BUILTIN_LIBS=all` 可包含图形、音频、UI 和物理包。默认构建为纯粹的
K 核心（`K_ENABLE_CORDIS=OFF`）；如需可选的 Cordis 扩展，可使用
`cmake -S extensions/cordis -B build-cordis` 独立构建，或在根目录配置时加入
`-DK_ENABLE_CORDIS=ON` 集成到 `k`。
macOS 需要 Xcode 或 Xcode Command Line Tools。使用 Visual Studio 生成器时，
编译器路径为 `build/Release/k.exe`。
[工具链配置](docs/zh/command_line.md) · [本机包依赖](docs/zh/packages.md)

<a id="install-a-release"></a>
## 安装发行版

<a id="quick-install-one-liner"></a>
### 一键安装

未指定 `--version` 时，安装脚本会自动查询并安装 GitHub Releases 上**最新**正式版本（当前为 `v0.8.5`），自动校验 `SHA256SUMS`，将完整运行时布局安装至 `~/.klang/current`（Windows 为 `$HOME\.klang\current`），并自动将 `k` 加入 `PATH`。

**macOS / Linux：**

```sh
curl -fsSL https://raw.githubusercontent.com/kense-labs/klang/main/scripts/install.sh | sh
```

**Windows (PowerShell)：**

```powershell
irm https://raw.githubusercontent.com/kense-labs/klang/main/scripts/install.ps1 | iex
```

可通过 `--version <tag>`、`--profile <default|core>`、`--dir <path>` 或
`--no-modify-path`（PowerShell 为 `-Version`、`-InstallDir`、`-NoModifyPath`）自定义安装：

```sh
# 指定版本或选择配置档（如 macOS arm64 的 core）
curl -fsSL https://raw.githubusercontent.com/kense-labs/klang/main/scripts/install.sh | \
  sh -s -- --version v0.8.5 --profile core

# 安装完成后，可直接通过 k 进行环境诊断与自升级：
k doctor
k update --check
k update
```

<a id="install-with-mise"></a>
### 使用 mise 安装

推荐使用 [mise](https://mise.jdx.dev) 原生 `github:` 后端安装，可完整保留 `k` 同级的 `stdlib/`、`tcclib/`、`pkg/` 与 `native-runtime/` 目录，并自动追踪最新 GitHub Release：

```sh
mise use -g github:kense-labs/klang
```

也可在 `mise.toml` 中配置短别名 `k`（或按需通过 `asset_pattern` 指定 `core` 变体）：

```toml
[tool_alias]
k = "github:kense-labs/klang"

[tools]
k = "latest"
# 如需 macOS arm64 core 配置档：
# "github:kense-labs/klang" = { version = "latest", asset_pattern = "klang-v{{version}}-macos-arm64-core.tar.gz" }
```

> 请勿在未配置 `exe = "k"` 与 `extract_all = true` 时使用旧版 `ubi:` 后端，因为 `k` 依赖同级运行时目录一起部署。

<a id="manual-archive-install"></a>
### 手动下载安装

对照发布的 `SHA256SUMS` 校验对应平台压缩包，解压后将包含 `k` 的目录加入 `PATH` 并保持同级运行时文件布局完整。Linux 进程内执行需要系统 C 库开发头文件，macOS 需要 Xcode 或 Command Line Tools SDK。[GitHub Releases](https://github.com/kense-labs/klang/releases)

<a id="run-a-program"></a>
## 运行程序

如需开箱即用的 K（`.k`）与 KCL（`.kcl`）桌面开发体验，推荐下载 **[KStudio](https://github.com/kense-labs/kstudio)** —— 基于 Rust 与 GPUI 打造的原生高性能桌面 IDE（零遥测，MIT 开源协议）：

- **下载安装（macOS Apple Silicon）**：前往 **[KStudio GitHub Releases](https://github.com/kense-labs/kstudio/releases/latest)** 下载经 Apple Developer ID 签名与公证的离线安装器（`KStudio-Installer-<version>-darwin-arm64.dmg`），安装后自动检测更新并校验 SHA-256 与签名原地升级。
- **原生 K 与 KCL 支持**：内置 `.k` / `.kcl` 语法高亮、代码片段、`k.kcl` 实时诊断/补全/悬停文档/格式化/大纲；安装 `k`（位于 `PATH` 或配置 `klang.compilerPath`）后自动对接 `k lsp` 与 `k dap`，并提供 **K: Check Program**、**K: Run with JIT** 与 **K: Build Executable** 命令。
- **高效工作台**：内置 IntelliJ IDEA 快捷键方案、基于 `libghostty-vt` 的 GPU 终端、兼容 Open VSX 扩展生态及 13 种离线显示语言（含简体中文）。
- **其他编辑器**：也可使用 [VS Code 扩展](docs/zh/vscode.md)，或在任意支持 LSP/DAP 的编辑器中接入 `k lsp` / `k dap`（详见[编辑器指南](docs/zh/editors.md)）。

<a id="build-from-source"></a>
## 从源码构建

需要 CMake 3.27+、C11 编译器、Git，以及运行测试所需的 Python 3（包括可选纯 K Cordis 扩展在内，全仓均无需 C++ 编译器）。在仓库根目录执行：

```sh
cmake -S . -B build -DCMAKE_BUILD_TYPE=Release
cmake --build build --config Release --parallel
```

加入 `-DK_BUILTIN_LIBS=all` 可包含图形、音频、UI 和物理包。默认构建为纯粹的 K 核心（`K_ENABLE_CORDIS=OFF`）；如需可选 Cordis 扩展，可使用 `cmake -S extensions/cordis -B build-cordis` 独立构建，或在根目录加入 `-DK_ENABLE_CORDIS=ON`。使用 Visual Studio 生成器时，编译器路径为 `build/Release/k.exe`。[工具链配置](docs/zh/command_line.md) · [本机包依赖](docs/zh/packages.md)

<a id="build-a-webassembly-executable"></a>
### 构建 WebAssembly 可执行程序

安装 WASI SDK 和 Wasmtime，将 `WASI_SDK_PATH` 指向 SDK 目录，即可将同一份 `hello.k` 编译为 WASI Preview 1 命令模块：

```sh
export WASI_SDK_PATH=/path/to/wasi-sdk
k build --target wasm32-wasip1 hello.k -o hello.wasm
wasmtime run hello.wasm  # [1, 4, 9, 16]
```

对于 `k.kcl` 项目，可执行 `k add kense-labs/k-io-buffer && k lock` 添加依赖、用 `k task <name>` 运行声明式任务，或用 `k vendor && k build --locked --offline` 离线构建。[WASM 构建选项](docs/zh/command_line.md#webassembly-executables) · [KCL 验证证据](https://github.com/kense-labs/klang/blob/main/verification/kcl/README.md)

<a id="develop-k"></a>
## 参与开发

- 学习语言：[零基础教程](docs/zh/tutorial.md) · [生产实战手册（Cookbook）](docs/zh/cookbook.md) · [惯用 K 最佳实践](docs/zh/effective_k.md) · [语言参考](docs/zh/reference.md) · [标准库（143 模块）](docs/zh/stdlib.md) · [实战示例（35 个）](docs/zh/samples.md)
- 参与编译器开发：[语言规范](docs/zh/k_spec.md) · [实现笔记](docs/zh/implementation.md) · [测试与 100% 覆盖率门禁](docs/zh/testing.md#source-based-coverage-and-99-gate)
- 编辑器工具：[KStudio IDE](https://github.com/kense-labs/kstudio) · [VS Code 扩展](docs/zh/vscode.md) · [语言服务器指南](docs/zh/editors.md)
- 技术路线与架构：[架构说明](docs/zh/architecture.md) · [路线图](docs/zh/roadmap.md) · [设计笔记](docs/zh/index.md#design-notes) · [变更日志](CHANGELOG.md)

安装 Clang 后可执行编译器基线回归测试与脚本覆盖率门禁检查：

```sh
python3 test/run_tests.py --profile baseline --cc native --require-clang
python3 test/scripts_test.py --enforce-min 100.0
```

<a id="license"></a>
## 许可证

K 的原创贡献采用 [MIT 许可证](LICENSE)。继承代码适用 Apache License 2.0。
带有独立许可证声明的组件按各自的声明分发。
[Apache License 2.0](LICENSE-APACHE) · [来源与署名说明](NOTICE)
