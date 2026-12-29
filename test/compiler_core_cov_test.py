#!/usr/bin/env python3
"""Targeted compiler-core coverage test suite (CTest: compiler_core_cov_test).

Exercises real positive K programs, negative diagnostics across lexer/parser/
resolve/typecheck/ownership/pure/bce/async/decorators/codegen, shader validation,
and CLI driver options in parallel with strict assertions on exit codes and outputs.
"""
import concurrent.futures
import json
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

K_EXE = os.path.abspath(sys.argv[1]) if len(sys.argv) > 1 else os.path.abspath("build/k")
REPO_ROOT = Path(__file__).resolve().parent.parent


def run_cmd(args, cwd, env=None, timeout=60):
    e = os.environ.copy()
    if env:
        e.update(env)
    return subprocess.run(
        args,
        cwd=str(cwd),
        env=e,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
        encoding="utf-8",
        errors="replace",
        timeout=timeout,
    )


# ---------------------------------------------------------------------------
# 1. Negative diagnostic cases: (name, k_source, expected_stderr_substr, extra_args)
# ---------------------------------------------------------------------------
ERROR_CASES = [
    # --- Lexer (src/lexer.h) ---
    ("lex_hex_float_no_p", "fn main() { let x = 0x1.5; }\n", "hex float requires a p exponent", ()),
    ("lex_bad_hex_escape", 'fn main() { let s = "\\x1"; }\n', "\\x escape requires two hex digits", ()),

    # --- Resolve (src/resolve.h) ---
    ("res_var_mode_non_adt_struct", "struct S { a: i64 }\nfn f(x: S..) {}\nfn main() {}\n", "struct S has no variable mode", ()),
    ("res_var_mode_generic_non_adt", "fn f<T>(x: T..) {}\nfn main() { f<i64>(1); }\n", "variable mode", ()),
    ("res_var_mode_twice", "enum E { A, B }\nfn f(x: E....) {}\nfn main() {}\n", "type is already variable-mode", ()),
    ("res_unknown_variant", "enum E { A }\nfn f(x: E.Missing) {}\nfn main() {}\n", "unknown", ()),
    ("res_unknown_struct_variant", "struct S { a: i64 }\nfn f(x: S.Missing) {}\nfn main() {}\n", "unknown", ()),

    # --- Async lowering (src/async_lower.h) ---
    ("async_untyped_param", "async fn f(x) -> i64 { 1 }\nfn main() {}\n", "async fn needs typed parameters", ()),
    ("async_await_byref", "async fn g() -> i64 { 1 }\nasync fn f() -> i64 { let x .= await g(); x }\nfn main() { f().join(); }\n", "an awaited result needs plain value bindings", ()),
    ("async_yield_two_args", "async fn f() { await yield_now(1, 2); }\nfn main() { f().join(); }\n", "yield_now expects at most one argument", ()),

    # --- Parser (src/parser.h) ---
    ("parse_dup_global", "let g = 1;\nlet g = 2;\nfn main() {}\n", "global name already declared", ()),
    ("parse_deco_non_decl", "decorator D() on fn;\n@D\nlet x = 1;\nfn main() {}\n", "a decorator application needs a function, struct or enum declaration", ()),
    ("parse_dup_deco_param", "decorator D(a: i64, a: i64) on fn;\nfn main() {}\n", "duplicate decorator parameter", ()),
    ("parse_bad_deco_target", "decorator D() on i64;\nfn main() {}\n", "expected fn, async fn, struct, enum or field as a decorator target", ()),
    ("parse_deco_target_nosig", "decorator D() on fn(x: i64) -> i64;\nfn main() {}\n", "expected", ()),
    ("parse_deco_no_wrap", "decorator D() on fn { let x = 1; }\nfn main() {}\n", "expected 'wrap' in decorator body", ()),
    ("parse_dup_field", "struct S { a: i64, a: i64 }\nfn main() {}\n", "duplicate field name", ()),
    ("parse_async_nested", "fn main() { async fn inner() {} }\n", "async fn requires a plain top-level K function", ()),
    ("parse_borrow_async", "struct H { fd: u64 }\nasync fn f(borrow h: H) {}\nfn main() {}\n", "borrow requires a typed parameter without a default on a synchronous or extern function", ()),
    ("parse_varmode_non_type", "fn f(x: i64..) {}\nfn main() {}\n", "variable mode (..) applies only to ADT type names", ()),
    ("parse_match_bad_pat", "fn main() { match 1 { 1.5 => 1, _ => 2 }; }\n", "integer constant expected in match pattern", ()),
    ("parse_fields_two_types", "struct S { a: i64 }\nfn main() { const for <f> in fields<S, S> {} }\n", "fields requires exactly one type", ()),
    ("parse_defer_bad_tok", "fn main() { defer fn g() {}; }\n", "takes a statement or a block", ()),

    # --- Typecheck Nodes (src/typecheck_nodes.h) ---
    ("tn_str_len_mismatch", 'fn main() { let s: u8[2] = "abcd"; }\n', "string literal of length", ()),
    ("tn_cap_non_limited", "fn main() { let a: i64[2] = [..4]; }\n", "[..cap] constructs a limited array", ()),
    ("tn_fill_count_mismatch", "fn main() { let a: i64[3] = [1; 5]; }\n", "fill count", ()),
    ("tn_elem_count_mismatch", "fn main() { let a: i64[3] = [1, 2]; }\n", "do not fill", ()),
    ("tn_implicit_var_no_enum", "fn main() { let x = .A; }\n", "cannot infer enum type for .A", ()),
    ("tn_implicit_var_missing", "enum E { A }\nfn main() { let x: E = .Nope; }\n", "has no variant named Nope", ()),
    ("tn_spread_on_variant", "enum E { A { x: i64 } }\nfn main() { let a = E.A { x: 1 }; let b = E.A { x: 2, ..a }; }\n", "struct update (..base) is only valid for structs", ()),
    ("tn_callable_struct_lit", "type C = fn[8](i64) -> i64;\nfn main() { let f = C {}; }\n", "use borrow_callable or own_callable to construct a runtime callable", ()),
    ("tn_uninferable_struct_gen", "struct Box<T> { a: i64 }\nfn main() { let b = Box { a: 1 }; }\n", "cannot infer generic parameter", ()),
    ("tn_spread_opt_ref", "struct S { a: i64, b: i64 }\nfn f(p: S?) -> S { S { a: 2, ..p } }\nfn main() { var s = S { a: 1, b: 3 }; f(s); }\n", "optional", ()),
    ("tn_not_non_bool", "fn main() { let x = !1; }\n", "! requires bool", ()),
    ("tn_cmp_two_implicit", "fn main() { let b = .A == .B; }\n", "cannot infer enum type when comparing two implicit variants", ()),
    ("tn_unknown_member_scalar", "fn main() { let x = 1; let y = x.missing; }\n", "no field access on a value of type i64", ()),
    ("tn_slice_var_elem_arr", "struct V { a: u8[] }\nfn main() { var xs: V[>..] = []; let s = xs[0..0]; }\n", "arrays of variable-size elements can only be sliced", ()),
    ("tn_reslice_var_elem", "struct V { a: u8[] }\nfn f(s: const V[:]) { let t = s[0..0]; }\nfn main() { var xs: V[>..] = []; f(xs); }\n", "slices of variable-size elements can only be re-sliced", ()),
    ("tn_as_non_numeric", "fn main() { let x = true as i64; }\n", "as requires a numeric source", ()),
    ("tn_as_varint", "fn main() { let x = 1 as varint; }\n", "cannot cast to varint", ()),
    ("tn_vardecl_as_val", "fn main() { let x = { let a = 1; }; }\n", "has no value", ()),

    # --- Typecheck Ownership & Pure (src/typecheck_ownership.h) ---
    ("own_outer_scope", "struct H { fd: u64 }\nextern fn acq() -> own H;\nextern fn rel(h: own H);\nfn main() { let h = acq(); fn inner() { rel(h); } inner(); rel(h); }\n", "must be used in its owning scope", ()),
    ("own_in_struct_field", "struct H { fd: u64 }\nstruct Pair { h: own H, x: i64 }\nfn main() {}\n", "owned values require a local, parameter, result, or closure capture", ()),
    ("own_defer_borrow_no_rel", "struct H { fd: u64 }\nextern fn acq() -> own H;\nextern fn use_h(borrow h: H);\nextern fn rel(h: own H);\nfn main() { let h = acq(); defer use_h(h); rel(h); }\n", "defer borrows h without taking responsibility for its release", ()),
    ("own_foreign_borrow_expr", "struct H { fd: u64 }\nextern fn acq() -> own H;\nextern fn use_h(borrow h: H);\nfn main() { use_h(acq()); }\n", "a foreign borrow requires the name of a live owned handle", ()),
    ("own_unmoved_use", "struct H { fd: u64 }\nextern fn acq() -> own H;\nextern fn rel(h: own H);\nfn main() { let h = acq(); let x = h.fd; rel(h); }\n", "an owned value must be moved or passed to a foreign borrow", ()),
    ("own_multi_return", "struct H { fd: u64 }\nextern fn acq() -> own H;\nextern fn rel(h: own H);\nfn f() -> own H, i64 { return acq(), 1; }\nfn main() { let h, _ = f(); rel(h); }\n", "bind an owned resource with a single initialized let", ()),
    ("own_var_param", "struct H { fd: u64 }\nextern fn acq() -> own H;\nextern fn rel(h: own H);\nfn f(var h: own H) { rel(h); }\nfn main() { f(acq()); }\n", "owned parameters require an immutable K parameter", ()),
    ("own_export_ret", "struct H { fd: u64 }\nextern fn acq() -> own H;\nexport fn make_h() -> own H { acq() }\nfn main() {}\n", "an export cannot return an owned resource", ()),
    ("own_loop_scoped_task", "async fn t() -> i64 { await yield_now(); 1 }\nfn main() { task_scope(t()) { s => var i = 0; while i < 2 { let v = s.join(0); i++; } }; }\n", "a loop can consume the same scoped task more than once", ()),
    ("own_scoped_claimed_defer", "async fn t() -> i64 { await yield_now(); 1 }\nfn main() { task_scope(t()) { s => defer s.cancel(0); let v = s.join(0); }; }\n", "already have been consumed", ()),
    ("pure_mut_global", "var g = 0;\npure fn f() { g = 1; }\nfn main() { f(); }\n", "pure fn cannot mutate global variable", ()),
    ("pure_mut_ref_param", "pure fn f(r: i64&) { r = 1; }\nfn main() { var x = 0; f(x); }\n", "must be read-only", ()),
    ("pure_inc_global", "var g = 0;\npure fn f() { g++; }\nfn main() { f(); }\n", "pure fn cannot mutate global variable", ()),
    ("pure_read_mut_global", "var g = 0;\npure fn f() -> i64 { g }\nfn main() { f(); }\n", "pure fn cannot read mutable global", ()),
    ("pure_read_mut_outer", "fn main() { var x = 0; pure fn f() -> i64 { x } f(); }\n", "pure fn cannot read outer mutable variable", ()),
    ("pure_mut_outer", "fn main() { var x = 0; pure fn f() { x = 1; } f(); }\n", "pure fn cannot mutate outer variable", ()),
    ("pure_call_impure", "var g = 0;\nfn imp() { g = 1; }\npure fn f() { imp(); }\nfn main() { f(); }\n", "pure fn cannot call impure", ()),
    ("pure_borrow_handle", "struct H { fd: u64 }\nextern fn acq() -> own H;\nextern fn rel(h: own H);\npure fn f(borrow h: H) {}\nfn main() { let h = acq(); f(h); rel(h); }\n", "cannot borrow an owned handle", ()),
    ("pure_async_call", "async fn t() -> i64 { 1 }\npure fn f() { let x = t(); x.join(); }\nfn main() { f(); }\n", "pure fn cannot call impure", ()),

    # --- Typecheck Decorators (src/typecheck_decorators.h) ---
    ("deco_bad_param_type", "struct S { a: i64 }\ndecorator D(s: S) on fn;\nfn main() {}\n", "a decorator parameter needs a scalar or const u8[:] type", ()),
    ("deco_unknown", "@NoSuchDeco\nfn f() {}\nfn main() { f(); }\n", "unknown decorator", ()),
    ("deco_on_borrow_fn", "struct H { fd: u64 }\ndecorator D() on fn;\n@D\nfn f(borrow h: H) {}\nfn main() {}\n", "cannot decorate a function with borrow parameter", ()),
    ("deco_wrong_arg_cnt", "decorator D(a: i64) on fn;\n@D(1, 2)\nfn f() {}\nfn main() { f(); }\n", "expects 1 constant arguments", ()),
    ("deco_meta_no_tyargs", "decorator D() on fn;\nfn f() {}\nfn main() { let m = decorator_metadata(f); }\n", "decorator_metadata needs a decorator type and a named function", ()),
    ("deco_meta_non_deco", "struct S { a: i64 }\nfn f() {}\nfn main() { let m = decorator_metadata<S>(f); }\n", "decorator_metadata needs a declared decorator type", ()),
    ("deco_meta_non_fn", "decorator D() on fn;\nfn main() { let m = decorator_metadata<D>(123); }\n", "decorator_metadata needs a named function", ()),
    ("deco_meta_local_fn", "decorator D() on fn;\nfn main() { fn local() {} let m = decorator_metadata<D>(local); }\n", "decorator_metadata needs a named top-level function", ()),
    ("deco_meta_type_extra_arg", "decorator D() on struct;\n@D\nstruct S { a: i64 }\nfn main() { let m = decorator_metadata<D, S>(1); }\n", "a type metadata lookup takes only the decorator and type arguments", ()),
    ("deco_meta_wrong_target", "decorator D() on struct;\nenum E { A }\nfn main() { let m = decorator_metadata<D, E>(); }\n", "decorator D requires struct", ()),
    ("deco_meta_missing_2nd_type", "decorator D() on struct;\n@D\nstruct S { a: i64 }\nfn main() { let m = decorator_metadata<D>(); }\n", "type and field metadata lookups need a second type argument", ()),
    ("deco_meta_field_bad_arg", "decorator D() on field;\nstruct S { @D a: i64 }\nfn main() { let m = decorator_metadata<D, S>(1); }\n", "a field metadata lookup needs one unqualified field name", ()),

    # --- Typecheck Task Liveness & Expansion (src/typecheck_task_liveness.h, typecheck_expansion.h) ---
    ("tl_operand_non_fixed", "async fn g() -> i64 { await yield_now(); 1 }\nfn use2(s: u8[>..], n: i64) -> i64 { s.len + n }\nasync fn f() -> i64 { var a: u8[>..] = []; a.append(\"hi\"); use2(copy(a), await g()) }\nfn main() { f().join(); }\n", "an operand saved across await needs a fixed-size type without references", ()),
    ("tl_indirect_await_arg", "fn inc(x: i64) -> i64 { x + 1 }\nasync fn g() -> i64 { await yield_now(); 1 }\nasync fn f() -> i64 { let cb: fn[0](i64) -> i64 = own_callable(inc); cb(await g()) }\nfn main() { f().join(); }\n", "await in an argument needs a direct function call", ()),
    ("exp_const_cmp_flt_str", 'fn main() { const if 1.0 == "a" {} }\n', "compares a float with", ()),
    ("exp_const_for_closure", "fn inspect<T>(x: T) { const for <k, v> in fields<T> {} }\nfn main() { let a = 1; inspect(fn[a: i64]() -> i64 { a }); }\n", "closure captures are private", ()),

    # --- Typecheck Calls (src/typecheck_calls.h) ---
    ("tc_own_callable_huge", "fn f(x: i64) -> i64 { x }\nfn main() { let c = own_callable<fn[9223372036854775807](i64) -> i64>(f); }\n", "owned callable byte capacity exceeds", ()),
    ("tc_callable_bad_sig", "fn f(x: i64) -> i64 { x }\nfn main() { let c = own_callable<i64>(f); }\n", "own_callable needs a fn[bytes]", ()),
    ("tc_borrow_callable_bad_sig", "fn f(x: i64) -> i64 { x }\nfn main() { let c = borrow_callable<i64>(f); }\n", "borrow_callable needs a fn", ()),
    ("tc_callable_wrong_argc", "fn f(x: i64) -> i64 { x }\nfn main() { let c = own_callable<fn[8](i64) -> i64>(f, f); }\n", "takes one function or closure", ()),
    ("tc_callable_bad_target", "fn main() { let c = own_callable<fn[8](i64) -> i64>(123); }\n", "needs a named K function or a closure", ()),
    ("tc_callable_ret_mismatch", "fn f(x: i64) -> f64 { 1.0 }\nfn main() { let c = own_callable<fn[8](i64) -> i64>(f); }\n", "target results do not match", ()),
    ("tc_callable_call_arity", "fn f(x: i64) -> i64 { x }\nfn main() { let c = own_callable<fn[8](i64) -> i64>(f); c(1, 2); }\n", "runtime callable expects 1 arguments", ()),
    ("tc_await_in_nested", "async fn g() -> i64 { await yield_now(); 1 }\nasync fn f() -> i64 { fn inner() -> i64 { await g() } inner() }\nfn main() { f().join(); }\n", "await needs a statement or value-binding position", ()),
    ("tc_yield_non_fixed", "async fn f() { var a: u8[>..] = []; await yield_now(a); }\nfn main() { f().join(); }\n", "yield_now needs a fixed-size value without references", ()),
    ("tc_call_property", "fn main() { let a: i64[2] = [1, 2]; let n = a.len(); }\n", "is a property", ()),
    ("tc_native_task_bad_args", "fn main() { let t = native_task<i64>(); }\n", "native_task<T> takes one result type and one owned native task handle", ()),
    ("tc_native_task_bad_handle", "struct H { a: i32 }\nextern fn mk() -> own H;\nfn main() { let t = native_task<i64>(mk()); }\n", "native_task needs an owned handle record containing one u64 token", ()),
    ("tc_own_task_bad_argc", "async fn g() -> i64 { 1 }\nfn main() { let t = own_task(); }\n", "own_task takes one task expression", ()),
    ("tc_own_task_non_task", "fn main() { let t = own_task(123); }\n", "own_task requires a task value", ()),
    ("tc_own_task_bad_typearg", "async fn g() -> i64 { 1 }\nfn main() { let t = own_task<i64>(g()); }\n", "own_task type argument must be a task<...> type", ()),
    ("tc_own_task_ret_mismatch", "async fn g() -> i64, bool { return 1, true; }\nfn main() { let t = own_task<task<i64>>(g()); }\n", "task returns 2 value(s)", ()),
    ("tc_task_join_tyargs", "async fn g() -> i64 { 1 }\nfn main() { let t = task_join<i64>(g(), g()); }\n", "task_join does not take type arguments", ()),
    ("tc_task_select_non_enum", "async fn g() -> i64 { 1 }\nfn main() { let t = task_select<i64>(g(), g()); }\n", "task_select requires an enum result type", ()),
    ("tc_task_join_non_task", "fn main() { let t = task_join(123, 456); }\n", "requires task values constructed by", ()),
    ("tc_task_select_arm_cnt", "enum E { A { a: i64, b: i64 }, B }\nasync fn g() -> i64 { 1 }\nasync fn h() {}\nfn main() { let t = task_select<E>(g(), h()); }\n", "task_select arm 0", ()),
    ("tc_task_select_varint", "enum E { A { a: varint }, B }\nasync fn g() -> i64 { 1 }\nasync fn h() {}\nfn main() { let t = task_select<E..>(g(), h()); }\n", "expects varint", ()),
    ("tc_task_scope_bad_args", "fn main() { task_scope(123) { s => s.wait(); }; }\n", "task_scope requires an owned task", ()),
    ("tc_task_scope_no_block", "async fn g() -> i64 { 1 }\nfn main() { task_scope(g()); }\n", "task_scope takes tasks and a block", ()),
    ("tc_task_scope_waitfor_bad", "async fn g() -> i64 { 1 }\nfn main() { task_scope(g()) { s => s.wait_for(true); }; }\n", "expected a value of type i64", ()),
    ("tc_task_scope_bad_member", "async fn g() -> i64 { 1 }\nfn main() { task_scope(g()) { s => s.bogus(); }; }\n", "a task scope controller provides step, wait, wait_for", ()),
    ("tc_task_scope_capture_ctrl", "async fn g() -> i64 { 1 }\nfn main() { task_scope(g()) { s => fn inner() { s.wait(); } inner(); }; }\n", "a task scope controller cannot be captured", ()),
    ("tc_optchain_non_opt", "struct S { a: i64 }\nfn main() { let s = S { a: 1 }; let x = s?.a; }\n", "?. requires an optional receiver", ()),
    ("tc_task_cancel_args", "async fn g() -> i64 { 1 }\nfn main() { let t: task<i64> = g(); t.cancel(1); }\n", "task cancel takes no arguments", ()),
    ("tc_dup_named_arg", "fn f(a: i64, b: i64) -> i64 { a + b }\nfn main() { f(1, a: 2); }\n", "specified more than once", ()),
    ("tc_missing_req_arg", "fn f(a: i64, b: i64) -> i64 { a + b }\nfn main() { f(b: 2); }\n", "missing required argument", ()),
    ("tc_funval_untyped_param", "fn f(g) {}\nfn main() { f({ x => x }); }\n", "expected", ()),
    ("tc_case_ret_cnt_disagree", "enum E { A, B }\nfn f(x: E.A) -> i64 { 1 }\nfn f(x: E.B) -> i64, i64 { return 1, 2; }\nfn main() { var e: E = E.A; f(e); }\n", "case functions of f disagree on return counts", ()),
    ("tc_case_ret_ty_disagree", "enum E { A, B }\nfn f(x: E.A) -> i64 { 1 }\nfn f(x: E.B) -> bool { true }\nfn main() { var e: E = E.A; f(e); }\n", "case functions of f disagree on return types", ()),
    ("tc_extern_multi_ret", "extern fn bad() -> i64, i64;\nfn main() {}\n", "returns at most one value", ()),
    ("tc_export_reserved", 'export "main" fn resv() -> i64 { 1 }\nfn main() {}\n', "is reserved", ()),
    ("tc_export_dup", 'export "dup_sym" fn a() -> i64 { 1 }\nexport "dup_sym" fn b() -> i64 { 2 }\nfn main() {}\n', "exported more than once", ()),
    ("tc_export_no_ret_type", "export fn f() { return 1; }\nfn main() {}\n", "explicit return type", ()),
    ("tc_export_mut_slice_ret", "var buf: u8[4] = [0; 4];\nexport fn f() -> u8[:] { buf }\nfn main() {}\n", "must be read-only", ()),
    ("tc_export_nested_ref", "struct S { r: i64& }\nexport fn f(s: S) {}\nfn main() {}\n", "do not cross", ()),
    ("tc_borrow_non_handle", "extern fn f(borrow x: i64);\nfn main() {}\n", "borrow requires a fixed-size C-compatible handle record", ()),
    ("tc_fn_must_return_val", "fn f() -> i64 { return; }\nfn main() { f(); }\n", "must return value(s)", ()),
    ("tc_return_valueless", "fn g() {}\nfn f() { return g(); }\nfn main() { f(); }\n", "cannot return a valueless expression", ()),
    ("tc_thread_untyped", "thread_fn w(x) {}\nfn main() {}\n", "needs fully typed parameters", ()),
    ("tc_fv_trailing_block", "fn apply<F>() { F(1) { y => y }; }\nfn main() { apply() { x => x }; }\n", "cannot itself take a trailing block", ()),
    ("tc_fv_wrong_arity", "fn apply<F>() -> i64 { F(1, 2) }\nfn main() { apply() { x => x }; }\n", "takes 1 argument", ()),
    ("tc_fv_multi_arg_unnamed", "fn apply<F>() -> i64 { F(1, 2) }\nfn main() { apply() { it }; }\n", "needs named parameters", ()),
    ("tc_fv_typed_param", "fn id(x: i64) -> i64 { x }\nfn apply<F>() -> i64 { F(id) }\nfn main() { apply() { var g => g(1) }; }\n", "requires an untyped immutable block parameter", ()),

    # --- Typecheck Exprs / Flow / Types / Builtins / Core ---
    ("te_not_assignable", "fn main() { 1 = 2; }\n", "not an assignable location", ()),
    ("te_cond_non_bool", "fn main() { if 123 {} }\n", "condition must be bool or an optional", ()),
    ("te_const_div_zero", "fn main() { let x = 10 / 0; }\n", "constant division by zero", ()),
    ("te_addr_eq_non_ref", "fn main() { let b = 1 .== 2; }\n", "compares references by address", ()),
    ("te_null_qq_null", "fn main() { let x = null ?? null; }\n", "cannot infer type of null ?? null", ()),
    ("te_qq_incompat", "fn main() { var a = 1; let p: i64? = a; let x = p ?? true; }\n", "expected a value of type i64", ()),
    ("te_non_opt_eq_null", "fn main() { let b = 1 == null; }\n", "only optionals compare against null", ()),
    ("te_eq_mismatch", "fn main() { let b = 1 == true; }\n", "== requires operands of the same type", ()),
    ("te_ord_non_num", "fn main() { let b = true < false; }\n", "ordering comparison requires numeric operands", ()),
    ("te_shift_non_int", "fn main() { let x = 1.0 << 2; }\n", "shift requires integer operands", ()),
    ("te_bit_non_int", "fn main() { let x = 1.0 & 2.0; }\n", "bitwise operator requires integer operands", ()),
    ("te_const_no_fit", "fn main() { let x: u8 = 300; }\n", "does not fit", ()),
    ("te_neg_const_too_big", "fn main() { let x = -9223372036854775809; }\n", "negated constant too large", ()),
    ("te_const_signed_ovf", "const A: i64 = 9223372036854775807;\nfn main() { let a: i64[A + 1] = []; }\n", "signed overflow in constant expression", ()),
    ("te_gen_enum_no_args", "enum Opt<T> { Some { v: T }, None }\nfn main() { let x = Opt.None; }\n", "needs type arguments to name a variant", ()),
    ("te_too_many_struct_inits", "struct S { a: i64 }\nfn main() { let s = S { 1, 2 }; }\n", "too many initializers", ()),
    ("te_spread_non_fixed", 'struct S { a: u8[] }\nfn main() { let s = S { a: "hi" }; let t = S { ..s }; }\n', "struct update cannot copy non-fixed field", ()),
    ("te_self_non_relref", "struct S { a: i64 }\nfn main() { let s = S { a: self }; }\n", "self initializes relative-reference fields", ()),

    ("tf_match_non_var", "enum E { A }\nfn main() { let e = E.A; match e { 1 => 0 }; }\n", "ADT match arms are variant names", ()),
    ("tf_match_bad_var", "enum E { A }\nfn main() { let e = E.A; match e { B => 0 }; }\n", "has no variant named B", ()),
    ("tf_match_no_payload", "enum E { A }\nfn main() { let e = E.A; match e { A x => 0 }; }\n", "has no payload to bind", ()),
    ("tf_match_non_const_pat", "fn main() { var k = 1; match 1 { k => 0, _ => 1 }; }\n", "not a constant", ()),
    ("tf_for_non_int", "fn main() { for i in 0..true {} }\n", "an integer is expected here", ()),
    ("tf_mixed_break", "fn main() { let x = loop { if true { break; } break 1; }; }\n", "mixes valueless and valued breaks", ()),
    ("tf_dup_destruct", "struct S { a: i64, b: i64 }\nfn main() { let s = S { 1, 2 }; let { a, a } = s; }\n", "duplicate binding name in destructuring", ()),
    ("tf_ref_destruct_non_storage", "struct S { a: i64 }\nfn mk() -> S { S { 1 } }\nfn main() { let { a } .= mk(); }\n", ".= destructuring requires storage or a reference", ()),
    ("tf_var_destruct_non_fixed", 'struct S { a: u8[] }\nfn main() { let s = S { "hi" }; var { a } = s; }\n', "var destructuring cannot bind non-fixed field", ()),
    ("tf_multi_decl_mismatch", "fn main() { let a, b = 1; }\n", "2 names need that many values", ()),
    ("tf_null_no_annot", "fn main() { let p = null; }\n", "null needs an annotated optional type", ()),
    ("tf_assign_valueless", "fn g() {}\nfn main() { var x = 1; x = g(); }\n", "got void", ()),
    ("tf_write_varint", "struct S { v: varint }\nfn main() { var s = S { v: 1 }; s.v = 2; }\n", "varint fields are written only at construction", ()),
    ("tf_inc_non_int", "fn main() { var f = 1.0; f++; }\n", "requires an integer lvalue", ()),
    ("tf_rebind_let", "fn main() { var a = 1; var b = 2; let r .= a; r .= b; }\n", "cannot rebind let", ()),
    ("tf_write_opt_unnarrowed", "fn main() { var a = 1; var p: i64? = a; p = 2; }\n", "optional value must be narrowed", ()),

    ("tt_root_pad", "root struct R { pad, a: i64[>..] }\nfn main() {}\n", "root structs have no packed byte layout", ()),
    ("tt_own_non_handle", "fn f(x: own i64) {}\nfn main() {}\n", "own qualifies a fixed-size C-compatible handle record", ()),
    ("tt_fixed_arr_non_fixed", "struct V { a: u8[] }\nfn main() { var xs: V[2] = []; }\n", "fixed array elements must be fixed-size", ()),
    ("tt_lim_arr_non_fixed", "struct V { a: u8[] }\nfn main() { var xs: V[..2] = []; }\n", "limited array elements must be fixed-size", ()),
    ("tt_gs_arr_non_fixed", "struct V { a: u8[] }\nfn main() { var xs: V[>..<] = []; }\n", "grow-shrink array elements must be fixed-size", ()),
    ("tt_main_params", "fn main(x: i64) {}\n", "fn main() takes no parameters and returns nothing", ()),

    ("tb_from_bytes_no_tyarg", 'fn main() { let b = from_bytes("abc"); }\n', "from_bytes", ()),
    ("tb_default_no_tyarg", "fn main() { let x = default(); }\n", "default<T>() needs exactly one explicit type argument", ()),
    ("tb_default_non_fixed", "fn main() { let x = default<u8[]>(); }\n", "default<T>() needs a fixed-size type", ()),
    ("tb_default_task", "async fn g() -> i64 { 1 }\nfn f<T>(x: T) -> T { default<T>() }\nfn main() { let t = f(g()); t.join(); }\n", "a task must be constructed by calling its async fn", ()),
    ("tb_move_from_wrong_slice", "fn f(a: i64[:], b: const u8[:]) { a.move_from(b); }\nfn main() { var a: i64[2] = [1, 2]; var b: u8[2] = [1, 2]; f(a, b); }\n", ".move_from takes a slice of", ()),
    ("tb_index_of_non_fixed", 'struct V { a: u8[] }\nfn main() { var xs: V[>..] = [V { "a" }]; let i = xs.index_of(xs[0]); }\n', ".index_of needs fixed-size elements", ()),
    ("tb_range_index_bad", "fn main() { var a: i64[>..] = [1, 2]; var b: u8[2] = [1, 2]; let r = a.range_index(b); }\n", ".range_index takes a slice of", ()),
    ("tb_append_const", "fn f(a: const i64[>..]) { a.append([2]); }\nfn main() { var a: i64[>..] = [1]; f(a); }\n", "cannot .append through a non-writable value", ()),
    ("tb_global_pop", "var g: i64[>..] = [1, 2];\nlet x = { g.clear(); 0 };\nfn main() { print(x); }\n", "in a global initializer", ()),
    ("tb_bce_u64_index", "checkfree fn f(a: const i64[:], i: u64) -> i64 {\n    if a.len > 0 { return a[i]; }\n    0\n}\nfn main() { let a: i64[4] = [1, 2, 3, 4]; f(a, 0); }\n", "is a u64 variable, which the analysis does not track", ("-O0", "-o", os.devnull)),

    # --- Wave 2A: Deeper Frontend, Typecheck, Parser, Codegen Error Cases ---
    ("w2_var_missing_field", "enum E { A { x: i64 } }\nfn f(a: E.A) -> i64 { a.nope }\nfn main() { f(E.A { x: 1 }); }\n", "has no field nope", ()),
    ("w2_empty_arr_fixed_nonzero", "fn main() { let x: i64[2] = []; }\n", "do not fill", ()),
    ("w2_const_u64_neg_mix", "fn main() { let x = 18446744073709551615 + (-1); }\n", "constant operands have no common type", ()),
    ("w2_qq_left_non_opt", "fn main() { let x = 1 ?? 2; }\n", "left operand of ?? must be an optional", ()),
    ("w2_qq_right_incompat_opt", "fn main() { let p: i64? = null; let q: bool? = null; let r = p ?? q; }\n", "right operand of ?? has incompatible type", ()),
    ("w2_qq_non_fixed_non_ref", 'fn main() { var a: u8[>..] = []; var p: u8[>..]? = a; let r = p ?? [1 as u8]; }\n', "right operand of ?? for non-fixed optional", ()),
    ("w2_neg_unsigned_const", "const U: u32 = 1;\nfn main() { let x = -U; }\n", "cannot negate a value of unsigned type", ()),
    ("w2_spread_nonfixed_relref", 'var pool: i64[>..] = [1];\nstruct S { r: i64&<u32 in pool>, s: u8[] }\nfn main() { let s = S { r: pool[0], s: "a" }; let t = S { s: "b", ..s }; }\n', "cannot copy omitted relative-reference field", ()),
    ("w2_callable_bad_ret_resz", "fn id(x: i64) -> i64 { x }\nfn main() { var xs: fn[8](i64) -> i64[>..] = [own_callable<fn[8](i64) -> i64>(id)]; }\n", "a runtime callable needs fixed reference-free results", ()),
    ("w2_fill_exceeds_cap", "fn main() { let a: i64[..2] = [1; 5]; }\n", "exceeds the capacity", ()),
    ("w2_impl_structlit_no_enum", "fn main() { let x = .A { v: 1 }; }\n", "cannot infer enum type for .A", ()),
    ("w2_impl_structlit_missing", "enum E { A { v: i64 } }\nfn main() { let x: E = .Nope { v: 1 }; }\n", "has no variant named Nope", ()),
    ("w2_impl_structlit_nopayload", "enum E { Empty }\nfn main() { let x: E = .Empty {}; }\n", "has no payload", ()),
    ("w2_task_structlit", "type T = task<i64>;\nfn main() { let t = T {}; }\n", "construct a task with an async fn", ()),
    ("w2_spread_wrong_type", "struct A { x: i64 }\nstruct B { x: i64 }\nfn main() { let a = A { x: 1 }; let b = B { ..a }; }\n", "struct update base must have type", ()),
    ("w2_spread_self_relref", "struct S { a: i64, r: S&<u32> }\nfn main() { let s = S { a: 1, r: self }; let t = S { a: 2, ..s }; }\n", "struct update (..base) cannot copy self-relative references", ()),
    ("w2_block_val_typed_notail", "fn main() { let x: i64 = { let a = 1; }; }\n", "block used as a value must end in an expression", ()),
    ("w2_for_relref_no_amp", "struct S { a: i64, r: S&<u32> }\nfn main() { let xs: S[1] = [S { a: 1, r: self }]; for x in xs { print(x.a); } }\n", "elements containing relative references require", ()),
    ("w2_reusable_non_grow", "fn main() { reusable var xs: i64[2] = [1, 2]; }\n", "applies to grow-only arrays of fixed-size", ()),
    ("w2_destruct_non_struct", "fn main() { let { a } = 1; }\n", "struct destructuring requires a struct value", ()),
    ("w2_destruct_root", "root struct R { xs: i64[>..] }\nfn main() { var r = R { xs: [1] }; let { xs } = r; }\n", "root owner structs cannot be destructured", ()),
    ("w2_destruct_closure", "fn main() { let a = 1; let c = fn[a: i64]() -> i64 { a }; let { x } = c; }\n", "closure, callable, and task structs cannot be destructured", ()),
    ("w2_destruct_opt_ref", "struct S { a: i64 }\nfn main() { var s = S { a: 1 }; let p: S? = s; let { a } = p; }\n", "optional", ()),
    ("w2_destruct_temp_nonfixed", 'struct S { a: u8[] }\nfn mk() -> S { S { "hi" } }\nfn main() { let { a } = mk(); }\n', "destructuring non-fixed field", ()),
    ("w2_multi_init_mismatch", "fn main() { let a, b = 1, 2, 3; }\n", "2 name(s) with 3 initializer(s)", ()),
    ("w2_zero_size_field", "struct S { z: i64[0] }\nfn main() { let s = S { z: [] }; }\n", "cannot be", ()),
    ("w2_nonfinal_resz_field", "struct S { a: i64[>..], b: i64 }\nfn main() {}\n", "must be the final field", ()),
    ("w2_resz_pad_after", "struct S { a: i64[>..], pad }\nfn main() {}\n", "with no pad after it", ()),
    ("w2_closure_nonfixed_cap", 'fn main() { let s: u8[] = "hi"; let c = fn[s: u8[]]() -> i64 { s.len }; c(); }\n', "must have a fixed-size type", ()),
    ("w2_task_frame_nonfixed", 'async fn f(s: u8[]) -> i64 { s.len }\nfn main() { f("hi").join(); }\n', "needs a fixed-size type without references", ()),
    ("w2_imagesafe_callable", "type C = fn[8](i64) -> i64;\nfn id(x: i64) -> i64 { x }\nfn main() { var xs: C[>..] = [own_callable<C>(id)]; let b = xs.to_bytes(); }\n", "runtime callables hold code addresses", ()),
    ("w2_imagesafe_root", "root struct R { xs: i64[>..] }\nfn main() { var r = R { xs: [1] }; let b = bytes_of(r); }\n", "bytes_of", ()),
    ("w2_default_owned", "struct H { fd: u64 }\nfn main() { let h = default<own H>(); }\n", "an owned resource must come from an owning producer", ()),
    ("w2_default_closure", "fn mk<T>(x: T) -> T { default<T>() }\nfn main() { let a = 1; let c = mk(fn[a: i64]() -> i64 { a }); }\n", "a closure requires its capture initializers", ()),
    ("w2_generic_takes_no_tyargs", "fn f<T>(x: T<i64>) {}\nfn main() { f<i64>(1); }\n", "takes no type arguments", ()),
    ("w2_gen_enum_missing_var", "enum E<T> { A { v: T } }\nfn f<T>(x: E<T>.Nope) {}\nfn main() {}\n", "has no variant named Nope", ()),
    ("w2_builtin_no_tyargs", "fn main() { print<i64>(1); }\n", "print takes no type arguments", ()),
    ("w2_builtin_wrong_argc", "fn main() { let x = copy(); }\n", "copy takes 1 argument(s), 0 given", ()),
    ("w2_spawn_wrong_argc", "thread_fn w(a: i64, b: i64) {}\nfn main() { thread_spawn(w, 1); }\n", "worker argument(s)", ()),
    ("w2_append_wrong_slice", "fn main() { var a: i64[>..] = []; var b: u8[2] = [1, 2]; a.append(b); }\n", ".append takes an array or slice of", ()),
    ("w2_self_u8_overflow", "struct Big { a: u8[200], r: Big&<u8> }\nfn main() { let b = Big { a: [0; 200], r: self }; print(b.a[0]); }\n", "does not fit", ("-o", os.devnull)),

    # --- Wave 2B: typecheck_calls.h diagnostic & optional-chain coverage ---
    ("w2b_callable_index_cap", "var pool: i64[>..] = [1];\nfn main() { let i = 0 as u32 in pool; let c = own_callable<fn[8]() -> i64>(fn[i: u32 in pool]() -> i64 { i as i64 }); }\n", "runtime callable captures cannot carry array-bound index types", ()),
    ("w2b_callable_call_block", "fn id(x: i64) -> i64 { x }\nfn main() { let c: fn[8](i64) -> i64 = own_callable(id); c(1) { it }; }\n", "a runtime callable takes its declared parameters", ()),
    ("w2b_own_task_borrowed", "async fn borrows(xs: const i64[:]) -> i64 { xs.len }\nfn main() { let a: i64[2] = [1, 2]; let t = own_task(borrows(a)); t.join(); }\n", "cannot convert a task with borrowed inputs", ()),
    ("w2b_own_task_bad_ret", "async fn g() -> i64 { 1 }\nfn main() { let t = own_task<task<f64>>(g()); t.join(); }\n", "does not match task<f64>", ()),
    ("w2b_task_select_no_tyarg", "async fn g() -> i64 { 1 }\nfn main() { let t = task_select(g(), g()); }\n", "task_select<E> takes one enum result type", ()),
    ("w2b_task_select_var_cnt", "enum E { A, B, C }\nasync fn g() {}\nfn main() { let t = task_select<E>(g(), g()); }\n", "expects 3 task argument(s)", ()),
    ("w2b_optchain_method_nonopt", "struct S { a: i64 }\nfn get(s: S) -> i64 { s.a }\nfn main() { let s = S { a: 1 }; let x = s?.get(); }\n", "?. requires an optional receiver", ()),
    ("w2b_optchain_typaram_type", "struct S { a: i64 }\nfn f<T>(p: S?) { p?.T(); }\nfn main() { var s = S { a: 1 }; f<i64>(s); }\n", "is bound to the type", ()),
    ("w2b_optchain_typaram_fv", "struct S { a: i64 }\nfn f<F>(p: S?) { p?.F(); }\nfn main() { var s = S { a: 1 }; f(s) { x => x }; }\n", "is bound to a function value", ()),
    ("w2b_optchain_property_call", "fn f(p: i64[2]?) { p?.len(); }\nfn main() { var a: i64[2] = [1, 2]; f(a); }\n", "is a property, not a call", ()),
    ("w2b_optchain_unknown_member", "struct S { a: i64 }\nfn f(p: S?) { p?.no_such_m(); }\nfn main() { var s = S { a: 1 }; f(s); }\n", "unknown function or member", ()),
    ("w2b_default_bad_type", 'fn f(x: i64 = "bad") -> i64 { x }\nfn main() { f(); }\n', "the default of parameter x cannot be passed", ()),
    ("w2b_funval_untyped", "fn f(g) {}\nfn id(x: i64) -> i64 { x }\nfn main() { f(id); }\n", "function values bind to generic parameters, not untyped ones", ()),
    ("w2b_infer_arg_null", "fn f(x) {}\nfn main() { f(null); }\n", "cannot infer a type for argument 1", ()),
    ("w2b_infer_default_gen", "fn f<T>(x: T = default<T>()) -> T { x }\nfn main() { f(); }\n", "cannot infer T, which the default of parameter", ()),
    ("w2b_multi_dispatch", "enum E { A, B }\nfn f(a: E.A, b: E) {}\nfn f(a: E.B, b: E) {}\nfn f(a: E, b: E.A) {}\nfn f(a: E, b: E.B) {}\nfn main() { var e1: E = E.A; var e2: E = E.B; f(e1, e2); }\n", "could dispatch on more than one argument", ()),
    ("w2b_missing_recursive_kw", "fn a(n: i64) -> i64 { if n <= 0 { 0 } else { b(n - 1) } }\nfn b(n: i64) -> i64 { a(n) }\nfn main() { a(1); }\n", "recursive call cycle through", ()),
    ("w2b_from_no_enclosing", "fn outer() -> i64 { helper() }\nfn helper() -> i64 { return 1 from outer; }\nfn main() { outer(); helper(); }\n", "requires an enclosing call of outer", ()),
    ("w2b_export_opt_ref", "export fn f(x: i64?) {}\nfn main() {}\n", "only plain references cross", ()),
    ("w2b_export_resz_param", "export fn f(x: u8[>..]) {}\nfn main() {}\n", "cannot cross to C", ()),

    # --- Wave 4A: typecheck_calls.h ---
    ("w4_callable_cap_relref", "var gp: i64[>..] = [1, 2];\nstruct S { a: i64, r: i64&<u32 in gp> }\nfn main() { let s = S { a: 1, r: gp[0] }; let f: fn[32](i64) -> i64 = own_callable(fn[c: S = s](x: i64) -> i64 { c.a + x }); }\n", "relative references", ()),
    ("w4_callable_named_arg", "fn id(x: i64) -> i64 { x }\nfn main() { let f: fn&(i64) -> i64 = borrow_callable(id); f(x: 1); }\n", "named arguments are not supported on runtime callable calls", ()),
    ("w4_call_property_as_fn", "fn main() { let a: i64[2] = [1, 2]; let n = len(a); }\n", "is a property", ()),
    ("w4_own_task_borrowed", "async fn g(x: i64&) -> i64 { await yield_now(); x }\nfn main() { var v: i64 = 1; let t: task<i64> = own_task(g(v)); }\n", "cannot convert a task with borrowed inputs", ()),
    ("w4_own_task_type_mismatch", "async fn g() -> i64 { await yield_now(); 1 }\nfn main() { let t: task<bool> = own_task(g()); }\n", "does not match", ()),
    ("w4_task_join_lt2", "async fn g() -> i64 { await yield_now(); 1 }\nfn main() { task_join(g()); }\n", "requires at least two task arguments", ()),
    ("w4_task_join_borrowed", "async fn g(x: i64&) -> i64 { await yield_now(); x }\nasync fn h() -> i64 { await yield_now(); 2 }\nfn main() { var v: i64 = 1; task_join(g(v), h()); }\n", "cannot combine a task with borrowed inputs", ()),
    ("w4_task_select_varint", "enum Sel { A { v: varint }, B { x: i64 } }\nasync fn gv() -> varint { await yield_now(); 1 }\nasync fn g() -> i64 { await yield_now(); 1 }\nfn main() { let t = task_select<Sel..>(gv(), g()); }\n", "varint", ()),
    ("w4_optchain_nonfixed_ret", "struct S { x: i64 }\nfn mk(s: S&) -> u8[>..] { var b: u8[>..] = []; b }\nfn main() { var s = S { x: 1 }; var ps: S? = s; ps?.mk(); }\n", "non-fixed value is not", ()),
    ("w4_default_param_bad_type", "fn f(x: i64 = \"bad\") -> i64 { x }\nfn main() { f(); }\n", "cannot be passed as", ()),
    ("w4_implicit_enum_ambig", "enum E1 { A, B }\nenum E2 { A, C }\nfn f(x: E1) {}\nfn f(x: E2) {}\nfn main() { f(.A); }\n", "ambiguous implicit enum variant", ()),
    ("w4_case_fns_disagree", "enum E { A, B }\nfn f(a: E.A) -> i64 { 1 }\nfn f(b: E.B) -> bool { true }\nfn main() { var e: E = E.A; f(e); }\n", "case functions of", ()),
    ("w4_export_closure", "export fn f(g: fn[8](i64) -> i64) {}\nfn main() {}\n", "cannot cross to C", ()),
    ("w4_export_nested_ref", "struct S { r: i64& }\nexport fn f(s: S&) {}\nfn main() {}\n", "cannot cross to C", ()),
    ("w4_export_nested", "fn outer() { export fn inner() {} }\nfn main() { outer(); }\n", "must be declared at top level", ()),
    ("w4_export_k_prefix", "export \"k_reserved\" fn f() {}\nfn main() {}\n", "reserved for K internals", ()),
    ("w4_export_generic", "export fn f<T>(x: T) -> T { x }\nfn main() {}\n", "cannot be generic", ()),
    ("w4_export_untyped", "export fn f(x) -> i64 { 1 }\nfn main() {}\n", "needs a type", ()),
    ("w4_export_bad_ret", "export fn f() -> u8[>..] { var b: u8[>..] = []; b }\nfn main() {}\n", "cannot return", ()),
    ("w4_borrow_non_handle", "fn f(borrow x: i64) {}\nfn main() { f(1); }\n", "borrow requires a fixed-size C-compatible handle record", ()),
    ("w4_async_cleanup_resize_global", "struct H { token: u64 }\nextern fn acq() -> own H;\nextern fn rel(h: own H);\nvar g_a: i64[>..] = [];\nasync fn bad(h: own H) -> i64 {\n    defer { rel(h); g_a.push(1); }\n    await yield_now();\n    return 1;\n}\nfn main() { bad(acq()).join(); }\n", "async parameter cleanup cannot resize external K storage", ()),
    ("w4_ret_valueless", "fn v() {}\nfn f() { return v(); }\nfn main() { f(); }\n", "cannot return a valueless expression", ()),
    ("w4_ret_ref_param_root", "struct S { x: i64 }\nfn f(s: S) -> i64& { return s.x; }\nfn main() { let s = S { x: 1 }; f(s); }\n", "returning a reference", ()),
    ("w4_block_arg_not_one_fn", "fn apply<F>(f: F) -> i64 { f(1) }\nfn main() { apply(123); }\n", "", ()),
    ("w4_block_arg_uninferable", "fn apply<F>(x, f: F) { f(x); }\nfn main() { apply(null, fn(a) { a }); }\n", "", ()),

    # --- Wave 4A: typecheck_builtins.h ---
    ("w4_move_from_var", "struct V { s: u8[] }\nfn mv(a: V[:], b: V[:]) { a.move_from(b); }\nfn main() { var x: V[>..] = []; mv(x[..], x[..]); }\n", "", ()),
    ("w4_free_slice_wrong_type", "fn main() { reusable[] var p: i64[>..] = []; let b: u8[2] = [1, 2]; p.free_slice(b[..]); }\n", "takes a slice of", ()),
    ("w4_append_non_writable", "fn bad(a: const u8[>..]&) { append(a, \"hi\"); }\nfn main() { var a: u8[>..] = []; bad(a); }\n", "cannot .append through a non-writable value", ()),
    ("w4_extern_ret_nested_ref", "extern fn get_arr() -> i64[>..]&;\nfn main() { let r .= get_arr(); r = [1]; }\n", "nested references and slices do not cross", ()),
    ("w4_shrink_unknown_ref", "fn shrink_it(a: i64[>..<]&, b: i64[>..<]&, c: bool) { let r .= if c { a } else { b }; r.clear(); }\nfn main() { var x: i64[>..<] = [1]; var y: i64[>..<] = [2]; shrink_it(x, y, true); }\n", "", ()),
    ("w4_live_shrink_for_seq", "fn main() { var a: i64[>..<] = [1, 2, 3]; for x in a[..] { a.pop(); print(x); } }\n", "iterates a[..]", ()),

    # --- Wave 4A: typecheck_exprs.h ---
    ("w4_cmp_cant_compare", "fn a() {}\nfn b() {}\nfn main() { let ok = a() == b(); }\n", "cannot be compared", ()),
    ("w4_const_does_not_fit", "fn main() { let a: u8 = ~300; print(a); }\n", "does not fit", ()),
    ("w4_const_neg_overflow", "const U: u64 = 9223372036854775808;\nfn main() { var a: i64[-U] = []; }\n", "too large for i64", ()),
    ("w4_const_signed_overflow", "fn main() { var a: i64[9223372036854775807 + 1] = []; }\n", "signed overflow in constant expression", ()),

    # --- Wave 4A: typecheck_ownership.h ---
    ("w4_own_destruct", "struct H { token: u64 }\nextern fn acq() -> own H;\nextern fn rel(h: own H);\nfn main() { let h = acq(); let { token } = h; rel(h); }\n", "owned", ()),
    ("w4_own_unused_expr", "struct H { token: u64 }\nextern fn acq() -> own H;\nextern fn rel(h: own H);\nfn main() { acq(); }\n", "an owned value must be moved or passed to a foreign borrow", ()),
    ("w4_own_multi_ret", "struct H { token: u64 }\nextern fn acq() -> own H;\nextern fn rel(h: own H);\nfn mk() -> own H, i64 { return acq(), 1; }\nfn main() { let h = acq(); rel(h); }\n", "return an owned value as the sole result", ()),
    ("w4_pure_mut_field", "struct S { x: i64 }\nvar g_s: S = S { x: 1 };\npure fn bad() { g_s.x = 2; }\nfn main() { bad(); }\n", "pure fn cannot mutate global variable", ()),
    ("w4_pure_mut_index", "var g_arr: i64[2] = [1, 2];\npure fn bad() { g_arr[0] = 3; }\nfn main() { bad(); }\n", "pure fn cannot mutate global variable", ()),
    ("w4_pure_async_and_callable", "async fn g() -> i64 { await yield_now(); 1 }\nfn id(x: i64) -> i64 { x }\npure fn bad(f: fn&(i64) -> i64) -> i64 { f(1); g().join() }\nfn main() { let cb: fn&(i64) -> i64 = borrow_callable(id); bad(cb); }\n", "pure fn cannot", ()),
    ("w4_pure_dispatch_impure", "enum E { A, B }\nfn act(a: E.A) -> i64 { print(1); 1 }\nfn act(b: E.B) -> i64 { 2 }\npure fn bad(e: E) -> i64 { act(e) }\nfn main() { var e: E = E.A; bad(e); }\n", "pure fn cannot dispatch to impure function", ()),
    ("w4_pure_fmt_impure", "struct S { x: i64 }\nfn format(out: u8[>..]&, s: S) { print(s.x); }\npure fn bad(s: S) -> u8[>..] { str(s) }\nfn main() { bad(S { x: 1 }); }\n", "pure fn cannot call impure render function", ()),
    ("w4_pure_own_param", "struct H { token: u64 }\nextern fn acq() -> own H;\nextern fn rel(h: own H);\npure fn bad(h: own H) { rel(h); }\nfn main() { bad(acq()); }\n", "cannot take an owned resource", ()),

    # --- Wave 4A: parser.h & resolve.h ---
    ("w4_parser_extern_checkfree_pure", "extern \"abs\" checkfree pure fn my_abs(x: i64) -> i64;\nfn main() {}\n", "extern fn cannot be checkfree", ()),
    ("w4_parser_variants_two", "struct S { x: i64 }\nfn main() { const for <v> in variants<S, S> {} }\n", "variants requires exactly one type", ()),
    ("w4_parser_defer_bad_tok", "fn main() { defer fn f() {}; }\n", "takes a statement or a block", ()),
    ("w4_resolve_alias_already_varmode", "enum E { A, B }\ntype AE = E..;\nfn f(x: AE..) {}\nfn main() {}\n", "type is already variable-mode", ()),
    ("w4_resolve_alias_varmode_nonadt", "type AI = i64;\nfn f(x: AI..) {}\nfn main() {}\n", "variable mode (..) requires an ADT type", ()),
    ("w4_resolve_unknown_variant", "fn f(x: NoSuchAdt99.Var) {}\nfn main() {}\n", "variant type of non-ADT type", ()),

    # --- Wave 4A: typecheck_flow.h / typecheck_types.h / typecheck_nodes.h ---
    ("w4_match_nonconst_pat", "const F: f64 = 1.0;\nfn main() { var x = 1; match x { F => print(1), _ => print(0) }; }\n", "constant integer expression expected", ()),
    ("w4_for_nonint_range", "fn main() { for i in 1.0 { print(i); } }\n", "cannot iterate", ()),
    ("w4_break_mix_valued", "fn main() { let x = loop { if true { break 1; } break; }; print(x); }\n", "mixes valueless and valued breaks", ()),
    ("w4_bind_varint_by_ref", "struct S { v: varint }\nfn main() { var s = S { v: 1 }; let { v } .= s; print(v); }\n", "cannot bind varint field", ()),
    ("w4_assign_varint_relref", "struct S { x: i64, r: S&<varint>? }\nfn main() { var s = S { x: 1, r: null }; s.r .= null; }\n", "varint-width relative references are written only at construction", ()),
    ("w4_assign_varint_field", "struct S { v: varint }\nfn main() { var s = S { v: 1 }; s.v = 2; }\n", "varint fields are written only at construction", ()),
    ("w4_root_copy_err", "root struct R { a: i64[>..] }\nfn main() { var r = R { a: [1] }; let r2 = copy(r); }\n", "root owners cannot be copied", ()),
    ("w4_root_to_bytes", "root struct R { a: i64[>..] }\nfn main() { var raw: u8[8] = [0; 8]; let r = from_bytes<R[>..]>(raw); }\n", "", ()),
    ("w4_spread_opt_ref", "struct S { a: i64, b: i64 }\nfn main() { var s = S { a: 1, b: 2 }; var ps: S? = s; let s2 = S { a: 9, ..ps }; }\n", "optional", ()),
    ("w4_dot_missing_member", "fn main() { let x: i64[2] = [1, 2]; print(x.cap); }\n", "is not available on", ()),
    ("w4_as_non_numeric", "struct S { x: i64 }\nfn main() { let x = 1 as S; }\n", "as can only convert between numeric types", ()),
    ("w4_field_decor_bad_scope", "decorator fdec(field) { const let n = field_name; }\nfn main() { let x = field_name; }\n", "", ()),
    ("w4_const_conv_unsup", "const X: i64 = 1;\nfn main() { const let s: bool = \"abc\"; }\n", "", ()),

    # --- Wave 4A: typecheck_task_liveness.h ---
    ("w4_task_place_resz_await", "async fn g() -> i64 { await yield_now(); 1 }\nasync fn bad() { var a: i64[>..] = [1]; a[0] = await g(); }\nfn main() { bad().join(); }\n", "an indexed or field location across await needs named fixed storage or a stable slice", ()),
    ("w4_task_lit_nonfixed_await", "struct S { a: i64[>..] }\nasync fn g() -> i64[>..] { await yield_now(); var b: i64[>..] = [1]; b }\nasync fn bad() { let s = S { a: await g() }; print(s.a.len); }\nfn main() { bad().join(); }\n", "a suspended literal initializer needs a fixed-size type without references", ()),
    ("w4_task_await_bad_pos", "async fn g() -> i64[2] { await yield_now(); [1, 2] }\nasync fn bad() { print((await g())[0..1].len); }\nfn main() { bad().join(); }\n", "await is not supported in this expression position", ()),

    # --- Wave 4A: codegen error paths (need -o os.devnull) ---
    ("w4_cg_cmp_resz_struct", "struct R { a: i64, b: i64[>..] }\nfn main() { var x = R { a: 1, b: [1] }; var y = R { a: 1, b: [1] }; print(x == y); }\n", "comparing resizable structs is unsupported", ("-o", os.devnull)),
    ("w4_cg_copy_var_prefix_rz", "struct VR { v: varint, b: i64[>..] }\nfn dup(x: VR&) -> VR { copy(x) }\nfn main() { var x = VR { v: 1, b: [2] }; let y = dup(x); print(y.b.len); }\n", "copying this resizable value is unsupported", ("-o", os.devnull)),
    ("w4_cg_ref_nested_resz", "struct VR { v: varint, b: i64[>..] }\nfn main() { var x = VR { v: 1, b: [2] }; let r .= x.b; print(r.len); }\n", "nested in a variable-size prefix", ("-o", os.devnull)),
    ("w4_cg_optchain_nested_resz", "struct VR { v: varint, b: i64[>..] }\nfn main() { var x = VR { v: 1, b: [2] }; var px: VR? = x; let r = px?.b; print(r != null); }\n", "nested in a variable-size prefix", ("-o", os.devnull)),
    ("w5_cg_destruct_nested_resz", "struct VR { v: varint, b: i64[>..] }\nfn main() { var x = VR { v: 1, b: [2] }; let xr .= x; let { b } = xr; print(b.len); }\n", "nested in a variable-size prefix", ("-o", os.devnull)),
    ("w4_cg_self_pool_relref", "var gp: i64[>..] = [1, 2];\nstruct Bad { r: Bad&<u32 in gp> }\nfn main() { let b = Bad { r: self }; }\n", "", ("-o", os.devnull)),

    # --- Wave 5A: high-yield typecheck_calls / builtins / exprs / ownership / parser / flow ---
    ("w5_await_in_nested_fn", "async fn outer() -> i64 { fn inner() -> i64 { await yield_now(); 1 } inner() }\nfn main() { outer().join(); }\n", "await", ()),
    ("w5_own_task_erased_mismatch", "async fn g() -> i64 { await yield_now(); 1 }\nfn main() { let t: task<i64> = own_task(g()); let t2 = own_task<task<bool>>(t); }\n", "expected task<bool>, got task<i64>", ()),
    ("w5_task_select_wrong_variants", "enum Sel { A { x: i64 }, B { y: i64 }, C { z: i64 } }\nasync fn g() -> i64 { await yield_now(); 1 }\nfn main() { let t = task_select<Sel>(g(), g()); }\n", "variants", ()),
    ("w5_default_param_gen_bad", "fn f<T>(x: T = \"bad\") -> T { x }\nfn main() { f<i64>(); }\n", "cannot be passed as", ()),
    ("w5_return_from_wrong_arity", "fn outer() -> i64, i64 {\n    fn inner() { return 1 from outer; }\n    inner();\n    return 1, 2;\n}\nfn main() { outer(); }\n", "", ()),
    ("w5_extern_block_untyped", "extern \"C\" { fn c_bad(x) -> i64; }\nfn main() { c_bad(1); }\n", "needs a type", ()),
    ("w5_export_overload_ambig", "export fn dup(x: i64) -> i64 { x }\nexport fn dup(x: i32) -> i32 { x }\nfn main() {}\n", "", ()),
    ("w5_errdefer_borrow_no_rel", "struct H { token: u64 }\nextern fn acq() -> own H;\nextern fn rel(h: own H);\nextern fn peek(borrow h: H) -> i64;\nfn f() -> i64 {\n    let h = acq();\n    errdefer { peek(h); }\n    rel(h);\n    1\n}\nfn main() { f(); }\n", "errdefer borrows h without taking responsibility for its release", ()),
    ("w5_const_neg_unsigned", "const U: u64 = 5;\nfn main() { var a: i64[-U] = []; }\n", "cannot negate a value of unsigned type", ()),
    ("w5_const_neg_i64_min", "const M: i64 = -9223372036854775807 - 1;\nfn main() { var a: i64[-M] = []; }\n", "signed overflow in constant expression", ()),
    ("w5_extern_fmt_const_err", "struct S { x: i64 }\nextern fn format(out: u8[>..]&, s: S&);\nfn main() { let s: const S = S { x: 1 }; print(s); }\n", "extern format hook needs a writable value or a const parameter", ()),
    ("w5_global_shrink_bound_err", "struct Box { a: i64[>..<] }\nvar g_box: Box = Box { a: [1, 2] };\nvar g_ref: i64? = null;\nfn do_clear(a: i64[>..<]&) { a.clear(); }\nfn main() { g_ref .= g_box.a[0]; do_clear(g_box.a); print(g_ref ?? 0); }\n", "g_ref", ()),
    ("w5_non_adt_variant_lit", "fn mk<T>() { let x = T.A { v: 1 }; }\nfn main() { mk<i64>(); }\n", "variant type of non-ADT type", ()),
    ("w5_array_infer_from_void", "fn v() {}\nfn main() { var a: _[>..] = [v()]; }\n", "", ()),
    ("w5_pure_outarg_global", "var g_buf: u8[>..] = [];\npure fn bad() { format(g_buf, 1); }\nfn main() { bad(); }\n", "pure fn cannot mutate", ()),
    ("w5_pure_unary_write", "var g_arr: i64[2] = [1, 2];\nfn get_g() -> i64[2]& { g_arr }\npure fn bad() { get_g()[0] = 2; }\nfn main() { bad(); }\n", "pure fn cannot mutate external state", ()),
    ("w5_parser_extern_block_bad", "deprecated extern \"abs\" checkfree pure fn c_abs_bad(x: i32) -> i32;\nfn main() {}\n", "extern fn cannot be checkfree", ()),
    # Wave 6: targeted typecheck_calls, typecheck_builtins, typecheck_ownership, typecheck_exprs,
    # typecheck_flow, typecheck_types, typecheck_nodes, typecheck_task_liveness, typecheck_expansion,
    # typecheck_decorators, typecheck, parser, resolve, codegen_task_flow
    ("w6_await_in_nested_fn", "async fn a() -> i64 { fn inner() { await yield_now(); } inner(); 1 }\nfn main() { a().join(); }\n", "await", ()),
    ("w6_own_task_borrowed_input", "async fn b(x: i64&) -> i64 { await yield_now(); x }\nfn main() { var v: i64 = 1; let t: task<i64> = own_task(b(v)); t.join(); }\n", "borrowed inputs", ()),
    ("w6_task_select_ref_enum", "enum BadSel { A { p: i64& }, B { n: i64 } }\nasync fn g() -> i64 { await yield_now(); 1 }\nfn main() { let t = task_select<BadSel>(g(), g()); }\n", "must not contain references", ()),
    ("w6_task_join_borrowed_input", "async fn b(x: i64&) -> i64 { await yield_now(); x }\nasync fn g() -> i64 { await yield_now(); 1 }\nfn main() { var v: i64 = 1; let t = task_join(b(v), g()); t.join(); }\n", "cannot combine a task with borrowed inputs", ()),
    ("w6_task_select_varint_payload", "enum ViSel { A { v: varint }, B { n: i64 } }\nasync fn g() -> i64 { await yield_now(); 1 }\nfn main() { let t = task_select<ViSel..>(g(), g()); }\n", "varint", ()),
    ("w6_mut_task_input_global", "var ga: i64[>..] = [1];\nasync fn push_a(a: i64[>..]&) -> i64 { await yield_now(); a.push(2); a.len }\nfn main() { print(push_a(ga).join()); }\n", "needs its own local array owner", ()),
    ("w6_scoped_forward_task_input", "async fn leaf(a: i64[>..]&) -> i64 { await yield_now(); a.push(1); a.len }\nasync fn mid(a: i64[>..]&) -> i64 { task_scope(leaf(a)) { s => s.join(0) } }\nfn main() { var a: i64[>..] = [1]; print(mid(a).join()); }\n", "forward a writable task input", ()),
    ("w6_task_scope_wait_for_bad", "async fn g() -> i64 { await yield_now(); 1 }\nfn main() { task_scope(g()) { s => s.wait_for(1.5); s.join(0); } }\n", "i64", ()),
    ("w6_optchain_closure_invoke", "fn main() { let f = fn(x: i64) -> i64 { x }; var pf: (fn(i64) -> i64)? = f; pf?.(1); }\n", "", ()),
    ("w6_optchain_task_join", "async fn g() -> i64 { await yield_now(); 1 }\nfn take_opt_t(pt: task<i64>?) { pt?.join(); }\nfn main() { take_opt_t(null); }\n", "owned values", ()),
    ("w6_named_arg_default_mismatch", "fn f<T>(a: T, b: T = 0) -> T { a }\nfn main() { f(a: \"hi\"); }\n", "cannot be passed as", ()),
    ("w6_call_unknown_param_type", "struct Broken { x: NoSuchTypeXYZ }\nfn f(a: Broken) {}\nfn main() { f(1); }\n", "NoSuchTypeXYZ", ()),
    ("w6_dispatch_ret_mismatch", "enum DE { A { x: i64 }, B { y: i64 } }\nfn h(a: DE.A) -> i64 { a.x }\nfn h(b: DE.B) -> i64, i64 { return b.y, 1; }\nfn main() { let e: DE = DE.A { x: 1 }; print(h(e)); }\n", "case functions of h", ()),
    ("w6_extern_closure_param", "fn main() { let f = fn(x: i64) -> i64 { x }; }\nextern fn bad_cb(f: fn(i64) -> i64);\n", "", ()),
    ("w6_export_thread_fn", "export thread_fn tf() {}\nfn main() {}\n", "", ()),
    ("w6_export_str_builder_param", "export fn es(s: u8[>..]&) -> i64 { s.len }\nfn main() {}\n", "reusable pool", ()),
    ("w6_ret_valueless_tail", "fn f() -> i64 { let x = 1; }\nfn main() { f(); }\n", "without returning value", ()),
    ("w6_ret_valueless_stmt", "fn v() {}\nfn f() { return v(); }\nfn main() { f(); }\n", "cannot return a valueless expression", ()),
    ("w6_block_arg_void", "fn v() {}\nfn run_blk<F>() { F(v()); }\nfn main() { run_blk() { x => 1 }; }\n", "cannot infer a type for this argument", ()),
    ("w6_block_selfrel_resize_fill", "struct SR { a: i64, p: SR&<u32>? }\nfn do_rz<F>(a: SR[>..]&) { a.resize(2, F()); }\nfn main() { var a: SR[>..] = [SR { a: 0, p: null }]; do_rz(a) { SR { a: 1, p: a[0] } }; }\n", "resize fill value", ()),
    ("w6_own_discard_err", "struct H { token: u64 }\nextern fn acq() -> own H;\nfn main() { let { token } = acq(); print(token); }\n", "an owned value must be moved", ()),
    ("w6_own_struct_lit_err", "struct H { token: u64 }\nextern fn rel(h: own H);\nfn main() { let h: own H = H { token: 1 }; rel(h); }\n", "expected a value of type own H", ()),
    ("w6_own_scoped_claimed_by_defer", "struct H { token: u64 }\nextern fn acq() -> own H;\nextern fn rel(h: own H);\nasync fn mk() -> own H { await yield_now(); acq() }\nfn main() { task_scope(mk()) { s => defer { let h = s.join(0); rel(h); } let h2 = s.join(0); rel(h2); } }\n", "already", ()),
    ("w6_own_task_box_discard", "async fn g() -> i64 { await yield_now(); 1 }\nfn take_t(t: task<i64>) { t.cancel(); }\nfn main() { let t = g(); defer { t.join(); } let e: task<i64> = t; take_t(e); }\n", "already claimed by defer", ()),
    ("w6_pure_mut_ref_param", "pure fn bad(x: i64&) { x = 2; }\nfn main() { var a: i64 = 1; bad(a); }\n", "pure fn", ()),
    ("w6_pure_async_task", "async fn g() -> i64 { await yield_now(); 1 }\npure fn bad() -> i64 { let t = own_task(g()); t.cancel(); 0 }\nfn main() { bad(); }\n", "pure fn cannot start or await async tasks", ()),
    ("w6_pure_to_bytes_out", "var g_out: u8[>..] = [];\npure fn bad() { var src: i64[2] = [1, 2]; to_bytes(src, g_out); }\nfn main() { bad(); }\n", "pure fn cannot mutate", ()),
    ("w6_empty_arr_fixed_mismatch", "fn take2(x: i64[2]) {}\nfn main() { take2([]); }\n", "", ()),
    ("w6_const_overflow_type", "const B: u8 = 300;\nfn main() { print(B); }\n", "does not fit", ()),
    ("w6_const_signed_overflow", "fn main() { var a: i64[9223372036854775807 + 1] = []; }\n", "signed overflow in constant expression", ()),
    ("w6_to_bytes_nonwritable", "fn main() { var src: i64[2] = [1, 2]; let out: const u8[>..] = []; to_bytes(src, out); }\n", "cannot append through a non-writable value", ()),
    ("w6_global_shrink_via_bound", "struct H { p: i64[>..<]& }\nvar ga: i64[>..<] = [1, 2];\nvar gp: i64? = null;\nvar gh: H = H { p: ga };\nfn main() { gp .= ga[0]; gh.p.clear(); print(gp ?? 0); }\n", "gp", ()),
    ("w6_shrink_during_for_loop", "fn main() {\n    var a: i64[>..<] = [1, 2, 3];\n    for x in a[..] { a.clear(); print(x); }\n}\n", "for loop", ()),
    ("w6_rebuild_selfrel_with_await", "struct SRL { a: i64[..4], p: SRL&<u32> }\nasync fn f() -> i64 {\n    var s = SRL { a: [1], p: self };\n    s = SRL { a: [await yield_now(1)], p: self };\n    s.a.len\n}\nfn main() { print(f().join()); }\n", "cannot suspend while rebuilding", ()),
    ("w6_root_tempcopy_if", "root struct R { a: i64[>..] }\nfn main() { let r3 = if true { R { a: [1] } } else { R { a: [2] } }; }\n", "root owner", ()),
    ("w6_root_copy_let", "root struct R { a: i64[>..] }\nfn main() { var r1 = R { a: [1] }; let r2 = copy(r1); }\n", "root owners cannot be copied", ()),
    ("w6_for_bound_nonint", "fn main() { for i in 0..1.5 { print(i); } }\n", "integer", ()),
    ("w6_assign_void_rhs", "fn v() {}\nfn main() { var x: i64 = 1; x = v(); }\n", "void", ()),
    ("w6_assign_varint_relref", "var gp: i64[>..] = [1, 2];\nstruct VR { p: i64&<varint in gp> }\nfn main() { var s = VR { p: gp[0] }; s.p = gp[1]; }\n", "varint-width relative references are written only at construction", ()),
    ("w6_assign_varint_field", "struct VF { v: varint }\nfn main() { var s = VF { v: 1 }; s.v = 2; }\n", "varint fields are written only at construction", ()),
    ("w6_compound_assign_varint", "struct VF { v: varint }\nfn main() { var s = VF { v: 1 }; s.v += 1; }\n", "varint fields are written only at construction", ()),
    ("w6_pending_push_null", "fn main() { var a = []; a.push(null); }\n", "cannot infer the element type", ()),
    ("w6_pending_append_empty", "fn main() { var a = []; a.append([]); }\n", "cannot infer the element type", ()),
    ("w6_struct_spread_opt_ref", "struct B<T> { x: T, y: i64 }\nfn main() { var b = B { x: 1, y: 2 }; var ob: B<i64>? = b; let c = B { x: 3, ..ob }; }\n", "optional", ()),
    ("w6_task_frame_nonfixed_live", "struct ViS { v: varint }\nasync fn f(x: ViS) -> i64 { await yield_now(); x.v }\nfn main() { let v = ViS { v: 1 }; print(f(v).join()); }\n", "", ()),
    ("w6_const_conv_unsupported", "const X: i64 = \"a\" as i64;\nfn main() { print(X); }\n", "", ()),
    ("w6_const_flt_bad_init", "const F: f64 = \"bad\";\nfn main() { print(F); }\n", "f64", ()),
    ("w6_resolve_struct_dot_variant", "struct S { x: i64 }\nfn main() { let a: S.V = 1; }\n", "S.V", ()),
    ("w6_parser_pure_unterm", "pure \"unterm\nfn main() {}\n", "", ()),
    ("w6_parser_deprecated_unterm", "deprecated \"unterm\nfn main() {}\n", "", ()),
    ("w6_parser_using_unterm", "fn main() { using ( \"unterm }\n", "", ()),
    ("w6_parser_defer_errdefer", "fn main() { defer errdefer print(1); }\n", "takes a statement or a block", ()),
    ("w6_parser_decorator_struct", "fn @d(next) { next() }\n@d\nstruct S { x: i64 }\nfn main() {}\n", "", ()),
    ("w6_cg_task_huge_param", "struct Big { a: u8[70000] }\nasync fn f(b: Big) -> i64 { await yield_now(); b.a[0] as i64 }\nfn main() { let b = default<Big>(); print(f(b).join()); }\n", "exceeds native poll storage limit", ("-o", "huge_p.c")),
    ("w6_cg_task_huge_ret", "struct Big { a: u8[70000] }\nasync fn f() -> Big { await yield_now(); default<Big>() }\nfn main() { let b = f().join(); print(b.a[0]); }\n", "exceeds native poll storage limit", ("-o", "huge_r.c")),
    ("w6_cg_task_huge_local", "struct Big { a: u8[70000] }\nasync fn f() -> i64 { let b = default<Big>(); await yield_now(); b.a[0] as i64 }\nfn main() { print(f().join()); }\n", "exceed native poll storage limit", ("-o", "huge_l.c")),
    ("w6_cg_task_huge_await_res", "struct Big { a: u8[70000] }\nasync fn f() -> i64 { let b = await yield_now(default<Big>()); b.a[0] as i64 }\nfn main() { print(f().join()); }\n", "exceed native poll storage limit", ("-o", "huge_a.c")),
    ("w6_async_defer_global_rebind", "var g_i: i64 = 1;\nvar g_o: i64? = g_i;\nasync fn f() -> i64 { defer { g_o .= null; } await yield_now(); 1 }\nfn main() { print(f().join()); }\n", "defer across await cannot", ()),
    ("w6_broken_enum_ref", "enum BadE { A { x: NoSuchT } }\nfn main() { let e: BadE = BadE.A { x: 1 }; }\n", "NoSuchT", ()),
    ("w6_field_dec_bad_scope", "fn main() { const if has_field<i64> { print(1); } }\n", "", ()),
    # Wave 7: remaining high-yield S1 clusters
    ("w7_global_shrink_inexact_bound", "struct H7 { p: i64[>..<]& }\nvar ga7: i64[>..<] = [1, 2];\nvar gb7: i64[>..<] = [3, 4];\nvar gp7: i64? = null;\nfn do_clr7(a: i64[>..<]&) { a.clear(); }\nfn main() { var flg = true; let r .= if flg { ga7 } else { gb7 }; gp7 .= ga7[0]; do_clr7(r); print(gp7 ?? 0); }\n", "gp7", ()),
    ("w7_shrink_after_kill_overloaded_nested", "struct Box7 { p: i64? }\nfn apply7<F>(x: i64) -> i64 { F(x) }\nfn main() {\n    var a: i64[>..<] = [1, 2];\n    var b = Box7 { p: a[0] };\n    fn ov(x: i64) -> i64 { b.p .= a[0]; x }\n    fn ov(x: f64) -> f64 { x }\n    b.p .= null;\n    let k = apply7<ov>(1);\n    a.clear();\n    print(k, b.p ?? 0);\n}\n", "", ()),
    # Wave 8: ownership, calls, exprs, flow, builtins, types, parser, codegen errors
    ("w8_own_not_moved", "struct OwnH8 { raw: i64 }\nextern fn make_own8() -> own OwnH8;\nextern fn drop_own8(h: own OwnH8);\nfn main() { let { raw } = make_own8(); print(raw); }\n", "an owned value must be moved", ()),
    ("w8_own_destruct", "struct OwnH8 { raw: i64 }\nextern fn make_own8() -> own OwnH8;\nextern fn drop_own8(h: own OwnH8);\nfn main() { let h = make_own8(); let { raw } = h; drop_own8(h); print(raw); }\n", "an owned value", ()),
    ("w8_own_scoped_task_double_defer", "struct OwnH8 { raw: i64 }\nextern fn make_own8() -> own OwnH8;\nextern fn drop_own8(h: own OwnH8);\nasync fn prod8() -> own OwnH8 { await yield_now(); make_own8() }\nasync fn driver8() {\n    task_scope(prod8()) { s =>\n        defer drop_own8(s.join(0));\n        let h = s.join(0);\n        drop_own8(h);\n    };\n}\nfn main() { driver8().join(); }\n", "already", ()),
    ("w8_own_task_multi_ret", "struct OwnH8 { raw: i64 }\nfn f(t: task<own OwnH8, i64>) {}\nfn main() {}\n", "sole result", ()),
    ("w8_pure_fn_mutate_ref_param", "pure fn mutp8(x: const i64&) { x = 1; }\nfn main() { var a = 0; mutp8(a); }\n", "", ()),
    ("w8_await_in_defer", "async fn bad_def8() -> i64 { defer { let _ = await yield_now(); } 1 }\nfn main() { print(bad_def8().join()); }\n", "await", ()),
    ("w8_task_erased_borrowed", "async fn rd8(a: const i64[:]) -> i64 { await yield_now(); a[0] }\nfn main() { let a: i64[2] = [1, 2]; let t: task<i64> = rd8(a[..]); print(t.join()); }\n", "borrowed inputs", ()),
    ("w8_task_join_borrowed", "async fn rd8(a: const i64[:]) -> i64 { await yield_now(); a[0] }\nasync fn ok8() -> i64 { await yield_now(); 1 }\nfn main() { let a: i64[2] = [1, 2]; let x, y = task_join(rd8(a[..]), ok8()).join(); print(x, y); }\n", "borrowed inputs", ()),
    ("w8_task_select_varint", "enum SelV8 { A { v: varint }, B { n: i64 } }\nasync fn ta8() -> i64 { await yield_now(); 1 }\nasync fn tb8() -> i64 { await yield_now(); 2 }\nfn main() { let _ = task_select<SelV8..>(ta8(), tb8()).join(); }\n", "varint", ()),
    ("w8_scope_wait_for_bad_type", "async fn t8() -> i64 { await yield_now(); 1 }\nfn main() { task_scope(t8()) { s => s.wait_for(true); }; }\n", "i64", ()),
    ("w8_optchain_closure", "fn f8(x: i64) -> i64 { x }\nfn main() { var cb: fn[8](i64) -> i64 = own_callable(f8); var p: fn[8](i64) -> i64? = cb; let _ = p?.(1); }\n", "", ()),
    ("w8_optchain_task_join", "async fn t8() -> i64 { await yield_now(); 1 }\nfn opt_j8<T>(p: T?) { let _ = p?.join(); }\nfn main() { var tk = t8(); opt_j8(tk); }\n", "owned values", ()),
    ("w8_generic_default_undecided", "fn gd8<T>(x: i64, y: T = 0) -> i64 { x }\nfn main() { print(gd8(1)); }\n", "does not decide", ()),
    ("w8_case_fn_disagree_param", "enum CE8 { A { n: i64 }, B { n: i64 } }\nfn h8(e: CE8.A, x: i64) -> i64 { e.n + x }\nfn h8(e: CE8.B, x: f64) -> i64 { e.n }\nfn main() { let e: CE8 = CE8.A { n: 1 }; print(h8(e, 2)); }\n", "disagree on non-dispatch parameter types", ()),
    ("w8_rec_opt_not_narrowed", "var g_o8: i64? = null;\nvar g_v8: i64 = 1;\nfn main() {\n    g_o8 .= g_v8;\n    if g_o8 != null {\n        recursive fn r8(n: i64) -> i64 {\n            let v = g_o8;\n            if n > 0 { g_o8 .= null; return r8(n - 1); }\n            v\n        }\n        print(r8(1));\n    }\n}\n", "to remain narrowed", ()),
    ("w8_rec_cycle_untyped_param", "recursive fn ru8(x) -> i64 { if x > 0 { return ru8(x - 1); } 0 }\nfn main() { print(ru8(2)); }\n", "needs fully explicit parameter types", ()),
    ("w8_export_closure_param", "export fn ec8(f: fn[8](i64) -> i64) -> i64 { f(1) }\nfn main() {}\n", "cannot cross to C", ()),
    ("w8_export_generic_unresolved", "export fn eg8<T>(x: T) -> T { x }\nfn main() {}\n", "cannot be generic", ()),
    ("w8_fn_must_return_vals", "fn need_ret8(c: bool) -> i64 { if c { return 1; } }\nfn main() { print(need_ret8(true)); }\n", "must return value(s)", ()),
    ("w8_return_valueless", "fn v8() {}\nfn rv8() { return v8(); }\nfn main() { rv8(); }\n", "cannot return a valueless expression", ()),
    ("w8_return_from_param_ref", "fn outer8(x: i64&) -> i64& {\n    fn inner8(y: i64&) -> i64 {\n        return y from outer8;\n    }\n    var local_a = 1;\n    inner8(local_a);\n    x\n}\nfn main() { var z = 5; print(outer8(z)); }\n", "long-distance return", ()),
    ("w8_extent_ref_after_use", "let g_ex8: const u8[:] = \"ab\";\nfn main() {\n    let a: i64[g_ex8.len] = [0, 0];\n    let r: u8[:]& = g_ex8;\n    print(a.len, r.len);\n}\n", "", ()),
    ("w8_const_does_not_fit", "const A8 = 300;\nfn main() { let x: i64[A8 as i8] = [0]; print(x.len); }\n", "constant", ()),
    ("w8_const_signed_overflow", "const MIN8: i64 = -9223372036854775807 - 1;\nfn main() { let a: i64[-MIN8] = [0]; print(a.len); }\n", "signed overflow in constant expression", ()),
    ("w8_root_copy_err", "root struct R8 { a: i64[>..] }\nfn main() { var r = R8 { a: [1] }; let r2 = copy(r); print(r2.a.len); }\n", "root", ()),
    ("w8_root_temp_copy_err", "root struct R8 { a: i64[>..] }\nfn take_r8(x: R8) -> i64 { x.a.len }\nfn main() { var r1 = R8 { a: [1] }; print(take_r8(r1)); }\n", "root", ()),
    ("w8_for_binder_not_int", "fn main() { for i: f64 in 0..3 { print(i); } }\n", "takes an integer type, not f64", ()),
    ("w8_async_seq_loop_unstable_global", "var g_seq8: i64[>..] = [1, 2];\nvar g_sref8: i64&[>..] = [];\nasync fn sl8() -> i64 { var s = 0; for x in g_sref8 { await yield_now(); s += x; } s }\nfn main() { g_sref8.push(g_seq8[0]); print(sl8().join()); }\n", "suspending sequence loop needs stable storage", ()),
    ("w8_assign_void_rhs", "fn v8() {}\nfn main() { var x = 1; x = v8(); print(x); }\n", "got void", ()),
    ("w8_assign_varint_through_ref", "struct VI8 { v: varint }\nfn mut_vi8(r: varint&) { r = 2; }\nfn main() { var s = VI8 { v: 1 }; mut_vi8(s.v); }\n", "varint", ()),
    ("w8_compound_assign_varint", "struct VI8 { v: varint }\nfn main() { var s = VI8 { v: 1 }; s.v += 1; }\n", "varint fields are written only at construction", ()),
    ("w8_enum_no_such_variant", "enum E8 { A { n: i64 }, B }\nfn f8(x: E8.NoSuch) {}\nfn main() {}\n", "has no variant named NoSuch", ()),
    ("w8_type_void_param", "fn f8(x: void) {}\nfn main() {}\n", "", ()),
    ("w8_expansion_bad_cast", "const F8: f64 = 1.5;\nfn main() { const if (F8 as i32) == 1 { print(1); } }\n", "", ()),
    ("w8_expansion_bad_flt_const", "const F8: f64 = \"bad\";\nfn main() { const if F8 == 1.0 { print(1); } }\n", "", ()),
    ("w8_field_decorator_bad_scope", "decorator Tag8() on field;\nfn main() { const for <N, F, M> in decorated<Tag8, i64> { print(1); } }\n", "concrete struct or enum variant scope", ()),
    ("w8_decorator_bad_fn_sig", "decorator Bad8() on fn[4](i64) -> i64;\nfn main() {}\n", "function declaration signature", ()),
    ("w8_print_unrenderable_fn", "fn f8(x: i64) -> i64 { x }\nfn main() { print(f8); }\n", "cannot render", ()),
    ("w8_multiline_for_shrink_err", "fn main() {\n    var a: i64[>..<] = [1, 2];\n    var fl = true;\n    for x in (if fl {\n        a[..]\n    } else {\n        a[..]\n    }) {\n        a.clear();\n        print(x);\n    }\n}\n", "its sequence", ()),
    ("w8_multiline_expr_shrink_err", "fn take2(x: i64&, y: i64) -> i64 { x + y }\nfn main() {\n    var a: i64[>..<] = [1, 2];\n    let _ = take2(\n        a[0],\n        { a.clear(); 1 }\n    );\n}\n", "(at ", ()),
    ("w8_cg_nested_resz_ref", "struct VarPre8 { s: u8[varint], items: i64[>..] }\nfn take_r8(r: i64[>..]&) -> i64 { r.len }\nfn main() { var x = VarPre8 { s: \"a\", items: [1, 2] }; print(take_r8(x.items)); }\n", "nested in a variable-size prefix", ("-o", "nested_rz8.c")),
    ("w8_cg_self_rel_nonroot", "var g_np8: NodeP8[>..] = [];\nstruct NodeP8 { next: NodeP8&<u32 in g_np8> }\nfn main() { let n = NodeP8 { next: self }; print(g_np8.len); }\n", "self initializes", ("-o", "self_rel8.c")),
    ("w8_task_holder_owner_err", "struct Hold8 { p: i64& }\nasync fn th8(h: Hold8&) -> i64 { await yield_now(); h.p }\nfn main() { var x = 1; var a = Hold8 { p: x }; var b = Hold8 { p: x }; var fl = true; let r .= if fl { a } else { b }; print(th8(r).join()); }\n", "stable", ()),
    # Wave 8C verified error cases (typecheck_calls.h, typecheck_builtins.h, typecheck_types.h)
    ("w8c_rec_pool_outside", "reusable var gp8c: i64[>..] = [1, 2];\nvar other8c: i64[>..] = [3, 4];\nstruct N8c { p: i64&<u32 in gp8c> }\nrecursive fn r8c(x: i64&, n: i64) -> i64 { let nd = N8c { p: x }; if n <= 0 { return nd.p; } return r8c(other8c[0], n - 1); }\nfn main() { print(r8c(gp8c[0], 1)); }\n", "rooted outside", ()),
    ("w8c_tb_global_ref_holder_store", "struct H8c { p: i64& }\nvar ga8c: i64[>..] = [1, 2];\nvar gx8c: i64 = 5;\nvar gh8c: H8c = H8c { p: gx8c };\nfn main() { var lh = H8c { p: gx8c }; lh = gh8c; ga8c.clear(); print(lh.p); }\n", "cannot clear ga8c", ()),
    ("w8c_tb_glob_bound_shrink", "struct HA8c { p: i64[>..]& }\nstruct RefI8c { r: i64& }\nvar g1_8c: i64[>..] = [1, 2];\nvar g2_8c: i64[>..] = [3, 4];\nvar ghs_8c: HA8c[>..] = [];\nvar gx_8c: i64 = 0;\nvar gr_8c: RefI8c = RefI8c { r: gx_8c };\nfn clr_h8c(a: i64[>..]& ) { a.clear(); }\nfn main() { ghs_8c.push(HA8c { p: g1_8c }); ghs_8c.push(HA8c { p: g2_8c }); gr_8c = RefI8c { r: g1_8c[0] }; clr_h8c(ghs_8c[0].p); print(gr_8c.r); }\n", "may shrink g1_8c", ()),
    ("w8c_tb_inexact_both", "struct HA8c { p: i64[>..]& }\nstruct HI8c { q: i64& }\nfn do_clr8c(a: i64[>..]& , x: i64&) -> i64 { a.clear(); return x; }\nfn main() { var a: i64[>..] = [1, 2]; var b: i64[>..] = [3, 4]; var hs: HA8c[>..] = [HA8c { p: a }, HA8c { p: b }]; var is: HI8c[>..] = [HI8c { q: a[0] }, HI8c { q: b[0] }]; print(do_clr8c(hs[0].p, is[0].q)); }\n", "may shrink", ()),
    ("w8c_tb_bound_reach", "struct Inner8c { a: i64[>..] }\nstruct Outer8c { p: Inner8c& }\nstruct HO8c { o: Outer8c& }\nstruct HI8c { q: i64& }\nfn do_clr_o8c(o: Outer8c&, x: i64&) -> i64 { o.p.a.clear(); return x; }\nfn main() { var i1 = Inner8c { a: [1, 2] }; var i2 = Inner8c { a: [3, 4] }; var o1 = Outer8c { p: i1 }; var o2 = Outer8c { p: i2 }; var hos: HO8c[>..] = [HO8c { o: o1 }, HO8c { o: o2 }]; var his: HI8c[>..] = [HI8c { q: i1.a[0] }, HI8c { q: i2.a[0] }]; print(do_clr_o8c(hos[0].o, his[0].q)); }\n", "may shrink", ()),
    ("w8c_tb_task_class_holder", "struct HI8c { q: const i64& }\nasync fn read_h8c(h: const HI8c&) -> i64 { await yield_now(); return h.q; }\nfn call_h8c(h: const HI8c&) -> i64 { return read_h8c(h).join(); }\nfn main() { var g = 42; var hs: HI8c[>..] = [HI8c { q: g }]; print(call_h8c(hs[0])); }\n", "stable storage owner", ()),
    # Wave 8D: Targeted high-yield S1:compiler_core error cases
    # typecheck_builtins.h: BoundReach (L3646-3656), inexact both ShrinkTargets (L3829-3839), global bound shrink (L2395-2406)
    ("w8d_tb_bound_reach_param", "struct In8d { a: i64[>..] }\nstruct Out8d { p: In8d& }\nstruct Hx8d { q: i64& }\nfn clr_in8d(ins: In8d&) { ins.a.clear(); }\nfn relay8d(o: Out8d&, h: Hx8d&) -> i64 { clr_in8d(o.p); return h.q; }\nfn main() { var i1 = In8d { a: [1, 2] }; var o1 = Out8d { p: i1 }; var h1 = Hx8d { q: i1.a[0] }; print(relay8d(o1, h1)); }\n", "shrinks i1", ()),
    ("w8d_tb_glob_bound_shrink", "struct In8d { a: i64[>..] }\nstruct Out8d { p: In8d& }\nstruct Hx8d { q: i64& }\nvar gi8d = In8d { a: [1, 2] };\nvar go8d = Out8d { p: gi8d };\nvar gx8d: i64 = 0;\nvar gh8d = Hx8d { q: gx8d };\nfn clr_any8d(o: Out8d&) { o.p.a.clear(); }\nfn main() { gh8d = Hx8d { q: gi8d.a[0] }; clr_any8d(go8d); print(gh8d.q); }\n", "may shrink", ()),
    ("w8d_tb_for_seq_shrink", "fn main() { var a: i64[>..] = [1, 2, 3]; for &x in a { a.clear(); print(x); } }\n", "is still used", ()),
    ("w8d_tb_expr_val_shrink", "fn clr_ret8d(a: i64[>..]& ) -> i64 { a.clear(); return 1; }\nfn add2_8d(x: i64&, y: i64) -> i64 { x + y }\nfn main() { var a: i64[>..] = [1, 2]; print(add2_8d(a[0], clr_ret8d(a))); }\n", "evaluated earlier in the statement", ()),
    # typecheck_calls.h: await in block, borrowed task->task<>, task_join borrowed, default infer, return void, long-dist param ref
    ("w8d_tc_await_in_block", "fn run_b8d<F>() { F(); }\nasync fn f8d() -> i64 { run_b8d() { let _ = await yield_now(1); }; return 1; }\nfn main() { print(f8d().join()); }\n", "await", ()),
    ("w8d_tc_task_erase_borrowed", "async fn rd8d(x: const i64&) -> i64 { await yield_now(); return x; }\nfn main() { var v = 1; let t: task<i64> = rd8d(v); print(t.join()); }\n", "cannot convert a task with borrowed inputs", ()),
    ("w8d_tc_task_join_borrowed", "async fn rd8d(x: const i64&) -> i64 { await yield_now(); return x; }\nfn main() { var v = 1; let a, b = task_join(rd8d(v), rd8d(v)).join(); print(a + b); }\n", "cannot combine a task with borrowed inputs", ()),
    ("w8d_tc_default_cant_infer", "fn f8d<T>(x: T = 1) -> i64 { 0 }\nfn main() { print(f8d()); }\n", "cannot infer", ()),
    ("w8d_tc_return_void", "fn f8d() -> i64 { return { return 1; 2 }; }\nfn main() { print(f8d()); }\n", "cannot return a valueless expression", ()),
    ("w8d_tc_ret_param_ref_leave", "fn wrap8d<F>(x: i64&) -> i64& { F(x) }\nfn bad8d(z: i64&) -> i64& { var local = 1; wrap8d(local) { p => return p; } }\nfn main() { var a = 5; print(bad8d(a)); }\n", "returning a reference rooted", ()),
    # typecheck_flow.h: varint field assign & +=
    ("w8d_tf_varint_assign", "struct Vs8d { v: varint }\nfn main() { var s = Vs8d { v: 1 }; s.v = 2; print(s.v); }\n", "varint fields are written only at construction", ()),
    ("w8d_tf_varint_incdec", "struct Vs8d { v: varint }\nfn main() { var s = Vs8d { v: 1 }; s.v += 1; print(s.v); }\n", "varint fields are written only at construction", ()),
    # typecheck.h / typecheck_types.h / typecheck_nodes.h / resolve.h / typecheck_exprs.h / typecheck_expansion.h / typecheck_task_liveness.h
    ("w8d_t_no_variant", "enum E8d { A }\nfn main() { let x: E8d.NoSuch = E8d.A; }\n", "has no variant named NoSuch", ()),
    ("w8d_t_struct_variant_type", "struct S8d { x: i64 }\nfn main() { let x: S8d.Foo = 1; }\n", "", ()),
    ("w8d_t_const_no_fit", "const X8d: u8 = 300;\nfn main() { print(X8d); }\n", "does not fit", ()),
    ("w8d_t_const_signed_ovf", "const A8d: i8 = -128;\nfn main() { var a: i64[-A8d] = []; print(a.len); }\n", "signed overflow in constant expression", ()),
    ("w8d_t_empty_arr_fixed_mismatch", "fn take3_8d(a: i64[3]) -> i64 { a.len }\nfn main() { print(take3_8d([])); }\n", "", ()),
    ("w8d_t_task_liveness_root_comp", "struct R8d_in { p: i64&<u32 in g_rp8d>? }\nvar g_rp8d: i64[>..] = [1];\nroot struct R8d { a: i64[>..], b: R8d_in }\nfn use_r8d(r: R8d&) -> i64 { r.a.len }\nasync fn t8d() -> i64 { var r = R8d { a: [1], b: R8d_in { p: null } }; await yield_now(); return use_r8d(r); }\nfn main() { print(t8d().join()); }\n", "needs task-resident storage", ()),
    ("w8d_t_exp_bad_cast", "struct S8d { x: i64 }\nconst C8d = S8d { x: 1 } as i64;\nfn main() { print(C8d); }\n", "", ()),
    ("w8d_t_variant_lit_non_adt", "fn mk8d<T>() { let _ = T.Foo {}; }\nstruct S8d { x: i64 }\nfn main() { mk8d<S8d>(); }\n", "variant type of non-ADT type", ()),
    # Wave 8E: High-yield remaining S1:compiler_core error cases
    # typecheck_builtins.h: BoundReach (L3646-3656) + inexact both ShrinkTargets (L3829-3839)
    ("w8e_tb_bound_reach_exact", "struct In8e { a: i64[>..] }\nstruct Out8e { p: In8e& }\nstruct Hx8e { q: i64& }\nstruct WOut8e { o: Out8e& }\nstruct WHx8e { h: Hx8e& }\nfn clr_a8e(a: i64[>..]& ) { a.clear(); }\nfn relay1_8e(o: Out8e&, h: Hx8e&) -> i64 { clr_a8e(o.p.a); return h.q; }\nfn relay2_8e(wo: WOut8e&, wh: WHx8e&) -> i64 { return relay1_8e(wo.o, wh.h); }\nfn main() { var i1 = In8e { a: [1, 2] }; var o1 = Out8e { p: i1 }; var h1 = Hx8e { q: i1.a[0] }; var wo1 = WOut8e { o: o1 }; var wh1 = WHx8e { h: h1 }; print(relay2_8e(wo1, wh1)); }\n", "shrink", ()),
    # parser.h: UFCS dot<T>{ backtrack (L2175-2178) & TryParseTyArgs T_SHR split (L2484-2485)
    ("w8e_parser_dot_lt_backtrack", "struct S8e { f: i64 }\nfn main() { let x = S8e { f: 1 }; let _ = x.f<i64> { a: 1 }; }\n", "", ()),
]


