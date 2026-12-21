<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/logo/kense-mark-dark.svg">
  <img src="docs/logo/kense-mark-light.svg" alt="Kense mark for the K programming language" width="96" height="96">
</picture>

# The K programming language

[<picture><source media="(prefers-color-scheme: dark)" srcset="docs/logo/badge-k-language-dark.svg"><img src="docs/logo/badge-k-language-light.svg" alt="K Language (.k)" height="28"></picture>](docs/reference.md)

[![CI](https://github.com/kense-labs/klang/actions/workflows/ci.yml/badge.svg)](https://github.com/kense-labs/klang/actions/workflows/ci.yml)
[![Coverage (100% Gate)](https://github.com/kense-labs/klang/actions/workflows/coverage.yml/badge.svg)](https://github.com/kense-labs/klang/actions/workflows/coverage.yml)
[![Pages](https://github.com/kense-labs/klang/actions/workflows/pages.yml/badge.svg)](https://github.com/kense-labs/klang/actions/workflows/pages.yml)
[![Release](https://img.shields.io/github/v/release/kense-labs/klang?label=release)](https://github.com/kense-labs/klang/releases/latest)

English · [简体中文](README.zh-CN.md)

[Quick Start](#quick-start) · [Why K](#why-k) ·
[Benchmarks vs Rust](#benchmarks-vs-extreme-rust) ·
[Formal Verification & Coverage](#formal-verification--4-os-coverage) ·
[Architecture](#core-architecture) · [Install](#install-a-release) ·
[KStudio IDE](#ide-kstudio) · [Build](#build-from-source) · [WebAssembly](#build-a-webassembly-executable) ·
[Changelog](CHANGELOG.md) · [Roadmap](docs/roadmap.md)

K is a **100% self-hosted**, memory-safe systems programming language with
checked reference lifetimes, address-stable data stacks, zero GC pauses, and
explicit control over storage. K compiles to native executables (via C11 or an
experimental pure-K Apple Silicon AArch64 Mach-O backend), WASI WebAssembly
modules, and in-process TinyCC JIT. Its command-line tool is `k`, and source
files use `.k`.

K targets systems tools, hosted services, and native applications with explicit resource management and portable builds.

## Core architecture

[![K core architecture. The compiler has three execution paths for native builds, WASI command modules, and in-process TinyCC. Cordis selects optional services from a project lock.](docs/diagrams/svg/core-architecture.svg)](docs/diagrams/svg/core-architecture.svg)

The compiler—**100% self-hosted in K** (`src/k/`) and bootstrapped via a pure-C11 seed (`bootstrap/k_selfhost.{c,h}`) with a 3-stage byte-for-byte fixed point—owns K's syntax, types, lifetimes, and checked program representation. Native C builds (`--backend=c`, default), WASI command builds, and TinyCC JIT share the checker and generated C; on Apple Silicon macOS, an experimental pure-K AArch64 Mach-O backend (`k build --backend=native`, Phase 1) also compiles directly to signed native machine code with zero external C compiler, linker, or `codesign`. The K runtime (`src/runtime/`) supplies data-stack storage, task frames, the shared `kqueue`/`epoll` OS reactor, worker threads, and C ABI hooks.

[Cordis](docs/design/cordis_microkernel.md) is an optional **100% pure-K** microkernel extension
living in `extensions/cordis/`, strictly decoupled from the K core via a dynamic
C-ABI extension hook (`src/k/lsp_io.k`, enabled only with `-DK_ENABLE_CORDIS=ON`). Each host selects services
through versioned C-ABI interfaces, and a checked lock ties a selected graph to provider
versions and tracked inputs. Cordis can be built completely standalone
(`cmake -S extensions/cordis`, producing the pure-K `k-cordis` CLI and native hosts) or
integrated into `k` (`-DK_ENABLE_CORDIS=ON`). Optional hosts support native diagnostics,
bounded TCP streams, and queue policies.
[Architecture notes](docs/architecture.md) ·
[Cordis design](docs/design/cordis_microkernel.md) ·
[Cordis CLI framework](docs/cordis_cli.md) ·
[Module performance report (Chinese)](bench/MODULE_PERF.md)

[Architecture notes](docs/architecture.md) · [All 18 SVG diagrams](docs/diagrams.md) · [Cordis design](docs/design/cordis_microkernel.md) · [CHANGELOG](CHANGELOG.md)

[![K dependency map. The CLI and editor share the loader and checker. A WASI host runs WebAssembly build artifacts. Optional hosts compose Cordis services.](docs/diagrams/svg/context-map.svg)](docs/diagrams/svg/context-map.svg)

Solid arrows show calls or compiler artifacts. Dashed indigo arrows show Cordis
selection and service interfaces. Dotted gray arrows show runtime support shared
with the generated program. The editor overlays unsaved documents and resolves
packages offline. The optional source driver feeds generated K through the normal
compiler entry point.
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

### Hosted providers

[![Hosted providers. The application host activates bounded TCP streams and queue policies from a verified lock.](docs/diagrams/svg/hosted-providers.svg)](docs/diagrams/svg/hosted-providers.svg)

The application host activates TCP stream and queue-policy providers from a
verified graph. Queue capacity supplies backpressure. During replacement, active
readers and their tasks retain the generation they started with until they drain
and release it.
[Bounded TCP streams](docs/design/cordis_microkernel.md#bounded-tcp-streams)

### Libraries and native packages

[![Libraries and packages. K modules expose the standard library and optional graphics, audio, UI, and physics APIs backed by native libraries.](docs/diagrams/libraries.png)](docs/diagrams/svg/libraries.svg)

`stdlib/` contains core utilities, collections, I/O and native interface helpers.
`packages/` supplies optional graphics, audio, UI, and physics APIs with native
build inputs described by `.build` files.
[Standard library](docs/stdlib.md) · [Native package dependencies](docs/packages.md)

## Project status

The latest stable release is **[`v0.4.1`](https://github.com/kense-labs/klang/releases/tag/v0.4.1)**
([changelog](CHANGELOG.md)), shipping `SHA256SUMS`-verified prebuilt toolchains
for macOS (`arm64` / `x64`), Linux (`x64` / `arm64`), and Windows (`x64`).

As of `v0.4.0`, the entire K compiler, CLI toolchain, LSP (`k lsp`), DAP (`k dap`), and optional
Cordis microkernel (`extensions/cordis/`) are **100% self-hosted in K with zero C++ across the entire repository**,
verified by a 3-stage byte-for-byte fixed point (`bootstrap/k_selfhost.{c,h}` == Stage-1 == Stage-2),
with a 54.5% smaller pure-C11 host shim (`src/k_host.c`: `1,044` lines), pure-K Systems FFI
(`extern ptr fn`, `export raw`, `c_fn_ptr`), and a Phase 1 pure-K native AArch64 Mach-O backend
(`k build --backend=native` on Apple Silicon macOS — zero C/clang/ld/codesign, **2.1× faster** warm builds).

K supports generics, tagged enums and pattern matching (including `.Variant`
shorthand), struct update syntax (`..base`), destructuring bindings, optional
chaining (`?.`) and null coalescing (`??`), named call arguments, concrete
closures and specialized higher-order functions, checked dynamic callables,
typed decorators, `defer` / `errdefer` / `using` deterministic cleanup,
mainless top-level scripts with `async fn main()` / top-level `await` /
`async { ... }` blocks, structured task scopes, cancellable async file/TCP I/O
and typed channels, C callback gates and cross-thread async bridges, DLPack
v0.8/v1.0 tensor C ABI interop, and source-level DAP debugging (`k dap`).
Bounded TCP is the reference workload for the Cordis application host. WASI command
programs run in Wasmtime.

Default builds (`K_ENABLE_CORDIS=OFF`) contain the K core. CI exercises Linux, macOS, Windows and WASI and defines a source line coverage gate for each subsystem.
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

Without `--version`, the installers resolve the **latest** GitHub Release (`v0.8.5`), verify `SHA256SUMS`, install the complete runtime layout into `~/.klang/current` (`$HOME\.klang\current` on Windows), and add `k` to `PATH`.

**macOS / Linux:**

```sh
curl -fsSL https://raw.githubusercontent.com/kense-labs/klang/main/scripts/install.sh | sh
```

**Windows (PowerShell):**

```powershell
irm https://raw.githubusercontent.com/kense-labs/klang/main/scripts/install.ps1 | iex
```

Pass `--version <tag>`, `--profile <default|core>`, `--dir <path>`, or
`--no-modify-path` (`-Version`, `-InstallDir`, `-NoModifyPath` on PowerShell) to
customize the install:

```sh
# Install a specific release with the reproducible macOS arm64 core profile
curl -fsSL https://raw.githubusercontent.com/kense-labs/klang/main/scripts/install.sh | \
  sh -s -- --version v0.8.5 --profile core

# Once installed, verify environment health or self-update directly with k:
k doctor
k update --check
k update
```

### Install with mise

Use [mise](https://mise.jdx.dev)'s native `github:` backend so `k` and its sibling `stdlib/`, `tcclib/`, `pkg/`, and `native-runtime/` directories are extracted intact:

```sh
mise use -g github:kense-labs/klang
```

Or define a short `k` alias in `mise.toml` (and optionally pin a `core`
asset pattern):

```toml
[tool_alias]
k = "github:kense-labs/klang"

[tools]
k = "latest"
# Example for macOS arm64 core profile:
# "github:kense-labs/klang" = { version = "latest", asset_pattern = "klang-v{{version}}-macos-arm64-core.tar.gz" }
```

> Avoid the legacy `ubi:` backend without `exe = "k"` and `extract_all = true`, as `k` requires its sibling runtime directories beside the binary.

### Manual archive install

Verify the archive against the release's `SHA256SUMS`, extract it, and put the directory containing `k` on `PATH` with its sibling runtime files intact. On Linux, in-process execution needs system C library development headers; on macOS, it needs Xcode or Command Line Tools. [GitHub releases](https://github.com/kense-labs/klang/releases)

## Run a program

For an out-of-the-box desktop IDE experience with K (`.k`) and KCL (`.kcl`), download **[KStudio](https://github.com/kense-labs/kstudio)** — a native GPU-accelerated IDE built with Rust & GPUI (zero telemetry, MIT-licensed):

- **Download (macOS Apple Silicon)**: Grab the latest Developer ID–signed and Apple-notarized offline installer (`KStudio-Installer-<version>-darwin-arm64.dmg`) from **[KStudio GitHub Releases](https://github.com/kense-labs/kstudio/releases/latest)**; once installed, KStudio checks for updates automatically with SHA-256 and code-signature verification.
- **First-class K & KCL tooling**: Built-in `.k` and `.kcl` syntax highlighting, snippets, `k.kcl` diagnostics/completions/formatting/outline, and automatic `k lsp` + `k dap` integration once `k` is on `PATH` (or set via `klang.compilerPath`), plus **K: Check Program**, **K: Run with JIT**, and **K: Build Executable**.
- **Familiar workflow**: Ships with IntelliJ IDEA keybindings, an integrated GPU terminal (`libghostty-vt`), VS Code extension compatibility via Open VSX, and 13 offline display languages.
- **Other editors**: You can also use the [VS Code extension](vscode/README.md) or connect any LSP/DAP editor to `k lsp` / `k dap` ([editor guide](docs/editors.md)).

## Build from source

Requires CMake 3.27+, a C11 compiler, Git, and Python 3 for tests (zero C++ compiler required, including for the optional pure-K Cordis extension). Run from the repository root:

```sh
cmake -S . -B build -DCMAKE_BUILD_TYPE=Release
cmake --build build --config Release --parallel
```

Add `-DK_BUILTIN_LIBS=all` to include the graphics, audio, UI, and physics packages. Default builds are pure K core (`K_ENABLE_CORDIS=OFF`); build Cordis standalone with `cmake -S extensions/cordis -B build-cordis` or attach it with `-DK_ENABLE_CORDIS=ON`. On Visual Studio generators, the binary is `build/Release/k.exe`. [Toolchain configuration](docs/command_line.md) · [Native package dependencies](docs/packages.md)

### Build a WebAssembly executable

With WASI SDK and Wasmtime installed, set `WASI_SDK_PATH` and compile `hello.k` as a WASI Preview 1 command module:

```sh
export WASI_SDK_PATH=/path/to/wasi-sdk
k build --target wasm32-wasip1 hello.k -o hello.wasm
wasmtime run hello.wasm  # [1, 4, 9, 16]
```

For `k.kcl` projects, run `k add kense-labs/k-io-buffer && k lock`, execute declarative recipes with `k task <name>`, or vendor offline builds with `k vendor && k build --locked --offline`. [WASM build options](docs/command_line.md#webassembly-executables) · [KCL verification evidence](https://github.com/kense-labs/klang/blob/main/verification/kcl/README.md)

## Develop K

- Learn the language: [tutorial](docs/tutorial.md) · [production cookbook](docs/cookbook.md) · [effective K](docs/effective_k.md) · [language reference](docs/reference.md) · [standard library (143 modules)](docs/stdlib.md) · [samples (35)](samples/README.md)
- Work on the compiler: [specification](docs/k_spec.md) · [implementation notes](docs/implementation.md) · [testing & 100% coverage gate](docs/testing.md#source-based-coverage-and-99-gate)
- Editor tooling: [KStudio IDE](https://github.com/kense-labs/kstudio) · [VS Code extension](vscode/README.md) · [language server guide](docs/editors.md)
- Direction & design: [architecture](docs/architecture.md) · [roadmap](docs/roadmap.md) · [design notes](docs/index.md#design-notes) · [CHANGELOG](CHANGELOG.md)

Run the baseline compiler regression suite (with Clang available) and script coverage gate:

```sh
python3 test/run_tests.py --profile baseline --cc native --require-clang
python3 test/scripts_test.py --enforce-min 100.0
```

## License

K's original contributions are available under the [MIT License](LICENSE).
Inherited code is subject to the Apache License 2.0. Components with their
own license notices are distributed under those notices.
[Apache License 2.0](LICENSE-APACHE) · [Source and attribution notices](NOTICE)
