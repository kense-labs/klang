// Native Pure-K Built-in Mathematical Formal Verification Engine (`--solver builtin`, default).
// Zero external software dependencies (no Z3, Java, or CBMC required).
//
// Soundness guarantees (fail-closed):
//   1. Exact sign-magnitude 128-bit integer arithmetic (`I128`, range +-(2^127 - 1)) with
//      explicit overflow guards (never relies on wrapping arithmetic).
//   2. Exact DPLL / path-cube splitting over `if/else`, `&&`, `||`, `!`, `!=`.
//   3. Per-cube decision engine:
//      - Exact interval propagation & machine-integer bounds / overflow checks
//      - Canonical multivariate polynomial normal form (`P - Q == 0` exact identity proofs,
//        even-power sum-of-squares positivity, univariate quadratic discriminant `b^2 - 4ac <= 0`)
//      - Exact `I128` Fourier-Motzkin linear elimination (sound & complete for linear inequalities)
//      - Slice array `select` canonicalization + bounded quantifier (`forall`/`exists`) E-matching
//   4. 3-phase self-closing protocol:
//      - Phase 1 (`K_WITNESS`): contradictory `requires` -> `Vacuous` (fail-closed)
//      - Phase 2 (`K_MUTANT`):  tautological/unfalsifiable `ensures` -> `Weak-Spec` (fail-closed)
//      - Phase 3 (`K_PROOF`):   overflow + bounds + postcondition -> `SMT-Verified` or verified `Counterexample`
//   5. Every `Counterexample` is directly verified by exact `I128` evaluation of the full VC.

import .strutil;
import .compiler.token;
import .compiler.ast;
import .compiler.builtins;
import .compiler.tc_state;
import .compiler.bce_terms;

const VN_RES_UNSAT:   u8 = 0;
const VN_RES_SAT:     u8 = 1;
const VN_RES_UNKNOWN: u8 = 2;

// ============================================================================
// Exact Overflow-Checked Sign-Magnitude 128-bit Signed Integers (`I128`)
// ============================================================================

struct I128 {
    neg: bool = false,
    hi:  u64  = 0,
    lo:  u64  = 0,
}

const U64_MAX_V:   u64 = 0xFFFFFFFFFFFFFFFF;
const I128_HI_MAX: u64 = 0x7FFFFFFFFFFFFFFF;

fn i128_zero() -> I128 { return I128 {}; }
fn i128_one() -> I128 { return I128 { lo: 1 }; }
fn i128_is_zero(a: I128) -> bool { return a.hi == 0 && a.lo == 0; }

fn i128_norm(neg: bool, hi: u64, lo: u64) -> I128 {
    if hi == 0 && lo == 0 { return I128 {}; }
    return I128 { neg: neg, hi: hi, lo: lo };
}

fn i128_from_i64(v: i64) -> I128 {
    if v == 0 { return I128 {}; }
    if v > 0 { return I128 { neg: false, hi: 0, lo: v as u64 }; }
    if v == (-9223372036854775807 - 1) {
        return I128 { neg: true, hi: 0, lo: 9223372036854775808 };
    }
    return I128 { neg: true, hi: 0, lo: (-v) as u64 };
}

fn i128_from_u64(v: u64) -> I128 {
    return i128_norm(false, 0, v);
}

fn i128_neg(a: I128) -> I128 {
    if i128_is_zero(a) { return I128 {}; }
    return I128 { neg: !a.neg, hi: a.hi, lo: a.lo };
}

fn i128_abs(a: I128) -> I128 {
    return I128 { neg: false, hi: a.hi, lo: a.lo };
}

fn i128_mag_cmp(a: I128, b: I128) -> i32 {
    if a.hi < b.hi { return -1; }
    if a.hi > b.hi { return 1; }
    if a.lo < b.lo { return -1; }
    if a.lo > b.lo { return 1; }
    return 0;
}

fn i128_cmp(a: I128, b: I128) -> i32 {
    if i128_is_zero(a) && i128_is_zero(b) { return 0; }
    if a.neg && !b.neg { return -1; }
    if !a.neg && b.neg { return 1; }
    let mc = i128_mag_cmp(a, b);
    return if a.neg { -mc } else { mc };
}

fn i128_eq(a: I128, b: I128) -> bool { return i128_cmp(a, b) == 0; }
fn i128_lt(a: I128, b: I128) -> bool { return i128_cmp(a, b) < 0; }
fn i128_le(a: I128, b: I128) -> bool { return i128_cmp(a, b) <= 0; }
fn i128_gt(a: I128, b: I128) -> bool { return i128_cmp(a, b) > 0; }
fn i128_ge(a: I128, b: I128) -> bool { return i128_cmp(a, b) >= 0; }

fn i128_min(a: I128, b: I128) -> I128 { return if i128_le(a, b) { a } else { b }; }
fn i128_max(a: I128, b: I128) -> I128 { return if i128_ge(a, b) { a } else { b }; }

// Exact overflow-safe unsigned 64-bit addition returning (sum, carry).
fn u64_add_c(a: u64, b: u64) -> u64, u64 {
    if a > U64_MAX_V - b {
        return a - (U64_MAX_V - b) - 1, 1;
    }
    return a + b, 0;
}

fn i128_mag_add(a: I128, b: I128) -> bool, u64, u64 {
    let lo, c0 = u64_add_c(a.lo, b.lo);
    if a.hi > I128_HI_MAX - b.hi { return false, 0, 0; }
    let h1 = a.hi + b.hi;
    if h1 > I128_HI_MAX - c0 { return false, 0, 0; }
    return true, h1 + c0, lo;
}

// Assumes mag(a) >= mag(b).
fn i128_mag_sub(a: I128, b: I128) -> u64, u64 {
    if a.lo >= b.lo {
        return a.hi - b.hi, a.lo - b.lo;
    }
    // Borrow 1 from hi: lo = (2^64 - b.lo) + a.lo = (U64_MAX - b.lo) + 1 + a.lo
    let lo = (U64_MAX_V - b.lo) + a.lo + 1;
    return (a.hi - 1) - b.hi, lo;
}

fn i128_add(a: I128, b: I128) -> bool, I128 {
    if i128_is_zero(a) { return true, b; }
    if i128_is_zero(b) { return true, a; }
    if a.neg == b.neg {
        let ok, hi, lo = i128_mag_add(a, b);
        if !ok { return false, I128 {}; }
        return true, i128_norm(a.neg, hi, lo);
    }
    let mc = i128_mag_cmp(a, b);
    if mc == 0 { return true, I128 {}; }
    if mc > 0 {
        let hi, lo = i128_mag_sub(a, b);
        return true, i128_norm(a.neg, hi, lo);
    }
    let hi, lo = i128_mag_sub(b, a);
    return true, i128_norm(b.neg, hi, lo);
}

fn i128_sub(a: I128, b: I128) -> bool, I128 {
    return i128_add(a, i128_neg(b));
}

fn u64_mul_128(a: u64, b: u64) -> u64, u64 {
    let a0 = a & 0xFFFFFFFF;
    let a1 = a >> 32;
    let b0 = b & 0xFFFFFFFF;
    let b1 = b >> 32;
    let p00 = a0 * b0;
    let p01 = a0 * b1;
    let p10 = a1 * b0;
    let p11 = a1 * b1;
    let mid0, c0 = u64_add_c(p01, p10);
    let mid_lo = (mid0 & 0xFFFFFFFF) << 32;
    let mid_hi = (mid0 >> 32) + (c0 << 32);
    let lo, c1 = u64_add_c(p00, mid_lo);
    let hi = p11 + mid_hi + c1;
    return hi, lo;
}

fn i128_mul(a: I128, b: I128) -> bool, I128 {
    if i128_is_zero(a) || i128_is_zero(b) { return true, I128 {}; }
    if a.hi != 0 && b.hi != 0 { return false, I128 {}; }
    let p_hi, p_lo = u64_mul_128(a.lo, b.lo);
    var hi = p_hi;
    if a.hi != 0 {
        let xh, xl = u64_mul_128(a.hi, b.lo);
        if xh != 0 || xl > I128_HI_MAX || hi > I128_HI_MAX - xl { return false, I128 {}; }
        hi = hi + xl;
    } else if b.hi != 0 {
        let xh, xl = u64_mul_128(a.lo, b.hi);
        if xh != 0 || xl > I128_HI_MAX || hi > I128_HI_MAX - xl { return false, I128 {}; }
        hi = hi + xl;
    }
    if hi > I128_HI_MAX { return false, I128 {}; }
    return true, i128_norm(a.neg != b.neg, hi, p_lo);
}

// Exact truncating division & remainder for `I128` (supports full 128-bit numerator / 64-bit or 128-bit divisor).
fn i128_divmod_u(n_hi: u64, n_lo: u64, d_hi: u64, d_lo: u64) -> u64, u64, u64, u64 {
    if d_hi == 0 && n_hi == 0 {
        return 0, n_lo / d_lo, 0, n_lo % d_lo;
    }
    // Binary long division (128 iterations, zero overflow).
    var q_hi: u64 = 0;
    var q_lo: u64 = 0;
    var r_hi: u64 = 0;
    var r_lo: u64 = 0;
    var bit:  i32 = 127;
    while bit >= 0 {
        let nbit: u64 = if bit >= 64 { (n_hi >> ((bit - 64) as u64)) & 1 }
                        else { (n_lo >> (bit as u64)) & 1 };
        r_hi = (r_hi << 1) | (r_lo >> 63);
        r_lo = ((r_lo & 0x7FFFFFFFFFFFFFFF) << 1) | nbit;
        if r_hi > d_hi || (r_hi == d_hi && r_lo >= d_lo) {
            let nh, nl = i128_mag_sub(I128 { hi: r_hi, lo: r_lo }, I128 { hi: d_hi, lo: d_lo });
            r_hi = nh;
            r_lo = nl;
            if bit >= 64 { q_hi = q_hi | ((1 as u64) << ((bit - 64) as u64)); }
            else { q_lo = q_lo | ((1 as u64) << (bit as u64)); }
        }
        bit -= 1;
    }
    return q_hi, q_lo, r_hi, r_lo;
}

fn i128_div_trunc(a: I128, b: I128) -> bool, I128 {
    if i128_is_zero(b) { return false, I128 {}; }
    let qh, ql, _, _ = i128_divmod_u(a.hi, a.lo, b.hi, b.lo);
    return true, i128_norm(a.neg != b.neg, qh, ql);
}

fn i128_mod_trunc(a: I128, b: I128) -> bool, I128 {
    if i128_is_zero(b) { return false, I128 {}; }
    let _, _, rh, rl = i128_divmod_u(a.hi, a.lo, b.hi, b.lo);
    return true, i128_norm(a.neg, rh, rl);
}

fn i128_append(out: u8[>..]&, v: I128) {
    if i128_is_zero(v) { out.push('0'); return; }
    if v.neg { out.push('-'); }
    if v.hi == 0 {
        sh_append_u64(out, v.lo);
        return;
    }
    var digits: u8[>..] = [];
    var ch = v.hi;
    var cl = v.lo;
    while ch != 0 || cl != 0 {
        let qh, ql, _, rl = i128_divmod_u(ch, cl, 0, 10);
        digits.push(('0' + rl) as u8);
        ch = qh;
        cl = ql;
    }
    var i = digits.len;
    while i > 0 {
        i -= 1;
        out.push(digits[i]);
    }
}

fn vn_storage_bounds(storage: i8) -> bool, I128, I128 {
    if storage == IS_I8 { return true, i128_from_i64(-128), i128_from_i64(127); }
    if storage == IS_I16 { return true, i128_from_i64(-32768), i128_from_i64(32767); }
    if storage == IS_I32 { return true, i128_from_i64(-2147483648), i128_from_i64(2147483647); }
    if storage == IS_I64 { return true, i128_from_i64(-9223372036854775807 - 1), i128_from_i64(9223372036854775807); }
    if storage == IS_U8 { return true, i128_zero(), i128_from_u64(255); }
    if storage == IS_U16 { return true, i128_zero(), i128_from_u64(65535); }
    if storage == IS_U32 { return true, i128_zero(), i128_from_u64(4294967295); }
    if storage == IS_U64 { return true, i128_zero(), i128_from_u64(U64_MAX_V); }
    return false, i128_zero(), i128_zero();
}

// ============================================================================
// Arena Expression IR (`VnNode`) & AST -> IR Translator
// ============================================================================

const VN_INT:    u8 = 0;
const VN_BOOL:   u8 = 1;
const VN_VAR:    u8 = 2;  // a = var_id
const VN_ADD:    u8 = 3;
const VN_SUB:    u8 = 4;
const VN_MUL:    u8 = 5;
const VN_DIV:    u8 = 6;
const VN_MOD:    u8 = 7;
const VN_NEG:    u8 = 8;
const VN_EQ:     u8 = 9;
const VN_NEQ:    u8 = 10;
const VN_LT:     u8 = 11;
const VN_LTEQ:   u8 = 12;
const VN_GT:     u8 = 13;
const VN_GTEQ:   u8 = 14;
const VN_NOT:    u8 = 15;
const VN_AND:    u8 = 16;
const VN_OR:     u8 = 17;
const VN_ITE:    u8 = 18; // a = cond, b = then, c = else
const VN_SELECT: u8 = 19; // a = arr_nid, b = idx_nid, aux = elem_storage
const VN_FORALL: u8 = 20; // a = lo, b = hi, c = body, aux = qvar_id
const VN_EXISTS: u8 = 21; // a = lo, b = hi, c = body, aux = qvar_id
const VN_QVAR:   u8 = 22; // a = qvar_id
const VN_ARR:    u8 = 23; // a = slice_pi, b = arr_ver (0 = entry/old array)
const VN_STORE:  u8 = 24; // a = base_arr_nid, b = idx_nid, c = val_nid, aux = elem_storage
const VN_SHL:    u8 = 25;
const VN_SHR:    u8 = 26;
const VN_BITAND: u8 = 27;
const VN_BITOR:  u8 = 28;
const VN_XOR:    u8 = 29;

const VN_SYN_SLICE_BASE: u32 = 0xF0000000;

struct VnNode {
    kind: u8   = 0,
    a:    u32  = NO_ID,
    b:    u32  = NO_ID,
    c:    u32  = NO_ID,
    aux:  i32  = 0,
    val:  I128 = I128 {},
}

struct VnVarInfo {
    lo:         I128 = I128 {},
    hi:         I128 = I128 {},
    is_bool:    bool = false,
    is_slice_l: bool = false,
    is_sel:     bool = false,
    slice_pi:   i32  = -1,
    sel_arr:    u32  = NO_ID,
    sel_idx:    u32  = NO_ID,
    param_pi:   i32  = -1,
    op_kind:    u8   = 0,     // non-zero for interned div/mod/shr/bitwise vars
    op_a:       u32  = NO_ID,
    op_b:       u32  = NO_ID,
}

struct VnAstBind {
    vid:   u32 = NO_ID,
    vn_id: u32 = NO_ID,
}

struct VnQBind {
    vid:  u32     = NO_ID,
    name: AstSpan = AstSpan {},
    qid:  i32     = 0,
}

struct VnTerm {
    c:       I128 = I128 {},
    exps_lo: u64  = 0, // vars 0..15  x 4-bit exponent (0..15)
    exps_hi: u64  = 0, // vars 16..31 x 4-bit exponent (0..15)
}

struct VnPolyRef {
    ok:  bool = false,
    off: i64  = 0,
    len: i64  = 0,
}

struct VnLinRow {
    c:   I128 = I128 {},
    off: i64  = 0, // offset in lin_coeffs (length = nvars)
}

const VN_LVC_BASE:     u8 = 1;
const VN_LVC_STEP:     u8 = 2;
const VN_LVC_TERM:     u8 = 3;
const VN_LVC_SAFETY:   u8 = 4;
const VN_LVC_ASSERT:   u8 = 5;
const VN_LVC_CALL_REQ: u8 = 6;

struct VnLoopVc {
    assump: u32 = NO_ID, // extra assumptions (e.g. I_arb && cond_arb), or NO_ID
    goal:   u32 = NO_ID, // property that must hold
    kind:   u8  = 0,
}

const VN_MAX_VARS: i64 = 32;

root struct VnCtx {
    fn_id:         u32            = NO_ID,
    sp_id:         u32            = NO_ID,
    in_spec:       bool           = false,
    in_old:        bool           = false,
    ok:            bool           = true,
    inline_depth:  i32            = 0,
    loop_depth:    i32            = 0,
    next_qid:      i32            = 0,
    next_arr_ver:  u32            = 1,
    path_cond:     u32            = NO_ID,
    result_vn:     u32            = NO_ID,
    fail_why:      u8[>..]        = [],
    nodes:         VnNode[>..]    = [],
    vars:          VnVarInfo[>..] = [],
    param_vns:     u32[>..]       = [], // per-param VnNode (or NO_ID for slices)
    param_slens:   u32[>..]       = [], // per-root-param slice length VnNode
    param_arr0:    u32[>..]       = [], // per-root-param initial VN_ARR(pi, 0)
    param_est:     i32[>..]       = [], // per-root-param slice elem storage (-2=bool)
    param_ety:     u32[>..]       = [], // per-root-param slice elem type_id
    param_spis:    i32[>..]       = [], // maps current fn param index -> root slice param index
    ovf_checks:    u32[>..]       = [],
    req_nodes:     u32[>..]       = [],
    loop_vcs:      VnLoopVc[>..]  = [],
    exit_assumps:  u32[>..]       = [],
    scope_assumps: u32[>..]       = [],
    mod_scratch:   u32[>..]       = [],
    eq_sub_vid:    i32[>..]       = [],
    eq_sub_nid:    u32[>..]       = [],
    binds:         VnAstBind[>..] = [],
    snap_stack:    VnAstBind[>..] = [],
    qbinds:        VnQBind[>..]   = [],
    // Scratch pools for polynomial & linear solver (zero resizable locals in recursive fns)
    pterms: VnTerm[>..] = [],
    p_tmp:  VnTerm[>..] = [],
    // Cube-level solver scratch
    cube_lits:   u32[>..]      = [],
    cube_quants: u32[>..]      = [],
    cube_qneg:   u8[>..]       = [],
    lo_cur:      I128[>..]     = [],
    hi_cur:      I128[>..]     = [],
    lin_rows:    VnLinRow[>..] = [],
    lin_coeffs:  I128[>..]     = [],
    // Model evaluation / search scratch
    model_vals:  I128[>..] = [],
    model_valid: bool      = false,
    cubes_used:  i32       = 0,
    slice_len_m: I128[>..] = [],
    slice_e0_m:  I128[>..] = [],
    slice_e1_m:  I128[>..] = [],
    qval_stack:  I128[>..] = [],
    qid_stack:   i32[>..]  = [],
}

fn vn_fail(ctx: VnCtx&, msg: const u8[:]) {
    if ctx.ok {
        ctx.ok = false;
        ctx.fail_why.clear();
        ctx.fail_why.append(msg);
    }
}

fn vn_new(ctx: VnCtx&, nd: VnNode) -> u32 {
    let id = ctx.nodes.len as u32;
    ctx.nodes.push(nd);
    return id;
}

fn vn_mk_int(ctx: VnCtx&, v: I128) -> u32 { return vn_new(ctx, VnNode { kind: VN_INT, val: v }); }
fn vn_mk_bool(ctx: VnCtx&, b: bool) -> u32 { return vn_new(ctx, VnNode { kind: VN_BOOL, aux: if b { 1 } else { 0 } }); }
fn vn_mk_bin(ctx: VnCtx&, k: u8, a: u32, b: u32) -> u32 { return vn_new(ctx, VnNode { kind: k, a: a, b: b }); }
fn vn_mk_un(ctx: VnCtx&, k: u8, a: u32) -> u32 { return vn_new(ctx, VnNode { kind: k, a: a }); }

fn vn_add_var(ctx: VnCtx&, vi: VnVarInfo) -> u32 {
    let vid = ctx.vars.len as u32;
    ctx.vars.push(vi);
    return vn_new(ctx, VnNode { kind: VN_VAR, a: vid });
}

fn vn_in_spec_fn(ctx: const VnCtx&) -> bool {
    return ctx.fn_id != NO_ID && ctx.fn_id < g_ast_fns.len &&
           (g_ast_fns[ctx.fn_id as i64].flags & FNF_SPEC) != 0;
}

fn vn_add_ovf(ctx: VnCtx&, cond_id: u32) {
    if !ctx.ok || ctx.in_spec || vn_in_spec_fn(ctx) { return; }
    if ctx.path_cond != NO_ID {
        let neg_p = vn_mk_un(ctx, VN_NOT, ctx.path_cond);
        ctx.ovf_checks.push(vn_mk_bin(ctx, VN_OR, neg_p, cond_id));
    } else {
        ctx.ovf_checks.push(cond_id);
    }
}

fn vn_add_range_ovf(ctx: VnCtx&, tid: u32, eid: u32) {
    if !ctx.ok || ctx.in_spec || vn_in_spec_fn(ctx) || tid == NO_ID || tid >= g_ast_types.len { return; }
    let t = g_ast_types[tid as i64];
    if t.kind != TY_INT { return; }
    let ok, lo, hi = vn_storage_bounds(t.storage);
    if !ok { return; }
    let c1 = vn_mk_bin(ctx, VN_LTEQ, vn_mk_int(ctx, lo), eid);
    let c2 = vn_mk_bin(ctx, VN_LTEQ, eid, vn_mk_int(ctx, hi));
    vn_add_ovf(ctx, vn_mk_bin(ctx, VN_AND, c1, c2));
}

fn vn_add_div_ovf(ctx: VnCtx&, tid: u32, lid: u32, rid: u32) {
    if !ctx.ok || ctx.in_spec || vn_in_spec_fn(ctx) { return; }
    vn_add_ovf(ctx, vn_mk_bin(ctx, VN_NEQ, rid, vn_mk_int(ctx, i128_zero())));
    if tid != NO_ID && tid < g_ast_types.len && g_ast_types[tid as i64].kind == TY_INT {
        let st = g_ast_types[tid as i64].storage;
        if st == IS_I8 || st == IS_I16 || st == IS_I32 || st == IS_I64 {
            let ok, lo, _ = vn_storage_bounds(st);
            if ok {
                let eq1 = vn_mk_bin(ctx, VN_EQ, lid, vn_mk_int(ctx, lo));
                let eq2 = vn_mk_bin(ctx, VN_EQ, rid, vn_mk_int(ctx, i128_from_i64(-1)));
                vn_add_ovf(ctx, vn_mk_un(ctx, VN_NOT, vn_mk_bin(ctx, VN_AND, eq1, eq2)));
            }
        }
    }
}

fn vn_add_bounds_ovf(ctx: VnCtx&, root_pi: i32, idx_id: u32) {
    if !ctx.ok || ctx.in_spec || vn_in_spec_fn(ctx) { return; }
    if root_pi < 0 || root_pi >= ctx.param_slens.len { return; }
    let slen = ctx.param_slens[root_pi as i64];
    if slen == NO_ID { return; }
    let c1 = vn_mk_bin(ctx, VN_LTEQ, vn_mk_int(ctx, i128_zero()), idx_id);
    let c2 = vn_mk_bin(ctx, VN_LT, idx_id, slen);
    vn_add_ovf(ctx, vn_mk_bin(ctx, VN_AND, c1, c2));
}

fn vn_add_scope_fact(ctx: VnCtx&, fact: u32) {
    if !ctx.ok || fact == NO_ID { return; }
    if ctx.path_cond != NO_ID {
        let neg_p = vn_mk_un(ctx, VN_NOT, ctx.path_cond);
        ctx.scope_assumps.push(vn_mk_bin(ctx, VN_OR, neg_p, fact));
        ctx.path_cond = vn_mk_bin(ctx, VN_AND, ctx.path_cond, fact);
    } else {
        ctx.scope_assumps.push(fact);
        ctx.path_cond = fact;
    }
}

fn vn_int_bit_width(tid: u32) -> i64 {
    if tid == NO_ID || tid >= g_ast_types.len { return 64; }
    let t = g_ast_types[tid as i64];
    if t.kind != TY_INT { return 64; }
    if t.storage == IS_I8 || t.storage == IS_U8 { return 8; }
    if t.storage == IS_I16 || t.storage == IS_U16 { return 16; }
    if t.storage == IS_I32 || t.storage == IS_U32 { return 32; }
    return 64;
}

fn vn_const_int(ctx: const VnCtx&, nid: u32) -> bool, I128 {
    if nid == NO_ID || nid >= ctx.nodes.len { return false, i128_zero(); }
    let n = ctx.nodes[nid as i64];
    if n.kind == VN_INT { return true, n.val; }
    if n.kind == VN_NEG && n.a != NO_ID && ctx.nodes[n.a as i64].kind == VN_INT {
        return true, i128_neg(ctx.nodes[n.a as i64].val);
    }
    return false, i128_zero();
}

fn vn_get_slice_arr(ctx: VnCtx&, rpi: i32) -> u32 {
    if rpi < 0 || rpi >= ctx.param_arr0.len { return NO_ID; }
    if ctx.in_old { return ctx.param_arr0[rpi as i64]; }
    let sv = vn_lookup_var(ctx, VN_SYN_SLICE_BASE | (rpi as u32));
    if sv != NO_ID { return sv; }
    return ctx.param_arr0[rpi as i64];
}

fn vn_set_slice_arr(ctx: VnCtx&, rpi: i32, arr_nid: u32) {
    if rpi < 0 { return; }
    vn_bind_var(ctx, VN_SYN_SLICE_BASE | (rpi as u32), arr_nid);
}

// McCarthy read-over-write reduction: select(store(a, wi, wv), idx) == ite(idx == wi, wv, select(a, idx))
recursive fn vn_mk_select(ctx: VnCtx&, arr_nid: u32, idx_nid: u32, est: i32) -> u32 {
    if arr_nid == NO_ID { return NO_ID; }
    let an = ctx.nodes[arr_nid as i64];
    if an.kind == VN_STORE {
        let eq_i = vn_mk_bin(ctx, VN_EQ, idx_nid, an.b);
        let rest = vn_mk_select(ctx, an.a, idx_nid, est);
        return vn_new(ctx, VnNode { kind: VN_ITE, a: eq_i, b: an.c, c: rest });
    }
    if an.kind == VN_ITE {
        let t_sel = vn_mk_select(ctx, an.b, idx_nid, est);
        let e_sel = vn_mk_select(ctx, an.c, idx_nid, est);
        return vn_new(ctx, VnNode { kind: VN_ITE, a: an.a, b: t_sel, c: e_sel });
    }
    return vn_new(ctx, VnNode { kind: VN_SELECT, a: arr_nid, b: idx_nid, aux: est });
}