# ---------------------------------------------------------------------------
# 2. Positive runnable K programs: (name, k_source, expected_stdout)
# ---------------------------------------------------------------------------
RUN_CASES = [
    (
        "bce_bounded_acc_loops",
        """
inline fn is_digit(c: u8) -> bool { c >= '0' && c <= '9' }
inline fn is_digit_strict(c: u8) -> bool { c > 47 && c < 58 }

fn parse_dec(s: const u8[:]) -> i64 {
    var i: i64 = 0;
    let base: i64 = i;
    var acc: i64 = 0;
    while i < s.len && s[i] >= '0' && s[i] <= '9' {
        if i - base == 10 { return acc; }
        acc = acc * 10 + ((s[i] - '0') as i64);
        i++;
    }
    acc
}

fn parse_dec_helper(s: const u8[:]) -> i64 {
    var i: i64 = 0;
    let base: i64 = i;
    var acc: i64 = 0;
    while i < s.len && is_digit(s[i]) {
        if 8 == i - base { break; }
        acc = 10 * acc + ((s[i] - '0') as i64);
        i += 1;
    }
    acc
}

fn parse_dec_strict(s: const u8[:]) -> i64 {
    var i: i64 = 0;
    let base: i64 = i;
    var acc: i64 = 0;
    while i < s.len && '0' <= s[i] && '9' >= s[i] && is_digit_strict(s[i]) {
        if i - base >= 6 { break; }
        acc = acc * 10 + (s[i] as i64 - 48);
        i++;
    }
    acc
}

fn parse_dec_rev_cmp(s: const u8[:]) -> i64 {
    var i: i64 = 0;
    let base: i64 = i;
    var acc: i64 = 0;
    while i < s.len && 47 < s[i] && 58 > s[i] {
        if 5 <= i - base { return acc; }
        acc = acc * 10 + (s[i] as i64 - 48);
        i++;
    }
    acc
}

fn main() {
    print(parse_dec("12345"), " ", parse_dec_helper("67890"), " ",
          parse_dec_strict("4201"), " ", parse_dec_rev_cmp("987654"));
}
""",
        "12345 67890 4201 98765\n",
    ),
    (
        "optimize_tre_acc_forms",
        """
recursive fn sum_cond(n: i64) -> i64 {
    var t: i64 = n;
    if n > 0 { t += sum_cond(n - 1); }
    t
}

recursive fn prod_cond(n: i64) -> i64 {
    var t: i64 = if n > 1 { n } else { 1 };
    if n > 1 { t *= prod_cond(n - 1); }
    t
}

recursive fn xor_cond(n: i64) -> i64 {
    var t: i64 = n;
    if n > 0 { t ^= xor_cond(n - 1); }
    t
}

recursive fn or_cond(n: i64) -> i64 {
    var t: i64 = n;
    if n > 0 { t |= or_cond(n - 1); }
    t
}

recursive fn and_cond(n: i64) -> i64 {
    var t: i64 = n;
    if n > 0 { t &= and_cond(n - 1); }
    t
}

recursive fn sum_uncond(n: i64) -> i64 {
    if n <= 0 { return 0; }
    var t: i64 = n;
    t += sum_uncond(n - 1);
    t
}

fn main() {
    print(sum_cond(5), " ", prod_cond(5), " ", xor_cond(3), " ",
          or_cond(4), " ", and_cond(3), " ", sum_uncond(6));
}
""",
        "15 120 0 7 0 21\n",
    ),
    (
        "codegen_render_and_optchain",
        """
struct Inner { x: i64 }
struct Outer { inner: Inner }
enum Choice { One { n: i64 }, Empty }

fn add1(x: i64) -> i64 { x + 1 }

fn main() {
    let oc: fn[8](i64) -> i64 = own_callable(add1);
    let bc: fn&(i64) -> i64 = borrow_callable(add1);
    var buf1: u8[>..] = [];
    var buf2: u8[>..] = [];
    format(buf1, oc);
    format(buf2, bc);
    var e: Choice = Choice.One { n: 7 };
    let er .= e;
    var buf3: u8[>..] = [];
    format(buf3, er);

    var o = Outer { inner: Inner { x: 42 } };
    var po: Outer? = o;
    let px = po?.inner?.x;
    let v = px ?? 0;
    po .= null;
    let v2 = po?.inner?.x ?? 99;
    print(buf1, " | ", buf2, " | ", buf3, " | ", v, " ", v2);
}
""",
        "<owned callable> | <borrowed callable> | One { 7 } | 42 99\n",
    ),
    (
        "async_cancel_erased_cleanup",
        """
async fn child(v: i64) -> i64 {
    await yield_now();
    return v + 10;
}

async fn wrapper_sync(t: task<i64>) -> i64 {
    return t.join();
}

async fn wrapper_auto(t: task<i64>) -> i64 {
    return await t;
}

fn main() {
    task_scope(wrapper_sync(child(5))) { s => s.cancel(0); }
    task_scope(wrapper_auto(child(5))) { s => s.cancel(0); }
    let r = wrapper_auto(child(5)).join();
    print("ok ", r);
}
""",
        "ok 15\n",
    ),
    (
        "top_level_script_stmts",
        """
var counter: i64 = 0;
defer counter += 1;
errdefer counter += 100;
guard counter == 0 else { print("bad"); }
const if true { counter += 2; }
fn pair() -> i64, i64 { return 3, 5; }
let pa, pb = pair();
counter += pa + pb;
print("top ", counter);
""",
        "top 10\n",
    ),
    (
        "w2_codegen_construct_types_builtins",
        """
struct Empty {}
struct SmallRel { a: i64, r: SmallRel&<u8>, r16: SmallRel&<u16> }
struct VarOptRel { s: u8[], rv: i64&<varint>?, r32: i64&<u32>? }
struct FrameObj { tag: i64, items: i64[>..] }
struct VarItem { s: u8[] }
struct VarintEq { v: varint, s: u8[varint], t: u8[u64] }
struct Box<T> { a: T, b: T }
struct ConstInit { nums: i64[2], fill: i64[3], opt: i64? }
enum VarEnum { A { s: u8[] }, B }
enum FillEnum { One { s: u8[] }, Two }

var g_fo: FrameObj = FrameObj { tag: 7, items: [1, 2, 3] };
let g_const_arr: ConstInit[1] = [ConstInit { nums: [4, 5], fill: [6; 3], opt: null }];
reusable var g_pool: i64[>..] = [];

pure inline fn p_add(a: i64, b: i64) -> i64 { a + b }
pure recursive fn rp_add(a: i64, b: i64) -> i64 { a + b }
checkfree pure fn cp_add(a: i64, b: i64) -> i64 { a + b }
pure checkfree fn pc_add(a: i64, b: i64) -> i64 { a + b }

fn make_cb<T>(f: fn[8](T) -> T, x: T) -> T { f(x) }
fn id_i64(x: i64) -> i64 { x + 1 }
fn pool_len(r: const i64[>..]& ) -> i64 { r.len }

async fn ret_fo(v: i64) -> FrameObj {
    await yield_now();
    return FrameObj { tag: v, items: [v + 1, v + 2] };
}

async fn ret_var(v: i64) -> u8[] {
    await yield_now();
    return "async-var";
}

async fn wrap_fo(v: i64) -> FrameObj {
    let f = await ret_fo(v);
    let s = await ret_var(v);
    return FrameObj { tag: f.tag + s.len, items: [f.items[0]] };
}

async fn cancel_rvalue_child(v: i64) -> i64 {
    await yield_now();
    return v;
}

recursive fn runtime_tre_acc(n: i64) -> i64 {
    var t: i64 = n;
    if n > 0 { t += runtime_tre_acc(n - 1); }
    t
}

recursive fn runtime_tre_uncond(n: i64) -> i64 {
    if n <= 0 { return 0; }
    var t: i64 = n;
    t += runtime_tre_uncond(n - 1);
    t
}

fn check_bce_extras(s: const u8[:]) -> i64 {
    inline fn is_d_ret(c: u8) -> bool { return c >= '0' && c <= '9'; }
    var i: i64 = 0;
    let base: i64 = i;
    var acc: i64 = 0;
    while i < s.len && is_d_ret(s[i]) {
        if i - base == 6 { break; }
        acc = acc * 10 + (s[i] - '0');
        i++;
    }
    if s.len > 0 && s[0] >= '0' && s[0] <= '9' { acc += 1; }
    acc
}

fn main() {
    let sr = SmallRel { a: 1, r: self, r16: self };
    let vor = VarOptRel { s: "ok", rv: null, r32: null };

    var fo = FrameObj { tag: 10, items: [1, 2] };
    var fo2 = copy(fo);
    let fo3 = FrameObj { items: [9], ..fo };

    var vfill: VarItem[>..] = [VarItem { s: "ab" }; 3];
    var efill: FillEnum..[>..] = [FillEnum.One { s: "cd" }; 2];

    let b1 = Box { a: 1, b: 2 };
    let b2 = Box { a: 9, ..b1 };
    let bb: Box<Box<i64>> = Box { a: b1, b: b2 };

    let long_s = "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdefX";
    let ve1 = VarintEq { v: 300, s: long_s, t: "hello" };
    let ve2 = VarintEq { v: 300, s: long_s, t: "hello" };
    assert(ve1 == ve2);

    var emp_raw: u8[8] = [0; 8];
    let emp_ok = from_bytes<Empty[>..]>(emp_raw);
    var vpack: VarItem[>..] = [VarItem { s: "xy" }];
    let vbytes = to_bytes(vpack);
    let vback = from_bytes<VarItem[>..]>(vbytes);

    let pidx = alloc_index(g_pool, 77);
    let plen = pool_len(g_pool);
    let t_erased: task<i64> = cancel_rvalue_child(5);
    t_erased.cancel();
    own_task(cancel_rvalue_child(6)).cancel();
    var ve_var: VarEnum.. = VarEnum.A { s: "zz" };
    let ve_ref .= ve_var;
    var ebuf: u8[>..] = [];
    format(ebuf, ve_ref);

    let afo = wrap_fo(10).join();

    var rt_n: i64 = 5;
    let t1 = runtime_tre_acc(rt_n);
    let t2 = runtime_tre_uncond(rt_n);
    let cb: fn[8](i64) -> i64 = own_callable(id_i64);
    let cv = make_cb(cb, 4);
    let pv = p_add(1, 2) + rp_add(1, 2) + cp_add(1, 2) + pc_add(1, 2);

    var opt_x: i64 = 11;
    var opt_p: i64? = opt_x;
    var opt_n = 0;
    if opt_p { opt_n = opt_p ?? 0; }
    var u1: u8[>..] = [];
    u1.append("a");
    var u2: u8[>..] = [];
    u2.append("b");
    var pu: u8[>..]? = null;
    let ur .= pu ?? u2;

    print(g_fo.tag, " ", g_const_arr[0].fill[0], " ", sr.a, " ", vor.s.len, " ",
          fo2.items.len, " ", fo3.tag, " ", vfill.len, " ", efill.len, " ",
          bb.b.a, " ", emp_ok, " ", vback, " ", plen, " ", pidx, " ",
          ebuf, " ", afo.tag, " ", t1, " ", t2, " ", cv, " ", pv, " ",
          opt_n, " ", ur, " ", check_bce_extras("123"));
}
""",
        '7 6 1 2 2 10 3 2 9 [] [VarItem { "xy" }] 1 0 A { "zz" } 19 15 15 5 12 11 b 124\n',
    ),
    (
        "w2b_codegen_deep_triggers",
        """
var g_rel_pool: i64[>..] = [10, 20, 30];
struct NonFoResz { tag: i64, r: i64&<u32 in g_rel_pool>, items: i64[>..] }
struct HasRel { a: i64, r: HasRel&<u32> }
struct EqWalk { x: f64, v: varint, s: u8[varint], g: i64[u64] }
struct ConstBulk { nums: i64[2], fill: i64[3], opt: i64? }
struct FrameGlb { tag: i64, items: i64[>..] }
struct Holder { x: i64 }

var g_frame: FrameGlb = FrameGlb { tag: 55, items: [1, 2, 3] };

fn get_ref(h: Holder&) -> i64& { h.x }
fn get_val(h: Holder) -> i64 { h.x + 1 }

thread_fn read_global_frame(ch: i64) {
    assert(g_frame.tag == 55 && g_frame.items.len == 3);
}

recursive fn rec_cycle_a(n: i64) -> i64 {
    if n <= 0 { return 0; }
    return 1 + rec_cycle_b(n - 1);
}
recursive fn rec_cycle_b(n: i64) -> i64 {
    if n <= 0 { return 0; }
    return 1 + rec_cycle_a(n - 1);
}

fn main() {
    let e1 = EqWalk { x: 1.5, v: 42, s: "hi", g: [1, 2] };
    let e2 = EqWalk { x: 1.5, v: 42, s: "hi", g: [1, 2] };
    assert(e1 == e2);

    let vs: u8[varint] = "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef!";
    let vsr .= vs;

    var bulk: ConstBulk[>..] = [ConstBulk { nums: [1, 2], fill: [3; 3], opt: null }; 8];

    var nfo = NonFoResz { tag: 1, r: g_rel_pool[1], items: [7, 8] };
    var nfo2 = copy(nfo);

    var rels: HasRel[>..] = [HasRel { a: 9, r: self }; 3];

    var h = Holder { x: 20 };
    var ph: Holder? = h;
    let rx = ph?.get_ref();
    let vx = ph?.get_val() ?? 0;
    var arr: i64[>..] = [1];
    var pa: i64[>..]? = arr;
    pa?.push(2);
    var ok_b: bool = true;
    var pb: bool? = ok_b;
    pb?.assert();
    let cp_len = 2;

    let tid = thread_spawn(read_global_frame, 1);
    thread_wait(tid);

    let rc = rec_cycle_a(4);

    print(vsr.len, " ", bulk.len, " ", nfo2.items.len, " ", rels.len, " ",
          rx ?? 0, " ", vx, " ", arr.len, " ", cp_len, " ", rc);
}
""",
        "129 8 2 3 20 21 2 2 4\n",
    ),
    (
        "w4_opt2_tre_reassoc_and_codegen",
        """/*OPT2*/
var g_rel_pool: i64[>..] = [10, 20, 30];
struct NonFoResz { tag: i64, r: i64&<u32 in g_rel_pool>, items: i64[>..] }
struct HasRel { a: i64, r: HasRel&<u32> }
struct WrapFixedRel { arr: HasRel[2], tail: u8[] }
struct OptRefHolder { x: i64, r: i64&, v: varint }
struct OptFoHolder { x: i64, items: i64[>..] }
struct ConstFillItem { nums: i64[2], fill: i64[2], opt: i64? }
struct PaddedStk { a: u8, pad, b: i64 }
struct VarSpread { v: varint, x: i64 }
struct VarRzSpread { v: varint, items: i64[>..] }
struct MutRel { p: i64&<u32 in g_rel_pool> }
enum FillRelE { A { r: i64&<u32 in g_rel_pool>, v: i64 }, B { v: i64 } }
enum GenE { One, Two }
enum RecDispE { One { n: i64 }, Two { n: i64 } }
root struct GlbRoot { a: i64[>..] }
var g_root: GlbRoot = GlbRoot { a: [1, 2] };

fn touch_g_root() -> i64 { g_root.a.len }
fn use_root_ref(r: GlbRoot&) -> i64 { touch_g_root() + r.a.len }

fn dup_nonfo(x: NonFoResz&) -> NonFoResz { copy(x) }
fn len_varint_str(s: u8[varint]) -> i64 { s.len }
fn take_gen_enum<T>(e: GenE, x: T) -> i64 { x as i64 }

recursive fn tre_acc_cond(n: i64) -> i64 {
    var t: i64 = n;
    if n > 0 { t += tre_acc_cond(n - 1); }
    t
}
recursive fn tre_acc_uncond(n: i64) -> i64 {
    if n <= 0 { return 0; }
    var t: i64 = n;
    t += tre_acc_uncond(n - 1);
    t
}

recursive fn void_disp(e: RecDispE.One&) { if e.n > 0 { return; } }
recursive fn void_disp(e: RecDispE.Two&) { if e.n > 0 { return; } }

fn outer_rf_disp(e: RecDispE..&) -> i64 {
    fn hit(a: RecDispE.One&) { return 77 from outer_rf_disp; }
    fn hit(b: RecDispE.Two&) { return 88 from outer_rf_disp; }
    hit(e);
    0
}

fn stmt_lits_and_f2u(x: f64, y: f32) -> u64 {
    1;
    2.5;
    "lit";
    true;
    null;
    [1, 2];
    PaddedStk { a: 1, b: 2 };
    let u1 = x as u64;
    let u2 = y as u64;
    u1 + u2
}

fn reassoc_slice(a: i64[>..]&) -> i64 {
    var s: i64 = 0;
    let sl = a[0..a.len];
    for i in 0..sl.len {
        s = (s + sl[i]) + 1;
    }
    s
}

async fn async_g() -> i64 { await yield_now(); 7 }
async fn async_arr() -> i64[2] { await yield_now(); [10, 20] }
async fn async_as_and_idx() -> i64 {
    let a = (await async_g()) as u32;
    let b = (await async_arr())[1];
    (a as i64) + b
}

struct OwH { token: u64 }
fn mk_h() -> OwH { OwH { token: 1 } }

fn main() {
    // GenStrBytes varint (short + >=128 bytes)
    let ls1 = len_varint_str("abc");
    let ls2 = len_varint_str("0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdefX");

    // LiteralBytes: NullLit, omitted opt field, TY_ARRAY fillval & elems
    var cf1: ConstFillItem[4] = [ConstFillItem { nums: [0, 0], fill: [0; 2], opt: null }; 4];
    var cf2: ConstFillItem[4] = [ConstFillItem { nums: [0, 0], fill: [0; 2] }; 4];
    var optnulls: (i64?)[4] = [null; 4];

    // CopyResizable non-frame-obj + spread non-frame-obj
    var nfo = NonFoResz { tag: 11, r: g_rel_pool[1], items: [7, 8] };
    var nfo2 = dup_nonfo(nfo);
    let nfo3 = NonFoResz { r: g_rel_pool[0], items: [9, 10], ..nfo };

    // FixedLitAtStk fillval (HasRel[2] inside variable-size struct) & FreezeFill on enum
    let wfr = WrapFixedRel { arr: [HasRel { a: 5, r: self }; 2], tail: "hi" };
    var fe: FillRelE..[>..] = [FillRelE.A { r: g_rel_pool[0], v: 3 }; 2];

    // Varint spread & padded struct on stack
    let vs1 = VarSpread { v: 12, x: 3 };
    let vs2 = VarSpread { v: 12, ..vs1 };
    var pad_arr: PaddedStk[>..] = [PaddedStk { a: 1, b: 2 }];

    // Optional chaining on ref field, varint field, resizable field, .len, .cap
    var base_x: i64 = 42;
    var orh = OptRefHolder { x: 1, r: base_x, v: 99 };
    var porh: OptRefHolder? = orh;
    let or_r = porh?.r ?? 0;
    let or_v = porh?.v ?? 0;
    var ofo = OptFoHolder { x: 1, items: [10, 20] };
    var pofo: OptFoHolder? = ofo;
    let or_items = pofo?.items;
    var lim: i64[..4] = [1, 2];
    var plim: i64[..4]? = lim;
    let pl_len = plim?.len ?? 0;
    let pl_cap = plim?.cap ?? 0;

    // Relref field assignment (non-varint)
    var mr = MutRel { p: g_rel_pool[0] };
    mr.p .= g_rel_pool[2];

    // Destructuring ref to resizable struct
    var nfo_ref .= nfo;
    let { items } = nfo_ref;

    // Generic enum implicit variant + recursive void dispatch + return-from dispatch
    let ge = take_gen_enum<i64>(.Two, 5);
    var rde: RecDispE.. = RecDispE.One { n: 2 };
    void_disp(rde);
    let rfv = outer_rf_disp(rde);

    // TRE AccVarForm + reassoc + codegen_frames GlbRoot
    var vn: i64 = 5;
    let t1 = tre_acc_cond(vn);
    let t2 = tre_acc_uncond(vn);
    var ra_arr: i64[>..] = [1, 2, 3];
    let ras = reassoc_slice(ra_arr);
    let gr = use_root_ref(g_root);

    // Async cast & index + statement literals & F2U
    let aai = async_as_and_idx().join();
    let f2u = stmt_lits_and_f2u(3.0, 4.0);

    // Suppress unused warnings via print
    print(ls1, " ", ls2, " ", cf1.len, " ", cf2.len, " ", optnulls.len, " ",
          nfo2.items.len, " ", nfo3.items.len, " ", wfr.arr[0].a, " ", fe.len, " ",
          vs2.v, " ", pad_arr.len, " ", or_r, " ", or_v, " ", (or_items != null), " ",
          pl_len, " ", pl_cap, " ", mr.p, " ", items.len, " ", ge, " ", rfv, " ",
          t1, " ", t2, " ", ras, " ", gr, " ", aai, " ", f2u);
}
""",
        "3 129 4 4 4 2 2 5 2 12 1 42 99 true 2 4 30 2 5 77 15 15 9 4 27 7\n",
    ),
    (
        "w4_async_owned_cleanup_and_cancel",
        """
extern "abs" pure fn c_abs(x: i32) -> i32;
async fn sub_t(n: i64) -> i64 { await yield_now(); n + 1 }
async fn with_erased_cancel(t: task<i64>) -> i64 {
    defer t.cancel();
    await yield_now();
    return 21;
}
fn main() {
    task_scope(with_erased_cancel(sub_t(10))) { s => s.cancel(0); }
    let r = with_erased_cancel(sub_t(10)).join();
    print(c_abs(-5), " ", r);
}
""",
        "5 21\n",
    ),
    (
        "w5_codegen_deep_and_divhoist",
        """
var g_p5: i64[>..] = [10, 20, 30];
struct HasSelf5 { a: i64, r: HasSelf5&<u32> }
struct TrueNonFo { tag: i64, h: HasSelf5, items: i64[>..] }
struct PoolRelEq { p: i64&<u32 in g_p5> }
struct VarPoolEq { v: varint, p: i64&<varint in g_p5> }
struct InnerV5 { s: u8[] }
struct OuterV5 { items: InnerV5[] }
struct InnerSafe5 { x: i64 }
struct FoDestruct5 { tag: i64, items: i64[>..] }
struct InitOrdS { a: i64, b: i64, c: f64, d: i64, e: InnerSafe5 }
enum EqVarE { A { arr: i64[>..] }, B { n: i64 } }
enum MatchRefE { One { v: i64 }, Two }
root struct GlbRoot5 { a: i64[>..] }
var g_root5: GlbRoot5 = GlbRoot5 { a: [1, 2] };
var g_opt5: i64? = null;

deprecated extern "abs" fn dep_c_abs(x: i32) -> i32;
export pure fn exp_pure5(x: i64) -> i64 { x + 1 }
export checkfree pure fn exp_cf_pure5(x: i64) -> i64 { x + 2 }

fn touch_g_root5() { g_root5.a.push(9); }
fn use_root_ref5(r: GlbRoot5&) -> i64 {
    r.a.push(3);
    touch_g_root5();
    r.a.push(4);
    r.a.len
}

fn mk_self5(a: i64) -> HasSelf5 { HasSelf5 { a: a, r: self } }
fn overload_named(a: i64, b: bool) -> i64 { a }
fn overload_named(a: i64, b: i64) -> i64 { a + b }
fn take_ref_warn(x: i64&) -> i64 { x }
fn take_varmode_gen<E>(e: E..&) -> i64 { 1 }
fn get_isafe_ref(s: InnerSafe5&) -> InnerSafe5& { s }
fn id5(x: i64) -> i64 { x }

fn div_hoist_and_refd(d: i64, c: bool) -> i64 {
    var a: i64[4] = [10, 20, 30, 40];
    var b: i64[4] = [1, 2, 3, 4];
    var me: MatchRefE.. = MatchRefE.One { v: 5 };
    let sl .= a[0..2];
    var pick: i64? = a[0];
    pick .= if c { a[0] } else { b[0] };
    var acc: i64 = (pick ?? 0) + sl[0];
    match me {
        One &p => { acc += p.v; },
        Two => {},
    }
    var x: i64 = 1;
    var y: i64 = 2;
    for i in 0..4 {
        acc += a[i] / d;
        x = i;
    }
    acc + x + y
}

fn loop_early_rf(flag: bool) -> i64 {
    fn inner() {
        loop {
            if flag { return 55 from loop_early_rf; }
            break;
        }
    }
    inner();
    11
}

fn init_order_safe_all(x: i64, u: u16, f: f64) -> i64 {
    let base: i64 = 10;
    let s = InitOrdS {
        e: InnerSafe5 { x: 1 },
        d: u as i64,
        c: -f,
        b: match x { 1 => 10, _ => 20 },
        a: base,
    };
    s.a + s.b + s.d
}

fn stmt_extra_exprs(x: i64) -> i64 {
    var arr: i64[2] = [3, 4];
    -x;
    arr[0];
    arr[0..1];
    x + 1;
    x as i32;
    arr.len;
    x
}

fn kill_g5() -> i64 { g_opt5 .= null; 33 }

async fn async_t5() -> i64 { await yield_now(); 7 }

fn main() {
    // 1. NullLit onto stack for varint & u32 optional relrefs (codegen_construct.h L512-523)
    var nv: (i64&<varint in g_p5>?)[>..] = [null];
    var nu: (i64&<u32 in g_p5>?)[>..] = [null];

    // 2. Fixed struct with relref built via call onto DK_STACK (codegen_construct.h L742-746)
    var hs_arr: HasSelf5[>..] = [mk_self5(8)];

    // 3. FrameObj + fixed ref-return + ref-field destructure (codegen_nodes L1035-1042, L1060, L1062)
    var tnf = TrueNonFo { tag: 9, h: HasSelf5 { a: 3, r: self }, items: [1, 2] };
    let tnf3 = TrueNonFo { tag: tnf.tag, h: HasSelf5 { a: 4, r: self }, items: [9] };
    var fod5 = FoDestruct5 { tag: 2, items: [1, 2] };
    let fod_r .= fod5;
    let { items } = fod_r;
    var is5 = InnerSafe5 { x: 4 };
    let { x } = get_isafe_ref(is5);
    assert(x == 4);

    // 4. EqFn on pool-relref, owned callable[8], varint pool-relref, nested A_VAR from_bytes
    let pe1 = PoolRelEq { p: g_p5[0] };
    let pe2 = PoolRelEq { p: g_p5[0] };
    assert(pe1 == pe2);
    let cb1: fn[8](i64) -> i64 = own_callable(id5);
    let cb2: fn[8](i64) -> i64 = own_callable(id5);
    assert(cb1 == cb2);
    let vp1 = VarPoolEq { v: 5, p: g_p5[1] };
    let vp2 = VarPoolEq { v: 5, p: g_p5[1] };
    assert(vp1 == vp2);
    var ov_arr: OuterV5[>..] = [OuterV5 { items: [InnerV5 { s: "hi" }] }];
    let ov_back = from_bytes<OuterV5[>..]>(to_bytes(ov_arr));

    // 5. Optional fat-ref null check (codegen_nodes L108, L167) & ?? global kill (typecheck_exprs L1955)
    var opt_rz: i64[>..]? = null;
    let rz_is_null = (opt_rz == null);
    g_opt5 .= g_p5[0];
    var p_none: i64? = null;
    var gk_val: i64 = 0;
    if g_opt5 { gk_val = p_none ?? kill_g5(); }

    // 6. own_task on already-erased task (typecheck_calls L724, L733-739)
    let et1: task<i64> = own_task(async_t5());
    let et2 = own_task(et1);
    let etv = et2.join();

    // 7. Named-arg overload backtrack (L340-342), redundant & warn (L1295), varmode generic (L2378)
    let ovn = overload_named(b: 3, a: 4);
    var rx: i64 = 5;
    let rw = take_ref_warn(&rx);
    var me5: MatchRefE.. = MatchRefE.Two;
    let vmg = take_varmode_gen(me5);

    // 8. Div hoist + RefdLocals + RootRef + InitOrder + Loop RF + Stmts + Parser modifiers
    let dh = div_hoist_and_refd(5, true);
    let gr5 = use_root_ref5(g_root5);
    let lrf = loop_early_rf(true);
    let ios = init_order_safe_all(1, 2, 1.5);
    let sx = stmt_extra_exprs(6);
    let pm = dep_c_abs(-3) + (exp_pure5(1) as i32) + (exp_cf_pure5(1) as i32);

    print(nv.len, " ", nu.len, " ", hs_arr[0].a, " ", tnf3.tag, " ", tnf3.items.len, " ",
          items.len, " ", ov_back.len, " ", rz_is_null, " ", gk_val, " ", etv, " ",
          ovn, " ", rw, " ", vmg, " ", dh, " ", gr5, " ", lrf, " ", ios, " ", sx, " ", pm);
}
""",
        "1 1 8 9 1 2 1 true 33 7 7 5 1 50 5 55 22 6 8\n",
    ),
    (
        "w5_top_level_multi_and_guard",
        """
fn pair5() -> i64, i64 { return 4, 6; }
let a5, b5 = pair5();
guard a5 == 4;
print(a5 + b5);
""",
        "10\n",
    ),
    (
        "w6_codegen_and_types_mega",
        """
const F6: f64 = 5;
var g_p6: i64[>..] = [10, 20, 30];
var g_idx_a6: i64[>..] = [1, 2, 3, 4];
var g_idx_b6: i64[>..] = [5, 6, 7, 8];
struct OptPool6 { p: i64&<u32 in g_p6>? }
struct MutRel6 { p: i64&<u32 in g_p6> }
struct PadGen6<T> { pad, x: T }
struct Box6<T> { v: T }
struct FoTask6 { x: i64, a: i64[>..] }
enum PlainE6 { One { n: i64 }, Two }
struct VarWithEnum6 { v: varint, e: PlainE6 }
struct RefBox6 { r: i64& }
struct VarS6 { v: varint, x: i64 }
root struct GlbRoot6 { a: i64[>..], b: i64 }
var g_r6: GlbRoot6 = GlbRoot6 { a: [1], b: 2 };

fn touch_r6() { g_r6.a.push(9); }
fn use_r6(r: GlbRoot6&) -> i64 { touch_r6(); r.a.len }
fn take_plain6(a: i64[>..]&) -> i64 { a.len }
fn id_u8_6(x: i64) -> i64 { x }
fn eq_cb1(a: fn[1](i64) -> i64, b: fn[1](i64) -> i64) -> bool { a == b }
fn chk_opt_rz6(r: const i64[>..]?) -> bool {
    let q: const i64[>..]? = r ?? null;
    !q
}
fn take_empty6(x: i64[0]) -> i64 { x.len }
fn take_box6<T>(b: T) -> i64 { 1 }
fn pair6() -> i64, i64 { return 3, 4; }
fn read_ref6(p: i64&) -> i64 { p }
fn pick_slice6(p: (i64[:])?, a: i64[2]&) -> i64[:] { p ?? a[..] }
fn pick_holder6(p: RefBox6?, x: i64&) -> RefBox6 { p ?? RefBox6 { r: x } }
fn match_u32_6(x: u32) -> i64 { match x { 0..10 => 1, _ => 2 } }
fn bce_const_idx6(s: u8[:]) -> i64 {
    var acc: i64 = 0;
    var i: i64 = 0;
    while i < s.len {
        acc += s[0];
        i++;
    }
    acc
}
deprecated pure fn dep_pure6(x: i64) -> i64 { x + 1 }

async fn async_one6() -> i64 { await yield_now(); 7 }
async fn ret_fo6() -> FoTask6 { await yield_now(); FoTask6 { x: 2, a: [5, 6] } }
async fn ret_var_u8_6() -> u8[] { await yield_now(); "hi" }
async fn ret_rz_u8_6() -> u8[>..] { await yield_now(); "abc" }
async fn opt_recv_async6(p: Box6<i64>?) -> i64 {
    fn read_b(b: Box6<i64>&, k: i64) -> i64 { b.v + k }
    p?.read_b(await yield_now(1)) ?? 0
}
async fn pinned_destruct6() -> i64 {
    let a, b = pair6();
    await yield_now();
    read_ref6(a) + b
}
fn task_scope_early6(flag: bool) -> i64 {
    task_scope({ if flag { return 11; } async_one6() }) { s => s.join(0) }
}

fn main() {
    // 1. GenStrBytes varint > 127 bytes (codegen_values.h L1747-1760)
    let s_vi: u8[varint] = "0123456789012345678901234567890123456789012345678901234567890123456789012345678901234567890123456789012345678901234567890123456789";

    // 2. NullLit onto stack with want==nullptr (codegen_construct.h L512-517)
    var p_null_vi: i64&<varint in g_p6>? = null;
    assert(p_null_vi == null);

    // 3. RefTopsOk on local + global root (codegen_frames.h L89-91, L115-122)
    var loc_r6 = GlbRoot6 { a: [5, 6], b: 3 };
    let r6_loc = use_r6(loc_r6);
    let r6_glb = use_r6(g_r6);

    // 4. Reusable pool passed to plain resizable ref param (codegen_values.h L1080-1083)
    reusable var pool6: i64[>..] = [1, 2];
    let p6_len = take_plain6(pool6);

    // 5. Optional pool relref ?? (codegen_values.h L1270-1273) & varint pool relref == (codegen_types.h L1344)
    let op6 = OptPool6 { p: g_p6[0] };
    let v_op6 = op6.p ?? g_p6[1];
    var mr6 = MutRel6 { p: g_p6[0] };
    mr6.p .= g_p6[1];
    var vr1: i64&<varint in g_p6> = g_p6[0];
    var vr2: i64&<varint in g_p6> = g_p6[0];
    assert(vr1 == vr2);

    // 6. own_callable capturing fixed array (codegen_calls.h L239-241) & fn[1] == (codegen_types.h L1366)
    let arr2: i64[2] = [4, 5];
    let c_arr: fn[16](i64) -> i64 = own_callable(fn[a: i64[2] = arr2](x: i64) -> i64 { a[0] + a[1] + x });
    let c1: fn[1](i64) -> i64 = own_callable(id_u8_6);
    let c2: fn[1](i64) -> i64 = own_callable(id_u8_6);
    assert(eq_cb1(c1, c2));

    // 7. Render fixed-mode enum in bytes struct (codegen_render.h L234, L250-252)
    let vwe = VarWithEnum6 { v: 5, e: PlainE6.One { n: 9 } };
    let vwe_s: u8[>..] = str(vwe);

    // 8. Erased task<FoTask6>, task<u8[]>, and discarded/non-stack resizable join
    let t_fo: task<FoTask6> = own_task(ret_fo6());
    let fo_res = t_fo.join();
    let t_vu8: task<u8[]> = own_task(ret_var_u8_6());
    var out_rz6: u8[>..] = t_vu8.join();
    let rz_jlen = ret_rz_u8_6().join().len;
    let b6 = Box6<i64> { v: 10 };
    let ora = opt_recv_async6(b6).join() + opt_recv_async6(null).join();
    let pda = pinned_destruct6().join();
    let tse = task_scope_early6(true) + task_scope_early6(false);

    // 9. Optional fat-ref null check (codegen_nodes.h L108, L167) & fillvalues GenPtr (codegen_values.h L1664)
    var rz_arr6: i64[>..] = [1, 2];
    assert(chk_opt_rz6(null));
    assert(!chk_opt_rz6(rz_arr6));
    let fill_vs: VarS6[>..] = [VarS6 { v: 1, x: 2 }; 2];

    // 10. Empty fixed array, index unify, ?? slice/holder, PadGen, parser/types/bce extras
    let e0 = take_empty6([]);
    let i32_a = 1 as u32 in g_idx_a6;
    let i16_a = 2 as u16 in g_idx_a6;
    let i32_b = 1 as u32 in g_idx_b6;
    var flg = true;
    let u_same = if flg { i32_a } else { i16_a };
    let u_diff = if flg { i32_a } else { i32_b };
    var two_a: i64[2] = [7, 8];
    let sl6 = pick_slice6(null, two_a);
    var h_x: i64 = 4;
    let hb6 = pick_holder6(null, h_x);
    let pg6 = PadGen6 { 42 };
    let errdefer = 1;
    let cmp_bt = (b6.v < 20 && 3 > 1);
    let tb6 = take_box6<Box6<i64>>(b6);
    var pend6 = [];
    pend6.append(g_idx_a6[0..2]);
    let bv6 .= bytes_of(two_a);
    let ix_warn = g_idx_a6.index_of(&g_idx_a6[1]);
    let u32_m = match_u32_6(3);
    let bce_c = bce_const_idx6("AA");

    print(s_vi.len, " ", r6_loc, " ", r6_glb, " ", p6_len, " ", v_op6, " ", mr6.p, " ",
          c_arr(1), " ", vwe_s.len, " ", fo_res.a.len, " ", out_rz6.len, " ",
          rz_jlen, " ", ora, " ", pda, " ", tse, " ", fill_vs.len, " ", e0, " ",
          u_same, " ", u_diff, " ", sl6.len, " ", hb6.r, " ", pg6.x, " ", errdefer, " ",
          cmp_bt, " ", tb6, " ", pend6.len, " ", bv6.len, " ", ix_warn, " ", u32_m, " ",
          bce_c, " ", dep_pure6(1), " ", F6 as i64);
}
""",
        "130 2 3 2 10 20 10 29 2 2 3 11 7 18 2 0 1 1 2 4 42 1 true 1 2 16 1 1 130 2 5\n",
    ),
    (
        "w7_final_s1_clusters",
        """
var g_p7: i64[>..] = [10, 20, 30];
struct ViPair7 { a: i64&<varint in g_p7> }
struct FoTask7 { x: i64, a: i64[>..] }
struct VarS7 { v: varint, x: i64 }
root struct RootI7 { a: i64[>..] }
root struct RootU7 { s: u8[>..] }
var g_ri7: RootI7 = RootI7 { a: [1, 2] };
var g_ru7: RootU7 = RootU7 { s: "ab" };
var g_vi7: VarS7 = VarS7 { v: 1, x: 2 };

fn take_vi_str7(s: u8[varint]) -> i64 { s.len }
fn touch_ri7() -> i64 { g_ri7.a.push(9); g_ri7.a.len }
fn touch_ru7() -> i64 { g_ru7.s.push(65); g_ru7.s.len }
fn touch_vi7() -> i64 { g_vi7.x }
fn use_ri7(r: RootI7&) -> i64 {
    r.a.push(3);
    let a = touch_ri7();
    let b = touch_ru7();
    let c = touch_vi7();
    r.a.push(4);
    r.a.len + a + b + c
}
async fn nosusp_fo7() -> FoTask7 { FoTask7 { x: 1, a: [2, 3] } }
async fn nosusp_vu8_7() -> u8[] { "hi" }
async fn nosusp_rz_7() -> u8[>..] { "xyz" }
async fn nosusp_arg7(x: i64) -> i64 { x }
fn ret_uncond_scope7() -> i64 {
    task_scope(nosusp_arg7(if true { return 42; } else { 0 })) { s => s.join(0) }
}
fn ov_empty7(x: i64[0]) -> i64 { x.len + 10 }
fn lit_adapt7(k) -> u32 {
    var u: u32 = 1;
    let b = if u > 0 { k } else { u };
    let c: u32 = k + u;
    b + c
}
fn pick_ref7(p: u64&) -> u64& { p }
fn div_refd_all7(a: u64[4]&, d: u64, flg: bool) -> u64 {
    var x: u64 = 1;
    var y: u64 = 2;
    let sr .= a[0..2];
    let rr .= pick_ref7(x);
    var s: u64 = sr[0] + rr + (if flg { y } else { x });
    for i in 0..4 {
        a[0..4][0] = i as u64;
        s += a[i] / d;
    }
    s
}
struct KillBox7 { p: i64? }
fn do_kill7(b: KillBox7&) -> bool { b.p .= null; true }
fn do_kill_val7(b: KillBox7&) -> i64 { b.p .= null; 5 }
struct NestBox7<T> { v: T }
fn id_nb7<T>(b: T) -> i64 { 1 }

fn main() {
    // 1. GenStrBytes varint > 127 bytes via rvalue const u8[varint]& (codegen_values.h L1747-1760)
    let vi_len = take_vi_str7("0123456789012345678901234567890123456789012345678901234567890123456789012345678901234567890123456789012345678901234567890123456789");

    // 2. EqFn on pool-relref struct field (codegen_types.h L1342-1344) & u64-len var array == (L1542-1543)
    let vp1 = ViPair7 { a: g_p7[0] };
    let vp2 = ViPair7 { a: g_p7[0] };
    assert(vp1 == vp2);
    let u64_a: i64[u64] = [1, 2];
    let u64_b: i64[u64] = [1, 2];
    assert(u64_a == u64_b);

    // 3. RefTopsOk global_may_alias on RootI7, RootU7, VarS7 (codegen_frames.h L89-90, L115-121)
    var loc_ri = RootI7 { a: [7] };
    let ri_sum = use_ri7(loc_ri);

    // 4. Non-suspending async fn returning FrameObj / u8[] / u8[>..] (codegen_emit.h L1188,1193,1206; task_flow L99-101,133-134)
    let tf: task<FoTask7> = own_task(nosusp_fo7());
    let fr = tf.join();
    let tv: task<u8[]> = own_task(nosusp_vu8_7());
    var rz_out: u8[>..] = tv.join();
    let rz_len = nosusp_rz_7().join().len;
    let sc_ret = ret_uncond_scope7();

    // 5. own_callable capturing limited array + fixed array (codegen_calls.h L239-241)
    let lim4: u8[..4] = "ab";
    let arr2: i64[2] = [3, 4];
    let cb_mix: fn[32](i64) -> i64 = own_callable(fn[l: u8[..4] = lim4, a: i64[2] = arr2](x: i64) -> i64 { l.len + a[0] + a[1] + x });

    // 6. Overloaded [] (typecheck_exprs.h L1342-1345), lit_adapt (L1723, typecheck_flow L1106-1110), && / ?? kills (L1900,1959)
    let oe = ov_empty7([]);
    let la = lit_adapt7(5);
    var ka: i64[>..] = [1, 2];
    var kb = KillBox7 { p: ka[0] };
    let _k1 = do_kill7(kb) && do_kill7(kb);
    var opt_n7: i64? = null;
    kb.p .= ka[0];
    let _k2 = opt_n7 ?? do_kill_val7(kb);
    ka = [];

    // 7. RefdLocals + HoistDivisors all() & SliceExpr (codegen_stmts.h L294-296,306-307,359-361)
    var au7: u64[4] = [10, 20, 30, 40];
    let dr7 = div_refd_all7(au7, 5, true);

    // 8. var byteview slice (typecheck_builtins.h L1773-1774), bare Ident < backtrack & >> split (parser.h L2175,2484)
    var bv7: const u8[:] = bytes_of(arr2);
    let px: i64 = 1;
    let py: i64 = 2;
    let pz: i64 = 3;
    let pw: i64 = 1;
    let bt7 = px < py && pz > pw;
    let nb_v: NestBox7<NestBox7<i64>> = NestBox7 { v: NestBox7 { v: 9 } };
    let nb_r = id_nb7<NestBox7<NestBox7<i64>>>(nb_v);

    print(vi_len, " ", ri_sum, " ", fr.a.len, " ", rz_out.len, " ", rz_len, " ", sc_ret, " ",
          cb_mix(1), " ", oe, " ", la, " ", _k1, " ", _k2, " ", dr7, " ", bv7.len, " ", bt7, " ", nb_r);
}
""",
        "130 11 2 2 3 42 10 10 11 true 5 31 16 true 1\n",
    ),
    (
        "w8_codegen_opt_bce_mega",
        """/*OPT2*/
var g_pool8: i64[>..] = [10, 20, 30];
reusable var g_reus8: i64[>..] = [];
var g_rpool8: NodeRel8[>..] = [];
struct NodeRel8 {
    val: i64,
    next64: NodeRel8&<u64 in g_rpool8>?,
}
struct VarOptRel8 {
    s: u8[varint],
    p1: NodeRel8&<u16 in g_rpool8>?,
    p2: NodeRel8&<varint in g_rpool8>?,
}
struct BigVar8 {
    a: i64[10],
}
enum FixBig8 {
    Big { v: BigVar8 },
    Small { n: i64 },
}
struct WrapFixEnum8 {
    s: u8[varint],
    e: FixBig8,
}
struct WithPre8 {
    h: i64,
    items: i64[>..],
}
struct Empty8 {}
struct VarSpread8 {
    a: i64,
    v: varint,
    s: u8[varint],
}
root struct RootA8 {
    a: i64[>..],
}
root struct RootB8 {
    b: u8[>..],
}
var g_rb8 = RootB8 { b: "hi" };
var g_ra8 = RootA8 { a: [1, 2] };
fn touch_rb8() -> i64 { g_rb8.b.len }
fn touch_ra8() -> i64 { g_ra8.a.len }
fn root_cache_test8(r: RootA8&) -> i64 {
    let x = touch_rb8();
    r.a.push(9);
    let y = touch_ra8();
    r.a.len + x + y
}
fn take_vi_str8(s: u8[varint]) -> i64 { s.len }
fn take_plain_ref8(a: i64[>..]&) -> i64 { a.len }
fn take_pref8(p: i64[>..]&) -> i64 {
    let _ = p.alloc_ref(7);
    take_plain_ref8(p)
}
struct RefHolder8 { p: i64& }
fn copy_holder8(h: RefHolder8) -> i64 {
    let c = copy(h);
    c.p
}
fn ret_pair8() -> i64, i64 { return 3, 4; }
fn fwd_pair8() -> i64, i64 { return ret_pair8(); }
fn opt_diverge_tail8(x: i64) -> i64 {
    let r = {
        if true { return x + 5; } else { print("never"); }
        99
    };
    r
}
fn reassoc_test8(a: i64[:]) -> f64 {
    var acc: f64 = 0.0;
    var k: i64 = 0;
    var side: i64 = 0;
    let sr: i64& = side;
    var i: i64 = 0;
    while i < a.len {
        k++;
        let _ = &side;
        if i == 0 && a.len > 0 {
            let s = a[..];
            sr = s.len;
        }
        acc = acc + a[i];
        i++;
    }
    acc + k + sr
}
fn bce_many_lins8(a: i64[:], n: i64) -> i64 {
    var s: i64 = 0;
    if n >= 0 && n * 2 + 40 < a.len {
        s += a[n * 2 + 1] + a[n * 2 + 2] + a[n * 2 + 3] + a[n * 2 + 4];
        s += a[n * 2 + 5] + a[n * 2 + 6] + a[n * 2 + 7] + a[n * 2 + 8];
        s += a[n * 2 + 9] + a[n * 2 + 10] + a[n * 2 + 11] + a[n * 2 + 12];
        s += a[n * 2 + 13] + a[n * 2 + 14] + a[n * 2 + 15] + a[n * 2 + 16];
        s += a[n * 2 + 17] + a[n * 2 + 18] + a[n * 2 + 19] + a[n * 2 + 20];
        s += a[n * 2 + 21] + a[n * 2 + 22] + a[n * 2 + 23] + a[n * 2 + 24];
        s += a[n * 2 + 25] + a[n * 2 + 26] + a[n * 2 + 27] + a[n * 2 + 28];
        s += a[n * 2 + 29] + a[n * 2 + 30] + a[n * 2 + 31] + a[n * 2 + 32];
        s += a[n * 2 + 33] + a[n * 2 + 34] + a[n * 2 + 35] + a[n * 2 + 36];
    }
    s
}
fn pick_ref8(a: i64&, b: i64&, f: bool) -> i64& { if f { a } else { b } }
fn div_hoist_extra8(d: u64, arr: i64[:]) -> u64 {
    var sum: u64 = 0;
    var e: FixBig8.. = FixBig8.Small { n: 3 };
    var p = 1;
    var q = 2;
    for i in 0..4 {
        let sl .= arr[..];
        match e {
            Small &sv => { sum += (sv.n as u64) / ((d as i32) as u64); },
            Big _ => {},
        }
        let pr .= pick_ref8(p, q, i % 2 == 0);
        pr = i;
        sum += (sl.len as u64) / d;
    }
    sum + (p as u64) + (q as u64)
}
const F_INT8: f64 = 3;
fn redundant_amp_fn8(a: i64[>..]&) -> i64 { a.len }
fn idx_widen8(i: u16 in g_pool8) -> u32 in g_pool8 { i }
fn expr_stmts8(x: i64) -> i64 {
    -x;
    x + 1;
    x as f64;
    var v = x;
    { v = v + 1; }
    { v++; }
    { fn inner8() -> i64 { 1 } }
    v
}
fn main() {
    // 1. GenStrBytes > 127 bytes with u8[varint]
    let big_s = take_vi_str8("0123456789012345678901234567890123456789012345678901234567890123456789012345678901234567890123456789012345678901234567890123456789ab");
    // 2. VarOptRel8 null optional relative ref fields + 64-bit rel ref check
    g_rpool8.push(NodeRel8 { val: 7, next64: null });
    let vor = VarOptRel8 { s: "k", p1: null, p2: null };
    let r64_ok = if g_rpool8[0].next64 != null { 1 } else { 0 };
    // 3. Large fixed-mode enum constructed onto stack + rendered from bytes loc
    let we = WrapFixEnum8 { s: "w", e: FixBig8.Big { v: BigVar8 { a: [1; 10] } } };
    var render_buf: u8[>..] = [];
    format(render_buf, we.e);
    // 4. RzShape fixed prefix + EmitRzCopy
    var wp1 = WithPre8 { h: 5, items: [1, 2, 3] };
    let wp2 = copy(wp1);
    // 5. Empty struct
    let emp = Empty8 {};
    let emp_sz = 1;
    // 6. VarSpread with local value + varint field
    let vs1 = VarSpread8 { a: 1, v: 42, s: "ab" };
    let vs2 = VarSpread8 { s: "cd", v: 42, ..vs1 };
    // 7. Root cache + aliasing/non-aliasing root globals
    var lr = RootA8 { a: [10] };
    let rc = root_cache_test8(lr);
    // 8. u64 checked cast to i32
    let u64v: u64 = 55;
    let cval: i32 = u64v as i32;
    // 9. Resizable optional ref null check
    var rz_opt: i64[>..]&? = null;
    let rz_is_null = rz_opt == null;
    // 10. Copy holder + forward multi-ret + opt_diverge + reassoc + bce_many_lins + div_hoist + expr_stmts
    var hx = 8;
    let ch = copy_holder8(RefHolder8 { p: hx });
    let fa, fb = fwd_pair8();
    let od = opt_diverge_tail8(10);
    var big_arr: i64[50] = [1; 50];
    let re = reassoc_test8(big_arr[..4]);
    let bl = bce_many_lins8(big_arr[..], 1);
    let dh = div_hoist_extra8(2, big_arr[..4]);
    let es = expr_stmts8(4);
    let zarr: i64[0] = [];
    var idx0 = 0 as u16 in g_pool8;
    let idx1 = idx_widen8(idx0);
    // 11. Parser backtrack on dot < comparison
    let bt_cmp = vor.s.len < 10 && wp2.h > 0;
    // 12. && and ?? with partial kills
    var ko1: i64? = hx;
    var ko2: i64? = hx;
    let k_and = (ko1 != null) && ({ ko2 .= null; true });
    let k_qq = ko2 ?? ({ ko1 .= null; 7 });
    // 13. Redundant & warning on non-fixed lvalue + reusable pool ref decay
    var ra_arr: i64[>..] = [1, 2];
    let ra_n = redundant_amp_fn8(&ra_arr);
    // 14. Reusable pool ref to plain ref
    let pr_n = take_pref8(g_reus8);
    // 15. Expansion float from int const
    var fi_ok = 0;
    const if F_INT8 == 3.0 { fi_ok = 1; }
    // 16. Struct empty use
    let _ = emp;
    print(big_s, " ", r64_ok, " ", render_buf.len > 0, " ", wp2.items.len, " ", emp_sz, " ",
          vs2.v, " ", rc, " ", cval, " ", rz_is_null, " ", ch, " ", fa + fb, " ", od, " ",
          re as i64, " ", bl, " ", dh, " ", es, " ", zarr.len, " ", idx1, " ", bt_cmp, " ",
          k_and, " ", k_qq, " ", ra_n, " ", pr_n, " ", fi_ok);
}
""",
        "132 0 true 3 1 42 6 55 true 8 7 15 12 36 17 6 0 0 true true 7 2 1 1\n",
    ),
    (
        "w8b_o0_codegen_deep",
        """
var g_pool8b: i64[>..] = [10, 20, 30];
reusable var g_reus8b: i64[>..] = [];
var g_rpool8b: NodeRel8b[>..] = [];
struct NodeRel8b {
    val: i64,
    next64: NodeRel8b&<u64 in g_rpool8b>?,
    next16: NodeRel8b&<u16 in g_rpool8b>?,
}
struct BigVar8b {
    a: i64[40],
}
enum FixBig8b {
    Big { v: BigVar8b },
    Small { n: i64 },
}
struct WrapFixEnum8b {
    s: u8[varint],
    e: FixBig8b,
}
struct WithPre8b {
    h: i64,
    items: i64[>..],
}
struct Empty8b {}
root struct RootA8b {
    a: i64[>..],
}
root struct RootB8b {
    b: u8[>..],
}
var g_rb8b = RootB8b { b: "hi" };
var g_ra8b = RootA8b { a: [1, 2] };
var g_d8b: u64 = 2;
var g_n8b: i64 = 4;
recursive fn touch_rb8b() -> i64 { g_rb8b.b.len }
recursive fn touch_ra8b() -> i64 { g_ra8b.a.len }
fn root_cache8b(r: RootA8b&) -> i64 {
    var acc: i64 = 0;
    for i in 0..2 {
        r.a.push(i);
        acc += touch_rb8b();
        r.a.push(i + 10);
        acc += touch_ra8b();
    }
    acc + r.a.len
}
fn take_vi_str_ref8b(s: const u8[varint]) -> i64 { s.len }
fn copy_pre_ref8b(x: WithPre8b&) -> WithPre8b { copy(x) }
fn fmt_wrap8b(w: WrapFixEnum8b&) -> i64 {
    var b: u8[>..] = [];
    format(b, w.e);
    b.len
}
fn pref_to_rref8b(p: i64[>..]&) -> i64 {
    let _ = p.alloc_ref(7);
    var opt_r: i64[>..]&? = p;
    if opt_r != null { opt_r.len } else { 0 }
}
fn div_hoist8b(d: u64, n: i64, arr: i64[:]) -> u64 {
    var sum: u64 = 0;
    var e: FixBig8b.. = FixBig8b.Small { n: 6 };
    var p = 1;
    for i in 0..n {
        let sl .= arr[..];
        match e {
            Small &sv => { sum += (sv.n as u32) / (d as u32); },
            Big _ => {},
        }
        p += 1;
        sum += (sl.len as u64) / d;
    }
    sum + (p as u64)
}
fn bce_many_lins8b(a: i64[:], n: i64) -> i64 {
    var s: i64 = 0;
    if n >= 0 && n * 42 < a.len {
        s += a[n * 2] + a[n * 3] + a[n * 4] + a[n * 5] + a[n * 6];
        s += a[n * 7] + a[n * 8] + a[n * 9] + a[n * 10] + a[n * 11];
        s += a[n * 12] + a[n * 13] + a[n * 14] + a[n * 15] + a[n * 16];
        s += a[n * 17] + a[n * 18] + a[n * 19] + a[n * 20] + a[n * 21];
        s += a[n * 22] + a[n * 23] + a[n * 24] + a[n * 25] + a[n * 26];
        s += a[n * 27] + a[n * 28] + a[n * 29] + a[n * 30] + a[n * 31];
        s += a[n * 32] + a[n * 33] + a[n * 34] + a[n * 35] + a[n * 36];
        s += a[n * 37] + a[n * 38] + a[n * 39] + a[n * 40] + a[n * 41];
    }
    s
}
struct RefH8b { p: i64& }
fn make_h8b(x: i64&) -> RefH8b { RefH8b { p: x } }
fn take_z8b(a: i64[0]) -> i64 { a.len }
fn take_u32_idx8b(i: u32 in g_pool8b) -> i64 { g_pool8b[i] }
fn expr_stmts8b(x: i64) -> i64 {
    -x;
    x + 1;
    x as f64;
    var v = x;
    let r1 = { v = v + 1; v };
    let r2 = { v++; v };
    { fn inner8b() -> i64 { 1 } }
    r1 + r2
}
fn main() {
    // 1. GenStrBytes > 127 bytes via const u8[varint]&
    let s_len = take_vi_str_ref8b("0123456789012345678901234567890123456789012345678901234567890123456789012345678901234567890123456789012345678901234567890123456789ab");
    // 2. Non-null u64 & u16 rel refs (codegen_construct.h L137-140, codegen_values.h L1270-1273)
    g_rpool8b.push(NodeRel8b { val: 7, next64: null, next16: null });
    g_rpool8b.push(NodeRel8b { val: 8, next64: g_rpool8b[0], next16: g_rpool8b[0] });
    let n16 .= g_rpool8b[1].next16;
    let rel_ok = if n16 != null { n16.val } else { 0 };
    // 3. Large >256B fixed-mode variant onto DK_STACK (codegen_construct.h L742-746)
    var bigs: FixBig8b[>..] = [FixBig8b.Big { v: BigVar8b { a: [1; 40] } }];
    // 4. Render fixed-mode enum from BytesLoc (codegen_render.h L234, L250-252)
    let we = WrapFixEnum8b { s: "w", e: FixBig8b.Small { n: 9 } };
    let flen = fmt_wrap8b(we);
    // 5. EmitRzCopy + RzShape via ref param (codegen_construct.h L837-840, L931-936)
    var wp = WithPre8b { h: 5, items: [1, 2, 3] };
    let wp2 = copy_pre_ref8b(wp);
    // 6. Empty struct local (codegen_construct.h L1225-1226)
    var em: Empty8b = Empty8b {};
    let _ = em;
    // 7. Root cache across recursive helpers (codegen_frames.h L89-91, L115-122)
    var lr = RootA8b { a: [10] };
    let rc = root_cache8b(lr);
    // 8. Reusable pool ref to plain ref (codegen_values.h L1080-1083) + opt resz null (codegen_nodes.h L108)
    let pr = pref_to_rref8b(g_reus8b);
    var rzo: i64[>..]&? = null;
    let rzn = rzo == null;
    // 9. Runtime divisor hoisting + bce_many_lins + expr_stmts at -O0
    var big_arr: i64[50] = [1; 50];
    let dh = div_hoist8b(g_d8b, g_n8b, big_arr[..4]);
    let bl = bce_many_lins8b(big_arr[..], 1);
    let es = expr_stmts8b(3);
    // 10. rightkills in && and ?? (typecheck_exprs.h L1900-1903, L1959-1962)
    var ka: i64[>..<] = [1, 2];
    let rk1 = ({ ka.clear(); true }) && true;
    var kopt: u8? = null;
    let rk2 = ({ ka.clear(); kopt }) ?? (9 as u8);
    // 11. copy(rvalue holder), empty [], u16->u32 idx widen
    var hx = 4;
    var h_loc = make_h8b(hx);
    let ch = copy(h_loc).p;
    let zl = take_z8b([]);
    let ix16 = 0 as u16 in g_pool8b;
    let iv = take_u32_idx8b(ix16);
    print(s_len, " ", rel_ok, " ", bigs.len, " ", flen > 0, " ", wp2.items.len, " ",
          rc, " ", pr, " ", rzn, " ", dh, " ", bl, " ", es, " ", rk1, " ", rk2, " ",
          ch, " ", zl, " ", iv);
}
""",
        "132 7 1 true 3 13 1 true 25 40 9 true 9 4 0 10\n",
    ),
    (
        "w8c_o2_codegen_mega",
        """/*EMIT_O2*/
reusable var g_pool8c: i64[>..] = [10, 20, 30];
var g_arr4_8c: i64[>..] = [1, 2, 3, 4];

root struct RootA8c { a: i64[>..], b: u8[>..] }
root struct RootB8c { x: f64[>..], y: i32[>..] }
struct VarS8c { s: u8[] }
var g_ra8c: RootA8c = RootA8c { a: [1, 2], b: "ab" };
var g_rb8c: RootB8c = RootB8c { x: [1.5], y: [3] };
var g_vs8c: VarS8c = VarS8c { s: "hi" };

recursive fn touch_rb8c(n: i64) -> i64 {
    if n <= 0 { return g_rb8c.y.len; }
    g_rb8c.y.push(n as i32);
    return touch_rb8c(n - 1);
}
recursive fn touch_ra8c(n: i64) -> i64 {
    if n <= 0 { return g_ra8c.a.len; }
    g_ra8c.a.push(n);
    return touch_ra8c(n - 1);
}
recursive fn touch_vs8c(n: i64) -> i64 {
    if n <= 0 { return g_vs8c.s.len; }
    return touch_vs8c(n - 1);
}
recursive fn root_cache8c(r: RootA8c&, n: i64) -> i64 {
    if n <= 0 { return r.a.len; }
    r.a.push(n);
    return touch_rb8c(0) + touch_ra8c(0) + touch_vs8c(0) + root_cache8c(r, n - 1);
}

fn mk2_vi8c() -> u8[varint] {
    return "012345678901234567890123456789012345678901234567890123456789012345678901234567890123456789012345678901234567890123456789012345678901";
}
fn take_lim8c(s: u8[..200]) -> i64 { return s.len; }

enum FixEnum8c { A { v: i64 }, B { w: i64 } }
fn get_ref8c(x: i64[4]&) -> i64[4]& { x }

recursive fn div_reassoc8c(xs: i64[:], d: u64, c: i64, n: i64) -> i64 {
    if n <= 0 { return 0; }
    var acc: i64 = 0;
    {
        var fe: FixEnum8c.. = FixEnum8c.A { v: 11 };
        var arr: i64[4] = [1, 2, 3, 4];
        var k: i64 = 0;
        let rref .= arr[0..2];
        let rcond .= get_ref8c(arr);
        match fe {
            .A &a => { acc += a.v; },
            .B b => { acc += b.w; }
        }
        var i: i64 = 0;
        while i < xs.len {
            let q = (xs[i] as u32) / (d as u32);
            acc = acc + (xs[i] + c) + q;
            get_ref8c(arr)[0] = i;
            arr[0..2][1] = i;
            k++;
            let p = &k;
            acc += p + (-n);
            i += 1;
        }
        acc += rref.len + rcond[0];
    }
    return acc + div_reassoc8c(xs, d, c, n - 1);
}

struct SelfN8c { v: i64, p: SelfN8c&<u32> }
fn mk_pair_rel8c() -> i64, SelfN8c { return 1, SelfN8c { v: 7, p: self }; }
fn fwd_pair_rel8c() -> i64, SelfN8c { return mk_pair_rel8c(); }

fn named_h8c(a: i64 = 1, b: i64 = 2) -> i64 { a + b }
var g_cyc8c: i64[>..<] = [1, 2, 3];
recursive fn cyc_a8c(n: i64) -> i64 {
    let x = named_h8c(b: n, a: 1);
    if n <= 0 { return x + g_cyc8c[0]; }
    if n == 1 { g_cyc8c.pop(); }
    return cyc_b8c(n - 1);
}
recursive fn cyc_b8c(n: i64) -> i64 {
    if n <= 0 { return 0; }
    return cyc_a8c(n - 1);
}
recursive fn rec_multi8c(n: i64) -> i64[>..], i64 {
    if n <= 0 { return [1, 2], 9; }
    return rec_multi8c(n - 1);
}
recursive fn rec_break8c(n: i64) -> i64[>..] {
    loop {
        if n <= 0 { break [1, 2]; }
        break rec_break8c(n - 1);
    }
}

async fn t_var8c() -> u8[] { await yield_now(); return "hello"; }
async fn t_await_var8c() -> i64 {
    let tv: u8[>..] = await t_var8c();
    return tv.len;
}

fn stmt_forms8c(k: i64) -> i64 {
    var y = k;
    -y;
    y + 1;
    y as u64;
    return y;
}

fn main() {
    var ra = RootA8c { a: [1], b: "x" };
    let rc = root_cache8c(ra, 1);
    let b: u8[..200] = mk2_vi8c();
    let tl = take_lim8c(mk2_vi8c());
    let dr = div_reassoc8c([10, 20, 30], 7, 5, 1);
    let a, sn = fwd_pair_rel8c();
    let ca = cyc_a8c(2);
    let rm, ri = rec_multi8c(1);
    let rb = rec_break8c(1);
    let tv = t_await_var8c().join();
    let sf = stmt_forms8c(3);
    print(rc, " ", b.len, " ", tl, " ", dr, " ", a, " ", sn.p.v, " ", ca, " ", rm.len, " ", ri, " ", rb.len, " ", tv, " ", sf);
}
""",
        "7 132 132 100 1 7 2 2 9 2 5 3\n",
    ),
    (
        "w8d_mega_o2",
        """/*EMIT_O2*/
struct Box8d<T> { v: T }
struct PoolNode8d {
    val: i64,
    next: PoolNode8d&<u32 in g_p8d>?,
}
var g_p8d: PoolNode8d[>..] = [];
var g_arr8d: i64[>..] = [10, 20, 30, 40];
let g_neg8d: i64 = -7;

fn min8d(x: i64, y: i64) -> i64 {
    if x < y { return x; }
    return y;
}
fn get_arr8d(a: i64[4]&) -> i64[4]& { return a; }
fn reassoc_minmax8d(a: i64[4]&, k: i64) -> i64 {
    var acc: i64 = 100;
    var cnt: i64 = 0;
    var z: i64 = 3;
    for i in 0..4 {
        a[0..2][0] = 1;
        get_arr8d(a)[1] = 2;
        cnt++;
        let p .= &z;
        acc = min8d(min8d(acc, a[i]), k + p);
    }
    return acc + cnt;
}
fn loop_unary_bound8d(a: i64[:], neg_n: i64) -> i64 {
    var s: i64 = 0;
    let lim = -neg_n;
    if lim >= 0 && lim <= a.len {
        for i in 0..lim {
            s += a[i];
        }
    }
    return s;
}
fn dead_tail8d(k: i64) -> i64 {
    let fl = true;
    if k > 0 {
        return {
            if fl { return k + 1; }
            999
        };
    }
    return 0;
}
fn take_bound8d(b: u64 upto g_arr8d) -> u64 { return b; }

struct VarSp8d {
    a: i64,
    b: i64,
    s: u8[],
}
fn var_spread8d(src: VarSp8d&) -> i64 {
    let cp = VarSp8d { a: 9, s: "xy", ..src };
    return cp.a + cp.b + cp.s.len;
}
fn apply_it8d<F>(z: i64) -> i64 { return F(z); }
fn nested_fn_cb8d(x: i64) -> i64 {
    fn inner_add(v: i64) -> i64 { return v + 5; }
    return apply_it8d(x) { v => inner_add(v) };
}
struct SliceHold8d { sl: const i64[:] }
async fn task_hold8d(h: SliceHold8d) -> i64 {
    await yield_now();
    return h.sl.len;
}
async fn task_discard_stage8d() -> i64 {
    let _ = await yield_now(1);
    await yield_now();
    return 4;
}
fn parser_bt8d(a: Box8d<Box8d<i64>>, c: i64) -> bool {
    return a.v.v < c && c > 0;
}
fn main() {
    var arr4: i64[4] = [9, 8, 7, 6];
    let rm = reassoc_minmax8d(arr4, 50);
    let lu = loop_unary_bound8d(g_arr8d[..], -3);
    let dt = dead_tail8d(5);
    let idx: u32 in g_arr8d = 1 as u32 in g_arr8d;
    let bd = take_bound8d(idx);
    // Relative reference field assign (codegen_nodes.h L1170-1172)
    g_p8d.push(PoolNode8d { val: 11, next: null });
    g_p8d.push(PoolNode8d { val: 22, next: null });
    g_p8d[0].next .= g_p8d[1];
    let n0 .= g_p8d[0].next;
    let nxt_v = if n0 != null { n0.val } else { 0 };
    // Spread from local ref + signed resize
    var vs = VarSp8d { a: 1, b: 40, s: "hi" };
    let vsv = var_spread8d(vs);
    var dyn_a: i64[>..<] = [1, 2];
    var rsz: i64 = 4;
    dyn_a.resize(rsz, 9);
    // Nested fn, task holder, parser nested >> & backtrack
    let nf = nested_fn_cb8d(10);
    let th = task_hold8d(SliceHold8d { sl: g_arr8d[..] }).join();
    let td = task_discard_stage8d().join();
    let pb = parser_bt8d(Box8d<Box8d<i64>> { v: Box8d<i64> { v: 2 } }, 5);
    print(rm, " ", lu, " ", dt, " ", bd, " ", nxt_v, " ", vsv, " ", dyn_a.len, " ", nf, " ", th, " ", td, " ", pb, " ", g_neg8d);
}
""",
        "5 60 6 1 22 51 4 15 4 4 true -7\n",
    ),
    (
        "w8e_mega_o2",
        """/*EMIT_O2*/
struct PoolReq8e {
    val: i64,
    req: PoolReq8e&<u32 in g_pr8e>,
}
var g_pr8e: PoolReq8e[>..] = [];
struct WrapArr8e { inner: i64[>..] }
var g_wrap8e = WrapArr8e { inner: [10, 20] };
root struct RootE8e { a: i64[>..], b: u8[>..] }

fn root_alias8e(r: RootE8e&) -> i64 {
    g_wrap8e.inner.push(30);
    r.a.push(1);
    r.a.push(2);
    return r.a.len + g_wrap8e.inner.len;
}
async fn mk_rz8e() -> i64[>..] {
    await yield_now();
    return [1, 2, 3];
}
async fn await_rz_expr8e() -> i64 {
    let n = (await mk_rz8e()).len;
    return n;
}
fn mk_pair_bytes8e() -> u8[], i64 {
    return "abc", 7;
}
fn fwd_pair_bytes8e() -> u8[], i64 {
    let scratch: u8[>..] = "tmp";
    if scratch.len == 3 {
        return mk_pair_bytes8e();
    }
    return "z", 0;
}
fn kills_and_qq8e() -> i64 {
    var a: f64[>..<] = [1.0, 2.0];
    var b: f64[>..<] = [3.0, 4.0];
    a.clear();
    let r1 = (a.len == 0) && ({ b.clear(); true });
    var opt: i64? = null;
    a.clear();
    let r2 = opt ?? ({ b.clear(); 9 });
    return (if r1 { 1 } else { 0 }) + r2;
}
fn empty_ov8e(a: i64[0]) -> i64 { return a.len; }
fn move_and_chk8e(n: i64) -> i64 {
    var dst: i64[4] = [0, 0, 0, 0];
    let src: i64[2] = [5, 6];
    let dsl = dst[..2];
    dsl.move_from(src[..]);
    var ga: i64[>..] = [1, 2];
    let ok = ga.check_length(n);
    return dst[0] + dst[1] + ok;
}
fn shr_cmp8e(a: i64, b: i64) -> bool {
    return a < b >> 1;
}
fn main() {
    g_pr8e.push(PoolReq8e { val: 11, req: self });
    g_pr8e.push(PoolReq8e { val: 22, req: self });
    g_pr8e[0].req = g_pr8e[1];
    var rr = RootE8e { a: [5], b: "x" };
    let ra = root_alias8e(rr);
    let az = await_rz_expr8e().join();
    let bs, bi = fwd_pair_bytes8e();
    let kq = kills_and_qq8e();
    let eo = empty_ov8e([]);
    let mc = move_and_chk8e(2);
    let sc = shr_cmp8e(1, 8);
    print(g_pr8e[0].req.val, " ", ra, " ", az, " ", bs.len, " ", bi, " ", kq, " ", eo, " ", mc, " ", sc);
}
""",
        "22 6 3 3 7 10 0 13 true\n",
    ),
]


