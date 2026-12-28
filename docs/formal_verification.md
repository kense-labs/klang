# Native Formal Verification (`k verify` & Contracts)

K ships a **zero-dependency, pure-K mathematical theorem prover** directly inside the `k` compiler (`--solver builtin` by default, with optional `--solver z3` fallback). You do not need to install Z3, Coq, Lean, or any external runtime to write and prove functional correctness, overflow freedom, bounds safety, termination, or race-free parallelism.

```sh
k check app.k          # Typecheck + BCE + checkfree/abortfree/total/nowrap + ensures
k claims app.k --json  # Audit per-function safety proofs and reachable FFI assumptions
k verify app.k         # Self-closing 3-phase mathematical contract proofs (zero deps)
```

---

## 1. The Safety & Proof Ladder

K layers static guarantees progressively, from zero-overhead bounds-check elimination up to full mathematical postcondition proofs:

| Qualifier / Directive | What the compiler proves statically | Compile-time failure condition |
|---|---|---|
| `checkfree fn` / `default checkfree;` | Every slice/array index and slice subrange inside the function (and its callees) is in bounds | Any kept runtime bounds check |
| `abortfree fn` / `default abortfree;` | Implies `checkfree`, plus no `abort()`, `exit()`, unproved `assert()`, unproved `pop()`/`pop_n()`, or unproved integer division/modulo by zero | Any reachable abort path |
| `total fn` / `default total;` | Implies `abortfree`, plus well-founded termination (`for`, monotonic `while`, explicit `decreases`; rejects `loop {}`, `extern`, unproved recursion). `pure total fn` emits C `__attribute__((const/pure))` | Any non-terminating loop or unproved recursion |
| `nowrap fn` / `default nowrap;` | Every integer arithmetic operation inside the function is overflow-free across all inputs satisfying `requires` (discharged by K's built-in pure-K prover) | Any possible machine-integer overflow/wraparound |
| `may_abort fn` | Explicit opt-out inside a `default abortfree;` / `default total;` module (attributed in `k claims` and locked by `--freeze`) | — |
| `requires` / `ensures` | Preconditions checked at every call site (eliminated when proved; preserved at `export fn` C ABI boundaries) and postconditions proved on every return path | Unproved `requires` in `abortfree` / unproved `ensures` |
| `struct invariant` | Struct field invariants checked on construction, `default(...)`, and tracked mutation; automatically assumed whenever the struct is read | Any literal, default, or write that can violate the invariant |
| `par for` | Counting range + `abortfree` body + no outer scalar mutation + injective affine writes `a * i + c` (`a != 0`) + statically disjoint slices; emits `#pragma omp parallel for` / `#pragma clang loop vectorize(enable)` / `#pragma GCC ivdep` | Any potential cross-iteration data race |

---

## 2. Contracts, Overflow Freedom & `nowrap fn`

Use `requires` and `ensures` on any function, and mark functions `nowrap fn` (or a whole module `default nowrap;`) when every integer operation must be mathematically overflow-free:

```klang
nowrap fn sq_plus1(x: i64) -> i64
    requires bounded: -1000 <= x && x <= 1000
    ensures positive: result >= 1
{
    return x * x + 1;
}

fn main() {
    print(sq_plus1(7));
}
```

- During `k check`, `k build`, and `k run`, nonlinear `ensures` and `nowrap` obligations that exceed linear BCE are automatically discharged by K's built-in pure-K prover (`src/k/verify_native.k`).
- **`export fn` C ABI boundary**: Even when all internal K callers satisfy `requires`, an `export fn` always retains its entry runtime `requires` guard for external C callers.

---

## 3. Loops (`invariant`, `decreases`, Early `return`/`break`/`continue`) & `ghost`

`k verify` proves loops inductively via Hoare logic (Base Case, Preservation, Termination, Body Safety, Early-Return/Break/Continue, and Normal Exit). Variables declared with `ghost let` / `ghost var` or blocks inside `ghost { ... }` participate in proofs, cannot leak into or mutate runtime state, and emit **zero runtime instructions**.

```klang
fn binary_search(xs: const i64[:], key: i64) -> i64
    requires xs.len <= 1000
    ensures found_ok: result < 0 || (0 <= result && result < xs.len && xs[result] == key)
{
    var lo: i64 = 0;
    var hi: i64 = xs.len;
    ghost var steps: i64 = 0;
    while lo < hi
        invariant 0 <= lo && lo <= hi && hi <= xs.len && steps >= 0
        decreases hi - lo
    {
        ghost { steps += 1; }
        let mid = lo + (hi - lo) / 2;
        if xs[mid] == key { return mid; }
        if xs[mid] < key { lo = mid + 1; } else { hi = mid; }
    }
    return -1;
}

fn main() {
    let arr: i64[5] = [2, 5, 9, 14, 21];
    print(binary_search(arr[..], 14));
}
```

Run `k verify binary_search.k` to verify `found_ok` with zero external dependencies.

---

## 4. Sound Direct & Mutual Inductive `recursive fn` + `decreases`

Direct and mutually recursive functions (`f <-> g`) are verified by **well-founded strong induction**:

1. Every recursive or mutually recursive call cycle **must** have an explicit `decreases` measure on every function in the cycle (omitting `decreases` fails closed via call-graph cycle detection so non-terminating `f(x) = g(x) = f(x)` can never circularly self-prove arbitrary postconditions).
2. At function entry, the prover verifies `decreases(params) >= 0`.
3. At each recursive or mutually recursive call site, the prover verifies `requires(args)` **and** `0 <= callee.decreases(args) < caller.decreases(params)` **before** assuming the inductive hypothesis `ensures(args, call_result)`.

```klang
recursive fn tri_sum(n: i64) -> i64
    requires 0 <= n && n <= 1000
    ensures closed: 2 * result == n * (n + 1)
    decreases n
{
    if n == 0 { return 0; }
    return n + tri_sum(n - 1);
}

fn main() {
    print(tri_sum(10));
}
```

---

## 5. `struct invariant`, Mutable `TY_REF` Params, Payload `enum` ADTs & `match`

- **Scalar-field `struct` & `struct invariant`**: Automatically inject `struct invariant` as preconditions on parameter reads, verify invariants on construction and on post-state of mutable `TY_REF` struct parameters (`w: Window&`), and support modular struct-returning calls.
- **Mutable reference parameters (`x: i64&`, `w: Window&`)**: Track pre-state `old(x)` vs post-state `x`, check field integer overflow on writes, and run void planted-mutant havoc to reject tautologies.
- **Fieldless & payload `enum` (ADTs)**: Support unit variants, scalar-payload variant literals (`Opt.Some { val: x }`), equality, and path-sensitive `match` expressions with payload binders (`Some s => s.val`) in bodies, `requires`, and `ensures`:

```klang
struct Window {
    lo: i64 = 0,
    hi: i64 = 0,
    invariant ord: 0 <= lo && lo <= hi && hi <= 10000,
}

fn shift_window(w: Window, d: i64) -> Window
    requires 0 <= d && d <= 1000 && w.hi + d <= 10000
    ensures same_len: result.hi - result.lo == w.hi - w.lo
{
    return Window { lo: w.lo + d, hi: w.hi + d };
}

enum Conn { Idle, Open, Closed }

fn conn_step(s: Conn, close: bool) -> Conn
    ensures not_idle: result != Conn.Idle
{
    return match s {
        Idle => if close { Conn.Closed } else { Conn.Open },
        Open => if close { Conn.Closed } else { Conn.Open },
        Closed => Conn.Closed,
    };
}

fn main() {
    let w = shift_window(Window { lo: 2, hi: 7 }, 10);
    let s = conn_step(Conn.Idle, false);
    let tag = match s { Idle => 0, Open => 1, Closed => 2 };
    print(w.hi - w.lo, " ", tag);
}
```

---

## 6. Specification Oracles (`spec fn`), Quantifiers, `old`, `distinct` & `par for`

- **`spec fn`**: Pure mathematical specification oracle erased from generated code.
- **`forall(i in lo..hi) P(i)` / `exists(i in lo..hi) P(i)`**: Bounded quantifiers over slice array theory (McCarthy `select`/`store` with loop havoc and `old(xs[i])`).
- **`requires distinct(a, b)`**: Statically enforced non-aliasing across slice parameters; unlocks C `__restrict` optimization and proves `par for` write-read disjointness.
- **`prove(cond)`**: Zero-runtime-cost compile-time assertion discharged by BCE.
- **`par for`**: Statically proven race-free parallel loop that emits OpenMP / Clang / GCC vectorization and parallelization pragmas in generated C:

```klang
fn par_add1(dst: i64[:], src: const i64[:])
    requires dst.len == src.len
    requires distinct(dst, src)
{
    par for i in 0..dst.len {
        dst[i] = src[i] + 1;
    }
}

fn main() {
    let src: i64[4] = [10, 20, 30, 40];
    var dst: i64[4] = [0; 4];
    par_add1(dst[..], src[..]);
    print(dst[3]);
}
```

---

## 7. V14–V24 Advanced Proofs (`T&?`, Multi-Return, `as!`, Nested Structs, Sub-Slices, Builtin Finite Floats, Containers/SoA, `defer`/CPS, 2-Var Quantifiers, V23 Math/SOS, & `--cross-check`)

- **Flow-sensitive nullable references (`T&?`, `Struct&?`, `S-022`)**: Tracks an explicit boolean `is_non_null` predicate per optional reference across `if p`, `p ?? default`, and `!= null`. Dereferencing an unguarded `T&?` emits a failing non-null proof obligation instead of silently assuming non-null.
- **Multi-return contracts (`result_0..result_7`) & exact wrapping cast `as!` (`S-023`)**: Multi-return functions (`-> i64, bool`) bind each slot (`result_0`, `result_1`, …) in `ensures` and propagate callee postconditions through `let q, ok = ...`. Wrapping casts `x as! T` use exact two's-complement / modulo semantics (matching runtime behavior), while checked casts `x as T` emit explicit range VCs.
- **Nested scalar structs, sub-slices `xs[lo..hi]` & Zero-TCB Template Houdini (`S-024`, `S-028`)**:
  - Nested scalar structs automatically enforce both inner and outer `struct invariant` clauses across construction, parameter reads, and chained mutations (`r.origin.x += dx`).
  - Sub-slices `xs[lo..hi]` check `0 <= lo <= hi <= xs.len`, preserve slice content correspondence (`sub[k] == xs[lo + k]`), and support disjointness proofs such as `distinct(xs[0..mid], xs[mid..xs.len])`.
  - Both `for` and `while` loops with omitted or partial manual `invariant` clauses automatically run **Zero-TCB Template Houdini** (including automatic well-founded termination synthesis for `while` loops) — every synthesized candidate is independently re-verified via Hoare Base + Preservation + Termination before being trusted (zero TCB growth).
- **Zero-dependency builtin finite-float `Real` contracts (`S-025`, `S-026`)**: Works natively on `--solver builtin` with zero external solver install (and cross-checks identically on `--solver z3`) via exact scaled-Real Fourier-Motzkin + FM-tightened McCormick bilinear envelopes + convex-combination hull + transitive float `struct invariant` verification (`AABB2`, `lerp_f64`). Unguarded floats without explicit finite bounds fail closed as `Unknown`, and floating-point division by zero is caught as a `Counterexample`.
- **Growable/bounded containers, fixed-array struct fields & SoA struct slices (`S-027`)**: Supports `T[>..]` / `T[..N]` (`push`/`pop`/`pop_n`/`clear`/`len`/`cap`/`old(buf.len)` with capacity/underflow VCs and `for`-loop push Houdini), fixed-size scalar array fields inside structs (`Ring8 { data: i64[8] }`), and Structure-of-Arrays (SoA) scalar-struct slices (`Point[:]` read/write + `struct invariant` re-verification).
- **64-variable builtin solver, variable shifts/bitwise & composite equality (`S-028`)**: Upgraded the pure-K polynomial engine from 32 to **64 symbolic variables**, added `0 <= k < 64` variable-shift VCs (`x << k`/`x >> k`) and non-negative bitwise range axioms (`x & y`, `x | y`, `x ^ x == 0`), plus composite scalar struct/enum `==`/`!=`.
- **Offline cryptographic `--verify-cert` & reproducible `--emit-smt2` audit export (`S-029`, `S-030`)**: `--verify-cert <cert.json> <file.k>` validates `certificate_sha256`, `source_sha256`, and `contracts_sha256` completely offline with zero solver invocations (failing closed on any tamper or source drift); `--emit-smt2 <dir>` exports exact SMT-LIB2 audit scripts (`K_WITNESS`/`K_MUTANT`/`K_PROOF`) even when proving with `--solver builtin`.
- **Control-flow & lvalue completeness (`S-031`)**: Supports LIFO `defer` unwinding (on normal exit, early `return`, `break`, and `continue`), continuation-stack CPS for arbitrary nested void & value early `return` (unlocking `rate::cb_on_success`/`cb_on_failure`), `guard` narrowing with mutable ref updates, value `NK_BLOCK`, and compound/bitwise/`++`/`--` on all lvalues (scalars, slices, fixed-array struct fields, SoA struct slices, and guarded `T&?`).
- **2-variable nested quantifiers, exact binary-search absence, & swap frame (`S-032`)**: Proves 2-variable nested sortedness (`forall(i in 0..xs.len) forall(j in i+1..xs.len) xs[i] <= xs[j]`), full binary-search exact-absence (`result == -1 && forall(k in 0..xs.len) xs[k] != key`), `swap(xs, i, j)` array-frame preservation, and `spec fn` sub-slice/struct args natively on `--solver builtin` via piecewise quantifier boundary splitting and Omega-test min-fill-in FM elimination.
- **Scaled-ratio division, native `min`/`max`/`abs`/`clamp`, float SOS / Kalman gain, & exact `~x` (`S-033`)**: Proves exact integer ratio bounds (`0 <= (part * 10000) / total <= 10000`), native `std::min`/`max`/`abs`/`clamp` (int & finite-float), cubic Hermite smoothstep SOS (`0 <= t^2*(3-2*t) <= 1`), Kalman gain & posterior variance contraction (`0 <= P/(P+R) <= 1`, `0 <= (1-K)*P <= P`), and exact bitwise complement `~x` + mask bounds on both `builtin` and `z3`.
- **Differential `--cross-check`, rich SARIF 2.1.0 witness traces & `--stats` (`S-034`, `S-035`)**: `k verify --cross-check` audits every obligation against both `builtin` and `z3` (failing closed on any disagreement), `--stats` reports per-run obligation/function totals, and `--sarif` emits SARIF 2.1.0 rule descriptors plus `codeFlows` counterexample witness traces.

```klang
struct Point { x: i64 = 0, y: i64 = 0, invariant nn: x >= 0 && y >= 0, }
struct Rect  { origin: Point = Point {}, w: i64 = 1, invariant pos: w > 0, }

fn checked_div(a: i64, b: i64) -> i64, bool
    requires 0 <= a && a <= 1000 && 0 <= b && b <= 1000
    ensures ok_div: (!result_1 && b == 0 && result_0 == 0) || (result_1 && b > 0 && result_0 == a / b && result_0 >= 0)
{
    if b == 0 { return 0, false; }
    return a / b, true;
}

fn read_opt(p: const i64&?, fallback: i64) -> i64
    requires fallback >= 0 && (p == null || (p >= 0 && p <= 1000))
    ensures exact: (p != null && result == p) || (p == null && result == fallback)
{
    return p ?? fallback;
}

fn main() {
    let q, ok = checked_div(42, 6);
    let r = Rect { origin: Point { x: 1, y: 2 }, w: 5 };
    print(q, " ", ok, " ", read_opt(r.w, 0));
}
```

---

## 8. Self-Closing 3-Phase Proof Gate & CI Workflows

Every `ensures` clause in `k verify` passes three mandatory fail-closed phases:

| Phase | Question Checked | Failure Tier |
|---|---|---|
| **Phase 1 — Witness (`K_WITNESS`)** | Are the `requires` preconditions satisfiable? | `Vacuous` (prevents `false ==> anything`) |
| **Phase 2 — Planted Mutant (`K_MUTANT`)** | Can a mutated result violate `ensures`? | `Weak-Spec` (prevents tautologies like `result == result`) |
| **Phase 3 — Proof (`K_PROOF`)** | Are all overflow checks, bounds, loop/recursion VCs, and `ensures` valid for all inputs? | `SMT-Verified`, verified `Counterexample`, or fail-closed `Unknown` |

### Production CI Commands

```sh
# 1. Zero-dependency proof certificate (JSON)
k verify --json app.k

# 2. Cross-check builtin prover vs external Z3 (fail-closed on any disagreement) + stats
k verify --cross-check --stats app.k

# 3. Freeze contracts & qualifiers (detects weakened ensures, removed nowrap/abortfree, or new may_abort/FFI)
k verify --freeze verify.lock app.k
k verify --check-freeze verify.lock app.k

# 4. Generate & replay concrete counterexample reproducers
k verify --emit-repro repro_dir --replay app.k

# 5. Zero-dependency built-in pure-K Bounded Model Checking (even on loops without manual invariants; reported strictly as `Bounded-Checked`)
k verify --bmc --unwind 16 --json app.k

# 6. Export real C11 CBMC/ESBMC harness (scalars, structs + invariants, slices, enums)
k verify --emit-bmc harness.c --unwind 16 app.k

# 7. Emit SARIF 2.1.0 report, SHA-256 proof certificate & reproducible SMT-LIB2 audit scripts (zero Z3 needed!)
k verify --sarif report.sarif.json --proof-cert app.cert.json --emit-smt2 audit_smt2/ app.k

# 8. Cryptographically verify a proof certificate offline (zero solver invocation; rejects tampering/source drift)
k verify --verify-cert app.cert.json app.k

# 9. Batch-verify every .k file under a directory (fail-closed)
k verify --dir src/

# 10. Profile per-obligation proof hotspots & slow proofs (>= 50ms)
k verify --profile --json app.k

# 11. Audit compiler safety claims & fail on any unexpected FFI assumption
k claims --json --fail-on-assumed-ffi app.k
```

---

## 9. Modular Proofs: `proof fn`, `prove ... by`, `opaque` / `reveal`, `broadcast` & `int` / `nat` (`v0.9.2`)

Large proofs scale by isolating proof context rather than dumping every definition into one global SMT query. K (`v0.9.2+`) supports modular, Verus-inspired proof structuring natively on the zero-dependency `--solver builtin` engine (with 100% `--cross-check:builtin+z3` parity and zero runtime codegen):

- **`proof fn` & `recursive proof fn`**: Reusable zero-runtime lemmas verified via their own `requires` / `ensures` / `decreases` contracts, callable only inside `ghost { ... }`, `proof fn`, or `prove(...) by { ... }`, and rejected at compile time in runtime code (`S-037`).
- **`prove(P) by { ... }`**: Isolated local proof block. Local helper calls, `broadcast use`, and `reveal(f)` inside `by { ... }` are discarded on exit — only the proved assertion `P` is exposed to the surrounding scope (`S-038`).
- **`opaque spec fn` + `reveal(f)`**: Marks a specification function abstract by default (uninterpreted congruence `x == y => f(x) == f(y)` only); `reveal(f);` unfolds its definition strictly within the current scope or `by { ... }` block.
- **`broadcast proof fn` + `broadcast use lemma;`**: Registers a verified lemma for scoped, on-demand instantiation whenever matching opaque-spec terms appear.
- **Unbounded mathematical `int` & `nat`**: Specification-only arbitrary-precision mathematical integers (`int` = $\mathbb{Z}$, `nat` = $\mathbb{N} \ge 0$) valid in `spec fn`, `proof fn`, `ghost`, and `requires`/`ensures` (compile-time rejected in runtime code; zero `i64` overflow checks; checked `0 <= x` VC on signed `as nat` casts, `S-039`).

```klang
opaque spec fn double_spec(x: int) -> int {
    return x + x;
}

broadcast proof fn lemma_double_nonneg(x: int)
    requires x >= 0
    ensures nonneg: double_spec(x) >= 0
{
    reveal(double_spec);
}

recursive proof fn lemma_nat_add_ge(a: nat, b: nat)
    decreases b
    ensures ge_left: a + b >= a
{
    if b > 0 { lemma_nat_add_ge(a, b - 1); }
}

fn add_bounded(a: i64, b: i64) -> i64
    requires a >= 0 && b >= 0 && a <= 1000 && b <= 1000
    ensures ok: result >= a && double_spec(result) >= 0
{
    ghost {
        lemma_nat_add_ge(a as nat, b as nat);
        prove(double_spec(a) == (a as int) + a) by {
            reveal(double_spec);
        }
        broadcast use lemma_double_nonneg;
    }
    return a + b;
}

fn main() {
    print(add_bounded(15, 27));
}
```

---

## 9.1 Proof Tactics, `Seq`/`Map` Specifications, `spec fn view` & Verification Profiler (`v0.9.3`)

Stage 2 (`v0.9.3`) extends K's zero-dependency builtin prover and toolchain with Verus-grade isolated tactics, high-level mathematical collections, refinement views, and proof-engineering diagnostics (100% `--cross-check:builtin+z3` parity, zero runtime overhead):

- **`prove(P) by(compute);`** (`S-040`): Deterministic bounded closed-term evaluator (4,096 steps / 64 recursion depth, zero SMT overhead) for recursive `spec fn` computations, constant tables, and concrete arithmetic identities — respecting `opaque`/`reveal` boundaries and failing closed on symbolic terms.
- **`prove(P) by(bit_vector);`** (`S-041`): Isolated pure-K bit-vector prover (`vn_prove_bit_vector`: exact 1-bit-slice truth-table up to 6 vars/64-bit, exhaustive 8/16-bit verification, 128-trial falsifier, and sound BV algebraic rules) with an isolated `(set-logic QF_BV)` sub-query under `--solver z3` — proving XOR/shift/mask/De Morgan identities without polluting the main LIA context.
  Integer comparisons widen each operand to a common width using its own
  signedness. For example, `x != -1` is false when `x: i8` holds `-1`.
  Nested equality and inequality compare complete values, including bits
  above the low bit. Both the builtin and Z3 bit-vector provers require
  partial operations on reachable evaluation paths (respecting `&&`, `||`,
  and single-expression `if` branches) to stay inside their verification
  domain: nonzero divisor, no signed `MIN / -1` or `MIN % -1`, and shift
  counts strictly within `0 <= n < width` at the shift operand's own width
  (even though the runtime masks shift counts). Signed `%` uses Euclidean
  modulo, and domain validity is conjoined with the goal rather than assumed
  so unreachable branches stay provable without vacuous proofs. Main SMT
  queries emit `int2bv`/`bv2int`, using lazy `(_ BitVec W)` parameter shadows
  (`(= p_i (bv2int k_bv_p_i))`) and direct `(_ bvN W)` literals for
  compatibility with Z3 4.8+ as well as Z3 5.x. Main provers (`builtin`
  and `z3`) and `by(compute)` align `%` with Euclidean modulo, enforce
  partial-operation domain checks inside `proof fn` and BV algebraic rules,
  and validate solver `(error ...)` / `K_WITNESS` verdicts fail-closed.
  The `builtin-v10` and `k-vsmt-v4` cache keys (with solver-version digest,
  SHA-256 integrity checks, and atomic writes) force rechecking proofs from
  earlier versions.
- **Specification-only `Seq<T>` & `Map<K, V>`** (`S-042`): Pure mathematical sequences and total/domain-tracked maps (`seq_empty`, `seq_len`, `seq_get`, `seq_push`, `seq_set`, `seq_pop`, `map_empty`, `map_contains`, `map_get`, `map_put`, `map_remove`) valid only in `spec fn`, `proof fn`, `ghost`, and contracts (compile-time rejected in runtime code) with McCarthy read-over-write & extensional equality.
- **UFCS `spec fn view(...)` refinement**: Write `state.view()` and `step(state).view()` directly in `requires`/`ensures` to connect concrete runtime data structures (`collections.ringbuf`, `storage.kv_store`, `storage.btree_page`, `collections.lru_k`, `net.pool_mgr`) to abstract mathematical models.
- **`k verify --profile` & `k lsp` verification badges**: Per-obligation `elapsed_us`, DNF `cubes`, `vars`, `fm_rows`, `quant_insts`, descending hotspot ranking, and `>= 50ms` slow-proof warnings (text + `--json` `summary.profile`), paired with `k lsp` hover signatures and `claims:` CodeLens badges for `proof fn`, `opaque spec fn`, `broadcast proof fn`, `spec fn`, and `Seq`/`Map` builtins.

```klang
struct SlotModel {
    used: i64 = 0,
    cap:  i64 = 16,
}

spec fn view(m: SlotModel) -> int { return m.cap - m.used; }
spec fn step_alloc(m: SlotModel) -> SlotModel { return SlotModel { used: m.used + 1, cap: m.cap }; }

recursive spec fn fact_spec(n: int) -> int {
    if n <= 1 { return 1; }
    return n * fact_spec(n - 1);
}

proof fn tactics_and_collections(s: Seq<int>, m: Map<int, int>, sm: SlotModel, k: int, v: int, x: u32)
    requires 0 <= sm.used && sm.used < sm.cap && sm.cap <= 1024
    ensures c_ok: fact_spec(5) == 120
    ensures bv_ok: (x & 31) <= 31
    ensures seq_ok: seq_pop(seq_push(s, v)) == s
    ensures map_ok: map_contains(map_put(m, k, v), k) && map_get(map_put(m, k, v), k) == v
    ensures view_ok: step_alloc(sm).view() == sm.view() - 1
{
    prove(fact_spec(5) == 120) by(compute);
    prove((x & 31) <= 31) by(bit_vector);
}

fn main() { print(120); }
```

---

## 10. Compiler Meta-Verification & Verified Standard Library

K's own verifier, BCE domain, `restrict`/`par for` disjointness, loop Hoare rules, inductive recursion, nullable `T&?`, multi-return / `as!`, sub-slices, `for`/`while` Zero-TCB Houdini, builtin finite-float & McCormick envelopes, growable/bounded containers & SoA slices, variable shifts/bitwise, offline certificate verification, SMT-LIB2 export, `v0.9.2` modular verification (`proof fn`, `prove ... by`, `opaque`/`reveal`, `int`/`nat`), and `v0.9.3` isolated tactics / `Seq` & `Map` / coverage-guided edge-map monotonicity are meta-verified by `verification/verify_all.py`:

- **51 Z3 SMT2 soundness theorems** + **42 planted mutants** (`verification/bce_and_restrict.smt2`)
- **TLA+ / TLC model checking** of the claims/FFI/cache/proof-cert/verify-cert/cross-check protocol (`verification/ClaimsCacheProtocol.tla`, 7 invariants, `queue=0`, 4/4 planted mutants caught including `CertBindsAllSpecs`, `VerifyCertDetectsTampering`, and `CrossCheckDisagreementFailsClosed`)
- **96 formally verified core standard library modules** (**468 obligations** across 134 target groups locked by `test/stdlib_verify.lock` and verified on every CI build via `test/stdlib_verify_gate.py` using K's zero-dependency builtin solver, including `v0.9.3` `by(bit_vector)` proofs in `diag.fuzz`, `encoding.cbor`, `encoding.bech32`, `Seq`/`Map` & `spec fn view` refinement proofs in `collections.{ringbuf,lru_k}`, `storage.{kv_store,btree_page}`, `net.pool_mgr`, plus verified `encoding.base58` and `archive.tar`)
- Full ledger of every soundness invariant and resolved finding (`S-001`–`S-042`): [Soundness Record](SOUNDNESS_RECORD.md)

| Domain | Verified Core Stdlib Modules (96 Total) | Key Proved Invariants |
| :--- | :--- | :--- |
| **Core, Math & Control** | `std`, `binary`, `time`, `math.{checked,rational,linalg,fft,geom2d,poly,interp,fixed,kalman}`, `fsm` | Overflow-free midpoints & checked/saturated ops, Gregorian leap-year, V17 finite-float `AABB2`, V23 smoothstep SOS & Kalman contraction, `poly` inductive degree lemmas |
| **Data Structures & Storage** | `collections.{ringbuf,fenwick,union_find,interval,sparse_set,piece_table,consistent_hash,skip_list,rope,bitvec,bloom,treap,lru_k,dag,cms,hll,trie}`, `heap`, `slot_pool`, `cache`, `storage.{wal,lsm,btree_page,cuckoo,kv_store}`, `compress.{columnar,rle,huffman,lz4}`, `archive.tar` | `Seq`/`Map` & `.view()` refinement (`ringbuf`, `kv_store`, `btree_page`, `lru_k`), Fenwick/heap/CMS/HLL/Trie bounds, Treap `opaque`/`prove ... by` proofs, WAL/ZigZag/Huffman/LZ4 & 512-byte TAR block alignment |
| **Networking, DB & HTTP** | `net.{resp,redis,pgwire,pg,mysql,pool_mgr,mqtt,amqp,kafka,socks5,stomp,cidr}`, `http.{headers,cache,etag,problem,health,idempotency,webhook}`, `sql`, `base64`, `encoding.{leb128,json_schema,netstring,base32,base58,cbor,bech32}`, `hash`, `text.{glob,scanner,aho_corasick}` | Exact wire-length framing, SCRAM-SHA-256 & MySQL bounds, `pool_mgr` `.view()` conservation, anti-replay skew windows, Base32/Base64/Base58 bounds, CBOR & Bech32 `by(bit_vector)` header proofs |
| **Concurrency, Consensus & Resilience** | `sync.{lease,crdt,raft_log,gcra,backoff}`, `rate`, `resilience` | Monotonic Raft terms/commits (`proof fn` transitivity), GCRA burst/TAT bounds, V21 circuit-breaker transitions, `S-036` symbolic-modulo `[base_ms, max_ms]` jitter |
| **Security, PKI, SRE & Supply Chain** | `crypto.ocsp`, `security.{oauth2,rbac,secret,policy,attest}`, `diag.{pprof,histogram,fuzz,audit,slo,sbom,span,watchdog}` | OCSP validity windows, V23 `~x` RBAC masks, `<= 25%` secret redaction, ABAC deny-overrides-allow, SLSA Ed25519, `fuzz` AFL edge-bitmap `by(bit_vector)` & `pprof` contention bounds |

## Next Steps

- Full flag reference: [Command line (`k claims` & `k verify`)](command_line.md#41-safety-claims-k-claims-and-formal-verification-k-verify)
- Engineering idioms: [Effective K](effective_k.md#4-bounds-check-elimination-checkfree-and-formal-verification)
- Soundness ledger: [Soundness Record](SOUNDNESS_RECORD.md)
