# K development roadmap

K targets systems tools, hosted services, and native applications. The
release priorities are compiler correctness, reproducible builds, and
bounded network I/O. [Architecture](architecture.md)

## Design principles

- The checker proves ownership, lifetime and bounds properties. Tasks, files,
  sockets and external buffers retain their storage until completion or cancellation drain.
- Hosts declare access and resource budgets. Projects select Cordis providers
  through versioned ABIs and verified locks.
- Identical tracked inputs should reproduce the same artifact. Measure
  compilation, linking, execution and cache costs separately.

## Current implementation

| Area | Verified workflow | Next acceptance criterion |
| --- | --- | --- |
| Compiler and tools | Self-hosted compiler, C backend, TinyCC, LSP and DAP | Deep call and expression fixtures pass across platforms. Coverage maps back to compiler and tool sources in K. |
| Releases and dependencies | Reproducible core archive, offline package cache and native package builds | Clean installs, invalidation and cache reuse are checked in isolated workspaces. |
| Resource ownership | Checked closures, async tasks, C handles and callbacks | Success, errors and cancellation drain resources with consistent results across backends. |
| Cordis | Locked diagnostics, source transforms, bounded TCP streams and queue policies | Active readers drain on their original generation while new connections use a replacement. |
| Targets | Native C, TinyCC, WASI Preview 1 and the experimental Apple Silicon backend | Expand backend equivalence checks and publish supported language subsets. |

## Execution priorities

<a id="next-mergeable-changes"></a>

1. Fix compiler and host ABI regressions. Instrument the self-hosted K code with source mappings.
2. Measure cold and incremental builds and peak memory with pinned inputs. Compare the same program across applicable backends.
3. Load-test network I/O, cancellation latency and queue backpressure. Record thread counts, memory use and tail latency.

### Verification commands

From the repository root on macOS or Linux, configure a Debug build and run
the baseline and documentation checks. The baseline runner includes the
scoped C fixture and the positive and negative language fixtures. CI uses
the appropriate executable path for each platform.

```sh
cmake -S . -B build -DCMAKE_BUILD_TYPE=Debug -DK_BUILD_LSP_TESTS=ON
cmake --build build --config Debug
ctest --test-dir build -C Debug -R '^(lsp_|cordis_)' --output-on-failure
python3 test/run_tests.py --exe build/k --profile baseline --cc native --require-clang
python3 docs/site/build.py --out build/site --check
```

