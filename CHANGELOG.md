# Changelog

## v0.9.5 (2026-12-27)

### Verifier Soundness Fixes, Signed Div/Mod Parity, BCE/Codegen Speedups & Native Custom `format()`

- **Formal Verifier Contract-Cast Soundness & `par for` Data-Race Guard (`src/k/{verify_native,verify_smt}.k`, `src/k/compiler/bce.k`)**:
  - Resolved unspecialized `TK_AS` / `TK_AS_BANG` contract cast target types (`vn_eval_cast_target_type` + `vn_cast_bounds_sound` SMT-verified in `selfhost.k`) and enforced fail-closed narrowing/signedness guards across both `verify_native.k` and `verify_smt.k` (eliminating false `SMT-Verified` proofs on silent integer wrapping/truncation inside contracts).
  - Updated `par for` induction-variable injection check (`bce.k`) to reject non-lossless integer casts (`as` / `as!`) that can collapse distinct loop iterations onto the same destination element (`par_for_cast_injective` SMT-verified).
- **Full 4-Quadrant Signed/Negative Divisor `/` & `%` Parity (`src/k/verify_native.k`)**:
  - Extended `vn_eval_div_mod` on K's builtin prover with full 4-quadrant C11 truncating-toward-zero semantics (`vn_div_trunc_bounds` & `vn_mod_trunc_bounds` SMT-verified), matching `--solver z3` across negative dividends and negative divisors (`--cross-check` 0 disagreements; `selfhost.k` rises to **13,243** obligations across **4,626** functions with **37** `SMT-Verified`).
- **BCE Global Invariant Pruning & Zero-Check Hot Byte Scanners (`src/k/compiler/{bce,bce_domain,cg_frames}.k`, `src/k/strutil.k`)**:
  - Replaced repeated full-function sweeps in `bce_validate_global_invariants` with per-global dirty-dependency tracking (cutting `bce_validate_global_invariants` samples `-51.6%`: `351` → `170`).
  - Added contract-verified `K_IDX=0` hot byte scanners (`strutil.k` + `cg_frames.k`, SMT-verified in `selfhost.k`).
- **Native Backend Wave 3 Custom `format(out, x)` Hooks (`src/k/compiler/mc_lower.k`, `test/diff_backends.py`)**:
  - Lowered user-defined `format(out, x)` hooks on `--backend=native` across ARM64 (macOS + Linux) and x86_64 (Linux + Windows), unlocking `samples/08_bignum.k` byte-for-byte with C11 and expanding `diff_backends.py` to **42/42** sections across all 5 backends.

### `stdlib/http/cookie.k` Aliasing Fix, Zero-TLS `K_GL`, $O(N)$ Claims & Native Wave 2 Parity

- **210/210 Standalone Stdlib Formal Verification (`stdlib/http/cookie.k`, `test/stdlib/stdlib_wave4_http_metrics_xml.k`)**:
  - Fixed a §5.1 aliasing bug in `get_request_cookie()`, enabling **210/210** standalone `stdlib/**/*.k` modules to pass `k verify --solver builtin --no-cache` with 0 errors.
- **Zero-TLS `K_GL` Codegen & Raw-Thread Safety (`src/k/compiler/cg_{state,body,emit}.k`)**:
  - Separated `g_cg_has_thread_globals` from `g_cg_usesthreads` so single-globals programs (including `k` itself and `ffi::thread_spawn_raw` callers) emit `K_GL = (&k_globals_main)`, eliminating 100% of `_tlv_get_addr` calls (`279` → `0`) and fixing `k_gl == NULL` UB on raw foreign threads.
- **$O(N)$ `k claims` Formatting, Dirty-Caller BCE & $O(1)$ Const Lookup (`src/k/compiler/{ast,bce,bce_domain}.k`, `src/k/verify_native.k`)**:
  - Replaced $O(N^2)$ scans in `comp_format_claims` with per-file span buckets and SMT-verified open-addressing deduplication (`bce_claim_hash_slot`, `~50×` faster claims formatting), added dirty-caller worklist propagation to `bce_compute_effects`, and added $O(1)$ cached module-level const lookup (`vn_const_hash_slot`).
- **Native Backend Wave 2 Parity (`src/k/compiler/{mc_isa,mc_lower}.k`, `test/diff_backends.py`)**:
  - Fixed ARM64 `mi_{and,or,xor}_imm` lowering, failed closed on unsupported `&<T>` relative refs, fixed positional struct/variant inits, and added elementwise struct ops, nested quoted string `print`, `.==`/`index_of`/`bytes_of`, `F(...)` block params, enum multi-dispatch, inline bit/float intrinsics, and `stdlib/math.k` `libm` mapping — unlocking `01_tour.k`, `06_functions.k`, `11_maze.k`, `19_vm.k`, and `20_life.k` (`diff_backends.py` **41/41**).

### Compiler/Verifier 2.1×–3.9× Additional Speedup, `k build --split-c` Parallel Builds, Native Parity & Runtime Sync

- **Synchronized `src/runtime_inline.h` (`k --gen-runtime-header`)**:
  - Regenerated `src/runtime_inline.h` (`859,746` bytes) from `src/runtime/*`, removing the stale `fflush(NULL)` copy and synchronizing `K_PROG_TLS`, `k_provide_{net,console}_*`, and `k_simd_detect` fault-injection support.
- **Compiler & Verifier Second-Wave Performance Optimization (`src/k/compiler/{tc_state,tc_shrink,tc_ownership,tc_safety,cg_state,cg_emit,cg_frames}.k`)**:
  - Upgraded `tc_blk_last_use_exact` and `tc_loop_mentions_exact` to lazily allocated 4,096-slot / 3,072-ident exact open-addressing tables (`tc_hash12_slot` SMT-verified in `selfhost.k`, also removing `1.2 MB` from `k_globals_t`), added $O(1)$ `g_tc_blk_has_defer` skipping, enabled caching for 2-statement blocks, and rewrote `tc_node_exposes` as a single-pass 3-state walk.
  - Replaced 16-round full-AST `cap_infer_node` re-walks with single-pass `cap_collect_node` + integer edge-list fixed-point propagation (`cap_propagate_mask` SMT-verified with `prove(...) by(bit_vector)`).
  - Replaced full `g_tc_vars` scans in `tc_unthread_class` with a compact `g_tc_threaded_vars` index.
  - Restored `static K_INLINE` (`SPF_CINLINE`, 706 hot helpers) in `<stem>_common.h` for `--split-c > 1` builds (with `cg_merge_specs()` call-site rewriting in `cg_frames.k`), eliminating cross-shard call & TLS prologue overhead.
  - Measured Release (`-O3`) speedup on `src/k/selfhost.k`: `k check` **`7.27s` → `3.42s`** (`2.13×` faster; `4.63×` vs. pre-optimization `15.84s`), `k verify --solver builtin --stats` **`14.17s` → `3.60s`** (`3.94×` faster), full `-O2 --split-c 8` self-host codegen **`4.77s`**.
- **Parallel Multi-Core `k build --split-c <N> [-j N|auto]` & Incremental Shard Object Cache (`src/k/{build_flags,build_driver,cli_main,cli_help}.k`, `test/cli_split_c_e2e.py`, `docs/{,zh/}command_line.md`)**:
  - Enabled `--split-c <N>` (`1..64`) and `-j` / `--jobs N|auto` on `k build`, compiling C shards concurrently via `proc_spawn_ex` (`bd_clamp_shard_jobs` SMT-verified in `selfhost.k`) into content-addressed per-shard `.o`/`.obj` cache entries (`<builddir>/shards/s<ii>_<sha256>.{o,obj}`) across GCC, Clang, MSVC `cl.exe`, `clang-cl`, and WASI.
- **Native Backend `--backend=native` Parity (`src/k/compiler/mc_lower.k`, `test/diff_backends.py`)**:
  - Implemented `format(buf, ...)`, `resize(n[, fill])`, `pop_n(count)`, and `print(...)` for non-`u8` arrays/slices (`[e0, e1, ...]`), structs (`Name { v1, v2 }`), enums (`Enum.Var` / `Var { ... }`), and narrowed variants (`TY_VARIANT`) across ARM64 (macOS + Linux) and x86_64 (Linux + Windows); `samples/20_life.k` now compiles 100% natively (0 fallbacks) and `diff_backends.py` passes **40/40** sections across all 5 backends.

### Runtime Safety, Compiler/LSP 6.9× Speedup, Sharded `--split-c` Codegen, Native `f"..."` Parity & Expanded `k fix`