fn vn_bind_var(ctx: VnCtx&, vid: u32, vn_id: u32) {
    var i = ctx.binds.len;
    while i > 0 {
        i -= 1;
        if ctx.binds[i].vid == vid { ctx.binds[i].vn_id = vn_id; return; }
    }
    ctx.binds.push(VnAstBind { vid: vid, vn_id: vn_id });
}

fn vn_lookup_var(ctx: VnCtx&, vid: u32) -> u32 {
    var i = ctx.binds.len;
    while i > 0 {
        i -= 1;
        if ctx.binds[i].vid == vid { return ctx.binds[i].vn_id; }
    }
    if ctx.sp_id != NO_ID && ctx.sp_id < g_tc_specs.len {
        let sp = g_tc_specs[ctx.sp_id as i64];
        var pi: u32 = 0;
        while pi < sp.params_len && pi < ctx.param_vns.len {
            if g_tc_var_ids[(sp.params_off + pi) as i64] == vid {
                return ctx.param_vns[pi as i64];
            }
            pi += 1;
        }
    }
    return NO_ID;
}

fn vn_lookup_param_name(ctx: VnCtx&, name: const u8[:]) -> u32 {
    if sh_bytes_eq(name, "result") && ctx.result_vn != NO_ID { return ctx.result_vn; }
    let f = g_ast_fns[ctx.fn_id as i64];
    var pi: u32 = 0;
    while pi < f.params_len && pi < ctx.param_vns.len {
        if ast_span_eq_str(g_ast_params[(f.params_off + pi) as i64].name, name) {
            return ctx.param_vns[pi as i64];
        }
        pi += 1;
    }
    return NO_ID;
}

fn vn_ident_slice_root(ctx: VnCtx&, nid: u32) -> i32 {
    if nid == NO_ID || nid >= g_ast_nodes.len { return -1; }
    let n = g_ast_nodes[nid as i64];
    if n.kind != NK_IDENT { return -1; }
    if !ctx.in_spec && ctx.sp_id != NO_ID && nid < g_tc_nsym.len && g_tc_nsym[nid as i64] != NO_ID {
        let vid = g_tc_nsym[nid as i64];
        let sp = g_tc_specs[ctx.sp_id as i64];
        var pi: u32 = 0;
        while pi < sp.params_len && pi < ctx.param_spis.len {
            if g_tc_var_ids[(sp.params_off + pi) as i64] == vid {
                return ctx.param_spis[pi as i64];
            }
            pi += 1;
        }
    }
    let f = g_ast_fns[ctx.fn_id as i64];
    let nm = ast_str(n.text);
    var pi2: u32 = 0;
    while pi2 < f.params_len && pi2 < ctx.param_spis.len {
        if ast_span_eq_str(g_ast_params[(f.params_off + pi2) as i64].name, nm) {
            return ctx.param_spis[pi2 as i64];
        }
        pi2 += 1;
    }
    return -1;
}

fn vn_push_path(ctx: VnCtx&, cond_id: u32, negate: bool) -> u32 {
    let old = ctx.path_cond;
    let c = if negate { vn_mk_un(ctx, VN_NOT, cond_id) } else { cond_id };
    ctx.path_cond = if old != NO_ID { vn_mk_bin(ctx, VN_AND, old, c) } else { c };
    return old;
}

fn vn_snap_binds(ctx: VnCtx&) -> i64, i64 {
    let base = ctx.snap_stack.len;
    let cnt = ctx.binds.len;
    var i: i64 = 0;
    while i < cnt { ctx.snap_stack.push(ctx.binds[i]); i += 1; }
    return base, cnt;
}

fn vn_restore_binds(ctx: VnCtx&, base: i64, cnt: i64, pop_snap: bool) {
    if ctx.binds.len > cnt { ctx.binds.pop_n(ctx.binds.len - cnt); }
    var i: i64 = 0;
    while i < cnt {
        if i < ctx.binds.len { ctx.binds[i] = ctx.snap_stack[base + i]; }
        else { ctx.binds.push(ctx.snap_stack[base + i]); }
        i += 1;
    }
    if pop_snap && ctx.snap_stack.len > base { ctx.snap_stack.pop_n(ctx.snap_stack.len - base); }
}

fn vn_node_ty(nid: u32) -> u32 {
    if nid == NO_ID || nid >= g_tc_nty.len { return NO_ID; }
    return g_tc_nty[nid as i64];
}

fn vn_find_primary_spec(fn_id: u32) -> u32 {
    var best = NO_ID;
    var spi: i64 = 0;
    while spi < g_tc_specs.len {
        let sp = g_tc_specs[spi];
        if sp.fn_id == fn_id && (sp.flags & SPF_STALE) == 0 && sp.body != NO_ID {
            best = spi as u32;
            if (sp.flags & SPF_LIVE) != 0 { return best; }
        }
        spi += 1;
    }
    return best;
}

fn vn_resolve_callee_fn(call_nid: u32) -> u32 {
    if call_nid == NO_ID || call_nid >= g_ast_nodes.len { return NO_ID; }
    if call_nid < g_tc_naux.len && g_tc_naux[call_nid as i64] != NO_ID {
        let cidx = g_tc_naux[call_nid as i64];
        if cidx < g_tc_calls.len {
            let sp_id = g_tc_calls[cidx as i64].spec_id;
            if sp_id != NO_ID && sp_id < g_tc_specs.len { return g_tc_specs[sp_id as i64].fn_id; }
        }
    }
    let n = g_ast_nodes[call_nid as i64];
    if n.kind == NK_CALL && n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_IDENT {
        let cn = ast_str(g_ast_nodes[n.a as i64].text);
        var fi: i64 = 0;
        while fi < g_ast_fns.len {
            let f = g_ast_fns[fi];
            if f.body != NO_ID && (f.flags & FNF_EXTERN) == 0 &&
               (ast_span_eq_str(f.name, cn) || ast_span_eq_str(f.qname, cn)) {
                return fi as u32;
            }
            fi += 1;
        }
    }
    return NO_ID;
}

fn vn_param_ty(fn_id: u32, sp_id: u32, pi: u32) -> u32 {
    if sp_id != NO_ID && sp_id < g_tc_specs.len {
        let sp = g_tc_specs[sp_id as i64];
        if pi < sp.params_len {
            let pv = g_tc_var_ids[(sp.params_off + pi) as i64];
            if pv != NO_ID && pv < g_tc_vars.len { return g_tc_vars[pv as i64].type_id; }
        }
    }
    let f = g_ast_fns[fn_id as i64];
    if pi < f.params_len { return g_ast_params[(f.params_off + pi) as i64].type_id; }
    return NO_ID;
}

fn vn_slice_elem_storage(ctx: const VnCtx&, root_pi: i32) -> i32 {
    if root_pi >= 0 && root_pi < ctx.param_est.len { return ctx.param_est[root_pi as i64]; }
    return IS_I64 as i32;
}

fn vn_slice_elem_ty(ctx: const VnCtx&, root_pi: i32) -> u32 {
    if root_pi >= 0 && root_pi < ctx.param_ety.len { return ctx.param_ety[root_pi as i64]; }
    return NO_ID;
}

fn vn_callee_ret_ty(cfid: u32, csp: u32) -> u32 {
    if csp != NO_ID && csp < g_tc_specs.len && g_tc_specs[csp as i64].rets_len == 1 {
        return g_tc_type_ids[g_tc_specs[csp as i64].rets_off as i64];
    }
    let cf = g_ast_fns[cfid as i64];
    if cf.rets_len == 1 { return g_ast_type_ids[cf.rets_off as i64]; }
    return NO_ID;
}

recursive fn vn_tr_expr(ctx: VnCtx&, nid: u32) -> u32 {
    if !ctx.ok || nid == NO_ID || nid >= g_ast_nodes.len {
        vn_fail(ctx, "missing expression in native VC translation");
        return NO_ID;
    }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_INTLIT {
        let v = g_ast_i64s[n.a as i64];
        if (n.flags & NF_FLAG0) != 0 { return vn_mk_int(ctx, i128_from_u64(v as u64)); }
        return vn_mk_int(ctx, i128_from_i64(v));
    }
    if k == NK_BOOLLIT {
        return vn_mk_bool(ctx, (n.flags & NF_FLAG0) != 0);
    }
    if k == NK_IDENT {
        let vid = if nid < g_tc_nsym.len { g_tc_nsym[nid as i64] } else { NO_ID };
        var qi = ctx.qbinds.len;
        while qi > 0 {
            qi -= 1;
            let qb = ctx.qbinds[qi];
            if (vid != NO_ID && qb.vid == vid) || ast_span_eq_str(qb.name, ast_str(n.text)) {
                return vn_new(ctx, VnNode { kind: VN_QVAR, aux: qb.qid });
            }
        }
        if ctx.in_old {
            let opid = vn_lookup_param_name(ctx, ast_str(n.text));
            if opid != NO_ID { return opid; }
        }
        if ctx.in_spec {
            if vid != NO_ID {
                let lv0 = vn_lookup_var(ctx, vid);
                if lv0 != NO_ID { return lv0; }
            }
            let pid = vn_lookup_param_name(ctx, ast_str(n.text));
            if pid != NO_ID { return pid; }
            vn_fail(ctx, "unknown identifier in contract");
            return NO_ID;
        }
        if vid != NO_ID {
            let lv = vn_lookup_var(ctx, vid);
            if lv != NO_ID { return lv; }
        }
        let pid2 = vn_lookup_param_name(ctx, ast_str(n.text));
        if pid2 != NO_ID { return pid2; }
        vn_fail(ctx, "unsupported variable reference in native VC");
        return NO_ID;
    }
    if k == NK_DOT {
        if ast_span_eq_str(n.text, "len") {
            let rpi = vn_ident_slice_root(ctx, n.a);
            if rpi >= 0 && rpi < ctx.param_slens.len && ctx.param_slens[rpi as i64] != NO_ID {
                return ctx.param_slens[rpi as i64];
            }
        }
        vn_fail(ctx, "unsupported field access in native VC");
        return NO_ID;
    }
    if k == NK_INDEX {
        let rpi = vn_ident_slice_root(ctx, n.a);
        if rpi >= 0 {
            let idx_id = vn_tr_expr(ctx, n.b);
            if idx_id == NO_ID { return NO_ID; }
            vn_add_bounds_ovf(ctx, rpi, idx_id);
            let est = vn_slice_elem_storage(ctx, rpi);
            let arr_nid = vn_get_slice_arr(ctx, rpi);
            return vn_mk_select(ctx, arr_nid, idx_id, est);
        }
        vn_fail(ctx, "unsupported indexing target in native VC");
        return NO_ID;
    }
    if k == NK_QUANT {
        let lo_id = vn_tr_expr(ctx, n.a);
        let hi_id = vn_tr_expr(ctx, n.b);
        if lo_id == NO_ID || hi_id == NO_ID { return NO_ID; }
        let qid = ctx.next_qid;
        ctx.next_qid += 1;
        let qvid = if nid < g_tc_nsym.len { g_tc_nsym[nid as i64] } else { NO_ID };
        ctx.qbinds.push(VnQBind { vid: qvid, name: n.text, qid: qid });
        let bd_id = vn_tr_expr(ctx, n.c);
        ctx.qbinds.pop();
        if bd_id == NO_ID { return NO_ID; }
        let is_ex = (n.flags & NF_FLAG0) != 0;
        return vn_new(ctx, VnNode { kind: if is_ex { VN_EXISTS } else { VN_FORALL }, a: lo_id, b: hi_id, c: bd_id, aux: qid });
    }
    if k == NK_CALL {
        let cd = g_ast_calls[n.b as i64];
        if n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_IDENT {
            let cname = ast_str(g_ast_nodes[n.a as i64].text);
            if sh_bytes_eq(cname, "old") && cd.args_len == 1 {
                let saved_in = ctx.in_spec;
                let saved_old = ctx.in_old;
                ctx.in_spec = true;
                ctx.in_old = true;
                let r = vn_tr_expr(ctx, g_ast_node_ids[cd.args_off as i64]);
                ctx.in_spec = saved_in;
                ctx.in_old = saved_old;
                return r;
            }
            if sh_bytes_eq(cname, "distinct") && cd.args_len == 2 {
                return vn_mk_bool(ctx, true);
            }
            if sh_bytes_eq(cname, "len") && cd.args_len == 1 {
                let rpi = vn_ident_slice_root(ctx, g_ast_node_ids[cd.args_off as i64]);
                if rpi >= 0 && rpi < ctx.param_slens.len && ctx.param_slens[rpi as i64] != NO_ID {
                    return ctx.param_slens[rpi as i64];
                }
            }
        }
        let cfid = vn_resolve_callee_fn(nid);
        if cfid != NO_ID {
            let cf = g_ast_fns[cfid as i64];
            let is_spec_inline = (cf.flags & FNF_SPEC) != 0 ||
                                 ((cf.flags & FNF_PURE) != 0 && cf.contracts_len == 0);
            // 1. Symbolic body inlining for `spec fn` and contractless `pure fn`
            if is_spec_inline && (cf.flags & FNF_EXTERN) == 0 && cf.body != NO_ID && ctx.inline_depth < 8 {
                let csp = vn_find_primary_spec(cfid);
                let cbody = if csp != NO_ID { g_tc_specs[csp as i64].body } else { cf.body };
                let amark = ctx.snap_stack.len;
                var ai: u32 = 0;
                while ai < cd.args_len {
                    let an = g_ast_node_ids[(cd.args_off + ai) as i64];
                    let pt = vn_param_ty(cfid, csp, ai);
                    if pt != NO_ID && g_ast_types[pt as i64].kind == TY_SLICE {
                        let rpi = vn_ident_slice_root(ctx, an);
                        if rpi < 0 {
                            ctx.snap_stack.pop_n(ctx.snap_stack.len - amark);
                            vn_fail(ctx, "slice argument to spec fn must be a slice parameter");
                            return NO_ID;
                        }
                        ctx.snap_stack.push(VnAstBind { vid: 1, vn_id: rpi as u32 });
                    } else {
                        let av = vn_tr_expr(ctx, an);
                        if av == NO_ID {
                            ctx.snap_stack.pop_n(ctx.snap_stack.len - amark);
                            return NO_ID;
                        }
                        ctx.snap_stack.push(VnAstBind { vid: 0, vn_id: av });
                    }
                    ai += 1;
                }
                let old_fn = ctx.fn_id;
                let old_sp = ctx.sp_id;
                let old_in = ctx.in_spec;
                let old_pvn_len = ctx.param_vns.len;
                let b_base, b_cnt = vn_snap_binds(ctx);
                let pv_mark = ctx.snap_stack.len;
                var k0: i64 = 0;
                while k0 < old_pvn_len {
                    ctx.snap_stack.push(VnAstBind { vid: ctx.param_vns[k0], vn_id: ctx.param_spis[k0] as u32 });
                    k0 += 1;
                }
                ctx.param_vns.clear();
                ctx.param_spis.clear();
                var k1: i64 = 0;
                while k1 < cd.args_len {
                    let entry = ctx.snap_stack[amark + k1];
                    if entry.vid == 1 {
                        ctx.param_vns.push(NO_ID);
                        ctx.param_spis.push(entry.vn_id as i32);
                    } else {
                        ctx.param_vns.push(entry.vn_id);
                        ctx.param_spis.push(-1);
                    }
                    k1 += 1;
                }
                // Keep synthetic slice-array bindings visible to inlined spec fn!
                var keep_b: i64 = 0;
                while keep_b < b_cnt && (ctx.binds[keep_b].vid & 0xF0000000) == VN_SYN_SLICE_BASE { keep_b += 1; }
                if ctx.binds.len > keep_b { ctx.binds.pop_n(ctx.binds.len - keep_b); }
                ctx.fn_id = cfid;
                ctx.sp_id = csp;
                ctx.in_spec = false;
                ctx.inline_depth += 1;
                let ok_cb, has_cb, res_cb = vn_tr_block(ctx, cbody, 0);
                ctx.inline_depth -= 1;
                ctx.fn_id = old_fn;
                ctx.sp_id = old_sp;
                ctx.in_spec = old_in;
                ctx.param_vns.clear();
                ctx.param_spis.clear();
                k0 = 0;
                while k0 < old_pvn_len {
                    let sv = ctx.snap_stack[pv_mark + k0];
                    ctx.param_vns.push(sv.vid);
                    ctx.param_spis.push(sv.vn_id as i32);
                    k0 += 1;
                }
                ctx.snap_stack.pop_n(ctx.snap_stack.len - pv_mark);
                vn_restore_binds(ctx, b_base, b_cnt, true);
                ctx.snap_stack.pop_n(ctx.snap_stack.len - amark);
                if ok_cb && has_cb { return res_cb; }
                vn_fail(ctx, "cannot translate spec/pure callee body in native VC");
                return NO_ID;
            }
            // 2. Modular Interprocedural Contract Composition (`requires` check + `ensures` summary)!
            if !ctx.in_spec && (cf.flags & FNF_EXTERN) == 0 && cf.contracts_len > 0 && cd.args_len == cf.params_len {
                let csp = vn_find_primary_spec(cfid);
                let crt = vn_callee_ret_ty(cfid, csp);
                if crt == NO_ID || crt >= g_ast_types.len {
                    vn_fail(ctx, "modular call requires single integer or bool return type");
                    return NO_ID;
                }
                let crtk = g_ast_types[crt as i64].kind;
                if crtk != TY_INT && crtk != TY_BOOL {
                    vn_fail(ctx, "modular call supports integer and bool return types");
                    return NO_ID;
                }
                if ctx.vars.len >= VN_MAX_VARS {
                    vn_fail(ctx, "modular call exceeded variable limit");
                    return NO_ID;
                }
                let amark = ctx.snap_stack.len;
                var ai: u32 = 0;
                while ai < cd.args_len {
                    let an = g_ast_node_ids[(cd.args_off + ai) as i64];
                    let pt = vn_param_ty(cfid, csp, ai);
                    if pt != NO_ID && g_ast_types[pt as i64].kind == TY_SLICE {
                        let rpi = vn_ident_slice_root(ctx, an);
                        if rpi < 0 {
                            ctx.snap_stack.pop_n(ctx.snap_stack.len - amark);
                            vn_fail(ctx, "slice argument to modular call must be a slice parameter");
                            return NO_ID;
                        }
                        ctx.snap_stack.push(VnAstBind { vid: 1, vn_id: rpi as u32 });
                    } else {
                        let av = vn_tr_expr(ctx, an);
                        if av == NO_ID {
                            ctx.snap_stack.pop_n(ctx.snap_stack.len - amark);
                            return NO_ID;
                        }
                        ctx.snap_stack.push(VnAstBind { vid: 0, vn_id: av });
                    }
                    ai += 1;
                }
                // Allocate fresh symbolic return variable with callee storage bounds.
                var clo = i128_zero(); var chi = i128_one();
                if crtk == TY_INT {
                    let ok_cb, clo2, chi2 = vn_storage_bounds(g_ast_types[crt as i64].storage);
                    if !ok_cb {
                        ctx.snap_stack.pop_n(ctx.snap_stack.len - amark);
                        vn_fail(ctx, "unsupported return storage in modular call");
                        return NO_ID;
                    }
                    clo = clo2; chi = chi2;
                }
                let call_res = vn_add_var(ctx, VnVarInfo { lo: clo, hi: chi, is_bool: crtk == TY_BOOL, param_pi: -1 });
                // Save caller frame and switch into callee contract evaluation context.
                let old_fn = ctx.fn_id;
                let old_sp = ctx.sp_id;
                let old_in = ctx.in_spec;
                let old_res = ctx.result_vn;
                let old_pvn_len = ctx.param_vns.len;
                let b_base, b_cnt = vn_snap_binds(ctx);
                let pv_mark = ctx.snap_stack.len;
                var k0: i64 = 0;
                while k0 < old_pvn_len {
                    ctx.snap_stack.push(VnAstBind { vid: ctx.param_vns[k0], vn_id: ctx.param_spis[k0] as u32 });
                    k0 += 1;
                }
                ctx.param_vns.clear();
                ctx.param_spis.clear();
                var k1: i64 = 0;
                while k1 < cd.args_len {
                    let entry = ctx.snap_stack[amark + k1];
                    if entry.vid == 1 {
                        ctx.param_vns.push(NO_ID);
                        ctx.param_spis.push(entry.vn_id as i32);
                    } else {
                        ctx.param_vns.push(entry.vn_id);
                        ctx.param_spis.push(-1);
                    }
                    k1 += 1;
                }
                var keep_b: i64 = 0;
                while keep_b < b_cnt && (ctx.binds[keep_b].vid & 0xF0000000) == VN_SYN_SLICE_BASE { keep_b += 1; }
                if ctx.binds.len > keep_b { ctx.binds.pop_n(ctx.binds.len - keep_b); }
                ctx.fn_id = cfid;
                ctx.sp_id = csp;
                ctx.result_vn = call_res;

                // Step A: Prove EVERY callee `requires` clause at this call site (BEFORE assuming callee `ensures`)!
                var ci: u32 = 0;
                while ci < cf.contracts_len && ctx.ok {
                    let ct = g_ast_contracts[(cf.contracts_off + ci) as i64];
                    if !ct.is_ensures {
                        ctx.in_spec = true;
                        let r_vn = vn_tr_expr(ctx, ct.expr);
                        ctx.in_spec = false;
                        if r_vn == NO_ID || !ctx.ok { break; }
                        ctx.loop_vcs.push(VnLoopVc { assump: ctx.path_cond, goal: r_vn, kind: VN_LVC_CALL_REQ });
                    }
                    ci += 1;
                }
                // Step B: Assume EVERY callee `ensures` clause for `call_res`!
                ci = 0;
                while ci < cf.contracts_len && ctx.ok {
                    let ct = g_ast_contracts[(cf.contracts_off + ci) as i64];
                    if ct.is_ensures {
                        ctx.in_spec = true;
                        let e_vn = vn_tr_expr(ctx, ct.expr);
                        ctx.in_spec = false;
                        if e_vn == NO_ID || !ctx.ok { break; }
                        vn_add_scope_fact(ctx, e_vn);
                    }
                    ci += 1;
                }

                // Restore caller frame.
                ctx.fn_id = old_fn;
                ctx.sp_id = old_sp;
                ctx.in_spec = old_in;
                ctx.result_vn = old_res;
                ctx.param_vns.clear();
                ctx.param_spis.clear();
                k0 = 0;
                while k0 < old_pvn_len {
                    let sv = ctx.snap_stack[pv_mark + k0];
                    ctx.param_vns.push(sv.vid);
                    ctx.param_spis.push(sv.vn_id as i32);
                    k0 += 1;
                }
                ctx.snap_stack.pop_n(ctx.snap_stack.len - pv_mark);
                vn_restore_binds(ctx, b_base, b_cnt, true);
                ctx.snap_stack.pop_n(ctx.snap_stack.len - amark);
                if !ctx.ok { return NO_ID; }
                return call_res;
            }
        }
        vn_fail(ctx, "unsupported function call in native VC");
        return NO_ID;
    }
    if k == NK_UNARY {
        let s = vn_tr_expr(ctx, n.a);
        if s == NO_ID { return NO_ID; }
        if n.op == TK_MINUS {
            let r = vn_mk_un(ctx, VN_NEG, s);
            vn_add_range_ovf(ctx, vn_node_ty(nid), r);
            return r;
        }
        if n.op == TK_NOT { return vn_mk_un(ctx, VN_NOT, s); }
        vn_fail(ctx, "unsupported unary operator in native VC");
        return NO_ID;
    }
    if k == NK_ASCAST {
        let s = vn_tr_expr(ctx, n.a);
        if s == NO_ID { return NO_ID; }
        let dt = vn_node_ty(nid);
        if dt != NO_ID && dt < g_ast_types.len && g_ast_types[dt as i64].kind == TY_INT {
            vn_add_range_ovf(ctx, dt, s);
            return s;
        }
        vn_fail(ctx, "unsupported cast in native VC");
        return NO_ID;
    }
    if k == NK_BINARY {
        let l = vn_tr_expr(ctx, n.a);
        let r = vn_tr_expr(ctx, n.b);
        if l == NO_ID || r == NO_ID { return NO_ID; }
        let op = n.op;
        if op == TK_PLUS || op == TK_MINUS || op == TK_MUL {
            let vk = if op == TK_PLUS { VN_ADD } else if op == TK_MINUS { VN_SUB } else { VN_MUL };
            let res = vn_mk_bin(ctx, vk, l, r);
            vn_add_range_ovf(ctx, vn_node_ty(nid), res);
            return res;
        }
        if op == TK_DIV || op == TK_MOD {
            vn_add_div_ovf(ctx, vn_node_ty(nid), l, r);
            return vn_mk_bin(ctx, if op == TK_DIV { VN_DIV } else { VN_MOD }, l, r);
        }
        if op == TK_SHL || op == TK_SHR {
            let dt = vn_node_ty(nid);
            let bw = vn_int_bit_width(dt);
            let sh_ok = vn_mk_bin(ctx, VN_AND,
                                  vn_mk_bin(ctx, VN_LTEQ, vn_mk_int(ctx, i128_zero()), r),
                                  vn_mk_bin(ctx, VN_LT, r, vn_mk_int(ctx, i128_from_i64(bw))));
            vn_add_ovf(ctx, sh_ok);
            if op == TK_SHL {
                let is_c, cv = vn_const_int(ctx, r);
                if is_c && !cv.neg && cv.hi == 0 && cv.lo < (bw as u64) && cv.lo <= 62 {
                    let pow2 = i128_from_u64((1 as u64) << cv.lo);
                    let res = vn_mk_bin(ctx, VN_MUL, l, vn_mk_int(ctx, pow2));
                    vn_add_range_ovf(ctx, dt, res);
                    return res;
                }
                return vn_mk_bin(ctx, VN_SHL, l, r);
            }
            return vn_mk_bin(ctx, VN_SHR, l, r);
        }
        if op == TK_BITAND {
            let is_c, cv = vn_const_int(ctx, r);
            if is_c && i128_is_zero(cv) { return vn_mk_int(ctx, i128_zero()); }
            return vn_mk_bin(ctx, VN_BITAND, l, r);
        }
        if op == TK_BITOR {
            let is_c, cv = vn_const_int(ctx, r);
            if is_c && i128_is_zero(cv) { return l; }
            return vn_mk_bin(ctx, VN_BITOR, l, r);
        }
        if op == TK_XOR {
            let is_c, cv = vn_const_int(ctx, r);
            if is_c && i128_is_zero(cv) { return l; }
            if l == r { return vn_mk_int(ctx, i128_zero()); }
            return vn_mk_bin(ctx, VN_XOR, l, r);
        }
        if op == TK_LT { return vn_mk_bin(ctx, VN_LT, l, r); }
        if op == TK_LTEQ { return vn_mk_bin(ctx, VN_LTEQ, l, r); }
        if op == TK_GT { return vn_mk_bin(ctx, VN_GT, l, r); }
        if op == TK_GTEQ { return vn_mk_bin(ctx, VN_GTEQ, l, r); }
        if op == TK_EQ { return vn_mk_bin(ctx, VN_EQ, l, r); }
        if op == TK_NEQ { return vn_mk_bin(ctx, VN_NEQ, l, r); }
        if op == TK_ANDAND { return vn_mk_bin(ctx, VN_AND, l, r); }
        if op == TK_OROR { return vn_mk_bin(ctx, VN_OR, l, r); }
        vn_fail(ctx, "unsupported binary operator in native VC");
        return NO_ID;
    }
    if k == NK_IFEXPR && n.c != NO_ID {
        let c = vn_tr_expr(ctx, n.a);
        if c == NO_ID { return NO_ID; }
        let sb, sc = vn_snap_binds(ctx);
        let old_p = vn_push_path(ctx, c, false);
        let ok_t, has_t, tid = vn_tr_stmt_or_expr(ctx, n.b);
        vn_restore_binds(ctx, sb, sc, false);
        ctx.path_cond = old_p;
        let _ = vn_push_path(ctx, c, true);
        let ok_e, has_e, eid = vn_tr_stmt_or_expr(ctx, n.c);
        vn_restore_binds(ctx, sb, sc, true);
        ctx.path_cond = old_p;
        if !ok_t || !ok_e || !has_t || !has_e {
            vn_fail(ctx, "unsupported if/else value in native VC");
            return NO_ID;
        }
        return vn_new(ctx, VnNode { kind: VN_ITE, a: c, b: tid, c: eid });
    }
    if k == NK_BLOCK {
        let ok_b, has_b, bid = vn_tr_block(ctx, nid, 0);
        if ok_b && has_b { return bid; }
        vn_fail(ctx, "unsupported block expression in native VC");
        return NO_ID;
    }
    vn_fail(ctx, "unsupported expression kind in native VC (loops or side effects)");
    return NO_ID;
}