def run_error_case(td, idx, name, code, expect, extra_args):
    kfile = td / f"err_{idx}_{name}.k"
    kfile.write_text(code, encoding="utf-8")
    if extra_args:
        cmd = [K_EXE] + list(extra_args) + [str(kfile)]
    else:
        cmd = [K_EXE, "check", str(kfile)]
    r = run_cmd(cmd, cwd=td)
    out = r.stderr + "\n" + r.stdout
    if r.returncode == 0:
        return f"[FAIL] {name}: expected error containing {expect!r}, but succeeded"
    if expect and expect not in out:
        return f"[FAIL] {name}: expected {expect!r} in output, got:\n{out[:400]}"
    return None


def check_declaration_diagnostics(td):
    failures = []
    for name, line, col in (("extern_names_export", 5, 1),
                            ("zero_size_variant_literal_argument", 8, 10)):
        file = REPO_ROOT / "test/errors_tc" / (name + ".k")
        result = run_cmd([K_EXE, "check", "--diagnostics", "json", str(file)], cwd=td)
        errors = [d for d in json.loads(result.stdout) if d["severity"] == "error"]
        if (result.returncode != 1 or len(errors) != 1 or
                (errors[0]["line"], errors[0]["col"]) != (line, col) or
                not any("in fn main()" in rel["message"] for rel in errors[0].get("related", []))):
            failures.append(f"[FAIL] {name}: expected one contextual declaration error, got {errors!r}")
    return failures


