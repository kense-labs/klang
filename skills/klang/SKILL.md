---
name: klang
description: Write, check, verify claims, and build programs in the K programming language (.k). Use when authoring or editing .k source files, fixing lifetime/bounds-check/checkfree errors, running k check/claims/test/build, or reviewing K code.
license: Apache-2.0
---

# Writing and Verifying K (`.k`)

K is a memory-safe, zero-GC systems programming language with compiler-checked static-root lifetimes, address-stable data stacks, and a deterministic difference-constraint bounds-check prover (`checkfree`).

## The Verification Loop

Run the fastest check that matches your edit after every change:

```sh
k check file.k                          # typecheck + lifetime + BCE (offline, no codegen)
k fix file.k [--dry-run] [--json]       # auto-apply machine-applicable compiler fixes (cascading)
k mcp --workspace .                     # built-in pure-K stdio MCP server (9 tools, warm LSP cache)
k claims file.k                         # per-function claims certificate (proven/kept checks, effects, FFI)
k claims --only fn_name file.k          # inspect one function or prefix
k claims --json file.k                  # machine-readable certificate for agents/CI
k claims --fail-on-assumed-ffi file.k   # fail (exit 1) if any reachable extern/FFI is assumed
k api [file.k|dir] [--check file.ki]    # deterministic .ki contract summary & API drift gate
k ide <outline|def|refs|hover|symbols>  # stateless CLI semantic navigation (text or --json)
k test [-u|--update] [--doc] [--json]   # run tests (structured JSON diff), snapshots, or /// ```k doc tests
k new <dir> --ai [--lib]                # Vibe-Native project scaffold (AGENTS.md, k.kcl, contracts, tests)
k run file.k                            # compile and run in-process via TinyCC JIT
k build file.k -o out                   # native C-backend build (or --backend=native on Apple Silicon)
```

Useful diagnostic flags:
- `--bce-lines`: line-by-line elided vs kept bounds check counts.
- `--bce-test`: verify `// bce:elide`, `// bce:keep`, `// bce:partial` annotations.
- `--diagnostics json`: structured JSON compiler diagnostics.
- `--stats`: parse, specialization, optimization, and BCE totals.

Exit status conventions (`k claims`): `0` verified/ok, `1` checkfree or FFI-gate violation / compile error, `2` CLI usage error.

## Soundness Red Lines (Never Violate)

1. **Never pass by weakening guarantees**: Do not delete `checkfree`, add `--no-bce`, pass `--unsafe-no-rf-check`, or move logic behind an unchecked `extern` wrapper to silence an error unless explicitly requested by the user.
2. **Never guess missing facts**: Run `k claims --only <fn>` and read each `kept` check's exact `why` message — K's prover tells you the exact missing inequality or index type.
3. **Audit `Assumed (FFI)`**: Every reachable `extern` declaration is an unverified trust assumption. Keep FFI surfaces minimal and explicit.
4. **Compiler changes require self-host verification**: When modifying `src/k/**/*.k`, verify Stage-1 and Stage-2 self-hosting fixed-point equality before considering the change done.

## Core K Mental Model (Common Pitfalls)