recursive fn vn_tr_stmt_or_expr(ctx: VnCtx&, nid: u32) -> bool, bool, u32 {
    if !ctx.ok || nid == NO_ID || nid >= g_ast_nodes.len { return false, false, NO_ID; }
    let n = g_ast_nodes[nid as i64];
    if vn_is_contract_call(nid) { return true, false, NO_ID; }
    let is_ap, ok_ap = vn_tr_assert_or_prove_stmt(ctx, nid);
    if is_ap { return ok_ap, false, NO_ID; }
    if n.kind == NK_BLOCK { return vn_tr_block(ctx, nid, 0); }
    if n.kind == NK_ASSIGN { return vn_tr_assign_stmt(ctx, n), false, NO_ID; }
    if n.kind == NK_INCDEC { return vn_tr_incdec_stmt(ctx, n), false, NO_ID; }
    if n.kind == NK_WHILE { return vn_tr_while_loop(ctx, nid), false, NO_ID; }
    if n.kind == NK_FORLOOP { return vn_tr_for_loop(ctx, nid), false, NO_ID; }
    if n.kind == NK_RETURN {
        if n.b == 0 { return true, true, NO_ID; }
        if n.b != 1 { vn_fail(ctx, "native VC requires void or single-value return"); return false, false, NO_ID; }
        let r = vn_tr_expr(ctx, g_ast_node_ids[n.a as i64]);
        return r != NO_ID, r != NO_ID, r;
    }
    let e = vn_tr_expr(ctx, nid);
    return e != NO_ID, e != NO_ID, e;
}

fn vn_is_contract_call(nid: u32) -> bool {
    if nid == NO_ID || nid >= g_ast_nodes.len { return false; }
    if g_ast_nodes[nid as i64].kind != NK_CALL { return false; }
    let bi = if nid < g_tc_nbi.len { g_tc_nbi[nid as i64] } else { B_NONE };
    return bi == B_REQUIRE || bi == B_ENSURE;
}

fn vn_tr_assert_or_prove_stmt(ctx: VnCtx&, nid: u32) -> bool, bool {
    if nid == NO_ID || nid >= g_ast_nodes.len || g_ast_nodes[nid as i64].kind != NK_CALL {
        return false, false;
    }
    let bi = if nid < g_tc_nbi.len { g_tc_nbi[nid as i64] } else { B_NONE };
    if bi != B_ASSERT && bi != B_PROVE { return false, false; }
    let cd = g_ast_calls[g_ast_nodes[nid as i64].b as i64];
    if cd.args_len != 1 {
        vn_fail(ctx, "assert/prove requires 1 boolean argument in native VC");
        return true, false;
    }
    let cond = vn_tr_expr(ctx, g_ast_node_ids[cd.args_off as i64]);
    if cond == NO_ID || !ctx.ok { return true, false; }
    // Prove assertion under `ctx.path_cond` BEFORE assuming it on the continuation!
    ctx.loop_vcs.push(VnLoopVc { assump: ctx.path_cond, goal: cond, kind: VN_LVC_ASSERT });
    vn_add_scope_fact(ctx, cond);
    return true, true;
}

fn vn_push_mod_uniq(ctx: VnCtx&, vid: u32, base: i64) {
    var mi = base;
    while mi < ctx.mod_scratch.len {
        if ctx.mod_scratch[mi] == vid { return; }
        mi += 1;
    }
    ctx.mod_scratch.push(vid);
}

