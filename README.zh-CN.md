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
[变更日志](CHANGELOG.md) · [路线图](docs/zh/roadmap.md) · [LTS 支持政策](docs/zh/LTS.md) · [安全审计简报](docs/security_audit_brief.md)

K 是一门 **100% 纯 K 自举**的内存安全系统编程语言：编译器静态检查引用生命周期与所有权，可增长的值存放在地址稳定的数据栈上并在作用域退出时确定性回收，**无 GC 停顿**且可显式控制内存布局。K 支持生成原生可执行文件（默认 C11 后端，以及覆盖 Apple Silicon ARM64、Linux ARM64、Linux x86_64、Windows x86_64 的实验性纯 K 原生机器码后端，并支持 `--embed` 单文件资产嵌入与可选 `--target ape` 跨平台 Fat 二进制）、WASI WebAssembly 模块与进程内 TinyCC JIT。命令行工具为 `k`，源文件扩展名为 `.k`。

K 的长期目标是成为操作系统组件、云服务与高可靠系统基础设施的首选语言——涵盖零 OpenSSL 的纯 K TLS 1.3 控制面、网络与存储服务以及裸机目标。

<a id="quick-start"></a>
<a id="run-a-program"></a>
## 快速开始

一键安装经 `SHA256SUMS` 与 Cosign 校验的发行版（最新稳定版 `v0.9.5`，支持 macOS / Linux / Windows）：

```sh
# macOS / Linux（Windows PowerShell：irm https://raw.githubusercontent.com/kense-labs/klang/main/scripts/install.ps1 | iex）
curl -fsSL https://raw.githubusercontent.com/kense-labs/klang/main/scripts/install.sh | sh
```

将以下程序保存为 `hello.k`（短小脚本也可省略 `fn main()` 直接编写顶级语句与 `await`）：

```klang
import std;

fn main() {
    let numbers: i64[4] = [1, 2, 3, 4];
    print(numbers.map() { it * it });
}
```

静态检查、进程内 TinyCC JIT 即时运行，或编译为原生可执行文件：

```sh
k check hello.k
k verify hello.k              # 内置零外部依赖纯 K 数学形式化证明器
k run hello.k                 # [1, 4, 9, 16]（进程内 TinyCC JIT）
k build -o hello hello.k
./hello                       # [1, 4, 9, 16]（原生可执行文件）
```

初始化、导出接口契约、并发测试（含内联快照与文档测试）并格式化项目（`k.kcl` 声明依赖、能力预算上限与 `k task` 配方）：

```sh
k new myapp --ai && cd myapp              # Vibe-Native AI 脚手架（AGENTS.md、k.kcl、契约与测试）
k api .                                   # 确定性 .ki 契约接口摘要（--check 校验 API 漂移）
k fix . --dry-run                         # 级联自动修复编译错误（let->var、拼写、缺失导入、?、fails、needs）
k mcp --workspace .                       # 内置纯 K stdio MCP 服务器（9 大工具 + 内存热 LSP 缓存）
k run && k test -j auto --doc && k format --check .
```