| Concept | Syntax / Rule | Common Fix |
| :--- | :--- | :--- |
| Grow-only vs grow-shrink array | `T[>..]` (grow-only) vs `T[>..<]` (grow-shrink, supports `pop`) vs `T[:]` (slice) | Prefer `T[>..]` when you never shrink; references into `T[>..<]` cannot be stored in containers |
| Reference parameter | `xs: u8[>..]&` (mutable ref) / `xs: const u8[:]` (read-only slice) | Pass by ref to avoid copies; K specializes per root |
| Index type | `u32 in nodes` (guaranteed `< nodes.len`) / `u32 upto nodes` (`<= nodes.len`) | Store `u32 in arr` in structs/arrays so reads carry bounds into `checkfree` loops |
| `checkfree` function | `checkfree fn f(...)` — compiler rejects any kept bounds check inside `f` (or its callees) | Add an `assert(a.len >= b.len)` before the loop, use `for i in 0..a.len`, or use an index type |
| `abortfree` function | `abortfree fn f(...)` — implies `checkfree`, plus rejects `abort()`, `exit()`, unproved `assert()`, unproved `pop()`/`pop_n()`, and unproved integer division/modulo by zero | Prove bounds & divisors via guards/index types or move checks to callers |
| `requires` / `ensures` | `fn f(x: i64) -> i64 requires pos: x > 0 ensures non_neg: result >= 0` | `requires` is eliminated when proved by callers (or runtime-checked in non-`abortfree` fns); `ensures` is always statically proved at every exit and propagated to callers |
| `default abortfree;` / `may_abort` | File-level `default abortfree;` (or `default checkfree;`) + `may_abort fn` opt-out | Enforce strictness module-wide while marking explicit boundary functions `may_abort` |
| `total fn` / `decreases` | `total fn f(...)` (or `default total;`), `while cond decreases expr`, `total recursive fn f(...) decreases expr` | Implies `abortfree` + proves termination (`for`, monotonic `while`, explicit `decreases`, rejects `loop{}` / `extern` / unproved recursion); `pure total fn` emits C `__attribute__((const/pure))` |
| `k verify` (Self-Closing Native Prover) | `k verify file.k [--only p] [--solver builtin\|z3] [--cross-check] [--stats] [--timeout ms] [--no-cache] [--freeze lock] [--check-freeze lock] [--emit-repro dir] [--replay] [--emit-bmc file] [--bmc] [--unwind N] [--sarif path] [--proof-cert path] [--verify-cert path] [--emit-smt2 dir] [--dir dir] [--json]` | Zero-dependency pure-K built-in mathematical theorem prover (`builtin` default; optional `--solver z3`; fail-closed differential `--cross-check` + `--stats`; also auto-discharges nonlinear/loop/float/container/nested-struct/sub-slice `ensures` and `nowrap fn` across all live generic specializations during `k check`/`build`/`run`): 3-phase fail-closed VC (`Vacuous` / `Weak-Spec` / `SMT-Verified` / strictly separated `Bounded-Checked` / verified `Counterexample`), 64-var exact `I128` polynomial (pseudo-division + Omega-test min-fill-in GCD integer LIA) + 2-var nested quantifiers & binary-search exact-absence + `swap` array-frame + `spec fn` sub-slice/struct args + pure-K zero-dependency finite-float (`f64`/`f32` + McCormick bilinear envelopes + smoothstep SOS + Kalman gain/variance contraction + float `struct invariant`) + scaled-ratio integer division + native `min`/`max`/`abs`/`clamp` + exact `~x` complement + LIFO `defer` unwinding, CPS void/nested early `return`, `guard` narrowing, value `NK_BLOCK`, full compound/incdec lvalues + growable `T[>..]` / bounded `T[..N]` containers + fixed-size array struct fields & SoA scalar-struct slices (`Point[:]`) + variable shifts & non-negative bitwise range axioms + composite struct/enum `==`/`!=` + exact two's-complement `as!` wrapping casts + flow-sensitive nullable `T&?` null-safety + multi-return `result_0`..`result_7` contracts & destructuring + nested scalar structs + sub-slices `xs[lo..hi]` + Zero-TCB Template Houdini for `for`/`while` loops + modular interprocedural calls + sound direct & mutual `recursive fn` + `decreases` + built-in `--bmc --unwind N` + rich SARIF 2.1.0 (`--sarif` with `codeFlows` witness traces) + tamper-evident SHA-256 proof certificates (`--proof-cert`) + offline cryptographic `--verify-cert` + reproducible `--emit-smt2` audit export + recursive `--dir` batch verification + 86 verified core stdlib modules (`stdlib_verify.lock`, 395 obligations across 120 target groups, 209 pure-K modules total) |
| `nowrap`, `ghost` & `par for` | `nowrap fn f(...)`, `default nowrap;`, `ghost let x = ...;`, `ghost { s += 1; }`, `par for i in lo..hi { dst[i] = src[i] + 1; }` | `nowrap fn` / `default nowrap;` statically proves every integer op overflow-free via K's built-in prover (tracked in `k claims` & `--freeze`); `ghost` participates in `k verify` proofs and emits zero runtime code; `par for` proves race-freedom (injective affine writes + disjoint slices + `abortfree`) and emits `#pragma omp parallel for` / `#pragma clang loop vectorize(enable)` / `#pragma GCC ivdep` |
| `spec fn`, `forall`/`exists`, `old`, `distinct` | `spec fn oracle(...) -> T`, `forall(i in 0..xs.len) xs[i] >= 0`, `exists(...)`, `old(x)`, `requires distinct(a, b)` | Erased mathematical twin oracles (`spec fn`), bounded quantifiers over slice array theory, pre-state `old(x)` in `ensures`, and static non-aliasing `distinct(a, b)` enforced by BCE and unlocking C `__restrict` |
| `struct invariant` | `struct W { lo: i64, hi: i64, invariant ord: 0 <= lo && lo <= hi, }` | Verified statically on every construction/default/mutation (untracked ref field mutation rejected) and automatically assumed on read |
| Octagon / Sum-Diff BCE | `mid = lo + (hi - lo) / 2`, `i + k < src.len` (`i + run <= src.len`), `2 * i + 1 < heap.len` | Canonical `BceSum` + Houdini inductive loop invariants prove binary search, run sums, and heap strides without manual `assert`s |
| `prove(cond)` | Zero-runtime-cost compile-time BCE check (`prove(i < a.len)`) | Fails compilation if BCE cannot prove `cond` from flow facts; emits zero C/machine code |
| `u64` index | BCE tracks `i64` / `i32` / `u32` / index types, not `u64` variables | Use `i64` or an index type for loop indices |
| Cleanup | `defer { ... }`, `errdefer { ... }`, `using` | Deterministic scope-exit cleanup; `errdefer` runs on `fail`, `?` (`fails` & `T?`), and async cancel across C, native, and `k verify` (skipped on normal `Ok` exit) |
| Recursion | `recursive fn f(...)` | Explicit keyword required; growable locals cannot live across recursive calls |
| Hermetic `provide` | `provide { Fs = mem, Clock = &clk, Net = lb, Env = fenv, Rand = &rng, Console = cap } { ... }` | Transparently routes `os::*` file ops to `testing::MemFs`, `clock_ns`/`sleep_ms`/`delay_ms`/`tasks::race`/`tasks::timeout` to instant deterministic `testing::FakeClock`, `http::request` to thread-safe `http::Loopback`, `getenv`/`setenv`/`unsetenv` to `testing::FakeEnv`, `random_bytes`/`random_seed` to `testing::FakeRng`, and `print`/`write_stdout`/`write_stderr` to `testing::CaptureConsole`, with mutex-protected refcounted inheritance across `thread_spawn` and automatic `defer` restoration |
| Package Capability Budgets | `package { capabilities = "Clock, Fs" }` in `k.kcl` | Enforced fail-closed across root and dependency packages in compiler & LSP (`cap_budget_exceeded`); `""` enforces pure-only; omitted stays unrestricted |
| Property Tests + Parallel/Coverage | `fn prop_*() { testing::prop_assert("name", 200) { t => ... }; }` + `k test -j auto --coverage --seed N --replay <spec> --json` | Discovered by `k test`; supports parallel worker pool (`-j <N\|auto>`), `--coverage` LLVM summary, integrated choice-stream shrinking, and `"replay"`/`"seed"`/`"coverage"` in JSON reports |
| Built-in `@derive` | `@derive(Eq, Json, Debug, Hash, SqlRow, Default) struct S { @JsonName("camel") @Column("col") ... }` | Closed, zero-proc-macro compiler pass synthesizing `S_eq`, `S_to_json`, `S_from_json`, `S_fmt`, `S_hash`, `S_from_row`, and `pure fn S_default()` (with enum/array/nested struct support, fail-closed diagnostics, full LSP support, and `k verify` checking) |
| `fails` SMT, Quick Fixes & Model Checking | `fn f(...) -> T fails { E1, E2 } ensures ...`, `k fix .`, `k check --diagnostics json`, `import verify.model;` | `k verify --solver builtin` & `--cross-check` (`builtin`+`z3`) natively verify multi-error `fails`, payload errors, `errdefer`, refined `fails` returns, and modular `?` pipelines (`0 disagreements`, with `"hint"` repair suggestions in `--json`); `k fix` + `--diagnostics json` `"fixes"` + LSP `codeAction` auto-fix `cap_missing`, `unhandled_failure` (`?` & `fail`), `immutable_binding` (`let`→`var`), typos, missing stdlib imports, and redundant `as T`; `verify::check_model` runs fast in-process BFS model checking inside `k test` |
| `k mcp`, `k fix`, `k api`, `k ide`, `k new --ai` | `k mcp --workspace .`, `k fix . [--dry-run]`, `k api [file.k\|dir]`, `k ide <subcmd>`, `k new app --ai` | Built-in pure-K stdio MCP server (9 tools, warm LSP cache), cascading auto-fix CLI (`k fix`), deterministic `.ki` contract interface & drift gate (`k api`), stateless headless LSP queries (`k ide`), and Vibe-Native project scaffolding (`k new --ai`) |
| Inline Snapshots, Structured Diffs & Doc Tests | `testing::expect_snapshot(id, actual, "expected")`, `testing::expect_eq_str(a, b)`, `k test -u --doc --json` | Atomically rewrites mismatched snapshot literals in place via `k test --update`; emits structured `"diff"` payloads in `k test --json`; `k test --doc` extracts and runs fenced doc-test blocks (including inside `main.k`) |
| `readonly` Encapsulation | `readonly struct S { ... }` or `struct S { readonly balance: i64 = 0, ... }` | Contextual modifier allowing external reads while blocking construction/mutation outside the defining namespace/file (`readonly_violation`) |
| `f"..."`, `match` Guards & Inclusive `..=` | `f"hi {name}"`, `match x { 0..=9 => ..., v if v > 10 => ..., "POST ", ..rest => ... }` | `f"..."` string interpolation (`{{`/`}}` escapes, desugars to `str(...)`), `match` arm guards (`pat if cond`) and inclusive `lo..=hi` ranges, plus byte-slice `match` — all working across `checkfree` BCE, 5 backends, and `k verify --cross-check` |

## Reading `kept` Reasons and Fixing Them

| `k claims` / `checkfree` diagnostic | Fix |
| :--- | :--- |
| `is read out of an element, a field or a call result` | Store an index type (`u32 in target_arr`) in the container/field instead of a raw integer |
| `is a u64 variable, which the analysis does not track` | Change the index variable to `i64` or an index type |
| `nothing shows i >= 0` | Use a `for i in 0..n` loop, guard `if i >= 0`, or use an unsigned / index type |
| `nothing shows i < a.len` | Hoist `assert(n <= a.len)` before the loop, or prove `a.len >= b.len` where neither changes |
| `the length of X is not one the analysis tracks here` | Bind the container/slice to a local reference or pass it directly as a parameter |