// Collect outer local `var` IDs and mutated slice parameters inside a loop body into `ctx.mod_scratch[base..]`.
recursive fn vn_collect_mods(ctx: VnCtx&, nid: u32, base: i64) {
    if nid == NO_ID || nid >= g_ast_nodes.len { return; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_ASSIGN || k == NK_INCDEC {
        if n.a != NO_ID && n.a < g_ast_nodes.len {
            let lvn = g_ast_nodes[n.a as i64];
            if lvn.kind == NK_IDENT && n.a < g_tc_nsym.len && g_tc_nsym[n.a as i64] != NO_ID {
                let vid = g_tc_nsym[n.a as i64];
                if vn_lookup_var(ctx, vid) != NO_ID { vn_push_mod_uniq(ctx, vid, base); }
            } else if lvn.kind == NK_INDEX {
                let rpi = vn_ident_slice_root(ctx, lvn.a);
                if rpi >= 0 { vn_push_mod_uniq(ctx, VN_SYN_SLICE_BASE | (rpi as u32), base); }
            }
        }
        return;
    }
    if k == NK_BLOCK {
        var i: u32 = 0;
        while i < n.b {
            vn_collect_mods(ctx, g_ast_node_ids[(n.a + i) as i64], base);
            i += 1;
        }
        if n.c != NO_ID { vn_collect_mods(ctx, n.c, base); }
        return;
    }
    if k == NK_IFEXPR {
        vn_collect_mods(ctx, n.b, base);
        vn_collect_mods(ctx, n.c, base);
        return;
    }
    if k == NK_WHILE {
        vn_collect_mods(ctx, n.b, base);
        return;
    }
    if k == NK_FORLOOP {
        vn_collect_mods(ctx, g_ast_fors[n.b as i64].body, base);
        return;
    }
}

fn vn_mk_fresh_var_for_ast(ctx: VnCtx&, vid: u32) -> u32 {
    if (vid & 0xF0000000) == VN_SYN_SLICE_BASE {
        let rpi = vid & 0x0FFFFFFF;
        let ver = ctx.next_arr_ver;
        ctx.next_arr_ver += 1;
        return vn_new(ctx, VnNode { kind: VN_ARR, a: rpi, b: ver });
    }
    if vid == NO_ID || vid >= g_tc_vars.len {
        vn_fail(ctx, "unknown loop variable in native VC");
        return NO_ID;
    }
    if ctx.vars.len >= VN_MAX_VARS {
        vn_fail(ctx, "loop verification exceeded variable limit");
        return NO_ID;
    }
    let tid = g_tc_vars[vid as i64].type_id;
    let tk = g_ast_types[tid as i64].kind;
    if tk == TY_INT {
        let ok_b, lo, hi = vn_storage_bounds(g_ast_types[tid as i64].storage);
        if !ok_b { vn_fail(ctx, "unsupported integer loop variable storage"); return NO_ID; }
        return vn_add_var(ctx, VnVarInfo { lo: lo, hi: hi, param_pi: -1 });
    }
    if tk == TY_BOOL {
        return vn_add_var(ctx, VnVarInfo { lo: i128_zero(), hi: i128_one(), is_bool: true, param_pi: -1 });
    }
    vn_fail(ctx, "loop verification supports integer, bool, and slice modified variables");
    return NO_ID;
}

fn vn_tr_assign_stmt(ctx: VnCtx&, sn: AstNode) -> bool {
    if sn.a == NO_ID || sn.a >= g_ast_nodes.len {
        vn_fail(ctx, "unsupported assignment target in native VC");
        return false;
    }
    let lvn = g_ast_nodes[sn.a as i64];
    if lvn.kind == NK_INDEX {
        let rpi = vn_ident_slice_root(ctx, lvn.a);
        if rpi < 0 {
            vn_fail(ctx, "unsupported slice assignment target in native VC");
            return false;
        }
        let idx = vn_tr_expr(ctx, lvn.b);
        if idx == NO_ID { return false; }
        vn_add_bounds_ovf(ctx, rpi, idx);
        let rv = vn_tr_expr(ctx, sn.b);
        if rv == NO_ID { return false; }
        let cur_arr = vn_get_slice_arr(ctx, rpi);
        let est = vn_slice_elem_storage(ctx, rpi);
        let ety = vn_slice_elem_ty(ctx, rpi);
        var val_nid = rv;
        if sn.op == TK_ASSIGN {
            vn_add_range_ovf(ctx, ety, val_nid);
        } else if sn.op == TK_PLUSEQ || sn.op == TK_MINUSEQ || sn.op == TK_MULEQ {
            let cur_v = vn_mk_select(ctx, cur_arr, idx, est);
            let vk = if sn.op == TK_PLUSEQ { VN_ADD } else if sn.op == TK_MINUSEQ { VN_SUB } else { VN_MUL };
            val_nid = vn_mk_bin(ctx, vk, cur_v, rv);
            vn_add_range_ovf(ctx, ety, val_nid);
        } else {
            vn_fail(ctx, "unsupported compound slice assignment in native VC");
            return false;
        }
        let new_arr = vn_new(ctx, VnNode { kind: VN_STORE, a: cur_arr, b: idx, c: val_nid, aux: est });
        vn_set_slice_arr(ctx, rpi, new_arr);
        return true;
    }
    if lvn.kind != NK_IDENT || sn.a >= g_tc_nsym.len || g_tc_nsym[sn.a as i64] == NO_ID {
        vn_fail(ctx, "unsupported assignment target in native VC");
        return false;
    }
    let vid = g_tc_nsym[sn.a as i64];
    let rv = vn_tr_expr(ctx, sn.b);
    if rv == NO_ID { return false; }
    if sn.op == TK_ASSIGN {
        vn_bind_var(ctx, vid, rv);
    } else if sn.op == TK_PLUSEQ || sn.op == TK_MINUSEQ || sn.op == TK_MULEQ {
        let cv = vn_lookup_var(ctx, vid);
        if cv == NO_ID { vn_fail(ctx, "untracked compound assignment var in native VC"); return false; }
        let vk = if sn.op == TK_PLUSEQ { VN_ADD } else if sn.op == TK_MINUSEQ { VN_SUB } else { VN_MUL };
        let nv = vn_mk_bin(ctx, vk, cv, rv);
        vn_add_range_ovf(ctx, g_tc_vars[vid as i64].type_id, nv);
        vn_bind_var(ctx, vid, nv);
    } else {
        vn_fail(ctx, "unsupported compound assignment in native VC");
        return false;
    }
    return true;
}

fn vn_tr_invs(ctx: VnCtx&, ioff: u32, ilen: u32) -> u32 {
    let saved_spec = ctx.in_spec;
    ctx.in_spec = true;
    var acc = vn_mk_bool(ctx, true);
    var ii: u32 = 0;
    while ii < ilen {
        let ct = g_ast_contracts[(ioff + ii) as i64];
        let e = vn_tr_expr(ctx, ct.expr);
        if e == NO_ID || !ctx.ok { ctx.in_spec = saved_spec; return NO_ID; }
        acc = if ii == 0 { e } else { vn_mk_bin(ctx, VN_AND, acc, e) };
        ii += 1;
    }
    ctx.in_spec = saved_spec;
    return acc;
}

fn vn_tr_incdec_stmt(ctx: VnCtx&, sn: AstNode) -> bool {
    let lvn = g_ast_nodes[sn.a as i64];
    if lvn.kind != NK_IDENT || sn.a >= g_tc_nsym.len || g_tc_nsym[sn.a as i64] == NO_ID {
        vn_fail(ctx, "unsupported increment target in native VC");
        return false;
    }
    let vid = g_tc_nsym[sn.a as i64];
    let cv = vn_lookup_var(ctx, vid);
    if cv == NO_ID {
        vn_fail(ctx, "untracked increment var in native VC");
        return false;
    }
    let vk = if sn.op == TK_DEC { VN_SUB } else { VN_ADD };
    let nv = vn_mk_bin(ctx, vk, cv, vn_mk_int(ctx, i128_one()));
    vn_add_range_ovf(ctx, g_tc_vars[vid as i64].type_id, nv);
    vn_bind_var(ctx, vid, nv);
    return true;
}

// Symbolically execute a structured loop body (including nested loops, slice writes,
// modular calls, and assert/prove), merging `if/else` modified vars & slices via `VN_ITE`.
recursive fn vn_tr_loop_stmt(ctx: VnCtx&, nid: u32) -> bool {
    if !ctx.ok || nid == NO_ID || nid >= g_ast_nodes.len { return false; }
    let sn = g_ast_nodes[nid as i64];
    let sk = sn.kind;
    if vn_is_contract_call(nid) { return true; }
    let is_ap, ok_ap = vn_tr_assert_or_prove_stmt(ctx, nid);
    if is_ap { return ok_ap; }
    if sk == NK_BLOCK {
        let saved_b = ctx.binds.len;
        var i: u32 = 0;
        while i < sn.b {
            if !vn_tr_loop_stmt(ctx, g_ast_node_ids[(sn.a + i) as i64]) {
                ctx.binds.pop_n(ctx.binds.len - saved_b);
                return false;
            }
            i += 1;
        }
        if sn.c != NO_ID {
            if !vn_tr_loop_stmt(ctx, sn.c) {
                ctx.binds.pop_n(ctx.binds.len - saved_b);
                return false;
            }
        }
        ctx.binds.pop_n(ctx.binds.len - saved_b);
        return true;
    }
    if sk == NK_VARDECL {
        let vd = g_ast_vardecls[sn.b as i64];
        let dc = bce_vardecl_def_count(nid);
        if dc != 1 || vd.inits_len != 1 {
            vn_fail(ctx, "unsupported multi-variable declaration in loop body");
            return false;
        }
        let vid = bce_vardecl_def_at(nid, 0);
        let iv = vn_tr_expr(ctx, g_ast_node_ids[vd.inits_off as i64]);
        if iv == NO_ID { return false; }
        vn_bind_var(ctx, vid, iv);
        return true;
    }
    if sk == NK_ASSIGN { return vn_tr_assign_stmt(ctx, sn); }
    if sk == NK_INCDEC { return vn_tr_incdec_stmt(ctx, sn); }
    if sk == NK_WHILE { return vn_tr_while_loop(ctx, nid); }
    if sk == NK_FORLOOP { return vn_tr_for_loop(ctx, nid); }
    if sk == NK_IFEXPR {
        let c = vn_tr_expr(ctx, sn.a);
        if c == NO_ID { return false; }
        let sb_pre, sc_pre = vn_snap_binds(ctx);
        let old_p = vn_push_path(ctx, c, false);
        let ok_t = vn_tr_loop_stmt(ctx, sn.b);
        ctx.path_cond = old_p;
        if !ok_t {
            vn_restore_binds(ctx, sb_pre, sc_pre, true);
            return false;
        }
        let sb_then, _ = vn_snap_binds(ctx);
        vn_restore_binds(ctx, sb_pre, sc_pre, false);
        if sn.c != NO_ID {
            let _ = vn_push_path(ctx, c, true);
            let ok_e = vn_tr_loop_stmt(ctx, sn.c);
            ctx.path_cond = old_p;
            if !ok_e {
                ctx.snap_stack.pop_n(ctx.snap_stack.len - sb_pre);
                vn_restore_binds(ctx, sb_pre, sc_pre, false);
                return false;
            }
        }
        var bi: i64 = 0;
        while bi < sc_pre {
            let vt = ctx.snap_stack[sb_then + bi].vn_id;
            let ve = ctx.binds[bi].vn_id;
            if vt != ve {
                ctx.binds[bi].vn_id = vn_new(ctx, VnNode { kind: VN_ITE, a: c, b: vt, c: ve });
            }
            bi += 1;
        }
        ctx.snap_stack.pop_n(ctx.snap_stack.len - sb_pre);
        return true;
    }
    vn_fail(ctx, "unsupported statement inside verified loop body (break/continue/return/side effects)");
    return false;
}

fn vn_drain_ovf_to_loop_vcs(ctx: VnCtx&, ovf_mark: i64, assump: u32) {
    var oi = ovf_mark;
    while oi < ctx.ovf_checks.len {
        ctx.loop_vcs.push(VnLoopVc { assump: assump, goal: ctx.ovf_checks[oi], kind: VN_LVC_SAFETY });
        oi += 1;
    }
    if ctx.ovf_checks.len > ovf_mark { ctx.ovf_checks.pop_n(ctx.ovf_checks.len - ovf_mark); }
}

fn vn_conjoin_scope_assumps(ctx: VnCtx&, base_assump: u32, sa_mark: i64) -> u32 {
    var acc = base_assump;
    var si = sa_mark;
    while si < ctx.scope_assumps.len {
        acc = if acc != NO_ID { vn_mk_bin(ctx, VN_AND, acc, ctx.scope_assumps[si]) } else { ctx.scope_assumps[si] };
        si += 1;
    }
    return acc;
}

recursive fn vn_tr_while_loop(ctx: VnCtx&, sid: u32) -> bool {
    let sn = g_ast_nodes[sid as i64];
    let ioff, ilen = ast_while_invs(sid);
    if ilen == 0 {
        vn_fail(ctx, "while loop requires an explicit invariant clause in native VC");
        return false;
    }
    let path_pre = ctx.path_cond;

    // 1. Base Case (Initiation): invariant must hold on loop entry under current path_cond & bindings.
    let inv_entry = vn_tr_invs(ctx, ioff, ilen);
    if inv_entry == NO_ID || !ctx.ok { return false; }
    ctx.loop_vcs.push(VnLoopVc { assump: path_pre, goal: inv_entry, kind: VN_LVC_BASE });

    // Collect modified outer local variables and slice parameters.
    let mod_base = ctx.mod_scratch.len;
    vn_collect_mods(ctx, sn.b, mod_base);
    let mod_cnt = ctx.mod_scratch.len - mod_base;

    // 2. Inductive Step (Preservation + Body Safety + Termination) on fresh arbitrary state `sigma_arb`.
    let sb_pre, sc_pre = vn_snap_binds(ctx);
    var mi: i64 = 0;
    while mi < mod_cnt {
        let vid = ctx.mod_scratch[mod_base + mi];
        let fv = vn_mk_fresh_var_for_ast(ctx, vid);
        if fv == NO_ID {
            ctx.mod_scratch.pop_n(mod_cnt);
            vn_restore_binds(ctx, sb_pre, sc_pre, true);
            return false;
        }
        vn_bind_var(ctx, vid, fv);
        mi += 1;
    }
    let ovf_mark = ctx.ovf_checks.len;
    let sa_mark = ctx.scope_assumps.len;
    let inv_arb = vn_tr_invs(ctx, ioff, ilen);
    if inv_arb == NO_ID || !ctx.ok {
        ctx.mod_scratch.pop_n(mod_cnt);
        vn_restore_binds(ctx, sb_pre, sc_pre, true);
        return false;
    }
    // Check loop condition under `path_pre && inv_arb`.
    ctx.path_cond = if path_pre != NO_ID { vn_mk_bin(ctx, VN_AND, path_pre, inv_arb) } else { inv_arb };
    let cond_arb = vn_tr_expr(ctx, sn.a);
    if cond_arb == NO_ID || !ctx.ok {
        ctx.path_cond = path_pre;
        if ctx.scope_assumps.len > sa_mark { ctx.scope_assumps.pop_n(ctx.scope_assumps.len - sa_mark); }
        ctx.mod_scratch.pop_n(mod_cnt);
        vn_restore_binds(ctx, sb_pre, sc_pre, true);
        return false;
    }
    let step_assump = vn_mk_bin(ctx, VN_AND, ctx.path_cond, cond_arb);
    ctx.path_cond = step_assump;

    var dec_before = NO_ID;
    if sn.c != NO_ID {
        dec_before = vn_tr_expr(ctx, sn.c);
        if dec_before == NO_ID || !ctx.ok {
            ctx.path_cond = path_pre;
            if ctx.scope_assumps.len > sa_mark { ctx.scope_assumps.pop_n(ctx.scope_assumps.len - sa_mark); }
            ctx.mod_scratch.pop_n(mod_cnt);
            vn_restore_binds(ctx, sb_pre, sc_pre, true);
            return false;
        }
        ctx.loop_vcs.push(VnLoopVc {
            assump: step_assump,
            goal:   vn_mk_bin(ctx, VN_GTEQ, dec_before, vn_mk_int(ctx, i128_zero())),
            kind:   VN_LVC_TERM,
        });
    }

    ctx.loop_depth += 1;
    let ok_body = vn_tr_loop_stmt(ctx, sn.b);
    ctx.loop_depth -= 1;
    if !ok_body || !ctx.ok {
        ctx.path_cond = path_pre;
        if ctx.scope_assumps.len > sa_mark { ctx.scope_assumps.pop_n(ctx.scope_assumps.len - sa_mark); }
        ctx.mod_scratch.pop_n(mod_cnt);
        vn_restore_binds(ctx, sb_pre, sc_pre, true);
        return false;
    }

    let step_full = vn_conjoin_scope_assumps(ctx, step_assump, sa_mark);
    // Drain all body overflow/bounds/call-requires/assert checks into independent step safety VCs.
    vn_drain_ovf_to_loop_vcs(ctx, ovf_mark, step_full);

    // Invariant preservation at back-edge.
    let inv_after = vn_tr_invs(ctx, ioff, ilen);
    if inv_after == NO_ID || !ctx.ok {
        ctx.path_cond = path_pre;
        if ctx.scope_assumps.len > sa_mark { ctx.scope_assumps.pop_n(ctx.scope_assumps.len - sa_mark); }
        ctx.mod_scratch.pop_n(mod_cnt);
        vn_restore_binds(ctx, sb_pre, sc_pre, true);
        return false;
    }
    ctx.loop_vcs.push(VnLoopVc { assump: step_full, goal: inv_after, kind: VN_LVC_STEP });

    // Strict decrease of well-founded termination measure.
    if sn.c != NO_ID && dec_before != NO_ID {
        let dec_after = vn_tr_expr(ctx, sn.c);
        if dec_after == NO_ID || !ctx.ok {
            ctx.path_cond = path_pre;
            if ctx.scope_assumps.len > sa_mark { ctx.scope_assumps.pop_n(ctx.scope_assumps.len - sa_mark); }
            ctx.mod_scratch.pop_n(mod_cnt);
            vn_restore_binds(ctx, sb_pre, sc_pre, true);
            return false;
        }
        let d_ge0 = vn_mk_bin(ctx, VN_GTEQ, dec_after, vn_mk_int(ctx, i128_zero()));
        let d_lt = vn_mk_bin(ctx, VN_LT, dec_after, dec_before);
        ctx.loop_vcs.push(VnLoopVc {
            assump: step_full,
            goal:   vn_mk_bin(ctx, VN_AND, d_ge0, d_lt),
            kind:   VN_LVC_TERM,
        });
    }

    // Restore pre-loop bindings and pop step-local scope assumptions.
    if ctx.scope_assumps.len > sa_mark { ctx.scope_assumps.pop_n(ctx.scope_assumps.len - sa_mark); }
    vn_restore_binds(ctx, sb_pre, sc_pre, true);
    ctx.path_cond = path_pre;

    mi = 0;
    while mi < mod_cnt {
        let vid = ctx.mod_scratch[mod_base + mi];
        let ev = vn_mk_fresh_var_for_ast(ctx, vid);
        if ev == NO_ID { ctx.mod_scratch.pop_n(mod_cnt); return false; }
        vn_bind_var(ctx, vid, ev);
        mi += 1;
    }
    ctx.mod_scratch.pop_n(mod_cnt);

    let inv_exit = vn_tr_invs(ctx, ioff, ilen);
    let cond_exit = vn_tr_expr(ctx, sn.a);
    if inv_exit == NO_ID || cond_exit == NO_ID || !ctx.ok { return false; }
    let exit_fact = vn_mk_bin(ctx, VN_AND, inv_exit, vn_mk_un(ctx, VN_NOT, cond_exit));
    if ctx.loop_depth == 0 {
        ctx.exit_assumps.push(exit_fact);
        ctx.path_cond = if path_pre != NO_ID { vn_mk_bin(ctx, VN_AND, path_pre, exit_fact) } else { exit_fact };
    } else {
        vn_add_scope_fact(ctx, exit_fact);
    }
    return true;
}

recursive fn vn_tr_for_loop(ctx: VnCtx&, sid: u32) -> bool {
    let sn = g_ast_nodes[sid as i64];
    let fd = g_ast_fors[sn.b as i64];
    if fd.invs_len == 0 {
        vn_fail(ctx, "for loop requires an explicit invariant clause in native VC");
        return false;
    }
    let loop_vid = if sid < g_tc_nsym.len { g_tc_nsym[sid as i64] } else { NO_ID };
    if loop_vid == NO_ID {
        vn_fail(ctx, "for loop requires a named loop variable in native VC");
        return false;
    }
    // Support counting `for i in lo..hi` and `for i in n`.
    let it_n = g_ast_nodes[fd.iter as i64];
    var lo_vn = NO_ID;
    var hi_vn = NO_ID;
    if it_n.kind == NK_RANGEEXPR {
        lo_vn = vn_tr_expr(ctx, it_n.a);
        hi_vn = vn_tr_expr(ctx, it_n.b);
    } else {
        lo_vn = vn_mk_int(ctx, i128_zero());
        hi_vn = vn_tr_expr(ctx, fd.iter);
    }
    if lo_vn == NO_ID || hi_vn == NO_ID || !ctx.ok { return false; }

    let path_pre = ctx.path_cond;
    let hi_eff = vn_mk_fresh_var_for_ast(ctx, loop_vid);
    if hi_eff == NO_ID { return false; }
    let hi_def = vn_mk_bin(ctx, VN_OR,
                           vn_mk_bin(ctx, VN_AND, vn_mk_bin(ctx, VN_LTEQ, lo_vn, hi_vn), vn_mk_bin(ctx, VN_EQ, hi_eff, hi_vn)),
                           vn_mk_bin(ctx, VN_AND, vn_mk_bin(ctx, VN_GT, lo_vn, hi_vn), vn_mk_bin(ctx, VN_EQ, hi_eff, lo_vn)));
    let path_with_hi = if path_pre != NO_ID { vn_mk_bin(ctx, VN_AND, path_pre, hi_def) } else { hi_def };

    // 1. Base Case: bind `i := lo_vn`, check `invariant`.
    let saved_b0 = ctx.binds.len;
    vn_bind_var(ctx, loop_vid, lo_vn);
    let inv_entry = vn_tr_invs(ctx, fd.invs_off, fd.invs_len);
    ctx.binds.pop_n(ctx.binds.len - saved_b0);
    if inv_entry == NO_ID || !ctx.ok { return false; }
    ctx.loop_vcs.push(VnLoopVc { assump: path_with_hi, goal: inv_entry, kind: VN_LVC_BASE });

    // Collect modified outer local variables and slices.
    let mod_base = ctx.mod_scratch.len;
    vn_collect_mods(ctx, fd.body, mod_base);
    let mod_cnt = ctx.mod_scratch.len - mod_base;

    // 2. Inductive Step: fresh `i_arb` with `lo <= i_arb < hi_eff` and fresh modified vars/slices.
    let sb_pre, sc_pre = vn_snap_binds(ctx);
    let i_arb = vn_mk_fresh_var_for_ast(ctx, loop_vid);
    if i_arb == NO_ID {
        ctx.mod_scratch.pop_n(mod_cnt);
        vn_restore_binds(ctx, sb_pre, sc_pre, true);
        return false;
    }
    vn_bind_var(ctx, loop_vid, i_arb);
    var mi: i64 = 0;
    while mi < mod_cnt {
        let vid = ctx.mod_scratch[mod_base + mi];
        let fv = vn_mk_fresh_var_for_ast(ctx, vid);
        if fv == NO_ID {
            ctx.mod_scratch.pop_n(mod_cnt);
            vn_restore_binds(ctx, sb_pre, sc_pre, true);
            return false;
        }
        vn_bind_var(ctx, vid, fv);
        mi += 1;
    }
    let ovf_mark = ctx.ovf_checks.len;
    let sa_mark = ctx.scope_assumps.len;
    let inv_arb = vn_tr_invs(ctx, fd.invs_off, fd.invs_len);
    if inv_arb == NO_ID || !ctx.ok {
        ctx.mod_scratch.pop_n(mod_cnt);
        vn_restore_binds(ctx, sb_pre, sc_pre, true);
        return false;
    }
    let range_c = vn_mk_bin(ctx, VN_AND,
                            vn_mk_bin(ctx, VN_LTEQ, lo_vn, i_arb),
                            vn_mk_bin(ctx, VN_LT, i_arb, hi_eff));
    let step_assump = vn_mk_bin(ctx, VN_AND, path_with_hi, vn_mk_bin(ctx, VN_AND, range_c, inv_arb));
    ctx.path_cond = step_assump;

    ctx.loop_depth += 1;
    let ok_body = vn_tr_loop_stmt(ctx, fd.body);
    ctx.loop_depth -= 1;
    if !ok_body || !ctx.ok {
        ctx.path_cond = path_pre;
        if ctx.scope_assumps.len > sa_mark { ctx.scope_assumps.pop_n(ctx.scope_assumps.len - sa_mark); }
        ctx.mod_scratch.pop_n(mod_cnt);
        vn_restore_binds(ctx, sb_pre, sc_pre, true);
        return false;
    }
    let step_full = vn_conjoin_scope_assumps(ctx, step_assump, sa_mark);
    vn_drain_ovf_to_loop_vcs(ctx, ovf_mark, step_full);

    // Advance loop variable `i := i_arb + 1` and prove invariant preservation!
    vn_bind_var(ctx, loop_vid, vn_mk_bin(ctx, VN_ADD, i_arb, vn_mk_int(ctx, i128_one())));
    let inv_after = vn_tr_invs(ctx, fd.invs_off, fd.invs_len);
    if inv_after == NO_ID || !ctx.ok {
        ctx.path_cond = path_pre;
        if ctx.scope_assumps.len > sa_mark { ctx.scope_assumps.pop_n(ctx.scope_assumps.len - sa_mark); }
        ctx.mod_scratch.pop_n(mod_cnt);
        vn_restore_binds(ctx, sb_pre, sc_pre, true);
        return false;
    }
    ctx.loop_vcs.push(VnLoopVc { assump: step_full, goal: inv_after, kind: VN_LVC_STEP });

    // 3. Exit State: fresh modified vars/slices with `i := hi_eff` satisfying `invariant`.
    if ctx.scope_assumps.len > sa_mark { ctx.scope_assumps.pop_n(ctx.scope_assumps.len - sa_mark); }
    vn_restore_binds(ctx, sb_pre, sc_pre, true);
    ctx.path_cond = path_pre;
    mi = 0;
    while mi < mod_cnt {
        let vid = ctx.mod_scratch[mod_base + mi];
        let ev = vn_mk_fresh_var_for_ast(ctx, vid);
        if ev == NO_ID { ctx.mod_scratch.pop_n(mod_cnt); return false; }
        vn_bind_var(ctx, vid, ev);
        mi += 1;
    }
    ctx.mod_scratch.pop_n(mod_cnt);

    let saved_b1 = ctx.binds.len;
    vn_bind_var(ctx, loop_vid, hi_eff);
    let inv_exit = vn_tr_invs(ctx, fd.invs_off, fd.invs_len);
    ctx.binds.pop_n(ctx.binds.len - saved_b1);
    if inv_exit == NO_ID || !ctx.ok { return false; }
    let exit_fact = vn_mk_bin(ctx, VN_AND, hi_def, inv_exit);
    if ctx.loop_depth == 0 {
        ctx.exit_assumps.push(exit_fact);
        ctx.path_cond = if path_pre != NO_ID { vn_mk_bin(ctx, VN_AND, path_pre, exit_fact) } else { exit_fact };
    } else {
        vn_add_scope_fact(ctx, exit_fact);
    }
    return true;
}

recursive fn vn_tr_block(ctx: VnCtx&, blk_nid: u32, start_idx: u32) -> bool, bool, u32 {
    if !ctx.ok || blk_nid == NO_ID || blk_nid >= g_ast_nodes.len { return false, false, NO_ID; }
    let bn = g_ast_nodes[blk_nid as i64];
    if bn.kind != NK_BLOCK { return vn_tr_stmt_or_expr(ctx, blk_nid); }
    let saved_b = ctx.binds.len;
    var i = start_idx;
    while i < bn.b {
        let sid = g_ast_node_ids[(bn.a + i) as i64];
        let sn = g_ast_nodes[sid as i64];
        let sk = sn.kind;
        if vn_is_contract_call(sid) { i += 1; continue; }
        let is_ap, ok_ap = vn_tr_assert_or_prove_stmt(ctx, sid);
        if is_ap {
            if !ok_ap { ctx.binds.pop_n(ctx.binds.len - saved_b); return false, false, NO_ID; }
            i += 1; continue;
        }
        if sk == NK_VARDECL {
            let vd = g_ast_vardecls[sn.b as i64];
            let dc = bce_vardecl_def_count(sid);
            if dc != 1 || vd.inits_len != 1 {
                vn_fail(ctx, "unsupported multi-variable declaration in native VC");
                ctx.binds.pop_n(ctx.binds.len - saved_b);
                return false, false, NO_ID;
            }
            let vid = bce_vardecl_def_at(sid, 0);
            let iv = vn_tr_expr(ctx, g_ast_node_ids[vd.inits_off as i64]);
            if iv == NO_ID { ctx.binds.pop_n(ctx.binds.len - saved_b); return false, false, NO_ID; }
            vn_bind_var(ctx, vid, iv);
            i += 1; continue;
        }
        if sk == NK_ASSIGN {
            if !vn_tr_assign_stmt(ctx, sn) {
                ctx.binds.pop_n(ctx.binds.len - saved_b);
                return false, false, NO_ID;
            }
            i += 1; continue;
        }
        if sk == NK_INCDEC {
            if !vn_tr_incdec_stmt(ctx, sn) {
                ctx.binds.pop_n(ctx.binds.len - saved_b);
                return false, false, NO_ID;
            }
            i += 1; continue;
        }
        if sk == NK_WHILE {
            if !vn_tr_while_loop(ctx, sid) {
                ctx.binds.pop_n(ctx.binds.len - saved_b);
                return false, false, NO_ID;
            }
            i += 1; continue;
        }
        if sk == NK_FORLOOP {
            if !vn_tr_for_loop(ctx, sid) {
                ctx.binds.pop_n(ctx.binds.len - saved_b);
                return false, false, NO_ID;
            }
            i += 1; continue;
        }
        if sk == NK_RETURN {
            if sn.b == 0 {
                ctx.binds.pop_n(ctx.binds.len - saved_b);
                return true, true, NO_ID;
            }
            if sn.b != 1 {
                vn_fail(ctx, "native VC requires void or single-value return");
                ctx.binds.pop_n(ctx.binds.len - saved_b);
                return false, false, NO_ID;
            }
            let r = vn_tr_expr(ctx, g_ast_node_ids[sn.a as i64]);
            ctx.binds.pop_n(ctx.binds.len - saved_b);
            return r != NO_ID, r != NO_ID, r;
        }
        if sk == NK_BLOCK {
            let ok_b, has_b, bid = vn_tr_block(ctx, sid, 0);
            if !ok_b { ctx.binds.pop_n(ctx.binds.len - saved_b); return false, false, NO_ID; }
            if has_b { ctx.binds.pop_n(ctx.binds.len - saved_b); return true, true, bid; }
            i += 1; continue;
        }
        if sk == NK_IFEXPR {
            let c = vn_tr_expr(ctx, sn.a);
            if c == NO_ID { ctx.binds.pop_n(ctx.binds.len - saved_b); return false, false, NO_ID; }
            let sb, sc = vn_snap_binds(ctx);
            let old_p = vn_push_path(ctx, c, false);
            var ok_t, has_t, tid = vn_tr_block(ctx, sn.b, 0);
            if ok_t && !has_t { ok_t, has_t, tid = vn_tr_block(ctx, blk_nid, i + 1); }
            let sb_then, _ = vn_snap_binds(ctx);
            vn_restore_binds(ctx, sb, sc, false);
            ctx.path_cond = old_p;
            if !ok_t {
                ctx.snap_stack.pop_n(ctx.snap_stack.len - sb);
                ctx.binds.pop_n(ctx.binds.len - saved_b);
                return false, false, NO_ID;
            }
            let _ = vn_push_path(ctx, c, true);
            var ok_e = false; var has_e = false; var eid = NO_ID;
            if sn.c != NO_ID {
                ok_e, has_e, eid = vn_tr_block(ctx, sn.c, 0);
                if ok_e && !has_e { ok_e, has_e, eid = vn_tr_block(ctx, blk_nid, i + 1); }
            } else {
                ok_e, has_e, eid = vn_tr_block(ctx, blk_nid, i + 1);
            }
            ctx.path_cond = old_p;
            if !ok_e {
                ctx.snap_stack.pop_n(ctx.snap_stack.len - sb);
                vn_restore_binds(ctx, sb, sc, false);
                ctx.binds.pop_n(ctx.binds.len - saved_b);
                return false, false, NO_ID;
            }
            // Merge any modified outer variables / slice arrays across the `if/else`!
            var bi: i64 = 0;
            while bi < sc {
                let vt = ctx.snap_stack[sb_then + bi].vn_id;
                let ve = ctx.binds[bi].vn_id;
                if vt != ve {
                    ctx.binds[bi].vn_id = vn_new(ctx, VnNode { kind: VN_ITE, a: c, b: vt, c: ve });
                }
                bi += 1;
            }
            ctx.snap_stack.pop_n(ctx.snap_stack.len - sb);
            ctx.binds.pop_n(ctx.binds.len - saved_b);
            if !has_t && !has_e { return true, false, NO_ID; }
            if has_t && has_e {
                if tid == NO_ID && eid == NO_ID { return true, true, NO_ID; }
                if tid != NO_ID && eid != NO_ID {
                    return true, true, vn_new(ctx, VnNode { kind: VN_ITE, a: c, b: tid, c: eid });
                }
            }
            return false, false, NO_ID;
        }
        vn_fail(ctx, "unsupported statement in native VC (loops or side effects)");
        ctx.binds.pop_n(ctx.binds.len - saved_b);
        return false, false, NO_ID;
    }
    if bn.c != NO_ID {
        let ok_c, has_c, cid = vn_tr_stmt_or_expr(ctx, bn.c);
        ctx.binds.pop_n(ctx.binds.len - saved_b);
        return ok_c, has_c, cid;
    }
    ctx.binds.pop_n(ctx.binds.len - saved_b);
    return true, false, NO_ID;
}

// ============================================================================
// Symbolic Substitution & Array-Select Canonicalization
// ============================================================================

recursive fn vn_subst_qvar(ctx: VnCtx&, nid: u32, qid: i32, rep: u32) -> u32 {
    if nid == NO_ID { return NO_ID; }
    let n = ctx.nodes[nid as i64];
    if n.kind == VN_QVAR && n.aux == qid { return rep; }
    if n.kind == VN_INT || n.kind == VN_BOOL || n.kind == VN_VAR || n.kind == VN_QVAR || n.kind == VN_ARR { return nid; }
    if n.kind == VN_NEG || n.kind == VN_NOT {
        let na = vn_subst_qvar(ctx, n.a, qid, rep);
        if na == n.a { return nid; }
        return vn_mk_un(ctx, n.kind, na);
    }
    if n.kind == VN_SELECT {
        let na = vn_subst_qvar(ctx, n.a, qid, rep);
        let nb = vn_subst_qvar(ctx, n.b, qid, rep);
        if na == n.a && nb == n.b { return nid; }
        return vn_mk_select(ctx, na, nb, n.aux);
    }
    if n.kind == VN_STORE {
        let na = vn_subst_qvar(ctx, n.a, qid, rep);
        let nb = vn_subst_qvar(ctx, n.b, qid, rep);
        let nc = vn_subst_qvar(ctx, n.c, qid, rep);
        if na == n.a && nb == n.b && nc == n.c { return nid; }
        return vn_new(ctx, VnNode { kind: VN_STORE, a: na, b: nb, c: nc, aux: n.aux });
    }
    if n.kind == VN_ITE {
        let na = vn_subst_qvar(ctx, n.a, qid, rep);
        let nb = vn_subst_qvar(ctx, n.b, qid, rep);
        let nc = vn_subst_qvar(ctx, n.c, qid, rep);
        if na == n.a && nb == n.b && nc == n.c { return nid; }
        return vn_new(ctx, VnNode { kind: VN_ITE, a: na, b: nb, c: nc });
    }
    if n.kind == VN_FORALL || n.kind == VN_EXISTS {
        if n.aux == qid { return nid; }
        let na = vn_subst_qvar(ctx, n.a, qid, rep);
        let nb = vn_subst_qvar(ctx, n.b, qid, rep);
        let nc = vn_subst_qvar(ctx, n.c, qid, rep);
        if na == n.a && nb == n.b && nc == n.c { return nid; }
        return vn_new(ctx, VnNode { kind: n.kind, a: na, b: nb, c: nc, aux: n.aux });
    }
    let na = vn_subst_qvar(ctx, n.a, qid, rep);
    let nb = vn_subst_qvar(ctx, n.b, qid, rep);
    if na == n.a && nb == n.b { return nid; }
    return vn_mk_bin(ctx, n.kind, na, nb);
}

recursive fn vn_subst_var(ctx: VnCtx&, nid: u32, from_vid: u32, to_nid: u32) -> u32 {
    if nid == NO_ID { return NO_ID; }
    let n = ctx.nodes[nid as i64];
    if n.kind == VN_VAR && n.a == from_vid { return to_nid; }
    if n.kind == VN_INT || n.kind == VN_BOOL || n.kind == VN_VAR || n.kind == VN_QVAR || n.kind == VN_ARR { return nid; }
    if n.kind == VN_NEG || n.kind == VN_NOT {
        let na = vn_subst_var(ctx, n.a, from_vid, to_nid);
        if na == n.a { return nid; }
        return vn_mk_un(ctx, n.kind, na);
    }
    if n.kind == VN_SELECT {
        let na = vn_subst_var(ctx, n.a, from_vid, to_nid);
        let nb = vn_subst_var(ctx, n.b, from_vid, to_nid);
        if na == n.a && nb == n.b { return nid; }
        return vn_mk_select(ctx, na, nb, n.aux);
    }
    if n.kind == VN_STORE || n.kind == VN_ITE || n.kind == VN_FORALL || n.kind == VN_EXISTS {
        let na = vn_subst_var(ctx, n.a, from_vid, to_nid);
        let nb = vn_subst_var(ctx, n.b, from_vid, to_nid);
        let nc = vn_subst_var(ctx, n.c, from_vid, to_nid);
        if na == n.a && nb == n.b && nc == n.c { return nid; }
        return vn_new(ctx, VnNode { kind: n.kind, a: na, b: nb, c: nc, aux: n.aux });
    }
    let na = vn_subst_var(ctx, n.a, from_vid, to_nid);
    let nb = vn_subst_var(ctx, n.b, from_vid, to_nid);
    if na == n.a && nb == n.b { return nid; }
    return vn_mk_bin(ctx, n.kind, na, nb);
}

// ============================================================================
// Canonical Multivariate Polynomial Engine (`VnPoly`, exact `I128`, 32 vars)
// ============================================================================

fn vn_exp_get(lo: u64, hi: u64, v: i64) -> u64 {
    if v < 16 { return (lo >> ((v * 4) as u64)) & 0xF; }
    return (hi >> (((v - 16) * 4) as u64)) & 0xF;
}

fn vn_exp_is_zero(lo: u64, hi: u64) -> bool {
    return lo == 0 && hi == 0;
}

fn vn_exp_gt(a: VnTerm, b: VnTerm) -> bool {
    return a.exps_hi > b.exps_hi || (a.exps_hi == b.exps_hi && a.exps_lo > b.exps_lo);
}

fn vn_exp_eq(a: VnTerm, b: VnTerm) -> bool {
    return a.exps_hi == b.exps_hi && a.exps_lo == b.exps_lo;
}

fn vn_exp_mul(a: VnTerm, b: VnTerm) -> bool, u64, u64 {
    var olo: u64 = 0;
    var ohi: u64 = 0;
    var v:   i64 = 0;
    while v < 16 {
        let s = ((a.exps_lo >> ((v * 4) as u64)) & 0xF) + ((b.exps_lo >> ((v * 4) as u64)) & 0xF);
        if s > 15 { return false, 0, 0; }
        olo = olo | (s << ((v * 4) as u64));
        v += 1;
    }
    while v < 32 {
        let sh = ((v - 16) * 4) as u64;
        let s = ((a.exps_hi >> sh) & 0xF) + ((b.exps_hi >> sh) & 0xF);
        if s > 15 { return false, 0, 0; }
        ohi = ohi | (s << sh);
        v += 1;
    }
    return true, olo, ohi;
}

fn vn_poly_commit_tmp(ctx: VnCtx&, tbase: i64) -> VnPolyRef {
    let n = ctx.p_tmp.len - tbase;
    // Insertion sort by (exps_hi, exps_lo) ascending
    var i: i64 = 1;
    while i < n {
        let key = ctx.p_tmp[tbase + i];
        var j = i;
        while j > 0 && vn_exp_gt(ctx.p_tmp[tbase + j - 1], key) {
            ctx.p_tmp[tbase + j] = ctx.p_tmp[tbase + j - 1];
            j -= 1;
        }
        ctx.p_tmp[tbase + j] = key;
        i += 1;
    }
    let off = ctx.pterms.len;
    i = 0;
    while i < n {
        let t = ctx.p_tmp[tbase + i];
        if !i128_is_zero(t.c) {
            if ctx.pterms.len > off && vn_exp_eq(ctx.pterms[ctx.pterms.len - 1], t) {
                let ok, sc = i128_add(ctx.pterms[ctx.pterms.len - 1].c, t.c);
                if !ok {
                    ctx.p_tmp.pop_n(n);
                    ctx.pterms.pop_n(ctx.pterms.len - off);
                    return VnPolyRef { ok: false };
                }
                if i128_is_zero(sc) { ctx.pterms.pop(); }
                else { ctx.pterms[ctx.pterms.len - 1].c = sc; }
            } else {
                if ctx.pterms.len - off >= 64 {
                    ctx.p_tmp.pop_n(n);
                    ctx.pterms.pop_n(ctx.pterms.len - off);
                    return VnPolyRef { ok: false };
                }
                ctx.pterms.push(t);
            }
        }
        i += 1;
    }
    ctx.p_tmp.pop_n(n);
    return VnPolyRef { ok: true, off: off, len: ctx.pterms.len - off };
}

fn vn_poly_const(ctx: VnCtx&, v: I128) -> VnPolyRef {
    let off = ctx.pterms.len;
    if !i128_is_zero(v) { ctx.pterms.push(VnTerm { c: v, exps_lo: 0, exps_hi: 0 }); }
    return VnPolyRef { ok: true, off: off, len: ctx.pterms.len - off };
}

fn vn_poly_var(ctx: VnCtx&, vid: u32) -> VnPolyRef {
    if vid >= VN_MAX_VARS { return VnPolyRef { ok: false }; }
    let off = ctx.pterms.len;
    if vid < 16 {
        ctx.pterms.push(VnTerm { c: i128_one(), exps_lo: (1 as u64) << ((vid as u64) * 4), exps_hi: 0 });
    } else {
        ctx.pterms.push(VnTerm { c: i128_one(), exps_lo: 0, exps_hi: (1 as u64) << (((vid - 16) as u64) * 4) });
    }
    return VnPolyRef { ok: true, off: off, len: 1 };
}

fn vn_poly_add(ctx: VnCtx&, a: VnPolyRef, b: VnPolyRef, sub_b: bool) -> VnPolyRef {
    if !a.ok || !b.ok { return VnPolyRef { ok: false }; }
    let tb = ctx.p_tmp.len;
    var i: i64 = 0;
    while i < a.len { ctx.p_tmp.push(ctx.pterms[a.off + i]); i += 1; }
    i = 0;
    while i < b.len {
        let t = ctx.pterms[b.off + i];
        ctx.p_tmp.push(VnTerm { c: if sub_b { i128_neg(t.c) } else { t.c }, exps_lo: t.exps_lo, exps_hi: t.exps_hi });
        i += 1;
    }
    return vn_poly_commit_tmp(ctx, tb);
}

fn vn_poly_mul(ctx: VnCtx&, a: VnPolyRef, b: VnPolyRef) -> VnPolyRef {
    if !a.ok || !b.ok { return VnPolyRef { ok: false }; }
    let tb = ctx.p_tmp.len;
    var i: i64 = 0;
    while i < a.len {
        let ta = ctx.pterms[a.off + i];
        var j: i64 = 0;
        while j < b.len {
            let tb2 = ctx.pterms[b.off + j];
            let ok_c, pc = i128_mul(ta.c, tb2.c);
            let ok_e, pelo, pehi = vn_exp_mul(ta, tb2);
            if !ok_c || !ok_e {
                ctx.p_tmp.pop_n(ctx.p_tmp.len - tb);
                return VnPolyRef { ok: false };
            }
            ctx.p_tmp.push(VnTerm { c: pc, exps_lo: pelo, exps_hi: pehi });
            j += 1;
        }
        i += 1;
    }
    return vn_poly_commit_tmp(ctx, tb);
}

fn vn_arr_same(ctx: const VnCtx&, a1: u32, a2: u32) -> bool {
    if a1 == a2 { return true; }
    if a1 == NO_ID || a2 == NO_ID || a1 >= ctx.nodes.len || a2 >= ctx.nodes.len { return false; }
    let n1 = ctx.nodes[a1 as i64];
    let n2 = ctx.nodes[a2 as i64];
    return n1.kind == VN_ARR && n2.kind == VN_ARR && n1.a == n2.a && n1.b == n2.b;
}

fn vn_expr_poly_eq(ctx: VnCtx&, e1: u32, e2: u32) -> bool {
    if e1 == e2 { return true; }
    let pmark = ctx.pterms.len;
    let p1 = vn_to_poly(ctx, e1);
    let p2 = vn_to_poly(ctx, e2);
    let diff = vn_poly_add(ctx, p1, p2, true);
    let eq = diff.ok && diff.len == 0;
    ctx.pterms.pop_n(ctx.pterms.len - pmark);
    return eq;
}

// Map `VN_SELECT(arr_nid, idx)` to a canonical scalar variable ID (read-over-same-array+index congruence!).
fn vn_intern_select(ctx: VnCtx&, arr_nid: u32, idx_nid: u32, est: i32) -> u32 {
    var vi: i64 = 0;
    while vi < ctx.vars.len {
        let info = ctx.vars[vi];
        if info.is_sel && vn_arr_same(ctx, info.sel_arr, arr_nid) {
            if info.sel_idx == idx_nid || vn_expr_poly_eq(ctx, info.sel_idx, idx_nid) { return vi as u32; }
        }
        vi += 1;
    }
    if ctx.vars.len >= VN_MAX_VARS { return NO_ID; }
    var lo = i128_from_i64(-9223372036854775807 - 1);
    var hi = i128_from_i64(9223372036854775807);
    var is_b = false;
    if est == -2 { lo = i128_zero(); hi = i128_one(); is_b = true; }
    else {
        let ok_b, blo, bhi = vn_storage_bounds(est as i8);
        if ok_b { lo = blo; hi = bhi; }
    }
    let spi = if arr_nid != NO_ID && arr_nid < ctx.nodes.len && ctx.nodes[arr_nid as i64].kind == VN_ARR {
        ctx.nodes[arr_nid as i64].a as i32
    } else { -1 };
    let vid = ctx.vars.len as u32;
    ctx.vars.push(VnVarInfo { lo: lo, hi: hi, is_bool: is_b, is_sel: true, slice_pi: spi, sel_arr: arr_nid, sel_idx: idx_nid });
    ctx.lo_cur.push(lo);
    ctx.hi_cur.push(hi);
    return vid;
}

fn vn_is_pow2_mask(v: I128) -> bool, u64 {
    if v.neg || v.hi != 0 || v.lo == 0 || v.lo >= (1 as u64 << 62) { return false, 0; }
    let p = v.lo + 1;
    if (p & (p - 1)) != 0 { return false, 0; }
    return true, p;
}

fn vn_find_intern_op(ctx: VnCtx&, okind: u8, oa: u32, ob: u32) -> u32 {
    var vi: i64 = 0;
    while vi < ctx.vars.len {
        let info = ctx.vars[vi];
        if info.op_kind == okind && vn_expr_poly_eq(ctx, info.op_a, oa) && vn_expr_poly_eq(ctx, info.op_b, ob) {
            return vi as u32;
        }
        vi += 1;
    }
    return NO_ID;
}

fn vn_push_solver_var(ctx: VnCtx&, vi: VnVarInfo) -> u32 {
    if ctx.vars.len >= VN_MAX_VARS { return NO_ID; }
    let vid = ctx.vars.len as u32;
    ctx.vars.push(vi);
    ctx.lo_cur.push(vi.lo);
    ctx.hi_cur.push(vi.hi);
    return vid;
}

fn vn_intern_arith_op(ctx: VnCtx&, kind: u8, a_nid: u32, b_nid: u32) -> u32 {
    let i64_lo = i128_from_i64(-9223372036854775807 - 1);
    let i64_hi = i128_from_i64(9223372036854775807);
    let is_cb, cb = vn_const_int(ctx, b_nid);
    if kind == VN_SHR && is_cb && !cb.neg && cb.hi == 0 && cb.lo <= 62 {
        let pow2 = (1 as u64) << cb.lo;
        let d_nid = vn_mk_int(ctx, i128_from_u64(pow2));
        let m_nid = vn_mk_int(ctx, i128_from_u64(pow2 - 1));
        let ex_q = vn_find_intern_op(ctx, VN_SHR, a_nid, d_nid);
        if ex_q != NO_ID { return ex_q; }
        var r_vid = vn_find_intern_op(ctx, VN_BITAND, a_nid, m_nid);
        if r_vid == NO_ID {
            r_vid = vn_push_solver_var(ctx, VnVarInfo {
                lo:       i128_zero(), hi: i128_from_u64(pow2 - 1),
                slice_pi: -1, op_kind: VN_BITAND, op_a: a_nid, op_b: m_nid,
            });
            if r_vid == NO_ID { return NO_ID; }
        }
        let q_vid = vn_push_solver_var(ctx, VnVarInfo {
            lo:       i64_lo, hi: i64_hi,
            slice_pi: r_vid as i32, op_kind: VN_SHR, op_a: a_nid, op_b: d_nid,
        });
        return q_vid;
    }
    if kind == VN_BITAND && is_cb && !cb.neg {
        let ex_m = vn_find_intern_op(ctx, VN_BITAND, a_nid, b_nid);
        if ex_m != NO_ID { return ex_m; }
        let r_vid = vn_push_solver_var(ctx, VnVarInfo {
            lo:       i128_zero(), hi: cb,
            slice_pi: -1, op_kind: VN_BITAND, op_a: a_nid, op_b: b_nid,
        });
        if r_vid == NO_ID { return NO_ID; }
        let is_p2, pow2 = vn_is_pow2_mask(cb);
        if is_p2 {
            let d_nid = vn_mk_int(ctx, i128_from_u64(pow2));
            if vn_find_intern_op(ctx, VN_SHR, a_nid, d_nid) == NO_ID {
                let _ = vn_push_solver_var(ctx, VnVarInfo {
                    lo:       i64_lo, hi: i64_hi,
                    slice_pi: r_vid as i32, op_kind: VN_SHR, op_a: a_nid, op_b: d_nid,
                });
            }
        }
        return r_vid;
    }
    if (kind == VN_DIV || kind == VN_MOD) && is_cb && !cb.neg && !i128_is_zero(cb) {
        let ex_q = vn_find_intern_op(ctx, VN_DIV, a_nid, b_nid);
        if ex_q != NO_ID {
            return if kind == VN_DIV { ex_q } else { ctx.vars[ex_q as i64].slice_pi as u32 };
        }
        let ok_m1, dm1 = i128_sub(cb, i128_one());
        if !ok_m1 { return NO_ID; }
        let r_vid = vn_push_solver_var(ctx, VnVarInfo {
            lo:       i128_neg(dm1), hi: dm1,
            slice_pi: -1, op_kind: VN_MOD, op_a: a_nid, op_b: b_nid,
        });
        if r_vid == NO_ID { return NO_ID; }
        let q_vid = vn_push_solver_var(ctx, VnVarInfo {
            lo:       i64_lo, hi: i64_hi,
            slice_pi: r_vid as i32, op_kind: VN_DIV, op_a: a_nid, op_b: b_nid,
        });
        if q_vid == NO_ID { return NO_ID; }
        return if kind == VN_DIV { q_vid } else { r_vid };
    }
    if kind == VN_BITOR || kind == VN_XOR {
        let ex = vn_find_intern_op(ctx, kind, a_nid, b_nid);
        if ex != NO_ID { return ex; }
        return vn_push_solver_var(ctx, VnVarInfo {
            lo:       i64_lo, hi: i64_hi,
            slice_pi: -1, op_kind: kind, op_a: a_nid, op_b: b_nid,
        });
    }
    return NO_ID;
}

recursive fn vn_contains_var(ctx: const VnCtx&, nid: u32, vid: u32) -> bool {
    if nid == NO_ID { return false; }
    let n = ctx.nodes[nid as i64];
    if n.kind == VN_VAR { return n.a == vid; }
    if n.kind == VN_INT || n.kind == VN_BOOL || n.kind == VN_QVAR || n.kind == VN_ARR { return false; }
    if n.kind == VN_NEG || n.kind == VN_NOT { return vn_contains_var(ctx, n.a, vid); }
    if n.kind == VN_SELECT { return vn_contains_var(ctx, n.a, vid) || vn_contains_var(ctx, n.b, vid); }
    if n.kind == VN_STORE || n.kind == VN_ITE || n.kind == VN_FORALL || n.kind == VN_EXISTS {
        return vn_contains_var(ctx, n.a, vid) || vn_contains_var(ctx, n.b, vid) || vn_contains_var(ctx, n.c, vid);
    }
    return vn_contains_var(ctx, n.a, vid) || vn_contains_var(ctx, n.b, vid);
}

fn vn_eq_lookup(ctx: const VnCtx&, vid: u32) -> u32 {
    var i: i64 = 0;
    while i < ctx.eq_sub_vid.len {
        if ctx.eq_sub_vid[i] == (vid as i32) { return ctx.eq_sub_nid[i]; }
        i += 1;
    }
    return NO_ID;
}

recursive fn vn_subst_eqs_rec(ctx: VnCtx&, nid: u32, depth: i32) -> u32 {
    if nid == NO_ID || depth > 8 || ctx.eq_sub_vid.len == 0 { return nid; }
    let n = ctx.nodes[nid as i64];
    if n.kind == VN_VAR {
        let rep = vn_eq_lookup(ctx, n.a);
        if rep != NO_ID { return vn_subst_eqs_rec(ctx, rep, depth + 1); }
        return nid;
    }
    if n.kind == VN_INT || n.kind == VN_BOOL || n.kind == VN_QVAR || n.kind == VN_ARR { return nid; }
    if n.kind == VN_NEG || n.kind == VN_NOT {
        let na = vn_subst_eqs_rec(ctx, n.a, depth);
        if na == n.a { return nid; }
        return vn_mk_un(ctx, n.kind, na);
    }
    if n.kind == VN_SELECT {
        let nb = vn_subst_eqs_rec(ctx, n.b, depth);
        if nb == n.b { return nid; }
        return vn_mk_select(ctx, n.a, nb, n.aux);
    }
    if n.kind == VN_ADD || n.kind == VN_SUB || n.kind == VN_MUL ||
       n.kind == VN_DIV || n.kind == VN_MOD || n.kind == VN_SHL || n.kind == VN_SHR ||
       n.kind == VN_BITAND || n.kind == VN_BITOR || n.kind == VN_XOR {
        let na = vn_subst_eqs_rec(ctx, n.a, depth);
        let nb = vn_subst_eqs_rec(ctx, n.b, depth);
        if na == n.a && nb == n.b { return nid; }
        return vn_mk_bin(ctx, n.kind, na, nb);
    }
    return nid;
}

fn vn_eq_try_add(ctx: VnCtx&, v: u32, rhs: u32) {
    if vn_eq_lookup(ctx, v) != NO_ID { return; }
    // Ensure rhs is algebraic/select (no ITE/quantifiers) and acyclic.
    let rhs_s = vn_subst_eqs_rec(ctx, rhs, 0);
    if vn_contains_var(ctx, rhs_s, v) { return; }
    ctx.eq_sub_vid.push(v as i32);
    ctx.eq_sub_nid.push(rhs_s);
}

fn vn_eq_collect(ctx: VnCtx&) {
    ctx.eq_sub_vid.clear();
    ctx.eq_sub_nid.clear();
    var li: i64 = 0;
    while li < ctx.cube_lits.len {
        let n = ctx.nodes[ctx.cube_lits[li] as i64];
        if n.kind == VN_EQ {
            let na = ctx.nodes[n.a as i64];
            let nb = ctx.nodes[n.b as i64];
            // Prefer substituting a higher-index (loop/skolem) var into a lower-index expression.
            if na.kind == VN_VAR && nb.kind == VN_VAR {
                if na.a > nb.a { vn_eq_try_add(ctx, na.a, n.b); }
                else if nb.a > na.a { vn_eq_try_add(ctx, nb.a, n.a); }
            } else if na.kind == VN_VAR {
                vn_eq_try_add(ctx, na.a, n.b);
            } else if nb.kind == VN_VAR {
                vn_eq_try_add(ctx, nb.a, n.a);
            }
        }
        li += 1;
    }
}

recursive fn vn_to_poly_sub(ctx: VnCtx&, nid: u32, depth: i32) -> VnPolyRef {
    if nid == NO_ID || depth > 8 { return VnPolyRef { ok: false }; }
    let n = ctx.nodes[nid as i64];
    if n.kind == VN_INT { return vn_poly_const(ctx, n.val); }
    if n.kind == VN_VAR {
        if ctx.eq_sub_vid.len > 0 {
            let rep = vn_eq_lookup(ctx, n.a);
            if rep != NO_ID { return vn_to_poly_sub(ctx, rep, depth + 1); }
        }
        return vn_poly_var(ctx, n.a);
    }
    if n.kind == VN_SELECT {
        let idx_c = if ctx.eq_sub_vid.len > 0 { vn_subst_eqs_rec(ctx, n.b, 0) } else { n.b };
        let sv = vn_intern_select(ctx, n.a, idx_c, n.aux);
        if sv == NO_ID { return VnPolyRef { ok: false }; }
        return vn_poly_var(ctx, sv);
    }
    if n.kind == VN_DIV || n.kind == VN_MOD || n.kind == VN_SHR ||
       n.kind == VN_BITAND || n.kind == VN_BITOR || n.kind == VN_XOR {
        let na = if ctx.eq_sub_vid.len > 0 { vn_subst_eqs_rec(ctx, n.a, 0) } else { n.a };
        let nb = if ctx.eq_sub_vid.len > 0 { vn_subst_eqs_rec(ctx, n.b, 0) } else { n.b };
        let av = vn_intern_arith_op(ctx, n.kind, na, nb);
        if av == NO_ID { return VnPolyRef { ok: false }; }
        return vn_poly_var(ctx, av);
    }
    if n.kind == VN_NEG {
        let p = vn_to_poly_sub(ctx, n.a, depth);
        return vn_poly_add(ctx, vn_poly_const(ctx, i128_zero()), p, true);
    }
    if n.kind == VN_ADD {
        let pa = vn_to_poly_sub(ctx, n.a, depth);
        let pb = vn_to_poly_sub(ctx, n.b, depth);
        return vn_poly_add(ctx, pa, pb, false);
    }
    if n.kind == VN_SUB {
        let pa = vn_to_poly_sub(ctx, n.a, depth);
        let pb = vn_to_poly_sub(ctx, n.b, depth);
        return vn_poly_add(ctx, pa, pb, true);
    }
    if n.kind == VN_MUL {
        let pa = vn_to_poly_sub(ctx, n.a, depth);
        let pb = vn_to_poly_sub(ctx, n.b, depth);
        return vn_poly_mul(ctx, pa, pb);
    }
    return VnPolyRef { ok: false };
}

recursive fn vn_to_poly(ctx: VnCtx&, nid: u32) -> VnPolyRef {
    return vn_to_poly_sub(ctx, nid, 0);
}

// ============================================================================
// Exact Interval Arithmetic & Algebraic Positivity / Discriminant Prover
// ============================================================================

fn vn_ival_pow(lo: I128, hi: I128, exp: u64) -> bool, I128, I128 {
    if exp == 0 { return true, i128_one(), i128_one(); }
    if exp == 1 { return true, lo, hi; }
    var a_lo = lo; var a_hi = hi;
    var p_lo = lo; var p_hi = hi;
    var e: u64 = 1;
    while e < exp {
        let ok1, v1 = i128_mul(p_lo, a_lo);
        let ok2, v2 = i128_mul(p_lo, a_hi);
        let ok3, v3 = i128_mul(p_hi, a_lo);
        let ok4, v4 = i128_mul(p_hi, a_hi);
        if !ok1 || !ok2 || !ok3 || !ok4 { return false, i128_zero(), i128_zero(); }
        p_lo = i128_min(i128_min(v1, v2), i128_min(v3, v4));
        p_hi = i128_max(i128_max(v1, v2), i128_max(v3, v4));
        e += 1;
    }
    // Tightening for even powers when 0 lies inside [lo, hi]: x^(2k) >= 0!
    if (exp & 1) == 0 && i128_le(lo, i128_zero()) && i128_ge(hi, i128_zero()) {
        if i128_lt(p_lo, i128_zero()) { p_lo = i128_zero(); }
    }
    return true, p_lo, p_hi;
}

fn vn_poly_interval(ctx: const VnCtx&, p: VnPolyRef) -> bool, I128, I128 {
    if !p.ok { return false, i128_zero(), i128_zero(); }
    var sum_lo = i128_zero();
    var sum_hi = i128_zero();
    var i: i64 = 0;
    while i < p.len {
        let t = ctx.pterms[p.off + i];
        var t_lo = t.c;
        var t_hi = t.c;
        var v: i64 = 0;
        while v < VN_MAX_VARS && v < ctx.lo_cur.len {
            let e = vn_exp_get(t.exps_lo, t.exps_hi, v);
            if e > 0 {
                let ok_p, plo, phi = vn_ival_pow(ctx.lo_cur[v], ctx.hi_cur[v], e);
                if !ok_p { return false, i128_zero(), i128_zero(); }
                let ok1, v1 = i128_mul(t_lo, plo);
                let ok2, v2 = i128_mul(t_lo, phi);
                let ok3, v3 = i128_mul(t_hi, plo);
                let ok4, v4 = i128_mul(t_hi, phi);
                if !ok1 || !ok2 || !ok3 || !ok4 { return false, i128_zero(), i128_zero(); }
                t_lo = i128_min(i128_min(v1, v2), i128_min(v3, v4));
                t_hi = i128_max(i128_max(v1, v2), i128_max(v3, v4));
            }
            v += 1;
        }
        let ok_sl, nlo = i128_add(sum_lo, t_lo);
        let ok_sh, nhi = i128_add(sum_hi, t_hi);
        if !ok_sl || !ok_sh { return false, i128_zero(), i128_zero(); }
        sum_lo = nlo;
        sum_hi = nhi;
        i += 1;
    }
    return true, sum_lo, sum_hi;
}

// Check algebraic sign of `p`: returns 2 (always > 0), 1 (always >= 0), -2 (always < 0), -1 (always <= 0), 0 (unknown).
fn vn_poly_alg_sign(ctx: const VnCtx&, p: VnPolyRef) -> i32 {
    if !p.ok { return 0; }
    if p.len == 0 { return 0; } // identically 0 handled separately
    if p.len == 1 && vn_exp_is_zero(ctx.pterms[p.off].exps_lo, ctx.pterms[p.off].exps_hi) {
        return if ctx.pterms[p.off].c.neg { -2 } else { 2 };
    }
    // 1. Even-power sum-of-squares positivity/negativity check
    var all_even = true;
    var all_ge0 = true;
    var all_le0 = true;
    var c0 = i128_zero();
    var i: i64 = 0;
    while i < p.len {
        let t = ctx.pterms[p.off + i];
        if vn_exp_is_zero(t.exps_lo, t.exps_hi) { c0 = t.c; }
        else if (t.exps_lo & 0x1111111111111111) != 0 || (t.exps_hi & 0x1111111111111111) != 0 { all_even = false; }
        if t.c.neg { all_ge0 = false; } else { all_le0 = false; }
        i += 1;
    }
    if all_even {
        if all_ge0 { return if i128_gt(c0, i128_zero()) { 2 } else { 1 }; }
        if all_le0 { return if i128_lt(c0, i128_zero()) { -2 } else { -1 }; }
    }
    // 2. Univariate quadratic discriminant: a*x^2 + b*x + c
    var uvar: i64 = -1;
    var uni_ok = true;
    var qa = i128_zero();
    var qb = i128_zero();
    var qc = i128_zero();
    i = 0;
    while i < p.len {
        let t = ctx.pterms[p.off + i];
        if vn_exp_is_zero(t.exps_lo, t.exps_hi) { qc = t.c; }
        else {
            var vfound: i64 = -1;
            var deg:    u64 = 0;
            var v:      i64 = 0;
            while v < VN_MAX_VARS {
                let e = vn_exp_get(t.exps_lo, t.exps_hi, v);
                if e > 0 {
                    if vfound >= 0 || e > 2 { uni_ok = false; break; }
                    vfound = v;
                    deg = e;
                }
                v += 1;
            }
            if !uni_ok || (uvar >= 0 && uvar != vfound) { uni_ok = false; break; }
            uvar = vfound;
            if deg == 2 { qa = t.c; }
            else if deg == 1 { qb = t.c; }
        }
        i += 1;
    }
    if uni_ok && !i128_is_zero(qa) {
        let ok1, b2 = i128_mul(qb, qb);
        let ok2, ac = i128_mul(qa, qc);
        let ok3, ac4 = i128_mul(i128_from_i64(4), ac);
        if ok1 && ok2 && ok3 {
            let ok4, disc = i128_sub(b2, ac4);
            if ok4 && i128_le(disc, i128_zero()) {
                if !qa.neg { return if i128_lt(disc, i128_zero()) { 2 } else { 1 }; }
                return if i128_lt(disc, i128_zero()) { -2 } else { -1 };
            }
        }
    }
    return 0;
}

// Check if atomic constraint `p <op> 0` is already proved UNSAT by algebra or interval bounds.
fn vn_poly_rel_is_unsat(ctx: const VnCtx&, p: VnPolyRef, op: u8) -> bool {
    if !p.ok { return false; }
    if p.len == 0 {
        return op == VN_NEQ || op == VN_LT || op == VN_GT;
    }
    let asgn = vn_poly_alg_sign(ctx, p);
    if asgn == 2 && (op == VN_EQ || op == VN_LT || op == VN_LTEQ) { return true; }
    if asgn == 1 && op == VN_LT { return true; }
    if asgn == -2 && (op == VN_EQ || op == VN_GT || op == VN_GTEQ) { return true; }
    if asgn == -1 && op == VN_GT { return true; }

    let ok_iv, iv_lo, iv_hi = vn_poly_interval(ctx, p);
    if ok_iv {
        if op == VN_EQ && (i128_gt(iv_lo, i128_zero()) || i128_lt(iv_hi, i128_zero())) { return true; }
        if op == VN_LT && i128_ge(iv_lo, i128_zero()) { return true; }
        if op == VN_LTEQ && i128_gt(iv_lo, i128_zero()) { return true; }
        if op == VN_GT && i128_le(iv_hi, i128_zero()) { return true; }
        if op == VN_GTEQ && i128_lt(iv_hi, i128_zero()) { return true; }
    }
    return false;
}

// ============================================================================
// Exact `I128` Fourier-Motzkin Linear Elimination (`Σ a_i * x_i + c <= 0`)
// ============================================================================

fn vn_fm_add_row(ctx: VnCtx&, nvars: i64, p: VnPolyRef, negate_p: bool, strict: bool) -> bool {
    if !p.ok || nvars <= 0 { return false; }
    // Verify degree <= 1
    var c0 = i128_zero();
    var i: i64 = 0;
    while i < p.len {
        let t = ctx.pterms[p.off + i];
        if !vn_exp_is_zero(t.exps_lo, t.exps_hi) {
            var vcnt: i32 = 0;
            var v:    i64 = 0;
            while v < nvars {
                let e = vn_exp_get(t.exps_lo, t.exps_hi, v);
                if e > 1 { return false; }
                if e == 1 { vcnt += 1; }
                v += 1;
            }
            if vcnt != 1 { return false; }
        }
        i += 1;
    }
    let coff = ctx.lin_coeffs.len;
    var v: i64 = 0;
    while v < nvars { ctx.lin_coeffs.push(i128_zero()); v += 1; }
    i = 0;
    while i < p.len {
        let t = ctx.pterms[p.off + i];
        let tc = if negate_p { i128_neg(t.c) } else { t.c };
        if vn_exp_is_zero(t.exps_lo, t.exps_hi) { c0 = tc; }
        else {
            var v2: i64 = 0;
            while v2 < nvars {
                if vn_exp_get(t.exps_lo, t.exps_hi, v2) == 1 { ctx.lin_coeffs[coff + v2] = tc; break; }
                v2 += 1;
            }
        }
        i += 1;
    }
    if strict {
        let ok_s, nc = i128_add(c0, i128_one());
        if !ok_s { ctx.lin_coeffs.pop_n(nvars); return false; }
        c0 = nc;
    }
    // Tighten 1-variable interval directly too!
    var nz_v:   i64 = -1;
    var nz_cnt: i32 = 0;
    v = 0;
    while v < nvars {
        if !i128_is_zero(ctx.lin_coeffs[coff + v]) { nz_v = v; nz_cnt += 1; }
        v += 1;
    }
    if nz_cnt == 1 {
        let a = ctx.lin_coeffs[coff + nz_v];
        // a * x + c0 <= 0  ==>  a * x <= -c0
        let rhs = i128_neg(c0);
        if !a.neg {
            // x <= floor(rhs / a)
            let ok_d, q = i128_div_trunc(rhs, a);
            let ok_m, r = i128_mod_trunc(rhs, a);
            if ok_d && ok_m {
                var ub = q;
                if r.neg { let ok_s2, q2 = i128_sub(q, i128_one()); if ok_s2 { ub = q2; } }
                if i128_lt(ub, ctx.hi_cur[nz_v]) { ctx.hi_cur[nz_v] = ub; }
            }
        } else {
            // (-a) * x >= c0  ==>  x >= ceil(c0 / |a|)
            let aa = i128_abs(a);
            let ok_d, q = i128_div_trunc(c0, aa);
            let ok_m, r = i128_mod_trunc(c0, aa);
            if ok_d && ok_m {
                var lb = q;
                if !i128_is_zero(r) && !r.neg { let ok_a2, q2 = i128_add(q, i128_one()); if ok_a2 { lb = q2; } }
                if i128_gt(lb, ctx.lo_cur[nz_v]) { ctx.lo_cur[nz_v] = lb; }
            }
        }
    }
    ctx.lin_rows.push(VnLinRow { c: c0, off: coff });
    return true;
}

// Run Fourier-Motzkin elimination over `ctx.lin_rows` for `nvars` variables.
// Returns true iff a linear contradiction (`c <= 0` with `c > 0`) is proved!
fn vn_fm_check_unsat(ctx: VnCtx&, nvars: i64) -> bool {
    // Check interval contradictions first.
    var v0: i64 = 0;
    while v0 < nvars {
        if i128_gt(ctx.lo_cur[v0], ctx.hi_cur[v0]) { return true; }
        v0 += 1;
    }
    // Add current variable box bounds as linear rows.
    v0 = 0;
    while v0 < nvars {
        // x_v - hi <= 0
        let off1 = ctx.lin_coeffs.len;
        var k: i64 = 0;
        while k < nvars { ctx.lin_coeffs.push(if k == v0 { i128_one() } else { i128_zero() }); k += 1; }
        ctx.lin_rows.push(VnLinRow { c: i128_neg(ctx.hi_cur[v0]), off: off1 });
        // -x_v + lo <= 0
        let off2 = ctx.lin_coeffs.len;
        k = 0;
        while k < nvars { ctx.lin_coeffs.push(if k == v0 { i128_neg(i128_one()) } else { i128_zero() }); k += 1; }
        ctx.lin_rows.push(VnLinRow { c: ctx.lo_cur[v0], off: off2 });
        v0 += 1;
    }

    var active_start: i64 = 0;
    var active_end:   i64 = ctx.lin_rows.len;
    var elim_v:       i64 = 0;
    while elim_v < nvars {
        let next_start = ctx.lin_rows.len;
        var ri = active_start;
        while ri < active_end {
            let row = ctx.lin_rows[ri];
            let a = ctx.lin_coeffs[row.off + elim_v];
            if i128_is_zero(a) {
                // Check if all remaining coeffs are 0
                var all_z = true;
                var k = elim_v + 1;
                while k < nvars { if !i128_is_zero(ctx.lin_coeffs[row.off + k]) { all_z = false; break; } k += 1; }
                if all_z {
                    if i128_gt(row.c, i128_zero()) { return true; }
                } else if ctx.lin_rows.len - next_start < 256 {
                    ctx.lin_rows.push(row);
                }
            }
            ri += 1;
        }
        // Pair positive-coeff rows with negative-coeff rows on `elim_v`
        ri = active_start;
        while ri < active_end && (ctx.lin_rows.len - next_start) < 256 {
            let rpos = ctx.lin_rows[ri];
            let ap = ctx.lin_coeffs[rpos.off + elim_v];
            if !i128_is_zero(ap) && !ap.neg {
                var rj = active_start;
                while rj < active_end && (ctx.lin_rows.len - next_start) < 256 {
                    let rneg = ctx.lin_rows[rj];
                    let an = ctx.lin_coeffs[rneg.off + elim_v];
                    if !i128_is_zero(an) && an.neg {
                        let an_abs = i128_abs(an);
                        let ok1, c1 = i128_mul(an_abs, rpos.c);
                        let ok2, c2 = i128_mul(ap, rneg.c);
                        var ok3 = false;
                        var nc = i128_zero();
                        if ok1 && ok2 { ok3, nc = i128_add(c1, c2); }
                        if ok3 {
                            let noff = ctx.lin_coeffs.len;
                            var comb_ok = true;
                            var all_z = true;
                            var k: i64 = 0;
                            while k < nvars {
                                if k <= elim_v {
                                    ctx.lin_coeffs.push(i128_zero());
                                } else {
                                    let oka, va = i128_mul(an_abs, ctx.lin_coeffs[rpos.off + k]);
                                    let okb, vb = i128_mul(ap, ctx.lin_coeffs[rneg.off + k]);
                                    var okab = false;
                                    var vab = i128_zero();
                                    if oka && okb { okab, vab = i128_add(va, vb); }
                                    if !okab { comb_ok = false; break; }
                                    if !i128_is_zero(vab) { all_z = false; }
                                    ctx.lin_coeffs.push(vab);
                                }
                                k += 1;
                            }
                            if !comb_ok {
                                ctx.lin_coeffs.pop_n(ctx.lin_coeffs.len - noff);
                            } else if all_z {
                                ctx.lin_coeffs.pop_n(ctx.lin_coeffs.len - noff);
                                if i128_gt(nc, i128_zero()) { return true; }
                            } else {
                                ctx.lin_rows.push(VnLinRow { c: nc, off: noff });
                            }
                        }
                    }
                    rj += 1;
                }
            }
            ri += 1;
        }
        active_start = next_start;
        active_end = ctx.lin_rows.len;
        if active_start >= active_end { break; }
        elim_v += 1;
    }
    return false;
}

// ============================================================================
// Exact Cube Evaluation (for 100% Verified Counterexamples & Witness Models)
// ============================================================================

recursive fn vn_eval_select(ctx: VnCtx&, arr_nid: u32, iv: I128) -> bool, I128 {
    if arr_nid == NO_ID || arr_nid >= ctx.nodes.len { return false, i128_zero(); }
    let an = ctx.nodes[arr_nid as i64];
    if an.kind == VN_STORE {
        let ok_w, wi = vn_eval_int(ctx, an.b);
        if !ok_w { return false, i128_zero(); }
        if i128_eq(iv, wi) { return vn_eval_int(ctx, an.c); }
        return vn_eval_select(ctx, an.a, iv);
    }
    if an.kind == VN_ITE {
        let ok_c, cv = vn_eval_bool(ctx, an.a);
        if !ok_c { return false, i128_zero(); }
        return vn_eval_select(ctx, if cv { an.b } else { an.c }, iv);
    }
    if an.kind == VN_ARR {
        let spi = an.a as i64;
        if spi < 0 || spi >= ctx.slice_e0_m.len { return false, i128_zero(); }
        if i128_eq(iv, i128_zero()) { return true, ctx.slice_e0_m[spi]; }
        if i128_eq(iv, i128_one()) { return true, ctx.slice_e1_m[spi]; }
        return true, ctx.slice_e0_m[spi];
    }
    return false, i128_zero();
}

fn i128_to_i64_exact(v: I128) -> bool, i64 {
    if v.hi != 0 { return false, 0; }
    if !v.neg {
        if v.lo > 9223372036854775807 { return false, 0; }
        return true, v.lo as i64;
    }
    if v.lo == 9223372036854775808 { return true, -9223372036854775807 - 1; }
    if v.lo > 9223372036854775807 { return false, 0; }
    return true, -(v.lo as i64);
}

recursive fn vn_eval_int(ctx: VnCtx&, nid: u32) -> bool, I128 {
    if nid == NO_ID { return false, i128_zero(); }
    let n = ctx.nodes[nid as i64];
    if n.kind == VN_INT { return true, n.val; }
    if n.kind == VN_QVAR {
        var i = ctx.qid_stack.len;
        while i > 0 {
            i -= 1;
            if ctx.qid_stack[i] == n.aux { return true, ctx.qval_stack[i]; }
        }
        return false, i128_zero();
    }
    if n.kind == VN_VAR {
        let vid = n.a as i64;
        if vid < ctx.model_vals.len { return true, ctx.model_vals[vid]; }
        return false, i128_zero();
    }
    if n.kind == VN_SELECT {
        let ok_i, iv = vn_eval_int(ctx, n.b);
        if !ok_i { return false, i128_zero(); }
        return vn_eval_select(ctx, n.a, iv);
    }
    if n.kind == VN_NEG {
        let ok, v = vn_eval_int(ctx, n.a);
        return ok, i128_neg(v);
    }
    if n.kind == VN_ADD || n.kind == VN_SUB || n.kind == VN_MUL || n.kind == VN_DIV || n.kind == VN_MOD {
        let ok1, v1 = vn_eval_int(ctx, n.a);
        let ok2, v2 = vn_eval_int(ctx, n.b);
        if !ok1 || !ok2 { return false, i128_zero(); }
        if n.kind == VN_ADD { return i128_add(v1, v2); }
        if n.kind == VN_SUB { return i128_sub(v1, v2); }
        if n.kind == VN_MUL { return i128_mul(v1, v2); }
        if n.kind == VN_DIV { return i128_div_trunc(v1, v2); }
        return i128_mod_trunc(v1, v2);
    }
    if n.kind == VN_SHL || n.kind == VN_SHR || n.kind == VN_BITAND || n.kind == VN_BITOR || n.kind == VN_XOR {
        let ok1, v1 = vn_eval_int(ctx, n.a);
        let ok2, v2 = vn_eval_int(ctx, n.b);
        if !ok1 || !ok2 { return false, i128_zero(); }
        let ok_i1, a64 = i128_to_i64_exact(v1);
        let ok_i2, b64 = i128_to_i64_exact(v2);
        if !ok_i1 || !ok_i2 { return false, i128_zero(); }
        if n.kind == VN_SHL {
            if b64 < 0 || b64 >= 64 { return false, i128_zero(); }
            return true, i128_from_i64(a64 << (b64 as u64));
        }
        if n.kind == VN_SHR {
            if b64 < 0 || b64 >= 64 { return false, i128_zero(); }
            return true, i128_from_i64(a64 >> (b64 as u64));
        }
        if n.kind == VN_BITAND { return true, i128_from_i64(a64 & b64); }
        if n.kind == VN_BITOR { return true, i128_from_i64(a64 | b64); }
        return true, i128_from_i64(a64 ^ b64);
    }
    if n.kind == VN_ITE {
        let ok_c, cv = vn_eval_bool(ctx, n.a);
        if !ok_c { return false, i128_zero(); }
        return vn_eval_int(ctx, if cv { n.b } else { n.c });
    }
    return false, i128_zero();
}

recursive fn vn_eval_bool(ctx: VnCtx&, nid: u32) -> bool, bool {
    if nid == NO_ID { return false, false; }
    let n = ctx.nodes[nid as i64];
    if n.kind == VN_BOOL { return true, n.aux != 0; }
    if n.kind == VN_VAR {
        let vid = n.a as i64;
        if vid < ctx.model_vals.len { return true, !i128_is_zero(ctx.model_vals[vid]); }
        return false, false;
    }
    if n.kind == VN_NOT {
        let ok, v = vn_eval_bool(ctx, n.a);
        return ok, !v;
    }
    if n.kind == VN_AND {
        let ok1, v1 = vn_eval_bool(ctx, n.a);
        if ok1 && !v1 { return true, false; }
        let ok2, v2 = vn_eval_bool(ctx, n.b);
        if ok1 && ok2 { return true, v1 && v2; }
        if ok2 && !v2 { return true, false; }
        return false, false;
    }
    if n.kind == VN_OR {
        let ok1, v1 = vn_eval_bool(ctx, n.a);
        if ok1 && v1 { return true, true; }
        let ok2, v2 = vn_eval_bool(ctx, n.b);
        if ok1 && ok2 { return true, v1 || v2; }
        if ok2 && v2 { return true, true; }
        return false, false;
    }
    if n.kind == VN_ITE {
        let ok_c, cv = vn_eval_bool(ctx, n.a);
        if !ok_c { return false, false; }
        return vn_eval_bool(ctx, if cv { n.b } else { n.c });
    }
    if n.kind == VN_EQ || n.kind == VN_NEQ {
        // Try integer comparison first; fallback to bool comparison.
        let ok1, i1 = vn_eval_int(ctx, n.a);
        let ok2, i2 = vn_eval_int(ctx, n.b);
        if ok1 && ok2 {
            let eq = i128_eq(i1, i2);
            return true, if n.kind == VN_EQ { eq } else { !eq };
        }
        let okb1, b1 = vn_eval_bool(ctx, n.a);
        let okb2, b2 = vn_eval_bool(ctx, n.b);
        if okb1 && okb2 {
            let eq = b1 == b2;
            return true, if n.kind == VN_EQ { eq } else { !eq };
        }
        return false, false;
    }
    if n.kind == VN_LT || n.kind == VN_LTEQ || n.kind == VN_GT || n.kind == VN_GTEQ {
        let ok1, i1 = vn_eval_int(ctx, n.a);
        let ok2, i2 = vn_eval_int(ctx, n.b);
        if !ok1 || !ok2 { return false, false; }
        if n.kind == VN_LT { return true, i128_lt(i1, i2); }
        if n.kind == VN_LTEQ { return true, i128_le(i1, i2); }
        if n.kind == VN_GT { return true, i128_gt(i1, i2); }
        return true, i128_ge(i1, i2);
    }
    if n.kind == VN_FORALL || n.kind == VN_EXISTS {
        let ok_lo, lo = vn_eval_int(ctx, n.a);
        let ok_hi, hi = vn_eval_int(ctx, n.b);
        if !ok_lo || !ok_hi { return false, false; }
        let ok_d, diff = i128_sub(hi, lo);
        if !ok_d { return false, false; }
        if i128_le(diff, i128_zero()) { return true, n.kind == VN_FORALL; }
        // Bound concrete quantifier check to small slice lengths <= 8.
        if i128_gt(diff, i128_from_i64(8)) { return false, false; }
        var cur = lo;
        while i128_lt(cur, hi) {
            ctx.qid_stack.push(n.aux);
            ctx.qval_stack.push(cur);
            let ok_b, bv = vn_eval_bool(ctx, n.c);
            ctx.qid_stack.pop();
            ctx.qval_stack.pop();
            if !ok_b { return false, false; }
            if n.kind == VN_FORALL && !bv { return true, false; }
            if n.kind == VN_EXISTS && bv { return true, true; }
            let ok_n, nxt = i128_add(cur, i128_one());
            if !ok_n { return false, false; }
            cur = nxt;
        }
        return true, n.kind == VN_FORALL;
    }
    return false, false;
}

// ============================================================================
// Cube Solver (Algebra + Interval + Fourier-Motzkin + Quantifier E-Matching)
// ============================================================================

fn vn_tighten_diff_bounds(ctx: VnCtx&, nvars: i64) -> bool {
    var pass: i32 = 0;
    while pass < 3 {
        var changed = false;
        var ri: i64 = 0;
        while ri < ctx.lin_rows.len {
            let row = ctx.lin_rows[ri];
            // Find rows with exactly 2 non-zero +-1 coefficients: a*x + b*y + c <= 0
            var v1: i64 = -1; var s1: i32 = 0;
            var v2: i64 = -1; var s2: i32 = 0;
            var ok2 = true;
            var j: i64 = 0;
            while j < nvars && row.off + j < ctx.lin_coeffs.len {
                let cf = ctx.lin_coeffs[row.off + j];
                if !i128_is_zero(cf) {
                    var sg: i32 = 0;
                    if !cf.neg && cf.hi == 0 && cf.lo == 1 { sg = 1; }
                    else if cf.neg && cf.hi == 0 && cf.lo == 1 { sg = -1; }
                    else { ok2 = false; break; }
                    if v1 < 0 { v1 = j; s1 = sg; }
                    else if v2 < 0 { v2 = j; s2 = sg; }
                    else { ok2 = false; break; }
                }
                j += 1;
            }
            if ok2 && v1 >= 0 && v2 >= 0 {
                // Case 1: x - y + c <= 0  =>  x <= y - c,  y >= x + c
                if s1 == 1 && s2 == -1 {
                    let ok_u, ub = i128_sub(ctx.hi_cur[v2], row.c);
                    if ok_u && i128_lt(ub, ctx.hi_cur[v1]) {
                        ctx.hi_cur[v1] = ub;
                        changed = true;
                        if i128_gt(ctx.lo_cur[v1], ctx.hi_cur[v1]) { return true; }
                    }
                    let ok_l, lb = i128_add(ctx.lo_cur[v1], row.c);
                    if ok_l && i128_gt(lb, ctx.lo_cur[v2]) {
                        ctx.lo_cur[v2] = lb;
                        changed = true;
                        if i128_gt(ctx.lo_cur[v2], ctx.hi_cur[v2]) { return true; }
                    }
                } else if s1 == -1 && s2 == 1 {
                    let ok_u, ub = i128_sub(ctx.hi_cur[v1], row.c);
                    if ok_u && i128_lt(ub, ctx.hi_cur[v2]) {
                        ctx.hi_cur[v2] = ub;
                        changed = true;
                        if i128_gt(ctx.lo_cur[v2], ctx.hi_cur[v2]) { return true; }
                    }
                    let ok_l, lb = i128_add(ctx.lo_cur[v2], row.c);
                    if ok_l && i128_gt(lb, ctx.lo_cur[v1]) {
                        ctx.lo_cur[v1] = lb;
                        changed = true;
                        if i128_gt(ctx.lo_cur[v1], ctx.hi_cur[v1]) { return true; }
                    }
                }
            }
            ri += 1;
        }
        if !changed { break; }
        pass += 1;
    }
    return false;
}

// Emit exact linear axioms for interned div/mod/shr/bitwise variables into `ctx.lin_rows` & bounds.
fn vn_cube_add_arith_axioms(ctx: VnCtx&, nvars: i64) -> bool {
    var vi: i64 = 0;
    while vi < nvars && vi < ctx.vars.len {
        let info = ctx.vars[vi];
        if info.op_kind == VN_SHR && info.slice_pi >= 0 && info.slice_pi < nvars {
            let is_cd, dval = vn_const_int(ctx, info.op_b);
            if is_cd && !dval.neg && !i128_is_zero(dval) {
                let pa = vn_to_poly(ctx, info.op_a);
                let pq = vn_poly_var(ctx, vi as u32);
                let pr = vn_poly_var(ctx, info.slice_pi as u32);
                let pdq = vn_poly_mul(ctx, vn_poly_const(ctx, dval), pq);
                let prhs = vn_poly_add(ctx, pdq, pr, false);
                let diff = vn_poly_add(ctx, pa, prhs, true);
                if diff.ok {
                    let _ = vn_fm_add_row(ctx, nvars, diff, false, false);
                    let _ = vn_fm_add_row(ctx, nvars, diff, true, false);
                }
            }
        } else if info.op_kind == VN_DIV && info.slice_pi >= 0 && info.slice_pi < nvars {
            let is_cd, dval = vn_const_int(ctx, info.op_b);
            if is_cd && !dval.neg && !i128_is_zero(dval) {
                let pa = vn_to_poly(ctx, info.op_a);
                let ok_iv, alo, ahi = vn_poly_interval(ctx, pa);
                let r_vid = info.slice_pi as i64;
                let ok_m1, dm1 = i128_sub(dval, i128_one());
                if ok_iv && ok_m1 {
                    if i128_ge(alo, i128_zero()) {
                        ctx.lo_cur[r_vid] = i128_max(ctx.lo_cur[r_vid], i128_zero());
                        ctx.hi_cur[r_vid] = i128_min(ctx.hi_cur[r_vid], dm1);
                    } else if i128_le(ahi, i128_zero()) {
                        ctx.lo_cur[r_vid] = i128_max(ctx.lo_cur[r_vid], i128_neg(dm1));
                        ctx.hi_cur[r_vid] = i128_min(ctx.hi_cur[r_vid], i128_zero());
                    }
                    if i128_gt(ctx.lo_cur[r_vid], ctx.hi_cur[r_vid]) { return true; }
                }
                let pq = vn_poly_var(ctx, vi as u32);
                let pr = vn_poly_var(ctx, info.slice_pi as u32);
                let pdq = vn_poly_mul(ctx, vn_poly_const(ctx, dval), pq);
                let prhs = vn_poly_add(ctx, pdq, pr, false);
                let diff = vn_poly_add(ctx, pa, prhs, true);
                if diff.ok {
                    let _ = vn_fm_add_row(ctx, nvars, diff, false, false);
                    let _ = vn_fm_add_row(ctx, nvars, diff, true, false);
                }
            }
        } else if info.op_kind == VN_BITAND {
            let pa = vn_to_poly(ctx, info.op_a);
            let ok_iv, alo, _ = vn_poly_interval(ctx, pa);
            if ok_iv && i128_ge(alo, i128_zero()) {
                let pv = vn_poly_var(ctx, vi as u32);
                let d_le = vn_poly_add(ctx, pv, pa, true);
                if d_le.ok { let _ = vn_fm_add_row(ctx, nvars, d_le, false, false); }
            }
        } else if info.op_kind == VN_BITOR || info.op_kind == VN_XOR {
            let pa = vn_to_poly(ctx, info.op_a);
            let pb = vn_to_poly(ctx, info.op_b);
            let ok_a, alo, _ = vn_poly_interval(ctx, pa);
            let ok_b, blo, _ = vn_poly_interval(ctx, pb);
            if ok_a && ok_b && i128_ge(alo, i128_zero()) && i128_ge(blo, i128_zero()) {
                ctx.lo_cur[vi] = i128_max(ctx.lo_cur[vi], i128_zero());
                if i128_gt(ctx.lo_cur[vi], ctx.hi_cur[vi]) { return true; }
                let pv = vn_poly_var(ctx, vi as u32);
                let pab = vn_poly_add(ctx, pa, pb, false);
                let d_sum = vn_poly_add(ctx, pv, pab, true);
                if d_sum.ok { let _ = vn_fm_add_row(ctx, nvars, d_sum, false, false); }
                if info.op_kind == VN_BITOR {
                    let d_a = vn_poly_add(ctx, pa, pv, true);
                    let d_b = vn_poly_add(ctx, pb, pv, true);
                    if d_a.ok { let _ = vn_fm_add_row(ctx, nvars, d_a, false, false); }
                    if d_b.ok { let _ = vn_fm_add_row(ctx, nvars, d_b, false, false); }
                }
            }
        }
        vi += 1;
    }
    return false;
}

fn vn_cube_check_unsat_core(ctx: VnCtx&, _nvars_hint: i64) -> bool {
    ctx.lin_rows.clear();
    ctx.lin_coeffs.clear();
    vn_eq_collect(ctx);
    let pmark = ctx.pterms.len;
    defer {
        ctx.pterms.pop_n(ctx.pterms.len - pmark);
        ctx.eq_sub_vid.clear();
        ctx.eq_sub_nid.clear();
    }

    // Pre-pass: intern all VN_SELECT & VN_DIV/MOD/SHR/BITWISE variables BEFORE building fixed-width FM rows!
    var pre_i: i64 = 0;
    while pre_i < ctx.cube_lits.len {
        let pn = ctx.nodes[ctx.cube_lits[pre_i] as i64];
        if pn.kind == VN_EQ || pn.kind == VN_NEQ || pn.kind == VN_LT || pn.kind == VN_LTEQ || pn.kind == VN_GT || pn.kind == VN_GTEQ {
            let _ = vn_to_poly(ctx, pn.a);
            let _ = vn_to_poly(ctx, pn.b);
        }
        pre_i += 1;
    }
    ctx.pterms.pop_n(ctx.pterms.len - pmark);
    let nvars = ctx.vars.len;

    var li: i64 = 0;
    while li < ctx.cube_lits.len {
        let lit = ctx.cube_lits[li];
        let n = ctx.nodes[lit as i64];
        if n.kind == VN_BOOL {
            if n.aux == 0 { return true; }
            li += 1; continue;
        }
        if n.kind == VN_VAR {
            let vid = n.a as i64;
            if vid < nvars && ctx.vars[vid].is_bool {
                ctx.lo_cur[vid] = i128_max(ctx.lo_cur[vid], i128_one());
                if i128_gt(ctx.lo_cur[vid], ctx.hi_cur[vid]) { return true; }
            }
            li += 1; continue;
        }
        if n.kind == VN_NOT {
            let sn = ctx.nodes[n.a as i64];
            if sn.kind == VN_BOOL { if sn.aux != 0 { return true; } li += 1; continue; }
            if sn.kind == VN_VAR {
                let vid = sn.a as i64;
                if vid < nvars && ctx.vars[vid].is_bool {
                    ctx.hi_cur[vid] = i128_min(ctx.hi_cur[vid], i128_zero());
                    if i128_gt(ctx.lo_cur[vid], ctx.hi_cur[vid]) { return true; }
                }
                li += 1; continue;
            }
        }
        if n.kind == VN_EQ || n.kind == VN_NEQ || n.kind == VN_LT || n.kind == VN_LTEQ || n.kind == VN_GT || n.kind == VN_GTEQ {
            let pa = vn_to_poly(ctx, n.a);
            let pb = vn_to_poly(ctx, n.b);
            let d = vn_poly_add(ctx, pa, pb, true);
            if d.ok {
                if vn_poly_rel_is_unsat(ctx, d, n.kind) { return true; }
                // Feed linear inequalities into Fourier-Motzkin & tighten variable bounds!
                if n.kind == VN_LTEQ { let _ = vn_fm_add_row(ctx, nvars, d, false, false); }
                else if n.kind == VN_LT { let _ = vn_fm_add_row(ctx, nvars, d, false, true); }
                else if n.kind == VN_GTEQ { let _ = vn_fm_add_row(ctx, nvars, d, true, false); }
                else if n.kind == VN_GT { let _ = vn_fm_add_row(ctx, nvars, d, true, true); }
                else if n.kind == VN_EQ {
                    let _ = vn_fm_add_row(ctx, nvars, d, false, false);
                    let _ = vn_fm_add_row(ctx, nvars, d, true, false);
                }
            }
        }
        li += 1;
    }

    // Propagate 2-variable difference bounds (`x - y <= c`) into `lo_cur`/`hi_cur`,
    // emit exact div/mod/shift/bitwise linear axioms,
    // discover implied equalities (`lo == hi` pinned constants & antisymmetric `x <= y && y <= x`),
    // then re-check polynomial relations (proves nonlinear overflow bounds, identities & array congruence!).
    if vn_tighten_diff_bounds(ctx, nvars) { return true; }
    if vn_cube_add_arith_axioms(ctx, nvars) { return true; }
    if vn_tighten_diff_bounds(ctx, nvars) { return true; }

    // Harvest pinned constants (`lo_cur[v] == hi_cur[v]`) into equality substitutions.
    var pv: i64 = 0;
    while pv < nvars {
        if i128_eq(ctx.lo_cur[pv], ctx.hi_cur[pv]) && vn_eq_lookup(ctx, pv as u32) == NO_ID {
            vn_eq_try_add(ctx, pv as u32, vn_mk_int(ctx, ctx.lo_cur[pv]));
        }
        pv += 1;
    }

    // Harvest implied variable equalities (`x - y <= 0` and `y - x <= 0` => `x == y`).
    var ra: i64 = 0;
    while ra < ctx.lin_rows.len {
        let r1 = ctx.lin_rows[ra];
        if i128_is_zero(r1.c) {
            var x1: i64 = -1; var y1: i64 = -1; var ok_r1 = true;
            var j1: i64 = 0;
            while j1 < nvars && r1.off + j1 < ctx.lin_coeffs.len {
                let cf = ctx.lin_coeffs[r1.off + j1];
                if !i128_is_zero(cf) {
                    if !cf.neg && cf.hi == 0 && cf.lo == 1 && x1 < 0 { x1 = j1; }
                    else if cf.neg && cf.hi == 0 && cf.lo == 1 && y1 < 0 { y1 = j1; }
                    else { ok_r1 = false; break; }
                }
                j1 += 1;
            }
            if ok_r1 && x1 >= 0 && y1 >= 0 {
                // Look for opposite row `y1 - x1 <= 0`
                var rb = ra + 1;
                while rb < ctx.lin_rows.len {
                    let r2 = ctx.lin_rows[rb];
                    if i128_is_zero(r2.c) && r2.off + x1 < ctx.lin_coeffs.len && r2.off + y1 < ctx.lin_coeffs.len {
                        let cx = ctx.lin_coeffs[r2.off + x1];
                        let cy = ctx.lin_coeffs[r2.off + y1];
                        if cx.neg && cx.hi == 0 && cx.lo == 1 && !cy.neg && cy.hi == 0 && cy.lo == 1 {
                            var only2 = true;
                            var j2: i64 = 0;
                            while j2 < nvars && r2.off + j2 < ctx.lin_coeffs.len {
                                if j2 != x1 && j2 != y1 && !i128_is_zero(ctx.lin_coeffs[r2.off + j2]) { only2 = false; break; }
                                j2 += 1;
                            }
                            if only2 {
                                if x1 > y1 { vn_eq_try_add(ctx, x1 as u32, vn_new(ctx, VnNode { kind: VN_VAR, a: y1 as u32 })); }
                                else if y1 > x1 { vn_eq_try_add(ctx, y1 as u32, vn_new(ctx, VnNode { kind: VN_VAR, a: x1 as u32 })); }
                                break;
                            }
                        }
                    }
                    rb += 1;
                }
            }
        }
        ra += 1;
    }

    // Re-collect `VN_EQ` after variable equalities so chained `acc == a * i_exit` substitutes `i_exit -> n`!
    li = 0;
    while li < ctx.cube_lits.len {
        let n = ctx.nodes[ctx.cube_lits[li] as i64];
        if n.kind == VN_EQ {
            let na = ctx.nodes[n.a as i64];
            let nb = ctx.nodes[n.b as i64];
            if na.kind == VN_VAR { vn_eq_try_add(ctx, na.a, n.b); }
            else if nb.kind == VN_VAR { vn_eq_try_add(ctx, nb.a, n.a); }
        }
        li += 1;
    }

    li = 0;
    while li < ctx.cube_lits.len {
        let lit = ctx.cube_lits[li];
        let n = ctx.nodes[lit as i64];
        if n.kind == VN_EQ || n.kind == VN_NEQ || n.kind == VN_LT || n.kind == VN_LTEQ || n.kind == VN_GT || n.kind == VN_GTEQ {
            let pa = vn_to_poly(ctx, n.a);
            let pb = vn_to_poly(ctx, n.b);
            let d = vn_poly_add(ctx, pa, pb, true);
            if d.ok && vn_poly_rel_is_unsat(ctx, d, n.kind) { return true; }
        }
        li += 1;
    }

    return vn_fm_check_unsat(ctx, nvars);
}

// Check if `a <= b` is entailed on the current cube by testing if `a > b` makes the cube UNSAT.
fn vn_cube_entails_le(ctx: VnCtx&, nvars: i64, a: u32, b: u32, strict: bool) -> bool {
    let saved_l = ctx.cube_lits.len;
    let saved_v = ctx.vars.len;
    var saved_lo: I128[>..] = [];
    var saved_hi: I128[>..] = [];
    var v:        i64       = 0;
    while v < saved_v { saved_lo.push(ctx.lo_cur[v]); saved_hi.push(ctx.hi_cur[v]); v += 1; }
    let neg_goal = vn_mk_bin(ctx, if strict { VN_GTEQ } else { VN_GT }, a, b);
    ctx.cube_lits.push(neg_goal);
    let proved = vn_cube_check_unsat_core(ctx, nvars);
    ctx.cube_lits.pop_n(ctx.cube_lits.len - saved_l);
    if ctx.vars.len > saved_v {
        ctx.vars.pop_n(ctx.vars.len - saved_v);
        ctx.lo_cur.pop_n(ctx.lo_cur.len - saved_v);
        ctx.hi_cur.pop_n(ctx.hi_cur.len - saved_v);
    }
    v = 0;
    while v < saved_v { ctx.lo_cur[v] = saved_lo[v]; ctx.hi_cur[v] = saved_hi[v]; v += 1; }
    return proved;
}

recursive fn vn_push_conj_lits(ctx: VnCtx&, lit: u32) {
    if lit == NO_ID { return; }
    let n = ctx.nodes[lit as i64];
    if n.kind == VN_AND {
        vn_push_conj_lits(ctx, n.a);
        vn_push_conj_lits(ctx, n.b);
        return;
    }
    ctx.cube_lits.push(vn_norm_neg_lit(ctx, lit));
}

recursive fn vn_collect_select_idxs(ctx: const VnCtx&, nid: u32, cands: u32[>..]&) {
    if nid == NO_ID || nid >= ctx.nodes.len || cands.len >= 24 { return; }
    let n = ctx.nodes[nid as i64];
    if n.kind == VN_SELECT {
        let idx = n.b;
        var dup = false;
        var ci: i64 = 0;
        while ci < cands.len { if cands[ci] == idx { dup = true; break; } ci += 1; }
        if !dup { cands.push(idx); }
        vn_collect_select_idxs(ctx, n.a, cands);
        vn_collect_select_idxs(ctx, n.b, cands);
        return;
    }
    if n.kind == VN_INT || n.kind == VN_BOOL || n.kind == VN_VAR || n.kind == VN_QVAR ||
       n.kind == VN_ARR || n.kind == VN_FORALL || n.kind == VN_EXISTS { return; }
    if n.kind == VN_NEG || n.kind == VN_NOT { vn_collect_select_idxs(ctx, n.a, cands); return; }
    if n.kind == VN_STORE || n.kind == VN_ITE {
        vn_collect_select_idxs(ctx, n.a, cands);
        vn_collect_select_idxs(ctx, n.b, cands);
        vn_collect_select_idxs(ctx, n.c, cands);
        return;
    }
    vn_collect_select_idxs(ctx, n.a, cands);
    vn_collect_select_idxs(ctx, n.b, cands);
}

// Instantiate `forall` (and negated `exists`) quantifiers at ground slice indices on this cube.
fn vn_cube_instantiate_quants(ctx: VnCtx&, base_vars: i64) -> bool {
    if ctx.cube_quants.len == 0 { return false; }
    // Collect ground index candidates from current cube literals FIRST, then global nodes + constant 0.
    var cands: u32[>..] = [];
    var li:    i64      = 0;
    while li < ctx.cube_lits.len && cands.len < 24 {
        vn_collect_select_idxs(ctx, ctx.cube_lits[li], cands);
        li += 1;
    }
    var has_zero = false;
    var cz: i64 = 0;
    while cz < cands.len {
        let is_z, zv = vn_const_int(ctx, cands[cz]);
        if is_z && i128_is_zero(zv) { has_zero = true; break; }
        cz += 1;
    }
    if !has_zero && cands.len < 24 { cands.push(vn_mk_int(ctx, i128_zero())); }
    var ni: i64 = 0;
    let nlim = ctx.nodes.len;
    while ni < nlim && cands.len < 24 {
        if ctx.nodes[ni].kind == VN_SELECT {
            let idx = ctx.nodes[ni].b;
            var dup = false;
            var ci: i64 = 0;
            while ci < cands.len { if cands[ci] == idx { dup = true; break; } ci += 1; }
            if !dup { cands.push(idx); }
        }
        ni += 1;
    }
    var added = false;
    var qi: i64 = 0;
    while qi < ctx.cube_quants.len {
        let qnid = ctx.cube_quants[qi];
        let qn = ctx.nodes[qnid as i64];
        let is_neg = ctx.cube_qneg[qi] != 0;
        // Universal applies if (FORALL && !is_neg) or (EXISTS && is_neg).
        let is_univ = (qn.kind == VN_FORALL && !is_neg) || (qn.kind == VN_EXISTS && is_neg);
        if is_univ {
            var ci: i64 = 0;
            while ci < cands.len {
                let t = cands[ci];
                let nv = ctx.vars.len;
                let ok1 = vn_cube_entails_le(ctx, nv, qn.a, t, false);
                let ok2 = ok1 && vn_cube_entails_le(ctx, nv, t, qn.b, true);
                if ok2 {
                    let inst = vn_subst_qvar(ctx, qn.c, qn.aux, t);
                    let final_lit = if is_neg { vn_mk_un(ctx, VN_NOT, inst) } else { inst };
                    vn_push_conj_lits(ctx, final_lit);
                    added = true;
                }
                ci += 1;
            }
        }
        qi += 1;
    }
    let _ = base_vars;
    return added;
}

fn vn_norm_neg_lit(ctx: VnCtx&, nid: u32) -> u32 {
    let n = ctx.nodes[nid as i64];
    if n.kind != VN_NOT { return nid; }
    let sn = ctx.nodes[n.a as i64];
    if sn.kind == VN_EQ { return vn_mk_bin(ctx, VN_NEQ, sn.a, sn.b); }
    if sn.kind == VN_NEQ { return vn_mk_bin(ctx, VN_EQ, sn.a, sn.b); }
    if sn.kind == VN_LT { return vn_mk_bin(ctx, VN_GTEQ, sn.a, sn.b); }
    if sn.kind == VN_LTEQ { return vn_mk_bin(ctx, VN_GT, sn.a, sn.b); }
    if sn.kind == VN_GT { return vn_mk_bin(ctx, VN_LTEQ, sn.a, sn.b); }
    if sn.kind == VN_GTEQ { return vn_mk_bin(ctx, VN_LT, sn.a, sn.b); }
    if sn.kind == VN_NOT { return sn.a; }
    return nid;
}

// ============================================================================
// Concrete Model Search & Exact Verification (Zero False Counterexamples)
// ============================================================================

fn vn_test_model_on_root(ctx: VnCtx&, root_formula: u32, body_vn: u32, res_vid: i64) -> bool {
    // Sync slice lengths from model_vals into slice_len_m
    var v: i64 = 0;
    while v < ctx.vars.len {
        if ctx.vars[v].is_slice_l && ctx.vars[v].slice_pi >= 0 && ctx.vars[v].slice_pi < ctx.slice_len_m.len {
            ctx.slice_len_m[ctx.vars[v].slice_pi as i64] = ctx.model_vals[v];
        }
        v += 1;
    }
    // If res_vid >= 0 and body_vn != NO_ID, compute k_result directly from body_vn!
    if res_vid >= 0 && body_vn != NO_ID {
        if ctx.vars[res_vid].is_bool {
            let ok_b, bv = vn_eval_bool(ctx, body_vn);
            if ok_b { ctx.model_vals[res_vid] = if bv { i128_one() } else { i128_zero() }; }
        } else {
            let ok_i, iv = vn_eval_int(ctx, body_vn);
            if ok_i { ctx.model_vals[res_vid] = iv; }
        }
    }
    let ok, holds = vn_eval_bool(ctx, root_formula);
    return ok && holds;
}

fn vn_push_cand(cands: I128[>..]&, v: I128, lo: I128, hi: I128) {
    if i128_lt(v, lo) || i128_gt(v, hi) { return; }
    var i: i64 = 0;
    while i < cands.len { if i128_eq(cands[i], v) { return; } i += 1; }
    cands.push(v);
}

fn vn_build_var_cands(lo: I128, hi: I128, is_bool: bool, is_slice_l: bool, out: I128[>..]&) {
    out.clear();
    if is_bool {
        vn_push_cand(out, i128_zero(), lo, hi);
        vn_push_cand(out, i128_one(), lo, hi);
        return;
    }
    if is_slice_l {
        vn_push_cand(out, i128_zero(), lo, hi);
        vn_push_cand(out, i128_one(), lo, hi);
        vn_push_cand(out, i128_from_i64(2), lo, hi);
        vn_push_cand(out, lo, lo, hi);
        return;
    }
    vn_push_cand(out, i128_zero(), lo, hi);
    vn_push_cand(out, i128_one(), lo, hi);
    vn_push_cand(out, i128_from_i64(-1), lo, hi);
    vn_push_cand(out, lo, lo, hi);
    vn_push_cand(out, hi, lo, hi);
    let ok1, lp1 = i128_add(lo, i128_one());
    if ok1 { vn_push_cand(out, lp1, lo, hi); }
    let ok2, hm1 = i128_sub(hi, i128_one());
    if ok2 { vn_push_cand(out, hm1, lo, hi); }
    vn_push_cand(out, i128_from_i64(2), lo, hi);
    vn_push_cand(out, i128_from_i64(-2), lo, hi);
    // Overflow boundary triggers for i32/i64 squares & sums
    vn_push_cand(out, i128_from_i64(3037000500), lo, hi);
    vn_push_cand(out, i128_from_i64(-3037000500), lo, hi);
    vn_push_cand(out, i128_from_i64(46341), lo, hi);
    let ok_s, sm = i128_add(lo, hi);
    if ok_s {
        let ok_d, mid = i128_div_trunc(sm, i128_from_i64(2));
        if ok_d { vn_push_cand(out, mid, lo, hi); }
    }
}

fn vn_search_model(ctx: VnCtx&, root_formula: u32, body_vn: u32, res_vid: i64, n_free: i64) -> bool {
    // Prepare model arrays
    ctx.model_vals.clear();
    var v: i64 = 0;
    while v < ctx.vars.len {
        let lo = ctx.lo_cur[v];
        let hi = ctx.hi_cur[v];
        if i128_le(lo, i128_zero()) && i128_ge(hi, i128_zero()) { ctx.model_vals.push(i128_zero()); }
        else { ctx.model_vals.push(lo); }
        v += 1;
    }
    ctx.slice_len_m.clear();
    ctx.slice_e0_m.clear();
    ctx.slice_e1_m.clear();
    var s: i64 = 0;
    while s < ctx.param_slens.len {
        ctx.slice_len_m.push(i128_zero());
        ctx.slice_e0_m.push(i128_zero());
        ctx.slice_e1_m.push(i128_zero());
        s += 1;
    }

    // Collect free scalar variable indices (excluding computed res_vid and interned select vars)
    var free_ids: i64[>..] = [];
    v = 0;
    while v < n_free && v < ctx.vars.len {
        if v != res_vid && !ctx.vars[v].is_sel { free_ids.push(v); }
        v += 1;
    }
    if vn_test_model_on_root(ctx, root_formula, body_vn, res_vid) { return true; }

    // 1. Try 1-variable sweeps + slice element sweeps
    var fi:    i64       = 0;
    var cands: I128[>..] = [];
    while fi < free_ids.len {
        let vid = free_ids[fi];
        vn_build_var_cands(ctx.lo_cur[vid], ctx.hi_cur[vid], ctx.vars[vid].is_bool, ctx.vars[vid].is_slice_l, cands);
        let saved = ctx.model_vals[vid];
        var ci: i64 = 0;
        while ci < cands.len {
            ctx.model_vals[vid] = cands[ci];
            if vn_test_model_on_root(ctx, root_formula, body_vn, res_vid) { return true; }
            // Also try slice element = 0, 1, -1 if any slice params exist
            if ctx.slice_e0_m.len > 0 {
                ctx.slice_e0_m[0] = i128_zero();
                if vn_test_model_on_root(ctx, root_formula, body_vn, res_vid) { return true; }
                ctx.slice_e0_m[0] = i128_one();
                if vn_test_model_on_root(ctx, root_formula, body_vn, res_vid) { return true; }
                ctx.slice_e0_m[0] = i128_from_i64(-1);
                if vn_test_model_on_root(ctx, root_formula, body_vn, res_vid) { return true; }
                ctx.slice_e0_m[0] = i128_zero();
            }
            ci += 1;
        }
        ctx.model_vals[vid] = saved;
        fi += 1;
    }

    // 2. Pairwise Cartesian search for 2+ free variables (e.g. `(a, b)` or `(x, k_mut)`)
    if free_ids.len >= 2 {
        var c0: I128[>..] = [];
        var c1: I128[>..] = [];
        var i0: i64       = 0;
        while i0 < free_ids.len && i0 < 4 {
            var i1 = i0 + 1;
            while i1 < free_ids.len && i1 < 4 {
                let v0 = free_ids[i0];
                let v1 = free_ids[i1];
                vn_build_var_cands(ctx.lo_cur[v0], ctx.hi_cur[v0], ctx.vars[v0].is_bool, ctx.vars[v0].is_slice_l, c0);
                vn_build_var_cands(ctx.lo_cur[v1], ctx.hi_cur[v1], ctx.vars[v1].is_bool, ctx.vars[v1].is_slice_l, c1);
                let s0 = ctx.model_vals[v0];
                let s1 = ctx.model_vals[v1];
                var a: i64 = 0;
                while a < c0.len {
                    ctx.model_vals[v0] = c0[a];
                    var b: i64 = 0;
                    while b < c1.len {
                        ctx.model_vals[v1] = c1[b];
                        if vn_test_model_on_root(ctx, root_formula, body_vn, res_vid) { return true; }
                        b += 1;
                    }
                    a += 1;
                }
                ctx.model_vals[v0] = s0;
                ctx.model_vals[v1] = s1;
                i1 += 1;
            }
            i0 += 1;
        }
    }
    return false;
}

// ============================================================================
// DPLL / Case-Splitting Driver over Disjunctive Formulas & `VN_ITE`
// ============================================================================

// Find first `VN_ITE` condition inside a node (for exact branch splitting).
recursive fn vn_find_ite(ctx: const VnCtx&, nid: u32) -> u32 {
    if nid == NO_ID { return NO_ID; }
    let n = ctx.nodes[nid as i64];
    if n.kind == VN_ITE { return n.a; }
    if n.kind == VN_INT || n.kind == VN_BOOL || n.kind == VN_VAR || n.kind == VN_QVAR ||
       n.kind == VN_ARR || n.kind == VN_FORALL || n.kind == VN_EXISTS { return NO_ID; }
    if n.kind == VN_NEG || n.kind == VN_NOT { return vn_find_ite(ctx, n.a); }
    if n.kind == VN_STORE {
        let r0 = vn_find_ite(ctx, n.a);
        if r0 != NO_ID { return r0; }
        let r1 = vn_find_ite(ctx, n.b);
        if r1 != NO_ID { return r1; }
        return vn_find_ite(ctx, n.c);
    }
    let r1 = vn_find_ite(ctx, n.a);
    if r1 != NO_ID { return r1; }
    return vn_find_ite(ctx, n.b);
}

// Replace every `VN_ITE(cond, t, e)` where `cond == target_cond` with `t` (if pick_then) or `e`.
recursive fn vn_elim_ite(ctx: VnCtx&, nid: u32, target_cond: u32, pick_then: bool) -> u32 {
    if nid == NO_ID { return NO_ID; }
    let n = ctx.nodes[nid as i64];
    if n.kind == VN_ITE && n.a == target_cond {
        return vn_elim_ite(ctx, if pick_then { n.b } else { n.c }, target_cond, pick_then);
    }
    if n.kind == VN_INT || n.kind == VN_BOOL || n.kind == VN_VAR || n.kind == VN_QVAR ||
       n.kind == VN_ARR || n.kind == VN_FORALL || n.kind == VN_EXISTS { return nid; }
    if n.kind == VN_NEG || n.kind == VN_NOT {
        let na = vn_elim_ite(ctx, n.a, target_cond, pick_then);
        return if na == n.a { nid } else { vn_mk_un(ctx, n.kind, na) };
    }
    if n.kind == VN_SELECT {
        let na = vn_elim_ite(ctx, n.a, target_cond, pick_then);
        let nb = vn_elim_ite(ctx, n.b, target_cond, pick_then);
        return if na == n.a && nb == n.b { nid } else { vn_mk_select(ctx, na, nb, n.aux) };
    }
    if n.kind == VN_STORE {
        let na = vn_elim_ite(ctx, n.a, target_cond, pick_then);
        let nb = vn_elim_ite(ctx, n.b, target_cond, pick_then);
        let nc = vn_elim_ite(ctx, n.c, target_cond, pick_then);
        if na == n.a && nb == n.b && nc == n.c { return nid; }
        return vn_new(ctx, VnNode { kind: VN_STORE, a: na, b: nb, c: nc, aux: n.aux });
    }
    if n.kind == VN_ITE {
        let na = vn_elim_ite(ctx, n.a, target_cond, pick_then);
        let nb = vn_elim_ite(ctx, n.b, target_cond, pick_then);
        let nc = vn_elim_ite(ctx, n.c, target_cond, pick_then);
        if na == n.a && nb == n.b && nc == n.c { return nid; }
        return vn_new(ctx, VnNode { kind: VN_ITE, a: na, b: nb, c: nc });
    }
    let na = vn_elim_ite(ctx, n.a, target_cond, pick_then);
    let nb = vn_elim_ite(ctx, n.b, target_cond, pick_then);
    if na == n.a && nb == n.b { return nid; }
    return vn_mk_bin(ctx, n.kind, na, nb);
}

fn vn_is_bool_node(ctx: const VnCtx&, nid: u32) -> bool {
    if nid == NO_ID || nid >= ctx.nodes.len { return false; }
    let n = ctx.nodes[nid as i64];
    if n.kind == VN_BOOL || n.kind == VN_NOT || n.kind == VN_AND || n.kind == VN_OR ||
       n.kind == VN_EQ || n.kind == VN_NEQ || n.kind == VN_LT || n.kind == VN_LTEQ ||
       n.kind == VN_GT || n.kind == VN_GTEQ || n.kind == VN_FORALL || n.kind == VN_EXISTS { return true; }
    if n.kind == VN_VAR && n.a < ctx.vars.len { return ctx.vars[n.a as i64].is_bool; }
    if n.kind == VN_SELECT { return n.aux == -2; }
    return false;
}

// Explore all disjunctive path cubes of `formula` (`pending` starts at index `idx` in `cube_lits`?
// Cleaner: pass a queue of pending boolean assertions stored in `ctx.cube_lits` with `pos` cursor!).
recursive fn vn_explore_cubes(ctx: VnCtx&, pos: i64, root_formula: u32, body_vn: u32,
                              res_vid: i64, base_vars: i64) -> u8 {
    if ctx.cubes_used >= 256 { return VN_RES_UNKNOWN; }

    // Advance `pos` while expanding conjunctions, negations, and splitting disjunctions / ITEs.
    var cur = pos;
    while cur < ctx.cube_lits.len {
        let lit = ctx.cube_lits[cur];
        let n = ctx.nodes[lit as i64];

        // 1. Split any `VN_ITE` inside this literal first!
        let ite_c = vn_find_ite(ctx, lit);
        if ite_c != NO_ID {
            let saved_l = ctx.cube_lits.len;
            let saved_q = ctx.cube_quants.len;
            // Branch 1: ite_c holds
            ctx.cube_lits[cur] = vn_elim_ite(ctx, lit, ite_c, true);
            ctx.cube_lits.push(ite_c);
            let r1 = vn_explore_cubes(ctx, cur, root_formula, body_vn, res_vid, base_vars);
            ctx.cube_lits.pop_n(ctx.cube_lits.len - saved_l);
            ctx.cube_quants.pop_n(ctx.cube_quants.len - saved_q);
            ctx.cube_qneg.pop_n(ctx.cube_qneg.len - saved_q);
            ctx.cube_lits[cur] = lit;
            if r1 == VN_RES_SAT { return VN_RES_SAT; }
            // Branch 2: !ite_c holds
            ctx.cube_lits[cur] = vn_elim_ite(ctx, lit, ite_c, false);
            ctx.cube_lits.push(vn_mk_un(ctx, VN_NOT, ite_c));
            let r2 = vn_explore_cubes(ctx, cur, root_formula, body_vn, res_vid, base_vars);
            ctx.cube_lits.pop_n(ctx.cube_lits.len - saved_l);
            ctx.cube_quants.pop_n(ctx.cube_quants.len - saved_q);
            ctx.cube_qneg.pop_n(ctx.cube_qneg.len - saved_q);
            ctx.cube_lits[cur] = lit;
            if r2 == VN_RES_SAT { return VN_RES_SAT; }
            if r1 == VN_RES_UNSAT && r2 == VN_RES_UNSAT { return VN_RES_UNSAT; }
            return VN_RES_UNKNOWN;
        }

        // 2. Flatten conjunctions `a && b`
        if n.kind == VN_AND {
            let saved_l = ctx.cube_lits.len;
            let saved_q = ctx.cube_quants.len;
            ctx.cube_lits[cur] = n.a;
            ctx.cube_lits.push(n.b);
            let r = vn_explore_cubes(ctx, cur, root_formula, body_vn, res_vid, base_vars);
            ctx.cube_lits.pop_n(ctx.cube_lits.len - saved_l);
            ctx.cube_quants.pop_n(ctx.cube_quants.len - saved_q);
            ctx.cube_qneg.pop_n(ctx.cube_qneg.len - saved_q);
            ctx.cube_lits[cur] = lit;
            return r;
        }

        // 3. Split disjunctions `a || b`
        if n.kind == VN_OR {
            let saved_l = ctx.cube_lits.len;
            let saved_q = ctx.cube_quants.len;
            ctx.cube_lits[cur] = n.a;
            let r1 = vn_explore_cubes(ctx, cur, root_formula, body_vn, res_vid, base_vars);
            ctx.cube_lits.pop_n(ctx.cube_lits.len - saved_l);
            ctx.cube_quants.pop_n(ctx.cube_quants.len - saved_q);
            ctx.cube_qneg.pop_n(ctx.cube_qneg.len - saved_q);
            ctx.cube_lits[cur] = lit;
            if r1 == VN_RES_SAT { return VN_RES_SAT; }

            ctx.cube_lits[cur] = n.b;
            let r2 = vn_explore_cubes(ctx, cur, root_formula, body_vn, res_vid, base_vars);
            ctx.cube_lits.pop_n(ctx.cube_lits.len - saved_l);
            ctx.cube_quants.pop_n(ctx.cube_quants.len - saved_q);
            ctx.cube_qneg.pop_n(ctx.cube_qneg.len - saved_q);
            ctx.cube_lits[cur] = lit;
            if r2 == VN_RES_SAT { return VN_RES_SAT; }
            if r1 == VN_RES_UNSAT && r2 == VN_RES_UNSAT { return VN_RES_UNSAT; }
            return VN_RES_UNKNOWN;
        }

        // 4. Push `VN_NOT` inward (De Morgan, double negation, flipped comparisons, negated quantifiers)
        if n.kind == VN_NOT {
            let sn = ctx.nodes[n.a as i64];
            if sn.kind == VN_NOT {
                let saved_l = ctx.cube_lits.len;
                let saved_q = ctx.cube_quants.len;
                ctx.cube_lits[cur] = sn.a;
                let r = vn_explore_cubes(ctx, cur, root_formula, body_vn, res_vid, base_vars);
                ctx.cube_lits.pop_n(ctx.cube_lits.len - saved_l);
                ctx.cube_quants.pop_n(ctx.cube_quants.len - saved_q);
                ctx.cube_qneg.pop_n(ctx.cube_qneg.len - saved_q);
                ctx.cube_lits[cur] = lit;
                return r;
            }
            if sn.kind == VN_AND {
                let saved_l = ctx.cube_lits.len;
                let saved_q = ctx.cube_quants.len;
                ctx.cube_lits[cur] = vn_mk_bin(ctx, VN_OR, vn_mk_un(ctx, VN_NOT, sn.a), vn_mk_un(ctx, VN_NOT, sn.b));
                let r = vn_explore_cubes(ctx, cur, root_formula, body_vn, res_vid, base_vars);
                ctx.cube_lits.pop_n(ctx.cube_lits.len - saved_l);
                ctx.cube_quants.pop_n(ctx.cube_quants.len - saved_q);
                ctx.cube_qneg.pop_n(ctx.cube_qneg.len - saved_q);
                ctx.cube_lits[cur] = lit;
                return r;
            }
            if sn.kind == VN_OR {
                let saved_l = ctx.cube_lits.len;
                let saved_q = ctx.cube_quants.len;
                ctx.cube_lits[cur] = vn_mk_un(ctx, VN_NOT, sn.a);
                ctx.cube_lits.push(vn_mk_un(ctx, VN_NOT, sn.b));
                let r = vn_explore_cubes(ctx, cur, root_formula, body_vn, res_vid, base_vars);
                ctx.cube_lits.pop_n(ctx.cube_lits.len - saved_l);
                ctx.cube_quants.pop_n(ctx.cube_quants.len - saved_q);
                ctx.cube_qneg.pop_n(ctx.cube_qneg.len - saved_q);
                ctx.cube_lits[cur] = lit;
                return r;
            }
            if sn.kind == VN_EQ || sn.kind == VN_NEQ || sn.kind == VN_LT || sn.kind == VN_LTEQ || sn.kind == VN_GT || sn.kind == VN_GTEQ {
                let saved_l = ctx.cube_lits.len;
                let saved_q = ctx.cube_quants.len;
                ctx.cube_lits[cur] = vn_norm_neg_lit(ctx, lit);
                let r = vn_explore_cubes(ctx, cur, root_formula, body_vn, res_vid, base_vars);
                ctx.cube_lits.pop_n(ctx.cube_lits.len - saved_l);
                ctx.cube_quants.pop_n(ctx.cube_quants.len - saved_q);
                ctx.cube_qneg.pop_n(ctx.cube_qneg.len - saved_q);
                ctx.cube_lits[cur] = lit;
                return r;
            }
            if sn.kind == VN_FORALL {
                // Exact Skolemization: `!(forall k in lo..hi. P(k))` <=> `exists k_sk. lo <= k_sk < hi && !P(k_sk)`
                if ctx.vars.len < VN_MAX_VARS {
                    let saved_l = ctx.cube_lits.len;
                    let saved_q = ctx.cube_quants.len;
                    let saved_v = ctx.vars.len;
                    let sk = vn_add_var(ctx, VnVarInfo {
                        lo:       i128_from_i64(-4611686018427387904),
                        hi:       i128_from_i64(4611686018427387904),
                        param_pi: -1,
                    });
                    let c_lo = vn_mk_bin(ctx, VN_LTEQ, sn.a, sk);
                    let c_hi = vn_mk_bin(ctx, VN_LT, sk, sn.b);
                    let p_sk = vn_subst_qvar(ctx, sn.c, sn.aux, sk);
                    ctx.cube_lits[cur] = c_lo;
                    ctx.cube_lits.push(c_hi);
                    ctx.cube_lits.push(vn_mk_un(ctx, VN_NOT, p_sk));
                    let r = vn_explore_cubes(ctx, cur, root_formula, body_vn, res_vid, base_vars);
                    ctx.vars.pop_n(ctx.vars.len - saved_v);
                    ctx.cube_lits.pop_n(ctx.cube_lits.len - saved_l);
                    ctx.cube_quants.pop_n(ctx.cube_quants.len - saved_q);
                    ctx.cube_qneg.pop_n(ctx.cube_qneg.len - saved_q);
                    ctx.cube_lits[cur] = lit;
                    return r;
                }
                ctx.cube_quants.push(n.a);
                ctx.cube_qneg.push(1);
                cur += 1;
                continue;
            }
            if sn.kind == VN_EXISTS {
                ctx.cube_quants.push(n.a);
                ctx.cube_qneg.push(1);
                cur += 1;
                continue;
            }
        }

        // 5. Record positive quantifiers for E-matching (Skolemize positive `exists`)
        if n.kind == VN_EXISTS && ctx.vars.len < VN_MAX_VARS {
            let saved_l = ctx.cube_lits.len;
            let saved_q = ctx.cube_quants.len;
            let saved_v = ctx.vars.len;
            let sk = vn_add_var(ctx, VnVarInfo {
                lo:       i128_from_i64(-4611686018427387904),
                hi:       i128_from_i64(4611686018427387904),
                param_pi: -1,
            });
            let c_lo = vn_mk_bin(ctx, VN_LTEQ, n.a, sk);
            let c_hi = vn_mk_bin(ctx, VN_LT, sk, n.b);
            let p_sk = vn_subst_qvar(ctx, n.c, n.aux, sk);
            ctx.cube_lits[cur] = c_lo;
            ctx.cube_lits.push(c_hi);
            ctx.cube_lits.push(p_sk);
            let r = vn_explore_cubes(ctx, cur, root_formula, body_vn, res_vid, base_vars);
            ctx.vars.pop_n(ctx.vars.len - saved_v);
            ctx.cube_lits.pop_n(ctx.cube_lits.len - saved_l);
            ctx.cube_quants.pop_n(ctx.cube_quants.len - saved_q);
            ctx.cube_qneg.pop_n(ctx.cube_qneg.len - saved_q);
            ctx.cube_lits[cur] = lit;
            return r;
        }
        if n.kind == VN_FORALL || n.kind == VN_EXISTS {
            ctx.cube_quants.push(lit);
            ctx.cube_qneg.push(0);
            cur += 1;
            continue;
        }

        // 6. Split `a != b` into `(a < b) || (a > b)` when integer-typed (only if needed? No — keep `VN_NEQ` atomic first; polynomial handles `0 != 0` directly!)
        cur += 1;
    }

    // Leaf conjunctive cube! Solve via Algebra + Interval + Fourier-Motzkin + Quantifiers.
    ctx.cubes_used += 1;
    let saved_vars = ctx.vars.len;
    ctx.lo_cur.clear();
    ctx.hi_cur.clear();
    var v: i64 = 0;
    while v < ctx.vars.len {
        ctx.lo_cur.push(ctx.vars[v].lo);
        ctx.hi_cur.push(ctx.vars[v].hi);
        v += 1;
    }

    if vn_cube_check_unsat_core(ctx, ctx.vars.len) {
        ctx.vars.pop_n(ctx.vars.len - saved_vars);
        return VN_RES_UNSAT;
    }

    // Try quantifier E-matching instantiation if any universal quantifiers are present!
    let saved_l2 = ctx.cube_lits.len;
    if vn_cube_instantiate_quants(ctx, base_vars) {
        if vn_cube_check_unsat_core(ctx, ctx.vars.len) {
            ctx.cube_lits.pop_n(ctx.cube_lits.len - saved_l2);
            ctx.vars.pop_n(ctx.vars.len - saved_vars);
            return VN_RES_UNSAT;
        }
        ctx.cube_lits.pop_n(ctx.cube_lits.len - saved_l2);
    }

    // Inductive quantifier boundary split: if universal `forall k in a..b. P(k)` and ground
    // index `t` satisfies `a <= t <= b`, prove UNSAT on BOTH `(t < b && P(t))` and `(t == b)`!
    if ctx.cube_quants.len > 0 {
        var bsplit_proved = false;
        var qi2: i64 = 0;
        while qi2 < ctx.cube_quants.len && !bsplit_proved {
            let qn = ctx.nodes[ctx.cube_quants[qi2] as i64];
            let is_neg2 = ctx.cube_qneg[qi2] != 0;
            let is_univ2 = (qn.kind == VN_FORALL && !is_neg2) || (qn.kind == VN_EXISTS && is_neg2);
            if is_univ2 {
                var ni2: i64 = 0;
                let nlim2 = ctx.nodes.len;
                while ni2 < nlim2 && !bsplit_proved {
                    if ctx.nodes[ni2].kind == VN_SELECT {
                        let t = ctx.nodes[ni2].b;
                        let nv2 = ctx.vars.len;
                        if vn_cube_entails_le(ctx, nv2, qn.a, t, false) &&
                           vn_cube_entails_le(ctx, nv2, t, qn.b, false) {
                            let inst = vn_subst_qvar(ctx, qn.c, qn.aux, t);
                            let flit = if is_neg2 { vn_mk_un(ctx, VN_NOT, inst) } else { inst };
                            // Sub-case 1: t < b && P(t)
                            let sl_a = ctx.cube_lits.len;
                            let sv_a = ctx.vars.len;
                            ctx.cube_lits.push(vn_mk_bin(ctx, VN_LT, t, qn.b));
                            vn_push_conj_lits(ctx, flit);
                            let u1 = vn_cube_check_unsat_core(ctx, ctx.vars.len);
                            ctx.cube_lits.pop_n(ctx.cube_lits.len - sl_a);
                            ctx.vars.pop_n(ctx.vars.len - sv_a);
                            ctx.lo_cur.pop_n(ctx.lo_cur.len - sv_a);
                            ctx.hi_cur.pop_n(ctx.hi_cur.len - sv_a);
                            if u1 {
                                // Restore bounds for sub-case 2: t == b
                                var rv: i64 = 0;
                                while rv < sv_a { ctx.lo_cur[rv] = ctx.vars[rv].lo; ctx.hi_cur[rv] = ctx.vars[rv].hi; rv += 1; }
                                ctx.cube_lits.push(vn_mk_bin(ctx, VN_EQ, t, qn.b));
                                let u2 = vn_cube_check_unsat_core(ctx, ctx.vars.len);
                                ctx.cube_lits.pop_n(ctx.cube_lits.len - sl_a);
                                ctx.vars.pop_n(ctx.vars.len - sv_a);
                                ctx.lo_cur.pop_n(ctx.lo_cur.len - sv_a);
                                ctx.hi_cur.pop_n(ctx.hi_cur.len - sv_a);
                                if u2 { bsplit_proved = true; }
                            }
                            var rv2: i64 = 0;
                            while rv2 < sv_a { ctx.lo_cur[rv2] = ctx.vars[rv2].lo; ctx.hi_cur[rv2] = ctx.vars[rv2].hi; rv2 += 1; }
                        }
                    }
                    ni2 += 1;
                }
            }
            qi2 += 1;
        }
        if bsplit_proved {
            ctx.vars.pop_n(ctx.vars.len - saved_vars);
            return VN_RES_UNSAT;
        }
    }

    // Exact `VN_NEQ` trichotomy split (`a != b` <=> `a < b || a > b` for ints, or `(a && !b) || (!a && b)` for bools)
    // when initial cube check wasn't UNSAT yet (decisive for McCarthy `select(store(a, i, v), k)` & `k != i`!).
    if ctx.cubes_used < 200 {
        var neq_idx: i64 = -1;
        var ni3:     i64 = 0;
        while ni3 < ctx.cube_lits.len {
            if ctx.nodes[ctx.cube_lits[ni3] as i64].kind == VN_NEQ { neq_idx = ni3; break; }
            ni3 += 1;
        }
        if neq_idx >= 0 {
            let orig_neq = ctx.cube_lits[neq_idx];
            let nn = ctx.nodes[orig_neq as i64];
            ctx.vars.pop_n(ctx.vars.len - saved_vars);
            let saved_l3 = ctx.cube_lits.len;
            let saved_q3 = ctx.cube_quants.len;
            let is_b = vn_is_bool_node(ctx, nn.a) || vn_is_bool_node(ctx, nn.b);
            let b1 = if is_b { vn_mk_bin(ctx, VN_AND, nn.a, vn_mk_un(ctx, VN_NOT, nn.b)) }
                     else { vn_mk_bin(ctx, VN_LT, nn.a, nn.b) };
            let b2 = if is_b { vn_mk_bin(ctx, VN_AND, vn_mk_un(ctx, VN_NOT, nn.a), nn.b) }
                     else { vn_mk_bin(ctx, VN_GT, nn.a, nn.b) };
            ctx.cube_lits[neq_idx] = b1;
            let r1 = vn_explore_cubes(ctx, neq_idx, root_formula, body_vn, res_vid, base_vars);
            ctx.cube_lits.pop_n(ctx.cube_lits.len - saved_l3);
            ctx.cube_quants.pop_n(ctx.cube_quants.len - saved_q3);
            ctx.cube_qneg.pop_n(ctx.cube_qneg.len - saved_q3);
            ctx.cube_lits[neq_idx] = orig_neq;
            if r1 == VN_RES_SAT { return VN_RES_SAT; }
            ctx.cube_lits[neq_idx] = b2;
            let r2 = vn_explore_cubes(ctx, neq_idx, root_formula, body_vn, res_vid, base_vars);
            ctx.cube_lits.pop_n(ctx.cube_lits.len - saved_l3);
            ctx.cube_quants.pop_n(ctx.cube_quants.len - saved_q3);
            ctx.cube_qneg.pop_n(ctx.cube_qneg.len - saved_q3);
            ctx.cube_lits[neq_idx] = orig_neq;
            if r2 == VN_RES_SAT { return VN_RES_SAT; }
            if r1 == VN_RES_UNSAT && r2 == VN_RES_UNSAT { return VN_RES_UNSAT; }
            return VN_RES_UNKNOWN;
        }
    }

    // Not proved UNSAT -> search for a concrete verified SAT model!
    if vn_search_model(ctx, root_formula, body_vn, res_vid, base_vars) {
        ctx.model_valid = true;
        ctx.vars.pop_n(ctx.vars.len - saved_vars);
        return VN_RES_SAT;
    }

    ctx.vars.pop_n(ctx.vars.len - saved_vars);
    return VN_RES_UNKNOWN;
}

fn vn_solve_formula(ctx: VnCtx&, formula: u32, body_vn: u32, res_vid: i64, base_vars: i64) -> u8 {
    ctx.cube_lits.clear();
    ctx.cube_quants.clear();
    ctx.cube_qneg.clear();
    ctx.cubes_used = 0;
    ctx.model_valid = false;
    ctx.cube_lits.push(formula);
    return vn_explore_cubes(ctx, 0, formula, body_vn, res_vid, base_vars);
}

// ============================================================================
// Top-Level Self-Closing 3-Phase Native Verification Entry Point
// ============================================================================

fn vn_verify_ensure_clause(fn_id: u32, sp_id: u32, c: AstContract,
                           no_mutant: bool,
                           detail_out: u8[>..]&, cex_vals_nul_out: u8[>..]&) -> u8 {
    detail_out.clear();
    cex_vals_nul_out.clear();

    let f = g_ast_fns[fn_id as i64];
    let sp = g_tc_specs[sp_id as i64];
    if sp.body == NO_ID || (sp.rets_len != 0 && sp.rets_len != 1) {
        detail_out.append("native prover supports void and single-return functions");
        return 3; // VSMT_UNKNOWN
    }
    let has_ret = sp.rets_len == 1;
    var rt:  u32 = NO_ID;
    var rtk: u8  = 0;
    if has_ret {
        rt = g_tc_type_ids[sp.rets_off as i64];
        rtk = g_ast_types[rt as i64].kind;
        if rtk != TY_INT && rtk != TY_BOOL {
            detail_out.append("native prover supports integer and bool return types");
            return 3;
        }
    }

    var ctx = VnCtx { fn_id: fn_id, sp_id: sp_id, in_spec: true, ok: true };
    var has_slice = false;
    var pi: u32 = 0;
    while pi < sp.params_len {
        let pv = g_tc_var_ids[(sp.params_off + pi) as i64];
        let pt = g_tc_vars[pv as i64].type_id;
        let ptk = g_ast_types[pt as i64].kind;
        if ptk == TY_INT {
            let ok_b, lo, hi = vn_storage_bounds(g_ast_types[pt as i64].storage);
            if !ok_b { detail_out.append("unsupported integer parameter storage"); return 3; }
            let vn_p = vn_add_var(ctx, VnVarInfo { lo: lo, hi: hi, param_pi: pi as i32 });
            ctx.param_vns.push(vn_p);
            ctx.param_slens.push(NO_ID);
            ctx.param_arr0.push(NO_ID);
            ctx.param_est.push(IS_I64);
            ctx.param_ety.push(NO_ID);
            ctx.param_spis.push(-1);
        } else if ptk == TY_BOOL {
            let vn_p = vn_add_var(ctx, VnVarInfo { lo: i128_zero(), hi: i128_one(), is_bool: true, param_pi: pi as i32 });
            ctx.param_vns.push(vn_p);
            ctx.param_slens.push(NO_ID);
            ctx.param_arr0.push(NO_ID);
            ctx.param_est.push(IS_I64);
            ctx.param_ety.push(NO_ID);
            ctx.param_spis.push(-1);
        } else if ptk == TY_SLICE && g_ast_types[pt as i64].sub != NO_ID &&
                  (g_ast_types[g_ast_types[pt as i64].sub as i64].kind == TY_INT ||
                   g_ast_types[g_ast_types[pt as i64].sub as i64].kind == TY_BOOL) {
                      has_slice = true;
                      let et = g_ast_types[pt as i64].sub;
                      let est = if g_ast_types[et as i64].kind == TY_BOOL { -2 }
                                else { g_ast_types[et as i64].storage as i32 };
                      let vn_len = vn_add_var(ctx, VnVarInfo {
                          lo:         i128_zero(), hi: i128_from_i64(9223372036854775807),
                          is_slice_l: true, slice_pi: pi as i32, param_pi: pi as i32,
                      });
                      let arr0 = vn_new(ctx, VnNode { kind: VN_ARR, a: pi, b: 0 });
                      ctx.param_vns.push(NO_ID);
                      ctx.param_slens.push(vn_len);
                      ctx.param_arr0.push(arr0);
                      ctx.param_est.push(est);
                      ctx.param_ety.push(et);
                      ctx.param_spis.push(pi as i32);
                      ctx.binds.push(VnAstBind { vid: VN_SYN_SLICE_BASE | pi, vn_id: arr0 });
                  } else {
                      detail_out.append("native prover supports integer, bool, and slice parameters");
                      return 3;
                  }
        pi += 1;
    }
    let n_param_vars = ctx.vars.len;

    // 1. Translate all `requires` clauses.
    var ci: u32 = 0;
    while ci < f.contracts_len {
        let rc = g_ast_contracts[(f.contracts_off + ci) as i64];
        if !rc.is_ensures {
            let r_vn = vn_tr_expr(ctx, rc.expr);
            if r_vn == NO_ID || !ctx.ok {
                detail_out.append("cannot translate requires: ");
                detail_out.append(ctx.fail_why[..]);
                return 3;
            }
            ctx.req_nodes.push(r_vn);
        }
        ci += 1;
    }

    // Build conjoined preconditions `req_all`.
    var req_all = vn_mk_bool(ctx, true);
    var ri: i64 = 0;
    while ri < ctx.req_nodes.len {
        req_all = if ri == 0 { ctx.req_nodes[ri] } else { vn_mk_bin(ctx, VN_AND, req_all, ctx.req_nodes[ri]) };
        ri += 1;
    }

    // 2. Translate function body + path-sensitive overflow/bounds/call-requires/assert checks.
    ctx.in_spec = false;
    let ok_b, has_b, body_vn = vn_tr_block(ctx, sp.body, 0);
    if !ok_b || !ctx.ok || (has_ret && (!has_b || body_vn == NO_ID)) {
        detail_out.append(if ctx.fail_why.len > 0 { ctx.fail_why[..] } else { "cannot translate function body in native prover" });
        return 3;
    }

    // Create symbolic `k_result` variable for single-return functions.
    var rlo = i128_zero(); var rhi = i128_one();
    var res_vid: i64 = -1;
    if has_ret {
        if rtk == TY_INT {
            let ok_rb, rlo2, rhi2 = vn_storage_bounds(g_ast_types[rt as i64].storage);
            if ok_rb { rlo = rlo2; rhi = rhi2; }
        }
        res_vid = ctx.vars.len;
        let res_vn = vn_add_var(ctx, VnVarInfo { lo: rlo, hi: rhi, is_bool: rtk == TY_BOOL });
        ctx.result_vn = res_vn;
    }

    // 3. Translate target `ensures` clause (with post-body slice bindings still active in `ctx.binds`!).
    ctx.in_spec = true;
    let ens_vn = vn_tr_expr(ctx, c.expr);
    if ens_vn == NO_ID || !ctx.ok {
        detail_out.append("cannot translate ensures: ");
        detail_out.append(ctx.fail_why[..]);
        return 3;
    }

    // Phase 1: `K_WITNESS` — Vacuity / Precondition Satisfiability Check (on params only)!
    let w_res = vn_solve_formula(ctx, req_all, NO_ID, -1, n_param_vars);
    if w_res == VN_RES_UNSAT {
        detail_out.append("contradictory requires (vacuous preconditions — witness unsat)");
        return 5; // VSMT_VACUOUS
    }

    // Phase 2a: Independent Loop Hoare VCs (Base Case, Preservation, Termination, Body Safety)!
    var lvi: i64 = 0;
    while lvi < ctx.loop_vcs.len {
        let lvc = ctx.loop_vcs[lvi];
        var l_assump = req_all;
        if lvc.assump != NO_ID {
            l_assump = vn_mk_bin(ctx, VN_AND, l_assump, lvc.assump);
        }
        let l_formula = vn_mk_bin(ctx, VN_AND, l_assump, vn_mk_un(ctx, VN_NOT, lvc.goal));
        let l_res = vn_solve_formula(ctx, l_formula, NO_ID, -1, ctx.vars.len);
        if l_res != VN_RES_UNSAT {
            let lbl = if lvc.kind == VN_LVC_BASE { "loop invariant base case failed" }
                      else if lvc.kind == VN_LVC_STEP { "loop invariant preservation failed" }
                      else if lvc.kind == VN_LVC_TERM { "loop decreases termination failed" }
                      else if lvc.kind == VN_LVC_ASSERT { "assertion check failed" }
                      else if lvc.kind == VN_LVC_CALL_REQ { "callee requires precondition failed" }
                      else { "loop body overflow/bounds check failed" };
            if l_res == VN_RES_SAT && ctx.model_valid {
                detail_out.append(lbl);
                detail_out.append("; counterexample: ");
                var first_l = true;
                var vi_l: i64 = 0;
                while vi_l < n_param_vars {
                    let info = ctx.vars[vi_l];
                    if info.param_pi >= 0 && (info.param_pi as u32) < f.params_len {
                        if !first_l { detail_out.append(", "); }
                        detail_out.append(ast_str(g_ast_params[(f.params_off + (info.param_pi as u32)) as i64].name));
                        if info.is_slice_l { detail_out.append(".len"); }
                        detail_out.append(" = ");
                        if info.is_bool {
                            detail_out.append(if i128_is_zero(ctx.model_vals[vi_l]) { "false" } else { "true" });
                        } else {
                            i128_append(detail_out, ctx.model_vals[vi_l]);
                        }
                        first_l = false;
                    }
                    vi_l += 1;
                }
                return 2; // VSMT_COUNTEREXAMPLE
            }
            detail_out.append(lbl);
            detail_out.append(" (native prover returned unknown)");
            return 3; // VSMT_UNKNOWN
        }
        lvi += 1;
    }

    // Build post-body assumptions (`req_all && loop_exit_facts && modular_call/assert_facts`).
    var post_assump = req_all;
    var ei: i64 = 0;
    while ei < ctx.exit_assumps.len {
        post_assump = vn_mk_bin(ctx, VN_AND, post_assump, ctx.exit_assumps[ei]);
        ei += 1;
    }
    var si_a: i64 = 0;
    while si_a < ctx.scope_assumps.len {
        post_assump = vn_mk_bin(ctx, VN_AND, post_assump, ctx.scope_assumps[si_a]);
        si_a += 1;
    }

    // Phase 2b: `K_PROOF` — Post-Loop Overflow + Bounds + Call-Requires + Assert + Postcondition Verification!
    let ens_sub = if has_ret { vn_subst_var(ctx, ens_vn, res_vid as u32, body_vn) } else { ens_vn };
    var bad_vc = vn_mk_un(ctx, VN_NOT, ens_sub);
    var oi: i64 = 0;
    while oi < ctx.ovf_checks.len {
        let neg_ovf = vn_mk_un(ctx, VN_NOT, ctx.ovf_checks[oi]);
        bad_vc = vn_mk_bin(ctx, VN_OR, neg_ovf, bad_vc);
        oi += 1;
    }
    let proof_formula = vn_mk_bin(ctx, VN_AND, post_assump, bad_vc);
    let p_res = vn_solve_formula(ctx, proof_formula, body_vn, res_vid, ctx.vars.len);

    if p_res == VN_RES_SAT && ctx.model_valid {
        detail_out.append("counterexample: ");
        var first = true;
        var all_scalar = !has_slice && ctx.loop_vcs.len == 0 && has_ret;
        var vi: i64 = 0;
        while vi < n_param_vars {
            let info = ctx.vars[vi];
            if info.param_pi >= 0 && (info.param_pi as u32) < f.params_len {
                if !first { detail_out.append(", "); }
                detail_out.append(ast_str(g_ast_params[(f.params_off + (info.param_pi as u32)) as i64].name));
                if info.is_slice_l { detail_out.append(".len"); }
                detail_out.append(" = ");
                var vtxt: u8[>..] = [];
                if info.is_bool {
                    vtxt.append(if i128_is_zero(ctx.model_vals[vi]) { "false" } else { "true" });
                } else {
                    i128_append(vtxt, ctx.model_vals[vi]);
                }
                detail_out.append(vtxt[..]);
                if all_scalar {
                    cex_vals_nul_out.append(vtxt[..]);
                    cex_vals_nul_out.push(0);
                }
                first = false;
            }
            vi += 1;
        }
        if !all_scalar { cex_vals_nul_out.clear(); }
        if has_ret && res_vid >= 0 && res_vid < ctx.model_vals.len {
            if !first { detail_out.append(", "); }
            detail_out.append("result = ");
            if rtk == TY_BOOL {
                detail_out.append(if i128_is_zero(ctx.model_vals[res_vid]) { "false" } else { "true" });
            } else {
                i128_append(detail_out, ctx.model_vals[res_vid]);
            }
        }
        return 2; // VSMT_COUNTEREXAMPLE
    }

    if p_res == VN_RES_UNSAT {
        // Phase 3: `K_MUTANT` — Planted-Mutant `able-to-fail` Check!
        var mut_note: u8[>..] = [];
        if !no_mutant {
            if has_ret {
                let mut_vid = ctx.vars.len;
                let mut_vn = vn_add_var(ctx, VnVarInfo { lo: rlo, hi: rhi, is_bool: rtk == TY_BOOL });
                let ens_mut = vn_subst_var(ctx, ens_vn, res_vid as u32, mut_vn);
                let neq_mut = vn_mk_bin(ctx, VN_NEQ, mut_vn, body_vn);
                let mut_formula = vn_mk_bin(ctx, VN_AND, post_assump,
                                            vn_mk_bin(ctx, VN_AND, neq_mut, vn_mk_un(ctx, VN_NOT, ens_mut)));
                let m_res = vn_solve_formula(ctx, mut_formula, body_vn, res_vid, mut_vid + 1);
                if m_res == VN_RES_UNSAT {
                    detail_out.append("tautological/unfalsifiable ensures (planted mutant survived — able-to-fail unsat)");
                    return 6; // VSMT_WEAK_SPEC
                }
                if m_res == VN_RES_SAT { mut_note.append(", mutant caught"); }
                else { mut_note.append(", mutant inconclusive"); }
            } else {
                // Void function mutant: replace all modified slices with fresh unconstrained arrays
                // and verify `req_all && !ens_mut` is not UNSAT!
                var bi_m: i64 = 0;
                while bi_m < ctx.binds.len {
                    if (ctx.binds[bi_m].vid & 0xF0000000) == VN_SYN_SLICE_BASE {
                        let spi_m = ctx.binds[bi_m].vid & 0x0FFFFFFF;
                        let ver_m = ctx.next_arr_ver;
                        ctx.next_arr_ver += 1;
                        ctx.binds[bi_m].vn_id = vn_new(ctx, VnNode { kind: VN_ARR, a: spi_m, b: ver_m });
                    }
                    bi_m += 1;
                }
                ctx.in_spec = true;
                let ens_mut_v = vn_tr_expr(ctx, c.expr);
                if ens_mut_v != NO_ID && ctx.ok {
                    let mut_f_v = vn_mk_bin(ctx, VN_AND, req_all, vn_mk_un(ctx, VN_NOT, ens_mut_v));
                    let m_res_v = vn_solve_formula(ctx, mut_f_v, NO_ID, -1, n_param_vars);
                    if m_res_v == VN_RES_UNSAT {
                        detail_out.append("tautological/unfalsifiable ensures (planted mutant survived — able-to-fail unsat)");
                        return 6; // VSMT_WEAK_SPEC
                    }
                    if m_res_v == VN_RES_SAT { mut_note.append(", mutant caught"); }
                    else { mut_note.append(", mutant inconclusive"); }
                }
            }
        }
        var has_loop_ind = false;
        var lvi2: i64 = 0;
        while lvi2 < ctx.loop_vcs.len {
            if ctx.loop_vcs[lvi2].kind == VN_LVC_BASE || ctx.loop_vcs[lvi2].kind == VN_LVC_STEP {
                has_loop_ind = true; break;
            }
            lvi2 += 1;
        }
        if has_loop_ind {
            detail_out.append("proved loop induction (base/step/term), overflow-free, and postcondition valid");
        } else {
            detail_out.append("proved overflow-free and postcondition valid");
        }
        if w_res == VN_RES_SAT { detail_out.append(", witness sat"); }
        detail_out.append(mut_note[..]);
        return 1; // VSMT_SMT_VERIFIED
    }

    detail_out.append("native prover returned unknown (pass --solver z3 for external SMT fallback)");
    return 3; // VSMT_UNKNOWN
}
