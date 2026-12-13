<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/logo/kense-mark-dark.svg">
  <img src="docs/logo/kense-mark-light.svg" alt="K 编程语言的 Kense 标志" width="96" height="96">
</picture>

<a id="the-k-programming-language"></a>
# K 编程语言

[<picture><source media="(prefers-color-scheme: dark)" srcset="docs/logo/badge-k-language-zh-dark.svg"><img src="docs/logo/badge-k-language-zh-light.svg" alt="K 语言 (.k)" height="28"></picture>](docs/zh/reference.md)

[![CI](https://github.com/kense-labs/klang/actions/workflows/ci.yml/badge.svg)](https://github.com/kense-labs/klang/actions/workflows/ci.yml)
[![Coverage (99% Gate)](https://github.com/kense-labs/klang/actions/workflows/coverage.yml/badge.svg)](https://github.com/kense-labs/klang/actions/workflows/coverage.yml)
[![Pages](https://github.com/kense-labs/klang/actions/workflows/pages.yml/badge.svg)](https://github.com/kense-labs/klang/actions/workflows/pages.yml)
[![Release](https://img.shields.io/github/v/release/kense-labs/klang?label=release)](https://github.com/kense-labs/klang/releases/latest)

[English](README.md) · 简体中文

[核心价值](#核心价值) · [对比极致优化 Rust](#对比极致优化-rust-实测数据) ·
[形式化验证与四端覆盖率](#形式化验证与四端覆盖率) ·
[架构](#核心架构) · [模块](#模块架构) · [安装](#安装发行版) ·
[构建](#从源码构建) · [运行程序](#运行程序) ·
[WebAssembly](#构建-webassembly-可执行程序) ·
[变更日志](CHANGELOG.md) · [路线图](docs/zh/roadmap.md)

K 是一门 **100% 纯 K 自举**的内存安全系统编程语言：编译器静态检查引用生命周期与所有权，
可增长的值存放在地址稳定的数据栈上并在作用域退出时确定性回收，**无 GC 停顿**且可显式控制内存布局。
K 支持生成原生可执行文件（C11 后端与实验性 Apple Silicon 纯 K AArch64 Mach-O 原生机器码后端）、
WASI WebAssembly 模块与进程内 TinyCC JIT。命令行工具为 `k`，源文件扩展名为 `.k`。

K 的长期目标是成为操作系统组件、云基础设施与 AI 基础设施的首选语言——涵盖零 OpenSSL 的纯 K
TLS 1.3 云原生控制面、云端推理网关与裸机目标。

## 核心指标总览（`v0.6.0` 实测验证）

| 核心维度 | K（`v0.6.0`，`-O3 --lto --cpu=native`） | 极致优化 Rust（`rustc 1.98.1`，`lto=fat`，`cgu=1`，`panic=abort`，`cpu=native`） | 核心优势 |
| :--- | ---: | ---: | :--- |
| **配对基准性能（Apple M6 · 10 负载 / 20 规模）** | **20/20 全胜**（`--first k`） | 基线（`1.000×`） | 综合 **`1.225×`**（同算法 **`1.111×`**，惯用写法 **`1.851×`**） |
| **三平台跨 OS 性能（macOS / Linux / Windows）** | 16 项基准 · 48 个平台单元 | 原始 / 同算法最优安全 Rust | 对比原始 Rust **48/48 全胜**（`1.03×–4.53×`）；对比最优安全 Rust **41/48 更快、0/48 更慢** |
| **峰值内存占用（Peak RSS，20 组规模）** | **20/20 低于或持平**（`sexp-owned`: `124.6 MB`） | `sexp-owned`: `324.8 MB` | 最高节省 **`2.61×` 内存** |
| **可执行文件体积（20 组中位数）** | **`55.0 KB`**（`54.6–55.4 KB`） | `398.7 KB`（`397.4–418.1 KB`） | 缩小 **`7.2×–7.6×`** |
| **冷构建耗时（`-O3 --lto` 中位数）** | **`503 ms`**（`474–538 ms`） | `1,251 ms`（`1,227–1,291 ms`） | 提速 **`2.4×–2.6×`** |
| **工具链安装体积** | **`8.61 MB`** | `1,818.4 MB` | 缩小 **`211×`** |
| **形式化验证** | **13 份 TLA+ 规约**（92,180 去重状态）+ **84 份 Z3 SMT2** + **CBMC** | — | **0 错误、0 死锁、植入变异体 100% 击杀** |
| **四端合并源码覆盖率（`S1..S8`）** | LLVM **`99.36%`**（`S1..S6`）· `S7` **`100.00%`** · `S8` **`99.96%`** | — | **`72/72`（`100%`）** 规范引用 · 豁免率仅 **`0.0113%`** |

<a id="why-k"></a>
## 核心价值

- **100% 纯 K 自举内核（全仓零 C++）**：编译器、CLI、LSP（`k lsp`）、DAP（`k dap`）、声明式项目任务与依赖管理（`k.kcl`、`k task`）及可选 Cordis 微内核（`extensions/cordis/`）全部由纯 K 编写，通过 **三阶段逐字节不动点自举验证**（`bootstrap/k_selfhost.{c,h}` == Stage-1 == Stage-2），全仓仅保留 5 个极简纯 C11 宿主垫片文件（零 C++ 依赖）。
- **无 GC 停顿、低心智负担的内存安全**：地址稳定虚拟内存数据栈 + 作用域退出确定性回退、编译期引用根/所有权验证、边界检查消除（BCE）、非空 `TY_REF` 零开销哨兵返回与 `defer` / `errdefer` / `using`，在零隐式堆逃逸前提下提供 C 级存储掌控力。
- **全面超越极致优化 Rust（同机配对 + 三端矩阵双重实证）**：同机配对实测全面领先开启全量极致编译选项的 Rust（`rustc 1.98.1`，`opt-level=3`，`lto="fat"`，`codegen-units=1`，`panic="abort"`，`-C target-cpu=native`），**20/20 规模全部胜出**（综合 **`1.225×`**，同算法 matched **`1.111×`**，惯用写法 **`1.851×`**，反转顺序 `--first rust` 稳定 **`1.224×`**），同时二进制缩小 **7.2×**、冷编译提速 **2.5×**、全部 20 组峰值内存更低。
- **全链路形式化验证 + 四端 `99.36%` 覆盖率门禁**：并发运行时、编译器优化、边界安全、64×64→128 位宽算术、UTC 日历双射、恒定时间 AES/U256/low-S 与 RFC 6125 主机名校验、TLS 1.3 加密套件失败封闭校验、动态 `task_scope` 内存安全及共享 FD 的 `kqueue`/`epoll` 事件循环 Reactor 均经 **TLA+（TLC）**、**Z3** 与 **CBMC** 形式化证明（含植入变异体 100% 击杀），叠加 **ThreadSanitizer / ASan+UBSan+LSan** 与 **99.36%** 四端合并 LLVM 行覆盖率门禁（`72/72` 规范 100% 覆盖）。
- **生产级零外部依赖系统、网络安全标准库与共享 OS Reactor**：内置单线程共享 OS 事件循环 Reactor（macOS `kqueue` / Linux `epoll`）与无锁 $O(1)$ 定向 Waker、同步/异步 TCP 与 UDP（默认启用 `TCP_NODELAY`，支持 `SO_REUSEPORT`）、纯 K UTC / 本地民用时间 / RFC 3339 / ASN.1（`time`）、跨平台终端 TTY（`term`）、硬件内联 128 位算术与恒定时间密码学原语、SIMD `base64url`/`hex`、加固版零 OpenSSL 纯 K `crypto`（1.003× 恒定时间完备公式 ECDSA P-256、ARMv8 Crypto CE / x86-64 AES-NI 硬件加速 + 无查表代数 $GF(2^8)$ AES-128-GCM、ChaCha20-Poly1305、X25519、SHA-256/HMAC/HKDF）与 **完整 X.509v3（SAN/证书链/RFC 6125）+ RFC 8446 TLS 1.3 / mTLS / 双向 `KeyUpdate`**（`tls`），以及支持并发上限的动态 `task_scope.spawn` 与零轮询信号取消（`os::wait_cancel_async`）。

<a id="benchmarks-vs-extreme-rust"></a>
## 对比极致优化 Rust 实测数据

基于哈希锁定清单的配对基准测试（`bench/paired/run.py --extreme-rust`，每规模 7 组配对实测，Apple M6，`rustc 1.98.1` 全开 `opt-level=3` + `lto="fat"` + `codegen-units=1` + `panic="abort"` + `-C target-cpu=native` 对比 `k build -O3 --lto --cpu=native`，同时验证 `--first k` 与 `--first rust` 双向顺序）：

| 工作负载 | 分类 | 规模 | K 中位数 | 极致 Rust 中位数 | Rust / K（`--first k`，95% CI） | Rust / K（`--first rust`） | 峰值内存（K vs Rust） |
| :--- | :--- | ---: | ---: | ---: | ---: | ---: | ---: |
| `sum` | 同算法评分 | 16,000,000 | 24.51 ms | 31.17 ms | **`1.272×`** `[1.265, 1.280]` | **`1.279×`** | 62.8 vs 62.8 MB |
| `calc` | 同算法评分 | 400,000 | 85.15 ms | 88.14 ms | **`1.034×`** `[1.031, 1.038]` | **`1.040×`** | 1.75 vs 1.78 MB |
| `graph-csr` | 同算法评分 | 500,000 | 51.38 ms | 56.10 ms | **`1.094×`** `[1.078, 1.109]` | **`1.089×`** | 55.2 vs 55.3 MB |
| `logscan` | 同算法评分 | 2,000,000 | 9.41 ms | 10.64 ms | **`1.129×`** `[1.117, 1.139]` | **`1.140×`** | 17.8 vs 17.8 MB |
| `blur-rows` | 同算法留出 | 2,048 | 12.01 ms | 12.47 ms | **`1.026×`** `[0.989, 1.053]` | **`1.056×`** | **9.75 vs 17.39 MB** |
| `lru-open` | 同算法留出 | 8,000,000 | 106.33 ms | 109.21 ms | **`1.034×`** `[1.022, 1.047]` | **`1.018×`** | **33.0 vs 35.2 MB** |
| `file-copy` | 同算法留出 | 8 MiB | 1.97 ms | 2.04 ms | **`1.014×`** `[0.891, 1.141]` | `0.991×` | 9.78 vs 9.80 MB |
| `respond-dto` | 惯用写法评分 | 400,000 | 102.80 ms | 216.64 ms | **`2.105×`** `[2.097, 2.111]` | **`2.108×`** | **1.75 vs 2.00 MB** |
| `word-count` | 惯用写法评分 | 4,000,000 | 116.37 ms | 198.22 ms | **`1.701×`** `[1.694, 1.708]` | **`1.637×`** | **105.8 vs 145.9 MB** |
| `sexp-owned` | 惯用写法留出 | 100,000 | 310.31 ms | 418.91 ms | **`1.347×`** `[1.335, 1.361]` | **`1.387×`** | **124.6 vs 324.8 MB** |
| **综合（全部 20 规模）** | **全部工作负载** | — | **20/20 更快** | 基线 | **`1.225×`** `[1.215, 1.236]` | **`1.224×`** `[1.214, 1.233]` | **20/20 更省内存** |

> 分类汇总（`--first k` / `--first rust`）：**同算法评分 `1.111×` / `1.103×`**，**同算法留出 `1.026×` / `1.033×`**，**惯用写法评分 `1.851×` / `1.834×`**，**惯用写法留出 `1.355×` / `1.368×`**。三平台完整实测证据（macOS ARM64、Linux ARM64 GCC 15.2、Windows x64 Clang 22，7,620 组原始样本）见 [三端实测报告](https://github.com/kense-labs/klang/blob/main/verification/platforms/pure-k-e2e/README.md)。

<a id="formal-verification-and-coverage"></a>
## 形式化验证与四端覆盖率

### 形式化验证证明台账

| 验证层级 | 引擎与证明文件 | 验证范围与结论 |
| :--- | :--- | :--- |
| **并发与运行时状态机** | **TLA+ / TLC**（`specs/tla/*.tla`，13 份规约） | 共探索 **158,985** 状态、**92,180** 去重状态，**0 错误、0 死锁**（`Blocking`、`ByteInterval`、`Channel`、`DenseBatch`、`DenseLru`、`DirectAwait`、`DllFaultCleanup`、`IoReactor`、`Mpmc`、`ResultStack`、`Spsc`、`SpscCached`、`WideRing`） |
| **编译器优化、算术与 TLS** | **Z3 SMT2**（`verification/**/*.smt2`，84 份证明） | **0 错误**：非空 `TY_REF` 哨兵等价、无环深度-1 `SPF_CINLINE`、Ryu 不可达死循环证明、TLS 1.3 加密套件失败封闭校验（`v060_proofs.smt2`）、64×64→128 位乘法（`mul_wide.smt2`）、0000–9999 UTC 日历双射（`utc_bijection.smt2`）、BCE 与代码生成不变量 |
| **有界模型检测与变异测试** | **CBMC 6.11**（`verify_v060.c`、`verify_v051.c`、`verify.c`） | **0 断言失败**（`k_os_read_fd` 边界/溢出、4 节点调用图无环性、无查表代数 $GF(2^8)$ AES S-box 对标 FIPS 197、恒定时间 `u256` 与 low-S、RFC 6125 通配符、进位借位与恒定时间选择/比较）；**9/9 植入变异体全部击杀** |
| **内存/竞态检测与穷举调度** | **TSan + ASan + UBSan + LSan**（`verify_scope_exhaustive.c`） | **1,554/1,554** 穷举动态 `task_scope` 调度（0 泄漏、0 UAF、并发上限精确）；共享 `kqueue`/`epoll` Reactor 与 TLS 1.3 **0 数据竞争** |

详细证明证据：[`verification/perf-v060`](https://github.com/kense-labs/klang/blob/main/verification/perf-v060/README.md) · [`verification/hardening-v051`](https://github.com/kense-labs/klang/blob/main/verification/hardening-v051/README.md) · [`verification/stdlib-runtime-v050`](https://github.com/kense-labs/klang/blob/main/verification/stdlib-runtime-v050/README.md)

### 四端合并源码级覆盖率门禁（Linux + macOS + Windows + WASI）

| 子系统 | 覆盖范围 | 已覆盖 / 总行数 | 行覆盖率 | 关键指标 |
| :--- | :--- | ---: | ---: | :--- |
| **`S1:compiler_core`** | 纯 C11 编译器宿主与 JIT 胶水 | 336 / 339 | **`99.12%`** | 函数覆盖 **`100.00%`** · `jit_runtime.c` `100%` |
| **`S2:tools_lsp_dap`** | 宿主 I/O 钩子与 CLI/LSP/DAP 桥接 | 775 / 779 | **`99.49%`** | 函数覆盖 **`100.00%`** |
| **`S3:runtime`** | 数据栈、任务、线程、OS Reactor、终端 TTY | 11,191 / 11,267 | **`99.33%`** | `runtime_threads.h` `99.76%` · `runtime_impl.h` `99.58%` |
| **`S4:cordis`** | 可选纯 K Cordis 微内核扩展 | 3,477 / 3,508 | **`99.12%`** | `cordis_cli`、`tcp_read` 与运行时 `100%` |
| **`S5:stdlib_k`** | 纯 K 标准库（`crypto`、`tls`、`net`、`time`、`term`、`json`、`os` 等） | 6,927 / 6,953 | **`99.63%`** | **23/27** 文件达 **`100.00%`**（`tls.k` `99.22%`，`crypto.k` `99.55%`） |
| **`S6:packages`** | 原生 `gfx`、`audio`、`ui`、`physics` 包 | 11,265 / 11,345 | **`99.29%`** | `ui.k`、`physics.k`、`gfx.k`、`audio.k` 均 **`100.00%`** |
| **合并 LLVM（`S1..S6`）** | **四平台并集（76 个核心文件）** | **33,971 / 34,191** | **`99.36%`** | **豁免率仅 `0.0113%`**（`4/35,356`，上限 `< 0.500%`） |
| **`S7:vscode_js`** | VS Code 扩展（`node --test`） | — | **`100.00%`** | 47/47 测试通过 |
| **`S8:scripts`** | 发布、覆盖率、文档校验与安装脚本 | 2,411 / 2,412 | **`99.96%`** | 7/8 脚本达 **`100.00%`**（含 `install.sh`） |
| **语言规范引用审计** | `docs/k_spec.md` 规范章节 | **72 / 72** | **`100.00%`** | **0** 失效引用 |

<a id="core-architecture"></a>
## 核心架构

[![K 核心架构。编译器提供本机可执行文件、WASI 命令模块和 TinyCC 进程内执行三条路径。Cordis 根据项目锁选择可选服务。](docs/diagrams/svg/zh/core-architecture.svg)](docs/diagrams/svg/core-architecture.svg)

编译器本身已 **100% 使用 K 自举实现**（`src/k/`），通过纯 C11 引导种子（`bootstrap/k_selfhost.{c,h}`）实现三阶段逐字节不动点自举，负责定义语法、类型、生命周期和检查后的程序表示。本机 C 构建（`--backend=c`，默认）、WASI 与 TinyCC 共用检查器，
再使用针对各目标生成的 C；在 Apple Silicon macOS 上，还提供实验性的纯 K 原生 AArch64 Mach-O 后端（`k build --backend=native`，阶段一），无需外部 C 编译器、链接器或 `codesign` 即可直接生成自签名的原生可执行文件。K 运行时提供数据栈、任务帧和 C ABI。本机构建还支持工作线程
与类型化消息队列。整个仓库（包括默认纯核心 `K_ENABLE_CORDIS=OFF` 以及可选纯 K Cordis 扩展）均实现 **全仓零 C++ 依赖**，且默认核心构建不含任何 Cordis 代码或符号。

[Cordis](docs/zh/design/cordis_microkernel.md) 是位于 `extensions/cordis/` 的可选 **100% 纯 K** 微内核扩展，
仅通过动态 C-ABI 扩展钩子（`src/k/lsp_io.k`，仅在 `-DK_ENABLE_CORDIS=ON` 时启用）与 K 核心单向解耦。各宿主通过版本化
C-ABI 接口选择服务，经验证的锁文件将依赖图绑定到提供者版本和受跟踪输入。Cordis 既可完全独立构建
（`cmake -S extensions/cordis`，生成纯 K 的 `k-cordis` CLI 与原生宿主），也可按需集成进 `k`
（`-DK_ENABLE_CORDIS=ON`）。CPython 与 QuickJS/TypeScript 适配器、TypeScript 及未来的 Node.js
兼容配置、ONNX 推理网关都是可选 Cordis 组件，拥有独立构建目标和经验证的依赖图，绝不是 K
编译器或目标运行时的依赖。[架构说明](docs/zh/architecture.md) ·
[Cordis 设计](docs/zh/design/cordis_microkernel.md) ·
[Cordis CLI 框架](docs/zh/cordis_cli.md)

<a id="dependencies-and-context-map"></a>
## 依赖关系与上下文映射

[![K 依赖关系。CLI 和编辑器共用加载器和检查器。WASI 宿主运行 WebAssembly 产物，可选宿主通过 Cordis 装配服务。](docs/diagrams/svg/zh/context-map.svg)](docs/diagrams/svg/context-map.svg)

黑色实线表示调用或编译产物，靛蓝虚线表示 Cordis 选择与服务接口，灰色点线表示
生成程序共用的运行时支持。编辑器将未保存的文档覆盖到分析快照中并离线解析包。
可选的源码驱动将生成的 K 交给常规编译入口。独立的 TypeScript 运行器使用自己的 Cordis 图。
WASI 宿主运行 WebAssembly 命令模块，并通过预开放目录等方式授予资源访问权限。
[子系统边界](docs/zh/architecture.md#domain-boundaries-in-the-code)

<a id="module-architecture"></a>
## 模块架构

点击任意架构图可打开可编辑的 SVG 源文件。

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

<a id="guest-languages"></a>
### 客体语言

[![客体语言。可选的源码转换将围栏代码块转换为 K，独立运行器用锁定的前端和 QuickJS 执行 TypeScript ESM。](docs/diagrams/svg/zh/guest-languages.svg)](docs/diagrams/svg/guest-languages.svg)

可选的 `k-cordis-source` 驱动将围栏 `using` 块转换为普通 K 和对 CPython 或 QuickJS
的类型化调用。独立的 `k-cordis-ts` 通过 Cordis 选择 TypeScript 前端和 QuickJS，
执行带顶层 `await` 的本地 ESM。这些适配器和运行器均为独立构建选项，不是核心编译器依赖。
Node.js API 和 npm 项目兼容性仍是可选 Cordis 配置的路线图工作。
[嵌入式语言](docs/zh/design/embedded_languages.md) ·
[TypeScript 项目运行器](docs/zh/design/functions_and_typescript_runtime.md#optional-project-runner)

<a id="hosted-providers"></a>
### 宿主服务

[![宿主服务。应用宿主激活有界 TCP、队列策略和基于 ONNX Runtime 的 CPU 推理服务。](docs/diagrams/svg/zh/hosted-providers.svg)](docs/diagrams/svg/hosted-providers.svg)

可选的应用宿主从已验证的图激活 TCP 和队列策略提供者。可选 Linux 云配置增加一个推理网关，
可替换 ONNX Runtime CPU 提供者，限制并发请求，并由监督进程处理内存超限后的恢复。
网关、提供者和 ONNX Runtime 都是 Cordis 部署组件，不是 K 核心依赖。
[有界 TCP 流](docs/zh/design/cordis_microkernel.md#bounded-tcp-streams) ·
[推理网关](docs/zh/design/cordis_microkernel.md#loopback-inference-gateway)

<a id="libraries-and-native-packages"></a>
### 标准库与本机包

[![标准库与本机包。K 模块提供标准库以及由本机依赖支持的图形、音频、UI 和物理接口。](docs/diagrams/svg/zh/libraries.svg)](docs/diagrams/svg/libraries.svg)

`stdlib/` 提供基础工具、集合、I/O 和本机接口辅助函数。`packages/` 提供可选的图形、
音频、UI 和物理 API，使用 `.build` 文件描述本机构建输入。
[标准库](docs/zh/stdlib.md) · [本机包依赖](docs/zh/packages.md)

<a id="project-status"></a>
## 项目状态

当前最新稳定版本为 **[`v0.6.0`](https://github.com/kense-labs/klang/releases/tag/v0.6.0)**（[变更日志](CHANGELOG.md)），提供经 `SHA256SUMS` 校验的 macOS（`arm64` / `x64`）、Linux（`x64` / `arm64`）与 Windows（`x64`）预构建发行包。

`v0.6.0` 基于第一性原理完成编译器后端与优化器关键突破，在配对实测中全面超越开启极致优化的 Rust（`rustc 1.98.1`，`opt-level=3`，`lto="fat"`，`codegen-units=1`，`panic="abort"`，`-C target-cpu=native`），实现 **20/20 规模全胜**（综合 **`1.225×`**，同算法 **`1.111×`**，惯用写法 **`1.851×`**，二进制仅 **`55 KB`**，冷构建快 **`2.5×`**，20/20 峰值内存更低）：引入非空 `TY_REF` 哨兵 `return ... from` 检查（`cg_body.k`）、有界无环单调用者互递归 `SPF_CINLINE` 提升（`opt.k`），以及单元素构造区冗余 `len` 局部缓存消除（`cg_frames.k`）。同时修复 `stdlib/tls.k` 未知加密套件的失败封闭漏洞，删除经数学证明不可达的 `stdlib/json.k`、`src/runtime/runtime_os.h` 与 `scripts/install.sh` 死代码，新增 Z3 + CBMC 形式化证明（变异体 100% 击杀，[`verification/perf-v060`](https://github.com/kense-labs/klang/blob/main/verification/perf-v060/README.md)），全量重验 **13 份 TLA+ 规约**（92,180 去重状态，0 错误），将四端合并 LLVM 覆盖率由 `99.07%` 提升至 **`99.36%`**（`S5:stdlib_k` **`99.63%`**，`S8:scripts` **`99.96%`**，规范引用 `72/72 = 100%`，豁免率 `0.0113%`），持续保持全仓零 C++ 与三阶段逐字节不动点自举。

K 支持泛型、带标签的枚举与模式匹配（含 `.Variant` 前导点简写）、结构体更新（`..base`）、解构绑定、可选链（`?.`）与空合并（`??`）、具名函数实参、具体闭包、特化高阶函数、受检查的动态可调用值、类型化装饰器、`defer` / `errdefer` / `using` 确定性资源清理、无 `main` 直接执行的顶层脚本（含 `async fn main()`、顶级 `await` 与 `async { ... }` 任务块）、结构化任务作用域、可取消异步文件/TCP I/O 与类型化通道、C 回调门禁与跨线程异步桥、DLPack v0.8/v1.0 张量 C ABI 互操作，以及基于 DAP 的源码级调试（`k dap`）。TCP 与 CPU 推理是当前的宿主参考工作负载，WASI 命令模块已在 Wasmtime 上验证。

默认构建（`K_ENABLE_CORDIS=OFF`）为严格隔离的纯粹 K 核心（零 Cordis 引用与符号），在 Linux、macOS、Windows、ASan+UBSan 与 WASI（`wasm32-wasip1`）全平台持续通过 **四端合并 `>= 99%` 源码级覆盖率门禁**（`S1..S6` 四端合并 LLVM 行覆盖率 **99.36%**，全子系统均 `>= 99.1%`，`S5:stdlib_k` **99.63%**；VS Code 扩展 JS `S7` **100.00%**；工具脚本 `S8` **99.96%**；规范引用 **72/72 = 100.00%**；豁免率 **0.0113%**，远低于 `< 0.500%` 上限）。后续里程碑包括裸机启动、更广泛的 Node.js 兼容，以及操作系统、云和 AI 生产目标。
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

未指定 `--version` 时，安装脚本会自动查询并安装 GitHub Releases 上**最新**正式版本（当前为 `v0.6.0`），自动校验 `SHA256SUMS`，将完整运行时布局安装至 `~/.klang/current`（Windows 为 `$HOME\.klang\current`），并自动将 `k` 加入 `PATH`。

**macOS / Linux：**

```sh
curl -fsSL https://raw.githubusercontent.com/kense-labs/klang/main/scripts/install.sh | sh
```

**Windows (PowerShell)：**

```powershell
irm https://raw.githubusercontent.com/kense-labs/klang/main/scripts/install.ps1 | iex
```

可通过 `--version <tag>`、`--profile <default|core|cloud>`、`--dir <path>` 或
`--no-modify-path`（PowerShell 为 `-Version`、`-InstallDir`、`-NoModifyPath`）自定义安装：

```sh
# 指定版本或选择配置档（如 macOS arm64 的 core 或 Linux 的 cloud）
curl -fsSL https://raw.githubusercontent.com/kense-labs/klang/main/scripts/install.sh | \
  sh -s -- --version v0.6.0 --profile core

# 安装完成后，可直接通过 k 进行环境诊断与自升级：
k doctor
k update --check
k update
```

<a id="install-with-mise"></a>
### 使用 mise 安装

推荐使用 [mise](https://mise.jdx.dev) 原生 `github:` 后端安装，可完整保留 `k` 同级的
`stdlib/`、`tcclib/`、`pkg/` 与 `native-runtime/` 目录，并自动追踪最新 GitHub Release：

```sh
mise use -g github:kense-labs/klang
```

也可在 `mise.toml` 中配置短别名 `k`（或按需通过 `asset_pattern` 指定 `core` / `cloud` 变体）：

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

如果有对应平台的预构建包，先对照发布中的 `SHA256SUMS` 校验，再将解压后包含 `k` 的目录
加入 `PATH`。运行时文件需与可执行文件保持在同一安装布局中。
在 Linux 上使用进程内执行需要系统 C 库开发头文件。macOS 需要 Xcode 或
Command Line Tools 提供的 SDK。[GitHub Releases](https://github.com/kense-labs/klang/releases)

Linux 的 `cloud` 压缩包包含预构建的 Cordis 推理网关和 ONNX Runtime CPU 提供者。
准备模型后，用包内的 `k-cordis`（或 `k cordis`）解析提供者锁。
[网关配置](docs/zh/design/cordis_microkernel.md#loopback-inference-gateway)

<a id="run-a-program"></a>
## 运行程序

将以下程序保存为 `hello.k`（短小脚本也可省略 `fn main()` 直接编写顶级语句与 `await`）：

```klang
import std;

fn main() {
    let numbers: i64[4] = [1, 2, 3, 4];
    print(numbers.map() { it * it });
}
```

```sh
build/k check hello.k
build/k run hello.k
build/k build -o build/hello hello.k
./build/hello
```

两次运行都输出 `[1, 4, 9, 16]`。`k run` 通过 TinyCC 在当前进程执行生成的 C。
`k build` 调用 C 工具链生成本机可执行文件，支持包含工作线程的程序。
将编译器加入 `PATH` 后即可使用 `k`。[更多示例](docs/zh/samples.md)

将 `k` 加入 `PATH` 后，也可以一键初始化、运行、测试、生成文档并检查格式：

```sh
k new myapp && cd myapp
k run
k test
k doc --format markdown
k format --check .
```

[K 项目清单](docs/design/kcl-dependencies.md)用 `k.kcl` 声明依赖与项目任务，用 `k.lock` 固定提交和摘要。执行 `k add kense-labs/k-io-buffer` 和 `k lock` 后即可在源码中写 `import io_buffer;`，执行 `k task <name>`（或 `k task --list`）可直接运行清单中定义的构建/测试任务。请一并提交 `k.kcl` 与 `k.lock`。执行 `k vendor` 后可用 `k build --locked --offline` 离线构建。参见[验证证据与反例](https://github.com/kense-labs/klang/blob/main/verification/kcl/README.md)。

<a id="build-a-webassembly-executable"></a>
### 构建 WebAssembly 可执行程序

安装 WASI SDK 和 Wasmtime，将 `WASI_SDK_PATH` 指向 SDK 目录。用同一份 `hello.k`
构建 WASI Preview 1 命令模块。

```sh
export WASI_SDK_PATH=/path/to/wasi-sdk
build/k build --target wasm32-wasip1 hello.k -o build/hello.wasm
wasmtime run build/hello.wasm  # [1, 4, 9, 16]
```

[WASM 构建选项](docs/zh/command_line.md#webassembly-executables)

<a id="develop-k"></a>
## 参与开发

- 学习语言可查阅[教程](docs/zh/tutorial.md)、[语言参考](docs/zh/reference.md)和[标准库](docs/zh/stdlib.md)。
- 开发编译器可查阅[语言规范](docs/zh/k_spec.md)、[实现笔记](docs/zh/implementation.md)和[测试指南](docs/zh/testing.md)。
- 接入编辑器可使用 [VS Code 扩展](docs/zh/vscode.md)或参考[语言服务器指南](docs/zh/editors.md)。
- 技术方向见[架构说明](docs/zh/architecture.md)、[路线图](docs/zh/roadmap.md)和[设计笔记](docs/zh/index.md#design-notes)。

安装 Clang 后可执行编译器基线回归测试，以及全仓 8 子系统 `>= 99%` 覆盖率门禁检查：

```sh
python3 test/run_tests.py --profile baseline --cc native --require-clang
python3 test/scripts_test.py --enforce-min 99.0
```

完整覆盖率构建与 4 平台合并流程见[测试指南 — 源码级覆盖率与 99% 门禁](docs/zh/testing.md#source-based-coverage-and-99-gate)，版本变更记录见 [CHANGELOG.md](CHANGELOG.md)。

<a id="license"></a>
## 许可证

K 的原创贡献采用 [MIT 许可证](LICENSE)。继承代码适用 Apache License 2.0。
带有独立许可证声明的组件按各自的声明分发。
[Apache License 2.0](LICENSE-APACHE) · [来源与署名说明](NOTICE)