def run_ok_case(td, idx, name, code, expect_out):
    kfile = td / f"ok_{idx}_{name}.k"
    kfile.write_text(code, encoding="utf-8")
    if "/*EMIT_O2*/" in code:
        cfile = td / f"ok_{idx}_{name}.c"
        re = run_cmd([K_EXE, "-O2", "-o", str(cfile), str(kfile)], cwd=td)
        if re.returncode != 0:
            return f"[FAIL] {name}: -O2 emit failed rc={re.returncode}\n{re.stderr}\n{re.stdout}"
    if "thread_spawn" in code:
        binf = td / f"ok_{idx}_{name}.bin"
        rb = run_cmd([K_EXE, "build", "-o", str(binf), str(kfile)], cwd=td)
        if rb.returncode != 0:
            return f"[FAIL] {name}: build failed rc={rb.returncode}\n{rb.stderr}\n{rb.stdout}"
        r = run_cmd([str(binf)], cwd=td)
    elif "/*OPT2*/" in code:
        r = run_cmd([K_EXE, "run", "-O2", str(kfile)], cwd=td)
    else:
        r = run_cmd([K_EXE, "run", str(kfile)], cwd=td)
    if r.returncode != 0:
        return f"[FAIL] {name}: run failed rc={r.returncode}\n{r.stderr}\n{r.stdout}"
    if expect_out is not None and r.stdout != expect_out:
        return f"[FAIL] {name}: stdout mismatch: got {r.stdout!r}, want {expect_out!r}"
    return None