Use the release recipes to reproduce core compiler archives
with their pinned inputs. A new language feature should add
a running fixture and a failing fixture for each new lifetime rule. Cover
parser round trips, source diagnostics and native/JIT parity through the
normal entry points. Run the Linux sanitizer profile for changes that can
affect memory ownership or ABI layout.
[macOS release recipe](testing.md#rebuilding-core-and-bundled-releases)

### Performance and disk budgets

- Record the initial download, bytes installed for the core, bytes installed
  per optional provider, dependency store, per-project output and build cache
  separately. Include the required C toolchain and SDK on the K side and the
  required Rust toolchain on the other side. List shared system prerequisites
  separately. Measure clean and warm builds for one project and for multiple
  projects sharing inputs. Use the measured baseline to set a size budget for
  each profile and check that concurrent builds and pruning preserve live
  artifacts.
- Measure cold startup, cold and warm builds, application throughput and
  tail latency, and peak RSS. Record the platform, pins, optimization
  flags, inputs, expected output and individual samples. Keep native
  runtime measurements and compile-plus-JIT measurements in separate series.
  Use `bench/run_bench.py paired` to save individual runs and alternate the
  candidate and reference on the same host when measuring a change.
  [Paired benchmark recipe](testing.md#paired-k-and-rust-benchmark)
- Evaluate the 1.10 native throughput target using the geometric mean of
  `Rust time / K time` over a predeclared workload set. Cover numeric
  kernels, parsing, data structures and end-to-end I/O. Require identical
  outputs and equivalent resource and safety contracts. Track idiomatic
  implementations and matched algorithms separately. Reserve one workload
  per family for validation after tuning. For each optimization, profile the
  cost, measure the change against the prior K build, then rerun the Rust
  comparison and held-out workloads. Report per-workload ratios, confidence
  intervals and regressions. Repeat on the pinned host with reversed run
  order. Record a result as confirmed when the repeated measurements support
  a speedup of at least 1.10 after accounting for uncertainty. The historical
  report documents its own toolchains, samples and selection method.
  [Benchmark report](../bench/results.md)

The first frozen comparison on Apple M6 measured matched-score ratios of
1.092 (95% interval 1.011–1.187) and 1.053 (0.994–1.121) in the two starting
orders. The expression workload includes generation, parsing and
evaluation. It lagged in both runs. Both toolchains kept the executable on
warm builds. K spent roughly 2.4–2.5 times as long on the cold build in the
dependency-free suite.
[Paired benchmark recipe](testing.md#paired-k-and-rust-benchmark)

A compiler trace attributed most of the macOS cold build to compiling the
common native runtime object. The macOS package now supplies that object
for matching Apple Clang configurations. In an alternating comparison
across summation, expression parsing, graph traversal and log scanning,
the median fell from 605 ms to 145 ms. The runtime objects matched
byte-for-byte across the local and packaged builds.
[Native build and runtime cache](command_line.md#3-building-an-executable)

## Milestones

### 0 Reproducible baseline

Build two independent core archives from the same pinned inputs. Compare
digests, run samples from isolated installations, and report toolchain versions,
targets, and release costs.

### 1 First-class functions and asynchronous resource ownership

Verify resource cleanup across closure capture, async suspension, C callbacks
and fault injection. Test compiler diagnostic spans and backend equivalence.

### 2 Cordis and bounded host I/O

Replace versioned TCP stream and queue policy providers in a running host.
Verify backpressure and cancellation at capacity. Check that failed activation
preserves the active service graph and that retired readers drain successfully.

## Release criteria

- **Safety and correctness.** Run positive and negative tests for ownership,
  runtime bounds, C ABI layout, backend parity, and asynchronous teardown.
  Exercise cancellation, failed replacement, resource exhaustion, and cache
  invalidation on the normal host entry points.
- **Adoption.** Advance each supported target when the reference workload runs
  on a fresh installation with documented dependencies. Report compatibility
  by verified workload and platform.
- **Cost.** Compare initial download, installed bytes, deduplicated dependency
  and cache usage, cold and incremental build times, and runtime memory. Use
  content-addressed reuse and cache pruning to control growth. Set budgets
  against the measured baseline for each distribution profile.
- **Compatibility.** Version the language specification, diagnostic schema,
  component ABI, and adapter contracts. Publish tested host and runtime
  combinations. Test that upgrades reject unsupported component versions
  before they activate and preserve locked builds when inputs match.

## Path to Enterprise GA (v1.0)

As of `v0.8.5` (+ Enterprise GA M10 on `main`), K is in **Pre-GA / RC**
readiness for controlled internal production workloads: 3-stage bit-identical
pure-K self-hosting, **153** zero-dependency pure-K stdlib modules, ASan+UBSan
and WASI CI, 100% coverage gates, Z3 + TLC formal verification, LSP/DAP/KStudio
support, and bilingual documentation with an inline K code editor sandbox.

To declare general **v1.0 Enterprise GA**, five remaining gates must be closed
with reproducible evidence:

| Gate | Area | Required deliverables | Exit criteria |
| --- | --- | --- | --- |
| **GA-1** | Production database & middleware wire drivers | Pure-K PostgreSQL v3 (SCRAM-SHA-256, TLS upgrade, prepared statements, transactions), MySQL, Redis (RESP3 + pipelining/pub-sub), and Kafka clients wired into `stdlib/sql.k` and `stdlib/context.k`. | End-to-end integration and failover suites pass against live server containers on Linux and macOS with bounded memory, timeout/cancellation cleanup, and 100% line coverage. |
| **GA-2** | Cryptography & TLS security audit and interop | Constant-time / side-channel verification of pure-K crypto primitives, independent third-party security audit, full TLS 1.3 / X.509 / CRL / OCSP interop matrix against OpenSSL, BoringSSL, and Go `crypto/tls`, plus full platform root-store integration. | Zero high/critical audit findings; automated cross-implementation TLS/PKI handshake, mTLS, and revocation matrix green on every CI run. |
| **GA-3** | Production profiling, diagnostics & fuzzing | Continuous CPU and memory profiler (`pprof` / flamegraph output), live async task and lock-contention dump, crash/core-dump symbolication, and continuous coverage-guided fuzzing for compiler frontend, parsers, and wire decoders. | Zero unresolved crashes/leaks under sustained fuzzing; live production service profiles and symbolicated crash traces verified on Linux and macOS. |
| **GA-4** | `v1.0` API/ABI freeze & LTS policy | Freeze K 1.0 language grammar, core stdlib APIs, `k.kcl` manifest schema, and C FFI ABI; publish SemVer 1.0 compatibility guarantees, deprecation windows, and LTS security-patch lifecycle. | Compatibility test suite enforces zero breaking changes across minor releases; formal `v1.0.0` specification and LTS schedule published. |
| **GA-5** | Supply-chain security & multi-platform soak | Enterprise private package registry/mirror support, signed release and package artifacts, automated SBOM generation, and 7×24 multi-platform (Linux / macOS / Windows) production soak and fault-injection drills. | Reproducible signed releases with SBOM verification pass offline air-gapped install; 7×24 soak tests show bounded RSS, zero leaks, and clean recovery under fault injection. |

### Target cadence

- **`v0.9.0-rc` (Internal & Kense-stack production readiness):** Ship M10 (`stdlib/sql.k`, `stdlib/crypto/pkcs8.k`, async TLS 1.3 `stdlib/http/server.k`), complete **GA-1** PostgreSQL + Redis pure-K wire drivers, and land the **GA-2** cross-implementation TLS interoperability test matrix.
- **`v1.0.0` (Enterprise GA):** Sign off all five gates (**GA-1** through **GA-5**) with published audit, soak, and compatibility evidence.
