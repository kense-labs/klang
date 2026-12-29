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
[Changelog](CHANGELOG.md) · [Roadmap](docs/roadmap.md) · [LTS Policy](docs/LTS.md) · [Security Audit Brief](docs/security_audit_brief.md)

K is a **100% self-hosted**, memory-safe systems programming language with
checked reference lifetimes, address-stable data stacks, zero GC pauses, and
explicit control over storage. K compiles to native executables (via C11 or an
experimental pure-K native machine-code backend for Apple Silicon ARM64,
Linux ARM64, Linux x86_64, and Windows x86_64, plus single-file `--embed` assets
and opt-in `--target ape` Fat binaries), WASI WebAssembly modules, and in-process
TinyCC JIT. Its command-line tool is `k`, and source files use `.k`.

The long-term goal is to make K a first choice for operating system
components, cloud services, and high-assurance systems infrastructure—from
zero-OpenSSL TLS 1.3 control planes and network/storage services to freestanding
targets.

## Quick Start

<a id="run-a-program"></a>
Install the latest `SHA256SUMS` + Cosign-verified release (`v0.9.5` on macOS, Linux, or Windows):

```sh
# macOS / Linux (Windows PowerShell: irm https://raw.githubusercontent.com/kense-labs/klang/main/scripts/install.ps1 | iex)
curl -fsSL https://raw.githubusercontent.com/kense-labs/klang/main/scripts/install.sh | sh
```

Save this as `hello.k` (small scripts can also run top-level statements and `await` directly without `fn main()`):

```klang
import std;

fn main() {
    let numbers: i64[4] = [1, 2, 3, 4];
    print(numbers.map() { it * it });
}
```

Check, run in-process via TinyCC JIT, or compile a native executable:

```sh
k check hello.k
k verify hello.k              # zero-dependency built-in mathematical contract prover
k run hello.k                 # [1, 4, 9, 16] (in-process TinyCC JIT)
k build -o hello hello.k
./hello                       # [1, 4, 9, 16] (native binary)
```

Scaffold, inspect contracts, test (parallel, snapshots & doc tests), and format a project (`k.kcl` declares dependencies, capability ceilings, and `k task` recipes):

```sh
k new myapp --ai && cd myapp              # Vibe-Native scaffold (AGENTS.md, k.kcl, contracts, tests)
k api .                                   # deterministic .ki contract summary (--check for API drift)
k fix . --dry-run                         # auto-heal compiler diagnostics (let->var, typos, imports, ?, fails, needs)
k mcp --workspace .                       # built-in pure-K stdio MCP server (9 tools + warm LSP cache)
k run && k test -j auto --doc && k format --check .
```