- **Runtime `stdin` Deadlock Fix on Exit/Abort (`src/runtime/runtime_impl.h`, `src/jit_runtime.c`, `test/runtime_kend_stdin_deadlock_test.py`)**:
  - Replaced `fflush(NULL)` with `fflush(stdout); fflush(stderr);` in `k_end()` and `k_jit_run()`, eliminating permanent macOS/BSD `flockfile(stdin)` deadlocks at 0% CPU when a background thread (such as `k lsp`'s stdin reader) is blocked on `stdin` while the main thread calls `exit()` or `abort()`.
- **Compiler & LSP Major Performance Optimization (`src/k/compiler/{tc_state,tc_types,tc_safety,tc_shrink,lsp_meta,lsp_finalize}.k`)**:
  - Added per-`TcStructInst` memoized caches (`reached_*`, `onearr_*`, `gselems_*`, `refpts_*`, `canon_tid`), primitive early-exits (`tc_kind_may_hold_array` / `tc_kind_may_reach_array` SMT-verified in `selfhost.k`), `tc_type_eq` struct/enum fast paths, canonicalized `tc_can_contain` / `tc_grow_shrink_contains_walk` / `tc_reaches_through_refs` keys, full-walk `tc_stable_ready` memoization, intrusive per-container `TcVar.store_head` linked lists for `tc_gr_holds`, intrusive `g_tc_fn_specs[fn_id]` traversal in `lsp_collect_spec_lines`, and lazy per-file `LspFnExtCache` indexing in `lsp_fns_around`.
  - Measured Release (`-O3`) speedup: `k lsp` analysis on `kgame` dropped from **`26.15s` → `3.77s` (`6.94×` faster)**; `k check src/k/selfhost.k` dropped from **`15.84s` → `7.27s` (`2.18×` faster)**.
- **Sharded C11 Codegen (`--split-c <N>`) & 8-Shard Parallel Bootstrap (`src/k/compiler/cg_*.k`, `src/k/{selfhost,cli_main,cli_help}.k`, `src/runtime/runtime{,_tasks}.h`, `src/jit_runtime.c`, `bootstrap/k_selfhost_{h,common.h,00..07.c}`, `CMakeLists.txt`, `test/cli_split_c_e2e.py`, `docs/{,zh/}command_line.md`)**:
  - Added `--split-c <N>` (`1..64`, default `1`, with `cg_split_c_valid` and `cg_shard_bucket` SMT-verified in `selfhost.k`) emitting a shared `<stem>_common.h` plus `N` balanced C translation units (`<stem>_00.c`..`<stem>_{N-1}.c`) for deterministic parallel multi-core C compilation.
  - Replaced the single `60.64 MB` `bootstrap/k_selfhost.c` seed with 8 shards (`7.0–8.2 MB` each), eliminating GitHub `GH001` >50 MB push warnings and enabling parallel Stage-0 and Stage-1 builds with a verified 10/10 byte-for-byte 3-stage fixed point.
- **Native Backend `B_STR` / `f"..."` Parity (`src/k/compiler/mc_lower.k`, `test/diff_backends.py`)**:
  - Implemented `B_STR` (`str(...)` and `f"..."` string interpolation for `const u8[:]`, `u64`, `i64`, `bool`, `f64`) across ARM64 (macOS + Linux AAPCS64) and x86_64 (Linux SysV + Windows x64), plus fixed Linux ARM64 `fmov d0` marshaling in `__k_rt_print_f64`; enabled `check_native=True` on `diff_backends.py` section #39 (39/39 full 5-backend parity).
- **Expanded `k fix` Machine-Applicable Quick Fixes (`src/k/compiler/{ast,parser,tc_check,tc_safety}.k`, `test/cli_fix_e2e.py`)**:
  - Added exact `TK_FN` keyword tracking (`fn_kw_line`/`fn_kw_col`) and zero-false-positive auto-fixes for missing `recursive` modifiers on recursive call cycles (`pure fn` → `pure recursive fn`) and unambiguous explicit `as <T>` casts on narrowing/sign/float-to-int/f64-to-f32 conversions.

## v0.9.4 (2026-12-26)

### LSP Stability & Runtime Determinism

- **LSP 2 GB Data Stack Overflow & Variant Header Panic Fix (#1, `src/k/compiler/{lsp_analysis,lsp_meta,lsp_finalize}.k`, `test/lsp_deep_call_chain_regression.py`)**:
  - Added per-node 2-bit visited table `g_lb_mark_seen` (with `[SMT-Verified (builtin)]` `lsp_mark_bit`) in `lsp_mark_clone` to eliminate $O(2^D)$ duplicate traversal of `ci.val_args` + `cd.args`/`n.a` on deeply nested call and fluent UFCS builder chains (e.g. KGame/KGPUI widget trees).
  - Fixed `LO_DOT` `TCNF_VARIANT_CONST` finalization to map `g_tc_nsym[cd]` (`EnumInstId`) through `g_tc_einsts[ei].en_id` instead of indexing `g_ast_enums` directly, and bounds-checked `lsp_fmt_variant_header`.
- **100% Coverage Gate Runtime Determinism (`src/runtime/{runtime,runtime_os}.h`, `test/runtime_unit_test.c`)**:
  - Removed redundant post-`Sleep` deadline early-break in Win32 poll loop (fixing cancel-vs-deadline race and timer-granularity flake) and added deterministic `rt.simd.sim_avx512` fault-injection coverage in `k_simd_detect` across AVX-512 and non-AVX-512 x86-64 runners.

### Vibe-Native AI Toolchain (`k mcp`, `k fix`, Repair Hints, Test Diffs, `f"..."`, `match` Guards/`..=`, `@derive(Default)` & `k new --ai`)

- **Built-in Pure-K MCP Server (`k mcp`, `src/k/cli_mcp.k`, `src/k/cli_{main,help}.k`, `test/cli_mcp_e2e.py`)**:
  - Added a zero-dependency pure-K stdio JSON-RPC 2.0 MCP server (`k mcp [--workspace dir] [--stdlib dir]`) exposing 9 structured AI tools (`k_api`, `k_check`, `k_fix`, `k_verify`, `k_ide`, `k_query`, `k_test`, `k_claims`, `k_format`) with an in-memory warm `lsp_workspace` cache for fast `k_ide` queries and automatic invalidation on `k_fix` / `k_format` edits (`mcp_tool_id_valid` and `mcp_clamp_timeout_ms` SMT-verified in `selfhost.k`).
- **Auto-Heal Compiler CLI & Expanded Machine-Applicable Quick Fixes (`k fix`, `src/k/cli_fix.k`, `src/k/compiler/{tc_check,tc_safety}.k`, `test/cli_fix_e2e.py`)**:
  - Added `k fix [file.k|dir] [--dry-run] [--json] [--max-passes N] [--stdlib dir]` applying non-overlapping compiler `"fixes"` in reverse byte order across cascading convergence passes (`fix_clamp_passes` and `fix_ranges_disjoint` SMT-verified in `selfhost.k`).
  - Expanded machine-applicable quick fixes to cover immutable binding mutation (`let` → `var`, `immutable_binding`), unique bounded Levenshtein `<= 2` typo suggestions on identifiers and calls, missing stdlib `import <mod>;` insertion on qualified identifiers/calls, and forgotten `?` error propagation on fallible return/assignment/call-argument expressions (`tc_safety.k`), converging multi-pass chains (`?` → `fails { E }` → `needs { Fs }`) automatically.
- **AI-Actionable Proof Repair Hints & Structured Test Diffs (`src/k/verify_smt.k`, `stdlib/testing.k`, `src/k/cli_test.k`)**:
  - Added `"hint"` repair guidance on every non-passing obligation (`Counterexample`, `Weak-Spec`, `Vacuous`, `Unknown`) in `k verify --json`.
  - Added `testing::check_eq_str` / `testing::expect_eq_str` emitting structured `K_TEST_DIFF_JSON=` markers parsed into `"diff": { "kind", "expected", "actual", ... }` inside `k test --json` (shared with inline snapshots).
- **Additive Language Ergonomics (`src/k/compiler/{token,lexer,ast,parser,clone,dump,tc_check,derive_lower}.k`, `src/k/{verify_native,verify_smt}.k`, `tree-sitter/`, `test/stdlib/stdlib_wave40_v16_vibe_test.k`, `test/diff_backends.py`)**:
  - Added `f"..."` string interpolation (`f"hello {name}, {a + b}"` with `{{`/`}}` escapes, desugared to `str(...)` while preserving verbatim layout for `k format`).
  - Added `match` arm guard clauses (`pat if cond => expr`, including payload binders and byte-slice patterns) and inclusive range patterns (`lo..=hi`), fixing exclusive vs. inclusive range bounds across `verify_native.k`, `verify_smt.k`, and `--emit-bmc` (`builtin` + `z3` `--cross-check` 0 disagreements, all 5 backends passing in `diff_backends.py` #39).
  - Added `@derive(Default)` (`pure fn <Struct>_default() -> <Struct>`, `dl_mask_valid` / `dl_has_flag` SMT-verified in `selfhost.k`) and updated Tree-sitter grammar, highlights, and corpus (49/49 passing).
- **Vibe-Native Project Scaffolding & Doc-Test Overlay (`k new --ai` / `k init --ai`, `src/k/cli_project.k`, `src/k/cli_test.k`, `test/cli_new_ai_e2e.py`)**:
  - Added `--ai` scaffolding generating `AGENTS.md`, `k.kcl` (capability budgets + `tasks`), `@derive(Eq, Default) readonly struct`, `nowrap pure fn` with `requires`/`ensures` and executable `/// ```k run` doc tests, plus inline snapshot & `prop_*` starter tests; extended `k test --doc` to overlay files containing `fn main()`.
- **Enterprise GA Sign-Off Hardening (`bench/coverage_audit.py`, `scripts/ga_audit_bundle.py`, `test/soak/run_soak.py`, `verification/ga-v1.0/SOAK_168H_HANDOFF.md`)**:
  - Restored **100.0% spec citation hygiene** (`75 / 75`, `0` broken citations across Waves 30, 31, 35, 37).
  - Added `scripts/ga_audit_bundle.py` producing a SHA-256 checksummed 11-artifact GA-2b external security audit handoff bundle, and hardened `test/soak/run_soak.py` with direct file-backed stdout (`--stdout-file` / `--finalize-from-stdout`).

### Contract Interface, Stateless LSP Navigation, Inline Snapshots, Doc Tests, `readonly` & Byte-Slice `match`

- **P0 Contract Interface Summary & API Diff Gate (`k api`, `src/k/cli_api.k`, `src/k/cli_{main,help}.k`, `test/cli_api_ide_e2e.py`)**:
  - Added `k api [file.k|dir] [--write out.ki] [--check out.ki] [--only prefix] [--include-docs] [--json] [--stdlib dir] [--offline]` emitting deterministic, token-efficient `.ki` contract summaries of types, enums, `readonly` structs & `struct invariant`s, globals, and function signatures (`pure`/`checkfree`/`abortfree`/`total`/`nowrap`, `fails { ... }`, `needs { ... }`, `requires`/`ensures`/`decreases`), excluding stdlib noise and compiler-generated `__k_res_*` wrappers.
  - Added `--check <file.ki>` unified line-diff gate failing with exit `1` on API drift, plus SMT-verified `api_entry_kind_valid` in `selfhost.k`.
- **P0 Stateless CLI Semantic Navigation (`k ide`, `src/k/cli_ide.k`, `src/k/compiler/lsp_workspace.k`, `src/k/cli_{main,help}.k`, `test/cli_api_ide_e2e.py`)**:
  - Added `k ide <outline|def|refs|hover|symbols> <target> [--json] [--stdlib dir]` reusing the pure-K LSP analyzer headlessly (`g_lw_headless = true`, zero persistent JSON-RPC process, Windows `C:\...` path safe, SMT-verified `ide_to_zero_based`).
- **P0 Inline Snapshot Testing (`stdlib/testing.k`, `src/k/cli_{test,help}.k`, `test/stdlib/stdlib_wave39_snapshot_readonly_match_test.k`, `test/cli_api_ide_e2e.py`)**:
  - Added `testing::check_snapshot`, `testing::expect_snapshot`, and `testing::suite_expect_snapshot` with `K_TEST_SNAPSHOT_OUT` recording and `k test -u` / `--update` / `--update-snapshots` atomic inline literal rewriting (reporting `updated N snapshot(s)` and `"snapshots_updated": N` in `--json`; 100.00% line coverage).
- **P1 Executable Doc Tests (`k test --doc`, `src/k/cli_{test,help}.k`, `test/cli_api_ide_e2e.py`)**:
  - Added `k test --doc` scanning `///` doc comments for fenced ```` ```k ```` (`run`, `check`, `compile_fail`, `ignore`) blocks, hoisting `import` statements, auto-wrapping snippets without `fn main()`, and executing them through the parallel `k test` runner (`-j`, `--json`, `--filter`, `--fail-fast`, `--timeout`).
- **P1 `readonly` Struct & Field Encapsulation (`src/k/compiler/{ast,parser,dump,tc_check}.k`, `src/k/cli_diag.k`, `tree-sitter/{grammar.js,queries/highlights.scm}`, `test/stdlib/stdlib_wave39_snapshot_readonly_match_test.k`)**:
  - Added contextual `readonly` modifier supporting both struct-level (`readonly struct S`, `readonly root struct S`, `@derive(...) readonly struct S`) and field-level (`readonly balance: i64 = 0`) encapsulation while keeping fields literally named `readonly: bool` valid.
  - Enforced owner-namespace/file construction and mutation rules in `tc_check.k`, emitting structured `"code": "readonly_violation"` diagnostics on external construction or field mutation.
- **P1 Byte-Slice `match` Pattern Matching + `checkfree` BCE & Native SMT (`src/k/compiler/{ast,parser,dump,tc_check}.k`, `tree-sitter/grammar.js`, `test/stdlib/stdlib_wave39_snapshot_readonly_match_test.k`, `test/diff_backends.py`)**:
  - Extended `match` on `const u8[:]` / `u8[:]` / `u8[N]` / `u8[..N]` / `u8[>..]` to support exact string literals (`"GET", "HEAD"`), string prefix + tail slice binding (`"POST ", ..rest`), and byte/array destructuring (`[0x16, 0x03, ver, ..body]`, `['O', 'K']`, `[_, b1, ..]`, `[]`).
  - Desugared in `tc_check_match` into length-guarded `if`/`else` chains so all 5 backends (including `--backend=native`), `checkfree` BCE (0 kept bounds checks), and `k verify --cross-check` (`builtin` + `z3`) work automatically.

### `errdefer` + `fails` Soundness, Z3 Cross-Check Parity, Thread-Safe `provide { Net, Console }`, `k.kcl` Capability Ceilings & Linux ARM64 Native ELF64

- **P0 `errdefer` + `fails { ... }` / `T?` Semantics & Verifier Soundness (`src/k/compiler/{ast,tc_check,cg_body,mc_lower}.k`, `src/k/{verify_native,verify_smt}.k`, `test/stdlib/stdlib_wave38_errdefer_fails_test.k`)**:
  - Marked error-path `NK_RETURN` nodes (`NF_FLAG1`) across `fail expr;`, `?` error propagation (single & multi-error widening), and `T?` `?` propagation so `errdefer` cleanups fire on every error exit in sync functions, inline blocks, `async fn`, and `--backend=native` while skipping normal `Ok` exits.
  - Wired `errdefer` (`NF_FLAG0`) awareness into both `verify_native.k` and `verify_smt.k` (`on_error` unwinding), proving Ok-path postconditions skip `errdefer` while error paths execute it in LIFO order.
- **P0 `--solver z3` & `--cross-check` Parity (`src/k/verify_smt.k`, `src/k/verify_native.k`)**:
  - Added contiguous nested scalar ADT field layouts, uncontracted `fails` callee summaries, CPS modular `?` propagation, and nested ADT return handling in `verify_smt.k`, plus `NK_MATCHEXPR` recursion in `vn_ast_mentions_result`.
  - Both `stdlib_wave37_verify_fails_modular_test.k` and `stdlib_wave38_errdefer_fails_test.k` now verify under `--cross-check` (`builtin` + `z3`) with `0 disagreements` and `0 unknowns`.
- **P0 Thread-Safe `provide { Net }` & Transparent `provide { Console }` (`src/runtime/runtime{_impl,_ext,_os}.h`, `stdlib/{testing,http/client}.k`, `src/k/compiler/tc_check.k`, `verification/provide_det_async.tla`)**:
  - Migrated `http::Loopback` (`provide { Net = lb }`) from module globals to mutex-protected, refcounted TLS runtime slots (`k_provide_net_*`) and wired `testing::CaptureConsole` (`provide { Console = cap }`) into `k_out_bytes` (`print`), `k_os_write_stdout`, and `k_os_write_stderr` (`k_provide_console_*`).
  - Added both `vcon` and `vnet` to `k_provide_bundle` so all 6 hermetic capabilities (`Fs`, `Clock`, `Env`, `Rand`, `Net`, `Console`) are thread-safe and inherited cleanly across `thread_spawn` (verified in TLC `verification/provide_det_async.tla` with 6/6 planted mutants caught).
- **P0 `k.kcl` `package { capabilities = "..." }` Enforcement (`src/k/{project_manifest,project_graph,program_load,cli_diag}.k`, `src/k/compiler/{program,lsp_workspace,tc_ownership}.k`, `test/cli_test_parallel_cov_e2e.py`)**:
  - Parsed and validated `package { capabilities = "..." }` (rejecting unknown capability names, supporting `""` for pure-only ceilings, preserving unrestricted default when omitted) with SMT-verified `kp_cap_bit`, and enforced per-package capability ceilings for both root packages and dependencies in compiler and LSP (`"code": "cap_budget_exceeded"`).
- **P1 Machine-Applicable Quick Fixes & 3-Stage Bootstrap Refresh (`src/k/compiler/{tc_check,tc_state,tc_safety}.k`, `bootstrap/k_selfhost.{c,h}`, `test/lsp_code_action_test.py`)**:
  - Added machine-applicable quick fixes for `fail expr;` undeclared errors (insert `, E` into `fails { ... }`) and redundant `as T` cast warnings (remove ` as T`), and refreshed `bootstrap/k_selfhost.{c,h}` after 3-stage self-hosting fixed-point verification (`sha256(Stage-2) == sha256(Stage-3)`).
- **P1 Native Backend Linux ARM64 ELF64 PIE & Composite Equality (`src/k/compiler/{mc_isa,mc_elf,mc_lower}.k`, `src/k/cli_main.k`, `test/diff_backends.py`)**:
  - Added `--backend=native --target aarch64-unknown-linux-gnu` (`linux-arm64`, `EM_AARCH64 = 183`, `/lib/ld-linux-aarch64.so.1`, 64KB segment alignment, `R_AARCH64_GLOB_DAT = 1025`, 12-byte ARM64 PLT stubs, and Linux ARM64 host auto-detect), verified natively on Linux ARM64.
  - Unified recursive value equality (`mc_emit_val_eq_at`) in `--backend=native` supporting payload `enum` `==`/`!=`, composite-element slices/arrays (structs, payload enums, floats, nested slices), and `errdefer` + `fails`.

### Compiler Correctness, Full Hermetic Sandbox, Machine-Applicable Quick Fixes, Parallel/Coverage `k test` & Modular `fails` SMT

- **P0 Compiler Correctness & Extended `@derive` (`src/k/compiler/{lsp_workspace,fails_lower,derive_lower}.k`, `test/stdlib/stdlib_wave35_derive_ext_test.k`, `test/errors_tc/derive_unsupported_field.k`)**:
  - Wired `comp_lower_derive_all()` and `comp_lower_refinements()` into `lsp_workspace.k` so `k lsp` has zero false diagnostics and full hover/completion on `@derive(...)` functions and refinement aliases.
  - Fixed `comp_lower_refinements()` on `fails { ... }` functions to inspect `f.fails_ok_ty` and wrap injected postconditions with `fl_wrap_fails_ensures` (proving `[SMT-Verified (builtin)]` on refined `fails` returns).
  - Extended `@derive` with `Debug` (`<Struct>_fmt`) and `Hash` (`pure fn <Struct>_hash`, FNV-1a), added fieldless `enum`, primitive fixed/growable array, and nested struct JSON support, and made unsupported field types fail closed with explicit compile-time diagnostics.
- **Complete Deterministic Sandbox (`provide { Env, Rand }` + Child-Thread Inheritance) (`src/runtime/runtime_{h,threads.h,ext.h,os.h}`, `src/k/compiler/tc_check.k`, `stdlib/testing.k`, `verification/provide_det_async.tla`, `test/stdlib/stdlib_wave36_provide_env_rand_threads_test.k`)**:
  - Added `testing::FakeEnv` and `testing::FakeRng` (`provide { Env = fenv, Rand = &rng }`), hooked into `k_os_getenv`/`setenv`/`unsetenv` and `k_os_random_bytes`/`k_os_random_u64` across POSIX, Win32, and WASI.
  - Made virtual `Fs`/`Clock`/`Env`/`Rand` slots mutex-protected and reference-counted, capturing active `provide` bindings at `thread_spawn` and inheriting them safely inside child OS threads with automatic detach on thread exit (verified in TLC `verification/provide_det_async.tla` with 5/5 planted mutants caught).
- **Machine-Applicable Diagnostic Fixes & LSP Quick Fixes (`src/k/compiler/{ast,parser,tc_ownership,tc_check,program,lsp_workspace,lsp_server}.k`, `src/k/{cli_main,cli_diag,lsp_features}.k`, `test/lsp_code_action_test.py`)**:
  - Added additive `"fixes": [{ "title", "edits": [{ "file", "line", "col", "endLine", "endCol", "replacement" }] }]` to `k check --diagnostics json` for `cap_missing` and `unhandled_failure`, and wired `textDocument/codeAction` (`codeActionProvider: true`) in `k lsp`.
- **Parallel `k test -j / --jobs` & Project-Wide `k test --coverage` (`src/k/cli_{test,help}.k`, `test/cli_test_parallel_cov_e2e.py`)**:
  - Eliminated global parent `setenv("K_TEST_CASE_FN", ...)` race via per-child `env_nul` in `proc_spawn_ex`, added non-blocking parallel worker pool (`-j <1..64|auto>` / `--jobs`, default `1`) with deterministic discovery-ordered output and `--fail-fast`, and added `k test --coverage` aggregating LLVM `.profraw` data into text & `--json` `"coverage"` summaries (`test_effective_jobs` SMT-verified in `selfhost.k`).
- **Native SMT Verifier for Multi-Error `fails`, Payload Errors & Modular `?` (`src/k/verify_native.k`, `test/stdlib/stdlib_wave37_verify_fails_modular_test.k`)**:
  - Extended `vn_is_scalar_adt_enum` to recursive nested scalar ADTs (handling multi-error `fails { E1, E2 }` wrapper enums and payload errors), added CPS modular `?` propagation lowering in `vn_tr_block_ex`, and optimized ITE/boolean cube-splitting in `vn_explore_cubes` so `modular_pipeline` proves `[SMT-Verified (builtin)]` with `0` unknowns while rejecting broken specs with concrete counterexamples.
- **Pure-K Native Machine Code Backend Parity (`src/k/compiler/mc_lower.k`, `test/diff_backends.py`)**:
  - Added fieldless `enum` equality, recursive nested composite struct equality, and fixed-layout `root struct` support to `--backend=native` (verified across all 36 E2E suites in `test/diff_backends.py`).

### Hermetic `provide` DI, Property-Based Testing, `@derive`, Single-File `--embed`, `--target ape`, PG `COPY`, Redis Cluster & TLS 1.3 HRR/OCSP

- **Transparent Scoped Service Injection & Deterministic Async Scheduling (`src/runtime/runtime_{h,threads.h,ext.h,os.h}`, `src/k/compiler/tc_{check,ownership}.k`, `stdlib/{testing,http/client}.k`, `verification/provide_det_async.tla`)**:
  - Upgraded `provide { Fs = mem, Clock = &clk, Net = lb } { ... }` to automatically install thread-local scoped providers with `defer` stack restoration (zero overhead when inactive): unmodified `os::*` file ops transparently route to `testing::MemFs`, `clock_ns`/`sleep_ms`/`delay_ms`/`tasks::race`/`tasks::timeout` run instantaneously and deterministically on a virtual timer wheel (`testing::FakeClock`), and `http::request` short-circuits to in-memory `http::Loopback` with zero TCP sockets.
  - Formally verified deterministic virtual timer advancement, winner-cancels-loser draining, and clock scope restoration with TLC in `verification/provide_det_async.tla` (all 3 planted mutants caught) + `test/stdlib/stdlib_wave31_provide_hermetic_test.k`.
- **First-Class Property-Based Testing (`prop_*`) with Integrated Choice-Stream Shrinking & `--replay` (`stdlib/testing.k`, `src/k/cli_{test,help}.k`, `test/prop_shrink_e2e_test.py`)**:
  - Added `testing::ShrinkTape`, 3-phase shrinking (zeroing, overflow-safe `shrink_mid_u64` binary search, suffix trim), `prop_check`/`prop_assert` trailing-block runners, `k test` discovery of `fn prop_*`, `--replay <spec>` / `--prop-iters <n>`, and structured `"seed"`/`"replay"` fields in `k test --json` (`9/9` builtin SMT proofs in `stdlib/testing.k`, `100.00%` line coverage).
- **Closed, Verifiable Built-in `@derive(Eq, Json, SqlRow)` Pass (`src/k/compiler/derive_lower.k`, `stdlib/sql.k`, `test/stdlib/stdlib_wave33_derive_test.k`)**:
  - Added zero-proc-macro AST desugaring pass synthesizing `<Struct>_eq`, `<Struct>_to_json`, `<Struct>_from_json` (honoring `@JsonName`), and `<Struct>_from_row` (honoring `@Column` over typed `sql::Row`), verified via `k verify --solver builtin` (`100.00%` line coverage).
- **Native SMT Prover Support for `fails { ... }` & Pure-K Bounded Model Checker (`src/k/compiler/fails_lower.k`, `src/k/verify_native.k`, `stdlib/verify/model.k`, `test/stdlib/stdlib_wave34_verify_model_test.k`)**:
  - Rewrote value-returning `fails { ... }` `ensures` contracts into `.Ok __k_ok => P(__k_ok.val)` and extended `vn_is_scalar_adt_enum` to fieldless error enums so `k verify --solver builtin` natively proves Ok-path postconditions and overflow-freedom on `fails` functions.
  - Added pure-K BFS finite-state model checker `stdlib/verify/model.k` (`verify::check_model` with invariant checking, deadlock detection, and shortest counterexample trace reconstruction; `3/3` SMT proofs, `100.00%` line coverage), bringing `test/stdlib_verify_gate.py` to **503 SMT-verified core stdlib obligations across 141 target groups**.
- **CI ASan Acceleration & TLS 1.3 RFC 8446 `HelloRetryRequest` (`stdlib/tls.k`, `.github/workflows/{ci,fuzz}.yml`)**:
  - Added RFC 8446 §4.1.4 / §4.4.1 `HelloRetryRequest` (`HRR`) support in `stdlib/tls.k` (interoperating cleanly with Go 1.26.12 `X25519MLKEM768` + `P-384` initial `key_share`).
  - Separated uninstrumented `k_stage0` bootstrap host (`-DK_BOOTSTRAP_EXE`) from ASan+UBSan-instrumented Stage-1 `k` + runtime + fuzz targets in CI workflows.
- **Native Single-File Asset Embedding (`k build --embed <dir>`, `src/k/embed_pack.k`, `stdlib/embed.k`, `src/runtime/runtime_{ext,os}.h`, `test/embed_ape_e2e_test.py`)**:
  - Added deterministic directory walker & stored PKZIP packer emitting code-sign-safe read-only binary sections (`__DATA,__k_assets` on Apple, `.k_assets` on ELF, `.kassets` on MSVC, `.rodata` on WASI/APE) and zero-I/O pure-K `embed` stdlib module (`has_assets`, `archive_bytes`, `asset_count`, `exists`, `read_bytes`, `read_text`, `list_paths`, `normalize_path`) with `8/8` builtin SMT proofs and `100.00%` LLVM line coverage.
- **Opt-In Actually Portable Executable Target (`k build --target ape`, `src/k/{build_flags,build_driver,cli_main,cli_doctor,cli_help}.k`)**:
  - Added `cosmocc` (`COSMOCC_PATH`) toolchain discovery, `-ape` runtime cache isolation, `.com` default output suffix, `#elif defined(__COSMOPOLITAN__)` host-OS reporting, `k doctor` probe, and composability with `--embed <dir>`.
- **PostgreSQL `COPY IN` / `COPY OUT` Streaming (`stdlib/net/{pgwire,pg}.k`, `test/stdlib/stdlib_wave30_v11_middleware_tls.k`)**:
  - Added wire v3 `CopyData`/`CopyDone`/`CopyFail`/`CopyInResponse`/`CopyOutResponse` codecs and client streaming APIs (`copy_in_start`/`data`/`done`/`fail`, `copy_out_start`/`read`) with formal format/length contracts (`100.00%` line coverage).
- **Redis Cluster & Sentinel Support (`stdlib/net/redis.k`)**:
  - Added CRC16-CCITT `{hashtag}` `hash_slot` (`0 <= slot < 16384` proved), `parse_redirect` (`MOVED`/`ASK`), bounded `exec_cluster` (with `ASKING` handshake), and `sentinel_get_master` (`100.00%` line coverage).
- **TLS 1.3 Wire OCSP Stapling & Server P-256 Key-Share Fallback (`stdlib/tls.k`)**:
  - Added `status_request` (`0x0005`) ClientHello advertising, `append_certificate_msg_ocsp`, `extract_stapled_ocsp`, `client_handshake_ocsp_async` (enforcing `RevocationPolicy` during handshake), and `parse_client_hello_ex` + `server_handshake_async` secp256r1 (`0x0017`) ECDHE fallback (`17/17` builtin SMT proofs, `100.00%` line coverage).
- **CI, ASan & 100% Coverage Hardening (`src/k/compiler/cg_values.k`, `.github/workflows/fuzz.yml`, `test/runtime_unit_test.c`, `test/stdlib/stdlib_tls_security.k`, `test/tls_matrix_interop.py`)**:
  - Eliminated loop-scoped ASan `stack-use-after-scope` in `cg_store_whole` by emitting direct single `K_MEMCPY(p, &v, sz);` and configured `clang` + `ASAN_OPTIONS=handle_segv=0:allow_user_segv_handler=1` in `.github/workflows/fuzz.yml`.
  - Closed all 53 missed coverage lines (`stdlib/tls.k` sync path + `src/runtime/runtime_os.h` POSIX bind/send edge cases) and fixed broken spec citation in `stdlib_wave9_xchacha_sha3_html_headers.k` (`0` broken citations).

## v1.0.1-rc.1 (2026-12-23 — Enterprise GA Release Candidate)

**Enterprise GA (`v1.0.1-rc.1`) Freeze Candidate** — completing all in-repo Enterprise GA engineering gates (**Phase 0, GA-1, GA-2a, GA-3, GA-4, GA-5a, GA-5c**) plus Blood-inspired language & toolchain milestones (**M1–M4**), sharpening K's core scope as a general-purpose systems & cloud infrastructure language (removing domain-specific AI/GPU inference backends, ONNX Runtime, inference gateway, `--profile cloud`, `stdlib/tensor.k`, and `k_dlpack_*` from core/stdlib), fixing a real microarchitectural timing side-channel in `k_ct_eq`, eliminating long-running pool growth in `kv_store`/`http.health`/`http.idempotency`, adding constant-time NIST P-256 ECDHE & MySQL 8.4 `caching_sha2_password` protocol support verified live against all 4 real database/middleware containers, achieving **484 `SMT-Verified` core stdlib obligations across 135 target groups** (plus `134` new compiler/testing obligations with `0` `--cross-check` disagreements), **61 Z3 soundness theorems + 2 real-TLC TLA+ specs (`ClaimsCacheProtocol` & `SupplyChainInstall`)**, **tree-sitter 48/48 corpus & 4,071 repo `.k` files clean**, **3-stage byte-identical self-hosting fixed point (`FIXED_POINT_IDENTICAL`)**, **bit-for-bit two-lane reproducible core release (`SHA-256: 7347bd08...`)**, **ASan+UBSan+LSan clean runs**, **4-platform verification (macOS ARM64, Linux ARM64, Windows 11 AMD64, WASI `wasm32-wasip1`)**, and **100.00% diff coverage** across `S3:runtime`, `S5:stdlib_k`, `S7:vscode`, and `S8:scripts`:

- **Core Scope Focus**:
  - Removed domain-specific AI/GPU inference runtime, ONNX Runtime integration, inference gateway, `--profile cloud`, `stdlib/tensor.k`, and `k_dlpack_*` from `klang` core, Cordis, scripts, CI, and bilingual docs (208 zero-dependency pure-K stdlib modules).
- **GA-1 Production Database & Middleware Drivers (`stdlib/sql.k`, `stdlib/net/{pg,mysql,redis,kafka}.k`, `test/ga1_live_containers.py`, `.github/workflows/ci.yml`)**:
  - Added pure-K TLS 1.3 upgrades, `context::Context` deadline/cancellation propagation, and `sql::Params`/`TxState`/`ConnPool` integration across `net.pg` (`connect_scram_tls`, `query_ctx`, `begin_tx`/`commit_tx`/`rollback_tx`), `net.mysql` (`connect_tls`, `query_ctx`, MySQL 8.4 `caching_sha2_password` fast-auth `0x01 0x03` & TLS full-auth `0x01 0x04`), `net.redis` (`connect_tls`, `exec_ctx`, Pub/Sub `subscribe`/`read_pubsub_ctx`), and `net.kafka` (TCP `Client`, `api_versions_ctx`, `metadata_ctx`, `encode_produce_v0_req`/`encode_fetch_v0_req`).
  - Added CI job `ga1_db_interop` and verified live Docker E2E against all 4 real engines (`postgres:16-alpine` TLS 1.3 `prime256v1` + SCRAM-SHA-256, `mysql:8.4` TLS 1.3 cold `caching_sha2_password` full-auth, `redis:7-alpine`, `apache/kafka:3.8.0` KRaft).
- **GA-2a System Roots, P-256 ECDHE, Cross-Impl TLS Matrix & Constant-Time Fix (`src/runtime/runtime_{ext,os}.h`, `stdlib/{crypto,tls}.k`, `test/tls_matrix_interop.py`, `test/ct_sidechannel_test.py`, `docs/security_audit_brief.md`)**:
  - Added cross-platform read-only OS root CA loader `k_os_load_system_roots` (macOS `Security.framework` Keychain, Linux PEM bundles, Windows `crypt32.dll`, `SSL_CERT_FILE`), `tls::TrustStore` (up to 512 roots), and fail-closed `RevocationPolicy` (`REVOCATION_NONE`/`REVOCATION_CRL`/`REVOCATION_OCSP_STAPLED`).
  - Added pure-K constant-time NIST P-256 ECDH (`crypto::p256_scalar_mul`, `crypto::p256_ecdh`) and dual `X25519 (0x001d)` + `secp256r1 (0x0017)` `key_share` in `stdlib/tls.k`.
  - Fixed a real microarchitectural timing side-channel in `k_ct_eq` (`|t|=24.05` -> `|t|=1.01` on Apple Silicon; `0` variable-time division ops in `-O2` ASM) and verified bidirectional + mTLS interop against OpenSSL 3.x and Go `crypto/tls`.
- **GA-3 Runtime Profiler, Crash Symbolization & Continuous Fuzzing (`src/runtime/runtime_{impl,os}.h`, `stdlib/diag/pprof.k`, `src/k/cli_main.k`, `.github/workflows/fuzz.yml`)**:
  - Added `k_prof_start`/`k_prof_stop` (`ITIMER_PROF`/`SIGPROF` ring buffer), `k_rt_mem_snapshot` (JSON data/task-region stats), `k_rt_backtrace`, opt-in `K_BACKTRACE=1` crash dump, `k symbolize <binary> <trace-file>` (`atos`/`llvm-symbolizer`/`addr2line`), and nightly ASan+UBSan fuzzing workflow.
- **GA-4 & GA-5 Supply Chain Security, Compatibility Lock, LTS & Soak (`src/k/{cli_update,project_cli}.k`, `.github/workflows/release.yml`, `specs/tla/SupplyChainInstall.tla`, `test/compat_v1_gate.py`, `test/soak/run_soak.py`, `docs/LTS.md`, `docs/zh/LTS.md`)**:
  - Added release CycloneDX 1.5 SBOM + Sigstore Cosign OIDC keyless `.bundle`, `k update --verify-sig` / `KLANG_VERIFY_PUBKEY` fail-closed Ed25519 verification, `k sbom [-o file]`, signed `k publish --registry --sign-key`, real-TLC verified `SupplyChainInstall.tla` (1,716 states / 3 mutants caught), and verified air-gapped offline install drill (**GA-5c**).
  - Locked 31 Tier-1 stdlib modules in `test/compat_v1/stdlib_api_v1.lock`, added `test/compat_v1_gate.py`, published bilingual `LTS.md`, and delivered multi-platform fault-injecting soak harness `test/soak/run_soak.py` (including in-place overwrite & full in-memory pool compaction fix in `stdlib/storage/kv_store.k` caught during 168h soak).
- **Blood-Inspired Language & Toolchain Optimizations (M1–M4, 100% `v1.0` Backwards-Compatible)**:
  - **M1 Definition-Addressed Store & Modular `builtin-v6` Proof Cache (`src/k/def_store.k`, `src/k/cli_query.k`, `src/k/verify_smt.k`, `src/k/cli_diag.k`, `src/k/cli_test.k`)**: Added canonical `sig_hash`/`body_hash` indexing in `.k/store/v1`, function-scoped modular proof cache (`builtin-v6`), `k query` (`list`/`def`/`callers`/`callees`/`impact`/`caps`/`store-sync`/`store-diff`), `k test --affected`, and stable JSON diagnostic `"code"` fields.
  - **M2 Checked Error Sets (`src/k/compiler/fails_lower.k`, `parser.k`, `tc_check.k`)**: Added `fails { E1, E2 }`, `fail expr;`, postfix `?` (both `fails` subset-to-superset widening and `T?` optionals), `catch [|e|] body`, and `??` lowered to standard K `enum` + `match` with 3-backend parity (TinyCC JIT, C11, `--backend=native`), `defer` LIFO unwind, and `async fn` `(await ...)?`.
  - **M3 Static Typed Capabilities (`src/k/compiler/tc_ownership.k`, `bce.k`, `project_manifest.k`)**: Added 10 static capabilities (`Fs`/`Net`/`Clock`/`Rand`/`Env`/`Proc`/`Console`/`Threads`/`Ffi`/`Async`, generalizing `pure fn`), `needs { ... }`, `default needs { ... };`, lexical `provide { Cap = expr } { body }`, transitive call-graph fixed-point inference, `k claims --json` `"capabilities"` manifest, `k query caps`, and `k.kcl` `capabilities`.
  - **M4 Refinement Aliases, Deterministic Testing & Z3 Proofs (`stdlib/testing.k`, `test/formal/blood_optimization_soundness.py`)**: Added `type T = Base where expr;` refinement aliases lowered onto K's builtin SMT prover (`requires`/`ensures`/`invariant`), deterministic `testing::{Tape, FakeClock, MemFs, CaptureConsole}` + `k test --seed <u64>`, updated `tree-sitter` grammar (`48/48` corpus + `4,071/4,071` repo `.k` files clean) & Helix/VS Code highlights, and 10 Z3 UNSAT soundness theorems (total **61 Z3 theorems + 2 TLA+ specs** in `verification/verify_all.py`).
  - **Long-Running Server Pool Hardening (`stdlib/storage/kv_store.k`, `stdlib/http/health.k`, `stdlib/http/idempotency.k`)**: Fixed unbounded append-only pool growth on key overwrites and TTL-recycled slots via in-place reuse and full in-memory compaction inside `kv_store::compact_wal`, verified at `100.00%` LLVM line coverage and flat RSS across 3-OS soak runs.

## v0.9.3 (2026-12-22)

**Stage 2 (M2) Proof Tactics, Mathematical Spec Collections, Verification Profiler & Coverage-Guided Fuzzing** release — delivering isolated `prove(P) by(compute);` & `prove(P) by(bit_vector);` tactics (`S-040`/`S-041`), specification-only `Seq<T>` & `Map<K, V>` types + 11 spec builtins + UFCS `spec fn view` refinement (`S-042`), `k verify --profile` & `k lsp` verification hover/CodeLens, AFL-style coverage-guided edge-bitmap fuzzing (`diag.fuzz`) + online lock contention & symbolized stack dumps (`diag.pprof`), **3 new Z3 soundness theorems + 3 planted mutants** (total **51 Z3 theorems + 42 mutants + 7 TLA+ invariants + 4 mutants**), **96 formally verified core standard library modules / 468 `SMT-Verified` obligations** locked in `test/stdlib_verify.lock`, **35-section dual-backend `test/diff_backends.py`**, updated **tree-sitter grammar** (`47/47` corpus + `4,079` repo `.k` files clean) & **VS Code grammar/LSP tests** (`48/48` pass, `100.00%` S7), **3-stage byte-for-byte self-hosting fixed point** (`bootstrap/k_selfhost.{c,h}`), and literal **100.00% merged 4-OS line coverage** (`59,982 / 59,982` across `255` tracked files; `S5:stdlib_k` `29,598 / 29,598` across `206/206` files):

- **M2.1 Isolated Proof Tactics (`prove(P) by(compute);` & `prove(P) by(bit_vector);`, `S-040`/`S-041`)**:
  - Added deterministic bounded closed-term evaluator `vn_eval_compute_bool` (4,096 steps / 64 recursion depth, zero SMT overhead, honoring `opaque`/`reveal` boundaries and failing closed on symbolic terms) shared across both `--solver builtin` & `--solver z3`.
  - Added isolated pure-K bit-vector prover `vn_prove_bit_vector` (exact 1-bit-slice truth-table up to 6 vars/64-bit, exhaustive 8/16-bit, 128-trial boundary/PRNG falsifier, and sound BV rules) paired with isolated `(set-logic QF_BV)` Z3 sub-queries (`vsmt_prove_bit_vector_z3`), maintaining 100% `--cross-check:builtin+z3` parity.
- **M2.2 Specification Collections (`Seq<T>` / `Map<K, V>`) & `spec fn view` UFCS Refinement (`S-042`)**:
  - Added specification-only `Seq`/`Seq<T>` and `Map`/`Map<K, V>` types (compile-time rejected in runtime code; resolved after user types to avoid collisions) and 11 spec builtins (`seq_empty`, `seq_len`, `seq_get`, `seq_push`, `seq_set`, `seq_pop`, `map_empty`, `map_contains`, `map_get`, `map_put`, `map_remove`) with McCarthy array semantics, extensional equality, and UFCS `spec fn view(...)` lowering across both `builtin` and `z3`.
  - Landed `Seq`/`Map` & `.view()` refinement proofs in 5 core stdlib modules (`collections.ringbuf`, `storage.kv_store`, `storage.btree_page`, `collections.lru_k`, `net.pool_mgr`) and expanded verified stdlib coverage to 4 more modules (`encoding.base58`, `encoding.cbor`, `encoding.bech32`, `archive.tar`) -> **96 verified core stdlib modules / 468 `SMT-Verified` obligations** across 134 target groups.
- **M2.3 Verification Profiler (`k verify --profile`) & `k lsp` Proof/Spec UX**:
  - Added `k verify --profile` reporting per-obligation `elapsed_us`, DNF `cubes`, `vars`, `fm_rows`, `quant_insts`, descending hotspot ranking, and `>= 50ms` slow-proof warnings in text and `--json` (`summary.profile`) modes.
  - Upgraded `k lsp` hover & CodeLens to display `broadcast proof`, `proof`, `opaque spec`, `spec`, and `nowrap` badges plus hover docs for all 11 `Seq`/`Map` builtins; updated `vscode/syntaxes/klang.tmLanguage.json` and `vscode/test/lsp.test.js` (`48/48` pass, `100.00%` S7 coverage).
- **M2.4 Coverage-Guided Edge-Bitmap Fuzzing & Online Contention Profiling (`stdlib/diag/fuzz.k`, `stdlib/diag/pprof.k`, `test/fuzz_corpus_gate.py`)**:
  - Upgraded `diag.fuzz` with AFL-style 4,096-slot `EdgeMap`, `FuzzStats`, `fuzz_edge_slot` (proved with `by(bit_vector)`), `fuzz_hit_bucket`, `edge_record`, `edge_merge_new`, `corpus_splice`, and `guided_observe`, plus CI regression gate `test/fuzz_corpus_gate.py` & `test/stdlib/stdlib_fuzz_guided.k` exercising 8 stdlib decoders + 64 malformed parser inputs.
  - Upgraded `diag.pprof` with `ContentionRec`, `ContentionDump`, `pprof_avg_wait_us`, `contention_record`, `contention_export_json`, and `format_symbolized_frame`.
- **M2.5 Meta-Verification, Grammar & Bilingual Docs**:
  - Added Z3 Theorems #49–#51 (`S-040`–`S-042`) + Mutants #40–#42 (`verification/bce_and_restrict.smt2`, total **51 Z3 theorems + 42 mutants + 7 TLA+ invariants + 4 mutants**), updated `tree-sitter/grammar.js` & `src/parser.c` (`47/47` corpus + `4,079` repo `.k` files clean), added `test/diff_backends.py` Sections 33–35, updated bilingual `docs/formal_verification.md`, `docs/zh/formal_verification.md`, `docs/command_line.md`, `docs/zh/command_line.md`, `docs/SOUNDNESS_RECORD.md`, and added compiler-verified Cookbook Recipe #14.

## v0.9.2 (2026-12-22)

**Stage 1 (M1) Modular Formal Verification Foundation** release — introducing Verus-inspired modular proof engineering natively inside K's zero-dependency pure-K prover (`--solver builtin`, with 100% `--cross-check:builtin+z3` parity and zero runtime codegen), **3 new Z3 soundness theorems + 3 planted mutants** (`S-037`–`S-039`, total **48 Z3 theorems + 39 mutants + 7 TLA+ invariants + 4 mutants**), **92 formally verified core standard library modules / 432 `SMT-Verified` obligations** locked in `test/stdlib_verify.lock`, updated **tree-sitter grammar & Helix/Neovim highlights** (`4,078/4,078` repo `.k` files parsed cleanly), **32-section dual-backend `test/diff_backends.py`**, **3-stage byte-for-byte self-hosting fixed point** (`bootstrap/k_selfhost.{c,h}`), and literal **100.00% merged 4-OS line coverage** (`59,842 / 59,842` across `255` tracked files; `S5:stdlib_k` `29,458 / 29,458` across `206/206` files):

- **M1.1 Reusable & Inductive Lemmas (`proof fn` / `recursive proof fn`, `S-037`)**:
  - Added `proof fn` and `recursive proof fn` (with `decreases` well-founded termination, modular call contract composition, syntactic tautology `Weak-Spec` rejection, compile-time rejection in runtime code, `--freeze` lock tracking, and complete zero-runtime erasure in BCE, C11, and ARM64 Mach-O backends).
- **M1.2 Isolated Local Proof Blocks (`prove(P) by { ... }`, `S-038`)**:
  - Added `prove(P) by { ... }` with full snapshot/restore of local bindings, assumptions, `reveal`s, `broadcast use` registrations, and UF applications upon block exit — exposing ONLY the proved proposition `P` to the outer scope (including full support inside `namespace` modules).
- **M1.3 Proof Context Control (`opaque spec fn`, `reveal(f)`, `broadcast proof fn` / `broadcast use`, `S-038`)**:
  - Added `opaque spec fn` (modeled as uninterpreted functions with congruence `x == y => f(x) == f(y)` until locally unfolded via `reveal(f);`), on-demand `broadcast proof fn` / `broadcast use` lemma triggering, and `--freeze` / `--proof-cert` locking of erased `spec fn` / `opaque spec fn` modifiers.
- **M1.4 Unbounded Mathematical Integer Types (`int` & `nat`, `S-039`)**:
  - Added contextual specification-only types `int` ($\mathbb{Z}$) and `nat` ($\mathbb{N} \ge 0$) valid in `spec fn`, `proof fn`, `ghost`, and `requires`/`ensures` (compile-time rejected in runtime code; zero `i64` overflow checks; lossless `as int` widening; mandatory `0 <= x` proof obligation on signed `as nat` casts; plus recursion-guarded `vn_expr_poly_eq` fixing nested div/mod interning cycles).
- **Verified Stdlib, Tooling & Bilingual Docs**:
  - Upgraded 5 existing verified stdlib modules (`collections.treap`, `storage.btree_page`, `compress.huffman`, `sync.raft_log`, `math.poly`) with M1 modular proofs and added formal contracts + M1 proofs to 6 more stdlib modules (`collections.cms`, `collections.hll`, `collections.trie`, `compress.lz4`, `encoding.base32`, `base64`) -> **92 verified core stdlib modules / 432 `SMT-Verified` obligations** across 128 target groups, all at literal **100.00% exact line coverage**.
  - Updated `tree-sitter/grammar.js`, `tree-sitter/queries/highlights.scm`, and corpus tests (`46/46` corpus + `4,078/4,078` repo `.k` files clean), added `test/diff_backends.py` Sections 30–32, updated bilingual `docs/formal_verification.md`, `docs/zh/formal_verification.md`, `docs/SOUNDNESS_RECORD.md`, and added compiler-verified Cookbook Recipe #13.

## v0.9.1 (2026-12-22)

Incremental Enterprise GA hardening patch release delivering **21 new zero-dependency pure-K standard library modules** (188 → **209 pure-K modules total**; **86 formally verified core modules / 395 `SMT-Verified` obligations** locked in `test/stdlib_verify.lock`), **symbolic positive-divisor remainder bounds (`S-036`)** in K's builtin theorem prover (`45 Z3 theorems + 36 planted mutants + 7 TLA+ invariants + 4 mutants` meta-verification + 29-section dual-backend `test/diff_backends.py`), **live OpenSSL TLS 1.3 + X.509 + OCSP cross-implementation CI interop**, **Linux socket `SIGPIPE` protection**, **3-stage byte-for-byte self-hosting fixed point** (`bootstrap/k_selfhost.{c,h}`), literal **100.00% merged 4-OS line coverage** (`59,807 / 59,807` across `255` tracked files), and compiler-verified bilingual Enterprise GA Cookbook Recipes #9–#12:

- **Native Formal Prover & Meta-Verification (`src/k/verify_native.k`, `verification/bce_and_restrict.smt2`, `verification/verify_all.py`, `docs/SOUNDNESS_RECORD.md`)**:
  - Added symbolic positive-divisor remainder bounds (`S-036`: `VN_MOD` interning + `a >= 0 && b >= 1 => 0 <= a % b < b && a % b <= a`, plus `a < b => a % b == a`) directly inside K's zero-dependency builtin theorem prover (`vn_cube_add_arith_axioms`), discharging symbolic modulo index contracts (`diag.fuzz::fuzz_pick_index`) natively without Z3.
  - Added Z3 Theorem 45 + Mutant 36 (`THEOREM_45_SYMBOLIC_MOD_BOUNDS_SOUNDNESS`, `MUTANT_CHECK_SYMBOLIC_MOD_DROP_A_NONNEG`) to `verification/verify_all.py` (total **45 Z3 theorems + 36 planted mutants + 7 TLA+ invariants + 4 mutants**).
- **GA-1 Production DB & Middleware Drivers (`stdlib/net/pgwire.k`, `stdlib/net/pg.k`, `stdlib/net/mysql.k`, `stdlib/net/resp.k`, `stdlib/net/redis.k`, `stdlib/net/amqp.k`, `stdlib/net/kafka.k`)**:
  - Upgraded **`net.pgwire`** with `SSLRequest`/`parse_ssl_reply`, Extended Query Protocol (`Parse`/`Bind`/`Execute`/`Close`), `parse_auth_kind`, `parse_error_field`, SQL-NULL-aware `parse_data_row_field`, and full **RFC 5802 / RFC 7677 SCRAM-SHA-256** authentication (`scram_client_first`, `scram_parse_server_first`, `scram_client_final`, constant-time `scram_verify_server_final`, verified against the RFC 7677 §3 official vector).
  - Added **`net.pg`** (#192): zero-dependency pure-K PostgreSQL v3.0 TCP client (`connect_trust`, `connect_scram`, `query_simple`, `exec_prepared`, `close_stmt`, `row_field`, `close`, SQLSTATE error capture) verified end-to-end over live loopback TCP with full SCRAM-SHA-256 handshake and Extended Query.
  - Added **`net.mysql`** (#201): zero-dependency pure-K MySQL v10 TCP client & packet codec (`connect`, `ping`, `query`, `close`, `encode_handshake_resp41`, `parse_handshake_v10`, `parse_err_packet` SQLSTATE extraction, and MySQL 8 `caching_sha2_password` SHA-256 scramble) verified end-to-end over live loopback TCP.
  - Added **`net.pool_mgr`** (#207): generic bounded connection pool state machine (`PoolState`, `try_acquire`, `release`, `evict_idle`, `utilization_bps`) with formally verified conservation (`active + idle <= max_conns`) and `[0, 10000]` utilization invariants.
  - Upgraded **`net.resp`** with RESP3 (`%` Map, `~` Set, `>` Push), `encode_cmd`, `encode_hello3`, `encode_subscribe`/`encode_publish`, `count_complete_frames`, and `decode_pubsub_message`.
  - Added **`net.redis`** (#189): zero-dependency pure-K TCP Redis client (`connect`, `is_connected`, `close`, `ping`, `auth`, `set`, `get`, `del`, `incr`, `pipeline_exec`) verified end-to-end over live loopback TCP.
  - Added **`net.amqp`** (#196) and **`net.kafka`** (#197): pure-K AMQP 0-9-1 wire frame codec (method/header/body/heartbeat + `0xCE` marker) and Apache Kafka wire framing (`encode_request`, `encode_api_versions_req`, `encode_metadata_req`, `decode_response`, CRC-32C batch integrity).
- **GA-2 TLS 1.3 + PKI Cross-Implementation Interop & OCSP (`stdlib/crypto/ocsp.k`, `test/tls_openssl_interop.py`, `.github/workflows/ci.yml`)**:
  - Added **`crypto.ocsp`** (#190): pure-K RFC 6960 DER OCSPRequest builder (SHA-256 `CertID`), `encode_basic_response`, strict DER `parse_response`, and formally verified validity-window invariants (`ocsp_within_validity`).
  - Added **`test/tls_openssl_interop.py`** and wired it into Linux & macOS CI baseline jobs: live cross-implementation interop verifying pure-K RFC 8446 TLS 1.3 (`TLS_AES_128_GCM_SHA256` & `TLS_CHACHA20_POLY1305_SHA256`) against live `openssl s_server -tls1_3`, pure-K `crypto.x509` chain verification of OpenSSL ECDSA P-256 certs, and `openssl ocsp -reqin -text` decoding of pure-K DER OCSP requests.
- **GA-3, GA-4 & GA-5 Enterprise Security, Supply-Chain SBOM/Attestation, OTLP Tracing, WAL KV & Ops (`stdlib/diag/fuzz.k`, `stdlib/security/secret.k`, `stdlib/security/policy.k`, `stdlib/security/attest.k`, `stdlib/sync/backoff.k`, `stdlib/storage/kv_store.k`, `stdlib/http/health.k`, `stdlib/http/idempotency.k`, `stdlib/diag/audit.k`, `stdlib/diag/slo.k`, `stdlib/diag/sbom.k`, `stdlib/diag/span.k`)**:
  - Added **`diag.fuzz`** (#191): deterministic SplitMix64 PRNG, `Corpus`, and 5-operator structure-aware byte mutator (`mutate_bytes`, `interesting_u8`) with verified budget/clamping/symbolic-modulo index invariants, fuzzing 9 stdlib wire/DER parsers (`pgwire`, `resp`, `ocsp`, `socks5`, `stomp`, `netstring`, `amqp`, `kafka`, `mysql`).
  - Added **`security.secret`** (#193), **`security.policy`** (#198), and **`security.attest`** (#204): zero-leak `SecretBuf` (bounded `redact <= 25%`, `secure_zero` wipe, `KeyRing` epoch rotation), Zero-Trust ABAC `Engine` (verified deny-overrides-allow `policy_combine_effects`), and SLSA/in-toto Ed25519 signed release attestation (`sign_artifact`, `verify_artifact`, `format_json`).
  - Added **`sync.backoff`** (#205) and **`storage.kv_store`** (#206): bounded exponential backoff with SplitMix64 jitter proved strictly inside `[base_ms, max_ms]` via `S-036` symbolic `VN_MOD`, and crash-safe CRC-32C WAL-backed KV engine (`put`/`del`/`get`, torn-tail `recover_from_wal`, tombstone-reclaiming `compact_wal`).
  - Added **`http.health`** (#194), **`http.idempotency`** (#199), and **`http.webhook`** (#208): Kubernetes liveness/readiness probe `Registry` (verified semilattice join + HTTP 200/503), SHA-256-fingerprinted HTTP Idempotency-Key `Store` (in-flight lock, payload conflict detection, TTL recycling), and HMAC-SHA256 anti-replay webhook signer/verifier (`t=<ts>,v1=<hex>` with strict skew window).
  - Added **`diag.audit`** (#195), **`diag.slo`** (#200), **`diag.sbom`** (#202), **`diag.span`** (#203), and **`diag.watchdog`** (#209): tamper-evident SHA-256 hash-chained `AuditLog`, Google-SRE error-budget & multi-burn-rate `slo::Tracker`, CycloneDX 1.5 JSON SBOM generator (`sbom::Bom`), OpenTelemetry OTLP/JSON distributed tracing recorder (`span::SpanLog`), and worker liveness `Watchdog` (`register`, `heartbeat`, `expired_count`).
- **Runtime Hardening, Verified Stdlib Gate & Docs (`src/runtime/runtime_os.h`, `test/runtime_unit_test.c`, `test/diff_backends.py`, `test/stdlib_verify_gate.py`, `test/stdlib_verify.lock`, `docs/cookbook.md`, `docs/zh/cookbook.md`, `docs/formal_verification.md`, `docs/zh/formal_verification.md`)**:
  - Ignored `SIGPIPE` in `k_net_prep_sock()` on Linux (`#elif defined(SIGPIPE)`), preventing spurious `SIGPIPE` (`exit -13`) process termination when OpenSSL `SSL_connect`/`SSL_write`/`SSL_shutdown` writes to peer-closed sockets; refreshed the 3-stage byte-for-byte self-hosting fixed point (`bootstrap/k_selfhost.{c,h}`).
  - Expanded to **209 zero-dependency pure-K stdlib modules** and **86 formally verified core stdlib modules** (**395 `SMT-Verified` obligations** across 120 target groups), all hitting literal **100.00% exact 4-OS merged line coverage** (`59,807 / 59,807` across `255` tracked files; `S5:stdlib_k` `29,423 / 29,423` across `206/206` files), plus 29-section `test/diff_backends.py`, compiler-verified bilingual Enterprise GA Cookbook Recipes #9–#12 (`22/22` runnable blocks checked), and the verified stdlib domain matrix in `docs/formal_verification.md` & `docs/zh/formal_verification.md`.

## v0.9.0 (2026-12-21)

Major milestone release delivering **V14–V24 zero-dependency native mathematical formal verification (`k verify`) 100% closure**, **Enterprise GA Milestone 10**, **47 new zero-dependency pure-K standard library modules** (141 → **188 pure-K modules total**; **65 formally verified core modules / 281 `SMT-Verified` obligations** locked in `test/stdlib_verify.lock`), **44 Z3 theorems + 35 mutants + 7 TLA+ invariants + 4 mutants** meta-verification, **3-stage byte-for-byte self-hosting fixed point**, literal **100.00% merged 4-OS line coverage** (`57,799 / 57,799` across `234` tracked files), and a full bilingual documentation & interactive website overhaul.

### V21–V24 Zero-Dependency Formal Verification Closure, 65 Verified Stdlib Modules & Waves 17–20 Pure-K Stdlib (188 Modules Total)

- **V21–V24 Native Formal Prover (`src/k/verify_native.k`, `src/k/verify_smt.k`, `src/k/selfhost.k`, `src/k/cli_main.k`, `src/k/cli_help.k`, `src/k/project_cli.k`)**:
  - **V21 (`S-031`)**: Fixed all 6 `snap_stack.pop_n`-before-`restore_binds` OOB bugs; added continuation-stack CPS for arbitrary nested void/value early `return` + trailing void `if` (unlocking `rate::cb_on_success`/`cb_on_failure`), LIFO `defer` unwinding (normal exit, early `return`, `break`, `continue`), `guard` narrowing + mutable ref merge, value `NK_BLOCK`, unified compound/bitwise/`++`/`--` on all lvalues (scalars, slices, fixed-array fields, SoA slices, guarded `T&?`), and cross-namespace typed `const` `(fileidx, line)` isolation in `vn_lookup_const_global_rec`.
  - **V22 (`S-032`)**: Added 2-variable nested quantifier instantiation + piecewise boundary splitting, exact binary-search absence proof (`forall(i) forall(j > i) xs[i] <= xs[j]` -> `result == -1 && forall(k) xs[k] != key`), `swap(xs, i, j)` array-frame preservation, pure `ctx.lin_rows` restoration + Omega-test unit-before-nonunit min-fill-in FM elimination + dominance row deduplication, and `spec fn` sub-slice/scalar-struct args across both `builtin` and `z3`.
  - **V23 (`S-033`)**: Added scaled-ratio & unit-ratio integer division axioms (tightening `diag.pprof::pprof_percent_x100` to `[0, 10000]`), native `std::min`/`max`/`abs`/`clamp` lowering (int & finite-float), unit-interval float SOS (Hermite smoothstep `0 <= t^2*(3-2*t) <= 1`) & Kalman gain / posterior variance contraction (`0 <= P/(P+R) <= 1`, `0 <= (1-K)*P <= P`), and exact `~x` bitwise complement + mask bounds across both `builtin` and `z3`.
  - **V24 (`S-034`, `S-035`)**: Added `k verify --cross-check` (differential `builtin` vs `z3` fail-closed audit), `--stats` reporting, rich SARIF 2.1.0 output (5 rule descriptors, `clauseExpr`/`witness`, `codeFlows` witness traces), 28-section dual-mode `test/diff_backends.py`, and 3-stage byte-for-byte self-hosting fixed point (`bootstrap/k_selfhost.{c,h}`).
  - **Meta-Verification (`verification/verify_all.py`)**: Expanded to **44 Z3 SMT2 soundness theorems + 35 planted mutants** (`verification/bce_and_restrict.smt2`) and **TLA+ / TLC** (`verification/ClaimsCacheProtocol.tla`, 7 invariants including `CrossCheckDisagreementFailsClosed`, `4/4` planted mutants caught).
- **65 Formally Verified Core Stdlib Modules CI Gate (`test/stdlib_verify_gate.py`, `test/stdlib_verify.lock`)**:
  - Expanded verified core stdlib from 40 → **65 modules / 281 `SMT-Verified` obligations** across 99 target groups on K's zero-dependency builtin prover (strengthening `rate` & `diag.pprof`, verifying 5 existing modules `sql`, `cache`, `slot_pool`, `collections.bloom`, `http.cache`, plus all 20 Wave 17–20 modules).
- **Waves 17–20 — 20 New Zero-Dependency Pure-K Stdlib Modules (168 → 188 Modules Total)**:
  - **Wave 17 (Net & HTTP)**: `net.socks5` (RFC 1928), `net.stomp` (STOMP 1.2), `net.cidr` (IPv4/IPv6 CIDR), `http.etag` (RFC 9110 ETag generator/preconditions), `http.problem` (RFC 9457 Problem Details JSON).
  - **Wave 18 (Storage, Compression & Framing)**: `storage.btree_page` (4 KiB slotted page), `storage.cuckoo` (4-slot Cuckoo Filter), `compress.rle` (PackBits byte RLE), `compress.huffman` (canonical Huffman with Kraft validation), `encoding.netstring` (DJB Netstring).
  - **Wave 19 (Algorithms, Caching & Consensus)**: `collections.treap` (split/merge order-statistic Treap), `collections.lru_k` (scan-resistant LRU-K), `collections.dag` (Kahn topological sort & cycle detection), `sync.raft_log` (Raft replicated log), `sync.gcra` (GCRA virtual-scheduling rate limiter).
  - **Wave 20 (Scientific, Fixed-Point, Control, Security & Diagnostics)**: `math.interp` (V23 smoothstep SOS + piecewise-linear), `math.fixed` (Q47.16 fixed-point + native `clamp`/`abs`), `math.kalman` (1D Kalman filter with V23 gain & variance contraction proofs), `security.rbac` (64-perm bitmask RBAC with V23 `~x`), `diag.histogram` (HDR log-linear latency histogram with V23 scaled-ratio bounds) — all passing **100.00% exact line coverage** (`S5:stdlib_k`) and `--cross-check:builtin+z3`.

### V17–V20 Zero-Dependency Formal Verification 100% Closure, 40 Verified Stdlib Modules & Waves 14–16 Pure-K Stdlib (168 Modules Total)

- **V17–V20 Native Formal Prover (`src/k/verify_native.k`, `src/k/verify_smt.k`, `src/k/cli_main.k`, `src/k/cli_help.k`, `src/k/selfhost.k`)**:
  - **V17 (`S-026`)**: Pure-K zero-dependency builtin finite-float (`f64`/`f32`) prover with exact scaled Real Fourier-Motzkin + FM-tightened McCormick bilinear envelopes + convex-combination hull + transitive float `struct invariant` verification (`AABB2`) — 100% parity with `--solver z3` without installing Z3.
  - **V18 (`S-027`)**: Growable `T[>..]` & bounded `T[..N]` container verification (`push`/`pop`/`pop_n`/`clear`/`len`/`cap`/`old(buf.len)`, capacity/underflow VCs, annotation-free `for`-loop push Houdini), fixed-size scalar array fields inside structs (`Ring8 { data: i64[8] }`), and SoA scalar-struct slices (`Point[:]` read/write + `struct invariant` preservation) across both builtin and Z3 backends.
  - **V19 (`S-028`)**: `while`-loop Zero-TCB Template Houdini invariant & termination synthesis (`vn_tr_while_loop_houdini`), 64-variable polynomial solver (`VN_MAX_VARS` 32→64), variable shifts (`x << k`/`x >> k`) & non-negative bitwise range axioms (`x & y`, `x | y`, `x ^ y`, `x ^ x == 0`), and composite scalar struct/enum `==`/`!=`.
  - **V20 (`S-029`, `S-030`)**: Cryptographic offline proof-certificate verification (`k verify --verify-cert <cert.json> <file.k>`, zero solver invocations, fail-closed tamper & source-drift rejection) and reproducible SMT-LIB2 audit export (`k verify --emit-smt2 <dir>` working on both `--solver builtin` and `--solver z3`), plus 24-section dual-mode `test/diff_backends.py` and 3-stage byte-for-byte self-hosting fixed point (`bootstrap/k_selfhost.{c,h}`).
  - **Meta-Verification (`verification/verify_all.py`)**: Expanded to **36 Z3 SMT2 soundness theorems + 28 planted mutants** (`verification/bce_and_restrict.smt2`) and **TLA+ / TLC** (`verification/ClaimsCacheProtocol.tla`, 6 invariants including `VerifyCertDetectsTampering`, `3/3` planted mutants caught).
- **40 Formally Verified Core Stdlib Modules CI Gate (`test/stdlib_verify_gate.py`, `test/stdlib_verify.lock`)**:
  - Expanded verified core stdlib from 20 → **40 modules / 158 `SMT-Verified` obligations** across 66 target groups on K's zero-dependency builtin prover (adding `sync.lease`, `rate`, `encoding.leb128`, `hash`, `http.headers` + all 15 Wave 14–16 modules including V17 builtin finite-float proofs in `math.geom2d`).
- **Waves 14–16 — 15 New Zero-Dependency Pure-K Stdlib Modules (153 → 168 Modules Total)**:
  - **Wave 14 (Wire Protocols & Storage)**: `net.resp` (RESP2/RESP3), `net.pgwire` (PostgreSQL v3 framing), `net.mqtt` (MQTT 3.1.1/5.0 codec), `storage.wal` (CRC-32C framed WAL with torn-tail recovery), `storage.lsm` (sorted MemTable, tombstone compaction merge, binary SSTable).
  - **Wave 15 (Systems DS & Distributed CRDT)**: `collections.skip_list`, `collections.rope`, `collections.bitvec` (popcount/rank1/select1), `text.aho_corasick` (BFS multi-pattern automaton), `sync.crdt` (GCounter, PNCounter, LWWRegister, ORSet).
  - **Wave 16 (Scientific, Geometry, Security & Diagnostics)**: `math.fft` (Radix-2 Cooley-Tukey FFT/IFFT), `math.geom2d` (V17 builtin finite-float `AABB2` + `lerp_f64` + 2D geometry), `math.poly` (Horner/add/mul/deriv), `security.oauth2` (RFC 7636 PKCE `S256` verified against Appendix B), `diag.pprof` (Gregg folded flamegraph + Speedscope JSON) — all passing **100.00% exact line coverage** (`S5:stdlib_k`).

### V14–V16 Native Formal Verification Self-Closure, Verified Core Stdlib Gate & Waves 12–13 Pure-K Stdlib (153 Modules Total)

- **V14–V16 Native Formal Prover (`src/k/verify_smt.k`, `src/k/verify_native.k`, `src/k/cli_main.k`, `src/k/cli_help.k`)**:
  - **V14 (`S-022`, `S-023`)**: Flow-sensitive nullable reference `T&?` / `Struct&?` null-safety (`??`, truthy `if p`, safe dereference VC), multi-return contracts (`result_0`..`result_7` + `let a, b = f(...)`), and exact wrapping cast `as!` semantics across both builtin and Z3 backends.
  - **V15 (`S-024`)**: Nested scalar structs with inner/outer `struct invariant` and chained field mutation (`r.origin.x += dx`), sub-slices `xs[lo..hi]` with bounds & disjointness (`distinct(xs[0..mid], xs[mid..xs.len])`), and Zero-TCB Template Houdini automatic loop invariant synthesis (candidates always re-verified via Hoare base + preservation).
  - **V16 (`S-025`)**: Finite-float `Real` contracts under `--solver z3` with mandatory finite bounds (`S-025`) and division-by-zero VCs (fail-closed `Unknown` on `--solver builtin`), plus `--sarif <path>` (SARIF 2.1.0), `--proof-cert <path>` (tamper-evident SHA-256 certificate emitted strictly on pass), and `--dir <dir>` fail-closed recursive directory verification.
  - **Meta-Verification (`verification/verify_all.py`)**: Expanded to **28 Z3 SMT2 soundness theorems + 21 planted mutants** (`verification/bce_and_restrict.smt2`) and **TLA+ / TLC** (`verification/ClaimsCacheProtocol.tla`, `8,909,121` states, `queue=0`, `2/2` planted mutants caught including `CertBindsAllSpecs`).
- **20 Formally Verified Core Stdlib Modules CI Gate (`test/stdlib_verify_gate.py`, `test/stdlib_verify.lock`)**:
  - Added pure-K formal contracts to 10 existing core stdlib modules (`std`, `binary`, `collections.ringbuf`, `collections.fenwick`, `collections.union_find`, `collections.interval`, `heap`, `math.rational`, `time`, `resilience`) plus 10 new Wave 12–13 modules, locked at **20 modules / 63 `SMT-Verified` obligations** on K's zero-dependency builtin prover and enforced via CTest (`stdlib_verify_gate_test`).
- **Waves 12–13 — 10 New Zero-Dependency Pure-K Stdlib Modules (143 → 153 Modules Total)**:
  - Added `math.checked`, `math.linalg`, `collections.sparse_set`, `collections.piece_table`, `collections.consistent_hash`, `text.glob`, `text.scanner`, `compress.columnar` (with formally verified ZigZag bijection), `encoding.json_schema`, and `fsm` — all passing **100.00% 4-OS LLVM line coverage** (`S5:stdlib_k`) and 3-stage byte-for-byte self-hosting.
- **Tree-sitter Grammar (`tree-sitter/`)**:
  - Added grammar and highlight support for `requires`, `ensures`, `decreases`, `struct invariant`, and `abortfree`/`nowrap`/`may_abort` modifiers (45/45 corpus tests + 3,923/3,923 `.k` files parsed cleanly).

### Enterprise GA Milestone 10 (Wave 21 — Pure-K Compiler Rvalue `const T&` Auto-Ref Fix, Async TLS 1.3 HTTP Server, SQL Core/Pool & PKCS#8/CSR PKI)

- **Pure-K Compiler Fix & 3-Stage Fixed Point**:
  - **`src/k/compiler/tc_safety.k`**: fixed missing `TCNF_AUTOREF` flag when `tc_adapt_val` adapts an rvalue expression (e.g., struct literal `S { ... }` or call result) to a `const T&` parameter while rewriting the node type to `TY_REF`, eliminating a codegen out-of-bounds crash in `cg_struct_lit_at` -> `cg_ei_of`; verified with `test/codegen/rvalue_structlit_const_ref.k` and 3-stage byte-for-byte self-hosting (`bootstrap/k_selfhost.{c,h}` == Stage-1 == Stage-2).
- **100% Pure-K Enterprise Stdlib Upgrades & New Modules (143 Stdlib Modules Total)**:
  - **`stdlib/http/server.k`**: added fluent UFCS `Response&` builders (`set_status`, `header` with sticky `header_err`, `text`, `json`, `no_content`, `with_close`), `ServerConfig` normalization, `serve_listener<Handler>` with `sync::CancelToken` graceful shutdown & `ServerStats`, and pure-K async RFC 8446 TLS 1.3 HTTP framing (`tls13_read_frame`, `tls13_write_wire`) with zero OpenSSL dependency.
  - **`stdlib/sql.k`** (new): pure-K typed SQL `Params` fluent builder (`null_val`/`int_val`/`float_val`/`bool_val`/`text_val`/`blob_val`), injection-safe `quote_ident` / `quote_literal` / `$1` & `?` `bind_query`, bounded LIFO `ConnPool` (`init`/`acquire`/`release`/`discard`/`reclaim_idle`/`close`), and strict LIFO savepoint/transaction tracker `TxState` (`begin`/`savepoint`/`rollback_to`/`release_savepoint`/`commit`/`rollback`).
  - **`stdlib/crypto/pkcs8.k`** (new): pure-K RFC 5958 PKCS#8 `PrivateKeyInfo` (Ed25519 + P-256) & RFC 5280 SPKI DER/PEM codec, plus RFC 2986 PKCS#10 `CsrBuilder` (fluent `.cn().org().san_dns()`) and Ed25519 CSR self-signature verifier (`parse_and_verify_csr_der`/`pem`), verified byte-for-byte interoperable with `openssl pkey` and `openssl req -verify`.
- **Formal Verification & 100.00% CI Coverage Gate**:
  - `test/formal_ga_m10_z3.py`: 5 Z3 SMT-LIB2 theorems proving `ConnPool` capacity/conservation, `TxState` terminal immutability, `$k` placeholder overflow/bounds safety, `ServerConfig` positive bounds, and DER length conservation (`5/5 unsat`).
  - `specs/tla/SqlPoolAndHttpShutdown.tla` + `.cfg`: verified with real **`tlc2.TLC` (OpenJDK 21)** (`1,191` states generated, `156` distinct states, `0` errors, depth `10`, `3/3` planted mutants killed for `NoAcquireViolation`, `NoTxReopen`, `NoAcceptAfterStop`).
  - `test/stdlib/stdlib_ga_m10.k`: full E2E suite passing both TinyCC JIT and Clang `--coverage` with **100.00% line & branch coverage** across all 3 modules (`http/server.k` `411/411`, `sql.k` `290/290`, `crypto/pkcs8.k` `370/370` = `1,071/1,071`, `0` missed lines, `0` warnings).

- **Documentation, Tutorials & Examples Overhaul (100% Compiler-Verified Bilingual Docs)**:
  - Added bilingual **Production Cookbook** (`docs/cookbook.md`, `docs/zh/cookbook.md` — 8 end-to-end recipes, `14/14` blocks verified with `--run`) and **Effective K** (`docs/effective_k.md`, `docs/zh/effective_k.md` — 6 idiomatic chapters, `12/12` blocks verified with `--run`).
  - Upgraded `docs/tutorial.md` & `docs/zh/tutorial.md` (modern `defer`/`errdefer`/UFCS, `async`/`task_scope`, `k.kcl`/KStudio, `0` failures in `check_doc_examples.py`), completed 100% documentation of all 143 pure-K stdlib modules (`docs/stdlib.md`, `docs/zh/stdlib.md`), synced `docs/command_line.md` & `docs/editors.md` (KStudio IDE), added 3 modern production samples (`samples/33_http_api_server.k`, `samples/34_cli_json_tool.k`, `samples/35_async_sql_pki.k`), and verified the full bilingual static site (`docs/site/build.py --check`, `135` docs + `36` source pages, `0` broken links).

## v0.8.5 (2026-12-18)

Enterprise GA Milestones 2–9 (Waves 13–20 — **100% pure K, zero C runtime additions**, **141 pure-K stdlib modules total**, 3-stage bit-identical self-host fixed point): pure-K HTTP/2 (`RFC 9113` + `RFC 7541` HPACK/Huffman) & gRPC framing, composable `io` RingPipe/combinators & structured `errors`, pure-K RSA-2048/4096 PKCS1v1.5/PSS, bounded TTL/LRU `cache` + `Singleflight`, `encoding.multipart`, `crypto.x509` v3 & asymmetric OIDC JWT (`RS256`/`PS256`/`ES256`/`EdDSA`), `resilience` (`CircuitBreaker`/`RetryBudget`/backoff), `encoding.jwk` JWKS verifier, atomic `json.patch` (`RFC 7396`/`6902`), Fetch-spec `http.cors`, fluent UFCS chaining (`-> Self&`) with sticky-error safety, `functional` zero-cost slice combinators, `crypto.crl` X.509 v2 CRL verifier, `http.signature` HMAC webhook signing/rotation, W3C `trace` (`tracestate` + OTLP spans), `http.cache` (`RFC 9110` ETag + `RFC 9111` Cache-Control), `sync.lease` Kleppmann fenced leases, pure-K multi-return closure typechecker fix (`src/k/compiler/tc_check.k`), KStudio IDE README guidance, full Z3 SMT2 + real OpenJDK 21 `tlc2.TLC` formal proofs (planted mutants killed), and **100.00% exact line coverage** across every new module.

### Enterprise GA Milestone 9 (Wave 20 — W3C Trace Context / OTLP Spans, HTTP ETag/Cache-Control & Kleppmann Fenced Leases)

- **3 New 100% Pure-K Enterprise Stdlib Modules (141 Stdlib Modules Total)**:
  - **`stdlib/trace.k`** (new): pure-K W3C Trace Context Level 2 `tracestate` parser & fluent mutator (`parse_tracestate`, move-to-front `set` with 32-entry tail eviction, `del`, `get`, `format_header`, sticky `failed`), OpenTelemetry `Span` fluent builder (`start_span`, `with_parent`, `attr_str`, `attr_i64`, `attr_bool`, `set_status`, `end_span`, `duration_ns`), and bounded `SpanBatch` (`batch_init`, `record`, `export_otlp_json`).
  - **`stdlib/http/cache.k`** (new): pure-K RFC 9110 ETag codec & precondition evaluator (`parse_etag`, `format_etag`, `strong_match`, `weak_match`, `match_if_match`, `match_if_none_match`) and RFC 9111 `CacheControl` parser, fluent UFCS builder (`set_public`, `set_private`, `set_no_store`, `set_no_cache`, `set_must_revalidate`, `set_immutable`, `set_max_age`, `set_s_maxage`, `set_swr`, `format_header`), and shared/private `freshness_lifetime`.
  - **`stdlib/sync/lease.k`** (new): pure-K Kleppmann fenced `LeaseTable` (`init`, `acquire`, `renew`, `release`, `verify`, `reclaim_expired`, `active_count`) with strictly monotonic 64-bit fencing tokens, overflow-safe saturating expirations (`sat_add_ms`), bounded capacity, and stale-holder isolation.
- **Formal Verification & 100.00% Line Coverage**:
  - `test/formal_ga_m9_z3.py`: 4 Z3 SMT-LIB2 theorems proving `sat_add_ms` overflow freedom, ETag strong/weak monotonicity, RFC 9111 shared cache privacy/no-store safety, and non-negative span durations (`4/4 unsat`).
  - `specs/tla/FencedLeaseAndHttpCache.tla` + `.cfg`: verified with real **`tlc2.TLC` (OpenJDK 21)** (`6,690` states generated, `846` distinct states, `0` errors, depth `14`, `2/2` planted mutants killed for `NoStaleRelease` & `NoStaleWrite`).
  - `test/stdlib/stdlib_ga_m9.k`: full E2E test suite achieving **100.00% exact K line coverage** across all 3 new modules via `gcov` (`264/264` + `183/183` + `107/107` = `554/554`, `0` missed lines, `0` compiler warnings).

### Enterprise GA Milestone 8 (Wave 19 — Pure-K Compiler Multi-Return Closure Fix, X.509 CRL v2, Webhook Signatures & Zero-Cost Functional Combinators)

- **Pure-K Compiler Fix & Stage-2 Bit-Identical Self-Host**:
  - **`src/k/compiler/tc_check.k`**: fixed stale `g_tc_last_call_rets_*` / `g_tc_last_call_vals` leak when calling multi-return functions inside trailing closures or builtin call arguments (`return F()` / `find(s, { let _, b = pair(); ... })`); verified with `test/codegen/trailing_block_multiret.k` and Stage-1 == Stage-2 bit-identical self-hosting.
- **3 New 100% Pure-K Enterprise Stdlib Modules (138 Stdlib Modules Total)**:
  - **`stdlib/functional.k`** (new): zero-cost monomorphized slice combinators (`all`, `any`, `none`, `count`, `find_index`, `find_last_index`, `fold`, `each_indexed`, `zip_each`, `chunk_each`, `filter_into`, `map_into`, `partition_into`) with zero heap allocation and zero closure boxing.
  - **`stdlib/crypto/crl.k`** (new): pure-K RFC 5280 X.509 v2 CRL DER/PEM parser (`parse_der`, `parse_pem`), multi-algorithm CA signature verification (`RSA-SHA256`, `ECDSA-P256-SHA256`, `Ed25519`), freshness window checking (`is_fresh`), CRL entry reason-code parsing, and fail-closed `check_cert` lookup.
  - **`stdlib/http/signature.k`** (new): pure-K HMAC-SHA256 webhook/API request signing (`t=<unix>,v1=<hex>`), dual-secret zero-downtime rotation (`verify_rotating`), overflow-safe anti-replay timestamp skew verification (`within_skew`), fluent UFCS `Verifier`, and sticky-error RFC 9110 `WWW-Authenticate` `ChallengeBuilder`.
- **Formal Verification & 100.00% Line Coverage**:
  - `test/formal_ga_m8_z3.py`: 5 Z3 SMT-LIB2 theorems proving CRL freshness half-open bounds, overflow-free 64-bit signed anti-replay skew arithmetic, `chunk_each` progress/bounds, and `partition_into` length conservation (`5/5 unsat`).
  - `specs/tla/CrlRevocationAndWebhookAuth.tla` + `.cfg`: verified with real **`tlc2.TLC` (OpenJDK 21)** (`9,691` states generated, `350` distinct states, `0` errors, depth `10`, planted mutants killed).
  - `test/stdlib/stdlib_ga_m8.k`: full E2E test suite achieving **100.00% exact K line coverage** across all 3 new modules (`284/284` + `146/146` + `258/258` = `688/688`, `0` missed lines).

### Enterprise GA Milestone 7 (Wave 18 — Pure-K Fluent UFCS Builder Chaining & Real TLC Verification)

- **Ergonomic UFCS Method Chaining (`-> Self&`) with Sticky-Error Safety** (100% backward-compatible with all existing procedural functions):
  - **`stdlib/http/cors.k`**: added sticky `has_err` latch to `CorsPolicy` + fluent chain `p.reset().any_origin(b).credentials(b).max_age(s).origin(o).method(m).header(h).expose(e).is_valid()` / `p.check(...)` and `d.write_headers(out)`.
  - **`stdlib/encoding/multipart.k`**: added sticky `has_err` latch to `Writer` + fluent chain `w.init(b).field(k, v).file(k, fnm, ct, data).finish().ok()`.
  - **`stdlib/cache.k`**: added prefix-free fluent UFCS methods on `TtlCache` (`c.init(...).set(...).set(...)`, `c.get`, `c.del`, `c.evict_expired`, `c.count`, `c.bytes`, `c.clear`).
  - **`stdlib/resilience.k`**: added prefix-free fluent UFCS methods on `CircuitBreaker` (`cb.configure(...).record_failure_at(...)`, `cb.allow`, `cb.record_success`, `cb.state`, `cb.reset`) and `RetryBudget` (`rb.configure(...).deposit()`, `rb.try_retry`, `rb.tokens`).
  - **`stdlib/errors.k`**: added fluent UFCS methods on `Error` (`e.set(...).wrap(...)`, `e.clear`, `e.ok`, `e.has_code`, `e.http_code`, `e.grpc_code`, `e.retryable`, `e.write_chain`).
- **Formal Verification & E2E Coverage**:
  - `verification/ga-m7/m7_proofs.smt2`: 6 Z3 SMT2 theorems proving sticky-error monotonicity & quota preservation (`6/6 unsat`, `6/6` planted mutants killed).
  - `specs/tla/FluentStickyError.tla` + `.cfg`: verified with real **`tlc2.TLC` (OpenJDK 21)** (`15` distinct states, `4/4` actions enabled, `2/2` TLC mutants killed); also confirmed real `tlc2.TLC` `PASS` on GA M4–M6 TLA+ specs (`CacheAndSingleflight`, `CircuitBreakerAndBudget`, `JsonPatchAndCors`).
  - `test/stdlib/stdlib_ga_m7_fluent.k`: full fluent chaining & sticky-error monotonicity E2E suite — literal **100.00% line & branch coverage** across all 5 modified stdlib modules.

### Enterprise GA Milestone 6 (Wave 17 — 100% Pure K, 135 Stdlib Modules, Zero C Runtime Bloat)

- **`stdlib/encoding/jwk.k`** (new): pure-K **RFC 7517** JWK & JWKS (`{"keys":[...]}`) parser supporting `RSA`, `EC` (`P-256` -> 65-byte uncompressed SEC1), and `OKP` (`Ed25519`), bounded by `max_keys`, with `jwks_find_kid`, `extract_jwt_header`, and zero-trust OIDC **`verify_jwt`** (auto-routing by `kid` across `RS256` / `PS256` / `ES256` / `EdDSA` while strictly blocking cross-family `kty` ↔ `alg` key-confusion attacks).
- **`stdlib/json/patch.k`** (new): pure-K **RFC 7396** JSON Merge Patch (`merge_patch` with `max_depth` recursion guard) and atomic **RFC 6902** JSON Patch (`apply_patch` supporting `add`, `remove`, `replace`, `move`, `copy`, `test` across nested objects & arrays with `-` append, RFC 6901 `~0`/`~1` escapes, proper-prefix move rejection, `max_ops` DoS cap, and all-or-nothing output semantics).
- **`stdlib/http/cors.k`** (new): pure-K Fetch-specification **HTTP CORS** policy validator (`policy_validate`, rejecting wildcard `*` + `allow_credentials = true`), exact-origin & preflight evaluator (`evaluate` preventing origin-prefix spoofing and enforcing case-insensitive `Access-Control-Request-Headers`), and CRLF header formatter (`format_headers`).
- **Formal Verification & E2E Coverage**:
  - `verification/ga-m6/m6_proofs.smt2`: 8 Z3 SMT2 theorems (`8/8 unsat`, `8/8` planted mutants killed).
  - `specs/tla/JsonPatchAndCors.tla` + `.cfg`: TLA+ safety model for atomic RFC 6902 patch staging & CORS security invariants (496 states, 32,528 transitions, 5/5 actions covered, 0 violations, `4/4` planted mutants killed).
  - `test/stdlib/stdlib_ga_m6.k`: OpenSSL-signed `kid`-routed `RS256`/`PS256` + pure-K `ES256`/`EdDSA` JWKS verification, RFC 7396 Appendix A + atomic RFC 6902 patch suites, and CORS preflight/security tests — literal **100.00% line & branch coverage** across all 3 new modules (`jwk.k` `150/150`, `json/patch.k` `366/366`, `http/cors.k` `139/139`).

### Enterprise GA Milestone 5 (Wave 16 — 100% Pure K, 132 Stdlib Modules, Zero C Runtime Bloat)

- **`stdlib/crypto/x509.k`** (new): pure-K **RFC 5280** X.509 v3 DER & PEM certificate parser (`parse_der`, `parse_pem`, `san_count`, `san_dns`), `UTCTime` (RFC 5280 1950–2049 pivot) & `GeneralizedTime` validity checker (`is_valid_at`), strict **RFC 6125** wildcard hostname matcher (`match_hostname`, `match_dns_pattern` — forbids CN fallback when SANs exist and rejects single-label `*.com` / non-leftmost wildcards), and multi-algorithm issuer cryptographic signature verification (`verify_signature` for **RSA-PKCS1v1.5-SHA256**, **ECDSA-P256-SHA256**, and **Ed25519**).
- **`stdlib/jwt.k`**: upgraded from symmetric-only (`HS256`/`HS512`) to full enterprise asymmetric **OIDC / RFC 7518 JWS** support — **`verify_rs256`**, **`verify_ps256`**, **`sign_es256` / `verify_es256`** (RFC 6979 deterministic P-256 + RFC 7518 64-byte `R || S` via `der_ecdsa_to_raw64`), and **`sign_eddsa` / `verify_eddsa`** (RFC 8032 Ed25519), while maintaining strict algorithm-confusion defenses and `exp`/`nbf` claim enforcement.
- **`stdlib/resilience.k`** (new): pure-K enterprise fault-tolerance primitives — **`CircuitBreaker`** FSM (`Closed` → `Open` → `HalfOpen` with monotonic cooldown & bounded probes), overflow-safe exponential **`backoff_delay_ms`** with optional SplitMix64 full jitter, and Envoy/Finagle-style **`RetryBudget`** token bucket preventing cascading retry storms.
- **Formal Verification & E2E Coverage**:
  - `verification/ga-m5/m5_proofs.smt2`: 8 Z3 SMT2 theorems (`8/8 unsat`, `8/8` planted mutants killed).
  - `specs/tla/CircuitBreakerAndBudget.tla` + `.cfg`: TLA+ safety model for `CircuitBreaker` & `RetryBudget` (30 states, 133 transitions, 9/9 actions covered, 0 violations, `4/4` planted mutants killed).
  - `test/stdlib/stdlib_ga_m5.k`: real OpenSSL-generated RSA-2048 CA, ECDSA P-256 leaf & Ed25519 (GeneralizedTime 2059) X.509 v3 certificates, real OpenSSL RS256/PS256 + K-signed ES256/EdDSA JWTs, and full resilience FSM/backoff/budget tests — literal **100.00% line & branch coverage** across all 3 modules (`x509.k` `298/298`, `jwt.k` `166/166`, `resilience.k` `81/81`).

### Enterprise GA Milestone 4 (Wave 15 — 100% Pure K, 130 Stdlib Modules, Zero C Runtime Bloat)

- **`stdlib/crypto/rsa.k`** (new): pure-K **RFC 8017 RSA-2048/3072/4096** modular exponentiation via CIOS Montgomery multiplication (`mod_exp`), constant-time full-EM **RSASSA-PKCS1-v1_5 SHA-256** verification (`verify_pkcs1_v15_sha256`, immune to Bleichenbacher forgery), and **RSASSA-PSS SHA-256** verification (`verify_pss_sha256` with MGF1-SHA256 & exact RFC 8017 §9.1.2 top-bit masking for TLS 1.3 `rsa_pss_rsae_sha256` and OIDC `PS256`).
- **`stdlib/cache.k`** (new): bounded TTL + byte-quota LRU cache (`TtlCache`: `cache_init`, `cache_put`, `cache_get`, `cache_delete`, `cache_evict_expired`, `cache_len`, `cache_bytes`, `cache_clear`, plus automatic tombstone compaction bounding pool memory under steady-state churn) and zero-latency OS `Condvar`-backed **`Singleflight`** request coalescer (`sf_new`, `sf_enter`, `sf_complete`, `sf_last_ok`, `sf_reset`, `sf_free`) for cache-stampede protection.
- **`stdlib/encoding/multipart.k`** (new): pure-K **RFC 7578** HTTP `multipart/form-data` boundary parser (`parse_boundary`), streaming `Writer` (`writer_init`, `write_field`, `write_file`, `writer_finish`) with CRLF/NUL injection guards, and DoS-bounded `parse_form` enforcing `max_parts` & `max_total_bytes`.
- **Formal Verification & E2E Coverage**:
  - `verification/ga-m4/m4_proofs.smt2`: 8 Z3 SMT2 theorems including an exact 32-bit bitvector proof of 5-round Newton-Raphson Montgomery `n0inv` (`8/8 unsat`, `8/8` planted mutants killed).
  - `specs/tla/CacheAndSingleflight.tla` + `.cfg`: TLA+ safety model for bounded `TtlCache` & single-leader `Singleflight` (992 states, 9,280 transitions, 8/8 actions covered, 0 violations, `4/4` planted mutants killed).
  - `test/stdlib/stdlib_ga_m4.k` (genuine OpenSSL RSA-2048 PKCS#1 v1.5 & RSA-PSS vectors, bounded LRU/TTL/compaction, RFC 7578 roundtrip & DoS rejection) + `test/threads/stdlib_cache_singleflight.k` (4-thread Condvar contention test) — literal **100.00% line & branch coverage** across all 3 new modules (`199/199`, `139/139`, `138/138`).

### Enterprise GA Milestone 3 (Wave 14 — 100% Pure K, 127 Stdlib Modules, Zero C Runtime Bloat)

- **`stdlib/http/h2.k`**: added full **RFC 7541 Appendix B canonical Huffman encoder & strict §5.2 decoder** (`hpack_huffman_encode`, `hpack_huffman_decode`, `hpack_encode_str_huffman`), wired transparently into `hpack_decode_block` so HTTP/2 headers from Nginx/Envoy/Cloudflare/gRPC decode natively while strictly rejecting non-EOS 0-padding, overlong `>= 8`-bit padding, and explicit EOS symbols.
- **`stdlib/io.k`**: added composable streaming I/O combinators — bounded FIFO `RingPipe` (`pipe_init`, `pipe_write`, `pipe_read`, `pipe_close_write`, `pipe_len`, `pipe_avail`, `pipe_eof`), `read_exact`, `discard`, `tee_read`, `chain_read`, and quota-enforcing `CountingWriter` (`counting_writer_new`, `counting_write`).
- **`stdlib/errors.k`** (new): structured enterprise error chains (`Error`, `error_new`, `error_wrap`, `error_clear`, `is_ok`, `is_code`, `format_chain`) with 16 canonical codes mapped 1:1 to HTTP (`http_status`) & gRPC (`grpc_status`) plus `is_retryable`.
- **Formal Verification & E2E Coverage**:
  - `verification/ga-m3/m3_proofs.smt2`: 8 Z3 SMT2 theorems (`8/8 unsat`, `8/8` planted mutants killed).
  - `specs/tla/RingPipeAndHuffman.tla` + `.cfg`: TLA+ safety model for `RingPipe` FIFO conservation & Huffman bit-accumulator draining (320 states, 1,136 transitions, 5/5 actions covered, 0 violations, `4/4` planted mutants killed).
  - `test/stdlib/stdlib_ga_m3.k` (bit-for-bit RFC 7541 Appendix C.4/C.6 vectors, all 256 byte values roundtrip, strict §5.2 rejections, `io` combinators, and `errors` chains).

### Enterprise GA Milestone 2 (Wave 13 — 100% Pure K, 126 Stdlib Modules, Zero C Runtime Bloat)

- **`stdlib/http/h2.k`** (new): pure-K RFC 9113 HTTP/2 wire framing (`DATA`/`HEADERS`/`SETTINGS`/`WINDOW_UPDATE`/`RST_STREAM`/`GOAWAY`/`PING`, preface validation, 24-bit frame & 31-bit stream ID codecs), connection & stream flow-control state machine with strict parity/monotonicity/overflow guards & **CVE-2023-44487 Rapid-Reset defense**, and full **RFC 7541 HPACK** static (all 61 Appendix A entries) + bounded dynamic header compression with 32-byte overhead accounting and anti-HPACK-bomb limits.
- **`stdlib/net/grpc.k`** (new): pure-K gRPC 5-byte length-prefixed wire framing (optional transparent gzip compression + `max_msg_bytes` anti-OOM enforcement), all 17 canonical gRPC status codes, overflow-safe `grpc-timeout` (`H`/`M`/`S`/`m`/`u`/`n`, including Z3-discovered `>2562047H` `i64` clamp fix), and `grpc-message` percent-encoding/decoding.
- **Compliance, Adversarial Fuzzing & Formal Verification**:
  - `test/stdlib/stdlib_ga_m2_h2_grpc.k`: full RFC 9113 + RFC 7541 Appendix C + gRPC E2E suite (100.00% coverage across both new modules).
  - `test/stdlib/stdlib_ga_m2_compliance.k`: Wycheproof-style cryptographic tamper/malleability vectors (AES-256-GCM, XChaCha20-Poly1305, Ed25519 non-canonical `S >= L`, RFC 7748 X25519 & low-order point rejection, JWT `alg:none`), JSONTestSuite adversarial inputs, and 300-round deterministic PRNG-seeded parser fuzzing across HTTP/2, HPACK, gRPC, streaming JSON, TZif, and `fmt` parsers (executed under ASan + UBSan in CI).
  - `verification/ga-m2/m2_proofs.smt2`: 8 Z3 SMT2 theorems (`8/8 unsat`, `8/8` planted mutants killed; caught and fixed `grpc-timeout` `"99999999H"` `i64` overflow).
  - `specs/tla/Http2FlowControl.tla` + `.cfg`: TLA+ safety model for HTTP/2 flow control, stream lifecycle, Rapid-Reset defense, and HPACK eviction (690 states, 3,015 transitions, 10/10 actions covered, 0 violations, `4/4` planted mutants killed).

## v0.8.4 (2026-12-17)

Enterprise GA Milestone 1 (Wave 12 — **100% pure K, zero C runtime additions**, **124 pure-K stdlib modules total**): OS `Condvar`-backed zero-latency `sync::{Condvar,Once,Semaphore,RwLock}` (writer-fair), structured `context` with cascading cancellation & W3C `traceparent`, bounded HTTP/1.1 Keep-Alive `http.pool`, exact 19-digit IEEE-754 `fmt::parse_f64`, cross-platform Windows/WASI `time.tz` built-in zone fallback, Z3 + TLA+ safety proofs (`8/8 unsat`, `12/12` Wave 12 planted mutants killed), and **`50,439 / 50,439` (`100.00%`) 4-OS line coverage across all 170 tracked LLVM files and `S1..S8`**.

### Highlights

- **Enterprise GA Milestone 1 (Wave 12 — 100% Pure K, 124 Stdlib Modules, Zero C Runtime Bloat)**:

- **`stdlib/sync.k`**: exposed `sync::Condvar` over the existing OS condition-variable runtime hooks (`pthread_cond` / `CONDITION_VARIABLE`) and upgraded `Once`, `Semaphore`, and `RwLock` from `sleep_ms(1)` polling to **zero-latency OS Condvar blocking wakeups**, including **writer-fair `RwLock`** starvation prevention (`wait_w`).
- **`stdlib/context.k`** (new): Go-style structured request `Context` with O(depth) cascading ancestor cancellation (`with_cancel`), monotonic deadline tightening (`with_deadline`/`with_timeout`/`remaining_ms`), inherited request-scoped KV metadata (`with_value`/`get_value`), and strict **W3C Trace Context (`traceparent`)** parsing, formatting, root generation, and child span derivation.
- **`stdlib/http/pool.k`** (new): bounded HTTP/1.1 Keep-Alive TCP/TLS connection pool (`pool_init`, LIFO `pool_acquire` with TTL expiration & non-blocking `net::poll_read(sock, 0)` peer-EOF liveness probing, `pool_release` enforcing `max_per_host` & `max_total`, `pool_evict_expired`, `pool_close_all`).
- **`stdlib/fmt.k`**: upgraded `parse_f64` from cumulative `* 0.1` scaling to exact 19-digit `u64` integer mantissa accumulation + exact IEEE-754 `10^0..10^22` power-of-10 table scaling (0 ULP on standard decimals, exact overflow/underflow handling).
- **`stdlib/time/tz.k`**: added `tz::lookup_builtin` cross-platform IANA fixed-offset fallback table (18 major global zones) used cleanly by `load_location` on Windows, WASI, and minimal containers without `/usr/share/zoneinfo`.
- **Formal Verification & E2E Coverage**:
  - `verification/ga-m1/m1_proofs.smt2`: 8 Z3 SMT2 theorems (`8/8 unsat`, `8/8` planted mutants killed).
  - `specs/tla/ContextAndPool.tla` + `.cfg`: TLA+ safety model for cascading `Context` trees, writer-fair `RwLock`, and bounded `http.pool` (2,496 states, 16,512 transitions, 12/12 actions covered, 0 violations, `4/4` planted mutants killed).
  - `test/stdlib/stdlib_ga_m1.k` + upgraded `test/threads/stdlib_sync_primitives.k`.

## v0.8.3 (2026-12-17)

Pure-K standard library Wave 11 expansion (+8 production-essential pure-K modules + 4 pure-K `sync` concurrency primitives — **122 pure-K stdlib modules total**, zero C runtime additions), backed by Z3 SMT2 + TLA+ safety verification (`8/8` Z3 proofs `unsat`, `12/12` Wave 11 planted mutants killed) and **`50,108 / 50,108` (`100.00%`) 4-OS line coverage across all 168 tracked LLVM files and `S1..S8`**.

### Highlights

- **Pure-K Standard Library Wave 11 (+8 Modules, 122 Total, Zero C Runtime Bloat)**:

- **`stdlib/io.k`**: seekable `BytesReader`, `LimitReader`, `BufWriter`, bounded-token `LineScanner` (DoS guard), and `copy_file_chunked`.
- **`stdlib/fmt.k`**: overflow-safe `parse_i64_base` / `parse_u64_base` (bases 2..36 & base-0 auto-prefix, exact `INT64_MIN`), `parse_f64`, `parse_bool`, `pad_left`/`pad_right`/`center`, `format_int_grouped`, `format_float_fixed`, `format_bytes_human`, and `Args` + `format` placeholder template engine.
- **`stdlib/fs.k`**: symlink-safe iterative `walk_dir`, `glob_walk` (basename & relative-path globs), `dir_size_bytes`, `copy_tree`, `find_up`, and CSPRNG-unique `temp_file`.
- **`stdlib/testing.k`**: structured test `Suite` (`expect`, `expect_eq_{i64,u64,f64,str}`, `expect_contains`, `format_summary`) and micro-benchmark statistics (`BenchResult`, `bench_compute` min/max/mean/P50/P95/P99/ops/MB/s, `bench_format`).
- **`stdlib/sync.k`**: added 4 pure-K composite concurrency primitives (`Once`, `WaitGroup`, `Semaphore`, `RwLock`) built directly on existing atomics/mutexes/cancel tokens.
- **`stdlib/collections/btree.k`**: cache-friendly arena-backed ordered B-Tree (`T = 4`, keys `[3..7]`, `insert`/`get`/`contains`/`remove` with borrow/merge/root-collapse, `min_key`/`max_key`, `lower_bound`/`upper_bound`, `range_query`, `verify_invariants`).
- **`stdlib/rand.k`**: `Xoshiro256**` + `SplitMix64` + OS CSPRNG seeding, exact zero-bias rejection `next_u64_bound`/`range_i64`, `next_f64`/`uniform_f64`/`bernoulli`/`normal_f64`/`exp_f64`, Fisher-Yates `shuffle_i64`, `weighted_index`, and Floyd's O(k) `sample_k`.
- **`stdlib/json/stream.k`**: zero-copy O(1)-memory RFC 8259 pull JSON tokenizer (`MAX_DEPTH = 64`), `skip_value`, `unescape_string` (UTF-16 surrogate pairs), and `ndjson_next`.
- **`stdlib/time/tz.k`**: pure-K RFC 8536 TZif v1/v2/v3 binary parser, fixed-offset parser (`UTC+08:00`), traversal-safe OS zoneinfo loader, and O(log n) `offset_at`/`abbr_at`/`to_local`/`from_local`.
- **Formal Verification & E2E Coverage**:
  - `verification/stdlib-wave11/wave11_proofs.smt2`: 8 Z3 SMT2 theorems (8/8 `unsat`, 8/8 planted mutants killed).
  - `specs/tla/SyncPrimitives.tla` + `.cfg`: TLA+ safety model for `Once`/`WaitGroup`/`Semaphore`/`RwLock` (2,640 reachable states, 21,016 transitions, 9/9 actions covered, 0 violations, 4/4 planted mutants killed).
  - `test/stdlib/stdlib_wave11_io_fmt_fs_testing.k`, `test/stdlib/stdlib_wave11_btree_rand_json_tz_sync.k`, and `test/threads/stdlib_sync_primitives.k`.

## v0.8.2 (2026-12-17)

Pure-K standard library expansion (+81 zero-dependency pure-K modules across cryptography, compression, encodings, HTTP/networking, data structures, math, and CLI/text/ops — **114 pure-K stdlib modules total**), full cross-platform compiler/runtime hardening (Windows MSVC `MemoryBarrier` & `/RTC1` fixes, gzip OOB fix, ARM64 SHA2 guard), and **literal `100.00%` 4-OS line coverage enforced across all `S1..S8` subsystems (`48,421/48,421` LLVM lines, `0.010%` exemptions)**.

### Highlights

- **100.00% 4-OS Coverage Gate Enforcement (`.github/workflows/coverage.yml`, `CMakeLists.txt`, `src/runtime/runtime_os.h`, `stdlib/tls.k`, `stdlib/channel.k`, `extensions/cordis/*`)**:
  - Upgraded CI coverage workflow to `Coverage (100% Gate)` enforcing `100.0%` line coverage per subsystem across `S1..S6` (`48,421/48,421` across 160 files), `S7` (`--test-coverage-lines=100`), and `S8` (`--enforce-min 100.0`), with `0.010%` exemptions (`4/39,072` lines, zero new exemptions added).
  - Closed all 173 remaining uncovered lines across `S1..S5`: deduplicated Cordis lazy mutex init into `cordis_service::lazy_mutex`/`lazy_mutex_init`, eliminated dead/unreachable branches in `stdlib/tls.k` and `stdlib/channel.k`, eliminated Clang `#elif`/`#else` and Windows `do-while` coverage mapping artifacts in `src/runtime/runtime_os.h`, and added deterministic cross-platform unit tests & fault-injection coverage across `test/runtime_unit_test.c`, `test/core_unit_test.c`, and `test/stdlib/*.k`.

- **Cross-Platform Compiler, Runtime & Coverage Hardening (`src/k/toolchain.k`, `src/runtime/runtime_impl.h`, `src/runtime/runtime_os.h`, `test/runtime_unit_test.c`, `test/stdlib/stdlib_native_caps.k`)**:
  - Fixed Windows MSVC `cl.exe` stdout/stderr pipe-ordering race in `sh_tc_describe()` (`src/k/toolchain.k`), scanning full combined output for the compiler version so the toolchain cache key never flips between `msvc-<ver>-<hash>` and `msvc--<hash>`.
  - Fixed a 1-byte end-of-buffer out-of-bounds read in `k_gzip_compress` (`src/runtime/runtime_os.h`, `src/runtime_inline.h`) when an LZ77 match reaches the end of input (`best_len >= max_l` early exit and `best_len + 2 <= len - pos` lazy-match guard).
  - Fixed Windows MSVC `MemoryBarrier` unresolved external symbol in `k_main_regions_*` (using `<intrin.h>` `_InterlockedOr` full fence across x86/x64/ARM64) and eliminated MSVC `C4090`/`C4133` lock mismatch in `k_gz_crc_init` (`SRWLOCK`).
  - Fixed macOS ARM64 `-march=armv8-a` (no-`+crypto`) cross-compile guard for `k_sha256_blocks_arm64` (gating strictly on `__ARM_FEATURE_SHA2 || __ARM_FEATURE_CRYPTO`) and added `rt.crypto.no_sha256_hw` fault-injection seam for scalar SHA-256 verification.
  - Fixed macOS `test/debug_lines.py` cold-start `lldb --version` 15-second timeout flake by raising LLDB probe and batch execution timeouts to 90 seconds, enriched `k_msvc_rtc_report` in `src/k_main.c`, and scoped MSVC Debug `/RTC1` away from auto-generated `k_stage0_selfhost`/`k_selfhost` archives in `CMakeLists.txt` (preserving `/RTC1` on all hand-written C host targets) to eliminate Visual Studio 18 (MSVC 19.52) `/RTCs` false stack-guard aborts.
  - Added single-thread non-blocking loopback TLS 1.2/1.3 + mTLS, hostname-mismatch, Kraft-limited / fixed-Huffman / multi-block gzip, and `net::connect_ip` / `poll_multi` / `CancelToken` timeout coverage tests to maintain `100.00%` 4-OS line coverage.
- **Industry Best-Practice Pure-K Standard Library Expansion (+81 Modules, 114 Total, Zero C Dependencies)**:
  - **`stdlib/path.k`**: cross-platform lexical `clean`, `join`, `join3`, `dir`, `base`, `stem`, `ext`, `with_ext`, `relative`, traversal-safe `safe_join`, and non-backtracking `match_glob`.
  - **`stdlib/url.k`**: RFC 3986 `parse`/`format` (IPv6 `[::1]`, userinfo, port, fragment), §5.2 relative `resolve`, strict percent-codec, and query-string `query_append`/`query_get`.
  - **`stdlib/uuid.k`**: RFC 9562 `v4` (CSPRNG), `v7` / `v7_at_ms` (time-ordered sortable), `v8_sha256` (deterministic), canonical/uppercase/URN/braced/compact `parse` & `format`, and lexicographic `cmp`.
  - **`stdlib/hash.k` & `stdlib/crypto.k`**: streaming & one-shot `crc32` (IEEE), `crc32c` (Castagnoli), `adler32`, `fnv1a_64`, keyed `siphash24` (HashDoS-resistant), plus FIPS 180-4 `sha512`, `hmac_sha512`, and RFC 2898 `pbkdf2_hmac_sha256`.
  - **`stdlib/collections.k`**: generic `Deque<T>`, CSPRNG-seeded `Set<K>`, packed `BitSet` (with hardware `popcount`/`ctz`), and O(1) bounded `LruCache<K, V>`.
  - **`stdlib/http/server.k`**: RFC 9112 smuggling-hardened HTTP/1.1 request parser (rejecting `CL`+`TE` and duplicate `CL`), chunked transfer decoder, CRLF-safe response encoder, and keep-alive `serve_conn<Handler>`.
  - **`stdlib/log.k`**: structured logging in logfmt (`FMT_TEXT`) and NDJSON (`FMT_JSON`) with RFC 3339 UTC timestamps, level filtering, and thread-safe stderr emission.
  - **`stdlib/cli.k`**: POSIX/GNU CLI parser (`--flag=val`, `--no-flag`, `-abc` short clusters, `--` sentinel, auto `--help`).
  - **`stdlib/toml.k`**: TOML v1.0 parser (`[tables]`, dotted keys, escaped/literal strings, hex/oct/bin/underscore ints, floats, bools, arrays, duplicate-key rejection, line-numbered diagnostics).
  - **`stdlib/semver.k`**: strict SemVer 2.0.0 `parse`/`format`/`cmp` and constraint `matches` (`=`, `>=`, `<=`, `>`, `<`, `^`, `~`, `*`, comma-separated AND clauses).
  - **`stdlib/jwt.k`**: RFC 7519 HS256/HS512 signing and constant-time `verify` (rejecting `alg: "none"` and algorithm confusion, enforcing `exp`/`nbf`).
  - **`stdlib/dotenv.k` & `stdlib/encoding/ini.k`**: 12-Factor `.env` parser (`export`, quotes, `${VAR}` interpolation) and roundtrip INI parser/formatter (`[section]`, `;`/`#` comments, typed getters).
  - **`stdlib/text/template.k`**: Mustache-style template engine with XSS-safe HTML-escaped `{{key}}`, raw `{{{key}}}`, truthy/inverted sections, comments, and strict tag-balance checks.
  - **`stdlib/archive/tar.k`**: POSIX USTAR tar writer & checksum-verified reader (pairs directly with `compress.gzip` for zero-C-dep `.tar.gz`).
  - **`stdlib/net/ws.k`**: RFC 6455 WebSocket frame encoder/decoder (7/16/64-bit lengths, masking, strict protocol violation checks) and §1.3 `accept_key`.
  - **`stdlib/rate.k`**: deterministic nanosecond `TokenBucket`, overflow-safe exponential backoff with AWS Full Jitter, and 3-state `CircuitBreaker`.
  - **`stdlib/net/ip.k`**: IPv4/IPv6 strict parser (anti-octal SSRF defense), canonical RFC 5952 formatter, CIDR prefix algebra (`masked`/`contains`/`overlaps`), and SSRF predicates (`is_loopback`/`is_private`/`is_link_local`/`is_cgnat`/`is_global_unicast`, unwrapping IPv4-mapped IPv6).
  - **`stdlib/encoding/base32.k` & `stdlib/encoding/pem.k`**: RFC 4648 Base32/Base32hex codec with canonical zero-pad-bit checks, and RFC 7468 multi-block PEM armor encoder/decoder.
  - **`stdlib/encoding/cbor.k`**: RFC 8949 CBOR streaming encoder and bounded decoder (`MAX_DEPTH = 64` DoS protection).
  - **`stdlib/crypto/otp.k`**: RFC 4226 HOTP & RFC 6238 TOTP (SHA-1/SHA-256/SHA-512), constant-time skew-window verification, and `otpauth://` URI formatter.
  - **`stdlib/heap.k`**: generic trailing-block binary heap (`heapify`/`push`/`pop`) and deterministic FIFO `PriorityQueue<T>`.
  - **`stdlib/http/mime.k`**: MIME extension table, RFC 2045 media-type parser, and RFC 7578 `multipart/form-data` encoder & streaming parser.
  - **`stdlib/text/diff.k`**: O(min(m, n))-space Levenshtein edit distance and LCS unified diff formatter (`--- a / +++ b / @@ ... @@`).
  - **`stdlib/http/router.k` & `stdlib/http/cookie.k`**: method-aware HTTP path router (exact > `:param` > `*wildcard`, 405 `Allow` vs 404) and RFC 6265 Cookie/`Set-Cookie` parser/hardened formatter.
  - **`stdlib/metrics.k`**: Prometheus/OpenMetrics `Counter`, `Gauge`, `Histogram`, and v0.0.4 text exposition formatters.
  - **`stdlib/encoding/xml.k` & `stdlib/encoding/protobuf.k`**: W3C XML 1.0 streaming pull tokenizer + entity codec, and Protocol Buffers v3 binary wire codec (varint, ZigZag, fixed32/64, f32/f64, bytes, unknown-field skip).
  - **`stdlib/text/unicode.k` & `stdlib/text/cron.k`**: strict RFC 3629 UTF-8 validator/codec/truncation/U+FFFD sanitizer, and 5-field POSIX/Vixie cron parser + jump-ahead UTC `next_after` scheduler.
  - **`stdlib/crypto/blake2b.k`**: RFC 7693 BLAKE2b streaming/one-shot cryptographic hash and keyed MAC (`sum256`, `sum512`, 1..64B digests).
  - **`stdlib/crypto/ed25519.k`**: RFC 8032 Ed25519 digital signatures (`public_key`, deterministic `sign`, non-malleable `verify`) in pure constant-time K.
  - **`stdlib/encoding/yaml.k` & `stdlib/encoding/msgpack.k`**: YAML 1.2 safe configuration subset parser (nested maps, block/flow lists, typed getters) and MessagePack full-spec binary codec with bounded `skip_value`.
  - **`stdlib/json/pointer.k`**: RFC 6901 JSON Pointer token escaping and DOM `resolve` over `stdlib/json.k`.
  - **`stdlib/text/markdown.k` & `stdlib/text/shell.k`**: XSS-safe Markdown-to-HTML renderer (blocking `javascript:`/`data:` URLs) and POSIX `shlex` word splitter/quoter.
  - **`stdlib/stats.k` & `stdlib/net/dns.k`**: descriptive statistics, P50/P95/P99 percentiles, linear regression, Welford/Chan `RunningStats`, and RFC 1035 DNS wire query/response codec with anti-loop compression pointer decoding.
  - **`stdlib/crypto/argon2.k`**: RFC 9106 Argon2id/Argon2i/Argon2d memory-hard KDF (verified against official §5.1–§5.3 vectors) with PHC string `encode_phc` and constant-time `verify_phc`.
  - **`stdlib/compress/lz4.k`**: LZ4 block format compressor and zip-bomb-safe `decompress_block` with overlapping RLE match support.
  - **`stdlib/encoding/asn1.k` & `stdlib/encoding/ulid.k`**: ITU-T X.690 strict ASN.1 DER TLV/integer/OID codec and 128-bit Crockford Base32 ULID sortable identifier generator/parser.
  - **`stdlib/archive/zip.k`**: PKZIP Store archive writer and CRC-32-verified reader with anti-Zip-Slip traversal protection.
  - **`stdlib/collections/bloom.k` & `stdlib/collections/trie.k`**: double-hashed Bloom Filter (`union_with`/`fill_ratio`) and arena-backed byte-key Prefix Tree (`count_with_prefix`/`longest_prefix`).
  - **`stdlib/text/table.k`**: UTF-8 rune-width-aware CLI table formatter supporting ASCII, Unicode box-drawing, and Markdown styles with left/right column alignment.
  - **`stdlib/crypto/x25519.k` & `stdlib/crypto/hkdf.k`**: RFC 7748 constant-time X25519 ECDH (verified against official §5.2 & §6.1 vectors, rejecting all-zero low-order shared secrets) and RFC 5869 HKDF-SHA256 / HKDF-SHA512.
  - **`stdlib/encoding/base58.k` & `stdlib/encoding/leb128.k`**: Base58 / Base58Check (double-SHA-256 4-byte checksum) and strict unsigned/signed LEB128 + ZigZag binary integer codecs.
  - **`stdlib/collections/ringbuf.k` & `stdlib/collections/graph.k`**: fixed-capacity circular byte ring buffer (`write`/`read`/`peek`/`skip`/`write_overwrite`) and arena-backed directed weighted graph (BFS shortest path, Dijkstra, Kahn topological sort, cycle detection).
  - **`stdlib/time/duration.k` & `stdlib/text/case.k`**: Go-style & ISO-8601 nanosecond duration parser/formatter (`1h30m`, `1.5s`, `P1DT2H3M4.05S`) and acronym-aware identifier case converter (`snake_case`, `SCREAMING_SNAKE`, `kebab-case`, `camelCase`, `PascalCase`, `Title Case`).
  - **`stdlib/crypto/scrypt.k` & `stdlib/crypto/aes256.k`**: RFC 7914 scrypt memory-hard KDF (verified against §12 vectors) and FIPS 197 constant-time AES-256 + NIST SP 800-38D AES-256-GCM AEAD (verified against FIPS 197 C.3 & NIST GCM vectors).
  - **`stdlib/encoding/bech32.k` & `stdlib/encoding/punycode.k`**: BIP-173/BIP-350 Bech32 & Bech32m checksummed encoding (`convert_bits`, `encode`, `decode`) and RFC 3492 Punycode / IDNA `xn--` label codec.
  - **`stdlib/math/bigint.k` & `stdlib/math/decimal.k`**: arbitrary-precision signed `BigInt` (`add`/`sub`/`mul`/`div_rem`/`pow_mod`/`gcd`) and exact base-10 financial `Decimal` (`parse`/`format`/`add`/`sub`/`mul`/`div_round` with `ROUND_HALF_UP` and Banker's `ROUND_HALF_EVEN`).
  - **`stdlib/collections/union_find.k` & `stdlib/http/sse.k`**: Disjoint-Set Union (path halving + union by size) and W3C Server-Sent Events (SSE) incremental streaming parser & CR/LF-injection-safe encoder.
  - **`stdlib/crypto/xchacha20.k` & `stdlib/crypto/sha3.k`**: draft-irtf-cfrg-xchacha HChaCha20 & XChaCha20-Poly1305 (192-bit nonce AEAD, verified against §2.2.1 & A.3.1 vectors) and NIST FIPS 202 SHA3-256/SHA3-512/SHAKE128/SHAKE256 Keccak-f[1600] streaming sponge.
  - **`stdlib/encoding/html.k` & `stdlib/http/headers.k`**: HTML5 XSS-safe entity escaper/unescaper (named, decimal, hex -> UTF-8) and RFC 9110/7617/6750 HTTP Basic/Bearer auth, Byte `Range`/`Content-Range`, and q-value `Accept-Encoding` codecs.
  - **`stdlib/collections/hll.k` & `stdlib/collections/fenwick.k`**: 1 KiB HyperLogLog streaming cardinality estimator (with Linear Counting & `merge`) and O(log n) Fenwick Tree (`prefix_sum`/`range_sum`/`lower_bound`).
  - **`stdlib/text/fuzzy.k` & `stdlib/math/rational.k`**: boundary/camelCase-scored subsequence fuzzy matcher (`match_positions`/`match_score`) and exact GCD-reduced overflow-checked `Rat` rational arithmetic.
  - **`stdlib/crypto/blake3.k`**: official BLAKE3 Merkle-tree cryptographic hash, keyed MAC, KDF, and XOF (`sum256`, `keyed_hash`, `derive_key`, verified against official BLAKE3 test vectors).
  - **`stdlib/encoding/qp.k` & `stdlib/encoding/z85.k`**: RFC 2045 §6.7 Quoted-Printable codec (76-col soft line breaks) and ZeroMQ RFC 32 Z85 binary-to-ASCII codec.
  - **`stdlib/net/mac.k`**: IEEE 802 MAC-48 / EUI-48 parser (colon/hyphen/Cisco dotted), formatter, and unicast/multicast/broadcast/LAA classifier.
  - **`stdlib/collections/cms.k` & `stdlib/collections/interval.k`**: Count-Min Sketch streaming frequency estimator (`add`/`estimate`/`merge`) and sorted coalescing 1D `IntervalSet` (`add`/`remove`/`contains`/`overlaps`).
  - **`stdlib/math/complex.k` & `stdlib/text/wrap.k`**: IEEE-754 `f64` complex arithmetic (Smith's safe `div`, `cexp`/`clog`/`csqrt`/`cpow`) and UTF-8-aware `wrap`/`indent`/`dedent`/`truncate_ellipsis`.

## v0.8.1 (2026-12-15)

Native stdlib & runtime capability release eliminating C FFI glue (`libcurl`, `zlib`, `CommonCrypto`, POSIX/macOS `sysctl`/`statvfs`/`mach`/IOKit wrappers) from downstream pure-K services — adding native **TLS 1.2/1.3 & HTTP/HTTPS client** (with per-hop SSRF/Redirect-SSRF IP hooks, Range, proxy CONNECT, and millisecond-cancellable SSE streaming), zero-dependency **RFC 1951/1952 Gzip/Deflate**, **monotonic nanosecond clock + thread-safe atomics & wakeable `CancelToken`**, **cross-platform OS host facts & non-following `lstat`/`read_dir` + lazy Apple GPU probe**, and **hardware-accelerated SHA-256** (`ARMv8 SHA2` / `x86-64 SHA-NI`, **12.2–12.9 ms** for 32 MiB warm-cache hashing, matching CommonCrypto/Go).

### Highlights

- **Native TLS 1.2/1.3 & HTTP/HTTPS Client (`stdlib/tls.k`, `stdlib/net.k`, `stdlib/http/client.k`, `src/runtime/runtime_os.h`)**:
  - **Native TLS 1.2/1.3 `tls::Conn`**: lazy `dlopen` OpenSSL 3 / macOS LibreSSL transport (zero link-time `-lssl`/`-lcrypto` dependency) supporting system root CAs + `SSL_CERT_FILE`, SNI, hostname & IP SAN verification, mTLS client & server authentication, and non-blocking pollable I/O (`client_open`, `server_open`, `handshake`, `read_some`, `write_some`, `pending`, `last_error`, `conn_close`).
  - **DNS-first networking primitives (`stdlib/net.k`)**: `net::resolve`, `net::connect_ip` (numeric-IP connect immune to DNS rebinding, universal `O_CLOEXEC`), `net::poll_multi` (simultaneous socket + `CancelToken` + `peer_fd` poll), and `net::close_abort` (`SO_LINGER {1,0}` immediate TCP RST with `k_reactor_on_fd_close` ABA guard).
  - **Bounded & streaming HTTP/HTTPS client (`stdlib/http/client.k`)**: `http_client::request` and `http_client::request_checked<OnConnectIp>` (custom methods/headers/bodies, connect + total deadlines, hard `max_response_bytes` cap, `Range` / `Content-Range`, `HTTP_PROXY`/`HTTPS_PROXY`/`NO_PROXY` + `CONNECT` tunneling, and per-hop `on_connect_ip` callback blocking private/loopback/link-local/metadata IPs across every `3xx` redirect); non-blocking cancellable SSE streaming (`stream_start`, `stream_read`, `stream_status`, `stream_close`) with millisecond-level interruption on `CancelToken::cancel()` or `peer_fd` disconnect.
- **Native RFC 1951/1952 Gzip & Deflate (`stdlib/compress/gzip.k`, `src/runtime/runtime_os.h`)**:
  - Zero-`-lz` native compressor & decompressor (`gzip::compress`, `gzip::decompress`) using thread-safe slicing-by-8 / ARM64 hardware CRC32, LZ77 + lazy matching, and exact Kraft-balanced dynamic Huffman coding; enforces hard `max_output` zip-bomb limits and rejects trailing unconsumed bytes and CRC/ISIZE mismatches (compressing a 6.7 MB JS bundle to ~2.1 MB in **~134 ms**, on par with `zlib`).
- **Monotonic Nanosecond Clock & Concurrency Primitives (`stdlib/time.k`, `stdlib/sync.k`)**:
  - Added `time::monotonic_ns()` and `time::wall_ns()`.
  - Added `stdlib/sync.k` with thread-safe `AtomicI64`, `AtomicBool`, `Mutex`, and refcounted pipe-wakeable `CancelToken` (`cancel_token_new`, `clone`, `cancel`, `is_canceled`, `mark_done`, `wait_done`, `poll_fd`, `release`) with native POSIX and Win32 implementations.
- **Cross-Platform Host Facts, Non-Following FS Walk & Apple GPU Probe (`stdlib/os.k`, `stdlib/sys.k`)**:
  - Added `os::uname_release`, `os::cpu_count`, `os::cpu_brand`, `os::mem_total_bytes`, `os::mem_available_bytes`, `os::disk_stats` (`DiskStats`), `os::host_uuid`, `os::lstat` (`FileStat`, never follows symlinks), `os::read_dir` (`DirEntry` with entry kind), `os::sysctl_u64`, and `os::sysctl_str` (with native macOS, Linux, and Win32 support).
  - Added `stdlib/sys.k` with `sys::apple_gpu_wired_limit_mb()` using lazy `dlopen` of `IOKit` `IOAccelerator` (zero framework linkage on non-Apple platforms).
- **Hardware-Accelerated SHA-256 (`stdlib/crypto.k`, `stdlib/crypto/sha256.k`, `src/runtime/runtime_os.h`)**:
  - Accelerated `crypto::Sha256` with `k_crypto_sha256_blocks` (ARMv8 `vsha256hq_u32` / x86-64 SHA-NI with atomic CPUID detection / scalar C11 fallback) and added the dedicated streaming `crypto.sha256` submodule (`init`, `update`, `final`, `digest`, `hex_digest`), hashing 32 MiB in **12.2–12.9 ms** (**~6.5×** faster than pure-K software SHA-256).

## v0.8.0 (2026-12-14)

Deep first-principles security, concurrency, C-ABI alignment, hardware cryptography, and multi-module formal verification release — completing two full bottom-up audit & closed-loop remediation passes (`M1 -> M6`) across the self-hosted compiler, pure-K stdlib (`tls`, `crypto`, `net`, `json`, `regex`, `tensor`, `os`), POSIX/Win32/WASI runtime & OS reactor, and optional pure-K Cordis microkernel; accelerating 4-way hardware **AES-128-GCM (`k_crypto_aes128_ctr_hw`) by `1.53×`** (`10.97–11.55 ms → 7.19–7.46 ms` for 16 MiB AEAD, ~2.23 GB/s), **async `spawn_async` ×40 by `9.33×`** (`252 ms → 27 ms`), and **`tensor::copy_to_f32` by `4.50×`**; proving every core invariant with **16 TLA+ specs** (17 TLC runs, 0 deadlocks, `12/12` TLA+ mutants killed), **89 Z3 SMT2 files** (336 `(check-sat)` checks, +19 new `unsat` theorems across `v080`/`v081`/`v082`), and **CBMC 6.11** (`verify_v080` + `verify_v081` + `verify_v082`: **0 failures, 100.0% `--cover cover`**, **`41/41` CBMC mutants / `57/57` total planted mutants killed**); verified with a **3-stage byte-for-byte self-hosting fixed point** (`bootstrap/k_selfhost.{c,h}` == Stage-1 == Stage-2), **6,621/6,621** E2E tests, ASan/UBSan/`-Werror=align-mismatch`, Docker Linux ARM64 execution, and Linux x86_64 / Windows x86_64 & ARM64 / WASI `-Werror` cross-builds.

### Highlights

- **Compiler Soundness, C-ABI Alignment & Optimizer (`src/k/compiler/`, `src/k/`)**:
  - **C-ABI alignment marshaling (`cg_body.k`)**: marshals multi-byte scalar `T&` (`TY_FLT` / `TY_INT > 1B`) extern arguments through naturally aligned C locals (null-guarded for `TYF_OPTIONAL`, copied back on return, using §7.8-compliant global stacks), eliminating UB and `-Walign-mismatch` warnings on packed structs passed to C FFI.
  - **Ownership, purity & constant-folding soundness (`tc_ownership.k`, `opt.k`, `bce_domain.k`)**: added `TK_QQUESTION` (`??`) to `rf_join` short-circuit ownership branching; enforced recursive `pure_type_has_mut_ref` checks on `pure fn` params/globals/outer captures; rejected `CF_CALLABLE_CALL` in `thread_fn`; fixed mixed-width/mixed-sign integer constant folding (widening common type from both operands so `(200 as u8) < (-1 as i32) == false`); fixed fractional `f64 as! i64` constant folding; guarded `BCE_INF` sentinel saturation in `bce_query` and `bce_shift_core`.
  - **Build & workspace security (`buildfile.k`, `project_graph.k`)**: blocked `.build` sidecar `output` path traversal & capped list recursion depth at 64; fixed root-only `kp_skip_file` so nested `src/build/*.k` files are included in lockfiles/`k vendor`; hardened relative-offset sign-extension via `intptr_t` for WASI/Win32.
- **Standard Library Security & Hardware Crypto Throughput (`stdlib/tls.k`, `stdlib/crypto.k`, `stdlib/net.k`, `stdlib/tensor.k`, `stdlib/os.k`)**:
  - **4-way pipelined HW AES-128-CTR + GHASH `H` caching**: added `k_crypto_aes128_ctr_hw` (ARMv8 Crypto CE 4-way `vaeseq_u8`/`vaesmcq_u8` and x86-64 AES-NI 4-way `_mm_aesenc_si128`, with constant-time SW fallback), cached precomputed GHASH subkey `H` in `tls::Session`, and switched `tls::receive`/`receive_async` to append-only zero-copy decryption (`10.97–11.55 ms → 7.19–7.46 ms`, **`1.53×`** faster on 8 MiB seal + 8 MiB open).
  - **Strict TLS 1.3 & X.509v3 hardening**: enforced exact extension-end (`off == ext_end`), rejected duplicate/unsolicited TLS extensions and invalid `legacy_version`/`key_share` lengths; hardened RFC 6125 wildcard matching (rejecting `:`, `/`, NUL, non-hostname chars), X.509 CN/O tag & embedded-NUL checks, explicit v1/`pathLenConstraint`/`KeyUsage` unused-bit checks, and single monotonic handshake/read deadlines (closing Slowloris timeout reset); zeroed temporary HMAC/ChaCha/Poly1305/P-256 key states; rejected `handle <= 0` on empty `net::write_all`.
- **Runtime Concurrency, OS Reactor & Cross-Platform Hardening (`src/runtime/`)**:
  - **Reactor FD-reuse ABA & UAF elimination (`runtime_os.h`)**: added `k_reactor_on_fd_close(fd)` called BEFORE `shutdown`/`close` in POSIX `k_net_close`, detaching & failing pending waiters and removing kqueue/epoll watches so recycled FD numbers can never hang or be cancelled by stale ops; fixed `k_os_reset_cancel` drain-before-clear lost-wakeup race; replaced poll-sleep child waits with kqueue `EVFILT_PROC` / Linux `pidfd_open` (**`9.33×`** faster `spawn_async` ×40).
  - **POSIX, Win32 & WASI boundaries (`runtime_os.h`, `runtime_impl.h`, `runtime_ext.h`)**: enforced `MSG_DONTWAIT` + monotonic deadline loop in POSIX `k_net_recvfrom` and single deadline across `addrinfo` candidates in `k_net_connect_tcp`; rejected invalid caps/nulls in `k_net_raw_recv`/`send` and negative lengths in `k_ffi_bytes`; fixed `k_os_build_envp` OOM truncation, `k_term_emergency_restore` `errno`/signal masking, and atomic CPUID caching; added `k_win_copy_cstr` rejecting oversized/NUL hosts on Windows (no silent localhost fallback), fixed Windows `k_net_set_timeout` negative-unchanged semantics, `k_net_accept` `WSAEWOULDBLOCK` retry, `k_ws_sockaddr_buf` 8-byte alignment union, and `k_main_regions` atomic acquire/release barriers; drained `k_task_region_pool` in `k_trim_memory`.
- **Cordis Concurrency & Security (`extensions/cordis/`)**:
  - Serialized `cordis_tcp` stream `take`/`close`/`finish` under `mu` (decrementing `queued` before firing waker, interrupting blocking worker reads before `thread_join_raw`, eliminating double-free/leak races); replaced `stat_kind`+`make_dir` TOCTOU in `cordis_service` & `source_driver` with atomic `create_temp_dir` / `make_dir_exclusive` + `random_bytes`; checked ABI `struct_size` before dereferencing `api+8/16/req_off`; checked `gen_new`/`gw_peer_status_v1`/`gw_finish_v1` OOM; recognized `darwin` in `cordis_guest`; switched `cordis_gateway_net` exit notify to `cond_broadcast`; prevented `python_transform` from finalizing externally initialized CPython; verified `dlsym` symbols & checked `fstatat` `st_mode` directly in `gateway_supervisor`.
- **Formal Verification (`specs/tla/`, `verification/perf-v080..v082/`)**:
  - Added 3 new TLA+ specs (`IoReactorFdReuse.tla`, `CordisTcpStream.tla`, `ForeignTaskQuiesce.tla`: **0 deadlocks, empty queue, 7/7 new TLA+ mutants killed**), 19 new Z3 `unsat` theorems (`v080`/`v081`/`v082`), and 3 CBMC 6.11 harnesses (`verify_v080.c`, `verify_v081.c`, `verify_v082.c`: **0 failures, 100.0% `--cover cover`, 24/24 new CBMC mutants killed**).

## v0.7.0 (2026-12-14)

First-principles full-stack soundness, concurrency, hardware cryptography, and **100.00% 4-OS coverage** release — lifting paired runtime speedup over maximum-optimization Rust (`rustc 1.98.1`, `opt-level=3`, `lto="fat"`, `codegen-units=1`, `panic="abort"`, `-C target-cpu=native`) to **`1.240×`** overall (`1.227×` `--first rust`, **`1.125×`** matched score, **`1.408×`** `sexp-owned` holdout, **`1.867×`** idiomatic score), achieving **literal `100.00%` merged 4-OS line coverage across all 8 subsystems** (`S1..S6` **`34,816 / 34,816`**, 0 missed lines; `S7` **`100.00%`**; `S8` **`2,412 / 2,412`**; `72/72` spec citations; `0.0112%` exemptions), closing every P0/P1 compiler, runtime, concurrency, and stdlib boundary bug identified by first-principles audit, and proving all critical invariants with **Z3 SMT2** (+12 `unsat` theorems), **CBMC 6.11** (8/8 new planted mutants killed; **26/26 total**), **15 TLA+ specs**, and **ASan/UBSan/TSan** with a verified **3-stage byte-for-byte self-hosting fixed point**.

### Highlights

- **Compiler Soundness, Lifetime/Ownership, BCE & AArch64 Backend (`src/k/compiler/`)**:
  - **Shrink & `errdefer` ownership (`tc_shrink.k`, `tc_ownership.k`)**: fail-closed at nesting depth ≥ 64; scan earlier LIFO `defer` uses before shrink; enforce mutually exclusive `defer`/`errdefer` claims on `own` handles & tasks and reject non-return moves under active `errdefer`.
  - **BCE & optimizer soundness (`bce*.k`, `opt.k`, `cg_values.k`, `tc_task_liveness.k`)**: fixed `NK_LOOPEXPR` `break` lattice meet and active-`defer` kills on `break`; added `bce_max_before_add` (`INT64_MAX - c`) preventing signed 64-bit shift wraparound; guarded `BCE_CCAP` negation, stale slice length generations, narrowing/`as!` cast stripping, and bounded accumulation loop order/purity; prioritized `VF_ISVAR` before `VF_ISPARAM` in TRE and walked `NK_IFEXPR` conditions; bounded cycle-inline expansion (`nodecount * uses <= 160`); fixed rel-ref range off-by-one, optional `TY_REF` (`x?.m()`) non-null assumption, 0-size slot guard, and `variant_idx >= 64` visited-key collision.
  - **Data-stack guard & codegen (`cg_body.k`, `cg_frames.k`)**: emitted `k_stack_check_large` on large `[..cap]` allocations (`>= K_STACK_GAP` 1 MiB) so no allocation can leap over the `PROT_NONE` guard gap; guarded `B_RESIZE` multiplication overflow and `esz == 0` divisions; routed all 7 `memmove` sites through `k_memmove` (Windows VEH/AVX2 safety); enabled `g_cg_usesthreads` on `k_ffi_thread_spawn_raw`.
  - **AArch64 native backend (`mc_arm64.k`, `mc_lower.k`)**: fixed narrow-integer (`u8`/`i8`/`u16`/`i16`) shift masking (including `<<=`/`>>=`), `INT64_MIN` immediate negation guard, branch displacement range checks, >16 MiB offset `X16`/`X17` clobber, Euclidean non-negative `%` & `INT64_MIN / -1` trap, and `NK_ARRAYLIT` `NF_FLAG1` call/reg-safety scans.
- **Runtime Performance, Concurrency & Cross-OS Hardening (`src/runtime/`)**:
  - **Hardware CLMUL GHASH (`runtime.h`, `runtime_ext.h`, `runtime_os.h`)**: added ARMv8 PMULL & x86-64 PCLMULQDQ Gueron-Kounavis GHASH acceleration with runtime SIMD CPUID detection & constant-time software fallback.
  - **Concurrency & UAF elimination (`runtime_os.h`, `runtime_tasks.h`)**: added `waking` + `wake_cv` quiesce-before-free protocol to `k_os_chan` / `k_cb_bridge` (eliminating waker callback UAF); guarded `k_task_scope_spawn` against `K_TASK_STEP_BUSY` re-entry livelock; exposed `K_API k_stack_check_large`, enabled Windows+TinyCC page pre-touch, removed multi-eval `K_MEMCPY`/`K_MEMZERO` arms and latent 1-byte OOB dead `uleb`/`zig` code, and hardened `k_secure_zero` with `volatile`.
  - **POSIX & Windows runtime boundaries (`runtime_os.h`)**: locked Windows `g_win_procs` with generation-tagged handles (ABA-free) and refcounted teardown, env override deduplication, `FILE_FLAG_DELETE_ON_CLOSE` temp-file `stdin_data` (no pipe deadlock), exact 64-bit integer `k_os_clock_ns` (no >104-day `double` loss), and `AF_UNSPEC` async TCP connect; hardened POSIX `k_os_proc_spawn_ex` (`k_os_lift_fd` above stdio 0/1/2 + parent `setpgid`), signal handler `errno` preservation, reactor FD cap guard, `POLLNVAL` error return, dual-stack UDP `sendto` family matching, unbuffered `/dev/urandom`, and universal `O_CLOEXEC`.
- **Standard Library Security & DoS Hardening (`stdlib/`)**:
  - **Cryptography & TLS 1.3 (`crypto.k`, `tls.k`)**: fixed `Fe25519` squaring single-bit carry chaining; FIPS 186-5 Appendix A.2.2 constant-time P-256 keygen; validated `hkdf_expand_label` & `chacha20_xor` input lengths; enforced RFC 8446 §5.5 AES-128-GCM $2^{24}$ record limit; advertised only implemented `0x0403` signature scheme; implemented X.509v3 `KeyUsage` (`2.5.29.15`) & `ExtendedKeyUsage` (`2.5.29.37`) parsing & CA/leaf enforcement + RFC 5280 §4.2 fail-closed critical extensions; added IPv6 `iPAddress` SAN matching and RFC 6066 §3 no-IP-in-SNI.
  - **Time, floats, JSON, regex & dictionary (`time.k`, `std.k`, `json.k`, `regex.k`, `dictionary.k`)**: overflow-free `unix_to_utc` Euclidean `sec % 86400` at `INT64_MIN`, 64-bit year-range bounds, and RFC 3339 UTC `23:59:60` leap second; Clinger/Gay 768-digit sticky truncation in `float_text::round_exact` (eliminating $O(N^2)$ float-parse DoS) + $10^8$ exponent cap; guarded `json::decode_string` trailing `\` OOB and `dictionary::reserve` overflow; iterative `regex::parse_alt` + `MAX_DEPTH = 128` + `MAX_BACKTRACK_WORDS` (8 MB) cap.
- **Formal Verification & Literal 100.00% 4-OS Coverage (`verification/perf-v070/`, `verification/perf-v071/`, `test/`)**:
  - Added 12 Z3 SMT2 proofs (`v070_proofs.smt2` 6/6 + `v071_proofs.smt2` 6/6 `unsat`) and 2 CBMC suites (`verify_v070.c` 94/94 + `verify_v071.c` 31/31, 8/8 new planted mutants killed; **26/26 total**).
  - Achieved **`100.00%` merged 4-OS coverage across all 8 subsystems** (`S1: 339/339`, `S2: 790/790`, `S3: 11,598/11,598`, `S4: 3,506/3,506`, `S5: 7,226/7,226`, `S6: 11,357/11,357`, `S7: 5/5 JS`, `S8: 2,412/2,412`, `72/72` spec citations, `0.0112%` exemptions) with **CI 11/11 GREEN** and **Pages GREEN**.

## v0.6.0 (2026-12-14)

First-principles compiler optimization, TLS fail-closed hardening, formal verification, and 4-OS coverage release — beating maximum-optimization Rust (`rustc 1.98.1`, `opt-level=3`, `lto="fat"`, `codegen-units=1`, `panic="abort"`, `-C target-cpu=native`) on **20/20** paired sizes under `--first k` and **19/20** faster (`0/20` statistically slower) under `--first rust` (**`1.225×`** / **`1.224×`** overall, **`1.111×`** matched score, **`1.851×`** idiomatic score, **`55 KB`** binaries, **`2.5×`** faster cold builds, lower peak RSS on **20/20**), raising merged 4-OS LLVM line coverage from `99.07%` to **`99.35%`** (`S3:runtime` **`99.31%`**, `S5:stdlib_k` **`99.64%`**, `S8:scripts` **`99.96%`**, `72/72` = `100%` spec citations, `0.011%` exemptions), and verifying all **13 TLA+ specs**, **84 Z3 SMT2 proofs**, and **CBMC harnesses** (`18/18` planted mutants killed across CBMC `9/9`, TLA+ `5/5`, Z3 `3/3`, and exhaustive scope `1/1`) with a **3-stage byte-for-byte self-hosting fixed point** and **zero C++** across the repository.

### Highlights

- **First-Principles Compiler Optimizations (`src/k/compiler/{cg_body,opt,cg_frames}.k`)**:
  - **Non-null `TY_REF` sentinel for `return ... from`** (`cg_ret_is_nonnull_ptr` + `cg_emit_rf_check`): emits `if (K_UNLIKELY(!ret))` instead of loading thread-local `k_rf` on non-optional, non-relative, non-resizable `TY_REF` returns, freeing callee-saved registers and eliminating memory loads on hot recursive calls.
  - **Bounded acyclic single-caller cycle `SPF_CINLINE` promotion** (`opt_note_call` + `opt_promote_cycle_inline`): safely promotes small (`<= 80` AST nodes) non-self-recursive cycle members with a single small caller (`<= 160` nodes, max 1 promoted callee per caller) to `K_INLINE`, guaranteeing a depth-1 `always_inline` DAG with zero cycles and zero deep-recursion stack bloat.
  - **Dead `len` local-cache suppression** (`cg_frames.k`): eliminates redundant `len` local load/store pairs around single-element construction regions (`g_cg_loopcons[id].len > 0 && !CG_BLOCKREGION`).
  - **Verified paired benchmarks vs Extreme Rust** (`bench/paired/run.py --extreme-rust`, Apple M6, `rustc 1.98.1`): **20/20 faster** (`--first k`), **19/20 faster & 0/20 statistically slower** (`--first rust`, `file-copy 8 MiB` `0.991×` `[0.916, 1.074]`), **`1.225×`** overall `[1.215, 1.236]` (`--first rust`: **`1.224×`** `[1.214, 1.233]`), `calc` **`1.034×–1.040×`**, `lru-open` **`1.018×–1.034×`**, `respond-dto` **`2.105×`**, `word-count` **`1.701×`**, `sexp-owned` **`1.347×–1.387×`**; median binary **`55.0 KB`** vs **`398.7 KB`** (**7.2×–7.6× smaller**); median cold `-O3 --lto` build **`503 ms`** vs **`1,251 ms`** (**2.4×–2.6× faster**); lower peak RSS on **20/20** workloads (up to **2.61× less RAM**).
- **Security & Dead-Code Hardening (`stdlib/tls.k`, `stdlib/json.k`, `src/runtime/runtime_os.h`, `scripts/install.sh`)**:
  - **Fail-closed TLS 1.3 cipher validation** (`stdlib/tls.k:aead_seal`, `aead_open`): explicitly validates `CIPHER_CHACHA20_POLY1305_SHA256` instead of silently falling through on unknown cipher IDs, returning `false` on any unrecognized cipher suite.
  - Deleted mathematically unreachable `if vm_exact` trailing-zero loop in `stdlib/json.k` (proven unreachable for all $2^{64}$ IEEE-754 `f64` values in Z3), dead second-`fstat` probe in `src/runtime/runtime_os.h:k_os_read_fd`, and unused `warn()` in `scripts/install.sh`.
- **Formal Verification (`verification/perf-v060/`, `specs/tla/`)**:
  - Added `verification/perf-v060/v060_proofs.smt2` (4 Z3 `unsat` proofs: non-null `TY_REF` sentinel equivalence, acyclic depth-1 `SPF_CINLINE`, dead `vm_exact` loop, fail-closed TLS cipher dispatch) and `verification/perf-v060/verify_v060.c` (CBMC 6.11: 0/56 failed, 2/2 planted mutants killed: `MUTANT_READ_OVERFLOW`, `MUTANT_CYCLE`).
  - Re-verified all **13 TLA+ specs** via TLC (**158,985** states generated, **92,180** distinct states, **0 errors, 0 deadlocks**), all **84 Z3 `.smt2` files** (0 errors), and `verify_scope_exhaustive.c` (1,554 schedules, 0 leaks/UAF).
- **4-OS Coverage & Regression Hardening (`test/`, `bench/coverage_audit.py`)**:
  - Added adversarial TLS 1.3 protocol-attack & unit error tests (`test/stdlib/stdlib_tls_security.k`), MPMC/channel multi-threaded contention tests (`test/threads/stdlib_channel_mpmc_contention.k`), half-TTY resilience in `test/stdlib/stdlib_term.k`, expanded C runtime & UI/physics/gfx unit tests (`test/runtime_unit_test.c`, `test/packages_ui_phys_test.c`, `test/packages_gfx_audio_test.c`), and `shasum` fallback tests (`test/scripts_test.py`).
  - Raised 4-OS merged LLVM coverage to **`99.35%`** (`33,970 / 34,191` lines; `S1: 99.12%`, `S2: 99.49%`, `S3: 99.31%`, `S4: 99.12%`, `S5: 99.64%` with 23/27 stdlib files at `100%`, `S6: 99.29%`), **`100.00%`** `S7` VS Code JS, **`99.96%`** `S8` scripts (7/8 at `100%`), **`72/72` (`100%`)** spec citations (`0` broken), with only **`0.011%`** exemptions (`4 / 35,356`).

## v0.5.1 (2026-12-13)

First-principles security, cryptography, compiler soundness, and async runtime architecture release — hardening pure-K ECDSA P-256 to constant time (`3.36× → 1.003×` Minerva timing ratio, `~2.9×` faster signing) with hardware ARMv8 Crypto CE & x86-64 AES-NI acceleration, completing production X.509v3 + RFC 8446 TLS 1.3 security verification (SAN/IPv4/RFC 6125, ≤8-level chain validation, mTLS bypass fix, bidirectional `KeyUpdate`), fixing two compiler `-O2`/UAF soundness bugs, hardening POSIX/Win32 runtimes, and replacing thread-per-operation async I/O with a **single-thread shared OS event-loop reactor (`kqueue`/`epoll`)** and **lock-free $O(1)$ directed Waker** — verified by **TLA+ (TLC 1.7.4)**, **CBMC**, **Z3**, **ThreadSanitizer**, and **Linux ASan+UBSan+LSan** with a **3-stage byte-for-byte self-hosting fixed point**.

### Highlights

- **Constant-Time Cryptography & Hardware AES Acceleration (`stdlib/crypto.k`, `src/runtime/runtime_ext.h`, `src/runtime/runtime_os.h`)**:
  - Replaced P-256 point arithmetic with **Renes-Costello-Batina (2015) complete projective formulas** (zero early-return branches on point at infinity), **4-bit constant-time fixed-window `p256_scalar_base`**, constant-time 256-bit comparisons/reduction (`u64_eq_ct`, `u256_lt_ct`, `u256_eq_ct`), and canonical low-S normalization (`s <= n/2`), eliminating the Minerva scalar-bitlength timing leak (**`3.36× → 1.003×` flat timing** across 0–192 leading zero bits) while accelerating `p256_sign_der` by **~2.9×** (`~260 µs → ~90 µs`).
  - Added hardware-accelerated `k_crypto_aes128_block_hw` (ARMv8 Crypto CE `vaeseq_u8`/`vaesmcq_u8` and x86-64 AES-NI `_mm_aesenc_si128` with runtime CPUID detection) and replaced the 256-byte table-driven S-box software fallback with a branchless algebraic $GF(2^8)$ `aes_sbox_ct` (immune to cache-timing attacks).
  - Added 32-bit counter overflow guards in ChaCha20 & AES-128-GCM and expanded `secure_zero` (with MSVC `_ReadWriteBarrier()`).
- **Hardened X.509v3 & RFC 8446 TLS 1.3 (`stdlib/tls.k`)**:
  - Implemented full zero-allocation X.509v3 DER verification (`x509_parse_full`, `x509_verify_signed_by_ca_at`, `x509_verify_tls_cert_list`, `x509_create_cert_p256_san`): `UTCTime`/`GeneralizedTime` validity window checks, trailing-byte rejection, outer/inner `ecdsa-with-SHA256` & `secp256r1` OID verification, `BasicConstraints` (`cA:TRUE`, `pathLenConstraint`), `SubjectAltName` (`dNSName` & `iPAddress`), RFC 6125 §6.4.3 hostname/wildcard matching (with CN suppression when SAN is present), and ≤8-level certificate chain validation.
  - Hardened TLS 1.3 handshake and record layers: fail-closed on empty `ca_cert_der` or empty `host`, fixed empty-certificate mTLS server bypass, capped ClientHello at 64 KiB / 16 records, implemented RFC 8446 §4.6.3 bidirectional post-handshake `KeyUpdate` (`key_update` / `key_update_async`), rejected post-handshake ChangeCipherSpec and HelloRetryRequest magic random, enforced `prefer_cipher`, chunked client mTLS flights at 16 KiB, emitted Fatal Alerts on errors, and zeroed handshake secrets/plaintexts (`test/stdlib/stdlib_tls_security.k` — 14 adversarial checks).
- **Compiler Soundness Fixes (`src/k/compiler/{opt,tc_state,tc_check,tc_shrink,tc_flow}.k`)**:
  - Fixed `-O2` optimizer dropping arguments inside `task_scope(worker(a, n))` (`test/codegen/task_scope_const_arg.k`).
  - Closed use-after-free lifetime holes when `task_scope.spawn(...)` or type-erased `task<...>` `.join()`/`await` mutates global resizable/limited arrays (`test/errors_tc/task_scope_spawn_global_shrink.k`, `test/errors_tc/task_erased_global_shrink.k`).
- **Shared OS Event-Loop Reactor & $O(1)$ Directed Waker (`src/runtime/runtime_os.h`, `src/runtime/runtime_tasks.h`, `stdlib/net.k`)**:
  - Replaced thread-per-operation async timers, accepts, polls, and cancel waits on macOS/BSD and Linux with a single-thread shared OS event-loop reactor (`kqueue` + `EVFILT_USER` on macOS/BSD, `epoll` + `eventfd` on Linux, binary min-heap timers, unified per-fd waiter lists supporting concurrent multi-waiters on shared listeners/sockets, and `in_cb` drain safety).
  - Added lock-free MPSC `wake_stack`, $O(1)$ FIFO `ready_head`/`ready_tail` queue, doubly-linked $O(1)$ task unlink, and per-task directed Waker (`k_task_directed_signal`), plus non-blocking fast paths in `stdlib/net.k` — completing 1,000 concurrent timers in `~29 ms` and 64 concurrent shared-listener TCP echo connections on **1 reactor thread**, and cutting loopback ping-pong RTT from `109 µs` to `71 µs` (`test/stdlib/stdlib_reactor_stress.k`).
- **POSIX & Win32 Runtime Safety (`src/runtime/runtime_os.h`)**:
  - Switched POSIX sockets/accepts/pipes to atomic `SOCK_CLOEXEC` / `SYS_accept4` / `SYS_pipe2` (zero `_GNU_SOURCE` requirement), monotonic condition-variable waits (`CLOCK_MONOTONIC` / macOS relative wait), and mutex-serialized atomic fallbacks for compilers without lock-free builtins.
  - Upgraded Win32 networking from fixed 1,024-entry `g_win_net` to a lock-safe growable table (up to 65,536 handles), added IPv6 (`AF_UNSPEC`/`getaddrinfo`/`inet_ntop`), wired `timeout_ms` in Win32 `connect_tcp`, and enabled `TCP_NODELAY` on Win32 accepted sockets.
- **Terminal TTY & Local Civil Time Primitives (`stdlib/term.k`, `stdlib/time.k`, `src/runtime/runtime_os.h`, `src/runtime/runtime_ext.h`)**:
  - Added official `stdlib/term.k` (`namespace term;`) encapsulating the minimal cross-platform OS TTY syscalls with zero VT/CSI/Win32 decoding in C: `uses_vt_input`, `is_tty_io`, `size`, `pixels`, nested reference-counted `enable_raw` / `disable_raw` / `raw_generation` / `raw_size`, `set_alt_screen`, UTF-8 scalar-boundary chunked `write` / `write_cursor`, `cursor_position`, POSIX `SIGWINCH` self-pipe `read_raw`, and Win32 `WaitForSingleObject` + `ReadConsoleInputW` `read_win_record` (`WinInputRecord` & scalar overload), plus `atexit` and async-signal-safe `SIGTERM`/`SIGHUP`/`SIGQUIT` restoration (never touching `SIGSEGV`/`SIGBUS` stack guards), auto-exported to TinyCC JIT (`k run`), AOT (`k build`), and `--standalone`.
  - Extended `stdlib/time.k` with `utc_datetime() -> UtcDateTime`, `local_datetime() -> UtcDateTime, bool` (POSIX `localtime_r`, Windows `localtime_s`, WASI `false`), and `local_date() -> i32, i32, i32, bool`.
  - Verified with real POSIX PTY E2E tests (`test/term_pty_test.py` across JIT, AOT, and `--standalone`), Windows `AllocConsole`/`WriteConsoleInputW` unit tests, WASI `wasmtime` tests, and downstream zero-C `ktui` verification (all 15 `extern fn` calls mapped 1:1 with `native.c` removed).
- **Formal Verification & End-to-End Validation (`specs/tla/IoReactor.tla`, `verification/hardening-v051/`)**:
  - Formally verified the shared-FD multi-waiter reactor with **TLC 1.7.4** (`IoReactor.cfg`: 104 distinct states; `IoReactorLarger.cfg`: 1,136 distinct states; all 6 actions covered, deadlock check ON, 5/5 planted mutants `ABLE TO FAIL`).
  - Formally verified `aes_sbox_ct` vs FIPS 197, constant-time 256-bit comparisons & low-S normalization, and RFC 6125 wildcard matching with **CBMC** (4/4 planted mutants caught), re-verified all `v0.5.0` Z3 & CBMC proofs, verified **0 data races** under **ThreadSanitizer** and **0 leaks / 0 UB** under **ASan + UBSan + LSan**, and passed the **4-OS ≥ 99% Coverage Gate** (**99.07%** merged LLVM `S1..S6`, **100.00%** `S7` VS Code JS, **99.88%** `S8` scripts, **0.011%** exemptions).

## v0.5.0 (2026-12-13)

Production systems & network standard library release — shipping zero-dependency pure-K UDP, `TCP_NODELAY`, UTC/RFC 3339/ASN.1 calendar time, hardware 64×64→128-bit & constant-time cryptographic intrinsics, pure-K `crypto` & RFC 8446 `tls` (TLS 1.3 + mTLS), dynamic `task_scope.spawn` with concurrency caps, declarative `k task` project workflows & `k.kcl` LSP resolution, and formal Z3 + CBMC proofs — while maintaining a **100% pure-K self-hosted zero-C++ core** with a verified 3-stage byte-for-byte fixed point (`bootstrap/k_selfhost.{c,h}` == Stage-1 == Stage-2).

### Highlights

- **Networking (`stdlib/net.k`, `src/runtime/runtime_os.h`)**:
  - Added synchronous and cancellable async UDP (`SOCK_DGRAM`): `net::bind_udp`, `net::recvfrom`, `net::sendto`, `net::recvfrom_async`, and `net::sendto_async` (verified end-to-end with standard RFC 1035 UDP DNS `dig @127.0.0.1`).
  - Added managed socket options and helpers: `net::set_nodelay` (enabled by default on `accept`/`accept_async`/`connect_tcp`/`connect_tcp_async`, eliminating Linux 40 ms Delayed ACK stalls on consecutive small writes: `38,744 µs → 115 µs`, **334.4×** faster), `net::set_reuseport`, `net::local_addr`, `net::peer_addr`, and `net::write_all_async`.
- **UTC Calendar Time (`stdlib/time.k`)**:
  - Added pure-K civil calendar & timestamp formatting with zero timezone-database dependency and full 64-bit year support (0000–9999, incl. leap years, 2000, 2038+, 2100): `time::UtcDateTime`, `time::now_unix`, `time::is_leap_year`, `time::days_in_month`, `time::unix_to_utc`, `time::utc_to_unix`, `time::format_rfc3339`, `time::parse_rfc3339`, `time::format_asn1_utc`, and `time::format_asn1_gen`.
- **128-Bit Wide Arithmetic & Constant-Time Primitives (`stdlib/std.k`, `src/runtime/runtime_ext.h`)**:
  - Added `mul_wide_u64`, `add_carry_u64`, and `sub_borrow_u64` compiling directly to hardware 128-bit instructions (`mul`/`umulh` on ARM64, `mul`/`adc`/`sbb` on x86-64, portable fallback on TinyCC JIT).
  - Added `ct_eq`, `ct_select_u64`, and non-elidable `secure_zero` for side-channel-resistant cryptographic implementations.
  - Microbenchmarks confirm pure-K **X25519** speedups of **15.69×** (macOS ARM64), **12.56×** (Linux ARM64), and **7.14×** (Linux x86-64), and **ECDSA P-256** speedups of **3.86×** (macOS ARM64), **6.12×** (Linux ARM64), and **3.28×** (Linux x86-64).
- **OS Filesystem, Signals & Namespace Compatibility (`stdlib/os.k`, `src/runtime/runtime_os.h`)**:
  - Added `make_dir_all`, iterative symlink-safe `remove_dir_all`, `create_temp_dir`, `copy_file`, and `sync_file` (`fsync` / `F_FULLFSYNC` / `FlushFileBuffers`).
  - Distinguished `SIGHUP` hot-reload (`reload_requested`, `clear_reload`, `last_signal`) from `SIGTERM`/`SIGINT` cancellation, and added zero-poll `wait_cancel_async()` composable with `tasks::select2(net::accept_async(...), os::wait_cancel_async())`.
  - Exposed conflict-free `os::` namespace aliases alongside backward-compatible root exports.
- **SIMD Codecs (`stdlib/base64.k`, `stdlib/hex.k`)**:
  - Added `simd fn` RFC 4648 §5 URL-safe Base64 (`base64::encode_url`, `base64::decode_url`) and `stdlib/hex.k` (`hex::encode`, `hex::decode`).
- **Zero-Dependency Pure-K Cryptography & TLS 1.3 (`stdlib/crypto.k`, `stdlib/tls.k`)**:
  - Shipped official pure-K `crypto` (SHA-256, HMAC-SHA256, HKDF-SHA256, ChaCha20-Poly1305, AES-128-GCM, 4×64-bit X25519, 4×64-bit CIOS Montgomery ECDSA P-256) and `tls` (RFC 8446 TLS 1.3 dual cipher suites `0x1301` + `0x1303`, X.509v3 P-256 create/parse/verify, and optional mTLS) with zero OpenSSL or C crypto dependencies.
- **Structured Concurrency & Compiler (`src/k/compiler/`, `src/runtime/runtime_tasks.h`)**:
  - Added dynamic `task_scope.spawn(task[, max_concurrent])`, `scope.active()`, and `scope.join_all()` with bounded concurrency enforcement and deterministic cancellation/cleanup on scope exit.
  - Enabled read-only `const T&` borrows of pure-value fixed-layout structs across `await` without redundant value copying.
  - Fixed a `K_NEED_TASK_LOANS` resize-loan guard edge case and eliminated a 512 KB thread-local `KBuf` exit leak in `src/k_host.c` caught by Linux LeakSanitizer.
- **KCL Project Workflows & Editor Tooling (`src/k/project_tasks.k`, `src/k/compiler/lsp_workspace.k`)**:
  - Added declarative `k task` project task runner in `k.kcl` (dependencies, parameters, working directories, environment variables, `--list`, `--dry-run`).
  - Resolved `k.kcl` project dependencies automatically in `k lsp`.
- **Formal Verification & Cross-Platform Validation (`verification/stdlib-runtime-v050/`)**:
  - Verified 64×64→128 wide multiplication (`mul_wide.smt2`) and Howard Hinnant UTC calendar bijection (`utc_bijection.smt2`) in Z3 (`unsat` proofs + planted mutants killed), alongside CBMC bounded model checking for carry/borrow arithmetic, constant-time primitives, and `runtime_tasks.h` dynamic `task_scope` memory safety.
  - Verified across macOS ARM64 (full 6,592-test baseline + 7/7 CTest + 21/21 Cordis + VS Code + tree-sitter), Linux ARM64/x86-64 (GCC + Clang ASan/UBSan/LSan), and Windows x64 (MSVC).

## v0.4.1 (2026-12-09)

Compiler soundness, cross-platform release/reproducibility, and deep performance patch release — fixing macOS `x64` TinyCC JIT relocations and Linux `x64`/`arm64` cloud build reproducibility, closing three self-hosted compiler type/lifetime/codegen bugs, and shipping first-principles compiler, native ARM64, formatter, and Cordis performance optimizations with a verified 3-stage byte-for-byte fixed point (`bootstrap/k_selfhost.{c,h}` == Stage-1 == Stage-2).

### Highlights

- **Release & Reproducibility Fixes**:
  - **macOS `x64` TinyCC JIT (`src/runtime/runtime.h`, `src/runtime_inline.h`)**: Guarded `K_API __attribute__((visibility("hidden"))) extern` with `!defined(__TINYC__)` so TinyCC emits PLT/GOT entries instead of out-of-range 32-bit `R_X86_64_PC32` relocations against `k_rt_*` host symbols on `macos-x64`.
  - **Reproducible Linux Cloud / Local Package Builds (`src/k/compiler/cg_state.k`)**: Relativized absolute local-package paths (`import ... from "..."`) in `cg_file_ref` when the root file path is relative, eliminating checkout-path leaks in `k_file*` `.rodata` strings across `k-cordis`, `k-inference-supervisor`, and Cordis shared libraries.
- **Compiler Soundness & Codegen Fixes**:
  - **Interprocedural Class-Store Exactness (`src/k/compiler/tc_safety.k`)**: Preserved exactness in `tc_apply_callee_stores` when replaying exact class-root copies instead of weakening them through `is_classread=true` (`test/lifetimes/class_copy_exact_root_shrink.k`).
  - **Root-Component Projection UAF Soundness (`src/k/compiler/tc_types.k`, `src/k/compiler/tc_check.k`, `src/k/compiler/tc_safety.k`)**: Populated `comp_base` in `tc_alloc_root_components_for`, preserved `RAF_EXACT` and set `RAF_PROJECTED` across all root-component alternatives, and tracked projected roots through `tc_map_class_root_to_args` (`test/lifetimes/root_component_projected_shrink.k`, `test/errors_tc/root_component_projected_shrink_uaf.k`).
  - **Builtin Reference Argument Decay (`src/k/compiler/tc_check.k`, `src/k/compiler/cg_body.k`)**: Recorded decayed node types via `tc_set_node_ty` across builtin calls (`B_ALLOC_SLICE`, `B_REALLOC_SLICE`, `B_FREE_SLICE`, `B_RANGE_INDEX`, `B_POP_N`, `B_CHECK_LENGTH`, `B_RESIZE`, `B_FREE`, `B_MOVE_FROM`, `B_EXIT`, `B_THREAD_WAIT`, `B_QPUT`), validated `B_FREE` integer arguments, and emitted derefs for `B_RESIZE` ref fill values (`test/codegen/builtin_ref_args.k`).
- **Compiler, Native ARM64, Formatter & Cordis Performance**:
  - BCE Hub-0 graph decomposition, ping-pong SPFA, and structural type equivalence classes (`1.38×` BCE speedup).
  - O(1) hash tables and memoized grow/shrink / defer BFS checks in frontend/TC/safety (`1.24×–1.42×` `check --no-bce` speedup, `-12.5 MB` RSS) and LUT/chunk-copy C codegen (`1.38×` CG speedup).
  - Native AArch64 Mach-O backend callee-saved register allocation (`x19..x28`), zero-spill scalar paths, strength reduction, fused compare-and-branch, and BCE bounds-check elision (`2.81×–3.05×` native runtime speedup).
  - Formatter O(1) lexer-boundary glue fast-reject (`1.09×`) and Cordis batched JSON quoting / zero-copy SHA-256 (`1.14×`, `424 MB/s`).
- **Tooling Compatibility**:
  - Replaced Python 3.10+ `Path.write_text(..., newline=...)` calls in `test/{tools_coverage,cli_commands_test,scripts_test}.py` so the full test suite runs cleanly on macOS system Python 3.9.

## v0.4.0 (2026-12-04)

Major milestone: **zero C++ across the entire repository** (including a **100% pure-K Cordis extension** with zero custom C/C++), **pure-K Systems FFI**, a **54.5% smaller pure-C11 host shim**, and the **Phase 1 pure-K native AArch64 Mach-O machine-code backend** (`k build --backend=native`) compiling directly to Apple Silicon executables with zero C emission, zero `clang`, zero `ld`, and zero `codesign`.

### Highlights

- **Zero C++ Across the Entire Repository (100% Pure-K Cordis Extension)**:
  - Rewrote the entire `extensions/cordis/` subsystem—graph/lock resolver (`k-cordis`), application host (`libk_cordis_application`), bounded TCP & stream providers (`libk_cordis_tcp_read`), ONNX Runtime CPU inference provider (`libk_cordis_onnx`), Linux cgroup v2 gateway supervisor (`k-inference-supervisor`), CPython & QuickJS/TypeScript guest adapters (`k-cordis-source`, `k-cordis-ts`), compiler/LSP extension (`libk_cordis_ext`), and every Cordis test fixture—in **100% pure K** (0 `.c` and 0 `.cpp` files in `extensions/cordis/`, retaining only the 9 public C-ABI `.h` contract headers; upstream third-party QuickJS builds as pure C11).
  - Removed all remaining C++ files from the repository outside `third_party/` and `bench/` (strictly `project(klang LANGUAGES C)` and `project(k_cordis C)`).
  - Made `K_COMPILER_EXT_LIB` relative to the `k` executable (`src/k/lsp_io.k`, `extensions/cordis/CMakeLists.txt`, `scripts/package_release.py`) and passed isolated relative paths in Cordis CMake targets so integrated and cloud builds work cleanly after moving the build tree and stay byte-for-byte reproducible.
- **Pure-K Systems FFI**:
  - Added `extern ptr fn` (indirect C ABI calls through a `u64` function pointer), `export raw ["sym"] fn` (zero-wrapper raw C-ABI entry points callable from external hosts and C threads with automatic TLS runtime setup), and `c_fn_ptr(export_fn) -> u64` (documented in `docs/reference.md`, `docs/zh/reference.md`, `docs/k_spec.md`, `docs/zh/k_spec.md`).
  - Added `stdlib/ffi.k` and low-level raw OS primitives in `stdlib/net.k` (`dlopen`/`dlsym`, raw memory load/store, mutex/condvar/threads, raw sockets/poll).
  - Fixed `export raw` codegen (`src/k/compiler/cg_emit.k`, `src/runtime/runtime.h`, `src/runtime_inline.h`) to emit `#define K_NEED_THREADS 1` outside TinyCC/WASI so raw callbacks invoked from foreign C threads always initialize thread-local data stacks safely.
- **Slimmed Pure-K Compiler Host (`k_host.c` 2,292 → 1,044 lines, -54.5%)**:
  - Migrated progress bar (`src/k/progress.k`), LSP stdin transport/framing/cancellation and dynamic extension loader (`src/k/lsp_io.k`), DAP 3-thread transport/framing/JSON matcher (`src/k/dap_io.k`), shader cache, JIT dylib loader, macOS SDK lookup, fault injection, and writable-tree helpers from C into pure K.
  - Replaced all ad-hoc `extern fn` declarations in `src/k/*.k` with the unified 33-slot `src/k/host_hooks.k` dispatch table and removed `src/k/selfhost_test_stubs.c` and `src/k/selfhost_test.build` (zero C stubs in `selfhost_test.k`).
- **Pure-K Native AArch64 Mach-O Backend — Phase 1 (`k build --backend=native`)**:
  - Implemented `src/k/compiler/mc_arm64.k` (AArch64 instruction encoder + labels/fixups/relocations), `src/k/compiler/mc_macho.k` (64-bit ARM64 Mach-O emitter with `__stubs`/`__got`, `LC_DYLD_CHAINED_FIXUPS`, and pure-K SHA-256 `LC_CODE_SIGNATURE` ad-hoc signing via `sh_sha256_raw` in `src/k/sha256.k`), and `src/k/compiler/mc_lower.k` (direct AST-to-AArch64 lowering with in-binary runtime helpers).
  - On Apple Silicon macOS (`darwin`/`arm64`), `k build --backend=native` produces standalone signed native executables with **zero C emission, zero `clang`, zero `ld`, and zero `codesign`** (verified with `PATH=""`, **33.8 ms** warm build vs **70.0 ms** cached C+clang, **2.1× faster**). The default backend remains `--backend=c` for full language/target coverage (C, WASI, Windows, Linux, x86-64).
- **Editor Tooling & Grammar**:
  - Updated `tree-sitter/grammar.js` (and regenerated `parser.c`, `parser.h`, `queries/helix/highlights.scm`) to parse `extern ptr fn` and `export raw ["sym"] fn` across all 45/45 corpus tests and all repository `.k` files.
  - Added `c_fn_ptr` highlighting to `vscode/syntaxes/klang.tmLanguage.json` (47/47 VS Code tests passing).

## v0.3.0 (2026-12-04)

Major architectural milestone: **100% K-in-K self-hosted compiler with zero C++ in the language core**, verified by a **3-stage byte-for-byte fixed point**, alongside first-principles compiler performance optimizations delivering **2.5× faster self-compilation** and **26% lower peak memory**.

### Highlights

- **100% K-in-K Self-Hosted Compiler (Zero C++ Core)**:
  - Migrated the entire compiler pipeline (`src/k/compiler/`: lexer, parser, AST, resolver, async lowering, typechecker, ownership/liveness checker, optimizer, BCE, C code generator), CLI driver (`src/k/cli_*.k`, `src/k/build_driver.k`, `src/k/packages.k`, `src/k/toolchain.k`), LSP server (`src/k/compiler/lsp_*.k`), and DAP host/session (`src/k/dap_*.k`) into K.
  - Removed all legacy C++ compiler implementation headers and drivers (`src/main.cpp`, `src/lexer.h`, `src/parser.h`, `src/typecheck*.h`, `src/codegen*.h`, `src/lsp*.h`, `src/dap.h`, `src/build*.h`, `test/core_unit_test.cpp`, `test/lsp_server.cpp`).
  - Default core builds (`K_ENABLE_CORDIS=OFF`) now compile strictly as **pure C11** (`project(klang LANGUAGES C)`): a committed Stage-0 C11 bootstrap seed (`bootstrap/k_selfhost.{c,h}`) builds `k_stage0`, which compiles `src/k/*.k` into Stage-1 `k_selfhost` linked with a thin pure-C11 host shim (`src/k_main.c`, `src/k_host.c`, `src/version.c`) and zero C++ runtime dependencies.
  - Verified **3-stage byte-for-byte fixed point**: `bootstrap/k_selfhost.{c,h}` == Stage-1 == Stage-2.
- **First-Principles Compiler Performance Optimization (Waves P1–P6)**:
  - **2.5× faster full self-compilation** of `src/k/selfhost.k`: `4.66 s → 1.83 s` wall (`1.76 s` user) on Apple Silicon macOS.
  - **2.0× faster `k check`**: `3.02 s → 1.52 s` wall.
  - **-26.1% Peak RSS**: `850.4 MB → 628.4 MB`.
  - Replaced linear scans with O(1) hash-indexed lookups across symbol resolution, type specialization, field/enum queries, and codegen; added direct streaming C emission, compact BCE/frame representations, reduced AST/type cloning, and monotonic generational tracking (`eff_gen`) in recursive shrink/grow analysis.
- **Runtime & SIMD**:
  - Added 2-lane `f32x2` (`k_vf32_2`) whole-vector elementwise SIMD support (`src/runtime/runtime.h`, synchronized into `src/runtime_inline.h`, with exact/wrapping regression tests `test/runtime/f32_field_sum_{exact,wrap}.k`).
  - Added `K_RUNTIME_PRESERVE_STDIO` in `src/runtime/runtime_impl.h` for embedded self-hosted host integration.
- **Optional Cordis Extension & CLI Framework**:
  - Added the statically composed Cordis CLI framework (`extensions/cordis/pkg/cordis_cli.k`, `extensions/cordis/pkg/cli/`, `extensions/cordis/examples/cli_demo.k`, `docs/cordis_cli.md`, `docs/zh/cordis_cli.md`).
  - Bridged the optional integrated Cordis compiler/LSP extension (`-DK_ENABLE_CORDIS=ON`) cleanly through the pure-C11 host extension callback (`k_host_set_lsp_ext_callback`), keeping default core builds 100% free of C++ and Cordis symbols while passing all 20/20 integrated Cordis and core CTest suites.
- **Editor Tooling & Grammar**:
  - Fixed `tree-sitter` external block-comment scanner interaction inside string literals (`tree-sitter/grammar.js`, `tree-sitter/src/scanner.c`), passing 44/44 corpus and all repository `.k` files.
  - Updated VS Code grammar tests (`vscode/test/grammar.test.js`) to inspect self-hosted `src/k/compiler/{token,builtins}.k` (47/47 passing) and updated GitHub Linguist heuristics (`contrib/github/linguist/`).

## v0.2.2 (2026-12-01)

Cross-platform stability, runtime, Windows toolchain, and 4-OS CI/coverage hardening patch release — turning **CI (11/11)**, **Pages (2/2)**, and the **Unified 4-OS ≥ 99% Coverage Gate (6/6)** 100% green across Linux, macOS, Windows, ASan+UBSan, and WASI (`wasm32-wasip1`) while keeping the pure K core 100% free of Cordis references and symbols.

### Highlights

- **Runtime & Math Safety**:
  - Fixed x86-64 undefined behavior in `k_f2iwrap_slow` for non-finite inputs (`NaN` / `±Inf`) under UBSan (`src/runtime/runtime.h`, synchronized into `src/runtime_inline.h`).
  - Fixed Win32 runtime edge cases in `k_os_utimes`, `k_net_accept` timeout (`0`), `k_net_write_some` would-block (`0`), and `k_net_read` when `max == 0` (`src/runtime/runtime_os.h`).
- **Graphics (`gfx`)**:
  - Validated MSAA sample counts with `SDL_GPUTextureSupportsSampleCount` before texture creation, preventing Metal SIGABRT crashes when an unsupported sample count is requested (`packages/gfx/src/gfx/gfx_resources.c`).
- **Windows CLI, Process & Toolchain Hardening**:
  - Updated `k update` on Windows to prefer `%SystemRoot%\System32\tar.exe` (bsdtar) over Git Bash GNU `tar` when extracting archives, avoiding POSIX-path mismatches (`src/cli_update.h`).
  - Suppressed interactive Windows error/crash dialogs via `SetErrorMode` in `SharedLibrary::Open` and `RunProcess`, and added a Win32 `RunProcess` timeout watchdog (`src/shared_library.cpp`, `src/process.cpp`, `src/dap.h`).
- **Cordis Extension**:
  - Promoted embedded CPython symbols with `RTLD_GLOBAL` on Linux so native Python C extensions resolve `libpython` cleanly (`extensions/cordis/src/python_engine.h`).
  - Enabled Win32 cross-DLL fault injection via Win32 environment APIs and `WSASetLastError` in `gateway_net.cpp`, plus `k_cordis_unit_test` on Windows.
- **Unified 4-OS Coverage & CI Verification**:
  - Fixed Windows Clang/LLVM source-based coverage linking (`lld-link`, `/INCREMENTAL:NO`, explicit `clang_rt.profile` + `/INCLUDE:__llvm_profile_runtime`), enabled `k_runtime_unit_test` and `k_cordis_unit_test` on Windows, and fixed UTF-8 reporting in `scripts/coverage_report.py` / `scripts/coverage_audit.py`.
  - Verified **100% green** across `CI` (11/11), `Pages` (2/2), and `Coverage (99% Gate)` (6/6): **99.07%** merged 4-OS LLVM line coverage (`86577/87394` across Linux, macOS, Windows, WASI: `S1=99.02%`, `S2=99.15%`, `S3=99.11%`, `S4=99.14%`, `S5=99.34%`, `S6=99.02%`), `S7:vscode_js` **99.69%**, `S8:scripts` **99.87%** (`2368/2371`), and exemption ratio **0.009%** (`10/117642`, cap `< 0.500%`).

## v0.2.1 (2026-12-01)

Patch release rounding out the `k` CLI with industry-standard developer workflow commands — all implemented inside pure K core (zero Cordis references or symbols) with full end-to-end tests and ≥ 99% line coverage.

### Highlights

- **Project Scaffolding (`k init`, `k new`)**:
  - `k new <dir>` and `k init [dir]` scaffold canonically formatted binary or `--lib` K projects (`main.k` / `<name>.k`, runnable `*_test.k`, and `.gitignore`) with `--name` identifier validation and `--force` overwrite protection (`src/cli_project.h`).
- **Native Test Runner (`k test`)**:
  - Recursively discovers `*_test.k` / `test_*.k` files and zero-arg `fn test_*()` / `async fn test_*()` functions (including namespaced functions) and runs each case in an isolated child process using an in-memory `ParseProgram` entry overlay — leaving zero temporary files in the user's source tree (`src/cli_test.h`).
  - Supports TinyCC JIT (default) and `--build` native C compilation, `--filter`, `--list`, `--fail-fast`, `--json`, `-v`, `-O0`..`-O3`, `--debug`, `--offline`, `--stdlib`, and `--cc`.
- **Documentation Generator (`k doc`)**:
  - Extracts signatures and leading `//` doc comments for functions, structs/fields, enums/variants, decorators, type aliases, and top-level bindings in `text`, `markdown`, or `json` format with `--symbol` filtering and `-o <file>` output (`src/cli_project.h`).
- **Environment Diagnostics (`k doctor`)**:
  - Checks compiler binary/version, `stdlib/std.k` (strictly validating explicit `--stdlib`), TinyCC `tcclib`, C compiler (`--cc`), `cmake`, `git`, built-in packages, optional WASI SDK / `wasmtime`, optional `lldb-dap` (`--lldb-dap`), and `K_HOME` writability/cache size with text and `--json` reports (`src/cli_doctor.h`).
- **Built-in Self-Updater (`k update`)**:
  - Queries GitHub Releases (with automatic fallback to latest non-draft preview or `--prerelease`), downloads platform archive + `SHA256SUMS` (`curl`, `wget`, Windows PowerShell, or offline `file://` mirror), verifies SHA-256 in-process, extracts and smoke-tests `<new_k> version`, and atomically swaps the installation directory with automatic rollback and CMake build-tree protection (`src/cli_update.h`).
- **Cache Cleanup & CLI Ergonomics**:
  - Added `k cache clean [--all] [--json]` to reclaim idle managed caches or reset `K_HOME/build` while preserving `K_HOME/pkg` Git checkouts.
  - Integrated all new commands into `k --help`, `k <cmd> --help`, `k help <cmd>`, `k help --man` (`groff -man -ww -z` 0 warnings), `k completion bash|zsh|fish|powershell`, and minimum edit-distance typo suggestions.
- **Testing, Coverage & Bilingual Documentation**:
  - Added comprehensive end-to-end test suite (`test/cli_commands_test.py`, registered in CTest and `.github/workflows/coverage.yml`) plus white-box unit tests in `test/core_unit_test.cpp`, achieving **99.39%** measured line coverage across the 4 new CLI headers (`cli_update.h` **100.00%**, `cli_project.h` **99.40%**, `cli_test.h` **99.14%**, `cli_doctor.h` **97.99%** / **100.00%** with builtin libs).
  - Updated bilingual CLI documentation (`docs/command_line.md`, `docs/zh/command_line.md`, `README.md`, `README.zh-CN.md`).

## v0.2.0 (2026-12-01)

Release hardening the **pure K language core / Cordis microkernel separation** and introducing a **unified ≥ 99% source-based test coverage architecture and CI enforcement gate** across all 8 repository subsystems (`S1..S8`).

### Highlights

- **Strict K Core & Cordis Extension Decoupling**:
  - Default builds (`K_ENABLE_CORDIS=OFF`) are 100% pure K language core: zero `cordis` references in `src/` or `stdlib/`, and zero `cordis` symbols in the `k` executable.
  - All Cordis sources, compiler/LSP hooks, K bindings (`extensions/cordis/pkg/cordis.k`), examples, and tests live under `extensions/cordis/` behind the minimal generic compiler SPI (`src/compiler_extension.h`).
  - Supports both standalone builds (`cmake -S extensions/cordis`, producing `k-cordis`, `k-cordis-source`, `k-cordis-ts`, and native hosts) and integrated builds (`-DK_ENABLE_CORDIS=ON`), including verified pure-core + standalone `k-cordis` interop (`cordis_pure_core_interop`).
  - `scripts/package_release.py` ships pure K core by default and opts into Cordis files with `--cordis` or the Linux inference gateway profile with `--cloud`.
- **Unified ≥ 99% Coverage Suite & 4-OS CI Gate**:
  - Added `-DK_ENABLE_COVERAGE=ON` (LLVM source-based coverage) and `k build --coverage` (`#line`-mapped `.k` source coverage).
  - Added unified reporter, gap radar, and ratchet gate (`scripts/coverage_report.py`) plus 4-platform CI workflow (`.github/workflows/coverage.yml` merging macOS, Linux, Windows, and WASI LCOV reports).
  - Added comprehensive deterministic test suites covering all 8 subsystems:
    - `S1:compiler_core` (`test/core_unit_test.cpp`, `test/compiler_core_cov_test.py`) — **99.01%** line coverage
    - `S2:tools_lsp_dap` (`test/tools_coverage.py`, `test/dap_mock.py`, `test/lsp_coverage.py`) — **99.00%** line coverage
    - `S3:runtime` (`test/runtime_unit_test.c`, `test/runtime_unit_inline.c`, `test/runtime_unit_debug.c`) — **99.15%** line coverage
    - `S4:cordis` (`extensions/cordis/test/cordis_unit_test.cpp`, `extensions/cordis/test/cordis_pure_core_interop.py`) — **99.12%** line coverage
    - `S5:stdlib_k` (`test/stdlib/stdlib_net_os_chan_ffi.k` + `k build --coverage` stdlib suite) — **99.34%** line coverage
    - `S6:packages` (`test/packages_gfx_audio_test.c`, `test/packages_ui_phys_test.c`) — **99.11%** line coverage
    - `S7:vscode_js` (`vscode/test/extension.test.js` covering all 5 `vscode/src/*.js` files) — **100.00%** line coverage
    - `S8:scripts` (`test/scripts_test.py` covering all 7 `scripts/*.py` files + `scripts/install.sh`) — **99.96%** line coverage
  - Exemption audit verified at **0.009%** (`10 / 115,834` owned C/C++ lines, strictly under the `< 0.500%` cap).
- **Bug Fixes & Polish**:
  - Fixed `test/lsp_sweep.py` `--klang-home` argument attribute mismatch (`args.klang_home`).
  - Fixed `test/dap_protocol.py` keeping `K_HOME` on the system temporary volume so macOS `debugserver` does not stall on external volumes.
  - Removed provably unreachable branch in `scripts/pow10_table.py`.
  - Synchronized `src/runtime/runtime_impl.h` and `src/runtime_inline.h` and updated bilingual docs (`README.md`, `README.zh-CN.md`, `docs/testing.md`, `docs/zh/testing.md`, `docs/command_line.md`, and Cordis/embedded-language design docs).

## v0.1.0 (2026-11-30)

First stable milestone release completing M0/M1/M2 core language, runtime, WASI, DAP, and bilingual documentation milestones:
- Async tasks, typed channels, combinators, `pure fn`, C callback gates/bridge, tensor DLPack ABI, Windows async TCP, WASI `wasm32-wasip1` command target, and DAP (`k dap`) debugging.
- Mainless top-level scripts, `async fn main()`, `errdefer`, `using`, enum dot-shorthand, struct update/destructuring, `?.`/`??`, and named call arguments.
- Complete Simplified Chinese localization, Kense branding, and reproducible core/cloud release verification.

## v0.1.0-preview.1 (2026-11-28)

First public preview release of the **K programming language** (`klang`) compiler, runtime, standard library, tooling, and documentation.

### Highlights

- **Compiler & Runtime**:
  - Region- and stack-backed value/arena compilation targeting C (`clang`, `gcc`, MSVC) with TinyCC (`k run`) in-process execution where enabled.
  - Difference-logic bounds-check elimination (BCE), inlining (`-O0` through `-O3`), stack-top caching (`CacheTops`), and relative reference encoding.
  - Added maximum optimization and native codegen flags in `k` and `k build`:
    - `-O3`: aggressive inlining (`nc=24`, `ncu=144`) and C `-O3` (`/O2 /Oi /Ot` on MSVC).
    - `--lto`: ThinLTO on Clang (`-flto=thin`), `-flto` on GCC, and `/GL` + `/LTCG` on MSVC.
    - `--cpu=native`: host CPU tuning (`-mcpu=native` on Apple Silicon, `-march=native` elsewhere).
  - Runtime & codegen optimizations preserving full memory safety and bounds checks:
    - `K_LIKELY` / `K_UNLIKELY` branch hints on `K_IDX`, `k_rf`, `k_uleb_write`, `k_zig_read`/`k_zig_write`, and `K_E_RELOFF` range checks.
    - Fast 1-byte (`< 128`) and 2-byte (`< 16384`) inline LEB128/zigzag encode/decode paths with cold slow-path fallback.
    - Single unsigned comparison for 16-bit and 32-bit relative offset range validation.
    - Tail-call propagation elision (`k_rf` skip on compatible tail calls) and type-disjoint `SyncReach` checks avoiding spurious stack-top flushes across unrelated globals.
- **Standard Library & Tooling**:
  - Core modules under `stdlib/` (filesystem/OS I/O, child processes, JSON, regex, CSV, base64, binary, formatting, collections, `slot_pool`/`slice_pool`, math/linear algebra, and optional Cordis hosted TCP/inference bindings).
  - `k format` formatter, `k lsp` Language Server Protocol backend, `k fetch` / `k cordis` package and provider tooling.
  - Tree-sitter grammar (`tree-sitter/`) and VS Code extension (`vscode/klang-language.vsix`, extension version `0.4.0`).

### Benchmarks (Extreme Safe Rust Baseline)

Paired interleaved runs comparing K (`-O3 --lto --cpu=native`, full bounds checks enabled) against safe expert Rust (`opt-level = 3`, `lto = "fat"`, `codegen-units = 1`, `panic = "abort"`, `RUSTFLAGS="-C target-cpu=native"`, `rustc 1.98.1`, commit `48a229ceaefd4985c50990b14116b6d856af0985`) across all 10 manifest workloads (20 size cases, `--no-jit`, 15 measured pairs + 3 warmup per size) on `macOS-27.2.1-arm64-arm-64bit · Apple M6`:

#### Series Aggregates (`Rust / K` geometric mean with 95% bootstrap CI; `> 1.0` means K is faster)

| Series | K-first order | Rust-first order |
| --- | ---: | ---: |
| **overall (all workloads)** | **1.163 [1.154, 1.173]** | **1.177 [1.168, 1.185]** |
| matched score | 1.006 [0.997, 1.014] | 1.011 [0.998, 1.023] |
| matched holdout | 1.001 [0.977, 1.024] | 1.023 [1.006, 1.041] |
| idiomatic holdout | 1.329 [1.304, 1.359] | 1.359 [1.337, 1.380] |
| idiomatic score | 1.822 [1.809, 1.834] | 1.828 [1.818, 1.839] |

#### Per-Workload Median Times & Ratios (`Rust / K`)

| Workload | Series | Size | K-first (K ms / Rust ms / Ratio) | Rust-first (K ms / Rust ms / Ratio) |
| --- | --- | ---: | ---: | ---: |
| sum | matched score | 1000000 | 2.863 / 3.055 / 1.061 [1.021, 1.097] | 3.089 / 3.080 / 1.064 [1.025, 1.100] |
| sum | matched score | 16000000 | 31.516 / 33.290 / 1.056 [1.049, 1.063] | 31.225 / 32.672 / 1.048 [1.039, 1.057] |
| calc | matched score | 100000 | 26.342 / 23.600 / 0.897 [0.893, 0.901] | 26.151 / 23.428 / 0.896 [0.889, 0.903] |
| calc | matched score | 400000 | 100.223 / 89.941 / 0.898 [0.895, 0.901] | 100.321 / 90.087 / 0.898 [0.896, 0.900] |
| graph-csr | matched score | 100000 | 10.592 / 11.385 / 1.096 [1.072, 1.119] | 10.145 / 11.034 / 1.095 [1.079, 1.114] |
| graph-csr | matched score | 500000 | 56.304 / 62.762 / 1.106 [1.087, 1.124] | 62.683 / 72.146 / 1.135 [1.095, 1.173] |
| logscan | matched score | 100000 | 1.934 / 1.843 / 0.981 [0.934, 1.025] | 1.977 / 1.941 / 0.966 [0.890, 1.044] |
| logscan | matched score | 2000000 | 12.488 / 12.428 / 0.978 [0.958, 1.002] | 13.250 / 13.738 / 1.015 [0.978, 1.047] |
| blur-rows | matched holdout | 1024 | 4.639 / 4.721 / 1.056 [0.985, 1.134] | 4.648 / 5.140 / 1.045 [0.982, 1.112] |
| blur-rows | matched holdout | 2048 | 15.013 / 14.796 / 1.015 [0.974, 1.067] | 15.535 / 16.579 / 1.039 [1.002, 1.074] |
| sexp-owned | idiomatic holdout | 20000 | 81.961 / 104.435 / 1.296 [1.255, 1.342] | 79.534 / 106.837 / 1.367 [1.342, 1.391] |
| sexp-owned | idiomatic holdout | 100000 | 405.322 / 542.608 / 1.363 [1.337, 1.398] | 419.895 / 581.225 / 1.351 [1.316, 1.384] |
| lru-open | matched holdout | 2000000 | 33.268 / 34.121 / 1.048 [1.005, 1.096] | 31.475 / 33.090 / 1.045 [1.028, 1.058] |
| lru-open | matched holdout | 8000000 | 216.979 / 178.108 / 0.960 [0.909, 1.000] | 124.726 / 126.041 / 1.018 [1.001, 1.035] |
| file-copy | matched holdout | 1048576 | 1.924 / 1.921 / 0.988 [0.910, 1.078] | 1.488 / 1.447 / 0.973 [0.923, 1.026] |
| file-copy | matched holdout | 8388608 | 4.804 / 4.578 / 0.945 [0.912, 0.976] | 4.258 / 4.304 / 1.020 [0.979, 1.062] |
| respond-dto | idiomatic score | 100000 | 35.204 / 70.502 / 1.992 [1.953, 2.022] | 29.507 / 58.514 / 2.001 [1.981, 2.028] |
| respond-dto | idiomatic score | 400000 | 109.615 / 219.295 / 2.000 [1.997, 2.003] | 108.969 / 220.791 / 2.023 [2.017, 2.030] |
| word-count | idiomatic score | 500000 | 15.570 / 24.325 / 1.562 [1.549, 1.578] | 16.084 / 25.072 / 1.561 [1.539, 1.585] |
| word-count | idiomatic score | 4000000 | 121.804 / 215.167 / 1.769 [1.737, 1.807] | 121.629 / 213.745 / 1.768 [1.749, 1.789] |

Reproduce with:
```sh
python3 bench/run_bench.py paired --exe dist/k-bench/k --cc /usr/bin/clang --rustc /path/to/rustc-1.98.1 --extreme-rust --k-flags="-O3,--lto,--cpu=native" --no-jit --reps 15 --warmup 3 --first k
python3 bench/run_bench.py paired --exe dist/k-bench/k --cc /usr/bin/clang --rustc /path/to/rustc-1.98.1 --extreme-rust --k-flags="-O3,--lto,--cpu=native" --no-jit --reps 15 --warmup 3 --first rust
```

### Release Archives

Tagged `v0.1.0-preview.1` triggers `.github/workflows/release.yml` to publish GitHub Pre-release archives (`linux-x86_64` core/bundled/cloud, `linux-arm64`, `macos-arm64` core/bundled, `windows-x86_64`) with `SHA256SUMS`.

### Known Preview Limitations

- Language surface, ABI details, and standard library APIs remain pre-`1.0` and may change before `v0.1.0`.
- Optional native media/GPU layers (audio, gfx, physics, ui) are excluded from the core release profile and skipped in hosts without those layers or a GPU device.
- WASI targets require `WASI_SDK_PATH` and `wasmtime` (not validated on hosts without those tools installed).
- TinyCC in-process JIT (`k run`) uses `-O0`-equivalent JIT codegen and requires building with bundled TinyCC.