def run_cli_and_shader_cases(td):
    failures = []

    def expect_cli(name, args, expect_rc_zero, expect_sub="", env=None):
        r = run_cmd([K_EXE] + args, cwd=td, env=env)
        out = r.stdout + "\n" + r.stderr
        ok_rc = (r.returncode == 0) if expect_rc_zero else (r.returncode != 0)
        if not ok_rc or (expect_sub and expect_sub not in out):
            failures.append(
                f"[FAIL] cli:{name}: rc={r.returncode} expect_zero={expect_rc_zero} "
                f"want={expect_sub!r} out={out[:400]!r}"
            )

    # 1. --dump & --roundtrip & --stacks on async yield_now + fixed array + void fn + padded/varint/refalias + alias varmode
    dump_k = td / "dump_prog.k"
    dump_k.write_text(
        """
struct Padded { a: u8, pad, v: varint, arr: i64[2] }
struct Box<T> { val: T }
enum PlainE { One { n: i64 }, Two }
type AliasE = PlainE;
var g_arr: i64[2] = [1, 2];
var g_dyn: u8[>..] = "init";
async fn y() { await yield_now(1); }
fn vfn() {}
fn take_ae(e: AliasE..&) -> i64 { match e { One &p => p.n, Two => 0 } }
fn main() {
    let p = Padded { a: 1, v: 42, arr: [3, 4] };
    let r .= g_arr;
    let b = Box<i64&> { val: g_arr[0] };
    var ae: AliasE.. = PlainE.One { n: 8 };
    vfn();
    y().join();
    print(p.v, r[0], b.val, g_dyn.len, take_ae(ae));
}
""",
        encoding="utf-8",
    )
    expect_cli("dump", ["--dump", str(dump_k)], True, "await yield_now(")
    expect_cli("roundtrip", ["--roundtrip", str(dump_k)], True)
    expect_cli("stacks", ["--stacks", "-o", str(td / "stks.c"), str(dump_k)], True)

    # 2. --debug-map & --natvis & --header (valid + unwritable path errors)
    expect_cli(
        "debugmap_natvis",
        [
            "--debug",
            "-o",
            str(td / "dbg.c"),
            "--debug-map",
            str(td / "dbg.json"),
            "--natvis",
            str(td / "dbg.natvis"),
            str(dump_k),
        ],
        True,
    )
    if not (td / "dbg.json").exists() or not (td / "dbg.natvis").exists():
        failures.append("[FAIL] cli:debugmap_natvis: files not created")
    else:
        nat = (td / "dbg.natvis").read_text(encoding="utf-8")
        if "<AutoVisualizer" not in nat:
            failures.append("[FAIL] cli:debugmap_natvis: missing AutoVisualizer in natvis")

    unwritable_parent = td / "unwritable_parent_file"
    unwritable_parent.write_text("x", encoding="utf-8")
    no_dir = str(unwritable_parent / "out")
    expect_cli("unwritable_out", ["-o", no_dir + ".c", str(dump_k)], False, "cannot write output file")
    expect_cli("unwritable_debugmap", ["--debug", "-o", str(td / "d1.c"), "--debug-map", no_dir + ".json", str(dump_k)], False, "cannot write debug map")
    expect_cli("unwritable_natvis", ["--debug", "-o", str(td / "d2.c"), "--natvis", no_dir + ".natvis", str(dump_k)], False, "cannot write natvis")

    exp_k = td / "exp_prog.k"
    exp_k.write_text("export fn add(a: i64, b: i64) -> i64 { a + b }\nfn main() {}\n", encoding="utf-8")
    expect_cli("unwritable_header", ["-o", str(td / "e1.c"), "--header", no_dir + ".h", str(exp_k)], False, "cannot write export header")

    # 3. --stack-reserve 1T & invalid size
    expect_cli("stack_1T", ["--stack-reserve", "1T", "-o", str(td / "st.c"), str(exp_k)], True)
    expect_cli("stack_bad", ["--stack-reserve", "0", "-o", str(td / "st2.c"), str(exp_k)], False)

    # 4. --target wasm32-wasip1 MSVC-style cc path error
    if os.name == "nt":
        msvc_cc = "clang-cl" if shutil.which("clang-cl") else "msvc"
        expect_cli("wasi_msvc_cc", ["build", "--target", "wasm32-wasip1", "--cc", msvc_cc, str(exp_k)], False, "MSVC-style")
    else:
        fake_cl = td / "cl.exe"
        fake_cl.write_text("#!/bin/sh\nexit 0\n", encoding="utf-8")
        fake_cl.chmod(0o755)
        expect_cli("wasi_msvc_cc", ["build", "--target", "wasm32-wasip1", "--cc", str(fake_cl), str(exp_k)], False, "MSVC-style")

    # 5. Missing stdlib diagnostic (src/program.h)
    imp_std = td / "imp_std.k"
    imp_std.write_text("import no_such_stdlib_mod_xyz;\nfn main() {}\n", encoding="utf-8")
    expect_cli("missing_stdlib", ["check", str(imp_std)], False, "no_such_stdlib_mod_xyz", env={"K_STDLIB": "/nonexistent_k_stdlib_dir"})

    # 6. Duplicate import diagnostic (src/program.h)
    (td / "mod_a.k").write_text("fn a() -> i64 { 1 }\n", encoding="utf-8")
    dup_imp = td / "dup_imp.k"
    dup_imp.write_text("import .mod_a;\nimport .mod_a;\nfn main() { mod_a::a(); }\n", encoding="utf-8")
    expect_cli("dup_import", ["check", str(dup_imp)], False)

    # 7. Shader compilation & validation (src/gfx.h & src/shaderc.c)
    comp_glsl = td / "comp.comp"
    comp_glsl.write_text(
        "#version 450\nlayout(local_size_x = 4, local_size_y = 2, local_size_z = 1) in;\n"
        "layout(set = 1, binding = 0) buffer Out { uint v[]; };\n"
        "void main() { v[gl_GlobalInvocationID.x] = gl_GlobalInvocationID.x; }\n",
        encoding="utf-8",
    )
    expect_cli("shader_comp_msl", ["--compile-shader", str(comp_glsl), "--shader-source", "msl"], True, "local size 4 x 2 x 1")
    expect_cli("shader_bad_src", ["--compile-shader", str(comp_glsl), "--shader-source", "bogus"], False, "--shader-source takes msl or hlsl")

    bad_shaders = [
        (
            "shaderc_bad_binding",
            "b.frag",
            "#version 450\nlayout(set = 3, binding = 5) uniform U { vec4 c; };\nlayout(location = 0) out vec4 o;\nvoid main() { o = c; }\n",
            "binding",
        ),
        (
            "shaderc_too_many_ubo",
            "u.frag",
            "#version 450\n"
            "layout(set = 3, binding = 0) uniform U0 { vec4 a; };\n"
            "layout(set = 3, binding = 1) uniform U1 { vec4 b; };\n"
            "layout(set = 3, binding = 2) uniform U2 { vec4 c; };\n"
            "layout(set = 3, binding = 3) uniform U3 { vec4 d; };\n"
            "layout(set = 3, binding = 4) uniform U4 { vec4 e; };\n"
            "layout(location = 0) out vec4 o;\nvoid main() { o = a+b+c+d+e; }\n",
            "too many resources",
        ),
        (
            "shaderc_rw_in_frag",
            "rw.frag",
            "#version 450\nlayout(set = 2, binding = 0) buffer B { vec4 v[]; };\nlayout(location = 0) out vec4 o;\nvoid main() { v[0] = vec4(1.0); o = v[0]; }\n",
            "must be declared readonly",
        ),
        (
            "shaderc_loc_gt_15",
            "loc16.vert",
            "#version 450\nlayout(location = 16) in vec4 p;\nvoid main() { gl_Position = p; }\n",
            "location from 0 to 15",
        ),
        (
            "shaderc_loc_overlap",
            "ovl.vert",
            "#version 450\nlayout(location = 0) in mat4 m;\nlayout(location = 1) in vec4 p;\nvoid main() { gl_Position = m * p; }\n",
            "overlaps location",
        ),
        (
            "shaderc_missing_include",
            "inc.vert",
            '#version 450\n#include "no_such_shader_inc.glsl"\nvoid main() { gl_Position = vec4(0.0); }\n',
            "no_such_shader_inc.glsl",
        ),
    ]
    for sname, fname, glsl, substr in bad_shaders:
        (td / fname).write_text(glsl, encoding="utf-8")
        sk = td / f"{sname}.k"
        sk.write_text(f'fn main() {{ let s = embed_shader("{fname}"); print(s.len); }}\n', encoding="utf-8")
        expect_cli(sname, ["check", str(sk)], False, substr)

    # 8. libtcc JIT error diagnostic (src/jit.h)
    jit_k = td / "jit_undef.k"
    jit_k.write_text("extern fn klang_no_such_jit_sym_999() -> i64;\nfn main() { print(klang_no_such_jit_sym_999()); }\n", encoding="utf-8")
    r = run_cmd([K_EXE, "run", "--cc", "tcc", str(jit_k)], cwd=td)
    if r.returncode == 0:
        failures.append("[FAIL] cli:jit_undef: expected failure for undefined extern under --cc tcc")

    # 9. Verify the tracked legacy export in isolation, preserving source bytes.
    rt_sandbox = td / "rt_sandbox"
    rt_dir = rt_sandbox / "src" / "runtime"
    rt_dir.mkdir(parents=True)
    for src_f in (REPO_ROOT / "src" / "runtime").glob("*.h"):
        shutil.copyfile(src_f, rt_dir / src_f.name)
    r_gen = run_cmd([K_EXE, "--gen-runtime-header"], cwd=rt_sandbox, env={"K_RUNTIME": str(rt_dir)})
    exported = rt_sandbox / "src" / "runtime_inline.h"
    if r_gen.returncode != 0 or not exported.exists():
        failures.append(f"[FAIL] cli:gen_runtime_header: rc={r_gen.returncode} err={r_gen.stderr[:300]}")
    elif exported.read_bytes() != (REPO_ROOT / "src" / "runtime_inline.h").read_bytes():
        failures.append("[FAIL] stale src/runtime_inline.h: regenerate with k --gen-runtime-header")

    # 10. --multi-test with % placeholder in -o (src/main.cpp L1722-1727)
    mt_k = td / "mt_one.k"
    mt_k.write_text("fn main() { print(1); }\n", encoding="utf-8")
    expect_cli("multi_test", ["--multi-test", "-o", str(td / "mt_%.c"), str(mt_k)], True, "==== k --multi-test: exit 0")
    if not (td / "mt_mt_one.c").exists():
        failures.append("[FAIL] cli:multi_test: mt_mt_one.c not created")

    # 11. --target wasm32-wasip1 with builtin native package & WASI_SDK_PATH (src/main.cpp L1572-1574, L1697-1700)
    wasi_gfx = td / "wasi_gfx.k"
    wasi_gfx.write_text("import gfx;\nfn main() { print(gfx::available()); }\n", encoding="utf-8")
    expect_cli("wasi_builtin_pkg", ["build", "--target", "wasm32-wasip1", str(wasi_gfx)], False, "WASI target")
    wasi_audio = td / "wasi_audio.k"
    wasi_audio.write_text("import audio;\nfn main() { print(audio::available()); }\n", encoding="utf-8")
    expect_cli("wasi_audio_pkg", ["build", "--target", "wasm32-wasip1", str(wasi_audio)], False, "WASI target")
    fake_sdk = td / "fake_wasi_sdk"
    (fake_sdk / "bin").mkdir(parents=True)
    expect_cli("wasi_sdk_env", ["build", "--target", "wasm32-wasip1", str(exp_k)], False, "", env={"WASI_SDK_PATH": str(fake_sdk)})

    # 11b. k build unwritable build dir, k format error & k --stacks with stack-using global initializer
    blocker = td / "blocker_file"
    blocker.write_text("x", encoding="utf-8")
    expect_cli("build_bad_dir", ["build", str(exp_k)], False, f"cannot create {blocker / 'klang_bad'}", env={"K_HOME": str(blocker / "klang_bad")})
    expect_cli("fmt_unwritable", ["format", "--write", str(blocker / "x.k")], False, "")
    glb_stk_k = td / "glb_stk.k"
    glb_stk_k.write_text('fn mk_glb() -> i64 { var a: i64[>..] = [1, 2]; a.len }\nvar g_s: i64 = mk_glb();\nfn main() { print(g_s); }\n', encoding="utf-8")
    expect_cli("stacks_glb_init", ["--stacks", "-o", str(td / "glb_stk.c"), str(glb_stk_k)], True, "global initializers:")

    # 12. k build --debug --debug-map --natvis (src/main.cpp L1789-1791 & codegen_debugmap.h L82-83, L121, L130-141)
    dbg_build_k = td / "dbg_build.k"
    dbg_build_k.write_text(
        """
struct Padded { a: u8, pad, v: varint }
struct Wrap<T> { x: T }
struct BigPtrAbi { a: i64, b: i64, c: i64, d: i64 }
var g_static: i64 = 9;
let g_const_s: u8[] = "abc";
fn alias_helper(p: i64[>..]&, big: BigPtrAbi) -> i64 {
    let rp .= p;
    let rp2 .= rp;
    let rb .= big;
    let rb2 .= rb;
    rp2.len + rb2.a
}
fn f2u_dbg(x: f64, y: f32) -> u64 { (x as u64) + (y as u64) }
fn main() {
    var local_arr: i64[>..] = [1, 2];
    let alias_r .= local_arr;
    let alias_r2 .= alias_r;
    let rg .= g_const_s;
    let p = Padded { a: 1, v: 7 };
    let w = Wrap<i64> { x: 3 };
    let big = BigPtrAbi { a: 1, b: 2, c: 3, d: 4 };
    print(g_static, alias_r2.len, alias_helper(local_arr, big), rg.len, p.v, w.x, f2u_dbg(2.0, 3.0));
}
""",
        encoding="utf-8",
    )
    expect_cli(
        "build_debugmap_natvis",
        [
            "build", "--debug",
            "--debug-map", str(td / "b_dbg.json"),
            "--natvis", str(td / "b_dbg.natvis"),
            "-o", str(td / "b_dbg_bin"),
            str(dbg_build_k),
        ],
        True,
    )

    # 12e. TRE AccVarForm + ReszType + unsigned div hoist + RefdLocals + Reassoc + discarded qget (-O2 -o)
    tre_q_k = td / "tre_q.k"
    tre_q_k.write_text(
        """
var g_n: i64 = 4;
enum RzE { V { items: i64[>..] }, E }
enum MatchE { One { n: u64 }, Two }
recursive fn tre_c(n: i64) -> i64 {
    let guard_bc = 0;
    if n < 0 { return guard_bc; }
    var t: i64 = n;
    if n > 0 { t += tre_c(n - 1); }
    t
}
recursive fn tre_u(n: i64) -> i64 {
    let guard_bc = 0;
    if n <= 0 { return guard_bc; }
    var t: i64 = n;
    t += tre_u(n - 1);
    t
}
recursive fn tre_rz_arr(n: i64, a: i64[>..]&) -> i64 {
    if n <= 0 { return a.len; }
    tre_rz_arr(n - 1, a)
}
recursive fn tre_rz_var(n: i64, v: RzE.V&) -> i64 {
    if n <= 0 { return v.items.len; }
    tre_rz_var(n - 1, v)
}
fn div_hoist_u64(a: u64[4], d: u64, e: MatchE..&) -> u64 {
    var s: u64 = 0;
    for i in 0..4 {
        let sl = a[0..2];
        s += (a[i] / d) + sl[0];
        match e {
            One &p => { s += p.n; },
            Two => {},
        }
    }
    s
}
fn reassoc_all(a: i64[4]&, k: i64) -> i64 {
    var acc: i64 = 100;
    var cnt: i64 = 0;
    var z: i64 = 3;
    for i in 0..4 {
        a[0..2][0] = 1;
        cnt++;
        let p = &z;
        acc = (acc + a[i]) + (k + p);
    }
    acc + cnt
}
fn q_temps() {
    let s1: u8[>..] = "aa";
    let s2: u8[] = "bb";
    qput(s1);
    qput(s2);
    qget<u8[>..]>();
    qget<u8[]>();
    let r1, ok1 = qpoll<u8[>..]>();
    print(r1.len, ok1);
}
fn main() {
    var arr_u: u64[4] = [10, 20, 30, 40];
    var me: MatchE.. = MatchE.One { n: 2 };
    var arr_i: i64[4] = [9, 8, 7, 6];
    var rz_a: i64[>..] = [1, 2];
    var rz_v = RzE.V { items: [1] };
    print(tre_c(g_n), tre_u(g_n), tre_rz_arr(2, rz_a), tre_rz_var(2, rz_v),
          div_hoist_u64(arr_u, 5, me), reassoc_all(arr_i, 50));
    q_temps();
}
""",
        encoding="utf-8",
    )
    expect_cli("tre_q_emit_o2", ["-O2", "-o", str(td / "tre_q.c"), str(tre_q_k)], True)

    # 12f. --gen-runtime-header error paths (missing file + raw-string delimiter )KRT") (src/main.cpp L216, L218)
    rt_bad1 = td / "rt_bad_missing"
    rt_bad1.mkdir()
    (rt_bad1 / "runtime.h").write_text("/* only runtime.h */\n", encoding="utf-8")
    expect_cli("gen_rt_missing", ["--gen-runtime-header"], False, "cannot read runtime file", env={"K_RUNTIME": str(rt_bad1)})
    rt_bad2 = td / "rt_bad_delim"
    rt_bad2.mkdir()
    for src_f in (REPO_ROOT / "src" / "runtime").glob("*.h"):
        txt = src_f.read_text(encoding="utf-8")
        if src_f.name == "runtime.h":
            txt += '\n/* )KRT" */\n'
        (rt_bad2 / src_f.name).write_text(txt, encoding="utf-8")
    expect_cli("gen_rt_delim", ["--gen-runtime-header"], False, "raw-string delimiter", env={"K_RUNTIME": str(rt_bad2)})

    # 12b. Emit C for async fn with own Handle + task<i64> + leading defer (typecheck_calls.h L4775-4798, codegen_emit.h L682-692)
    own_task_k = td / "own_task_cleanup.k"
    own_task_k.write_text(
        """
struct Handle { token: u64 }
extern fn acq() -> own Handle;
extern fn rel(h: own Handle);
async fn sub_t(n: i64) -> i64 { await yield_now(); n + 1 }
async fn with_own_and_task(h: own Handle, t: task<i64>) -> i64 {
    defer { rel(h); t.cancel(); }
    await yield_now();
    return 7;
}
fn main() {
    let r1 = with_own_and_task(acq(), sub_t(1)).join();
    print(r1);
}
""",
        encoding="utf-8",
    )
    expect_cli("own_task_cleanup_emit", ["-o", str(td / "own_task_cleanup.c"), str(own_task_k)], True)

    # 12c. Shaderc vertex input unsupported type (src/shaderc.c L265-266)
    bad_vtx = td / "bad_vtx.vert"
    bad_vtx.write_text("#version 450\nlayout(location = 0) in bool p;\nvoid main() { gl_Position = vec4(p ? 1.0 : 0.0); }\n", encoding="utf-8")
    bad_vtx_k = td / "bad_vtx.k"
    bad_vtx_k.write_text('fn main() { let s = embed_shader("bad_vtx.vert"); print(s.len); }\n', encoding="utf-8")
    expect_cli("shaderc_bad_vtx_type", ["check", str(bad_vtx_k)], False, "vertex buffer")

    # 13. Reusable pool with --target wasm32-wasip1 (enables checked_data_stacks in codegen_builtins.h L861-866)
    pool_k = td / "pool_chk.k"
    pool_k.write_text("fn main() { reusable var p: i64[>..] = []; let i = alloc_index(p, 5); print(p[i]); }\n", encoding="utf-8")
    expect_cli("pool_checked_stacks", ["--target", "wasm32-wasip1", "-o", str(td / "pool_chk.c"), str(pool_k)], True)

    # 14. K_ROUNDS=1 tracing on recursive cycle (src/typecheck_calls.h L4206, L4217, L4238)
    rec_k = td / "rec_rounds.k"
    rec_k.write_text(
        """
var g_arr: i64[>..<] = [1, 2, 3];
recursive fn ra(n: i64) -> i64 {
    if n <= 0 { return g_arr[0]; }
    if n == 1 { g_arr.pop(); }
    return rb(n - 1);
}
recursive fn rb(n: i64) -> i64 {
    if n <= 0 { return 0; }
    return ra(n - 1);
}
fn main() { print(ra(2)); }
""",
        encoding="utf-8",
    )
    expect_cli("k_rounds_trace", ["check", str(rec_k)], True, "round ", env={"K_ROUNDS": "1"})

    # Wave 8 CLI cases: WASI with builtin native package (main.cpp L1574), WASI without SDK (L1703),
    # unwritable -o under `k check` / `k -o` (L1189-1191)
    wasi_gfx = td / "wasi_gfx.k"
    wasi_gfx.write_text("import gfx;\nfn main() { print(gfx::available()); }\n", encoding="utf-8")
    expect_cli("wasi_native_pkg", ["build", "--target", "wasm32-wasip1", str(wasi_gfx)], False, "the WASI target does not support")
    expect_cli("wasi_no_sdk", ["build", "--target", "wasm32-wasip1", str(exp_k)], False, "WASI SDK clang not found",
               env={"WASI_SDK_PATH": "", "PATH": ""})
    expect_cli("cli_unwritable_out", ["-o", str(blocker / "out.c"), str(exp_k)], False, "cannot write output file")
    expect_cli("cli_emit_rt_unwritable", ["--emit-runtime", str(blocker / "rt.c")], False, "cannot write output file")
    wasi_audio = td / "wasi_audio.k"
    wasi_audio.write_text("import audio;\nfn main() { let _ = audio::available(); }\n", encoding="utf-8")
    expect_cli("cli_wasi_builtin_pkg", ["build", "--target", "wasm32-wasip1", str(wasi_audio)], False, "the WASI target does not support")
    chk_help = run_cmd([K_EXE, "check", "--help"], cwd=td)
    if "--cordis-manifest" in (chk_help.stdout + chk_help.stderr):
        expect_cli("cli_ext_err_text", ["check", "--cordis-manifest", str(td / "missing.json"),
                                        "--cordis-lock", str(td / "missing.lock"), str(exp_k)],
                   False, "cannot read Cordis manifest")

    # Exercise k_main.c argv packing OOM guard under K_COVERAGE_BUILD (no-op in non-coverage builds)
    oom_env = dict(os.environ)
    oom_env["K_HOST_FI"] = "host.main.oom"
    r_oom = subprocess.run([K_EXE, "--version"], cwd=td, env=oom_env, capture_output=True, text=True, timeout=30)
    if r_oom.returncode != 0 and "out of memory" not in r_oom.stderr:
        failures.append(f"[cli_main_oom] unexpected stderr: {r_oom.stderr!r}")

    # Exercise k_host.c JIT include-path OOM guard under K_COVERAGE_BUILD
    jit_oom_env = dict(os.environ)
    jit_oom_env["K_HOST_FI"] = "host.jit.inc_oom"
    r_joom = subprocess.run([K_EXE, "--jit", str(exp_k)], cwd=td, env=jit_oom_env, capture_output=True, text=True, timeout=30)
    if r_joom.returncode != 0 and "out of memory" not in r_joom.stderr:
        failures.append(f"[jit_inc_oom] unexpected stderr: {r_joom.stderr!r}")

    return failures


def main():
    with tempfile.TemporaryDirectory(prefix="k_core_cov_") as td_str:
        td = Path(td_str)
        failures = []
        with concurrent.futures.ThreadPoolExecutor(max_workers=6) as pool:
            futs = []
            for idx, (name, code, expect, extra) in enumerate(ERROR_CASES):
                futs.append(pool.submit(run_error_case, td, idx, name, code, expect, extra))
            for idx, (name, code, expect_out) in enumerate(RUN_CASES):
                futs.append(pool.submit(run_ok_case, td, idx, name, code, expect_out))
            cli_fut = pool.submit(run_cli_and_shader_cases, td)
            for f in futs:
                err = f.result()
                if err:
                    failures.append(err)
            failures.extend(cli_fut.result())
        failures.extend(check_declaration_diagnostics(td))

        if failures:
            for msg in failures:
                print(msg, file=sys.stderr)
            print(f"compiler_core_cov_test FAILED ({len(failures)} failures)", file=sys.stderr)
            return 1

        total = len(ERROR_CASES) + len(RUN_CASES) + 29
        print(f"compiler_core_cov_test ok ({total} cases)")
        return 0


if __name__ == "__main__":
    sys.exit(main())
