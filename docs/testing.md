# Compiler and runtime tests

> **Deprecated language features:** `reusable` and `reusable[]`. Use
> [`slot_pool<T>`](stdlib.md#slot_pool) for slots and
> [`slice_pool<T>`](stdlib.md#slice_pool) for contiguous runs.
> Builtin behavior and historical examples below remain relevant to existing
> code; removal is planned separately, after the remaining migration gaps.

<details>
<summary>Table of contents</summary>

- [Running the suite](#running-the-suite)
- [Paired K and Rust benchmark](#paired-k-and-rust-benchmark)
- [Fixture layout](#fixture-layout)
- [Configurations and backends](#configurations-and-backends)
- [Expected output and diagnostics](#expected-output-and-diagnostics)
- [Additional compiler checks](#additional-compiler-checks)
- [Fixture audit](#fixture-audit)
- [Source-based coverage and 99% gate](#source-based-coverage-and-99-gate)

</details>

## Running the suite

The deterministic language server test sends saved call hierarchy items
through `Server::Handle` directly after a document change. No background
analysis runs between the messages. Build and run it with:

```sh
# Core language server test (pure core, zero Cordis)
cmake -S . -B build-lsp -DK_BUILD_LSP_TESTS=ON
cmake --build build-lsp --config Debug
ctest --test-dir build-lsp -C Debug --output-on-failure

# Standalone Cordis extension tests (without building core `k`; pass
# -DK_CORE_COMPILER=<path/to/pure-core/k> to also run pure-core interop tests)
cmake -S extensions/cordis -B build-cordis-standalone -DK_BUILD_CORDIS_TESTS=ON
cmake --build build-cordis-standalone --config Debug
ctest --test-dir build-cordis-standalone -C Debug --output-on-failure

# Integrated Cordis extension tests (with `k` enabled via K_ENABLE_CORDIS=ON)
cmake -S . -B build-cordis -DK_ENABLE_CORDIS=ON -DK_BUILD_LSP_TESTS=ON -DK_BUILD_CORDIS_TESTS=ON
cmake --build build-cordis --config Debug
ctest --test-dir build-cordis -C Debug -R '^(lsp_|cordis_)' --output-on-failure
```

The Cordis tests hold providers across replacement and exercise failed
activation, ABI mismatches, and release of provider state. The standalone
native host swaps a linked provider and a shared library through the same
service lifecycle as the LSP. A second host verifies the linked path
without the dynamic loader. With Python available, `lsp_cordis_protocol`
checks manifest selection and shutdown against the built `k lsp` executable.
It compares selected artifact, tracked-input, and graph digests with
Python's SHA-256, checks graph equivalence after manifest reordering, and
verifies that invalid dependency paths are reported before any provider
starts. It checks that a failed switch preserves the active graph.
`cordis_source_transform` runs the optional build driver against an ordinary
K compiler. It checks a multi-module transform, retained binary artifacts,
UTF-8 diagnostic mapping, stale locks, ABI rejection, invalid output paths,
input drift, and concurrent publication to the same directory.
[Optional build driver](design/embedded_languages.md#optional-build-driver)
With `K_BUILD_CORDIS_PYTHON=ON`, `cordis_python_guest` exercises a real
CPython provider and its separately locked runtime bridge. It covers typed
inputs and results, UTF-8 diagnostics, exceptions, overflow, offline
builds, and a relocated bundle. [CPython adapter](design/embedded_languages.md#optional-cpython-adapter)

With `K_BUILD_CORDIS_TYPESCRIPT=ON`, `cordis_typescript_guest` checks and
builds real TypeScript blocks using locked compiler and runtime inputs. It
covers `enum` lowering, exact BigInt and typed-array conversions, UTF-8 error
columns, remapped stack lines, and a relocated executable run with an empty
search path. [TypeScript adapter](design/embedded_languages.md#optional-typescript-adapter)
`cordis_typescript_project` exercises the separately locked frontend and
execution services with static and dynamic ESM imports, top-level `await`,
Promise rejection, mapped dependency errors, and project-root module loading.
The test runs with an empty executable search path.
[TypeScript project runner](design/functions_and_typescript_runtime.md#optional-project-runner)

`cordis_locked_build` uses the same lock in `k check` and `k build`
with `--offline`. It checks ABI rejection, changes during analysis,
and preservation of old outputs on error. It extracts the graph from
the resulting executable and checks cache reuse and invalidation when
the macOS executable cache is available.
The `cordis_tcp_receive` test runs a loopback TCP receive through `k run`
and `k build`. A task yields before awaiting the native receive. The test
covers a received byte, EOF, a TCP reset, and cancellation before start,
during provider replacement, and on scope exit. The fixture delays
completion during replacement to verify that the socket and old provider
stay live while another K task runs.
`cordis_application_stream` generates startup and replacement locks with
`k-cordis resolve` (and `cordis_pure_core_interop` verifies pure-core `k`
importing `extensions/cordis/pkg` explicitly alongside standalone `k-cordis`).
A K application opens the optional host, handles real
TCP data in both backends and checks its active graph. It checks that the
queue policy starts before the stream provider and denies a socket request
above its limit. Stale locks, an ABI mismatch and an input changed during
provider startup exercise rollback in reverse order. The replacement serves
a new request while the old socket is still pending. A full queue stops
reads, and the retired stream provider and its policy stop in reverse order
after the pump and reader are released.

With the optional ONNX Runtime SDK enabled, `cordis_onnx_inference`
exercises the real CPU provider in TinyCC and native builds. Frozen ONNX
graphs with distinct weights check exact outputs, input copying, request
limits, cancellation and failed and successful model replacement. The
workspace checks follow both overlapping arenas and the resource held by
a task whose request handle has already closed. A
second fixture feeds a loopback TCP payload into the inference service
selected as a dependency. [Build recipe](design/cordis_microkernel.md#locked-cpu-inference)
`cordis_inference_gateway` drives both K backends with real TCP clients.
It verifies split input, multiple output frames with exact numeric values,
oversized requests, admission limits and deadlines. A gated test provider
parks during replacement and cancellation, allowing the test to check
that both completed and cancelled requests release retired generations
after their final callback. The fixture also exercises the original
inference ABI prefix, which omits allocator telemetry.
[Wire protocol](design/cordis_microkernel.md#loopback-inference-gateway)

Measure the gateway with Python 3.11 or newer using the staged release
and the optional native libraries. On macOS, for example, run:

```sh
python bench/inference_gateway.py --install dist/klang \
  --host build/libk_cordis_application.dylib \
  --provider build/libk_cordis_onnx.so \
  --runtime /path/to/onnxruntime/lib/libonnxruntime.dylib \
  --out build/inference_gateway.json
```

The benchmark uses a fresh `K_HOME`, verifies each prediction, and
alternates TinyCC and native runs. The default model widths are 2, 512
and 32768, configurable with `--widths`. One additional workload warms
the smallest model and replaces it with the largest. The report stores
both model digests and sizes, raw latencies, startup to readiness,
sequential loopback throughput, p95/p99, and process peak RSS. It also
records allocator snapshots and the elapsed time of the request that
triggers replacement.

The `cordis_tcp_stream` test drives a two-slot stream through `k run`
and `k build`. It fills the queue, verifies that the submission count stays
constant until a slot is freed, and checks FIFO delivery into smaller slices.
It covers EOF, buffered bytes followed by a socket error, cancellation
before polling, releasing a reader during a receive, and provider
replacement during drain. The TCP fixtures check that native poll counts
stay fixed while the peer is idle and that a later payload wakes the waiter.

After staging a release with `scripts/package_release.py`, run
`python scripts/archive_release.py dist/klang dist/klang.tar.gz`.
Use a `.zip` suffix for a ZIP release. The release workflow sets
`SOURCE_DATE_EPOCH` to the source commit time. The archiver uses that
timestamp and sorts entries by path so the same packaged bytes can produce
the same archive with the same compression toolchain. Compare clean build
payloads separately to verify the compiler and linked artifacts.

### Rebuilding core and bundled releases

On macOS, run the core release verifier with Python 3.12 or later,
CMake, Ninja, and the selected Xcode toolchain.

```sh
python3 scripts/reproduce_core.py --out build/repro-core --version 0.0.0-repro
```

The verifier captures the working source into two fresh source and Ninja
build directories. `inputs.json` records the commit, worktree files and
vendored inputs, compiler and linker fingerprints, SDK version and
settings digest, configure options, archive epoch and packaging tools.
Local worktree changes are included and identified in the record.
Pass `--lock build/repro-core/inputs.json` to require the same inputs
in a later invocation with a new output directory and the same version
and epoch options.

Use `--profile bundled` to build in physics, gfx, audio and UI.
`--deps` accepts a directory holding the pinned `k_box3d.tar.gz`,
`k_sdl.tar.gz` and `k_nuklear.tar.gz` files, or a CMake FetchContent
cache with the same archives. Each lane checks the archive digests
against the package declarations, then extracts its own source trees.

```sh
python3 scripts/reproduce_core.py --profile bundled --deps build/_deps \
  --out build/repro-bundled --version 0.0.0-repro --jobs 6 --serial
```

The verifier compares the staged payload by path, mode and SHA-256,
then compares both archive digests. It moves each configured source and
build tree aside, extracts its archive, and runs `k check`, `k run`, and
`k build` with an empty `K_HOME`. The JIT and native runs both match the
tour's expected output. The first macOS native build must reuse the
packaged runtime object with the release's selected system Clang and SDK.
An isolated copy with a corrupt object must rebuild locally and produce
the same output. A separate offline check imports the packaged Cordis
application module. `report.json` records download and installed
bytes by component, cold and warm build timings, cache bytes before and
after pruning, and the first differing input or payload entry on failure.
The bundled smoke test exercises the linked packages and the JIT without
a display or audio device. Each build has its own logs and payload inventory.
Use `--serial` to time the lanes one at a time on the same host.

The release workflow runs this check on macOS arm64 and includes the
verified core archive beside the bundled platform archives.

### Rebuilding the Linux cloud release

On Linux with glibc, use Python 3.12 or later, CMake, Ninja, Clang and
binutils. Supply a local `Microsoft.ML.OnnxRuntime` 1.24.4 `.nupkg`. The
verifier checks its pinned SHA-256 and extracts the matching arm64 or x64
SDK independently for each build. The host, engine, providers, prebuilt
gateway and ONNX Runtime license and notices ship in the cloud archive.
[ONNX Runtime package](https://www.nuget.org/packages/Microsoft.ML.OnnxRuntime/1.24.4)

```sh
python3 scripts/reproduce_core.py --profile cloud \
  --onnx-package /path/to/onnxruntime.1.24.4.nupkg \
  --out build/repro-cloud --version 0.0.0-repro --jobs 6 --serial
```

Both extracted archives must produce the same expected prediction using
the shipped native gateway and TinyCC. The loopback test also covers invalid
requests, admission limits and deadlines. The input record includes the
Linux distribution, glibc and toolchain versions. Rebuild on the same
pinned build image when comparing release digests.
The release workflow runs the cloud check on Linux arm64 and x64 and
retains the verified archives along with their manifests and logs.
[Gateway protocol](design/cordis_microkernel.md#loopback-inference-gateway)

### Testing the gateway memory limit

Use a disposable Linux container with Python 3 and compatible system
libraries for the target archive. Run with `--network none --memory=96m
--memory-swap=96m` on a Docker host with cgroup v2. Mount the repository
and the extracted cloud release read-only. These two invocations check
the startup gate, successful inference and replacement under the budget,
and a replacement whose intermediate tensor triggers the kernel OOM
killer. Use the Python interpreter as the container entrypoint for the
second invocation so the observer can read the cgroup's `oom_kill` counter
after the gateway exits.

```sh
python3 extensions/cordis/test/cordis_gateway.py --installed /install --memory-budget-mib 96
python3 extensions/cordis/test/cordis_gateway_memory.py --install /install --memory-budget-mib 96
```

[Gateway deployment memory budget](design/cordis_microkernel.md#linux-deployment-memory-budget)

For supervised recovery, provision a separate empty worker cgroup as
described in the deployment guide. The test driver and supervisor run
outside the worker group. Set its limit to 96 MiB, disable swap, enable
`memory.oom.group`, and delegate process migration. Run the following in
a throwaway environment with the extracted cloud release and Python 3.

```sh
python3 extensions/cordis/test/cordis_gateway_supervisor.py --install /install \
  --worker-cgroup /sys/fs/cgroup/cordis/worker
```

The fixture checks stable predictions on the same port after a real OOM,
durable suppression across supervisor restarts, ordinary `SIGKILL`, and
the retry bound when the stable model itself exhausts memory.
[Supervised OOM rollback](design/cordis_microkernel.md#supervised-oom-rollback)

Run `python test/run_tests.py --profile baseline --cc native --require-clang`
after a normal compiler build. CI runs this on Windows, macOS and Linux.

The runners execute `-j`/`--jobs` jobs at once, defaulting to one per logical
processor up to 32. Their threads mostly wait for K, the C compiler, and the
programs they start. Each job buffers its output, and those buffers are printed
in job order. Logs therefore stay comparable regardless of the number of jobs.
`-j1` runs everything in order on one thread.

Runs of the same fixture are sequential because one run may write a file that
another would see (`stdlib_os.k`, for example). The K-in-K chains
and sample runner start first. The sample runner (`samples/run_samples.py`) is a
separate process using the same number of jobs. The -O0 bootstrap chain is the
longest job, and the whole suite takes about as long as that chain.

`--gpu-jobs N` limits concurrent gfx programs within each runner for GPU drivers
that cannot handle many headless devices. There is no limit by default.

The log is divided into sections (parse, roundtrip and typecheck; generated
C; JIT runs; `errors_tc/`; samples; ...). Each section ends with a line
counting its checks, such as `== typecheck errors (...): 1668 ok`. Anything
a section prints other than its ok lines is shown in place, under the
section's title: a failure together with what led to it, and the skips. `-v`
also prints a line for every check that passed. Under GitHub Actions, those
ok lines are kept in a collapsed group per section, and the group is closed
before anything else prints. After the log, the FAIL lines are repeated with
the titles of their sections; under GitHub Actions they are printed as
annotations.

Each fixture is compiled as few times as its checks allow. One run of
`k --roundtrip --check` parses the fixture, checks that its dump parses
again to the same dump, and typechecks it. That run adds `--bce-test` where
the fixture has annotations, uses `--parse` instead of `--check` for a
`parse-only` fixture, and adds `--dump-file` to write the dump for a
`dump-runtime` fixture. Each run has `--stats`, with which every run that
gets past resolution prints `parsed ok`, so a single `--check` of an `errors_tc/` fixture can tell a
parse failure from a typecheck failure. Where an optimization level both
builds the C and runs the program through TinyCC, one
`k -O<n> --jit -o <file>` does both: it writes the C, then runs the
program in-process.

Most of those runs, and the runs of the `errors/` and `errors_tc/`
fixtures, share a compiler process with other fixtures.
`k --multi-test <flags> a.k b.k ...` compiles each file in turn,
exactly as a separate run on that file would. It ends each file's part of
stdout and of stderr with a line `==== k --multi-test: exit <code> <file>`.
From these lines the runner gives every fixture exactly the exit code and
output that a run of its own would have produced. Starting a compiler
process takes about as long as checking a small fixture, so a batch of 20 is
checked in a tenth of the time. If a batch crashes or aborts, the results for
the files before the one it was compiling are kept; that file and the rest
are then run one per process, so the crash is reported for the right
fixture. Runs that write a dump (`dump-runtime`), use `runtime-define`
defines, or run a program (TinyCC) still use one process each.

The C of the fixtures that do not link a native layer is also built a batch
at a time, at each optimization level and for the dump and `K_DEBUG`
programs. One C compiler run compiles each program's unit with its `main`
renamed, together with a `main` that runs the program named by its first
argument, and links them once against the runtime object
(`CC.compile_programs` in `scripts/toolchain.py`). Every run of a program is
still a separate process. Where a batch does not build, each program in it
is built on its own, which shows why it failed. Starting and linking take
most of a C compiler run's time for these programs, so a batch of 20 builds
in a fifth of the time. `--batch N` sets how many files go to one compiler
process and how many programs go into one executable (by default, a number
that leaves every job some batches); `--batch 1` gives each file its own
process and each program its own executable.

## Paired K and Rust benchmark

Stage a core release with `scripts/package_release.py`. Use Python 3.12 or
later, Clang, and the Rust 1.98.1 toolchain pinned in
[`bench/paired_workloads.json`](../bench/paired_workloads.json). The runner
uses Cargo from the same toolchain as `rustc`. On macOS, run both series
consecutively on the same host with the same staged release. Use the system
Clang driver so K can exercise its executable cache with the selected SDK.

```sh
rustc_path="$(rustup which --toolchain 1.98.1 rustc)"
python3.12 bench/run_bench.py paired --exe dist/klang/k \
  --cc /usr/bin/clang --rustc "$rustc_path" --first k --out build/paired-k-first
python3.12 bench/run_bench.py paired --exe dist/klang/k \
  --cc /usr/bin/clang --rustc "$rustc_path" --first rust --out build/paired-rust-first
```

The manifest fixes the source digests, workload sizes, and expected output
before measurement. The matched score covers integer summation, expression
parsing, CSR graph traversal and CSV log scanning. The holdout set covers
image blur, S-expression parsing, an LRU cache and binary file copy. JSON
response generation and word counting form the idiomatic score. The
S-expression implementation uses each language's own allocation strategy,
so its results appear under idiomatic holdout. The C++ references generate
the compute and data structure outputs, and Python computes the file fixture
digests and CSV statistics independently. Both binaries must match every
expected output. File copy also checks the resulting file's SHA-256.

Each size uses two warmup pairs and seven measured pairs by default. The
runner alternates which executable starts each pair. It measures process
startup and task execution, with a warmed filesystem for the I/O cases and
ordinary buffered writes. `Rust time / K time` is the geometric mean of the
paired ratios, with equal weight per size and a 95% bootstrap interval that
resamples pairs within each size. The p95 is the maximum at the default
sample count. Use `--reps` for longer series. Repeat across hosts before
generalizing the results.

Both native builds run offline with empty project caches on the first
build, and with the same inputs and cache on the warm rebuild. K uses `-O2`
with Clang and compiles its runtime object on the first build. The
dependency-free Rust builds use the shipped standard library and Cargo
with `opt-level = 2` and one codegen unit. Both retain executable symbols.
The installation, standalone executables and build outputs are measured
in logical bytes, counting hard links once per tree.
The Rust footprint reflects the installed sysroot, including any extra
components. The Clang executable and macOS SDK are recorded separately.

Each output directory holds `report.md`, `report.json`, and the manifest
copy. JSON includes individual wall times, peak RSS, build commands, disk
use, tool fingerprints, and the separate `k run` compile-and-run series.
Use a new output directory for every run.

## Fixture layout

Test fixtures are grouped by category; `run_tests.py` stays at the root of `test/`:

| Path under `test/` | Coverage |
|---|---|
| `syntax/` | Lexer, parser, dump grouping, imports and namespace resolution. Imported helpers live in `syntax/ns/` and `syntax/sub/`. `raw_strings_crlf.k` is the only file checked out with CRLF line breaks (`.gitattributes`). |
| `typing/` | Types, generics, constants, optional narrowing, dispatch results and recursive return contracts. |
| `lifetimes/` | Reference roots, byte views, borrowed contents and shrinking while references are live. |
| `codegen/` | C names, evaluation order, representations, frame/stack layout and aliasing. |
| `optimizer/` | Inlining, tail recursion and bounds-check elimination. |
| `runtime/` | Runtime diagnostics, reusable slot and slice pool operations and array size checks, and `runtime_trim_memory.c`, the native test of releasing unused data-stack memory. |
| `storage/` | Relative references, pools and serialization. |
| `threads/` | Workers, queues, shared globals, contained workers' aborts and `runtime_threads_lifecycle.c`, the native runtime lifecycle test; `host_exit.c` is the C host of `host_exit.k`, a library build the host starts, ends with `k_exit` and starts again (the `host_exit` task). Imported helpers live in `threads/spawn/`. |
| `stdlib/` | Standard-library modules. |
| `k_in_k/` | A K-written compiler used as one multi-file bootstrap regression: build and run three generations, check a C fixed point and repeated self-checks of the stage-2 compiler, and compare JIT/native self-compilation. |
| `audio/` | The `audio` module: the offline PCM mixer advanced by exact frame counts; the rejection of bad rates, PCM, parameters and output; voice and sound capacity and stale handles; and the threading rejection. |
| `gfx/` | The `gfx` graphics module: headless rendering, textures, compute, frames and input, a runtime misuse, shaders from files and from the program; shader and threading rejections (fixtures with `// error:` markers). The programs hold their shaders; the shader files beside them are for the file form of `embed_shader` and `--compile-shader`. |
| `physics/` | The `physics` module: worlds, bodies, every kind of shape and geometry, all joint kinds, queries, events, recording and replay, a runtime misuse, and the threading rejection. |
| `ui/` | The `ui` module: fonts, windows and layout, widgets, popups and menus, text editing, style, drawing and the input queries, charts, rendering and input through headless gfx, whether the keys and the mouse belong to the ui, a runtime misuse, the layer's misuse messages, and the threading rejection. |
| `packages/` | Programs declaring packages from path sources under `pkgs/`, built by `k build`: pure K packages (`pkg_basic`), one with plain C under its sidecar (`pkg_c_lib`), a CMake one (`pkg_cmake_lib`, which `native_toolchain.py` also uses), and programs with C of their own from a sidecar (`pkg_own_c`; `pkg_float_abi`, floating-point arguments on the stack between native C and TinyCC). `pkgs/col` is the package `errors/pkg_collision.k` imports. |
| `errors/`, `errors_tc/` | Expected parser/resolver and semantic rejections. `errors/ns_alias/` holds modules that the `ns_alias_*` fixtures import, which are not fixtures of their own. |
| `errors_tc/recovery/` | Programs with several errors, which the parser, resolution and the checker continue past (`docs/design/language_server.md` §5 D). Taken in order, each `// error:` marker must be part of the message of the error at the same position in the order the compiler reports them, and there must be no other errors, both in text and under `--diagnostics json`. `imported/` holds a module that `imports.k` imports, which is not a fixture of its own. |
| `lsp/` | Language-server fixtures driven by `lsp_protocol.py` over the protocol, not compiled as programs. `basics.k` declares queries and expected answers in `// lsp:` lines and imports `helper.k`. `complete.k` ends with `p.` to test completion. `recovery.k` has errors in two functions; `// lsp: error` lines specify their locations, and queries use the code checked so far. `broken_decls.k` has errors inside a struct, an enum, and functions, plus an unresolved import. `exemplar.k` tests queries on uncalled generic functions using exemplar checks (`docs/design/language_server.md` §11). `roots_lib.k` contains an error and is opened and closed alongside its importers, `roots_app.k` and `roots_app2.k`. `source_index.k` tests globals whose initializers omit defaults or expand a `const for`, a generic function matching a `const for` arm list, and calls containing commas in literals and comments. `two_a.k` and `two_b.k` import `two_shared.k`; only the second instantiates its generic function. `ufcs_ns.k` makes UFCS calls on a namespaced type from the global namespace, one of which matches no overload. `ns_alias.k` names a namespace's declarations through an alias (`namespace g = geo;`). `pools.k` declares a root struct and uses a `slot_pool` and a `slice_pool`, whose generic functions taking the pool first must be offered as members. `encodings.k` puts names and an error after multibyte characters, for the position-encoding checks. `builtins.k` checks hover, definition, rename refusal, signature help (including after errors and on optional-array UFCS calls), completions, semantic tokens, and inlay hints on builtin functions and array properties. |
| `expected/` | Shared output and runtime-diagnostic expectations. |
| `run_tests.py` | The Python test runner. |
| `toolchain_selection.py` | Which compiler the runners use (`find_klang` in `scripts/toolchain.py`). An `--exe` path is used as given, made absolute, even when there are other compilers in `build/`. Without `--exe`, the runners use the first of `build/Release/`, `build/RelWithDebInfo/`, `build/` itself (for a single-configuration generator) and `build/Debug/`, so that a routine run uses an optimized compiler and an assertion build has to be chosen with `--exe`. If there is no compiler in any of these, or the `--exe` path does not exist, the run stops rather than using another compiler. A unittest, run by the main runner. |
| `core_unit_test.c` | Pure-C11 unit tests for host/compiler helpers, path normalization, diagnostic encoding, and bootstrap invariants; compiled and run via CTest. |
| `runtime_unit_test.c` | Pure-C11 unit tests for data stacks, tasks, worker threads, shared `kqueue`/`epoll` OS reactor, and terminal TTY primitives; compiled and run via CTest. |
| `resource_paths.py` | Unicode source and C output paths, JIT entry-source resource roots, native executable roots with separate and standalone runtimes, relocation, and unchanged working-directory file access. Called by the main runner. |
| `cli_paths.py` | Tests command-line and import paths. `-o` may target a directory that does not yet exist, for generated C or a `k build` executable. Package sources may be `"."` or `".."`, and an `--include` path may start with a separator. An unresolved import must report the searched locations. Other cases pass a directory as the source or to `embed_file`, and run a compiler without a source tree beside it, which must find the standard library it was configured with and report that `--gen-runtime-header` finds no runtime sources. Called by the main runner. |
| `extern_types.py` | One imported extern interface and C adapter with unused and partially used functions: slice, reference-pointee and return types are available to the header at O0/O2 through native C and TinyCC, with no implementation needed for an unused extern. Called by the main runner. |
| `extern_dylib.py` | An extern block bound from a shared library that the test builds. Every parameter shape goes through the runtime's binding, with the library opened by a spelling relative to the resource directory and by a bare name on the loader's path, both under the JIT (with no C toolchain available) and in a built program. The generated C is the same across compiles and binds only the members that are called. A missing library or symbol is a runtime error naming the spelling tried, and unused members need neither. A package declaring both kinds of extern builds its native part only for a program that calls its static one. The sidecar's `dylibs` lists map a name to the spelling each platform opens, with the program's mapping taking precedence over a package's, and a malformed entry or a name that no extern block declares is refused. Called by the main runner. |
| `runtime_cache.py`, `runtime_cache_cc.c` | Concurrent projects share a completed runtime object. A failed compile leaves diagnostics and retry succeeds. The report accounts for distinct cache groups, pruning skips an object while the linker holds it, and an evicted object rebuilds offline. A controlled C compiler exercises both driver flag styles in debug and release configurations. Called by the main runner. |
| `native_toolchain.py` | A CMake interface package, runtime and program use one toolchain. Cache paths with and without spaces also exercise response-file arguments, using MinGW GCC on Windows when available. Called by the main runner. |
| `native_cache.py` | When several programs that use one package with C are built for the first time at once, that C is compiled only once. The other builds wait on the lock of the package's build directory and link the objects the first build made; the controlled C compiler of `runtime_cache_cc.c` checks that those objects are complete. A warm build compiles nothing. Both driver flag styles are tested. Called by the main runner. |
| `native_rebuild.py` | Tests when native code is rebuilt. Editing a program's C triggers rebuilding for `k build` and `k run`; naming the program by another path does not. Adding an extern fn without changing C rebuilds the JIT library. Other cases cover two C files with the same name in different directories, `--debug` and release builds side by side, and extern fns omitted from a library's symbol table. CMake tests cover reconfiguration after `cmake_options` changes, an undefined `cmake_target` reported during configuration, and a C++ target. Generated CMake files must keep their timestamps when unchanged, and a program's own CMake target must work regardless of how the program is named. Called by the main runner. |
| `native_builder.py` | C compiled on its own appends to a K builder: a `u8[>..]&` parameter arrives as `klang.h`'s `k_rref`, and `k_bld_append` adds bytes to it, from a program's sidecar C and from a CMake package's target, built by `k build` and run in-process by `k run`. Called by the main runner. |
| `runtime_io.py` | A program built by `k build`, and run by `k run` where the JIT runs, reads piped stdin: `read_stdin` gets every byte, a `\r\n` and a Ctrl-Z among them, which Windows' text mode would translate and stop at, and `read_line` into a builder already ending in a `\r` keeps that `\r`, and returns a line holding a NUL byte and a 70,000-byte line whole. `read_stdin(out, max)` appends at most `max` bytes a call, across its 64 KB buffer too, and reads nothing for a `max` of 0. On POSIX, `write_file_atomic` over a file keeps its permissions. Called by the main runner. |
| `commit_limit.py` | Windows only: a program running in a job object that limits its processes to committing 100 MB grows a data stack past that limit. The error must say that it is out of memory committing a data stack, not that the stack overran its reservation. Called by the main runner. |
| `huge_pages.py` | Linux only: the first 2 MB of each data stack region is marked for no transparent huge pages (`nh` in `/proc/<pid>/smaps`), so that a stack holding a few bytes commits a page rather than a huge one. Called by the main runner. |
| `exit_race.py` | The main program and eight workers write to stderr and call `exit(7)` at once, with the output redirected. Each of 20 runs of the program built by `k build` must end with that exit code, even though on Windows two exits running the C library's teardown at the same time can crash it. Called by the main runner. |

Positive fixtures are discovered one level below `test/`; nested import helpers
run through their entry programs. `k_in_k/` is handled separately as one
bootstrap program, rather than discovering its modules as standalone fixtures.
Keep fixture stems unique across categories,
since expectations and generated build artifacts use those names. The runner
rejects duplicate names.

## WASI command target

Run the WebAssembly integration tests with a WASI SDK compiler and Wasmtime.

```sh
python3 test/wasi.py --k build/k --clang /path/to/wasi-sdk/bin/clang \
  --wasmtime /path/to/wasmtime --native-cc /path/to/native/clang
```

The test builds command modules, checks default and explicit output paths,
and runs the artifacts. It verifies 32-bit layouts, closure environments,
task cancellation, preopened file operations, and a reference that survives
array growth. A real `cmath2` package checks scalar calls and packed slices
with 32-bit data pointers. The test alternates native and WASI builds in one
fresh `K_HOME`, checks their distinct object formats, confirms warm-cache
reuse and C-source invalidation, and checks that a failed final link preserves
the previous executable. `--native-cc` is optional when `cc`, `clang` or `cl`
is on `PATH`. It also checks that data-stack overflow fails before writing
beyond capacity.
[WASM design](design/wasm.md#wasi-command-target)

## Configurations and backends

| Configuration | Purpose |
|---|---|
| Debug K compiler; K `-O0` / native C `-O0` versus K `-O2` / native C `-O2` | Compare actual unoptimized and optimized executables, including native optimizer effects; check output against the existing fixtures. |
| K `-O2`, native C `-O2`, `K_DEBUG=1`, selected fixtures | Exercise checked arithmetic/conversions and critical runtime paths with optimization enabled. Selection is `codegen_exec.k` plus files with `runtime-debug` on their first line. |
| Additional Clang C build of `codegen_exec.k`, native `-O1`, release/debug runtime; Clang builds of `simd_versions.k`, `stdlib_base64.k` and `simd_mul_add.k`, native `-O2`, with `K_SIMD=2`, `1` and `0`; Clang builds of `vec_elemwise.k` with `K_VEC=1` and `0` | Keep a second C-front-end check on the central codegen coverage file without repeating the whole suite for every backend. The `simd` functions' versions (spec §7.12) exist only where clang builds for x86-64: their C must contain every version, and at each level the C may be built for, the program must print what the baseline prints. `mul_add` is the exception. Run with `modes`, `simd_mul_add` reports the rounding of each kind of call: a plain function (once on arm64, twice on x86-64), and in a `simd` function a direct call, an `inline fn` helper, a plain helper and a function value. A direct call and a function value round once in the AVX2 and AVX-512 versions on a CPU with AVX2 and FMA; the helpers do too where K inlines them, and at K `-O0`, which inlines nothing, they round as the plain function does. The C is generated at both levels. The runner asks the operating system whether the CPU has them, and accepts either rounding where it can't ask. |
| K `-O0` and `-O2` through the in-process TinyCC backend, plus `K_DEBUG=1` on the same selected fixtures, over every test and every sample | Check the generated C against a third, very different C implementation, and check that a program behaves the same whichever backend builds it. |
| One Linux Clang ASan/UBSan job | Instrument the C++ compiler, generated C, selected debug-runtime cases, all samples and the direct runtime tests (`runtime_threads_lifecycle.c`, `runtime_trim_memory.c`). |
| K-in-K bootstrap, both profiles | Build stage 1 with the real compiler, stage 2 with stage 1, and stage 3 with stage 2. Build all three executables, compare stage-2/stage-3 C, and run two self-checks in stage 2 while stage 3 is emitted and built (the fixed point makes stage 2 the same compiler as stage 3). The baseline profile requires the same self-compiled C across host/native O0 and O2 and across JIT/native execution; the sanitize profile instruments every native stage. |

Run just the bootstrap with
`python test/run_tests.py --k-in-k-only --exe <klang> --cc native`.
The usual `--profile`, `--no-jit`, and `--nocgen` options apply. With no native
C compiler, it still checks the source and, when available, self-compiles through
the JIT, but reports the native chain as skipped. Sources and the exact stage
contract are in [k_in_k/README.md](../test/k_in_k/README.md);
artifacts and logs go in `build/gen/<profile>/k_in_k/O<level>/`.

The sanitizer job builds K with
`-O1 -g -fsanitize=address,undefined -fno-omit-frame-pointer -fno-sanitize-recover=all`,
then runs `python test/run_tests.py --exe <instrumented-klang> --profile sanitize --cc clang`.
Generated C uses native `-O1`, with UBSan's alignment check included for packed
accesses as well as for the C++ compiler. ASan observes C allocations, but does not
know logical object boundaries inside K's custom virtual-memory arenas.

Generated C is built as `k -o` writes it, against the separate runtime
(`docs/implementation.md` §7). `KlangRuntime` (`scripts/toolchain.py`) has
the compiler under test write the runtime's C (`--emit-runtime`) once per
run. It compiles that C once per toolchain configuration (compiler,
optimization level, defines and extra flags, so the sanitize profile's
runtime is instrumented as well) into `build/gen/runtime/`, or for the
samples into their own directory. `CC.compile(..., runtime=...)` then links
that object with each program built this way. Stages 2 and 3 of the
bootstrap contain their own runtime and link none. Every TinyCC run compiles
the single-unit form, which `--standalone` writes; the benchmarks build that
form too.

The direct `test/threads/runtime_threads_lifecycle.c` regression checks allocations,
mappings and Windows handles across worker churn, including unjoined workers,
concurrent/repeated waits, children outliving their parents and contained
workers that abort; and that `k_rt_stop` ends the main program with every
allocation and mapping released and the fault handling restored, after
which a program starts and ends again. The `host_exit` task builds
`test/threads/host_exit.k` for its C host, `host_exit.c`, which starts,
uses and ends the program three times over, each round over fresh globals
and queues, and once ends it while a worker still runs, which is a runtime
error. The direct `test/runtime/runtime_trim_memory.c` test
checks that releasing unused data-stack memory decommits the pages on
Windows and drops them from the resident set on Linux and macOS, while
keeping live partial pages and other stacks. It also checks that discarded
pages are zeroed, that Windows growth recommits through the fault handler
behind a commit mark that each trim moves, and that macOS growth needs no
runtime-handled faults, before or after a trim. Both run in both
profiles. The normal suite also checks
user-visible worker error diagnostics.

The direct `test/runtime/runtime_tasks_lifecycle.c` regression checks bounded
round-robin driving, callback re-entry, completion and error, cancellation
before start, and shutdown while foreign operations still hold resources.
The `runtime_task_readiness.c` regression injects completion at the arm
and wait boundaries, checks that parked tasks leave room for cooperative
peers, verifies external shutdown and drain, and exercises the original
foreign task descriptor layout.
The extern-library fixture exercises the same driver through an owning K
closure, with a deterministic completion callback. The native Cordis test
checks that a retired provider remains callable until the task drains.

The `gfx/` tests exercise the gfx package under `packages/gfx`.
They always parse, typecheck and generate C. When the
compiler includes the gfx layer (configured with the package,
`K_BUILTIN_LIBS`), `k build` links the tests against it and they run
at -O0 and -O2 and through TinyCC. They render headless into textures and
read back only pixel-aligned results, so their output is the same on every
backend and GPU. A machine with no GPU device (where the program prints
`gfx: no GPU device`) reports them as skipped, as does a compiler without
the layer. Linux CI runs them on Mesa's lavapipe. The runners set
`K_GFX_HEADLESS=1`, so no test or sample opens a window. The hidden
`--compile-shader` flag is tested on `gfx/probe.frag` and
`gfx/probe_badset.frag` in every compiler, with or without the layer
([Additional compiler checks](#additional-compiler-checks)).

The `physics/` tests exercise the package under `packages/physics`. They always
generate C. When the compiler was configured with the package
(`K_BUILTIN_LIBS`), `k build` links them and they run at -O0 and
-O2 and through TinyCC. Box3D is deterministic across platforms and worker
counts, so the tests print rounded physics results and compare them exactly.
Together they call every function of the layer.

The `ui/` tests exercise the ui module of the gfx package (its `docs/ui.md`)
in the same way. `k build` links the ui layer, and for the test that
renders through gfx, the gfx layer too. A test needs the layers of its own
category and of every module it imports, and is skipped where one of them is
not built into the compiler. The tests drive a context with their own input
and print what comes back and what was drawn; `ui_render` draws through
headless gfx and reads back pixels only where the ui drew solid color.
Together they call every function of the layer.

Each package's own `test/api_check.py` compares the functions, structs, and
constants in its modules with their C headers. This catches
interface mismatches that can compile successfully on both sides. It also
rejects a struct the layer passes by value that TinyCC would pass differently
from the C compilers on System V x86-64: a struct of at most 16 bytes that
has a misaligned field, or that has only floats in one eightbyte and
integers in the other.

Run `packages/gfx/test/window/run_window_test.py` on a machine with a
display and a GPU. It uses `scripts/toolchain.py` in this repository,
with `K_REPO` available to select another K checkout. It runs the
showcase `gfx_showcase.k` with a window, both in-process and built by
every C toolchain found, on each GPU driver of the platform. It checks what
the program reports about its own readbacks, and decodes the screenshots the
program saves (under the package's `build/gfx-window/`) to check them for
detail and compare them across runs.

The TinyCC runs are skipped under the sanitizers, because there the program
runs uninstrumented inside an instrumented compiler and still holds its
runtime allocations when that compiler exits. A test the backend cannot run
yet is reported as a skip, not a failure: either because the compiler
refuses the program (`JIT mode does not support`) or because the test's
first line says `no-jit`. Prefer portable assertions to skipping a backend;
the math tests allow small rounding differences in transcendental results.
See `docs/design/jit_backend.md` for the backend's remaining limitations and
possible solutions.

## Expected output and diagnostics

An explicitly requested compiler must exist; CI does not silently skip it.
Every runnable fixture requires an `expected/<name>.out`, including an empty
file when the program should be silent. Expected aborts additionally require
`.aborts` and a nonempty `.stderr` containing the expected runtime diagnostic
substrings. Sanitizer reports fail even when a program was expected to abort.
Resource-bound fixtures can set a limit in their first line, such as
`// runtime-define: K_MAX_STACKS=1`. The runner passes it as a `-D` to
every compile: the compiler checks `K_MAX_STACKS` against the program's
static stack count, and the generated C takes care of the rest. Fixtures
that use this:

* `append_destination_storage.k` detects temporary result stacks that
  output-only comparisons would miss.
* `cycle_scratch_locals.k` shows that a recursion's scratch locals use
  the same few stacks at every level.
* `discarded_resizable_results.k` shrinks each stack's reservation
  (`K_STACK_RESERVE`) so that its loops overflow a stack unless every
  discarded result is released. `guard_flat_storage.k` does the same for
  what a guard's condition, its else and the rest of its block use on the
  data stacks (the rest of the block is emitted without braces of its own).
  `continue_restores.k` and `large_fixed_exits.k` do the same for
  the watermarks that a `continue`, a `break` and a `return ... from`
  restore.
* `thread_cap.k` shrinks the address space budget (`K_STACK_BUDGET`)
  so that `hardware_threads()` reports its minimum of one wherever it runs.
* `stack_stats.k` has its program report its stack use
  (`K_STACK_STATS`), which is checked through
  `expected/stack_stats.stderr`.

`cycle_static_stacks.k` runs the shapes that a call into a recursive
cycle allows (§7.8); the `errors_tc/cycle_temporary_*`,
`cycle_construction_*` and `cycle_result_*` fixtures are the rejected
shapes. Codegen fails with an internal error if any program holds a data
stack across such a call. The runner also checks the shape, but not the
counts, of the `--stacks` report of `thread_cap.k` and
`cycle_scratch_locals.k`. For `thread_spawn_discarded.k`, whose
worker holds no regions, it checks that the report gives no thread cap. A
fixture expecting a debug-only abort sets `K_DEBUG=1` the same way, which
makes every run of it a debug build: `cast_abort_location.k` and
`overflow_abort_location.k` check the location that a failing check
reports, and `thread_contained.k` checks that the debug checks end only
the contained worker.

Parser/resolver errors live in `test/errors/`; semantic errors live in
`test/errors_tc/` and must get past parsing and resolution (`parsed ok`)
before they fail. Each source declares one or
more `// error: <diagnostic substring>` lines. The compiler must exit with 1,
and every marker must occur in one of these: diagnostic headers,
`in const for` expansion context lines, the instantiation chain's `in fn`
lines (without their ` instantiated from <path>:<line>` part), or the
reasons on overload candidates' lines. Echoed source does not count. The
compiler continues past the errors it can recover from, so a fixture may
print more errors than it declares; `test/errors_tc/recovery/` holds the
fixtures that declare all of their errors, in order (see the table above).
In a marker, use the specific rejection reason and relevant types/roots;
omit source paths, line numbers and specification section numbers.
`errors_tc/function_value_chain.k` names a block's file, line and column
on purpose, because what it checks is how the chain names a block. These
inline assertions replace the old compiler-error `.stderr` files.

A fixture declares the warnings its `--check` prints in the same way, with
one `// warning: <message substring>` line per warning; a positive fixture
that declares none must print none. Markers and warning lines are paired one
to one, and each marker must be part of the message of a different warning
line. So a warning printed twice fails the fixture, just as a missing or an
undeclared warning does (a warning is printed once for its node as written
in the source, `docs/implementation.md` §3.12). Two `&`s on one line that
produce the same warning print two identical lines and need two markers, as
`r6` in `branch_reference_copies.k` does. The order of the markers does
not matter. Without line numbers, a marker could not say where a warning is,
and warnings print in the order in which checking reaches their nodes: a
callee's body at its first call, a loop's or a construct's once its checks
settle, and redundant casts by line after the whole program. A change to the
checker may rearrange that order without changing what a program is told.
The warnings of a rejection test are checked only if it declares some:
checking stops at its error, so which warnings are printed first depends on
how far checking got. For example, `cycle_local_store.k` warns about its
recursive call's `&local` before the error that the call reveals, at the
store on the line above.

## Additional compiler checks

The runner checks more than exit status and runtime output:

| Check | Contract |
|---|---|
| `lexer_tokens.k` | Exact token stream, including keyword classification, decoded literals and longest-match punctuation. |
| Every positive K fixture | Successful parse, successful initial dump, identical dump/reparse/dump, and typechecking with exactly the warnings it declares, unless its first line contains `parse-only`. Parsing also resolves type names; dumping alone does not. |
| First-line `dump-runtime` | Compile and execute the dumped source against the original output. `control_expression_dump.k` uses this to check grouping semantics, which a stable dump alone cannot establish. |
| Every fixture with `// bce:elide` or `// bce:keep` | Run `-O1 --check --bce-test`, including expected-abort regressions. Native/JIT O0 and O2 runs independently check behavior. |
| `gfx_err_shader_syntax.k`, `gfx_err_shader_part.k` | Besides their markers, the error is reported at the program's line holding the offending GLSL. |
| `gfx/probe.frag`, `gfx/probe_badset.frag` | `k --compile-shader`, the shader compiler that every compiler has, with or without the gfx layer. `probe.frag` compiles, including its `#include` of `probe_common.glsl`, and reports its one sampler and its 32-byte uniform block. `probe_badset.frag`, which has a sampler outside the set that SDL_GPU gives a fragment shader's textures, is rejected with the rule it broke. |
| Generated `call_chain.k`, `call_chain_too_deep.k` (`build/gen/<profile>/`) | A compile-time call path through 2000 distinct functions passes the check at `-O0` and runs through TinyCC. At `-O2`, where the inliner may fold its single-use functions into one body only 64 C blocks deep at a time, it builds with the native C compiler and runs (`docs/implementation.md` §4). A path through 6000 functions, each calling the next from 32 blocks deep, is rejected as too deep for the compiler's stack instead of overflowing it (§3.1). |
| Generated `guard_runs.k` (`build/gen/<profile>/`) | 300 guards in a row, in a function's body and in a loop's body, build with the native C compiler and run at `-O0` and `-O2`: the rest of the block after a guard whose else leaves the block opens no C block (`docs/implementation.md` §6.2). This matters because MSVC stops at 128 nesting levels and clang at 256. A chain of 200 single-use functions, each calling the next behind four guards, folds at `-O2` into bodies 64 blocks deep, which would nest past both limits if the inliner's count left out blocks codegen opens (§4). |
| `loop_shapes.k` at O1 | Read the generated C: every `shape_` function has the restated loop it is named for, marked by codegen's `/* loop shape: ... */` comment, and no `keep_` function has one (`docs/implementation.md` §6.12). Its runs check that each restated loop computes what a reference loop does. |
| `member_parameters.k` at O1 | Read the generated C: `walk`, which takes two slices and a `T[>..]&`, has each as two scalar C parameters (data pointer and count, header pointer and stack; spec C.3, `ParamFields`). Its runs pass slices, builders and pool references through calls, a recursion, a case-function dispatch, nested functions' free variables, a `simd` function, a `format` overload and an exported wrapper. |
| `member_stores.k` at O1 | Read the generated C: `store_links` stores to fields reached through references that cannot be rebound, with no index on the way, as C member stores rather than through a pointer taken first (`StableDest`). Its runs check the stores, and check that when the right side rebinds the reference, the store still goes to the destination named before the right side ran (`evaluation_order.k` has a right side writing the destination itself). |
| `merged_specs.k` at O0 | Read `--specs` and the generated C: each function but `main` and `triple` is specialized twice, for a slice rooted at a global and at a local, and has one C function (`docs/implementation.md` §6.15): a plain function calling `triple`, which is specialized once, two calling each other, a long-distance return target, a target inside another that passes the outer one's returns on, a `simd` function and an element-run twin; `mapped`, given two blocks whose C differs in a constant, keeps two, and `ignore` and `discard`, two functions whose C is the same (which it checks), keep one each. Three targets are caught, every number thrown is one of theirs, and only their channels are declared. Its runs check that the redirected calls and the renumbered returns land where they did. |
| `optimize.k` at O0/O1/O2 | Inspect named tail-recursion bodies in `--specs`: supported integer accumulator and plain recursion become loops, including a list walk that hands on a node read through its parameter. Modulo, floating-point reassociation, nonlocal-return frames, returns inside nested loops and a reference to a local passed down keep their self calls. Mixed operators retain the ineligible call. Leading locals prevent base-case inlining from consuming these cases first. The `gb_` functions count the copies of their first statement: guarded base-case inlining copies the body once per self-call site where the test compares unassigned parameters, including self-calls written with UFCS, but not where the test reads a global or a node, does arithmetic, or reads an assigned parameter. A u64 above i64.max that the optimizer creates (here, the starting accumulator of a fold and of `tre_and`) dumps as that unsigned value. |
| `optimize.k` at O1, its C | `il_pair`, an `inline fn` returning two values, stays a call in K but is declared `K_INLINE` in the C, for the C compiler to inline (spec §7.13). `il_plain`, a copy of `il_big` without the keyword, is not. |
| `docs/reference.md` | Every ```` ```klang ```` block of the language reference compiles (as written, or wrapped in a `main`), a block marked `// error` fails, no block warns, and where the JIT runs, each complete program prints what the block after it shows. `scripts/check_doc_examples.py` does the work in a process of its own, as the samples' runner does, writing the blocks under `build/gen/<profile>/doc_examples/`; its docstring has the markers a document uses for a block that is only a fragment or is compiled without being run. Run it by hand on any document: `python scripts/check_doc_examples.py docs/reference.md --run -v`. |
| The command line (`driver_verbs` in `run_tests.py`) | The verbs against the flags they stand for: `k run` (where the JIT runs) prints what the program does, `k check` only checks it, and `k run -o` is refused; `k version` and `k --version` print the compiler's version and the runtime's 12 hex digits; a word that is not a command, an option or a file is an unknown command, named with the command it is close to; `--color always` and `CLICOLOR_FORCE` color an error and its caret, and output that is not a terminal, or `NO_COLOR`, has none; `k check` prints nothing on success, and with `--stats` its `typechecked ok` line; every shell's completion script names the commands and their options, bash's (where there is bash) completes a command, an option and a `.k` file, and zsh's parses (where there is zsh); `k help --man` holds every command's help, and groff (where there is one) reads it without a warning; a `--stack-reserve` under 64 KB is refused. For the help: `k --help` names the commands but not the hidden flags; together, `k <command> --help` for run, build, check, fetch, format, toolchain, version, lsp and completion, `k help c` and `k help internals` name every option that `src/k/cli_main.k` reads except the hidden shader ones; `k help build` names `--dry-run`; an unknown topic is refused; and no file, or `k build` with none, prints the usage. `k toolchain --json` finds a C compiler wherever the runner found one, escapes a tab in `K_HOME`, and does not mistake a directory named `git` on PATH for git; with no C compiler anywhere, `k toolchain` names every one it looked for; and `k build --cc` naming a file that is not a program says why it cannot start it. Where there is a C compiler, `k build` builds an executable that runs, and `--dry-run` prints what it would run without building one. |
| `doc_comments.py` | `k --dump-docs` prints the documentation comments of a program's declarations, fields and variants: the run of `//` lines directly above each one, without its indentation. A blank line, a block comment or any token ends a run, a comment after code does not start one, and a banner followed by a blank line belongs to nothing. The program still checks and roundtrips. |
| `format.py` | `k format`: each golden case, formatted through standard input, prints the layout it expects and is a fixed point. The cases cover the spaces the parser's token roles decide (unary against binary operators, generic lists against comparisons, type suffixes, `as!`, `[>..<]`, ranges), trailing commas added where a list's closing bracket starts a line and not after an initializer list's `..`, an array's fill form, parentheses or a last match arm ending in `return` or a bare `break`, a run of declarations lined up in columns, indentation (tabs, continuations keeping their offset from the line they continue and going no further left than it, so that a chain broken after its operators stays lined up under its first operand, bracket-aligned lines moving with their bracket, the body of a wrapped header or condition, `})`), blank lines, `\r\n` and a byte order mark, trailing comments moved with their line and aligned runs kept aligned, block comments and a multi-line string moved with their line, and a table of statements after semicolons kept. The command line: a file rewritten in place, a formatted one left with its modification time, `--check` listing what is not formatted (exit 1) and writing nothing, the directory walk (`.k` files, sorted, no dot-directories or build trees unless named), a file that does not parse left as it is while the others are formatted (exit 2, which wins over `--check`'s 1), a read-only file refused, standard input with no files or `-`, wrong arguments, `--verify` and the help. A file's documentation comments come through as `--dump-docs` printed them. A second task, `format_sweep`, runs `k format --verify` over `samples/`, `stdlib/`, `bench/` and `test/`: every file must format, pass the formatter's own checks (the same tokens and comments, a comma added only before a closing bracket, a parse to the same dump and documentation) and come out the same when formatted again; the only files skipped as not parsing must be under `errors/` or `errors_tc/`, or be the four fixtures broken on purpose. |
| `lsp_protocol.py` | Drives `k lsp` over its protocol to check editor queries, diagnostics, edits, error recovery, root changes, and queries spanning multiple programs. See [Language server protocol checks](#language-server-protocol-checks) below. Before the first client's shutdown, `textDocument/formatting` of an unsaved document with `\r\n` line breaks returns edits that turn its text into what `k format -` prints and touch only the lines that change; a formatted document gets no edits, and one that does not parse, or one not open, null. An unsaved document with a lone surrogate followed by an escaped non-ASCII character gets its diagnostic at the UTF-16 column after both. |
| `packages_git.py` | Besides the fetches, `k check --offline` rejects a package not in the cache at its import, naming `k fetch`, without fetching, and accepts it once fetched. |
| `copy_elision.py` | Programs generated from fixed seeds, built from calls that take and return a fixed struct over 256 bytes (`PtrAbi`): a variable both an argument and the destination, written by a later argument, a function value or a reference during the call, handed on to a `var` parameter directly, through a parameter or through dispatch, a global or a variable at its only use, in loops and not, to callees kept as calls (`recursive`) and callees the inliner takes. Each prints the same at `-O0` and `-O2`, with the copies the code generator leaves out and with `--no-copy-elision`, which makes them all; built where there is a C compiler, else run by the JIT. `python test/copy_elision.py --seeds 0-499` runs a wider sweep and keeps the sources of programs that disagree; `--print SEED` prints one. |
| `diagnostics_json.py` | `k check --diagnostics json` prints an array with one object per error or warning, whose `text` is what text mode prints on stderr; the progress lines go to stderr instead of stdout. A lexer error is placed at its caret's column, one byte wide, and the errors after a `"""` string that the lexer rejected are placed at their own lines. A typecheck error's range covers the node it is reported at, and its instantiation chain's entries are placed at the calls they name. A warning has a range too. The text of a typecheck error and of a warning shows the source line with a `^~~` under that range. An import error covers the whole import. A `checkfree` function's kept checks are reported as several errors at once. An error with no place in the program has only its text. |

### Conditions an optimization relies on

Where the compiler leaves something out because nothing can tell -- a copy,
a check, a store -- each condition it checks for that should make a test
fail when it is left out. Before sending such a change, drop each condition
in turn (one line each), rebuild, and run the fixtures it concerns; a
condition no test then notices needs a case, and a case that turns out to
take another path than the one it was written for (another condition
deciding first) is not one. The comment at the condition names the case
that covers it, or says why none does: for the copies a fixed struct over
256 bytes takes, see `CodeGen::StableArg`, `MovableArg`, `ParamUnwritten`
and their neighbors in `codegen_calls.h`, with
`codegen/copy_elision_guards.k` and `copy_elision.py` above. A
condition whose loss only makes the optimization apply less often costs a
copy or a check, not a wrong value; only a check of the generated C, such
as `last_use_moves`, notices it.

### Language server protocol checks

`lsp_protocol.py` first runs `--probe`. A client in the runner then initializes
the server with `test/lsp/basics.k` as its entry file and the VS Code
extension's commands. It opens the file, waits for diagnostics (there should be
none), and sends the queries specified by its `// lsp:` lines. These check:

* Hover text; definitions at a position, in a file, or absent; document symbols;
  and signature help with the active parameter.
* Semantic token types at a position, including positions with no token; reference
  counts; and renames that either make the expected number of edits or are refused.
  Each rename edit must change only the name's leaf.
* Inlay hint text, position, and count per line. Defaults inserted by the checker
  must produce no hints. Folding ranges must cover the expected lines, and
  selection-range chains must contain the requested range and be nested.
* Code-lens positions and titles. An instantiation lens must have a count matching
  its data lines and the command that lists them. A "Run" lens must carry the
  file's URI; "not instantiated" must be a title alone.
* Completion labels that must be present or absent, and text an item's detail
  must hold. `complete.k` ends with `p.`, as source often does when an
  editor requests completion.
* Incoming and outgoing calls, including the function at the other end and the
  call lines. Uncalled functions must have no call results, and names that are
  not functions must have no call item.
* A workspace symbol from the imported `helper.k`.

The test also checks that analysis asks the client to refresh code lenses,
semantic tokens, and inlay hints. It then checks the following changes and
additional roots in order:

1. A burst of edits introduces an error and removes it. Diagnostics must reflect
   the latest text, and a change must cancel an interrupted analysis. The test then
   inserts a line at the top and immediately requests a hover at the shifted
   position. The answer must use the new text. An incremental edit (a range plus
   its fragment, as a client with incremental sync sends) inserts a comment line
   above the file: the hint below it must stand, shifted down a line.
2. `recovery.k` and `broken_decls.k` are opened as separate roots. Every
   error must be published, and queries must still receive answers. Document
   symbols requested immediately after opening `recovery.k` must come from its
   analysis, rather than return an empty result.
3. `source_index.k` checks that global initializers are indexed as written,
   even though the checker rewrites them in place. Bindings in `const for` arms
   must resolve, and signature help must ignore commas in literals and comments.
   `ufcs_ns.k` checks that signature help, and hover and definitions on a
   resolved call and on one that matches no overload, find a UFCS call's
   functions in the namespace of its receiver's type, not the global ones.
   `ns_alias.k` checks that hover, definition, references and rename on a
   name spelled through a namespace alias (`g::norm` for `geo::norm`) find
   its declaration and edit only its leaf, and that completion after `g::`
   offers the aliased namespace's names.
4. `errors_tc/recovery/inside_braces.k` checks errors inside struct-literal and
   match braces. They must appear at their source locations, with no extra errors.
5. `exemplar.k` and `errors_tc/recovery/exemplar_unchecked.k` check queries
   on uncalled generic functions through their exemplars. In the second file,
   those bodies must produce no diagnostics even though no binding could make them
   correct. Its only error is in main, as reported by `k check`.
6. Roots are opened, closed, and edited. After a request runs the due analyses,
   the test checks the last diagnostics published for each file. It opens
   `roots_lib.k`, which contains an error, alone and then alongside its
   importer `roots_app.k`. Closing that importer must leave hover and document
   symbols available again. Next it opens both `roots_app.k` and
   `roots_app2.k` as importers, then edits the first to stop importing the
   library. The library's error must appear at every step, only once when both
   roots import it. Separately, `helper.k` stays open while `basics.k`
   closes and ceases to be an entry file. The helper's hover must then use its own
   root analysis.

The first server shuts down cleanly. A second client starts with `two_a.k`
and `two_b.k` as entry files. It renames a function in their shared import,
`two_shared.k`, then requests references and incoming calls. Results must
include both programs, with each location listed once. They must also include
callers of a function reached only by the second program's instantiation of a
generic function. The second server then shuts down.

Last, one client per offer of `general.positionEncodings` (none, `utf-16`,
`utf-32`, `utf-8` first, `utf-8` last) opens `encodings.k`, whose names
follow é, ∑ and 🦆. The initialize result must name `utf-8` exactly when it was
offered, and `utf-16` otherwise. In that encoding, the error at `missing`, the
definition, hover and references of `total`, and its semantic token must all be
at the columns the checks compute from the text. Under UTF-8, a hover at a byte
inside 🦆 must find no name.

Run `test/lsp_sweep.py` by hand; it is separate from the main runner. It
measures `k lsp` robustness and latency across every sample, the
k_in_k bootstrap, every stdlib module, and all positive, `errors/`, and
`errors_tc/` fixtures.

For each program, it opens a separate root and waits for diagnostics. At every
identifier start and after every `.`, it requests hover, definition, completion,
and signature help, plus incoming and outgoing calls for any function named
there. It requests semantic tokens, symbols, folding, inlay hints, and code
lenses once per program. It then makes ten random one-character edits in a burst
and waits for diagnostics. After restoring the text, it checks that diagnostics
match the initial ones.

The sweep fails if the server exits, returns an error, takes over 2 s for a
request, or stops responding. It prints the slowest files and requests.
`--quick` checks a handful of files in a second or two. The baseline is in
`docs/design/language_server.md` §12.

## Fixture audit

A fixture is load-bearing when some regression would fail it and nothing
else. Two fixtures with similar diagnostics are not necessarily duplicates:
they can exercise different expression visitors, specialization/cache states,
root propagation, or generated layouts. Whole-program globals and call graphs
are also part of many regressions, so combining two fixtures can change the
property under test.

The October 2026 audit measured this. It ran the suite with a compiler built
with clang's `-fsanitize-coverage=trace-pc-guard` and with an instrumented
runtime object, and recorded, for every fixture, the compiler edges its runs
hit and the runtime lines its programs ran. Coverage was counted only toward
fixtures that would notice the same regression:

* a positive fixture's coverage toward other positive fixtures (a rejection
  does not notice the checker refusing a good program);
* a bce-annotated fixture's coverage in `bce.h` toward other annotated
  fixtures;
* a rejection's coverage in the checker's files toward other rejections of
  the same rule (a program accepted by mistake goes unnoticed by positive
  fixtures and by other rules' rejections).

No fixture's coverage was fully contained in that of any single other fixture.
Even when coverage overlaps, a fixture may catch a failure that others miss. A
fixture covered entirely by the rest of its class was therefore removed only if
all of these conditions held:

* Named fixtures checked the same behavior through the same construct.

* It had not been added later as a regression test for a bug those fixtures
  missed.

* It checked nothing that coverage alone cannot show, such as an expected
  runtime diagnostic, an integer width or extreme value, a `K_DEBUG` check, or
  output text.

A second review challenged every proposed removal. All removals together also
had to preserve each class's coverage.

This removed 153 `errors_tc/` fixtures and two positive ones. Most of the
removed `errors_tc/` fixtures tested a shrink, store or provenance rule
reached through the same construct as a sibling. The two positive ones were
`threads/thread_spawn_bound.k`, whose generic thread_fn bindings
`thread_spawn_modules.k` spawns through the same generics with checked
output, and `typing/fill_counts.k`, whose computed fill counts
`named_const_readonly_refs.k`, `appended_literals.k` and
`const_name_scopes.k` build and print. Nearly every positive candidate
stayed: most abort with a diagnostic that no other fixture's `.stderr` pins,
or pin values, types or output that run the same compiler edges. Small
fixtures on one subject were merged. Each original fixture became a function
of its own, called in the original order, and the expected output is their
outputs concatenated:

| Fixture | Merged from |
|---|---|
| `codegen/adt_field_tags.k` | `variable_adt_field_tag.k`, `resizable_adt_tail_tag.k` |
| `codegen/relative_optional_null.k` | `relative_null_tests.k`, `relative_optional_targets.k` |
| `codegen/named_result_destinations.k` | `named_result_bytes.k`, `named_result_exclusions.k`, `inlined_named_result_tail.k` |
| `lifetimes/shrink_operand_values.k` | `shrink_owned_copies.k`, `shrink_fresh_receivers.k`, `shrink_argument_values.k` |
| `lifetimes/break_value_roots.k` | `break_value_provenance.k`, `break_value_holder_contents.k` |
| `storage/relative_default_values.k` | `relative_defaults.k`, `relative_default_fields.k` |
| `storage/serialize_image_checks.k` | `serialize_canonical.k`, `serialize_offset_overflow.k` |
| `syntax/extern_block_dump.k` | `extern_block.k`, `extern_block_escapes.k` |
| `optimizer/basecase_aliased_guards.k` | `basecase_reference_alias.k`, `basecase_slice_alias.k` |
| `optimizer/tail_reference_params.k` | `tail_reference_rebind.k`, `tail_reference_read.k` |
| `runtime/float_text_digits.k` | `float_text_f64.k`, `float_text_shortest.k` |
| `runtime/float_conversions_unchecked.k` | `f32_casts_unchecked.k`, `f64_conversions_unchecked.k` |
| `typing/variable_size_literals.k` | `variable_element_literals.k`, `variable_literal_equality.k` |
| `typing/nested_fn_assignments.k` | `nested_fn_exits_assigned.k`, `nested_fn_reused_assigns.k` |
| `typing/type_aliases.k` | `alias_nominal_recursion.k`, `variant_aliases.k` |
| `typing/dispatch_result_no_reference.k` | `dispatch_result_diverging_case.k`, `dispatch_result_null_case.k` |
| `typing/constant_widths.k` | `constant_extents.k`, `constant_shift_wrap.k` |

The audit also compared each rejection's comment with the error it reports.
Where a later rule caught a fixture first, the fixture was changed to reach
the rule it names. Where its old program was the only test of the path it
did reach, that program was kept as a separate fixture named for that path.
For example, the `growshrink_reach_*` fixtures hold a second root, so that
the caller's storage only bounds what they store, beside the
`growshrink_exact_*` ones, whose holders' contents are known exactly;
`index_type_let_array.k` and `index_type_fixed_array.k` pin the two
halves of the index-type array rule; and the `fnval_*` fixtures are named
for the function-value rule they reach. Markers that any rejection of their
kind would match (`cannot clear`, `read-only`, a type name) were replaced by
the specific message. Markers may also match the instantiation chain's frames
and an overload candidate's reason, which some fixtures exist to pin.

The small `return_from_cycle.k` remains beside `return_from_cached_call.k`:
the former checks replay through a recursion back edge without an additional
cached-call path, which could otherwise mask a missing propagation step.

CI uses four jobs to cover these configurations without testing every
combination of platform, sanitizer, optimization level, and runtime mode.
Benchmarks run separately from CI.

## Formal verification & verified stdlib CI gates

In addition to compiler and runtime tests, CI enforces four formal verification suites:

| Suite | Command | What it verifies |
|---|---|---|
| **Verifier E2E (`diff_backends.py`)** | `python3 test/diff_backends.py <k>` | 24 sections covering V1–V20 contracts (`requires`/`ensures`, `nowrap`, loops + early returns + `for`/`while` Zero-TCB Houdini, inductive `recursive fn`, nested `struct invariant`, payload `enum`, `T&?`, multi-return, `as!`, sub-slices, builtin finite-float `Real`, dynamic containers & SoA slices, variable shifts/bitwise, `--freeze`, `--sarif`, `--proof-cert`, `--verify-cert`, `--emit-smt2`, `--dir`, `--emit-bmc`) across both `--solver builtin` and optional `--solver z3`. |
| **Claims & `__restrict` audit** | `python3 test/claims_and_restrict.py <k>` | Audits `k claims --json`, `--fail-on-assumed-ffi`, and C `__restrict` emission on `requires distinct(...)`. |
| **Verified Core Stdlib Gate** | `python3 test/stdlib_verify_gate.py <k>` (`stdlib_verify_gate_test` CTest) | Verifies all **40 formally verified core stdlib modules** (158 `SMT-Verified` obligations locked in `test/stdlib_verify.lock`) on K's zero-dependency builtin solver. |
| **Compiler Meta-Proofs** | `python3 verification/verify_all.py` | Runs **36 Z3 SMT2 soundness theorems + 28 planted mutants** (`verification/bce_and_restrict.smt2`) and **TLA+ / TLC** (`verification/ClaimsCacheProtocol.tla`, 6 invariants, `queue=0`, 3/3 planted mutants caught including `CertBindsAllSpecs` and `VerifyCertDetectsTampering`). |

## Source-based coverage and 99% gate

The repository enforces real, uninflated `>= 99.0%` line coverage across all
eight subsystems (`S1`–`S8`) with an exemption cap of `< 0.5%` on
`K_UNREACHABLE` / `LCOV_EXCL_*` annotations:

| Subsystem | Scope | Primary suites |
|---|---|---|
| `S1:compiler_core` | `src/` pure-C11 compiler host & JIT glue (backing self-hosted `src/k/`) | `test/run_tests.py`, `test/core_unit_test.c`, `test/compiler_core_cov_test.py` |
| `S2:tools_lsp_dap` | `src/` LSP, DAP, formatter, builder, caches, packages, toolchain | `test/tools_coverage.py`, `test/dap_mock.py`, `test/lsp_coverage.py`, `test/lsp_protocol.py` |
| `S3:runtime` | `src/runtime/` JIT, native release/debug runtime, async tasks, threads, OS I/O | `test/runtime_unit_test.c`, `test/runtime/*.k`, `k build --coverage` |
| `S4:cordis` | `extensions/cordis/` pure-K graph resolver, host, TCP, CPython, QuickJS/TS, ONNX | `extensions/cordis/test/cordis_unit_test.k`, `cordis_*` CTests |
| `S5:stdlib_k` | `stdlib/*.k` mapped via `#line` from `k build --coverage` binaries | `test/stdlib/*.k`, `test/codegen/tensor_views.k` |
| `S6:packages` | `packages/{gfx,physics}/` owned C & `.k` wrappers | `test/packages_gfx_audio_test.c`, `test/packages_ui_phys_test.c`, `test/{audio,gfx,physics,ui}/*.k` |
| `S7:vscode_js` | All 5 files under `vscode/src/*.js` | `cd vscode && node --test --experimental-test-coverage --test-coverage-include='src/*.js' test/*.test.js` |
| `S8:scripts` | `scripts/*.py` (7 scripts) + `scripts/install.sh` | `python3 test/scripts_test.py --enforce-min 99.0` |

Configure an LLVM-instrumented build with `-DK_ENABLE_COVERAGE=ON`, collect
`.profraw` profiles under `<build>/prof/`, and summarize or enforce gates with
`scripts/coverage_report.py`:

```sh
cmake -S . -B build-cov -G Ninja -DCMAKE_BUILD_TYPE=Debug \
  -DK_ENABLE_COVERAGE=ON -DK_BUILTIN_LIBS=all -DK_BUILD_LSP_TESTS=ON \
  -DK_ENABLE_CORDIS=ON -DK_BUILD_CORDIS_TESTS=ON \
  -DK_BUILD_CORDIS_SOURCE=ON -DK_BUILD_CORDIS_PYTHON=ON -DK_BUILD_CORDIS_TYPESCRIPT=ON
cmake --build build-cov --parallel

python3 scripts/coverage_report.py --build-dir build-cov --vscode \
  --lcov-out build-cov/merged.lcov --json-out build-cov/summary.json \
  --enforce-min 99.0 --enforce-per-subsystem 99.0
```

`.github/workflows/coverage.yml` runs instrumented collection on macOS, Linux,
Windows, and WASI (`wasm32-wasip1`), merges all four LCOV files by per-line
union (`scripts/coverage_report.py --merge-lcov ...`), and enforces the
`>= 99.0%` per-subsystem gate and `< 0.5%` exemption ceiling.
