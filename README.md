<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/logo/kense-mark-dark.svg">
  <img src="docs/logo/kense-mark-light.svg" alt="Kense mark for the K programming language" width="96" height="96">
</picture>

# The K programming language

[<picture><source media="(prefers-color-scheme: dark)" srcset="docs/logo/badge-k-language-dark.svg"><img src="docs/logo/badge-k-language-light.svg" alt="K Language (.k)" height="28"></picture>](docs/reference.md)

[![CI](https://github.com/kense-labs/klang/actions/workflows/ci.yml/badge.svg)](https://github.com/kense-labs/klang/actions/workflows/ci.yml)
[![Coverage (99% Gate)](https://github.com/kense-labs/klang/actions/workflows/coverage.yml/badge.svg)](https://github.com/kense-labs/klang/actions/workflows/coverage.yml)
[![Pages](https://github.com/kense-labs/klang/actions/workflows/pages.yml/badge.svg)](https://github.com/kense-labs/klang/actions/workflows/pages.yml)
[![Release](https://img.shields.io/github/v/release/kense-labs/klang?label=release)](https://github.com/kense-labs/klang/releases/latest)

English · [简体中文](README.zh-CN.md)

[Why K](#why-k) · [Benchmarks vs Rust](#benchmarks-vs-extreme-rust) ·
[Formal Verification & Coverage](#formal-verification--4-os-coverage) ·
[Architecture](#core-architecture) · [Modules](#module-architecture) ·
[Install](#install-a-release) · [Build](#build-from-source) ·
[Run a program](#run-a-program) ·
[WebAssembly](#build-a-webassembly-executable) ·
[Changelog](CHANGELOG.md) · [Roadmap](docs/roadmap.md)

K is a **100% self-hosted**, memory-safe systems programming language with
checked reference lifetimes, address-stable data stacks, zero GC pauses, and
explicit control over storage. K compiles to native executables (via C11 or an
experimental pure-K Apple Silicon AArch64 Mach-O backend), WASI WebAssembly
modules, and in-process TinyCC JIT. Its command-line tool is `k`, and source
files use `.k`.

The long-term goal is to make K a first choice for operating system
components, cloud services, and AI infrastructure—from zero-OpenSSL TLS 1.3
control planes to cloud inference gateways and freestanding targets.

## At a Glance (`v0.6.0` Verified Metrics)

| Metric | K (`v0.6.0`, `-O3 --lto --cpu=native`) | Extreme Rust (`rustc 1.98.1`, `lto=fat`, `cgu=1`, `panic=abort`, `cpu=native`) | Advantage |
| :--- | ---: | ---: | :--- |
| **Paired Runtime (10 workloads / 20 sizes, Apple M6)** | **20/20 faster** (`--first k`) | Baseline (`1.000×`) | **`1.225×`** overall (`1.111×` matched, **`1.851×`** idiomatic) |
| **3-Platform Runtime (macOS / Linux / Windows)** | 16 workloads · 48 platform cells | Original / Optimal Safe Rust | **48/48** faster vs original (`1.03×–4.53×`); **41/48** faster, **0/48** slower vs optimal |
| **Peak Memory (RSS, 20 paired cases)** | Lower on **20/20** (`124.6 MB` on `sexp-owned`) | `324.8 MB` on `sexp-owned` | Up to **`2.61×` less RAM** |
| **Executable Size (median, 20 cases)** | **`55.0 KB`** (`54.6–55.4 KB`) | `398.7 KB` (`397.4–418.1 KB`) | **`7.2×–7.6×` smaller** |
| **Cold Release Build (`-O3 --lto`, median)** | **`503 ms`** (`474–538 ms`) | `1,251 ms` (`1,227–1,291 ms`) | **`2.4×–2.6×` faster** |
| **Toolchain Install Footprint** | **`8.61 MB`** | `1,818.4 MB` | **`211×` smaller** |
| **Formal Verification** | **13 TLA+ specs** (92,180 distinct states) + **84 Z3 SMT2** + **CBMC** | — | **0 errors**, **0 deadlocks**, **100% planted mutants killed** |
| **4-OS Merged Source Coverage (`S1..S8`)** | **`99.36%`** LLVM (`S1..S6`) · **`100.00%`** `S7` · **`99.96%`** `S8` | — | **`72/72` (`100%`)** spec coverage · **`0.0113%`** exemptions |

## Why K

- **100% Pure-K Self-Hosted Core (Zero C++)**: The entire compiler, CLI, LSP
  (`k lsp`), DAP (`k dap`), package/task runner (`k.kcl`, `k task`), and
  optional Cordis microkernel (`extensions/cordis/`) are written in K and
  verified by a **3-stage byte-for-byte fixed point**
  (`bootstrap/k_selfhost.{c,h}` == Stage-1 == Stage-2), backed by only 5 tiny
  pure-C11 host files (zero C++ across the repository).
- **Predictable Memory Safety Without GC Pauses**: Growable values live on
  address-stable virtual-memory data stacks and rewind deterministically at
  scope exit. Compile-time lifetime checking, ownership transfer, bounds-check
  elimination (BCE), non-null `TY_REF` sentinel returns, and `defer` /
  `errdefer` / `using` deliver C-level control with zero implicit heap escapes.
- **Faster Than Extreme Rust — Verified Head-to-Head & Across 3 OSes**: Beats
  maximum-optimization Rust (`opt-level=3`, `lto="fat"`, `codegen-units=1`,
  `panic="abort"`, `-C target-cpu=native`) on **20/20** paired benchmark sizes
  (`1.225×` overall, `1.111×` same-algorithm matched, `1.851×` idiomatic,
  order-invariant at `1.224×` under `--first rust`), while shipping **7.2×
  smaller** binaries, **2.5× faster** cold builds, and lower peak RSS on every
  case.
- **Formally Verified & 99.36% 4-OS Coverage Gate**: Concurrency primitives,
  compiler passes, bounds-check soundness, 64×64→128 wide arithmetic, UTC
  calendar bijection, constant-time AES/U256/low-S & RFC 6125 hostname rules,
  fail-closed TLS 1.3 cipher validation, dynamic `task_scope` memory safety,
  and the shared-FD `kqueue`/`epoll` OS reactor are formally checked with
  **TLA+ (TLC)**, **Z3**, and **CBMC** (with planted-mutant validation),
  alongside **ThreadSanitizer / ASan+UBSan+LSan** and a **99.36%** merged 4-OS
  LLVM line-coverage gate (**100%** `72/72` spec citations).
- **Production Zero-Dependency Systems Stdlib & OS Reactor**: Ships a
  single-thread shared OS event-loop reactor (`kqueue`/`epoll`) with lock-free
  $O(1)$ directed Wakers, sync/async TCP & UDP (`TCP_NODELAY` on by default,
  `SO_REUSEPORT`), pure-K UTC / local civil time / RFC 3339 / ASN.1 (`time`),
  cross-platform terminal TTY (`term`), hardware-inlined 128-bit &
  constant-time crypto intrinsics, SIMD Base64/Base64URL/Hex, hardened
  zero-OpenSSL pure-K `crypto` (1.003× constant-time ECDSA P-256, ARMv8 CE /
  x86-64 AES-NI + branchless algebraic $GF(2^8)$ AES-128-GCM, ChaCha20-Poly1305,
  X25519, SHA-256/HMAC/HKDF) and **hardened RFC 8446 TLS 1.3 + mTLS** (`tls`
  with full X.509v3 SAN/chain/RFC 6125 validation, fail-closed AEAD dispatch,
  and bidirectional `KeyUpdate`), plus dynamic `task_scope.spawn` with
  concurrency caps and zero-poll signal cancellation (`os::wait_cancel_async`).

## Benchmarks vs Extreme Rust

Manifest-verified paired harness (`bench/paired/run.py --extreme-rust`, 7
measured pairs per size, Apple M6, `rustc 1.98.1`, `opt-level=3`, `lto="fat"`,
`codegen-units=1`, `panic="abort"`, `-C target-cpu=native` vs `k build -O3 --lto --cpu=native`,
both `--first k` and `--first rust` orders):

| Workload | Series | Size | K median | Extreme Rust median | Rust / K (`--first k`, 95% CI) | Rust / K (`--first rust`) | Peak RSS (K vs Rust) |
| :--- | :--- | ---: | ---: | ---: | ---: | ---: | ---: |
| `sum` | matched score | 16,000,000 | 24.51 ms | 31.17 ms | **`1.272×`** `[1.265, 1.280]` | **`1.279×`** | 62.8 vs 62.8 MB |
| `calc` | matched score | 400,000 | 85.15 ms | 88.14 ms | **`1.034×`** `[1.031, 1.038]` | **`1.040×`** | 1.75 vs 1.78 MB |
| `graph-csr` | matched score | 500,000 | 51.38 ms | 56.10 ms | **`1.094×`** `[1.078, 1.109]` | **`1.089×`** | 55.2 vs 55.3 MB |
| `logscan` | matched score | 2,000,000 | 9.41 ms | 10.64 ms | **`1.129×`** `[1.117, 1.139]` | **`1.140×`** | 17.8 vs 17.8 MB |
| `blur-rows` | matched holdout | 2,048 | 12.01 ms | 12.47 ms | **`1.026×`** `[0.989, 1.053]` | **`1.056×`** | **9.75 vs 17.39 MB** |
| `lru-open` | matched holdout | 8,000,000 | 106.33 ms | 109.21 ms | **`1.034×`** `[1.022, 1.047]` | **`1.018×`** | **33.0 vs 35.2 MB** |
| `file-copy` | matched holdout | 8 MiB | 1.97 ms | 2.04 ms | **`1.014×`** `[0.891, 1.141]` | `0.991×` | 9.78 vs 9.80 MB |
| `respond-dto` | idiomatic score | 400,000 | 102.80 ms | 216.64 ms | **`2.105×`** `[2.097, 2.111]` | **`2.108×`** | **1.75 vs 2.00 MB** |
| `word-count` | idiomatic score | 4,000,000 | 116.37 ms | 198.22 ms | **`1.701×`** `[1.694, 1.708]` | **`1.637×`** | **105.8 vs 145.9 MB** |
| `sexp-owned` | idiomatic holdout | 100,000 | 310.31 ms | 418.91 ms | **`1.347×`** `[1.335, 1.361]` | **`1.387×`** | **124.6 vs 324.8 MB** |
| **Overall (20 sizes)** | **all workloads** | — | **20/20 faster** | Baseline | **`1.225×`** `[1.215, 1.236]` | **`1.224×`** `[1.214, 1.233]` | **Lower on 20/20** |

> Aggregates (`--first k` / `--first rust`): **matched score `1.111×` / `1.103×`**, **matched holdout `1.026×` / `1.033×`**, **idiomatic score `1.851×` / `1.834×`**, **idiomatic holdout `1.355×` / `1.368×`**. Full 3-platform cross-OS evidence (macOS ARM64, Linux ARM64 GCC 15.2, Windows x64 Clang 22, 7,620 raw samples): [3-platform report](https://github.com/kense-labs/klang/blob/main/verification/platforms/pure-k-e2e/README.md).

## Formal Verification & 4-OS Coverage

### Formal Verification Proof Ledger

| Verification Layer | Engine & Artifacts | Scope & Verified Result |
| :--- | :--- | :--- |
| **Concurrency & Runtime State Machines** | **TLA+ / TLC** (`specs/tla/*.tla`, 13 specs) | **158,985** states generated, **92,180** distinct states verified, **0 errors, 0 deadlocks** (`Blocking`, `ByteInterval`, `Channel`, `DenseBatch`, `DenseLru`, `DirectAwait`, `DllFaultCleanup`, `IoReactor`, `Mpmc`, `ResultStack`, `Spsc`, `SpscCached`, `WideRing`) |
| **Compiler Passes, Arithmetic & TLS** | **Z3 SMT2** (`verification/**/*.smt2`, 84 files) | **0 errors**: non-null `TY_REF` sentinel equivalence, acyclic depth-1 `SPF_CINLINE`, unreachable Ryu trailing-zero loop, fail-closed TLS 1.3 cipher validation (`v060_proofs.smt2`), 64×64→128 wide mul (`mul_wide.smt2`), 0000–9999 UTC bijection (`utc_bijection.smt2`), BCE & codegen invariants |
| **Bounded Model Checking + Mutants** | **CBMC 6.11** (`verify_v060.c`, `verify_v051.c`, `verify.c`) | **0 assertion failures** (`k_os_read_fd` bounds/overflow, 4-node cycle-inline DAG, branchless $GF(2^8)$ AES S-box vs FIPS 197, CT `u256` & low-S, RFC 6125 wildcards, carry/borrow & CT select/eq); **9/9 planted mutants killed** |
| **Sanitizers & Exhaustive Scheduling** | **TSan + ASan + UBSan + LSan** (`verify_scope_exhaustive.c`) | **1,554/1,554** exhaustive dynamic `task_scope` schedules (0 leaks, 0 UAF, exact concurrency cap); **0 data races** on shared `kqueue`/`epoll` reactor + TLS 1.3 |

Evidence: [`verification/perf-v060`](https://github.com/kense-labs/klang/blob/main/verification/perf-v060/README.md) · [`verification/hardening-v051`](https://github.com/kense-labs/klang/blob/main/verification/hardening-v051/README.md) · [`verification/stdlib-runtime-v050`](https://github.com/kense-labs/klang/blob/main/verification/stdlib-runtime-v050/README.md)

### Unified 4-OS Source Coverage Gate (Linux + macOS + Windows + WASI)

| Subsystem | Scope | Covered / Total Lines | Line Coverage | Notes |
| :--- | :--- | ---: | ---: | :--- |
| **`S1:compiler_core`** | Pure-C11 compiler host & JIT glue | 336 / 339 | **`99.12%`** | `100.00%` functions · `jit_runtime.c` `100%` |
| **`S2:tools_lsp_dap`** | Host I/O hooks & CLI/LSP/DAP bridge | 775 / 779 | **`99.49%`** | `100.00%` functions |
| **`S3:runtime`** | Stacks, tasks, threads, OS reactor, TTY | 11,191 / 11,267 | **`99.33%`** | `runtime_threads.h` `99.76%` · `runtime_impl.h` `99.58%` |
| **`S4:cordis`** | Optional pure-K microkernel extension | 3,477 / 3,508 | **`99.12%`** | `cordis_cli`, `tcp_read`, runtimes `100%` |
| **`S5:stdlib_k`** | Pure-K stdlib (`crypto`, `tls`, `net`, `time`, `term`, `json`, `os`, …) | 6,927 / 6,953 | **`99.63%`** | **23/27** files at **`100.00%`** (`tls.k` `99.22%`, `crypto.k` `99.55%`) |
| **`S6:packages`** | Native `gfx`, `audio`, `ui`, `physics` packages | 11,265 / 11,345 | **`99.29%`** | `ui.k`, `physics.k`, `gfx.k`, `audio.k` **`100.00%`** |
| **Merged LLVM (`S1..S6`)** | **4-OS Union (76 tracked files)** | **33,971 / 34,191** | **`99.36%`** | **Exemption ratio `0.0113%`** (`4/35,356`, `< 0.500%` cap) |
| **`S7:vscode_js`** | VS Code extension (`node --test`) | — | **`100.00%`** | 47/47 tests |
| **`S8:scripts`** | Release, coverage, doc & install scripts | 2,411 / 2,412 | **`99.96%`** | 7/8 scripts at **`100.00%`** (incl. `install.sh`) |
| **Spec Citation Audit** | `docs/k_spec.md` normative sections | **72 / 72** | **`100.00%`** | **0** broken citations |

## Core architecture

[![K core architecture. The compiler has three execution paths for native builds, WASI command modules, and in-process TinyCC. Cordis selects optional services from a project lock.](docs/diagrams/core-architecture.png)](docs/diagrams/svg/core-architecture.svg)

The compiler—itself **100% self-hosted in K** (`src/k/`) and bootstrapped via a pure C11 seed (`bootstrap/k_selfhost.{c,h}`) with a 3-stage byte-for-byte fixed point—owns K's syntax, types, lifetimes, and checked program representation.
Native C builds (`--backend=c`, default), WASI command builds, and TinyCC execution share the checker and
use C generated for the selected target; on Apple Silicon macOS, an experimental pure-K AArch64 Mach-O backend (`k build --backend=native`, Phase 1) also compiles directly to signed native machine code with zero external C compiler, linker, or `codesign`. The K runtime supplies data-stack storage,
task frames, and the C ABI. Native builds also support worker threads and typed queues.
The entire repository—including both the default pure-core `k` build (`K_ENABLE_CORDIS=OFF`, zero Cordis code or symbols) and the optional pure-K Cordis extension—has **zero C++ dependencies**.

[Cordis](docs/design/cordis_microkernel.md) is an optional **100% pure-K** microkernel extension
living in `extensions/cordis/`, strictly decoupled from the K core via a dynamic
C-ABI extension hook (`src/k/lsp_io.k`, enabled only with `-DK_ENABLE_CORDIS=ON`). Each host selects services
through versioned C-ABI interfaces, and a checked lock ties a selected graph to provider
versions and tracked inputs. Cordis can be built completely standalone
(`cmake -S extensions/cordis`, producing the pure-K `k-cordis` CLI and native hosts) or
integrated into `k` (`-DK_ENABLE_CORDIS=ON`). CPython and QuickJS/TypeScript
adapters, the TypeScript and future Node.js compatibility profiles, and the ONNX
inference gateway are optional Cordis components with their own build targets and
verified graphs—never dependencies of the K compiler or target runtime.
[Architecture notes](docs/architecture.md) ·
[Cordis design](docs/design/cordis_microkernel.md) ·
[Cordis CLI framework](docs/cordis_cli.md)

## Dependencies and context map

[![K dependency map. The CLI and editor share the loader and checker. A WASI host runs WebAssembly build artifacts. Optional hosts compose Cordis services.](docs/diagrams/context-map.png)](docs/diagrams/svg/context-map.svg)

Solid arrows show calls or compiler artifacts. Dashed indigo arrows show Cordis
selection and service interfaces. Dotted gray arrows show runtime support shared
with the generated program. The editor overlays unsaved documents and resolves
packages offline. The optional source driver feeds generated K through the normal
compiler entry point. The standalone TypeScript runner uses its own Cordis graph.
A WASI host runs WebAssembly command modules and grants access to resources
such as preopened directories.
[Subsystem boundaries](docs/architecture.md#domain-boundaries-in-the-code)

## Module architecture

Select any diagram to open its editable SVG source.

### Compiler front end

[![Compiler front end. Program loading, lexing, parsing, and name resolution produce a source-located AST.](docs/diagrams/compiler-front-end.png)](docs/diagrams/svg/compiler-front-end.svg)

`src/k/compiler/program.k` loads imports and determines global initialization order. The lexer
and parser (`src/k/compiler/lexer.k`, `parser.k`) retain source spans. `src/k/compiler/resolve.k`
resolves type names within the program's namespaces. The CLI and language server share the same
pure-K front end.
[Front-end implementation](docs/implementation.md#2-front-end)

### Semantic analysis

[![Semantic analysis. Types and generics, storage and ownership, and checked language forms produce specialized bodies and diagnostics.](docs/diagrams/semantic-analysis.png)](docs/diagrams/svg/semantic-analysis.svg)

The checker specializes generic functions, validates reference roots and
ownership transfers, and checks closure captures, typed decorators, and values
that survive suspension. Checked function bodies carry the facts that subsequent
passes use. [Type checker](docs/implementation.md#3-the-typechecker) ·
[Async functions and decorators](docs/design/async_and_decorators.md)

### Optimization and C backend

[![The backend. Optimize checked bodies, prove bounds, emit C, and select native C, WASI SDK, or TinyCC.](docs/diagrams/c-backend.png)](docs/diagrams/svg/c-backend.svg)

Optimization operates on checked specializations. Bounds-check elimination uses
control-flow and aliasing facts. The emitter produces C layouts, calls, and
task state machines, retaining runtime checks where the proof is insufficient.
[Compiler pipeline](docs/implementation.md#1-pipeline) ·
[Bounds-check elimination](docs/implementation.md#5-bounds-check-elimination)

### WebAssembly target

[![WebAssembly target. K checks the program with a 32-bit layout, generates C with checked stack growth, and calls WASI SDK Clang and its linker. The resulting .wasm exports _start and runs in a WASI Preview 1 host.](docs/diagrams/webassembly-target.png)](docs/diagrams/svg/webassembly-target.svg)

`k build --target wasm32-wasip1` builds a `.wasm` command module with the K
runtime linked in. Its fixed data-stack regions remain address-stable in linear
memory. The compiler and runtime check available space before stack writes.
The target supports cooperative `async` tasks, standard streams, arguments,
clocks, and file access through preopened directories. Plain C sources declared
by package `.build` files compile with the same WASI toolchain and link into the
module; package caches are separated by target and toolchain. Worker threads,
dynamic `extern` libraries, CMake and builtin native packages, browser integration,
and component-model hosts remain roadmap work.
[WebAssembly design](docs/design/wasm.md#wasi-command-target) ·
[WASI integration tests](docs/testing.md#wasi-command-target)

### Target runtime

[![Target runtime. Data stacks hold growable values, task frames manage suspension and cleanup, and native workers communicate through typed queues.](docs/diagrams/target-runtime.png)](docs/diagrams/svg/target-runtime.svg)

Growable local values use address-stable data stacks that can rewind at scope exit.
Task frames preserve the state needed by `await` and run cleanup on cancellation.
Native builds support isolated workers exchanging messages through typed queues.
[Runtime implementation](docs/implementation.md#7-the-runtime) ·
[Lexical task scopes](docs/design/async_and_decorators.md#lexical-task-scopes)

### C interoperability

[![C interoperability. K extern and export declarations define C signatures, resource ownership, and library binding.](docs/diagrams/c-interop.png)](docs/diagrams/svg/c-interop.svg)

`extern` and `export fn` connect K to the native C ABI. Borrowed and owned handles
make resource transfer explicit. Native libraries can take part in the link or be
loaded through a dynamic `extern` declaration.
[Owning C handles](docs/reference.md#owning-c-handles) ·
[Dynamic externs](docs/design/dynamic_externs.md)

### CLI, builds, and packages

[![Toolchain. The CLI dispatches commands, resolves package inputs, and selects native or WASI builds.](docs/diagrams/toolchain.png)](docs/diagrams/svg/toolchain.svg)

`k` scaffolds (`init`/`new`), checks, runs, tests (`test`), builds, debugs
(`dap`), documents (`doc`), formats (`format`), diagnoses (`doctor`), and
self-updates (`update`) K programs, provides shell completions (`completion`)
and man pages (`help --man`), and manages packages and caches (`fetch`,
`cache stats|prune|clean`).
Package resolution supplies local or cached Git roots and native
build metadata. `--target` selects native or WASI builds. Managed artifacts
are keyed by build inputs, target and toolchain, and can be pruned or cleaned.
When built with `-DK_ENABLE_CORDIS=ON`, `k` also adds the `k cordis` subcommand
and locked provider flags; standalone Cordis builds provide `k-cordis`.
[Command line](docs/command_line.md) · [Packages](docs/packages.md) ·
[Debugging (DAP)](docs/design/debugging.md)

### Language server

[![Language server. Document overlays enter offline compiler analysis, which feeds indexes, navigation, completion, and Cordis diagnostics.](docs/diagrams/language-server.png)](docs/diagrams/svg/language-server.svg)

`k lsp` serves JSON-RPC over stdio. Its workspace overlays open buffers on disk,
reuses the compiler's analysis, and publishes diagnostics for the relevant revision.
When built with `-DK_ENABLE_CORDIS=ON`, an explicitly selected Cordis provider can
supplement diagnostics.
[Editor integration](docs/editors.md) · [Language server design](docs/design/language_server.md)

### Cordis microkernel (optional extension)

[![Cordis lifecycle. Resolve the selected graph, verify its lock, activate a compatible provider, and retain its generation for the request.](docs/diagrams/cordis.png)](docs/diagrams/svg/cordis.svg)

Located in `extensions/cordis/`, the optional Cordis extension resolves one
selected provider per service and checks dependency versions and capabilities.
Hosts verify digests, check the service ABI, and start a candidate before
activation. A request pins its generation through completion. A failed
replacement preserves the active generation.
[Graph resolution](docs/design/cordis_microkernel.md#resolving-a-provider-graph) ·
[Service lifecycle](docs/design/cordis_microkernel.md#shared-native-service-lifecycle)

### Guest languages

[![Guest languages. An optional source transform lowers fenced blocks to K, while a separate runner executes TypeScript ESM through locked frontend and QuickJS services.](docs/diagrams/guest-languages.png)](docs/diagrams/svg/guest-languages.svg)

The optional `k-cordis-source` driver transforms fenced `using` blocks into ordinary
K and typed calls to CPython or QuickJS. The separate `k-cordis-ts` runner selects
the TypeScript frontend and QuickJS through Cordis and executes local ESM with
top-level `await`. These adapters and runners are separate build options, not core
compiler dependencies. Node.js API and npm project compatibility remain roadmap
work for an optional Cordis profile.
[Embedded languages](docs/design/embedded_languages.md) ·
[TypeScript project runner](docs/design/functions_and_typescript_runtime.md#optional-project-runner)

### Hosted providers

[![Hosted providers. The application host activates bounded TCP and queue-policy services or an ONNX Runtime CPU inference provider.](docs/diagrams/hosted-providers.png)](docs/diagrams/svg/hosted-providers.svg)

The optional host activates TCP and queue-policy providers from a verified graph.
The optional Linux cloud profile adds an inference gateway with a replaceable
ONNX Runtime CPU provider, bounded admission, and supervised memory-limit recovery.
The gateway, provider and ONNX Runtime are Cordis deployment components, not K
core dependencies.
[Bounded TCP streams](docs/design/cordis_microkernel.md#bounded-tcp-streams) ·
[Inference gateway](docs/design/cordis_microkernel.md#loopback-inference-gateway)

### Libraries and native packages

[![Libraries and packages. K modules expose the standard library and optional graphics, audio, UI, and physics APIs backed by native libraries.](docs/diagrams/libraries.png)](docs/diagrams/svg/libraries.svg)

`stdlib/` contains core utilities, collections, I/O and native interface helpers.
`packages/` supplies optional graphics, audio, UI, and physics APIs with native
build inputs described by `.build` files.
[Standard library](docs/stdlib.md) · [Native package dependencies](docs/packages.md)

## Project status

The latest stable release is **[`v0.6.0`](https://github.com/kense-labs/klang/releases/tag/v0.6.0)**
([changelog](CHANGELOG.md)), shipping `SHA256SUMS`-verified prebuilt toolchains
for macOS (`arm64` / `x64`), Linux (`x64` / `arm64`), and Windows (`x64`).

`v0.6.0` delivers first-principles compiler optimizations that beat maximum-optimization Rust (`rustc 1.98.1`, `opt-level=3`, `lto="fat"`, `codegen-units=1`, `panic="abort"`, `-C target-cpu=native`) across **20/20** paired benchmark sizes (**`1.225×`** overall, **`1.111×`** matched score, **`1.851×`** idiomatic score, **`55 KB`** binaries, **`2.5×`** faster cold builds, lower peak RSS on **20/20**): non-null `TY_REF` sentinel `return ... from` checks (`cg_body.k`), bounded acyclic single-caller cycle `SPF_CINLINE` promotion (`opt.k`), and dead `len` local-cache suppression on single-element construction regions (`cg_frames.k`). It also closes a fail-closed TLS 1.3 cipher-suite validation gap in `stdlib/tls.k`, deletes formally proven dead code in `stdlib/json.k`, `src/runtime/runtime_os.h`, and `scripts/install.sh`, adds Z3 + CBMC proofs with 100% mutant kills (`verification/perf-v060/`), re-verifies all **13 TLA+ specs** (92,180 distinct states, 0 errors), and raises the 4-OS merged LLVM coverage gate from `99.07%` to **`99.36%`** (`S5:stdlib_k` **`99.63%`**, `S8:scripts` **`99.96%`**, `72/72` spec citations, `0.0113%` exemptions) — all preserving a **3-stage byte-for-byte self-hosting fixed point** and **zero C++** across the repository.

K supports generics, tagged enums and pattern matching (including `.Variant`
shorthand), struct update syntax (`..base`), destructuring bindings, optional
chaining (`?.`) and null coalescing (`??`), named call arguments, concrete
closures and specialized higher-order functions, checked dynamic callables,
typed decorators, `defer` / `errdefer` / `using` deterministic cleanup,
mainless top-level scripts with `async fn main()` / top-level `await` /
`async { ... }` blocks, structured task scopes, cancellable async file/TCP I/O
and typed channels, C callback gates and cross-thread async bridges, DLPack
v0.8/v1.0 tensor C ABI interop, and source-level DAP debugging (`k dap`).
Hosted TCP and CPU inference workloads are reference deployments. WASI command
programs run in Wasmtime.

Default builds (`K_ENABLE_CORDIS=OFF`) are strictly pure K core (zero Cordis
references or symbols) and are continuously verified across Linux, macOS,
Windows, ASan+UBSan, and WASI (`wasm32-wasip1`) with a **Unified 4-OS ≥ 99%
Source Coverage Gate** (**99.36%** merged LLVM line coverage across
`S1..S6` — every subsystem `>= 99.1%`, `S5:stdlib_k` **99.63%** — plus
**100.00%** VS Code JS `S7`, **99.96%** tooling scripts `S8`, **100.00%**
`72/72` spec citations, and **0.0113%** exemption ratio, `< 0.500%` cap). The
roadmap tracks freestanding boot, wider Node.js compatibility, and production
operating system, cloud, and AI targets.
[Development roadmap](docs/roadmap.md#milestones) ·
[Testing & 99% coverage gate](docs/testing.md#source-based-coverage-and-99-gate)

## Build from source

Use CMake 3.27 or newer, a C11 compiler, Git, and Python 3 for the tests (zero C++
compiler required, including for the optional pure-K Cordis extension).
Run the build from the repository root.

```sh
cmake -S . -B build -DCMAKE_BUILD_TYPE=Release
cmake --build build --config Release --parallel
```

Add `-DK_BUILTIN_LIBS=all` at configure time to include the graphics,
audio, UI, and physics packages. Default builds are pure K core
(`K_ENABLE_CORDIS=OFF`); build the optional Cordis extension standalone with
`cmake -S extensions/cordis -B build-cordis`, or attach it to `k` with
`-DK_ENABLE_CORDIS=ON`. On macOS, install Xcode or the Xcode Command
Line Tools. With the Visual Studio generator, the compiler is
`build/Release/k.exe`. [Toolchain configuration](docs/command_line.md) ·
[Native package dependencies](docs/packages.md)

## Install a release

### Quick install (one-liner)

Without `--version`, the installers dynamically resolve and install the
**latest** published GitHub Release (currently `v0.6.0`), verify `SHA256SUMS`,
preserve the compiler's runtime layout under `~/.klang/current`
(`$HOME\.klang\current` on Windows), and add `k` to `PATH`.

**macOS / Linux:**

```sh
curl -fsSL https://raw.githubusercontent.com/kense-labs/klang/main/scripts/install.sh | sh
```

**Windows (PowerShell):**

```powershell
irm https://raw.githubusercontent.com/kense-labs/klang/main/scripts/install.ps1 | iex
```

Pass `--version <tag>`, `--profile <default|core|cloud>`, `--dir <path>`, or
`--no-modify-path` (`-Version`, `-InstallDir`, `-NoModifyPath` on PowerShell) to
customize the install:

```sh
# Install a specific release with the reproducible macOS arm64 core or Linux cloud profile
curl -fsSL https://raw.githubusercontent.com/kense-labs/klang/main/scripts/install.sh | \
  sh -s -- --version v0.6.0 --profile core

# Once installed, check environment health or self-update directly with k:
k doctor
k update --check
k update
```

### Install with mise

Use [mise](https://mise.jdx.dev)'s native `github:` backend so the full release
archive (`k` together with its sibling `stdlib/`, `tcclib/`, `pkg/`, and
`native-runtime/` directories) is extracted intact and always tracks the latest
GitHub Release:

```sh
mise use -g github:kense-labs/klang
```

Or define a short `k` alias in `mise.toml` (and optionally pin a `core` / `cloud`
asset pattern):

```toml
[tool_alias]
k = "github:kense-labs/klang"

[tools]
k = "latest"
# Example for macOS arm64 core profile:
# "github:kense-labs/klang" = { version = "latest", asset_pattern = "klang-v{{version}}-macos-arm64-core.tar.gz" }
```

> Avoid the legacy `ubi:` backend without `exe = "k"` and `extract_all = true`,
> as `k` requires its sibling runtime directories beside the binary.

### Manual archive install

When a prebuilt archive is available for your platform, check its SHA-256
checksum against the release's `SHA256SUMS`, extract it, and put the directory
containing `k` on `PATH`. Keep the runtime files beside the executable. On
Linux, in-process execution needs the development headers for the system C
library. On macOS it needs the SDK from Xcode or the Command Line Tools.
[GitHub releases](https://github.com/kense-labs/klang/releases)

Choose the Linux `cloud` archive for the prebuilt Cordis inference gateway
and ONNX Runtime CPU provider. Supply a model and resolve the provider
lock with `k-cordis` (or `k cordis`) from the archive.
[Gateway setup](docs/design/cordis_microkernel.md#loopback-inference-gateway)

## Run a program

Save this program as `hello.k` (small scripts can also run top-level statements directly without `fn main()`):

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

Both runs print `[1, 4, 9, 16]`. `k run` executes generated C in-process
through TinyCC. `k build` uses a C toolchain to produce a native executable
and supports programs with worker threads. Use `k` in place of `build/k`
after adding it to `PATH`. [More programs](samples/README.md)

To scaffold, test, document, and format a project with `k` on `PATH`:

```sh
k new myapp && cd myapp
k run
k test
k doc --format markdown
k format --check .
```

[K project manifests](docs/design/kcl-dependencies.md) record dependency sources and declarative tasks in `k.kcl`. Run `k add kense-labs/k-io-buffer`, then `k lock`, or run project recipes with `k task <name>` (`k task --list`). Commit `k.kcl` and `k.lock`. Use `k vendor` to prepare an offline build, then `k build --locked --offline`. [Verification evidence](https://github.com/kense-labs/klang/blob/main/verification/kcl/README.md)

### Build a WebAssembly executable

With WASI SDK and Wasmtime installed, set `WASI_SDK_PATH` to the SDK directory
and build the same `hello.k` as a WASI Preview 1 command.

```sh
export WASI_SDK_PATH=/path/to/wasi-sdk
build/k build --target wasm32-wasip1 hello.k -o build/hello.wasm
wasmtime run build/hello.wasm  # [1, 4, 9, 16]
```

[WASM build options](docs/command_line.md#webassembly-executables)

## Develop K

- Learn the language with the [tutorial](docs/tutorial.md), [language reference](docs/reference.md), and [standard library](docs/stdlib.md).
- Work on the compiler with the [specification](docs/k_spec.md), [implementation notes](docs/implementation.md), and [testing guide](docs/testing.md).
- Connect an editor with the [VS Code extension](vscode/README.md) or the [language server guide](docs/editors.md).
- Follow the [architecture](docs/architecture.md), [roadmap](docs/roadmap.md), and [design notes](docs/index.md#design-notes).

Run the baseline compiler regression suite with Clang available, or verify script and unified 8-subsystem source coverage (`>= 99%` gate):

```sh
python3 test/run_tests.py --profile baseline --cc native --require-clang
python3 test/scripts_test.py --enforce-min 99.0
```

See [testing guide — Source-based coverage](docs/testing.md#source-based-coverage-and-99-gate) and [CHANGELOG.md](CHANGELOG.md) for full release notes and coverage instructions.

## License

K's original contributions are available under the [MIT License](LICENSE).
Inherited code is subject to the Apache License 2.0. Components with their
own license notices are distributed under those notices.
[Apache License 2.0](LICENSE-APACHE) · [Source and attribution notices](NOTICE)