更多安装方式见[安装发行版](#安装发行版)（`mise`、`--profile core`、手动压缩包），更多程序见[示例集合](docs/zh/samples.md)与 [K 项目清单](docs/design/kcl-dependencies.md)。

## 核心指标总览（`v0.9.5` 实测验证）

| 核心维度 | K（`v0.9.5`，`-O3 --lto --cpu=native`） | 极致优化 Rust（`rustc 1.98.1`，`lto=fat`，`cgu=1`，`panic=abort`，`cpu=native`） | 核心优势 |
| :--- | ---: | ---: | :--- |
| **配对基准性能（Apple M6 · 10 负载 / 20 规模）** | **20/20**（`--first k`）· **19/20**（`--first rust`，**0 慢于**） | 基线（`1.000×`） | 综合 **`1.240×`**（同算法 **`1.125×`**，惯用写法 **`1.867×`**，`sexp-owned` **`1.408×`**） |
| **三平台跨 OS 性能（macOS / Linux / Windows）** | 16 项基准 · 48 个平台单元 | 原始 / 同算法最优安全 Rust | 对比原始 Rust **48/48 全胜**（`1.03×–4.53×`）；对比最优安全 Rust **41/48 更快、0/48 更慢** |
| **峰值内存占用（Peak RSS，20 组规模）** | **20/20 低于或持平**（`sexp-owned`: `124.6 MB`） | `sexp-owned`: `324.8 MB` | 最高节省 **`2.61×` 内存** |
| **可执行文件体积（20 组中位数）** | **`55.0 KB`**（`54.6–55.4 KB`） | `398.7 KB`（`397.4–418.1 KB`） | 缩小 **`7.2×–7.6×`** |
| **冷构建耗时（`-O3 --lto` 中位数）** | **`503 ms`**（`474–538 ms`） | `1,251 ms`（`1,227–1,291 ms`） | 提速 **`2.4×–2.6×`** |
| **工具链安装体积** | **`8.61 MB`** | `1,818.4 MB` | 缩小 **`211×`** |
| **形式化验证** | **13,243** 自举 + **502** 标准库内置 SMT · **61 Z3** + **20 TLA+** + **CBMC 6.11** | — | **0 错误、0 死锁、0 `--cross-check` 分歧、100% cover、81/81+ 变异体全击杀** |
| **四端合并源码覆盖率（`S1..S8`）** | LLVM **`100.00%`**（`62,648/62,648`）· `S7` **`100.00%`** · `S8` **`100.00%`** | — | **100% CI 门禁**（`256` 受检文件、**0 遗漏行**）· 豁免率仅 **`0.010%`** |

<a id="why-k"></a>
## 核心价值

- **100% 纯 K 自举内核（核心无需 C++）**：编译器、CLI、LSP（`k lsp`）、DAP（`k dap`）、声明式项目任务与依赖管理（`k.kcl`、`k task`）及可选 Cordis 微内核（`extensions/cordis/`）全部由纯 K 编写，通过 **8 分片三阶段逐字节不动点自举验证**（`bootstrap/k_selfhost_{common.h,h,00..07.c}` == Stage-1 == Stage-2），使用 **5 个纯 C11 宿主文件（1,648 行）**，核心无需 C++ 编译器。
- **无 GC 停顿、低心智负担的内存安全**：地址稳定虚拟内存数据栈（含大分配守卫间隙检查 `k_stack_check_large`）+ 作用域退出确定性回退、编译期引用根/所有权验证（含 LIFO `defer` 缩容拦截与 `errdefer` 互斥所有权）、边界检查消除（BCE）、非空 `TY_REF` 零开销哨兵返回与 `defer` / `errdefer` / `using`，在零隐式堆逃逸前提下提供 C 级存储掌控力。
- **全面超越极致优化 Rust（同机配对 + 三端矩阵双重实证）**：同机配对实测全面领先开启全量极致编译选项的 Rust（`rustc 1.98.1`，`opt-level=3`，`lto="fat"`，`codegen-units=1`，`panic="abort"`，`-C target-cpu=native`），`--first k` **20/20 更快**（综合 **`1.240×`**，同算法 **`1.125×`**，惯用写法 **`1.867×`**，`sexp-owned` **`1.408×`**），`--first rust` 稳定 **`1.227×`**（**19/20 更快、0/20 统计显著更慢**），同时二进制缩小 **7.2×**、冷编译提速 **2.5×**、全部 20 组峰值内存更低。
- **零外部依赖原生数学形式化验证（`k verify` 与 `k claims`）**：编译器内置纯 K 数学定理证明器（默认 `--solver builtin`，可选 `--solver z3`，以及 fail-closed 差分审计 `--cross-check` 与 `--stats`），无需安装任何外部求解器。支持逐级安全限定符（`checkfree`、`abortfree`、`total`、`nowrap`、`default abortfree;`、`default nowrap;`、`may_abort`）、`requires`/`ensures`/`struct invariant`（含嵌套标量结构体与浮点结构体不变量）、循环 `invariant`/`decreases`（含早退 `return`/`break`/`continue`、LIFO `defer`、`guard`、值语义块与 `for`/`while` 零可信基 Template Houdini）、良基归纳 `recursive fn` + `decreases`、双变量嵌套量词与二分查找精确不存在证明 + `swap` 数组帧、纯 K 零依赖有界浮点（`f64`/`f32` + McCormick 双线性包络 + `smoothstep` SOS + 卡尔曼增益与方差收缩）、比例缩放整数除法与原生 `min`/`max`/`abs`/`clamp` + 精确 `~x` 位取反、可增长 `T[>..]` / 有界 `T[..N]` 容器契约、结构体定长数组字段与 SoA 结构体切片（`Point[:]`）、变量移位与非负位运算区间公理（64 变量 Omega-Test FM 求解器）、流敏感可空引用 `T&?` 空安全、多返回值契约（`result_0..result_7`）、精确截断转换 `as!`、子切片（`xs[lo..hi]`）、带负载 `enum` ADT 与 `match`、复合结构体/枚举 `==`/`!=`、编译期擦除 `spec fn`/`forall`/`exists`/`old`/`distinct`/`ghost`、静态证明无竞态的 `par for`（自动生成 OpenMP/Clang/GCC 并行向量化指令）、三阶段 `Vacuous`/`Weak-Spec`/`SMT-Verified` 自闭环证明、`--freeze` 防削弱锁、`--emit-repro`/`--replay`、富 `--sarif` 2.1.0（含 `codeFlows` 反例追踪）、`--proof-cert` + 离线密码学验签 `--verify-cert`、可复现 `--emit-smt2` 审计导出、`--dir` 批量验证与完整 C11 `--emit-bmc` 校验桩导出。详见 [原生数学形式化验证指南](docs/zh/formal_verification.md) 与 [声音性证明台账](docs/SOUNDNESS_RECORD.md)。
- **全链路形式化验证 + 四端 `100.00%` 覆盖率门禁**：并发原语（基于 OS `Condvar` 的 `Once`/`WaitGroup`/`Semaphore`/写者公平 `RwLock` 对应 `SyncPrimitives` 与 `ContextAndPool`）、级联 `Context` 取消树与有界 `http.pool`、Reactor FD 复用无 ABA 死锁（`IoReactorFdReuse`）、Cordis 流控唤醒与双所有权释放（`CordisTcpStream`）、外部任务释放前静默等待（`ForeignTaskQuiesce`）、编译器优化（`??` 所有权汇合、混宽整数折叠、C-ABI 对齐暂存、BCE 无回绕与 `BCE_INF` 哨兵保护）、数据栈守卫间隙检查、无 UB 相对偏移编码、64×64→128 位宽算术、UTC 日历双射、恒定时间 4-way 硬件 AES-CTR/GHASH/U256/low-S、FIPS 186-5 P-256 密钥生成、RFC 5280/6125 X.509v3 `KeyUsage`/`EKU`/关键扩展校验、TLS 1.3 加密套件与收发 $2^{24}$ 上限失败封闭校验、Wave 11–20 解析器/B-Tree/PRNG/TZif/流式 JSON/W3C `traceparent` 边界以及动态 `task_scope` 内存安全均经 **TLA+**、**Z3** 与 **CBMC** 形式化证明（**81/81** 植入变异体全击杀、CBMC **100%** cover），叠加 **TSan / ASan+UBSan+LSan** 与 **100.00%** 四端合并行覆盖率门禁（全部受控 `S1..S8` 子系统 **0 遗漏行**，`75/75` 规范 100% 覆盖）。
- **受检错误、静态能力、精化别名、并行构建与 Vibe-Native AI 工具链（`v0.9.5`）**：原生支持受检错误集合（`fails { E1, E2 }`、`fail`、后缀 `?` 子集拓宽、`catch`、`??` 及同步/异步/原生/SMT 全链路一致的 `errdefer` 错误清理）、静态类型化能力（`needs { Fs, Net, Clock, ... }`、`default needs`、`k.kcl` 包级 `capabilities` 预算门禁 `cap_budget_exceeded`、`k claims --json`、`k query caps`）、`f"..."` 字符串插值、`match` 分支守卫（`pat if cond`）与闭区间范围模式（`lo..=hi`）、字节切片 `match` 模式匹配（`"POST ", ..rest`、`[0x16, 0x03, ver, ..body]`，直通 `checkfree` BCE 与 `builtin+z3` `--cross-check`）、上下文 `readonly` 结构体/字段封装（`readonly_violation`）、零宏内置 `@derive(Eq, Json, Debug, Hash, SqlRow, Default)` 与零开销精化类型别名（`type Port = u16 where self >= 1 && self <= 65535;`）。支持多核并行分片构建 `k build --split-c <N> [-j N|auto]` 与内容寻址 `.o`/`.obj` 增量分片缓存（叠加 `k check`/`k lsp`/`k verify` `4.6×–6.9×` 提速与零 TLS `K_GL`）。内置 `.k/store/v1` 定义级哈希驱动模块化 `builtin-v6` 证明缓存、零外部依赖纯 K **`k mcp`** stdio JSON-RPC 2.0 服务器（9 大 AI 工具 + 内存热 LSP 缓存）、**`k fix`** 级联自动修复（`let`→`var`、唯一拼写纠错、缺失标准库导入、`?`/`fails`/`needs`、`recursive`、显式/冗余 `as T`）、`k verify --json` AI 证明修复提示 `"hint"`、`k test --json` 结构化差异 `"diff"`（`testing::expect_eq_str`）、**`k new --ai`** Vibe-Native 项目脚手架（`AGENTS.md` + `k.kcl` + 形式化契约与测试）、`k api`（确定性 `.ki` 契约摘要与 `--check` 漂移门禁）、`k ide`（无状态无头 LSP `outline`/`def`/`refs`/`hover`/`symbols`）、`k query`、LSP `textDocument/codeAction`、并行测试 `k test -j auto`、`k test --coverage`、`k test --affected`、内联快照测试（`testing::expect_snapshot` + `k test -u/--update`）、可执行文档测试（`k test --doc`）、属性测试 `fn prop_*` 与选择流缩减（`--seed`/`--replay`）、跨线程安全继承的 6 大密闭能力 `provide` 依赖注入（`Fs`/`Clock`/`Env`/`Rand`/`Net`/`Console` + 确定性虚拟异步时钟），以及 `--embed <dir>` 单文件嵌入与可选 `--target ape`；同时具备完整企业供应链安全（`k sbom`、CycloneDX 1.5 + Cosign OIDC、Ed25519 `k update --verify-sig` / `k publish --sign-key`、`k symbolize`、`scripts/ga_audit_bundle.py` 与 [LTS.md](docs/zh/LTS.md) Tier-1 v1.0 兼容锁）。
- **开箱即用的零外部依赖纯 K 标准库（210 个模块，含 100 个已形式化验证核心模块）与共享 OS Reactor**：内置单线程共享 OS 事件循环 Reactor（`kqueue`/`epoll`）、无锁 $O(1)$ 定向 Waker、可唤醒 `sync::CancelToken`、零延迟 OS `Condvar` 同步原语（`sync::{Condvar,Once,WaitGroup,Semaphore,RwLock}`）、`sync.{lease,crdt,raft_log,gcra,backoff}` 与结构化 `context`（级联取消、截止时间、W3C `traceparent`）；核心基础库（`io`、含精确 IEEE-754 `parse_f64` 的 `fmt`、`fs`、`fsm`、`embed` 单文件内嵌资产、`verify.model` 纯 K 进程内 BFS 有限状态模型检测器、含 `ShrinkTape`/快照/密闭替身的 `testing`、`rand`、跨平台 `time.tz`）；原生 TLS 1.2/1.3 与防 SSRF 流式 HTTP/HTTPS 客户端（`http.client` 含 `http::Loopback`）、有界 Keep-Alive 连接池（`http.pool`）及防走私 `http.server`（`http.{router,cookie,headers,health,idempotency,webhook,mime,sse,cache,etag,problem,signature,cors,h2}`）；纯 K RFC 8446 TLS 1.3（X25519 + 恒定时间 NIST P-256 ECDHE、`HelloRetryRequest`、在线 OCSP Stapling、系统根证书加载器、CRL/OCSP 吊销策略与 mTLS）、RFC 6960 OCSP（`crypto.ocsp`）、RFC 7636 OAuth2 PKCE（`security.oauth2`）、64 位掩码 RBAC（`security.rbac`）、零泄漏密文与密钥轮换（`security.secret`）、零信任 ABAC（`security.policy`）、SLSA Ed25519 证明（`security.attest`）与恒定时间现代密码学（`aes256`、`xchacha20`、`ed25519`、`x25519`、`blake3`、`blake2b`、`sha3`、硬件加速 `sha256`、`argon2`、`scrypt`、`hkdf`、`otp`、`jwt`）；原生压缩与归档（`compress.{gzip,lz4,columnar,rle,huffman}`、`archive.{tar,zip}`）；丰富编解码（`json`/`json.{pointer,stream,patch}`/`encoding.{json_schema,netstring}`、`toml`、`yaml`、`xml`、`ini`、`dotenv`、`cbor`、`msgpack`、`protobuf`、`asn1`、`pem`、`base32`/`base58`/`bech32`/`z85`/`qp`/`leb128`/`punycode`/`ulid`/`html`）；网络协议与存储引擎（`net.{ip,cidr,dns,ws,mac,resp,redis,pgwire,pg,mysql,pool_mgr,mqtt,amqp,kafka,socks5,stomp}` 含 PG `COPY IN/OUT` 与 Redis Cluster/Sentinel，`storage.{wal,lsm,btree_page,cuckoo,kv_store}`）；数据结构与科学计算（`collections`、`collections.{btree,bloom,trie,ringbuf,graph,union_find,hll,fenwick,cms,interval,sparse_set,piece_table,consistent_hash,skip_list,rope,bitvec,treap,lru_k,dag}`、`heap`、`math.{checked,linalg,bigint,decimal,rational,complex,fft,geom2d,poly,interp,fixed,kalman}`, `stats`）；以及运维与文本诊断能力（`cli`、`log`、`metrics`、`diag.{pprof,histogram,fuzz,audit,slo,sbom,span,watchdog}`、`rate`、`semver`、`path`、`url`、`uuid`、`time.duration`、`text.{glob,scanner,aho_corasick,diff,fuzzy,markdown,template,cron,table,wrap,unicode,case,shell}`、`os`、`sys`、`term`）——其中 **100 个核心模块**（**502 条 `SMT-Verified` 契约** / **142 个目标组** + **61 条 Z3 声音性定理** + **3 套 TLA+ 规约**）在 CI 中由纯 K 内置证明器持续门禁校验（`test/stdlib_verify_gate.py`、`verification/verify_all.py`）。

<a id="benchmarks-vs-extreme-rust"></a>
## 对比极致优化 Rust 实测数据

基于哈希锁定清单的[配对基准测试](bench/EVAL_SPEC.md#32-配对-k-vs-rust)（`--extreme-rust`，每种规模 7 组交替配对实测，Apple M6，`rustc 1.98.1` 全开 `opt-level=3` + `lto="fat"` + `codegen-units=1` + `panic="abort"` + `-C target-cpu=native` 对比 `k build -O3 --lto --cpu=native`，同时验证 `--first k` 与 `--first rust` 双向顺序）。

| 工作负载 | 分类 | 规模 | K 中位数 | 极致 Rust 中位数 | Rust / K（`--first k`，95% CI） | Rust / K（`--first rust`） | 峰值内存（K vs Rust） |
| :--- | :--- | ---: | ---: | ---: | ---: | ---: | ---: |
| `sum` | 同算法评分 | 16,000,000 | 24.51 ms | 31.17 ms | **`1.272×`** `[1.265, 1.280]` | **`1.279×`** | 62.8 vs 62.8 MB |
| `calc` | 同算法评分 | 400,000 | 85.15 ms | 88.14 ms | **`1.034×`** `[1.031, 1.038]` | **`1.040×`** | 1.75 vs 1.78 MB |
| `graph-csr` | 同算法评分 | 500,000 | 51.38 ms | 56.10 ms | **`1.094×`** `[1.078, 1.109]` | **`1.089×`** | 55.2 vs 55.3 MB |
| `logscan` | 同算法评分 | 2,000,000 | 9.41 ms | 10.64 ms | **`1.129×`** `[1.117, 1.139]` | **`1.140×`** | 17.8 vs 17.8 MB |
| `blur-rows` | 同算法留出 | 2,048 | 12.01 ms | 12.47 ms | **`1.026×`** `[0.989, 1.053]` | **`1.056×`** | **9.75 vs 17.39 MB** |
| `lru-open` | 同算法留出 | 8,000,000 | 106.33 ms | 109.21 ms | **`1.034×`** `[1.022, 1.047]` | **`1.018×`** | **33.0 vs 35.2 MB** |
| `file-copy` | 同算法留出 | 8 MiB | 1.97 ms | 2.04 ms | **`1.014×`** `[0.891, 1.141]` | `0.991×`* | 9.78 vs 9.80 MB |
| `respond-dto` | 惯用写法评分 | 400,000 | 102.80 ms | 216.64 ms | **`2.105×`** `[2.097, 2.111]` | **`2.108×`** | **1.75 vs 2.00 MB** |
| `word-count` | 惯用写法评分 | 4,000,000 | 116.37 ms | 198.22 ms | **`1.701×`** `[1.694, 1.708]` | **`1.637×`** | **105.8 vs 145.9 MB** |
| `sexp-owned` | 惯用写法留出 | 100,000 | 310.31 ms | 418.91 ms | **`1.347×`** `[1.335, 1.361]` | **`1.387×`** | **124.6 vs 324.8 MB** |
| **综合（全部 20 规模）** | **全部工作负载** | — | **20/20**（`--first k`）· **19/20**（`--first rust`） | 基线 | **`1.225×`** `[1.215, 1.236]` | **`1.224×`** `[1.214, 1.233]` | **20/20 更省内存** |

> \* `v0.7.0` 进一步将配对综合加速提升至 **`1.240×`** `[1.223, 1.258]`（`--first k`）/ **`1.227×`** `[1.211, 1.243]`（`--first rust`），其中 **同算法评分 `1.125×` / `1.124×`**，**惯用写法评分 `1.867×` / `1.882×`**，**惯用写法留出（`sexp-owned`）`1.408×` / `1.395×`**（`0/20` 统计显著更慢）。上表单项明细保留 `v0.6.0` 清单基线（`file-copy 8 MiB` `0.991×` `[0.916, 1.074]` 为 I/O 抖动区间持平）。复现方式与方法学见 [`verification/perf-v070/README.md`](https://github.com/kense-labs/klang/blob/main/verification/perf-v070/README.md) · [`verification/perf-v060/README.md`](https://github.com/kense-labs/klang/blob/main/verification/perf-v060/README.md)；三平台完整实测证据（macOS ARM64、Linux ARM64 GCC 15.2、Windows x64 Clang 22，7,620 组原始样本）见 [`verification/platforms/pure-k-e2e/README.md`](https://github.com/kense-labs/klang/blob/main/verification/platforms/pure-k-e2e/README.md)。

<a id="formal-verification-and-coverage"></a>
## 形式化验证与四端覆盖率

### 形式化验证证明台账

| 验证层级 | 引擎与证明文件 | 验证范围与结论 |
| :--- | :--- | :--- |
| **内置证明器、元验证与已验证标准库** | **Z3 SMT2 + TLA+ TLC + 内置证明器**（`verification/verify_all.py`、`bce_and_restrict.smt2`、`ClaimsCacheProtocol.tla`、`SupplyChainInstall.tla`、`provide_det_async.tla`、`test/stdlib_verify_gate.py`） | **61 条 Z3 声音性定理 + 42+ 个植入变异体**（覆盖 BCE、`restrict`、`par for`、循环霍尔/早退、`defer`/`errdefer`/CPS/`guard`、双变量嵌套量词与二分查找精确不存在、比例缩放除法、符号 `VN_MOD`、四象限有符号 `/` 与 `%`、`smoothstep` SOS / 卡尔曼增益、`~x`、归纳递归、可空 `T&?`、多返回值/`as!`、子切片、`for`/`while` 零可信基 Houdini、内置有界浮点与 McCormick 包络、可增长/有界容器与 SoA 切片、变量移位/位运算、Blood M1–M4 能力/精化/错误集合、模块化 `fails`/`?`、字节切片 `match` 前缀剪枝、离线 `--verify-cert`、`--emit-smt2` 与 `--cross-check`）+ **3 套 TLA+ TLC 规约**（`ClaimsCacheProtocol` 4/4、`SupplyChainInstall` 3/3、`provide_det_async` 6/6 变异体全捕获）+ **`13,243` 条自举编译器证明义务**（`4,626` 函数、`37` `SMT-Verified`、0 反例/0 空真/0 未知）+ **210/210** 全部标准库单文件独立验证通过（**100** 个核心模块 / **502** 条契约 / **142** 目标组锁定于 `test/stdlib_verify.lock`）；台账见 [`docs/SOUNDNESS_RECORD.md`](docs/SOUNDNESS_RECORD.md) |
| **并发与运行时状态机** | **TLA+ / TLC 与穷举 BFS**（`specs/tla/*.tla`，18 份规约） | **0 错误、0 死锁**（覆盖 `Blocking`、`ByteInterval`、`Channel`、`ContextAndPool` 含 `4/4` 变异体、`CordisTcpStream` 含 `2/2` 变异体、`DenseBatch`、`DenseLru`、`DirectAwait`、`DllFaultCleanup`、`ForeignTaskQuiesce` 含 `3/3` 变异体、`IoReactor` 含 `5/5` 变异体、`IoReactorFdReuse` 含 `2/2` 变异体、`Mpmc`、`ResultStack`、`Spsc`、`SpscCached`、`SyncPrimitives` 含 `4/4` 变异体、`WideRing`；**TLA+ `20/20` 植入变异体全击杀**） |
| **编译器优化、算术、TLS 与标准库** | **Z3 SMT2**（`verification/**/*.smt2`，91 个文件 / 352 项检查） | **0 错误**：`m1_proofs.smt2`（`8/8` `unsat`、`8/8` 变异体：写者公平 `RwLock`、`Semaphore` 守恒、`context` 截止时间/上限、`http.pool` 容量、19 位 `parse_f64` BV64、W3C `traceparent`）、`wave11_proofs.smt2`（`8/8`、`8/8` 变异体）、`v082_proofs.smt2`（`6/6`）、`v081_proofs.smt2`（`6/6`）、`v080_proofs.smt2`（`7/7`）、`v071_proofs.smt2`（`6/6`）、`v070_proofs.smt2`（`6/6`），以及 `v060_proofs.smt2`、`mul_wide.smt2`、`utc_bijection.smt2`（`19/19` Z3 变异体） |
| **有界模型检测与变异测试** | **CBMC 6.11**（`verify_v082.c`、`verify_v081.c`、`verify_v080.c`、`verify_v071.c`、`verify_v070.c`、`verify_v060.c`、`verify_v051.c`、`verify.c`） | **0 断言失败**（`verify_v082.c` 10 项属性、`22/22` = `100%` cover、`10/10` 变异体；`verify_v081.c` `133/133`、`24/24` = `100%` cover、`10/10` 变异体；`verify_v080.c` `146/146` + `4/4` 变异体；`verify_v071.c` `31/31` + `4/4` 变异体；`verify_v070.c` `94/94` + `4/4` 变异体；以及 `v060`/`v051`/`v050`）；**CBMC `41/41` 植入变异体全击杀** |
| **内存/竞态检测与穷举调度** | **TSan + ASan + UBSan + LSan**（`verify_scope_exhaustive.c`、`-Werror=align-mismatch`） | **1,554/1,554** 穷举动态 `task_scope` 调度（`1/1` 变异体、0 泄漏、0 UAF、并发上限精确）；共享 `kqueue`/`epoll` Reactor 与 TLS 1.3 **0 数据竞争、0 对齐 UB**（全栈共 **`81/81` 植入变异体全击杀**） |

详细证明证据：[`verification/ga-m1`](https://github.com/kense-labs/klang/blob/main/verification/ga-m1/README.md) · [`verification/stdlib-wave11`](https://github.com/kense-labs/klang/blob/main/verification/stdlib-wave11/README.md) · [`verification/perf-v082`](https://github.com/kense-labs/klang/blob/main/verification/perf-v082/README.md) · [`verification/perf-v081`](https://github.com/kense-labs/klang/blob/main/verification/perf-v081/README.md) · [`verification/perf-v080`](https://github.com/kense-labs/klang/blob/main/verification/perf-v080/README.md) · [`verification/perf-v071`](https://github.com/kense-labs/klang/blob/main/verification/perf-v071/README.md) · [`verification/perf-v070`](https://github.com/kense-labs/klang/blob/main/verification/perf-v070/README.md) · [`verification/perf-v060`](https://github.com/kense-labs/klang/blob/main/verification/perf-v060/README.md) · [`verification/hardening-v051`](https://github.com/kense-labs/klang/blob/main/verification/hardening-v051/README.md) · [`verification/stdlib-runtime-v050`](https://github.com/kense-labs/klang/blob/main/verification/stdlib-runtime-v050/README.md)

### 四端合并源码级覆盖率门禁（Linux + macOS + Windows + WASI）

以下为 `main`（`570aba5a`，`Coverage (100% Gate)` 运行 [`51987411264`](https://github.com/kense-labs/klang/actions/runs/51987411264)，全子系统 **100.0%** 强制门禁）实测精确数据：

| 子系统 | 覆盖范围 | 已覆盖 / 总行数 | 行覆盖率 | 关键指标 |
| :--- | :--- | ---: | ---: | :--- |
| **`S1:compiler_core`** | 纯 C11 编译器宿主与 JIT 胶水 | 377 / 377 | **`100.00%`** | **0** 遗漏行（4 文件） |
| **`S2:tools_lsp_dap`** | 宿主 I/O 钩子与 CLI/LSP/DAP 桥接 | 803 / 803 | **`100.00%`** | **0** 遗漏行（2 文件） |
| **`S3:runtime`** | 数据栈、任务、线程、OS Reactor、密闭 `provide`、gzip/TLS/SHA256 | 15,732 / 15,732 | **`100.00%`** | 全部 6 个头文件 **0** 遗漏行 |
| **`S4:cordis`** | 可选纯 K Cordis 微内核扩展 | 3,248 / 3,248 | **`100.00%`** | 全部 12 个模块 **0** 遗漏行 |
| **`S5:stdlib_k`** | 纯 K 标准库（210 个模块，含 100 个已形式化验证核心模块：`embed`、`verify.model`、`sql`、`http.*`、`net.*`、`storage.*`、`sync.*`、`collections.*`、`math.*`、`crypto.*`、`security.*`、`diag.*` 等） | 31,128 / 31,128 | **`100.00%`** | **207/207** 受检文件全部达 **`100.00%`** |
| **`S6:packages`** | 原生 `gfx`、`audio`、`ui`、`physics` 包 | 11,360 / 11,360 | **`100.00%`** | **0** 遗漏行（25 文件） |
| **合并 LLVM（`S1..S6`）** | **四平台并集（256 个核心文件）** | **62,648 / 62,648** | **`100.00%`** | **0 遗漏行** · 豁免率仅 **`0.010%`**（`4/40,582`，上限 `< 0.500%`） |
| **`S7:vscode_js`** | VS Code 扩展（`node --test`） | — | **`100.00%`** | 5/5 JS 文件 · `--test-coverage-lines=100` |
| **`S8:scripts`** | 发布、覆盖率、文档校验与安装脚本 | — | **`100.00%`** | 8/8 脚本全部达 **`100.00%`**（`--enforce-min 100.0`） |

> **口径透明说明**：`S1..S8` 覆盖 C11 宿主与 JIT 胶水、全部运行时头文件、纯 K 标准库、原生包、可选 Cordis 微内核、VS Code 扩展及工具链脚本（见 `scripts/coverage_report.py`）。`src/k/` 下的纯 K 自举编译器源码（约 15.5 万行）未计入 `S1..S6` 的 LLVM 行覆盖分母，而是通过 8 分片三阶段逐字节不动点自举（`bootstrap/k_selfhost_{common.h,h,00..07.c}` == Stage-1 == Stage-2）、Z3/CBMC 优化与健全性证明以及完整编译器与端到端测试套件验证。

<a id="core-architecture"></a>
## 核心架构

[![K 核心架构。100% 纯 K 自举编译器驱动本机 C/AArch64 构建、WASI 命令模块和 TinyCC 进程内执行，可选解耦 Cordis 微内核按锁选择宿主服务。](docs/diagrams/svg/zh/core-architecture.svg)](docs/diagrams/svg/zh/core-architecture.svg)

编译器本身 **100% 使用 K 自举实现**（`src/k/`），通过 8 分片纯 C11 引导种子（`bootstrap/k_selfhost_{common.h,h,00..07.c}`）实现三阶段逐字节不动点自举，负责定义语法、类型、生命周期和检查后的程序表示。本机 C 构建（`--backend=c`，默认，支持多核并行 `--split-c <N>`）、WASI、可选 Cosmopolitan Fat APE（`--target ape`）与 TinyCC JIT 共用检查器与生成的 C；实验性纯 K 原生机器码后端（`k build --backend=native`）现已覆盖 `arm64-apple-darwin`、`aarch64-unknown-linux-gnu`、`x86_64-unknown-linux-gnu` 与 `x86_64-pc-windows-msvc`，可直接生成原生可执行文件，无需外部 C 编译器或链接器（`test/diff_backends.py` 已全绿通过 **42/42** 项，涵盖 `01_tour`/`06_functions`/`08_bignum`/`11_maze`/`19_vm`/`20_life`）。K 运行时（`src/runtime/`）提供地址稳定数据栈、任务帧、共享 `kqueue`/`epoll` OS Reactor、线程继承式密闭 `provide` 槽位、工作线程与 C ABI 钩子。

默认构建（`K_ENABLE_CORDIS=OFF`）为严格隔离的纯 K 核心（零 Cordis 代码或符号，零 C++）。[Cordis](docs/zh/design/cordis_microkernel.md) 是位于 `extensions/cordis/` 的可选 **100% 纯 K** 微内核扩展，仅通过动态 C-ABI 钩子（`src/k/lsp_io.k`，仅 `-DK_ENABLE_CORDIS=ON` 时启用）与 K 核心单向解耦，亦可独立构建（`cmake -S extensions/cordis`）。

[架构说明](docs/zh/architecture.md) · [全部 18 张中文架构图解](docs/zh/diagrams.md) · [Cordis 设计](docs/zh/design/cordis_microkernel.md) · [变更日志](CHANGELOG.md)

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
| **CLI、构建、包管理与 DAP** | `src/k/{cli_main,cli_api,cli_ide,cli_fix,cli_mcp,cli_test,build,packages,project_tasks,dap}.k` | [`toolchain.svg`](docs/diagrams/svg/zh/toolchain.svg) | [命令行](docs/zh/command_line.md) · [包管理](docs/zh/packages.md) · [DAP 调试](docs/zh/design/debugging.md) |
| **语言服务器（`k lsp`）** | `src/k/compiler/lsp_{server,workspace,analysis,features}.k` | [`language-server.svg`](docs/diagrams/svg/zh/language-server.svg) | [编辑器接入](docs/zh/editors.md) · [LSP 设计](docs/zh/design/language_server.md) |
| **标准库与原生包** | `stdlib/**/*.k`（210 个纯 K 模块，含 100 个已验证核心模块）· `packages/`（`gfx`/`audio`/`ui`/`physics`） | [`libraries.svg`](docs/diagrams/svg/zh/libraries.svg) | [标准库](docs/zh/stdlib.md) · [原生包](docs/zh/packages.md) |
| **可选 Cordis 与客座语言** | `extensions/cordis/`（纯 K：`k-cordis`、TCP、CPython/QuickJS/TS） | [`cordis.svg`](docs/diagrams/svg/zh/cordis.svg) · [`guest-languages.svg`](docs/diagrams/svg/zh/guest-languages.svg) · [`hosted-providers.svg`](docs/diagrams/svg/zh/hosted-providers.svg) | [Cordis 设计](docs/zh/design/cordis_microkernel.md) · [嵌入式语言](docs/zh/design/embedded_languages.md) |
| **对比极致 Rust 基准** | [`python3 bench/run_bench.py paired --help`](bench/EVAL_SPEC.md) | [`benchmark-architecture.svg`](docs/diagrams/svg/zh/benchmark-architecture.svg) | [v0.7.0 报告](https://github.com/kense-labs/klang/blob/main/verification/perf-v070/README.md) |

</details>

<a id="install-a-release"></a>
## 安装发行版

<a id="quick-install-one-liner"></a>
### 一键安装

未指定 `--version` 时，安装脚本会自动查询并安装 GitHub Releases 上**最新**正式版本（`v0.9.5`），自动校验 `SHA256SUMS`（并支持 Ed25519 `KLANG_VERIFY_PUBKEY` / Cosign OIDC 签名包），将完整运行时布局安装至 `~/.klang/current`（Windows 为 `$HOME\.klang\current`），并自动将 `k` 加入 `PATH`。

**macOS / Linux：**

```sh
curl -fsSL https://raw.githubusercontent.com/kense-labs/klang/main/scripts/install.sh | sh
```

**Windows (PowerShell)：**

```powershell
irm https://raw.githubusercontent.com/kense-labs/klang/main/scripts/install.ps1 | iex
```

可通过 `--version <tag>`、`--profile <default|core>`、`--dir <path>` 或 `--no-modify-path`（PowerShell 为 `-Version`、`-InstallDir`、`-NoModifyPath`）自定义安装：

```sh
# 指定版本或选择可复现 core 配置档（支持 macOS arm64 与 Linux x64/arm64）
curl -fsSL https://raw.githubusercontent.com/kense-labs/klang/main/scripts/install.sh | \
  sh -s -- --version v0.9.5 --profile core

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

也可在 `mise.toml` 中配置短别名 `k`：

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

macOS arm64 与 Linux x64/arm64 均提供可复现的 `core` 核心压缩包（仅含编译器、标准库与运行时，不含桌面原生包）。

<a id="ide-kstudio"></a>
## IDE：KStudio

如需开箱即用的 K（`.k`）与 KCL（`.kcl`）桌面开发体验，推荐下载 **[KStudio](https://github.com/kense-labs/kstudio)** —— 基于 Rust 与 GPUI 打造的原生高性能桌面 IDE（零遥测，MIT 开源协议）：

- **下载安装（macOS Apple Silicon）**：前往 **[KStudio GitHub Releases](https://github.com/kense-labs/kstudio/releases/latest)** 下载经 Apple Developer ID 签名与公证的离线安装器（`KStudio-Installer-<version>-darwin-arm64.dmg`），安装后自动检测更新并校验 SHA-256 与签名原地升级。
- **原生 K 与 KCL 支持**：内置 `.k` / `.kcl` 语法高亮、代码片段、`k.kcl` 实时诊断/补全/悬停文档/格式化/大纲；安装 `k`（位于 `PATH` 或配置 `klang.compilerPath`）后自动对接 `k lsp` 与 `k dap`，并提供 **K: Check Program**、**K: Run with JIT** 与 **K: Build Executable** 命令。
- **高效工作台**：内置 IntelliJ IDEA 快捷键方案、基于 `libghostty-vt` 的 GPU 终端、兼容 Open VSX 扩展生态及 13 种离线显示语言（含简体中文）。
- **其他编辑器**：也可使用 [VS Code 扩展](docs/zh/vscode.md)，或在任意支持 LSP/DAP 的编辑器中接入 `k lsp` / `k dap`（详见[编辑器指南](docs/zh/editors.md)）。

<a id="build-from-source"></a>
## 从源码构建

默认核心与可选 Cordis 扩展需要 CMake 3.27+、C11 编译器和 Git，测试使用 Python 3。选择 `physics` 或 `all` 时，Box3D 及其封装需要 C17。以上配置仅构建所需的 C 库，无需 C++ 编译器。Linux X11 图形构建还需要 SDL 的依赖，包括 XTest（Ubuntu 的 `libxtst-dev`），详见 [CI 依赖清单](https://github.com/kense-labs/klang/blob/main/.github/workflows/ci.yml)。

在仓库根目录执行以下命令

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

- 学习语言：[零基础教程](docs/zh/tutorial.md) · [生产实战手册（Cookbook）](docs/zh/cookbook.md) · [惯用 K 最佳实践](docs/zh/effective_k.md) · [语言参考](docs/zh/reference.md) · [标准库（210 模块）](docs/zh/stdlib.md) · [实战示例（35 个）](docs/zh/samples.md)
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
