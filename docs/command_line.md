# The k command line

<details>
<summary>Table of contents</summary>

- [1. Commands](#1-commands)
- [2. Running a program](#2-running-a-program)
- [3. Building an executable](#3-building-an-executable)
- [4. Checking a program](#4-checking-a-program)
- [5. Options for run, build and check](#5-options-for-run-build-and-check)
- [6. What k prints](#6-what-k-prints)
- [7. Packages](#7-packages)
- [8. Writing the C yourself](#8-writing-the-c-yourself)
- [9. Formatting, testing and documentation](#9-formatting)
- [10. The language server](#10-the-language-server)
- [11. doctor, update, toolchain, version, help and completion](#11-toolchain-version-help-and-completion)
- [12. Environment and files](#12-environment-and-files)
- [13. Exit status](#13-exit-status)
- [14. Options for working on the compiler](#14-options-for-working-on-the-compiler)

</details>

One executable, `k`, is the compiler, the in-process runner, the build
tool, the test runner, the package fetcher, the documentation generator,
the formatter, the self-updater and the language server. This page
describes all of it. `k help` prints a summary, and `k help
<command>` the options of one command. How a program uses libraries, and how
to make one, is in [packages.md](packages.md).

## 1. Commands

```text
k <command> file.k [options] [-- program args...]
k file.k [options] [-- program args...]
```

| Command | What it does |
|---|---|
| `k add / remove / lock / install / tree / audit / vendor / verify / publish` | Manage `k.kcl` project manifests, lockfiles, vendored dependencies, and registries (`k help lock`, [packages.md](packages.md)). |
| `k task [name]` | List or run declarative justfile-style project tasks defined in `k.kcl`. |
| `k init [dir]` | Initialize a K project (`main.k` or `--lib`, `--ai` Vibe-Native template, starter test, `.gitignore`) in `dir` or the current directory ([§9](#project-scaffolding-init-new)). |
| `k new <dir>` | Create a new K project in `<dir>` (`--lib` for a library, `--ai` for Vibe-Native scaffolding, `--name` for the module name) ([§9](#project-scaffolding-init-new)). |
| `k run file.k` | Compile the program and run it in this process ([§2](#2-running-a-program)). `k file.k` is the same. |
| `k build file.k` | Build an executable, or with `--shared` a shared library, using a C compiler on this machine ([§3](#3-building-an-executable)). |
| `k build --target wasm32-wasip1 file.k` | Build a [WebAssembly command module](#webassembly-executables) using WASI SDK Clang. |
| `k check file.k` | Parse and typecheck the program (emitting machine-applicable `"fixes"` under `--diagnostics json`), and write and run nothing ([§4](#4-checking-a-program)). |
| `k fix [file.k\|dir]` | Automatically apply machine-applicable compiler quick fixes across cascading passes (`--dry-run`, `--json`, `--max-passes`) ([§9](#auto-fix-diagnostics-k-fix)). |
| `k mcp [--workspace dir]` | Serve AI coding agents over stdio JSON-RPC 2.0 Model Context Protocol (9 tools + warm in-memory LSP workspace) ([§10](#mcp-server-k-mcp)). |
| `k api [file.k\|dir]` | Emit deterministic, token-efficient `.ki` contract interface summaries (`--write`, `--check` drift gate, `--only`, `--include-docs`, `--json`) ([§9](#contract-interface-summary-k-api)). |
| `k ide <subcmd> <target>` | Run stateless headless semantic navigation reusing the pure-K LSP analyzer (`outline`, `def`, `refs`, `hover`, `symbols`, `--json`) ([§10](#headless-cli-navigation-k-ide)). |
| `k claims file.k` | Emit per-function compiler safety claims, BCE bounds proofs, and reachable FFI assumptions (`--only`, `--json`, `--fail-on-assumed-ffi`). |
| `k verify file.k` | Run self-closing formal mathematical contract verification using K's **built-in pure-K prover** (`--solver builtin` by default, zero external dependencies; optional `--solver z3`), supporting modular interprocedural `requires`/`ensures` calls, sound inductive `recursive fn` + `decreases`, `nowrap fn`/`default nowrap;` overflow-free verification, nested inductive `while`/`for` `invariant`/`decreases` (with early `return`/`break`/`continue` and Zero-TCB Template Houdini invariant synthesis), nested scalar `struct` params/returns with automatic `struct invariant` injection, flow-sensitive nullable `T&?` null-safety, multi-return `result_0..result_7` contracts, exact wrapping `as!`, sub-slices (`xs[lo..hi]`), payload `enum` ADTs & `match`, finite-float `Real` contracts (`--solver z3`), runtime-erased `ghost` bindings/blocks, mutable slice `select`/`store` & `old(xs[k])`, bitwise/shift/div/mod, `assert(...)`, vacuity checks (`Vacuous`), planted-mutant able-to-fail checks (`Weak-Spec`), SHA-256 proof caching, `--freeze`/`--check-freeze`, `--sarif`, `--proof-cert`, `--dir` recursive verification, `--emit-repro`/`--replay`, and C11 `--emit-bmc`/`--bmc` CBMC harness export. |
| `k query <subcmd> [target] file.k` | Query the definition-addressed call graph, canonical `sig_hash`/`body_hash`, static capability sets (`caps`), and reverse test impact (`list`, `def`, `callers`, `callees`, `caps`, `impact`, `store-sync`, `store-diff`, `--json`). |
| `k test [file.k\|dir...]` | Discover and run `*_test.k` / `test_*.k` (`fn test_*()`, `async fn test_*()`, `fn prop_*()`), executable `///` doc tests (`--doc`), and inline snapshots (`-u`/`--update`) with `-j`/`--jobs`, `--coverage`, `--affected`, `--seed`, and `--replay` ([§9](#running-tests)). |
| `k doc [file.k\|dir...]` | Extract and format K documentation comments as text, Markdown or JSON ([§9](#documentation-generation)). |
| `k fetch file.k` | Fetch the packages the program declares ([§7](#7-packages)). |
| `k cache stats` | Report the disk use of shared caches and project build intermediates ([§7](#cache-usage-and-pruning)). |
| `k cache prune --budget bytes` | Reclaim idle runtime and locked native package outputs ([§7](#cache-usage-and-pruning)). |
| `k cache clean [--all]` | Remove idle managed cache artifacts, or with `--all` clear `K_HOME/build` ([§7](#cache-usage-and-pruning)). |
| `k cordis resolve service --manifest file` | *(Optional, requires `-DK_ENABLE_CORDIS=ON`)* Print the resolved provider graph for a compiler or application lock. Standalone Cordis builds (`cmake -S extensions/cordis`) provide `k-cordis resolve`. [Cordis graph resolution](design/cordis_microkernel.md#resolving-a-provider-graph) |
| `k format file.k\|dir...` | Rewrite files in the standard layout ([§9](#9-formatting)). |
| `k doctor` | Diagnose compiler, stdlib, TinyCC JIT, C toolchain, WASI, `lldb-dap` and `K_HOME` health ([§11](#11-toolchain-version-help-and-completion)). |
| `k update` | Check for or atomically install a release of `k` with SHA-256 verification ([§11](#11-toolchain-version-help-and-completion)). |
| `k toolchain` | Report the C compiler, cmake and git found, and `K_HOME` ([§11](#11-toolchain-version-help-and-completion)). |
| `k version` | Print the compiler's version and its runtime's. |
| `k lsp` | Serve an editor over the Language Server Protocol ([§10](#10-the-language-server)). |
| `k dap` | Serve an editor over the Debug Adapter Protocol ([§10](#debug-adapter-k-dap)). |
| `k completion <shell>` | Print a completion script for bash, zsh, fish or PowerShell. |
| `k help [command]` | Print the help, on everything or on one command. |

The command comes first. A first argument that is not a command is read as
an option or a file, so `k file.k` runs the program. A first word
with no dot or slash in it, which is neither a command nor an existing
file, is taken as a mistyped command: `k biuld x.k` suggests
`build` and does nothing.

Options may come before or after the file, in any order. Commands that take
a program use its *root file*, which holds `main` and declares the
program's packages. Everything after `--` belongs to the program being run.
`--help` or `-h` anywhere before a `--` prints the help on the command given,
and `k --version` is `k version`.

## 2. Running a program

```bash
k hello.k
k run hello.k -- input.txt --verbose
```

`k run` compiles the program to C, compiles that C in memory with the
TinyCC compiler built into `k`, and runs it in the compiler's own
process. There is no build step and no file is written. On Windows nothing
else is needed. On Linux the C library's headers are needed (`libc6-dev` or
`glibc-devel`), and on macOS the SDK of the Xcode command line tools.

The arguments after `--` are the program's. A program may define
`fn main()` or `async fn main()`, or run top-level statements (including
top-level `await`) directly in a mainless file. The `os` module gives
the program its arguments, with argument 0 being the root file's path as
it was given:

<!-- check-only -->
```klang
import os;

fn main() {
    let a = args();                      // a[0] is the program
    guard a.len > 1 else { print("usage: hello file..."); exit(2); }
    for i in 1..a.len { print(i, ": ", a[i]); }
}
```

`k run` exits with the program's exit code: 0 when `main` returns,
the code given to `exit(code)`, and 1 when the program fails a check or
calls `abort` (`klang runtime error: ...` on stderr). A program that does
not compile also exits with 1, after its errors.

A run supports worker threads, typed queues and contained aborts. The host
runtime provides thread-local storage for K programs.

Remaining differences from a build include the following.

* TinyCC does not optimize, so a run is for trying things out, and
  timing is done on a build.
* An `extern fn` that binds a C library function resolves in a run only
  for the C99 `<math.h>` functions, in both widths (all but
  `nexttoward`). Any other is not found when the run links; it needs a
  build, the program's own C, or an `extern "lib" { ... }` block naming
  the library ([reference.md](reference.md#24-calling-c-and-being-called-from-c)).
* A run keeps its data relative to the root file: `resource_dir()`
  returns the root file's directory, where a built program's is the
  executable's ([stdlib.md](stdlib.md#os)). Relative paths are relative to
  the working directory either way.

A program whose packages have C of their own still runs this way. Packages
compiled into `k` (`k toolchain` lists them) need nothing more. The
C of any other package, and the program's own C named in its sidecar
([packages.md](packages.md#3-a-program-with-c-of-its-own)), is built into
a shared library with a C compiler on the machine, once, and loaded into
the run. `--cc` picks that compiler as it does for a build, and `-v` prints
the commands that build it.

`k run` takes the options in [§5](#5-options-for-run-build-and-check).
It takes no `-o`: the flag form `k -o out.c` writes C instead
([§8](#8-writing-the-c-yourself)).

## 3. Building an executable

```bash
k build hello.k && ./hello
k build -o out/hello hello.k     # the executable elsewhere
k build --debug hello.k          # checked, with debug information
k build --dry-run hello.k        # print the commands and run none
k build --shared hello.k         # libhello.so/.dylib, or hello.dll
```

`k build` writes the program's C, compiles it with a C compiler on the
machine, and links it with the runtime and the native parts of the packages
the program uses. The executable goes beside the root file, named after it
(`hello`, or `hello.exe` on Windows), unless `-o` or the sidecar's
`output = "name";` names it. The build prints `built <executable>` when it
is done.

The C compiler is the first of these that names one:

1. `--cc name|path`
2. the `K_CC` environment variable
3. `cc = "clang";` in `K_HOME/config` (`~/.klang/config`)
4. the first compiler found on the machine.

A name is one of `msvc` (or `cl`), `clang-cl`, `clang`, `gcc` and `cc`, and
a path names the compiler's executable. Without a request, Windows looks for
`cl` on `PATH` (as in a Developer Command Prompt), then `clang-cl` and
`clang` in Visual Studio's LLVM or on `PATH`, then MSVC through Visual
Studio's `vcvars64.bat`, then `gcc` and `cc` on `PATH`. Other systems look
for `cc`, `gcc` and `clang` on `PATH`. `k toolchain` shows which one a
build would use, and why. Setting up Visual Studio's environment takes a
second or two, so `k` keeps the result in `K_HOME/toolchain` and
`k toolchain --refresh` sets it up again.

The C is always compiled optimized (`/O2` or `-O2`, or `-O3` with `-O3`),
whatever `-O` level the K compiler used, except under `--debug`. The options
of a build, beyond those in [§5](#5-options-for-run-build-and-check):

| Option | What it does |
|---|---|
| `-o exe` | Where the executable goes. Its directory is made if needed. |
| `--backend c\|native` | Code-generation backend: `c` (default, via system C compiler) or `native` (experimental pure-K machine-code emitter targeting `arm64-apple-darwin`, `aarch64-unknown-linux-gnu`, `x86_64-unknown-linux-gnu`, and `x86_64-pc-windows-msvc` with zero external C compiler or linker). |
| `--lto` | Enable link-time optimization across the program and runtime. |
| `--cpu=native` | Tune native code generation for the host CPU (`-mcpu=native` or `-march=native`). |
| `--debug` | Turn on the overflow, range and tag checks (`K_DEBUG=1`), emit `#line` directives mapping generated C back to `.k` files, keep local variables, default the K inliner to `-O0` (unless `-O1`/`-O2`/`-O3` is also given), build the C without optimization and with debug information (`/Od /Zi`, or `-O0 -g`), and write `<exe>.debug.json` beside the executable for `k dap`. |
| `--cc name\|path` | The C compiler, as above. |
| `--standalone` | Compile the runtime into the program, rather than linking the runtime object built once per C compiler. |
| `--shared` | Build a self-contained shared library (`lib<stem>.so`, `lib<stem>.dylib` or `<stem>.dll`) instead of an executable. The library has no C `main`; `k_init`, `k_exit` and the program's `export fn` symbols are its host API ([reference §24](reference.md#24-calling-c-and-being-called-from-c)). This implies `--standalone`; `--header out.h` ([§8](#8-writing-the-c-yourself)) writes the host's header too. |
| `-v` | Print each command the build runs, and what it prints. |
| `--dry-run` | Preview the build commands using locally available inputs. The preview skips dependency fetches and leaves the output and build cache untouched. |

Everything a build makes along the way goes under `K_HOME`. The program's
C, objects and logs go in `build/prog/<name>-<hash>/`, one directory per
root file. `build/runtime/` holds the runtime object for each C toolchain
and release or debug configuration. On macOS, a release built with the
system Apple Clang includes optimized runtime objects for its default
deployment target and for `MACOSX_DEPLOYMENT_TARGET=13.3`. K verifies the
driver plan, preprocessed C and object digest before adding a packaged
object to the managed cache. Other toolchain configurations and failed
matches compile the runtime locally. Compile and link failures show the
command, its output and the log path.

### WebAssembly executables

Install WASI SDK and point `WASI_SDK_PATH` at its root, or pass its `bin/clang`
path with `--cc`. `k build` writes a `.wasm` beside the source by default.
Use `-o` to choose a different path.

```sh
export WASI_SDK_PATH=/path/to/wasi-sdk
k build --target wasm32-wasip1 hello.k -o hello.wasm
wasmtime run hello.wasm
```

`wasm32-wasi` is an alias. The command module includes the K target runtime
and runs with WASI Preview 1. The WASI host supplies streams and arguments.
Pass `wasmtime run --dir . hello.wasm` to grant access to the current
directory when the program needs file I/O. WASI builds support cooperative
tasks and static C package interoperability: `c_sources`, `c_include`,
`c_defines`, `c_flags` and `c_libs` from `.build` sidecars use the selected
WASI toolchain, and the resulting objects join the final link. C declarations
must match the target's 32-bit pointers and K's packed aggregate layouts.
Native and WASI package objects and stamps are separated by target and
toolchain, including for locked-package cache entries. Worker threads,
dynamic externs, CMake packages and builtin native packages are currently
unavailable for this target. Browser and component-model hosts are roadmap
work.
[WASM design](design/wasm.md#wasi-command-target) ·
[Wasmtime CLI](https://docs.wasmtime.dev/cli.html)

### Single-file asset embedding (`--embed`)

Pass one or more `--embed <dir>` flags to `k build` (or `k -o`) to deterministically pack directory trees into a code-sign-safe read-only binary section (`__DATA,__k_assets` on macOS, `.k_assets` on ELF, `.kassets` on MSVC) and read them at runtime with zero filesystem I/O via `import embed;`:

```sh
k build --embed ./assets app.k -o app
```

Paths are sorted lexicographically, symlinks and duplicate/unsafe paths are rejected at build time, and identical inputs produce bit-for-bit reproducible embedded archives.

### Actually Portable Executables (`--target ape`)

Install [Cosmopolitan `cosmocc`](https://cosmo.zip/pub/cosmocc/) and set `COSMOCC_PATH` (or put `cosmocc` on `PATH`) to build cross-OS x86_64+ARM64 Fat `.com` binaries runnable across Linux, macOS, Windows, and BSD:

```sh
export COSMOCC_PATH=/path/to/cosmocc/bin/cosmocc
k build --target ape --embed ./assets app.k -o app.com
```

`cosmopolitan` is an alias for `ape`. Runtime caches are isolated under the `-ape` toolchain key, and `--shared`, `--coverage`, `--cpu=native`, and `--lto` are rejected cleanly for APE builds.

## 4. Checking a program

```bash
k check hello.k
```

`k check` parses and typechecks the program and everything it imports,
including the lifetime and bounds checks the compiler makes. It uses cached
dependencies by default. Run `k fetch` first to populate the cache or pass
`--update` to enable fetching during the check. A successful check is quiet
by default. An error produces a diagnostic and exit code 1. It takes the options in
[§5](#5-options-for-run-build-and-check). `--diagnostics json` gives an
editor or another tool the errors as data ([§6](#6-what-k-prints)), and
with `--stacks` a check also reports the program's data stacks. `k check --dump`
prints source after a successful typecheck.

<a id="41-safety-claims-k-claims-and-formal-verification-k-verify"></a>
### 4.1 Safety claims (`k claims`) and formal verification (`k verify`)

```bash
k claims app.k --json --fail-on-assumed-ffi
k verify app.k --json
```

`k claims` audits every function's compiler-proved safety claims (`checkfree`, `abortfree`, `total`, `nowrap`, `may_abort`, BCE bounds proofs, race-free `par for` proofs) together with all reachable `extern` FFI assumptions. Pass `--only <prefix>` to scope the report, `--json` for machine-readable output, and `--fail-on-assumed-ffi` to exit 1 if any reachable function relies on an unverified FFI call.

`k verify` runs self-closing formal mathematical contract verification using K's **zero-dependency built-in pure-K prover** (`--solver builtin` by default; optional `--solver z3`). Every `ensures` clause passes three fail-closed gates (`Vacuous` witness check, `Weak-Spec` planted-mutant check, and full `SMT-Verified` / verified `Counterexample` proof). See [Native Formal Verification](formal_verification.md) for the full contract language.

| Option | Command | What it does |
|---|---|---|
| `--only <prefix>` | `claims`, `verify` | Restrict auditing/verification to functions whose qualified name starts with `<prefix>`. |
| `--json` | `claims`, `verify` | Emit structured JSON certificates, per-obligation tiers, and counterexamples. |
| `--fail-on-assumed-ffi` | `claims` | Exit 1 when any reachable `extern` FFI function appears in the assumption set. |
| `--solver builtin\|z3` | `verify` | Select the built-in zero-dependency pure-K prover (`builtin`, default) or an external Z3 binary (`z3` or path). |
| `--cross-check` | `verify` | Run both `builtin` and `z3` on every obligation and fail closed (exit 1) on any disagreement. |
| `--profile` | `verify` | Report per-obligation verification time (`elapsed_us`), DNF cubes, variables, Fourier-Motzkin rows, quantifier instantiations, hotspot ranking, and `>= 50ms` slow-proof warnings (text table + `--json` `summary.profile`). |
| `--stats` | `verify` | Print function/obligation totals and solver summary (also included in `--json` output under `summary.stats`). |
| `--timeout <ms>` | `verify` | Per-obligation solver timeout in milliseconds (default: 5000). |
| `--no-cache` | `verify` | Bypass the SHA-256 verification proof cache under `K_HOME/verify-cache`. |
| `--no-mutant-check` | `verify` | Skip the planted-mutant `Weak-Spec` gate on `ensures` clauses (not recommended for CI). |
| `--freeze <lock>` / `--check-freeze <lock>` | `verify` | Record or enforce a cryptographic SHA-256 lock of all function qualifiers (`checkfree`, `abortfree`, `total`, `nowrap`, `may_abort`), contracts, and FFI assumptions; any weakening fails with `ESCAPE_HATCH`. |
| `--sarif <path>` | `verify` | Write a rich SARIF 2.1.0 verification report (with rule descriptors, `clauseExpr`/`witness` properties, and `codeFlows` witness traces) to `<path>`. |
| `--proof-cert <path>` | `verify` | Write a tamper-evident SHA-256 proof certificate to `<path>` strictly when every obligation passes (`CertBindsAllSpecs`). |
| `--verify-cert <path>` | `verify` | Offline cryptographic verification of a `--proof-cert` JSON certificate against the current source & contracts (zero solver calls; rejects tampering/drift). |
| `--emit-smt2 <dir>` | `verify` | Export reproducible per-obligation SMT-LIB2 audit scripts (`K_WITNESS`/`K_MUTANT`/`K_PROOF`) to `<dir>` (works on both `--solver builtin` and `--solver z3`). |
| `--dir <dir>` | `verify` | Recursively discover and verify every `.k` file under `<dir>` (fail-closed if any file fails or directory has no `.k` files). |
| `--emit-repro <dir>` / `--replay` | `verify` | Emit standalone K counterexample reproducer files and optionally compile/run them via `k run --no-bce` to confirm the contract failure dynamically. |
| `--emit-bmc <file.c>` / `--bmc` / `--unwind <N>` | `verify` | Export a self-contained C11 CBMC/ESBMC verification harness (supporting scalars, structs + invariants, slices, and enums) with unwind bound `<N>` (default: 16). |

### Independent native verification

Run `k verify app.k --solver builtin --only billing::charge --stats` to check a prefix. The compiler still resolves and checks the imported program. For faster feedback, use a small entry file that imports the production module and exercises the intended specializations. Confirm the qualified names and obligations in `--json`. An explicit nonempty prefix with zero obligations fails unless the requested BMC run succeeded.

A cache hit reuses a successful proof. The builtin key includes the loaded source contents, resolved import paths and edges, specialized body and signature, clause index and mutant mode. A change anywhere in that input graph invalidates cached proofs for that entry point. Entries are published atomically and checked for truncation or corruption on read. Keep `K_HOME` private and trusted. The checksum detects accidental damage and offers no authentication. For independent acceptance runs use `--no-cache --check-freeze <lock>`. Normal builds retain their existing checks and do not run this extra verification pass.

### Checking multiple prefixes in one process

Put one qualified function prefix per line in `groups.txt`. Blank lines and nested
manifests are invalid. Run the builtin solver with JSON output.

```sh
k verify harness.k --only @groups.txt --solver builtin --json --no-cache --check-freeze locks
```

The verifier shares parsing, type checking and program analysis. It checks each
prefix independently against `locks/mod_0.lock`, `locks/mod_1.lock` and so on
in file order. Omit `--check-freeze locks` to run without frozen baselines.
The JSON object contains `ok` and an ordered `scopes` array of `prefix` and
`result` pairs. A failed scope or a prefix matching no obligations fails the
command. Generate artifacts and update locks with single-prefix commands.
The standard library gate uses this mode with proof caching disabled. Use
`python3 test/stdlib_verify_gate.py --serial build/k` to reproduce the
one-process-per-prefix run. Use `--compare` to check both modes against
the same harness and compare every JSON report.

## 5. Options for run, build and check

These options have the same meaning for `k run`, `k build`,
`k check` and the flag form `k -o out.c`.

| Option | What it does |
|---|---|
| `-O0`, `-O1`, `-O2`, `-O3` | How much the K compiler inlines: nothing, a little, the default, or an expanded `-O3` budget (which also builds C with `-O3`). Constant folding and propagation run at every level, and a build's C compiler optimizes at every level. |
| `--debug` | Turn on the overflow checks, the range checks of `as` casts and the tag checks (`K_DEBUG=1`). Each failure names its source line, and an overflow or a cast names the values involved. A build also gets debug information ([§3](#3-building-an-executable)). |
| `-D NAME[=VALUE]` | Define a C macro in the generated program, as `-DNAME[=VALUE]` does too. The define is written into the C itself, so a run and a build see the same source. The value is 1 when none is given. |
| `--stack-reserve size` | The address space reserved for each data stack, from 64K up to 256T with a `K`, `M`, `G` or `T` suffix. The default is 2G. The address space is committed as it is used, so a large reservation costs nothing until it is used. |
| `--stacks` | Report how many data stacks the program and each of its workers use, what that adds up to, and the cap it puts on `hardware_threads()`. |
| `--bce-lines` | Report, for each source line, how many bounds checks the compiler removed and how many it kept. |
| `--no-bce` | Keep every bounds check. The program's `checkfree` functions are then not verified, and the compiler warns about that. |
| `--specs` | Print every specialization of each function, after optimization, as source. |
| `--stats` | Print a few lines about what the compile did: the declarations parsed, the specializations and optimizations, the bounds checks removed, and the files written. |
| `--color auto\|always\|never` | Whether errors and warnings are in color ([§6](#6-what-k-prints)). |
| `--diagnostics text\|json` | Print errors and warnings as text on stderr (the default), or as JSON ([§6](#6-what-k-prints)). |
| `--diagnostics-file file` | Write the JSON array to a separate file for a single input. |
| `--offline` | Fetch nothing: a package that is not fetched yet is an error at its import ([§7](#7-packages)). |
| `--update` | Fetch the packages declared at a tag or branch again ([§7](#7-packages)). |
| `--stdlib dir` | Where the standard library is ([§12](#12-environment-and-files)). |
| `--cc name\|path` | The C compiler for anything that needs one ([§3](#3-building-an-executable)). |
| `-v` | Print each command that builds C, and what it prints. |

The `-D` macros that the runtime reads, which configure a program:

| Macro | Default | What it sets |
|---|---|---|
| `K_DEBUG` | 0 | 1 is what `--debug` sets: the overflow, range and tag checks. |
| `K_STACK_STATS` | 0 | 1 makes each thread program report its data stack use on stderr as it ends. |
| `K_STACK_RESERVE` | 2 GB | The address space reserved per data stack, which `--stack-reserve` sets. |
| `K_THREAD_STACK` | 8 MB | The native stack each worker thread reserves, where the system's default is less (512 KB on macOS, 1 MB on Windows). |
| `K_STACK_GAP` | 1 MB | The unmapped gap after each data stack, which makes runaway growth abort. |
| `K_STACK_BUDGET` | 32 TB | The address space all thread programs together are meant to take; `hardware_threads()` is capped at what it has room for. |
| `K_MAX_STACKS` | 1024 | The most data stacks one thread program may use. A program that needs more fails to compile. |
| `K_SIMD` | 2 | The highest CPU level for `simd` functions' versions under clang on x86-64: 0 or 1 lowers it. |

A program that runs out of a data stack ends with a message that names
`--stack-reserve`. `--stacks` and `-DK_STACK_STATS=1` show how many stacks
a program uses, and the [implementation
notes](implementation.md#7-the-runtime) explain how they are reserved.

## 6. What k prints

A run prints only what the program prints. A check that succeeds prints
nothing, and a build prints only the `built` line. Errors and warnings go to
stderr, each with the line of source it is about and, where the compiler
knows the column, a `^~~~` under the code it is about:

```text
x.k:5: warning: redundant `as i64`: an i32 converts to i64 implicitly here
    xs.push(((r as i64) << 32) | (c as i64));
                                  ^~~~~~~~
```

`--stats` adds a few lines about the compile, on stdout, or on stderr for a
run, whose stdout is the program's.

Errors and warnings are in color on a terminal. `--color never`, or a
non-empty `NO_COLOR`, turns color off. `--color always`, or a
`CLICOLOR_FORCE` other than 0, turns it on wherever the output goes.

Work that takes a while, such as fetching a package, building a package's C
or compiling the runtime, prints one line on stderr as it starts. On a
terminal, a live line below it shows what is running, for how long, and the
last line the tool printed, and it is erased when the work is done. When
stderr goes anywhere else (a file, a pipe, a CI log, an agent running the
command), or `TERM` is `dumb`, there is no live line, only the one-line
notes. `K_PROGRESS=plain` or `K_PROGRESS=live` overrides that
choice, and `-v` and `--dry-run` always use plain output.

`--diagnostics json` prints errors and warnings as a JSON array. `k run`
writes compiler diagnostics to stderr and reserves stdout for the program.
Other compile commands write the array to stdout and progress and stats to stderr.
Use `--diagnostics-file file` for a dedicated JSON stream when a run emits
stderr or when requesting a text dump alongside diagnostics. The exit code
stays the same.

```json
[
  {"severity": "error", "message": "expected a value of type i32, got const u8[:]",
   "file": "bad.k", "line": 1, "col": 26, "endLine": 1, "endCol": 29,
   "related": [{"message": "in fn main() instantiated from bad.k:1",
                "file": "bad.k", "line": 1, "col": 1}],
   "text": "bad.k:1: error: expected a value of type i32, got const u8[:]\n..."}
]
```

Each object has a `severity` (`error` or `warning`) and a `message`. Where
the place is known, it also has the `file` as the compiler names it, a
1-based `line` and byte `col`, and `endLine` and `endCol` one past the last
byte. `related` holds the lines that follow the message, in the same form,
and `text` holds the whole message as the terminal would have shown it.
An error that is not about the program, such as a missing C compiler, has a
message and text only.

### Locked Cordis diagnostics

When `k` is built with the optional Cordis extension (`-DK_ENABLE_CORDIS=ON`),
`k check` and `k build` accept `--cordis-manifest file` and
`--cordis-lock file` together. Generate the lock with
`k lsp --cordis-manifest file --cordis-graph` (or `k-cordis resolve` from a
standalone `extensions/cordis` build). Default core `k` builds
(`K_ENABLE_CORDIS=OFF`) do not include these Cordis options. With the extension
enabled, the compiler verifies the selected provider and inputs before
activation, and a locked build records the graph in its native artifact.
[Lock format and diagnostics](design/cordis_microkernel.md#locked-checks-and-builds)

## 7. Packages

A program that imports a package that has not been fetched yet fetches it
with git into `K_HOME/pkg` the first time it is run or built,
and builds the package's C there once per C compiler.
[packages.md](packages.md) describes how a program declares its packages.

```bash
k fetch app.k               # fetch what app.k declares, and compile nothing
k fetch --update app.k      # fetch packages at a tag or a branch again
k run --offline app.k       # fetch nothing; a package not fetched is an error
```

`k fetch` makes a later session work without a network. A package
pinned to a commit is never fetched again. One pinned to a tag or a branch
is fetched again only with `--update`, which every command that compiles
also takes. The language server never fetches anything.

When a tool that is needed is missing, the error names it: git to fetch,
cmake for a package built with CMake, and a C compiler for any C code. A
program that has no C of its own and uses no package with C needs none of
them. Deleting `K_HOME` loses nothing that a build cannot recreate
([packages.md](packages.md#5-the-cache) shows what is in it).

### Cache usage and pruning

```sh
k cache stats --json
k cache prune --budget 104857600 --json
k cache clean [--all] [--json]
```

`k cache clean` reclaims all idle managed runtime and native package cache
entries (equivalent to `k cache prune --budget 0`), or with `--all` removes the
entire `K_HOME/build` intermediate tree while keeping fetched Git checkouts in
`K_HOME/pkg`.

`k cache stats` accounts for cached Git checkouts, native package outputs,
bundled package copies, runtime objects, project build intermediates and
toolchain metadata under `K_HOME`. It reports logical bytes of regular
files, including build logs and temporary files observed during the scan.
It skips symlinks. The report's `managed_runtime_bytes` and
`managed_native_bytes` give the portions of the runtime and native
package groups eligible for pruning. The installed compiler and
application executables outside `K_HOME` have their own disk costs.

`k cache prune` applies one byte budget to current runtime objects and
managed native outputs. It reclaims the oldest idle entries first. Builds
hold leases through linking, and JIT processes retain their native libraries
through exit. Native packages imported at a fixed Git commit use this cache
when declared C source and include paths are inside the checkout. AOT and
JIT share plain C objects. CMake builds keep separate target graphs so
building a JIT library can proceed during an AOT link.

Git checkouts and CMake FetchContent source trees stay available after
eviction. `k build --offline` can recreate outputs from those inputs and
the local toolchain. AOT output trees containing shared libraries are
retained for the executables that may load them. Their bytes, older
cache layouts and native builds from mutable paths, branches or tags
are visible in `stats` outside the prune budget.

With `--json`, the prune report gives `before_bytes`, `remaining_bytes`,
`reclaimed_bytes`, `skipped_in_use_bytes` and `budget_met`. Check
`budget_met` if the command runs alongside builds. A successful prune can
report an unmet budget when active builds still hold or create artifacts.

## 8. Writing the C yourself

`k build` covers most needs, and `k build --dry-run` shows the
commands it runs. To build the C in a build system of your own, or to link
a K program into a C or C++ host, give the compiler an output file
instead of a command:

```bash
k -o tour.c tour.k                    # the program's C
k --emit-runtime k_runtime.c          # the runtime's C
cc -O2 -c k_runtime.c                     # once, with the programs' compiler and flags
cc -O2 tour.c k_runtime.o -o tour -lm -pthread
```

On Windows the last two are `cl /O2 /c k_runtime.c` and
`cl /O2 tour.c k_runtime.obj`. On Linux, add `-ldl` before glibc 2.34.

`-o out.c` writes the program's C and runs nothing; `--jit` also runs the
program in-process as `k run` would. The C holds the program and the part
of the runtime that is inlined into it. The rest of the runtime (the OS
layer, the reservation of data stacks, threads and printing) is the C that
`--emit-runtime` writes, which is compiled once and linked with every
program. It takes no `-D` of its own, since a program hands the runtime its
configuration as it starts. Build it with the same C compiler and flags as
the programs. A program from another version of the compiler fails to link
against it (`k version` prints the runtime's hash, which must match).

| Option | What it does |
|---|---|
| `-o out.c` | Write the program's C, and do not run it. |
| `--split-c N` | Split generated C into `out_common.h` plus `N` balanced translation units (`out_00.c`..`out_{N-1}.c`, `1 <= N <= 64`) for parallel C compilation. Works with both `-o out.c` and `k build` (compiling shards in parallel with per-shard content-hashed object caching, controllable with `-j N` / `--jobs N|auto`). |
| `--standalone` | Write C that holds the whole runtime, and builds on its own: `cc -O2 tour.c -o tour -lm -pthread`. |
| `--header out.h` | Also write a header for a C host, declaring the program's `export fn`s, of which there must be one at least. The C then has no `main`: the host calls `k_init(argc, argv)` once, which runs the program's `main`, and then calls the exported functions; `k_exit()` ends the program, after which `k_init` may start it again. |
| `--include header.h` | Have the generated C include this header, for small shims written against the generated types (spec §7.10). May be repeated. |
| `--jit` | Also run the program in this process. |
| `--emit-runtime out.c` | Write the runtime's C. |
| `--<package>-link msvc\|cc` | Print the path of the response file that links the native part of a package compiled into `k`, for the `msvc` or `cc` style of command line. |

The [tutorial](tutorial.md#19-calling-k-from-c) and the
[reference](reference.md#export-fn) show a C host. All the options in
[§5](#5-options-for-run-build-and-check) apply too, `-O` and `-D` among
them.

A program that uses `audio`, `gfx`, `physics` or `ui` also links that
package's native part. When the package is compiled into `k`, its
response file is part of the compiler's installation:

```bash
cc -O2 cube.c k_runtime.o -o cube @$(k --gfx-link cc) -lm -pthread
```

A `ui` program puts the `ui` response file before the `gfx` one it draws
through. For packages that are not compiled in, and for a program's own C,
`k build --dry-run` prints the commands that build each native part and
the response file it makes.

## 9. Formatting

```bash
k format src/                  # rewrite every .k file under src/
k format --check .             # list the files that are not formatted
k format < in.k > out.k
```

`k format` rewrites each file in place in the standard layout: the
indentation, the spaces between tokens, blank lines and trailing commas.
Line breaks stay where they are. A directory stands for the `.k` files
under it, except those in directories whose names start with a dot and in
build trees (directories holding a `CMakeCache.txt`). With no file, or `-`,
it formats standard input to standard output. A file that does not parse is
left as it is, and its errors are printed.

`--check` writes nothing and lists the files that are not formatted. The
exit status is 0 when every file is formatted (or now is), 1 when `--check`
found one that is not, and 2 when a file does not parse or cannot be read or
written, or an option is wrong. [editors.md](editors.md#formatting) shows how
to format on save.

### Project scaffolding (`init`, `new`)

```bash
k new hello_app              # create a binary project in hello_app/
k new vibe_app --ai          # create a Vibe-Native project (AGENTS.md, k.kcl, contracts, doc/prop tests)
k new my-math --lib          # create a library module (my_math.k + my_math_test.k)
k init                       # initialize in the current directory
k init --name custom_mod --lib --ai --force
```

`k new <dir>` creates a new directory (refusing to overwrite a non-empty
directory unless `--force` is given) and `k init [dir]` initializes an existing
or new directory. Both generate canonically formatted starter files (including
a runnable `*_test.k` file and `.gitignore`). Pass `--ai` to scaffold an
AI-ready project with `AGENTS.md`, `k.kcl` (capability budgets + `tasks`),
`@derive(Eq, Default) readonly struct`, a `nowrap pure fn` with `requires`/
`ensures` and executable `/// ```k run` doc tests, plus inline snapshot and
`prop_*` tests. `--name <ident>` overrides the module/project identifier
derived from the directory name.

### Auto-fix diagnostics (`k fix`)

```bash
k fix src/main.k                    # apply machine-applicable compiler quick fixes in place
k fix src/ --dry-run --json         # preview non-overlapping edits without modifying files
k fix src/ --max-passes 4 --json    # cap cascading convergence passes (default 4, range 1..8)
```

`k fix` runs `k check --diagnostics json` in a fixed-point loop and applies non-overlapping compiler `"fixes"` in reverse byte order—covering `let` → `var` (`immutable_binding`), unique Levenshtein `<= 2` identifier/call typos, missing stdlib `import` insertion, forgotten `?` propagation, missing `fails { E }` clauses, missing `needs { Cap }` clauses, and redundant `as T` casts—converging cascading chains (such as `?` → `fails { E }` → `needs { Fs }`) automatically.

### Running tests

```bash
k test                       # discover and run *_test.k / test_*.k under .
k test -j auto               # run tests in parallel with deterministic discovery-ordered output
k test --coverage            # aggregate LLVM line coverage across test binaries (text & --json)
k test -u                    # update inline testing::expect_snapshot literals in place
k test --doc src/            # extract and execute fenced ```k doc-test blocks in /// comments
k test --filter async        # run only tests whose label contains "async"
k test --list --json         # list discovered tests as JSON
k test --build --fail-fast   # compile each test with the native C toolchain
k test --affected            # run only test_* cases transitively affected by definition edits (.k/store)
k test --seed 12345          # inject K_TEST_SEED for deterministic Tape / prop_* runs
k test --replay <spec>       # replay a shrunk prop_* counterexample choice stream
```

`k test` recursively scans files or directories (skipping dot-directories,
`build/`, `build-*`, `third_party/` and `node_modules/`). In each test file,
every zero-argument `fn test_*()`, `async fn test_*()`, and property-based
`fn prop_*()` (including namespaced functions) is discovered and run in an
isolated child process using an in-memory entry overlay—no temporary files are
written into your source tree. Files that define `fn main()` run as a single
test case. Pass `-j <1..64|auto>` / `--jobs` for parallel execution, `--coverage`
for merged LLVM `.profraw` line-coverage summaries, `-u` / `--update` /
`--update-snapshots` to atomically rewrite inline `testing::expect_snapshot` /
`suite_expect_snapshot` literals (scoped to the running test function), `--doc`
to compile and execute ```` ```k ```` (`run`, `check`, `compile_fail`, `ignore`)
blocks inside `///` doc comments (automatically importing the host source file),
and `--prop-iters <N>` / `--replay <spec>` for `testing::ShrinkTape` property
tests. By default tests execute via TinyCC JIT; pass `--build` to compile with
the native C toolchain. Also supports `--filter <substr>`, `--list`,
`--require-tests`, `--fail-fast`, `--json`, `-v`, `-O0`..`-O3`, `--debug`,
`--offline`, `--stdlib` and `--cc`.
Each case has a 120-second deadline, including compilation. Set `--timeout 0`
to disable it or `--timeout <seconds>` to change it. `--max-output <bytes>`
sets the capture limit per case, which defaults to 1 MiB. The JSON report
marks timed-out cases and indicates when captured output was truncated.

### Contract interface summary (`k api`)

```bash
k api src/                            # print deterministic .ki contract summary to stdout
k api src/ --write api.ki             # save committed public API + contract snapshot
k api src/ --check api.ki             # fail with exit 1 and line diff on API/contract drift
k api src/ --only billing:: --json    # filter by prefix and emit structured JSON
```

`k api` runs full fail-closed typechecking and emits a compact, deterministic `.ki` contract interface listing types, enums, `readonly` structs and `struct invariant`s, globals, and function signatures (`pure`, `checkfree`, `abortfree`, `total`, `nowrap`, `fails { ... }`, `needs { ... }`, `requires`, `ensures`, `decreases`), while excluding stdlib declarations and compiler-generated `__k_res_*` wrappers. Pass `--include-docs` to retain leading `///` doc comments.

### Documentation generation

```bash
k doc src/                   # print text docs for every .k file under src/
k doc --symbol Point api.k   # filter by symbol name or namespace prefix
k doc --format markdown -o docs/api.md src/
k doc --format json src/
```

`k doc` parses K source files and extracts signatures and leading `//` doc
comments for functions, structs, fields, enums, variants, decorators, type
aliases and top-level bindings. Output formats are `text` (default), `markdown`
and `json`. Use `-o <file>` to write to a file.

## 10. The language server

```bash
k lsp
```

`k lsp` serves an editor over the Language Server Protocol on stdin
and stdout: diagnostics as files change, machine-applicable quick fixes
(`textDocument/codeAction` for `cap_missing`, `unhandled_failure`, and redundant
`as T`), hover, go to definition, references and rename, symbols, semantic
highlighting, signature help, completion, inlay hints, folding, code lenses and
formatting. It analyzes
the programs whose root files the editor names in its
`initializationOptions` (`entryFiles`), and every open file that none of
them imports. It never fetches a package: one that is not fetched yet is an
error at its import, which `k fetch` resolves.

| Option | What it does |
|---|---|
| `--stdio` | Serve on stdin and stdout, as it does anyway. Clients pass it. |
| `--stdlib dir` | Where the standard library is. |
| `--probe` | Print the protocol version (`k lsp 3.17`) and exit. |
| `--cordis-manifest file` | *(Optional, requires `-DK_ENABLE_CORDIS=ON`)* Enable explicitly selected trusted native diagnostics providers. [Cordis diagnostics](design/cordis_microkernel.md#native-diagnostics-in-the-language-server) |
| `--cordis-graph` | *(Optional, requires `-DK_ENABLE_CORDIS=ON`)* With `--cordis-manifest`, resolve the diagnostics graph and print JSON without activation. Exit with status 1 and a structured error when resolution fails. Standalone Cordis builds provide `k-cordis resolve`. [Graph format](design/cordis_microkernel.md#resolving-a-provider-graph) |

The [VS Code extension](../vscode/README.md) starts the server itself;
[editors.md](editors.md) has the configuration for Neovim, Helix and
Emacs, and the [design notes](design/language_server.md) the details.

### Headless CLI navigation (`k ide`)

```bash
k ide outline src/main.k                    # file symbols & line ranges
k ide def src/main.k:42:12 --json           # go to definition (1-based line:col)
k ide refs src/main.k:42:12 --json          # find all workspace references
k ide hover src/main.k:42:12                # resolved type, signature & docs
k ide symbols Order src/                    # workspace symbol search (2nd arg optional)
```

`k ide` reuses K's pure-K LSP analyzer in headless one-shot mode (no persistent JSON-RPC daemon) so scripts, CI tools, and AI agents can query exact compiler-resolved definitions, references, hovers, outlines, and workspace symbols from the shell in text or `--json` format.

### MCP server (`k mcp`)

```bash
k mcp --workspace . [--stdlib dir]
```

`k mcp` runs a zero-dependency pure-K Model Context Protocol (MCP) JSON-RPC 2.0 server over stdin/stdout (supporting both newline-delimited JSON and `Content-Length` framing) exposing 9 tools for AI coding agents: `k_api`, `k_check`, `k_fix`, `k_verify`, `k_ide`, `k_query`, `k_test`, `k_claims`, and `k_format`. Semantic `k_ide` queries share a warm in-memory `lsp_workspace` cache that invalidates automatically after `k_fix` or `k_format` edits.

### Debug adapter (`k dap`)

```bash
k dap [--lldb-dap path] [--stdlib dir] [--cc name|path]
k dap --probe
```

`k dap` serves an editor over the Debug Adapter Protocol (DAP) on stdin and
stdout, driving `lldb-dap` underneath. Launching a `.k` file automatically
builds it with `k build --debug` and reads the generated `.debug.json` layout
map to show K function names, scoped K locals and globals, decoded K values
(strings, slices, fixed/limited/resizable arrays, structs, ADTs, optionals and
references), K watch/hover paths, clean stepping past `<k-generated>`, and
automatic exception pauses on failed K runtime checks.

`--probe` checks the executable path only. During initialization the adapter
must advertise `supportsReadMemoryRequest` so K can display variables. On
Linux ARM64, LLDB 20.1.2 passed the live tests and 18.1.3 lacked this capability.
Select a compatible adapter with `K_LLDB_DAP` or the VS Code launch setting
`lldbDapPath`.

| Option | What it does |
|---|---|
| `--probe` | Print the located `lldb-dap` path and exit (status 1 if not found). |
| `--lldb-dap path` | Override the `lldb-dap` binary (or set `K_LLDB_DAP`). |
| `--stdlib dir` | Standard library directory forwarded when building `.k` launch targets. |
| `--cc name\|path` | C compiler forwarded when building `.k` launch targets. |

Standalone C generation also accepts `--debug-map out.debug.json` and
`--natvis out.natvis` alongside `--debug` to write the JSON layout map or a
Visual Studio Natvis visualizer explicitly (MSVC `k build --debug` embeds
`<exe>.natvis` into the PDB automatically via `/NATVIS:`).

## 11. toolchain, version, help and completion

### Environment diagnostics (`k doctor`)

```bash
k doctor
k doctor --json
k doctor --cc clang --stdlib ./stdlib --lldb-dap /path/to/lldb-dap
```

`k doctor` validates the local K development environment and reports `[ok]`,
`[warn]` or `[fail]` for: the compiler binary/version, standard library
(`stdlib/std.k`), TinyCC JIT runtime (`tcclib`), C compiler, `cmake`, `git`,
built-in packages, optional WASI SDK / `wasmtime`, optional `lldb-dap` debugger
and `K_HOME` writability/cache size. It exits with 0 when there are no failures
(warnings are allowed) and 1 if any required check fails.

### Self-update (`k update`)

```bash
k update --check             # check whether a newer release is available
k update                     # download, verify SHA-256, smoke-test and swap
k update --version v0.3.0 --profile core
k update --base-url file:///path/to/mirror --dir ~/.klang/current
```

`k update` queries GitHub Releases (falling back to the latest non-draft
preview release when no stable release is published, or immediately with
`--prerelease`), downloads the platform archive and `SHA256SUMS` (via `curl`,
`wget`, Windows PowerShell or direct `file://` copy), verifies the SHA-256
digest in-process and extracts the archive. It stages the release on the target
filesystem and verifies that `<new_k> version` reports the requested tag.
Updates to a directory are serialized. Filesystems that support directory
exchange switch atomically. Elsewhere the updater keeps a backup, restores it
if publication fails and recovers it on the next publish after interruption.

By default `k update` updates the release directory containing the running `k`
executable if it has a sibling `stdlib/std.k`, or `~/.klang/current` otherwise.
As a safety guard, it refuses to overwrite a CMake build tree containing
`CMakeCache.txt` unless `--dir <path>` is passed explicitly.

| Option | What it does |
|---|---|
| `--check` | Compare the target directory's installed version with the requested release and check its checksum manifest when an update is available. Leave the installation untouched. |
| `--version <tag>` | Target a specific release tag (or `KLANG_VERSION`). |
| `--profile <name>` | Release archive profile: `default` or `core` (macOS arm64 & Linux x64/arm64) (or `KLANG_PROFILE`). |
| `--prerelease` | Include prerelease tags when resolving the latest release. |
| `--dir <path>` | Target installation directory (or `KLANG_INSTALL_DIR`). |
| `--base-url <url>` | Custom download mirror (`https://`, `http://` or `file://`) (or `KLANG_BASE_URL`). |
| `--api-url <url>` | Custom GitHub Releases API base URL. |
| `--force` | Reinstall even when the selected installation already matches the target version. |
| `--json` | Emit a machine-readable JSON status report. |
| `-v` | Print underlying downloader and extractor commands. |

`k toolchain` reports the C compiler a build would use (its name,
version, path, the style of its command line and how it was found), its C++
driver, cmake, git, the packages compiled into `k`, and `K_HOME`.
It exits with 1 when there is no C compiler. It takes `--cc` to look for a
particular compiler, `--json` for a report as JSON, and `--refresh` to set
up Visual Studio's environment again rather than take the one kept from
last time.

`k version`, or `k --version`, prints the compiler's version and
its runtime's: a hash of the runtime's text, which the runtime that
`--emit-runtime` writes must match.

`k help` lists the commands and the common options; `k help
<command>` (or `k <command> --help`) the options of one. `k help c`
covers writing the C yourself, and `k help internals` the options in
[§14](#14-options-for-working-on-the-compiler). `k help --man` prints
all of it as a man page, which a release ships as `man/k.1`.

`k completion bash` (or `zsh`, `fish`, `powershell`) prints a script
that completes the commands, their options and `.k` files. To have it in
every shell:

```bash
k completion bash > ~/.local/share/bash-completion/completions/k
k completion zsh > "${fpath[1]}/_k"
k completion fish > ~/.config/fish/completions/k.fish
k completion powershell >> $PROFILE
```

or, for the shell at hand, `source <(k completion bash)`.

## 12. Environment and files

| Variable | What it does |
|---|---|
| `K_HOME` | Where fetched packages, build intermediates and settings go. The default is `~/.klang` (`%USERPROFILE%\.klang` on Windows). |
| `K_CC` | The C compiler, where `--cc` is not given. |
| `K_STDLIB` | The standard library's directory, where `--stdlib` is not given. |
| `K_PROGRESS` | `plain` or `live`: how progress shows on stderr. |
| `NO_COLOR` | Set and not empty: no color, unless `--color` says otherwise. |
| `CLICOLOR_FORCE` | Set to anything but 0: color, even when stderr is not a terminal. |
| `K_TCCLIB` | Where TinyCC's headers and support library are, for a compiler moved away from both its installation and its build tree. |

Without `--stdlib` or `K_STDLIB`, the compiler looks for the standard
library in a `stdlib` directory beside its executable, then in the parent
directories up to three levels above it, which finds a release's and a
source tree's, then in the directory it was built to use (the `stdlib`
of its source tree, wherever the build directory is, or where a package
installs it, CMake's `K_STDLIB_PATH`), and last in `./stdlib`.

`K_HOME/config` holds settings that apply to every build. It is written
like a sidecar, and its one setting is the C compiler:

<!-- fragment -->
```klang
// ~/.klang/config
cc = "clang";
```

A program's *sidecar*, `foo.build` beside `foo.k`, names the program's
own C, the libraries it links and the executable's name
([packages.md](packages.md#3-a-program-with-c-of-its-own)). The cache under
`K_HOME` is described in [packages.md](packages.md#5-the-cache).

## 13. Exit status

| Command | Exit status |
|---|---|
| `run` | The program's: 0 when `main` returns, the code it passes to `exit`, and 1 when it aborts. 1 when it does not compile. |
| `build`, `check`, `fetch`, `-o` | 0 on success, 1 on an error in the program, a failed C compile or a failed fetch. |
| `init`, `new`, `doc`, `update` | 0 on success, 1 on invalid arguments, verification/extraction failure or I/O error. |
| `test` | 0 when every selected test passes, 1 when any test fails or fails to compile. |
| `doctor` | 0 when there are no failed checks (warnings allowed), 1 when any check fails. |
| `format` | 0 when every file is formatted, 1 when `--check` found one that is not, 2 on a file that does not parse or a wrong option. |
| `toolchain` | 1 when there is no C compiler. |
| any | 1 on a wrong option, a mistyped command, or a missing file. |

## 14. Options for working on the compiler

These look into what the compiler does, and serve its test suite
([testing.md](testing.md)). `k help internals` lists them.

| Option | What it does |
|---|---|
| `--tokens` | Print the file's tokens. |
| `--parse` | Stop after parsing. |
| `--check` | Stop after typechecking, as `k check` does. |
| `--dump` | Print the parsed program back as source. |
| `--dump-docs` | Print the documentation comments of the program's declarations, fields and variants. |
| `--dump-file out` | Write that dump to a file, and go on. |
| `--roundtrip` | Check that the dump parses and dumps back to itself. |
| `--multi-test file...` | Compile each file as a run of its own would, and end what each printed with a line on stdout and stderr: `==== k --multi-test: exit <code> <file>`. A `%` in `-o` stands for each file's name. |
| `--bce-test` | Verify the `// bce:elide` and `// bce:keep` annotations in the source. |
| `--unsafe-no-rf-check` | Leave out the checks after calls that a `return ... from` can pass through. This is unsound, and is only for measuring what they cost. |
| `--no-copy-elision` | Copy every argument and result of a fixed struct over 256 bytes, where the generated C would otherwise share the caller's storage. A program prints the same either way; the test suite compares the two. |
| `--gen-runtime-header` | Regenerate the legacy C++ export `src/runtime_inline.h` from `src/runtime/` (override with `K_RUNTIME`). CMake generates `runtime_inline_c.inc` for the C11 host separately. |
| `--compile-shader file` | Print what a shader compiles to, without a program around it; `--shader-source msl` or `hlsl` prints that source as well. |

`k format --verify file.k|dir...` formats each file in memory and
writes nothing. It checks the result as a format does, and that formatting
it again changes nothing, and it skips a file that does not parse. Setting
`K_ROUNDS` in the environment makes the typechecker trace what keeps a
recursive cycle's rounds going.