See [Install options](#install-a-release) (`mise`, `--profile core`, manual archives), [More programs](samples/README.md), and [K project manifests](docs/design/kcl-dependencies.md).

## At a Glance (`v0.9.5` Verified Metrics)

| Metric | K (`v0.9.5`, `-O3 --lto --cpu=native`) | Extreme Rust (`rustc 1.98.1`, `lto=fat`, `cgu=1`, `panic=abort`, `cpu=native`) | Advantage |
| :--- | ---: | ---: | :--- |
| **Paired Runtime (10 workloads / 20 sizes, Apple M6)** | **20/20** (`--first k`) · **19/20** (`--first rust`, **0 slower**) | Baseline (`1.000×`) | **`1.240×`** overall (`1.125×` matched, **`1.867×`** idiomatic, **`1.408×`** `sexp-owned`) |
| **3-Platform Runtime (macOS / Linux / Windows)** | 16 workloads · 48 platform cells | Original / Optimal Safe Rust | **48/48** faster vs original (`1.03×–4.53×`); **41/48** faster, **0/48** slower vs optimal |
| **Peak Memory (RSS, 20 paired cases)** | Lower on **20/20** (`124.6 MB` on `sexp-owned`) | `324.8 MB` on `sexp-owned` | Up to **`2.61×` less RAM** |
| **Executable Size (median, 20 cases)** | **`55.0 KB`** (`54.6–55.4 KB`) | `398.7 KB` (`397.4–418.1 KB`) | **`7.2×–7.6×` smaller** |
| **Cold Release Build (`-O3 --lto`, median)** | **`503 ms`** (`474–538 ms`) | `1,251 ms` (`1,227–1,291 ms`) | **`2.4×–2.6×` faster** |
| **Toolchain Install Footprint** | **`8.61 MB`** | `1,818.4 MB` | **`211×` smaller** |
| **Formal Verification** | **13,243** selfhost + **502** stdlib builtin SMT · **61 Z3** + **20 TLA+** + **CBMC 6.11** | — | **0 errors**, **0 deadlocks**, **0 `--cross-check` disagreements**, **100% cover**, **81/81+ mutants killed** |
| **4-OS Merged Source Coverage (`S1..S8`)** | **`100.00%`** LLVM (`62,648/62,648`) · **`100.00%`** `S7` · **`100.00%`** `S8` | — | **100% CI gate** (`256` tracked files, **0 missed lines**) · **`0.010%`** exemptions |

## Why K

- **100% Pure-K Self-Hosted Core (Zero C++)**: The entire compiler, CLI, LSP (`k lsp`), DAP (`k dap`), package/task runner (`k.kcl`, `k task`), and optional Cordis microkernel (`extensions/cordis/`) are written in K and verified by an **8-shard 3-stage byte-for-byte fixed point** (`bootstrap/k_selfhost_{common.h,h,00..07.c}` == Stage-1 == Stage-2), backed by only **5 pure-C11 host files (1,648 LOC)** with no C++ compiler needed for the core.
- **Predictable Memory Safety Without GC Pauses**: Growable values live on address-stable virtual-memory data stacks with guard-gap non-leap checks (`k_stack_check_large`) and rewind deterministically at scope exit. Compile-time lifetime checking (incl. LIFO `defer` shrink & exclusive `errdefer` ownership), bounds-check elimination (BCE), non-null `TY_REF` sentinel returns, and `defer` / `errdefer` / `using` deliver C-level storage control with zero implicit heap escapes.
- **Faster Than Extreme Rust — Verified Head-to-Head & Across 3 OSes**: Beats maximum-optimization Rust (`opt-level=3`, `lto="fat"`, `codegen-units=1`, `panic="abort"`, `-C target-cpu=native`) across paired workloads (**`1.240×`** overall under `--first k`, **`1.227×`** under `--first rust`; **`1.125×`** matched, **`1.867×`** idiomatic, **`1.408×`** `sexp-owned`), with **7.2× smaller** binaries, **2.5× faster** cold builds, and lower peak RSS on **20/20** cases.
- **Zero-Dependency Native Mathematical Formal Verification (`k verify` & `k claims`)**: Ships a built-in pure-K theorem prover (`--solver builtin`, optional `--solver z3`, and fail-closed differential `--cross-check` + `--stats`) directly inside `k` — no external solver install required. Supports progressive safety qualifiers (`checkfree`, `abortfree`, `total`, `nowrap`, `default abortfree;`, `default nowrap;`, `may_abort`), `requires`/`ensures`/`struct invariant` (including nested scalar structs & float struct invariants), inductive `while`/`for` `invariant`/`decreases` (with early `return`/`break`/`continue`, LIFO `defer`, `guard`, value blocks, and Zero-TCB Template Houdini synthesis for both `for` and `while` loops), sound well-founded `recursive fn` + `decreases`, 2-variable nested quantifiers & binary-search exact-absence + `swap` array-frame proofs, pure-K zero-dependency finite-float (`f64`/`f32`) verification with McCormick bilinear envelopes + smoothstep SOS + Kalman gain/variance contraction, scaled-ratio integer division & native `min`/`max`/`abs`/`clamp` + exact `~x` complement, growable `T[>..]` & bounded `T[..N]` containers, fixed-size array struct fields & SoA scalar-struct slices (`Point[:]`), variable shifts & non-negative bitwise range axioms + 64-variable Omega-test FM solver, flow-sensitive nullable `T&?` null-safety, multi-return contracts (`result_0..result_7`), exact wrapping `as!`, sub-slices (`xs[lo..hi]`), payload `enum` ADTs & `match`, composite struct/enum `==`/`!=`, erased `spec fn`/`forall`/`exists`/`old`/`distinct`/`ghost`, statically proven race-free `par for` (emitting OpenMP/Clang/GCC pragmas), 3-phase `Vacuous`/`Weak-Spec`/`SMT-Verified` fail-closed proofs, `--freeze` escape-hatch lock, `--emit-repro`/`--replay`, rich `--sarif` 2.1.0 with `codeFlows` witness traces, `--proof-cert` + offline cryptographic `--verify-cert`, reproducible `--emit-smt2` audit export, `--dir` batch verification, and C11 `--emit-bmc` CBMC harness export. See [Native Formal Verification](docs/formal_verification.md) and [Soundness Record](docs/SOUNDNESS_RECORD.md).
- **Formally Verified & Literal 100.00% 4-OS Coverage Gate**: Concurrency primitives (`Condvar`-backed `Once`/`WaitGroup`/`Semaphore`/writer-fair `RwLock` via `SyncPrimitives` & `ContextAndPool`), cascading `Context` cancellation trees & bounded `http.pool`, reactor FD-reuse ABA freedom (`IoReactorFdReuse`), Cordis stream wakeups/lifecycle (`CordisTcpStream`), foreign-task quiesce-before-free (`ForeignTaskQuiesce`), compiler passes (`??` ownership, mixed-width folding, C-ABI alignment, BCE wrap-free & `BCE_INF` soundness), data-stack guard checks, UB-free relative-offset encoding, 64×64→128 wide arithmetic, UTC calendar bijection, constant-time 4-way HW AES-CTR/GHASH/U256/low-S, FIPS 186-5 P-256 keygen, RFC 5280/6125 X.509v3 `KeyUsage`/`EKU`/critical extensions, fail-closed TLS 1.3 validation & $2^{24}$ limits, Wave 11–16 parser/B-Tree/PRNG/TZif/streaming-JSON/W3C `traceparent` bounds, and dynamic `task_scope` memory safety are formally checked with **TLA+**, **Z3**, and **CBMC** (**81/81** planted mutants killed, **100%** CBMC cover), alongside **TSan / ASan+UBSan+LSan** and a literal **`100.00%`** merged 4-OS line-coverage gate across all tracked `S1..S8` subsystems (**0 missed lines**, **100%** `75/75` spec citations).
- **Checked Error Sets, Static Capabilities, Refinement Aliases, Parallel Builds & Vibe-Native AI Toolchain (`v0.9.5`)**: Write checked error sets (`fails { E1, E2 }`, `fail`, postfix `?` with subset-to-superset widening, `catch`, `??`, and sound `errdefer` error-path unwinding across sync/`async`/native/SMT), static typed capabilities (`needs { Fs, Net, Clock, ... }`, `default needs`, per-package `k.kcl` `capabilities` ceilings with `cap_budget_exceeded`, `k claims --json`, `k query caps`), `f"..."` string interpolation, `match` arm guards (`pat if cond`) & inclusive `lo..=hi` range patterns, byte-slice `match` (`"POST ", ..rest`, `[0x16, 0x03, ver, ..body]` with `checkfree` BCE & `builtin+z3` `--cross-check` parity), contextual `readonly` struct/field encapsulation (`readonly_violation`), zero-macro `@derive(Eq, Json, Debug, Hash, SqlRow, Default)`, and zero-overhead refinement aliases (`type Port = u16 where self >= 1 && self <= 65535;`). Build large projects faster with sharded multi-core `k build --split-c <N> [-j N|auto]` and incremental content-addressed `.o`/`.obj` shard caching (plus `4.6×–6.9×` faster `k check`/`k lsp`/`k verify` and zero-TLS `K_GL`). Built-in `.k/store/v1` canonical definition hashing powers modular `builtin-v6` proof caching, a zero-dependency pure-K **`k mcp`** stdio JSON-RPC 2.0 server (9 AI tools + warm in-memory LSP cache), **`k fix`** cascading auto-heal CLI (`let`→`var`, unique typos, missing stdlib imports, `?`/`fails`/`needs`, `recursive`, explicit/redundant `as T`), AI-actionable `k verify --json` `"hint"` repair guidance, structured `k test --json` `"diff"` (`testing::expect_eq_str`), **`k new --ai`** Vibe-Native scaffolding (`AGENTS.md` + `k.kcl` + verified starter contracts), `k api` (deterministic `.ki` contract interface summaries & `--check` drift gate), `k ide` (stateless headless LSP `outline`/`def`/`refs`/`hover`/`symbols`), `k query`, LSP `textDocument/codeAction`, parallel `k test -j auto`, `k test --coverage`, `k test --affected`, inline snapshot testing (`testing::expect_snapshot` + `k test -u/--update`), executable doc tests (`k test --doc`), property-based `fn prop_*` with choice-stream shrinking (`--seed`/`--replay`), transparent thread-inheritable `provide` DI across all 6 hermetic capabilities (`Fs`, `Clock`, `Env`, `Rand`, `Net`, `Console`) with deterministic virtual async scheduling, and single-file `--embed <dir>` + opt-in `--target ape` — alongside Enterprise GA supply-chain security (`k sbom`, CycloneDX 1.5 + Cosign OIDC, Ed25519 `k update --verify-sig` & `k publish --sign-key`, `k symbolize`, `scripts/ga_audit_bundle.py`, and Tier-1 v1.0 compatibility lock in [LTS.md](docs/LTS.md)).
- **Batteries-Included Zero-Dependency Pure-K Stdlib (210 Modules, 100 Formally Verified) & OS Reactor**: Ships a single-thread shared OS event-loop reactor (`kqueue`/`epoll`) with lock-free $O(1)$ directed Wakers, wakeable `sync::CancelToken`, zero-latency OS `Condvar`-backed `sync::{Condvar,Once,WaitGroup,Semaphore,RwLock}`, `sync.{lease,crdt,raft_log,gcra,backoff}`, and structured `context` (cascading cancellation, deadlines, W3C `traceparent`); core ergonomics (`io`, `fmt` with exact IEEE-754 `parse_f64`, `fs`, `fsm`, `embed` single-file assets, `verify.model` pure-K BFS finite-state model checker, `testing` with `ShrinkTape`/snapshots/hermetic fakes, `rand`, cross-platform `time.tz`); native TLS 1.2/1.3 & SSRF-hardened streaming HTTP/HTTPS client (`http.client` with `http::Loopback`), bounded Keep-Alive connection pool (`http.pool`), and smuggling-hardened `http.server` (`http.{router,cookie,headers,health,idempotency,webhook,mime,sse,cache,etag,problem,signature,cors,h2}`); pure-K RFC 8446 TLS 1.3 (X25519 + constant-time NIST P-256 ECDHE, `HelloRetryRequest`, wire OCSP Stapling, OS system root CA loader, CRL/OCSP revocation policy, mTLS), RFC 6960 OCSP (`crypto.ocsp`), RFC 7636 OAuth2 PKCE (`security.oauth2`), 64-perm bitmask RBAC (`security.rbac`), zero-leak secret buffers & key rotation (`security.secret`), Zero-Trust ABAC (`security.policy`), SLSA Ed25519 attestation (`security.attest`), and constant-time cryptography (`aes256`, `xchacha20`, `ed25519`, `x25519`, `blake3`, `blake2b`, `sha3`, `sha256` HW-accelerated, `argon2`, `scrypt`, `hkdf`, `otp`, `jwt`); native compression & archives (`compress.{gzip,lz4,columnar,rle,huffman}`, `archive.{tar,zip}`); rich encodings (`json`/`json.{pointer,stream,patch}`/`encoding.{json_schema,netstring}`, `toml`, `yaml`, `xml`, `ini`, `dotenv`, `cbor`, `msgpack`, `protobuf`, `asn1`, `pem`, `base32`/`base58`/`bech32`/`z85`/`qp`/`leb128`/`punycode`/`ulid`/`html`); networking & storage engines (`net.{ip,cidr,dns,ws,mac,resp,redis,pgwire,pg,mysql,pool_mgr,mqtt,amqp,kafka,socks5,stomp}` incl. PG `COPY IN/OUT` & Redis Cluster/Sentinel, `storage.{wal,lsm,btree_page,cuckoo,kv_store}`); data structures & scientific math (`collections`, `collections.{btree,bloom,trie,ringbuf,graph,union_find,hll,fenwick,cms,interval,sparse_set,piece_table,consistent_hash,skip_list,rope,bitvec,treap,lru_k,dag}`, `heap`, `math.{checked,linalg,bigint,decimal,rational,complex,fft,geom2d,poly,interp,fixed,kalman}`, `stats`); and ops/text/diagnostics tooling (`cli`, `log`, `metrics`, `diag.{pprof,histogram,fuzz,audit,slo,sbom,span,watchdog}`, `rate`, `semver`, `path`, `url`, `uuid`, `time.duration`, `text.{glob,scanner,aho_corasick,diff,fuzzy,markdown,template,cron,table,wrap,unicode,case,shell}`, `os`, `sys`, `term`) — with **100 core modules** (**502 `SMT-Verified` obligations** across **142 target groups** + **61 Z3 soundness theorems** + **3 TLA+ specs**) continuously verified on K's builtin prover (`test/stdlib_verify_gate.py`, `verification/verify_all.py`).

## Benchmarks vs Extreme Rust

The [paired benchmark](bench/EVAL_SPEC.md#32-配对-k-vs-rust) used `--extreme-rust` and 7 measured interleaved pairs per size (Apple M6, `rustc 1.98.1`, `opt-level=3`, `lto="fat"`, `codegen-units=1`, `panic="abort"`, `-C target-cpu=native` vs `k build -O3 --lto --cpu=native`, both `--first k` and `--first rust` orders).

| Workload | Series | Size | K median | Extreme Rust median | Rust / K (`--first k`, 95% CI) | Rust / K (`--first rust`) | Peak RSS (K vs Rust) |
| :--- | :--- | ---: | ---: | ---: | ---: | ---: | ---: |
| `sum` | matched score | 16,000,000 | 24.51 ms | 31.17 ms | **`1.272×`** `[1.265, 1.280]` | **`1.279×`** | 62.8 vs 62.8 MB |
| `calc` | matched score | 400,000 | 85.15 ms | 88.14 ms | **`1.034×`** `[1.031, 1.038]` | **`1.040×`** | 1.75 vs 1.78 MB |
| `graph-csr` | matched score | 500,000 | 51.38 ms | 56.10 ms | **`1.094×`** `[1.078, 1.109]` | **`1.089×`** | 55.2 vs 55.3 MB |
| `logscan` | matched score | 2,000,000 | 9.41 ms | 10.64 ms | **`1.129×`** `[1.117, 1.139]` | **`1.140×`** | 17.8 vs 17.8 MB |
| `blur-rows` | matched holdout | 2,048 | 12.01 ms | 12.47 ms | **`1.026×`** `[0.989, 1.053]` | **`1.056×`** | **9.75 vs 17.39 MB** |
| `lru-open` | matched holdout | 8,000,000 | 106.33 ms | 109.21 ms | **`1.034×`** `[1.022, 1.047]` | **`1.018×`** | **33.0 vs 35.2 MB** |
| `file-copy` | matched holdout | 8 MiB | 1.97 ms | 2.04 ms | **`1.014×`** `[0.891, 1.141]` | `0.991×`* | 9.78 vs 9.80 MB |
| `respond-dto` | idiomatic score | 400,000 | 102.80 ms | 216.64 ms | **`2.105×`** `[2.097, 2.111]` | **`2.108×`** | **1.75 vs 2.00 MB** |
| `word-count` | idiomatic score | 4,000,000 | 116.37 ms | 198.22 ms | **`1.701×`** `[1.694, 1.708]` | **`1.637×`** | **105.8 vs 145.9 MB** |
| `sexp-owned` | idiomatic holdout | 100,000 | 310.31 ms | 418.91 ms | **`1.347×`** `[1.335, 1.361]` | **`1.387×`** | **124.6 vs 324.8 MB** |
| **Overall (20 sizes)** | **all workloads** | — | **20/20** (`--first k`) · **19/20** (`--first rust`) | Baseline | **`1.225×`** `[1.215, 1.236]` | **`1.224×`** `[1.214, 1.233]` | **Lower on 20/20** |

> \* `v0.7.0` updates the paired aggregate to **`1.240×`** `[1.223, 1.258]` (`--first k`) / **`1.227×`** `[1.211, 1.243]` (`--first rust`), with **matched score `1.125×` / `1.124×`**, **idiomatic score `1.867×` / `1.882×`**, and **idiomatic holdout (`sexp-owned`) `1.408×` / `1.395×`** (`0/20` statistically slower). Per-workload table rows above reflect the `v0.6.0` manifest baseline (`file-copy 8 MiB` `0.991×` `[0.916, 1.074]` is an I/O tie). Reproduction & methodology: [`verification/perf-v070/README.md`](https://github.com/kense-labs/klang/blob/main/verification/perf-v070/README.md) · [`verification/perf-v060/README.md`](https://github.com/kense-labs/klang/blob/main/verification/perf-v060/README.md) · 3-OS cross-platform report (macOS ARM64, Linux ARM64 GCC 15.2, Windows x64 Clang 22, 7,620 raw samples): [`verification/platforms/pure-k-e2e/README.md`](https://github.com/kense-labs/klang/blob/main/verification/platforms/pure-k-e2e/README.md).

## Formal Verification & 4-OS Coverage

### Formal Verification Proof Ledger

| Verification Layer | Engine & Artifacts | Scope & Verified Result |
| :--- | :--- | :--- |
| **Native Prover, Meta-Proofs & Verified Stdlib** | **Z3 SMT2 + TLA+ TLC + Builtin Prover** (`verification/verify_all.py`, `bce_and_restrict.smt2`, `ClaimsCacheProtocol.tla`, `SupplyChainInstall.tla`, `provide_det_async.tla`, `test/stdlib_verify_gate.py`) | **61 Z3 soundness theorems + 42+ planted mutants** (BCE, `restrict`, `par for`, loop Hoare & early-return, `defer`/`errdefer`/CPS/`guard`, 2-var nested quantifiers & binary-search absence, scaled-ratio div, symbolic `VN_MOD`, 4-quadrant signed `/` & `%`, `smoothstep` SOS / Kalman gain, `~x`, inductive recursion, `T&?`, multi-return/`as!`, sub-slices, `for`/`while` Zero-TCB Houdini, builtin finite-float & McCormick envelopes, growable/bounded containers & SoA slices, variable shifts/bitwise, Blood M1–M4 capabilities/refinements/errors, modular `fails`/`?`, byte-slice `match` prefix-UNSAT, offline `--verify-cert`, `--emit-smt2`, & `--cross-check`) + **3 TLA+ TLC specs** (`ClaimsCacheProtocol` 4/4 mutants, `SupplyChainInstall` 3/3 mutants, `provide_det_async` 6/6 mutants) + **`13,243` selfhost compiler obligations** (`4,626` functions, `37` `SMT-Verified`, `0` counterexamples/vacuous/unknown) + **210/210** standalone stdlib modules (**100** locked core modules / **502** `SMT-Verified` obligations across **142** target groups in `test/stdlib_verify.lock`); see [`docs/SOUNDNESS_RECORD.md`](docs/SOUNDNESS_RECORD.md) |
| **Concurrency & Runtime State Machines** | **TLA+ / TLC & Exhaustive BFS** (`specs/tla/*.tla`, 18 specs) | **0 errors, 0 deadlocks** across all 18 specs (`Blocking`, `ByteInterval`, `Channel`, `ContextAndPool` + `4/4` mutants, `CordisTcpStream` + `2/2` mutants, `DenseBatch`, `DenseLru`, `DirectAwait`, `DllFaultCleanup`, `ForeignTaskQuiesce` + `3/3` mutants, `IoReactor` + `5/5` mutants, `IoReactorFdReuse` + `2/2` mutants, `Mpmc`, `ResultStack`, `Spsc`, `SpscCached`, `SyncPrimitives` + `4/4` mutants, `WideRing`; **`20/20` TLA+ planted mutants killed**) |
| **Compiler Passes, Arithmetic, TLS & Stdlib** | **Z3 SMT2** (`verification/**/*.smt2`, 91 files / 352 checks) | **0 errors**: `m1_proofs.smt2` (`8/8` `unsat`, `8/8` mutants: writer-fair `RwLock`, `Semaphore` conservation, `context` deadline/ceiling, `http.pool` caps, 19-digit `parse_f64` BV64, W3C `traceparent`), `wave11_proofs.smt2` (`8/8`, `8/8` mutants), `v082_proofs.smt2` (`6/6`), `v081_proofs.smt2` (`6/6`), `v080_proofs.smt2` (`7/7`), `v071_proofs.smt2` (`6/6`), `v070_proofs.smt2` (`6/6`), plus `v060_proofs.smt2`, `mul_wide.smt2`, `utc_bijection.smt2` (`19/19` Z3 mutants) |
| **Bounded Model Checking + Mutants** | **CBMC 6.11** (`verify_v082.c`, `verify_v081.c`, `verify_v080.c`, `verify_v071.c`, `verify_v070.c`, `verify_v060.c`, `verify_v051.c`, `verify.c`) | **0 assertion failures** (`verify_v082.c` 10 properties, `22/22` = `100%` cover, `10/10` mutants; `verify_v081.c` `133/133`, `24/24` = `100%` cover, `10/10` mutants; `verify_v080.c` `146/146`, `4/4` mutants; `verify_v071.c` `31/31`, `4/4` mutants; `verify_v070.c` `94/94`, `4/4` mutants; plus `v060`/`v051`/`v050`); **`41/41` CBMC planted mutants killed** |
| **Sanitizers & Exhaustive Scheduling** | **TSan + ASan + UBSan + LSan** (`verify_scope_exhaustive.c`, `-Werror=align-mismatch`) | **1,554/1,554** exhaustive dynamic `task_scope` schedules (`1/1` mutant, 0 leaks, 0 UAF, exact concurrency cap); **0 data races, 0 alignment UB** on shared `kqueue`/`epoll` reactor + TLS 1.3 (**`81/81` total planted mutants killed**) |

Evidence: [`verification/ga-m1`](https://github.com/kense-labs/klang/blob/main/verification/ga-m1/README.md) · [`verification/stdlib-wave11`](https://github.com/kense-labs/klang/blob/main/verification/stdlib-wave11/README.md) · [`verification/perf-v082`](https://github.com/kense-labs/klang/blob/main/verification/perf-v082/README.md) · [`verification/perf-v081`](https://github.com/kense-labs/klang/blob/main/verification/perf-v081/README.md) · [`verification/perf-v080`](https://github.com/kense-labs/klang/blob/main/verification/perf-v080/README.md) · [`verification/perf-v071`](https://github.com/kense-labs/klang/blob/main/verification/perf-v071/README.md) · [`verification/perf-v070`](https://github.com/kense-labs/klang/blob/main/verification/perf-v070/README.md) · [`verification/perf-v060`](https://github.com/kense-labs/klang/blob/main/verification/perf-v060/README.md) · [`verification/hardening-v051`](https://github.com/kense-labs/klang/blob/main/verification/hardening-v051/README.md) · [`verification/stdlib-runtime-v050`](https://github.com/kense-labs/klang/blob/main/verification/stdlib-runtime-v050/README.md)

### Unified 4-OS Source Coverage Gate (Linux + macOS + Windows + WASI)

Exact merged metrics from `main` (`570aba5a`, `Coverage (100% Gate)` run [`51987411264`](https://github.com/kense-labs/klang/actions/runs/51987411264) — enforced at **100.0%** per subsystem):

| Subsystem | Scope | Covered / Total Lines | Line Coverage | Notes |
| :--- | :--- | ---: | ---: | :--- |
| **`S1:compiler_core`** | Pure-C11 compiler host & JIT glue | 377 / 377 | **`100.00%`** | **0** missed lines (4 files) |
| **`S2:tools_lsp_dap`** | Host I/O hooks & CLI/LSP/DAP bridge | 803 / 803 | **`100.00%`** | **0** missed lines (2 files) |
| **`S3:runtime`** | Stacks, tasks, threads, OS reactor, hermetic `provide`, gzip/TLS/SHA256 | 15,732 / 15,732 | **`100.00%`** | **0** missed lines across all 6 headers |
| **`S4:cordis`** | Optional pure-K microkernel extension | 3,248 / 3,248 | **`100.00%`** | **0** missed lines across all 12 modules |
| **`S5:stdlib_k`** | Pure-K stdlib (210 modules, 100 formally verified: `embed`, `verify.model`, `sql`, `http.*`, `net.*`, `storage.*`, `sync.*`, `collections.*`, `math.*`, `crypto.*`, `security.*`, `diag.*`, …) | 31,128 / 31,128 | **`100.00%`** | **207/207** tracked files at **`100.00%`** |
| **`S6:packages`** | Native `gfx`, `audio`, `ui`, `physics` packages | 11,360 / 11,360 | **`100.00%`** | **0** missed lines (25 files) |
| **Merged LLVM (`S1..S6`)** | **4-OS Union (256 tracked files)** | **62,648 / 62,648** | **`100.00%`** | **0 missed lines** · Exemption ratio **`0.010%`** (`4/40,582`, `< 0.500%` cap) |
| **`S7:vscode_js`** | VS Code extension (`node --test`) | — | **`100.00%`** | 5/5 JS files · `--test-coverage-lines=100` |
| **`S8:scripts`** | Release, coverage, doc & install scripts | — | **`100.00%`** | 8/8 scripts at **`100.00%`** (`--enforce-min 100.0`) |

> **Scope transparency**: `S1..S8` instruments the C11 host/JIT glue, runtime headers, pure-K stdlib, native packages, optional Cordis microkernel, VS Code extension, and tooling scripts (`scripts/coverage_report.py`). The pure-K self-hosted compiler sources under `src/k/` (~155k LOC) are not included in the `S1..S6` LLVM line-coverage denominator and are instead verified by the 8-shard 3-stage byte-for-byte self-hosting fixed point (`bootstrap/k_selfhost_{common.h,h,00..07.c}` == Stage-1 == Stage-2), Z3/CBMC pass proofs, and the full compiler/E2E test suite.

## Core architecture

[![K core architecture. The 100% pure-K self-hosted compiler drives native C/AArch64 builds, WASI command modules, and in-process TinyCC JIT, with an optional decoupled Cordis microkernel.](docs/diagrams/svg/core-architecture.svg)](docs/diagrams/svg/core-architecture.svg)

The compiler—**100% self-hosted in K** (`src/k/`) and bootstrapped via an 8-shard pure-C11 seed (`bootstrap/k_selfhost_{common.h,h,00..07.c}`) with a 3-stage byte-for-byte fixed point—owns K's syntax, types, lifetimes, and checked program representation. Native C builds (`--backend=c`, default, with optional parallel `--split-c <N>`), WASI command builds, opt-in Cosmopolitan Fat APE builds (`--target ape`), and TinyCC JIT share the checker and generated C; an experimental pure-K native machine-code backend (`k build --backend=native`) also targets `arm64-apple-darwin`, `aarch64-unknown-linux-gnu`, `x86_64-unknown-linux-gnu`, and `x86_64-pc-windows-msvc` directly with zero external C compiler or linker (now passing **42/42** sections in `test/diff_backends.py` and flagship samples `01_tour`, `06_functions`, `08_bignum`, `11_maze`, `19_vm`, `20_life`). The K runtime (`src/runtime/`) supplies data-stack storage, task frames, the shared `kqueue`/`epoll` OS reactor, thread-inheritable hermetic `provide` slots, worker threads, and C ABI hooks.

Default builds (`K_ENABLE_CORDIS=OFF`) are strictly pure K core (zero Cordis code or symbols, zero C++). [Cordis](docs/design/cordis_microkernel.md) is an optional **100% pure-K** microkernel extension in `extensions/cordis/`, decoupled via a dynamic C-ABI hook (`src/k/lsp_io.k`, enabled only with `-DK_ENABLE_CORDIS=ON`) or built standalone (`cmake -S extensions/cordis`).

[Architecture notes](docs/architecture.md) · [All 18 SVG diagrams](docs/diagrams.md) · [Cordis design](docs/design/cordis_microkernel.md) · [CHANGELOG](CHANGELOG.md)

<a id="module-architecture"></a>
<details>
<summary>Subsystem &amp; module architecture map (click to expand — 18 full SVGs in <code>docs/diagrams.md</code>)</summary>

| Subsystem | Implementation | Diagram | Docs |
| :--- | :--- | :--- | :--- |
| **Context & boundaries** | CLI, `k lsp`, WASI host, optional Cordis | [`context-map.svg`](docs/diagrams/svg/context-map.svg) | [Architecture](docs/architecture.md#domain-boundaries-in-the-code) |
| **Compiler front end** | `src/k/compiler/{program,lexer,parser,resolve}.k` | [`compiler-front-end.svg`](docs/diagrams/svg/compiler-front-end.svg) | [Front end](docs/implementation.md#2-front-end) |
| **Semantic analysis** | `src/k/compiler/tc_*.k` (generics, lifetimes, closures, async) | [`semantic-analysis.svg`](docs/diagrams/svg/semantic-analysis.svg) | [Typechecker](docs/implementation.md#3-the-typechecker) |
| **Optimizer, BCE & backends** | `src/k/compiler/{opt,bce,cg_*,native_*}.k` | [`c-backend.svg`](docs/diagrams/svg/c-backend.svg) · [`optimization-bce-pipeline.svg`](docs/diagrams/svg/optimization-bce-pipeline.svg) | [Pipeline](docs/implementation.md#1-pipeline) · [BCE](docs/implementation.md#5-bounds-check-elimination) |
| **Target runtime & OS reactor** | `src/runtime/runtime_{impl,tasks,threads,os,ext}.h` | [`target-runtime.svg`](docs/diagrams/svg/target-runtime.svg) · [`data-stacks-memory.svg`](docs/diagrams/svg/data-stacks-memory.svg) | [Runtime](docs/implementation.md#7-the-runtime) |
| **WebAssembly (WASI Preview 1)** | `k build --target wasm32-wasip1` | [`webassembly-target.svg`](docs/diagrams/svg/webassembly-target.svg) | [WASM design](docs/design/wasm.md#wasi-command-target) |
| **C interoperability** | `extern`, `extern ptr fn`, `export [raw] fn` | [`c-interop.svg`](docs/diagrams/svg/c-interop.svg) | [C handles](docs/reference.md#owning-c-handles) · [Dynamic externs](docs/design/dynamic_externs.md) |
| **CLI, builds, packages & DAP** | `src/k/{cli_main,cli_api,cli_ide,cli_fix,cli_mcp,cli_test,build,packages,project_tasks,dap}.k` | [`toolchain.svg`](docs/diagrams/svg/toolchain.svg) | [CLI](docs/command_line.md) · [Packages](docs/packages.md) · [DAP](docs/design/debugging.md) |
| **Language server (`k lsp`)** | `src/k/compiler/lsp_{server,workspace,analysis,features}.k` | [`language-server.svg`](docs/diagrams/svg/language-server.svg) | [Editors](docs/editors.md) · [LSP design](docs/design/language_server.md) |
| **Stdlib & native packages** | `stdlib/**/*.k` (210 pure-K modules, 100 verified) · `packages/` (`gfx`, `audio`, `ui`, `physics`) | [`libraries.svg`](docs/diagrams/svg/libraries.svg) | [Stdlib](docs/stdlib.md) · [Packages](docs/packages.md) |
| **Optional Cordis & guests** | `extensions/cordis/` (pure K: `k-cordis`, TCP, CPython/QuickJS/TS) | [`cordis.svg`](docs/diagrams/svg/cordis.svg) · [`guest-languages.svg`](docs/diagrams/svg/guest-languages.svg) · [`hosted-providers.svg`](docs/diagrams/svg/hosted-providers.svg) | [Cordis design](docs/design/cordis_microkernel.md) · [Embedded languages](docs/design/embedded_languages.md) |
| **Benchmarks vs Extreme Rust** | [`python3 bench/run_bench.py paired --help`](bench/EVAL_SPEC.md) | [`benchmark-architecture.svg`](docs/diagrams/svg/benchmark-architecture.svg) | [v0.7.0 report](https://github.com/kense-labs/klang/blob/main/verification/perf-v070/README.md) |

</details>

## Install a release

### Quick install (one-liner)

Without `--version`, the installers resolve the **latest** stable GitHub Release (`v0.9.5`), verify `SHA256SUMS` (plus optional Ed25519 `KLANG_VERIFY_PUBKEY` / Cosign OIDC bundles), install the complete runtime layout into `~/.klang/current` (`$HOME\.klang\current` on Windows), and add `k` to `PATH`.

**macOS / Linux:**

```sh
curl -fsSL https://raw.githubusercontent.com/kense-labs/klang/main/scripts/install.sh | sh
```

**Windows (PowerShell):**

```powershell
irm https://raw.githubusercontent.com/kense-labs/klang/main/scripts/install.ps1 | iex
```

Pass `--version <tag>`, `--profile <default|core>`, `--dir <path>`, or `--no-modify-path` (`-Version`, `-InstallDir`, `-NoModifyPath` on PowerShell) to customize the install:

```sh
# Install a specific release with the reproducible core profile (macOS arm64 or Linux x64/arm64)
curl -fsSL https://raw.githubusercontent.com/kense-labs/klang/main/scripts/install.sh | \
  sh -s -- --version v0.9.5 --profile core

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

Or define a short `k` alias in `mise.toml`:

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

Choose the `core` archive on macOS arm64 or Linux x64/arm64 for a reproducible minimal compiler/runtime layout without bundled desktop packages.

## IDE: KStudio

For an out-of-the-box desktop IDE experience with K (`.k`) and KCL (`.kcl`), download **[KStudio](https://github.com/kense-labs/kstudio)** — a native GPU-accelerated IDE built with Rust & GPUI (zero telemetry, MIT-licensed):

- **Download (macOS Apple Silicon)**: Grab the latest Developer ID–signed and Apple-notarized offline installer (`KStudio-Installer-<version>-darwin-arm64.dmg`) from **[KStudio GitHub Releases](https://github.com/kense-labs/kstudio/releases/latest)**; once installed, KStudio checks for updates automatically with SHA-256 and code-signature verification.
- **First-class K & KCL tooling**: Built-in `.k` and `.kcl` syntax highlighting, snippets, `k.kcl` diagnostics/completions/formatting/outline, and automatic `k lsp` + `k dap` integration once `k` is on `PATH` (or set via `klang.compilerPath`), plus **K: Check Program**, **K: Run with JIT**, and **K: Build Executable**.
- **Familiar workflow**: Ships with IntelliJ IDEA keybindings, an integrated GPU terminal (`libghostty-vt`), VS Code extension compatibility via Open VSX, and 13 offline display languages.
- **Other editors**: You can also use the [VS Code extension](vscode/README.md) or connect any LSP/DAP editor to `k lsp` / `k dap` ([editor guide](docs/editors.md)).

## Build from source

The default core and optional Cordis extension require CMake 3.27+, a C11 compiler and Git. Tests use Python 3. Building `physics` or `all` requires C17 for Box3D and its wrapper. These builds use the C library only, without requiring a C++ compiler. Linux X11 builds of the graphics package need the SDL dependencies, including XTest (`libxtst-dev` on Ubuntu). See the [CI package list](https://github.com/kense-labs/klang/blob/main/.github/workflows/ci.yml).

Run from the repository root:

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

- Learn the language: [tutorial](docs/tutorial.md) · [production cookbook](docs/cookbook.md) · [effective K](docs/effective_k.md) · [language reference](docs/reference.md) · [standard library (210 modules)](docs/stdlib.md) · [samples (35)](samples/README.md)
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
