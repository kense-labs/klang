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

// Euclidean modulo (`0 <= r < |b|`), matching `docs/k_spec.md` and K runtime `%`.
fn i128_mod_euclid(a: I128, b: I128) -> bool, I128 {
    if i128_is_zero(b) { return false, I128 {}; }
    let _, _, rh, rl = i128_divmod_u(a.hi, a.lo, b.hi, b.lo);
    let r = i128_norm(a.neg, rh, rl);
    if r.neg && !i128_is_zero(r) {
        return i128_add(r, i128_abs(b));
    }
    return true, r;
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
    if storage == IS_MATH_INT { return true, I128 { neg: true, hi: 0x1000000000, lo: 0 }, I128 { neg: false, hi: 0x1000000000, lo: 0 }; }
    if storage == IS_MATH_NAT { return true, i128_zero(), I128 { neg: false, hi: 0x1000000000, lo: 0 }; }
    return false, i128_zero(), i128_zero();
}

// ============================================================================
// Arena Expression IR (`VnNode`) & AST -> IR Translator
// ============================================================================

const VN_INT:       u8  = 0;
const VN_BOOL:      u8  = 1;
const VN_VAR:       u8  = 2; // a = var_id
const VN_ADD:       u8  = 3;
const VN_SUB:       u8  = 4;
const VN_MUL:       u8  = 5;
const VN_DIV:       u8  = 6;
const VN_MOD:       u8  = 7;
const VN_NEG:       u8  = 8;
const VN_EQ:        u8  = 9;
const VN_NEQ:       u8  = 10;
const VN_LT:        u8  = 11;
const VN_LTEQ:      u8  = 12;
const VN_GT:        u8  = 13;
const VN_GTEQ:      u8  = 14;
const VN_NOT:       u8  = 15;
const VN_AND:       u8  = 16;
const VN_OR:        u8  = 17;
const VN_ITE:       u8  = 18; // a = cond, b = then, c = else
const VN_SELECT:    u8  = 19; // a = arr_nid, b = idx_nid, aux = elem_storage
const VN_FORALL:    u8  = 20; // a = lo, b = hi, c = body, aux = qvar_id
const VN_EXISTS:    u8  = 21; // a = lo, b = hi, c = body, aux = qvar_id
const VN_QVAR:      u8  = 22; // a = qvar_id
const VN_ARR:       u8  = 23; // a = slice_pi, b = arr_ver (0 = entry/old array)
const VN_STORE:     u8  = 24; // a = base_arr_nid, b = idx_nid, c = val_nid, aux = elem_storage
const VN_SHL:       u8  = 25;
const VN_SHR:       u8  = 26;
const VN_BITAND:    u8  = 27;
const VN_BITOR:     u8  = 28;
const VN_XOR:       u8  = 29;
const VN_STRUCT:    u8  = 30; // a = index in ctx.svals
const VN_REAL_MUL:  u8  = 31; // scaled real multiply: (a * b) / VN_FLT_SCALE
const VN_REAL_DIV:  u8  = 32; // scaled real divide:   (a * VN_FLT_SCALE) / b
const VN_FLT_SCALE: i64 = 1000000;

fn vn_flt_max_box() -> I128 { return i128_from_i64(1000000000000000); }

fn vn_is_flt_ty(tid: u32) -> bool {
    let ut = vn_unwrap_ref(tid);
    return ut != NO_ID && ut < g_ast_types.len && g_ast_types[ut as i64].kind == TY_FLT;
}

// V17 (S-026): Parse a finite decimal/scientific K float literal into exact scaled `I128` (`val * 10^6`).
// Fails closed if fractional precision exceeds `10^-6` (non-zero dropped digits) or exponent overflows.
fn vn_parse_flt_scaled(txt: const u8[:]) -> bool, I128 {
    if txt.len == 0 { return false, i128_zero(); }
    var end = txt.len;
    if end >= 3 && (txt[end - 3] == 'f' || txt[end - 3] == 'F') &&
       ((txt[end - 2] == '3' && txt[end - 1] == '2') || (txt[end - 2] == '6' && txt[end - 1] == '4')) {
        end -= 3;
    }
    var neg = false;
    var i: i64 = 0;
    if i < end && txt[i] == '-' { neg = true; i += 1; }
    else if i < end && txt[i] == '+' { i += 1; }
    var mant = i128_zero();
    var has_digits = false;
    var after_dot = false;
    var frac_digits: i64 = 0;
    var exp_pos:     i64 = -1;
    let ten = i128_from_i64(10);
    while i < end {
        let c = txt[i];
        if c == 'e' || c == 'E' { exp_pos = i; break; }
        if c == '_' { i += 1; continue; }
        if c == '.' {
            if after_dot { return false, i128_zero(); }
            after_dot = true;
            i += 1;
            continue;
        }
        if c < '0' || c > '9' { return false, i128_zero(); }
        has_digits = true;
        let ok_m, m1 = i128_mul(mant, ten);
        if !ok_m { return false, i128_zero(); }
        let ok_a, m2 = i128_add(m1, i128_from_i64(c - '0'));
        if !ok_a { return false, i128_zero(); }
        mant = m2;
        if after_dot { frac_digits += 1; }
        i += 1;
    }
    if !has_digits { return false, i128_zero(); }
    var exp_val: i64 = 0;
    var exp_neg = false;
    if exp_pos >= 0 {
        var ei = exp_pos + 1;
        if ei >= end { return false, i128_zero(); }
        if txt[ei] == '-' { exp_neg = true; ei += 1; }
        else if txt[ei] == '+' { ei += 1; }
        if ei >= end { return false, i128_zero(); }
        while ei < end {
            let c = txt[ei];
            if c == '_' { ei += 1; continue; }
            if c < '0' || c > '9' { return false, i128_zero(); }
            exp_val = exp_val * 10 + (c - '0');
            if exp_val > 18 { return false, i128_zero(); }
            ei += 1;
        }
    }
    let net_exp = 6 + (if exp_neg { -exp_val } else { exp_val }) - frac_digits;
    if net_exp > 12 || net_exp < -18 { return false, i128_zero(); }
    if net_exp > 0 {
        var k: i64 = 0;
        while k < net_exp {
            let ok_m, m1 = i128_mul(mant, ten);
            if !ok_m { return false, i128_zero(); }
            mant = m1;
            k += 1;
        }
    } else if net_exp < 0 {
        var k: i64 = 0;
        while k < -net_exp {
            let ok_r, rem = i128_mod_trunc(mant, ten);
            let ok_q, quo = i128_div_trunc(mant, ten);
            if !ok_r || !ok_q || !i128_is_zero(rem) { return false, i128_zero(); }
            mant = quo;
            k += 1;
        }
    }
    if neg && !i128_is_zero(mant) { mant = i128_neg(mant); }
    return true, mant;
}

fn vn_append_flt_scaled(dst: u8[>..]&, v0: I128) {
    var v = v0;
    if v.neg && !i128_is_zero(v) {
        dst.push('-');
        v = i128_abs(v);
    }
    let sc = i128_from_i64(VN_FLT_SCALE);
    let ok_q, ip = i128_div_trunc(v, sc);
    let ok_r, fp = i128_mod_trunc(v, sc);
    if !ok_q || !ok_r { i128_append(dst, v0); return; }
    i128_append(dst, ip);
    dst.push('.');
    if i128_is_zero(fp) { dst.push('0'); return; }
    let ok_f64, fv = i128_to_i64_exact(fp);
    if !ok_f64 { dst.push('0'); return; }
    var buf: u8[6] = ['0'; 6];
    var rem = fv;
    var di: i64 = 5;
    while di >= 0 {
        buf[di] = ('0' + (rem % 10)) as u8;
        rem /= 10;
        di -= 1;
    }
    var last: i64 = 5;
    while last > 0 && buf[last] == '0' { last -= 1; }
    var j: i64 = 0;
    while j <= last { dst.push(buf[j]); j += 1; }
}

recursive fn vn_expr_is_finite_lit(nid: u32) -> bool {
    if nid == NO_ID || nid >= g_ast_nodes.len { return false; }
    let n = g_ast_nodes[nid as i64];
    if n.kind == NK_FLTLIT || n.kind == NK_INTLIT { return true; }
    if n.kind == NK_UNARY && n.op == TK_MINUS { return vn_expr_is_finite_lit(n.a); }
    return false;
}

recursive fn vn_expr_bounds_flt(nid: u32, pname: const u8[:], fname: const u8[:], has_lo: bool&, has_hi: bool&) {
    if nid == NO_ID || nid >= g_ast_nodes.len { return; }
    let n = g_ast_nodes[nid as i64];
    if n.kind == NK_BINARY && n.op == TK_ANDAND {
        vn_expr_bounds_flt(n.a, pname, fname, has_lo, has_hi);
        vn_expr_bounds_flt(n.b, pname, fname, has_lo, has_hi);
        return;
    }
    if n.kind == NK_BINARY && (n.op == TK_LT || n.op == TK_LTEQ || n.op == TK_GT || n.op == TK_GTEQ) {
        let a = g_ast_nodes[n.a as i64];
        let b = g_ast_nodes[n.b as i64];
        var a_match = false;
        var b_match = false;
        if fname.len == 0 {
            a_match = a.kind == NK_IDENT && ast_span_eq_str(a.text, pname);
            b_match = b.kind == NK_IDENT && ast_span_eq_str(b.text, pname);
        } else {
            if a.kind == NK_DOT && a.a != NO_ID && g_ast_nodes[a.a as i64].kind == NK_IDENT &&
               ast_span_eq_str(g_ast_nodes[a.a as i64].text, pname) && ast_span_eq_str(a.text, fname) { a_match = true; }
            if b.kind == NK_DOT && b.a != NO_ID && g_ast_nodes[b.a as i64].kind == NK_IDENT &&
               ast_span_eq_str(g_ast_nodes[b.a as i64].text, pname) && ast_span_eq_str(b.text, fname) { b_match = true; }
        }
        if a_match && vn_expr_is_finite_lit(n.b) {
            if n.op == TK_GT || n.op == TK_GTEQ { has_lo = true; }
            if n.op == TK_LT || n.op == TK_LTEQ { has_hi = true; }
        } else if b_match && vn_expr_is_finite_lit(n.a) {
            if n.op == TK_LT || n.op == TK_LTEQ { has_lo = true; }
            if n.op == TK_GT || n.op == TK_GTEQ { has_hi = true; }
        }
    }
}

fn vn_fn_bounds_flt_param(fn_id: u32, pname: const u8[:]) -> bool {
    let f = g_ast_fns[fn_id as i64];
    var has_lo = false;
    var has_hi = false;
    var ci: u32 = 0;
    while ci < f.contracts_len {
        let ct = g_ast_contracts[(f.contracts_off + ci) as i64];
        if !ct.is_ensures { vn_expr_bounds_flt(ct.expr, pname, "", has_lo, has_hi); }
        ci += 1;
    }
    return has_lo && has_hi;
}

recursive fn vn_expr_prop_flt_edges(nid: u32, st_id: u32, pname: const u8[:],
                                    f_lo: bool[8]&, f_hi: bool[8]&, changed: bool&) {
    if nid == NO_ID || nid >= g_ast_nodes.len { return; }
    let n = g_ast_nodes[nid as i64];
    if n.kind == NK_BINARY && n.op == TK_ANDAND {
        vn_expr_prop_flt_edges(n.a, st_id, pname, f_lo, f_hi, changed);
        vn_expr_prop_flt_edges(n.b, st_id, pname, f_lo, f_hi, changed);
        return;
    }
    if n.kind == NK_BINARY && (n.op == TK_LT || n.op == TK_LTEQ || n.op == TK_GT || n.op == TK_GTEQ) {
        let a = g_ast_nodes[n.a as i64];
        let b = g_ast_nodes[n.b as i64];
        var ia: i32 = -1;
        var ib: i32 = -1;
        if pname.len == 0 {
            if a.kind == NK_IDENT { ia = vn_struct_field_idx(st_id, a.text); }
            if b.kind == NK_IDENT { ib = vn_struct_field_idx(st_id, b.text); }
        } else {
            if a.kind == NK_DOT && a.a != NO_ID && g_ast_nodes[a.a as i64].kind == NK_IDENT &&
               ast_span_eq_str(g_ast_nodes[a.a as i64].text, pname) { ia = vn_struct_field_idx(st_id, a.text); }
            if b.kind == NK_DOT && b.a != NO_ID && g_ast_nodes[b.a as i64].kind == NK_IDENT &&
               ast_span_eq_str(g_ast_nodes[b.a as i64].text, pname) { ib = vn_struct_field_idx(st_id, b.text); }
        }
        if ia >= 0 && ia < 8 && ib >= 0 && ib < 8 {
            if n.op == TK_LT || n.op == TK_LTEQ {
                if f_lo[ia as i64] && !f_lo[ib as i64] { f_lo[ib as i64] = true; changed = true; }
                if f_hi[ib as i64] && !f_hi[ia as i64] { f_hi[ia as i64] = true; changed = true; }
            } else {
                if f_lo[ib as i64] && !f_lo[ia as i64] { f_lo[ia as i64] = true; changed = true; }
                if f_hi[ia as i64] && !f_hi[ib as i64] { f_hi[ib as i64] = true; changed = true; }
            }
        }
    }
}

fn vn_struct_flt_fields_bounded(fn_id: u32, pname: const u8[:], st_id: u32) -> bool {
    let st = g_ast_structs[st_id as i64];
    let f = g_ast_fns[fn_id as i64];
    var f_is_flt: bool[8] = [false; 8];
    var f_lo:     bool[8] = [false; 8];
    var f_hi:     bool[8] = [false; 8];
    var pos:      i64     = 0;
    var fi:       u32     = 0;
    while fi < st.fields_len {
        let fl = g_ast_fields[(st.fields_off + fi) as i64];
        if !fl.is_pad {
            let is_flt = fl.type_id != NO_ID && fl.type_id < g_ast_types.len && g_ast_types[fl.type_id as i64].kind == TY_FLT;
            if pos >= 8 {
                if is_flt { return false; }
                fi += 1;
                continue;
            }
            if is_flt {
                f_is_flt[pos] = true;
                let fnm = ast_str(fl.name);
                var has_lo = false;
                var has_hi = false;
                var ci: u32 = 0;
                while ci < f.contracts_len {
                    let ct = g_ast_contracts[(f.contracts_off + ci) as i64];
                    if !ct.is_ensures { vn_expr_bounds_flt(ct.expr, pname, fnm, has_lo, has_hi); }
                    ci += 1;
                }
                var ii: u32 = 0;
                while ii < st.invs_len {
                    vn_expr_bounds_flt(g_ast_contracts[(st.invs_off + ii) as i64].expr, fnm, "", has_lo, has_hi);
                    ii += 1;
                }
                f_lo[pos] = has_lo;
                f_hi[pos] = has_hi;
            }
            pos += 1;
        }
        fi += 1;
    }
    var iter: i64 = 0;
    while iter < 8 {
        var changed = false;
        var ci: u32 = 0;
        while ci < f.contracts_len {
            let ct = g_ast_contracts[(f.contracts_off + ci) as i64];
            if !ct.is_ensures { vn_expr_prop_flt_edges(ct.expr, st_id, pname, f_lo, f_hi, changed); }
            ci += 1;
        }
        var ii: u32 = 0;
        while ii < st.invs_len {
            vn_expr_prop_flt_edges(g_ast_contracts[(st.invs_off + ii) as i64].expr, st_id, "", f_lo, f_hi, changed);
            ii += 1;
        }
        if !changed { break; }
        iter += 1;
    }
    var pi: i64 = 0;
    while pi < pos {
        if f_is_flt[pi] && (!f_lo[pi] || !f_hi[pi]) { return false; }
        pi += 1;
    }
    return true;
}

// Exact floor(a / b) and ceil(a / b) for positive b > 0 (sound outward rounding over R).
fn vn_i128_floor_div_pos(a: I128, b: I128) -> bool, I128 {
    if b.neg || i128_is_zero(b) { return false, i128_zero(); }
    let ok_q, q = i128_div_trunc(a, b);
    let ok_r, r = i128_mod_trunc(a, b);
    if !ok_q || !ok_r { return false, i128_zero(); }
    if r.neg && !i128_is_zero(r) { return i128_sub(q, i128_one()); }
    return true, q;
}

fn vn_i128_ceil_div_pos(a: I128, b: I128) -> bool, I128 {
    if b.neg || i128_is_zero(b) { return false, i128_zero(); }
    let ok_q, q = i128_div_trunc(a, b);
    let ok_r, r = i128_mod_trunc(a, b);
    if !ok_q || !ok_r { return false, i128_zero(); }
    if !r.neg && !i128_is_zero(r) { return i128_add(q, i128_one()); }
    return true, q;
}

struct VnStructVal {
    st_id: u32 = NO_ID,
    f_off: u32 = 0,
    f_len: u32 = 0,
}

const VN_SYN_SLICE_BASE: u32 = 0xF0000000;
const VN_SYN_LEN_BASE:   u32 = 0xE0000000;
const VN_SYN_SOA_BASE:   u32 = 0xD0000000;
const VN_ADT_TAG_BASE:   u32 = 0x80000000;
const VN_VAR_TAG_BASE:   u32 = 0x40000000;
const VN_OPT_TAG_BASE:   u32 = 0x20000000;
const VN_TUPLE_TAG_BASE: u32 = 0x10000000;
const VN_SEQ_TAG_BASE:   u32 = 0x08000000;
const VN_MAP_TAG_BASE:   u32 = 0x04000000;
const VN_MAP_EMPTY_DOM:  u32 = 0x30000001;
const VN_SPEC_ZERO_ARR:  u32 = 0x30000002;

// Telemetry from the most recent `vn_verify_ensure_clause_ex` call (consumed by `k verify --profile`).
var g_vn_last_cubes:   i64 = 0;
var g_vn_last_vars:    i64 = 0;
var g_vn_last_fm_rows: i64 = 0;
var g_vn_last_quants:  i64 = 0;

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
    is_float:   bool = false,
    is_slice_l: bool = false,
    is_sel:     bool = false,
    slice_pi:   i32  = -1,
    sel_arr:    u32  = NO_ID,
    sel_idx:    u32  = NO_ID,
    param_pi:   i32  = -1,
    op_kind:    u8   = 0,     // non-zero for interned div/mod/shr/bitwise/real ops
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
    c:  I128 = I128 {},
    e0: u64  = 0, // vars 0..15  x 4-bit exponent (0..15)
    e1: u64  = 0, // vars 16..31 x 4-bit exponent (0..15)
    e2: u64  = 0, // vars 32..47 x 4-bit exponent (0..15)
    e3: u64  = 0, // vars 48..63 x 4-bit exponent (0..15)
}

struct VnPolyRef {
    ok:  bool = false,
    off: i64  = 0,
    len: i64  = 0,
}

struct VnLinRow {
    c:       I128 = I128 {},
    off:     i64  = 0,     // offset in lin_coeffs (length = nvars)
    strict:  bool = false, // true => Σ a_i x_i + c < 0 (used for exact Real LRA)
    is_real: bool = false, // true => row involves float var (no Z rounding!)
}

const VN_LVC_BASE:      u8 = 1;
const VN_LVC_STEP:      u8 = 2;
const VN_LVC_TERM:      u8 = 3;
const VN_LVC_SAFETY:    u8 = 4;
const VN_LVC_ASSERT:    u8 = 5;
const VN_LVC_CALL_REQ:  u8 = 6;
const VN_LVC_EARLY_RET: u8 = 7;

struct VnLoopVc {
    assump: u32 = NO_ID, // extra assumptions (e.g. I_arb && cond_arb), or NO_ID
    goal:   u32 = NO_ID, // property that must hold
    kind:   u8  = 0,
}

struct VnUfApp {
    fid:    u32 = NO_ID,
    argc:   u8  = 0,
    a0:     u32 = NO_ID,
    a1:     u32 = NO_ID,
    a2:     u32 = NO_ID,
    res_vn: u32 = NO_ID,
}

const VN_MAX_VARS: i64 = 64;

root struct VnCtx {
    fn_id:           u32              = NO_ID,
    sp_id:           u32              = NO_ID,
    root_fn_id:      u32              = NO_ID,
    root_sp_id:      u32              = NO_ID,
    fn_dec_entry:    u32              = NO_ID,
    active_enum_id:  u32              = NO_ID,
    in_spec:         bool             = false,
    in_old:          bool             = false,
    in_broadcast:    bool             = false,
    in_poly_eq:      i32              = 0,
    ok:              bool             = true,
    inline_depth:    i32              = 0,
    loop_depth:      i32              = 0,
    next_qid:        i32              = 0,
    next_arr_ver:    u32              = 1,
    path_cond:       u32              = NO_ID,
    req_all_vn:      u32              = NO_ID,
    result_vn:       u32              = NO_ID,
    ens_expr_nid:    u32              = NO_ID,
    struct_inv_sval: i32              = -1,
    cur_inv_off:     u32              = 0,
    cur_inv_len:     u32              = 0,
    cur_dec_nid:     u32              = NO_ID,
    cur_dec_before:  u32              = NO_ID,
    cur_for_vid:     u32              = NO_ID,
    cur_for_iarb:    u32              = NO_ID,
    cur_sa_mark:     i64              = 0,
    cur_loop_d:      i64              = 0,
    defer_base:      i64              = 0,
    cont_base:       i64              = 0,
    cur_has_break:   bool             = false,
    used_houdini:    bool             = false,
    has_float:       bool             = false,
    bmc_unwind:      i64              = 0,
    bmc_broke:       u32              = NO_ID,
    fail_why:        u8[>..]          = [],
    nodes:           VnNode[>..]      = [],
    vars:            VnVarInfo[>..]   = [],
    svals:           VnStructVal[>..] = [],
    sval_fields:     u32[>..]         = [],
    param_vns:       u32[>..]         = [], // per-param VnNode (or NO_ID for slices)
    param_slens:     u32[>..]         = [], // per-root-param slice length VnNode
    param_arr0:      u32[>..]         = [], // per-root-param initial VN_ARR(pi, 0)
    param_est:       i32[>..]         = [], // per-root-param slice elem storage (-2=bool)
    param_ety:       u32[>..]         = [], // per-root-param slice elem type_id
    param_parent:    i32[>..]         = [], // parent root array slot (-1 if root)
    param_boff:      u32[>..]         = [], // base offset VnNode (NO_ID if 0)
    param_caps:      i64[>..]         = [], // container cap (>0 AK_LIMITED/FIXED, -1 AK_GROW, 0 slice)
    param_spis:      i32[>..]         = [], // maps current fn param index -> root slice param index
    call_old_vns:    u32[>..]         = [], // pre-call param values for modular call `old(p)`
    call_old_arrs:   u32[>..]         = [], // pre-call slice arrays for modular call `old(xs[i])`
    call_old_lens:   u32[>..]         = [], // pre-call dynamic container lens for modular call `old(buf.len)`
    call_arg_nids:   u32[>..]         = [], // caller argument AST nodes for modular call `distinct(a, b)`
    local_arr_vids:  u32[>..]         = [], // local fixed-size array VarIds
    local_arr_spis:  i32[>..]         = [], // synthetic slice slot indices for local fixed-size arrays
    ovf_checks:      u32[>..]         = [],
    req_nodes:       u32[>..]         = [],
    loop_vcs:        VnLoopVc[>..]    = [],
    exit_assumps:    u32[>..]         = [],
    scope_assumps:   u32[>..]         = [],
    revealed_fns:    u32[>..]         = [],
    broadcast_fns:   u32[>..]         = [],
    uf_apps:         VnUfApp[>..]     = [],
    mod_scratch:     u32[>..]         = [],
    eq_sub_vid:      i32[>..]         = [],
    eq_sub_nid:      u32[>..]         = [],
    binds:           VnAstBind[>..]   = [],
    snap_stack:      VnAstBind[>..]   = [],
    defer_stack:     u32[>..]         = [],
    defer_stash:     u32[>..]         = [],
    cont_blk:        u32[>..]         = [],
    cont_idx:        u32[>..]         = [],
    cont_saved_d:    i64[>..]         = [],
    qbinds:          VnQBind[>..]     = [],
    arm_binds:       VnQBind[>..]     = [],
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
    total_cubes: i64       = 0,
    fm_rows_pk:  i64       = 0,
    quant_insts: i64       = 0,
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
fn vn_mk_flt(ctx: VnCtx&, v: I128) -> u32 { return vn_new(ctx, VnNode { kind: VN_INT, aux: 1, val: v }); }
fn vn_mk_bool(ctx: VnCtx&, b: bool) -> u32 { return vn_new(ctx, VnNode { kind: VN_BOOL, aux: if b { 1 } else { 0 } }); }
fn vn_mk_bin(ctx: VnCtx&, k: u8, a: u32, b: u32) -> u32 {
    if a != NO_ID && b != NO_ID && a < ctx.nodes.len && b < ctx.nodes.len {
        let na = ctx.nodes[a as i64];
        let nb = ctx.nodes[b as i64];
        if k == VN_AND {
            if na.kind == VN_BOOL { return if na.aux == 0 { a } else { b }; }
            if nb.kind == VN_BOOL { return if nb.aux == 0 { b } else { a }; }
        }
        if k == VN_OR {
            if na.kind == VN_BOOL { return if na.aux != 0 { a } else { b }; }
            if nb.kind == VN_BOOL { return if nb.aux != 0 { b } else { a }; }
        }
        if k == VN_EQ || k == VN_NEQ {
            if a == b { return vn_mk_bool(ctx, k == VN_EQ); }
            if na.kind == VN_INT && nb.kind == VN_INT && na.aux == nb.aux {
                let eq = i128_eq(na.val, nb.val);
                return vn_mk_bool(ctx, if k == VN_EQ { eq } else { !eq });
            }
            if na.kind == VN_BOOL && nb.kind == VN_BOOL {
                let eq = (na.aux != 0) == (nb.aux != 0);
                return vn_mk_bool(ctx, if k == VN_EQ { eq } else { !eq });
            }
            if na.kind == VN_SELECT && nb.kind == VN_SELECT && na.a == nb.a && na.b == nb.b && na.aux == nb.aux {
                return vn_mk_bool(ctx, k == VN_EQ);
            }
        }
    }
    return vn_new(ctx, VnNode { kind: k, a: a, b: b });
}
fn vn_mk_un(ctx: VnCtx&, k: u8, a: u32) -> u32 {
    if k == VN_NOT && a != NO_ID && a < ctx.nodes.len && ctx.nodes[a as i64].kind == VN_BOOL {
        return vn_mk_bool(ctx, ctx.nodes[a as i64].aux == 0);
    }
    return vn_new(ctx, VnNode { kind: k, a: a });
}

recursive fn vn_ir_is_flt(ctx: const VnCtx&, nid: u32) -> bool {
    if nid == NO_ID || nid >= ctx.nodes.len { return false; }
    let n = ctx.nodes[nid as i64];
    if n.kind == VN_VAR { return n.a < ctx.vars.len && ctx.vars[n.a as i64].is_float; }
    if n.kind == VN_INT { return n.aux == 1; }
    if n.kind == VN_REAL_MUL || n.kind == VN_REAL_DIV { return true; }
    if n.kind == VN_NEG { return vn_ir_is_flt(ctx, n.a); }
    if n.kind == VN_ADD || n.kind == VN_SUB || n.kind == VN_MUL {
        return vn_ir_is_flt(ctx, n.a) || vn_ir_is_flt(ctx, n.b);
    }
    if n.kind == VN_ITE { return vn_ir_is_flt(ctx, n.b) || vn_ir_is_flt(ctx, n.c); }
    return false;
}

fn vn_add_var(ctx: VnCtx&, vi: VnVarInfo) -> u32 {
    let vid = ctx.vars.len as u32;
    ctx.vars.push(vi);
    return vn_new(ctx, VnNode { kind: VN_VAR, a: vid });
}

fn vn_in_spec_fn(ctx: const VnCtx&) -> bool {
    if ctx.fn_id == NO_ID || ctx.fn_id >= g_ast_fns.len { return false; }
    let f = g_ast_fns[ctx.fn_id as i64];
    return (f.flags & FNF_SPEC) != 0 && (f.flags2 & FNF2_PROOF) == 0;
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

fn vn_unwrap_ref(tid: u32) -> u32 {
    if tid != NO_ID && tid < g_ast_types.len && g_ast_types[tid as i64].kind == TY_REF &&
       (g_ast_types[tid as i64].flags & TYF_OPTIONAL) == 0 {
        return g_ast_types[tid as i64].sub;
    }
    return tid;
}

fn vn_add_range_ovf(ctx: VnCtx&, tid: u32, eid: u32) {
    let bt = vn_unwrap_ref(tid);
    if !ctx.ok || ctx.in_spec || vn_in_spec_fn(ctx) || bt == NO_ID || bt >= g_ast_types.len { return; }
    let t = g_ast_types[bt as i64];
    if t.kind != TY_INT { return; }
    if t.storage == IS_MATH_INT { return; }
    if t.storage == IS_MATH_NAT {
        vn_add_ovf(ctx, vn_mk_bin(ctx, VN_LTEQ, vn_mk_int(ctx, i128_zero()), eid));
        return;
    }
    let ok, lo, hi = vn_storage_bounds(t.storage);
    if !ok { return; }
    let c1 = vn_mk_bin(ctx, VN_LTEQ, vn_mk_int(ctx, lo), eid);
    let c2 = vn_mk_bin(ctx, VN_LTEQ, eid, vn_mk_int(ctx, hi));
    vn_add_ovf(ctx, vn_mk_bin(ctx, VN_AND, c1, c2));
}

fn vn_is_revealed(ctx: const VnCtx&, fid: u32) -> bool {
    var ri: i64 = 0;
    while ri < ctx.revealed_fns.len {
        if ctx.revealed_fns[ri] == fid { return true; }
        ri += 1;
    }
    return false;
}

fn vn_ast_same_atom(a: u32, b: u32) -> bool {
    if a == NO_ID || b == NO_ID || a >= g_ast_nodes.len || b >= g_ast_nodes.len { return false; }
    let na = g_ast_nodes[a as i64];
    let nb = g_ast_nodes[b as i64];
    if na.kind != nb.kind { return false; }
    if na.kind == NK_IDENT { return ast_span_eq(na.text, nb.text) && ast_span_eq(na.ns, nb.ns); }
    if na.kind == NK_INTLIT { return g_ast_i64s[na.a as i64] == g_ast_i64s[nb.a as i64]; }
    if na.kind == NK_BOOLLIT { return (na.flags & NF_FLAG0) == (nb.flags & NF_FLAG0); }
    return false;
}

fn vn_is_syntactic_tautology(nid: u32) -> bool {
    if nid == NO_ID || nid >= g_ast_nodes.len { return false; }
    let n = g_ast_nodes[nid as i64];
    if n.kind == NK_BOOLLIT && (n.flags & NF_FLAG0) != 0 { return true; }
    if n.kind == NK_BINARY && (n.op == TK_EQ || n.op == TK_LTEQ || n.op == TK_GTEQ) {
        return vn_ast_same_atom(n.a, n.b);
    }
    return false;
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
    let slen = vn_get_slice_len(ctx, root_pi);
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
    } else {
        ctx.scope_assumps.push(fact);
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

fn vn_slice_root_slot(ctx: const VnCtx&, spi: i32) -> i32 {
    if spi >= 0 && spi < ctx.param_parent.len && ctx.param_parent[spi as i64] >= 0 {
        return ctx.param_parent[spi as i64];
    }
    return spi;
}

fn vn_slice_eff_idx(ctx: VnCtx&, spi: i32, idx_vn: u32) -> u32 {
    if spi >= 0 && spi < ctx.param_boff.len && ctx.param_boff[spi as i64] != NO_ID {
        return vn_mk_bin(ctx, VN_ADD, ctx.param_boff[spi as i64], idx_vn);
    }
    return idx_vn;
}

fn vn_get_slice_arr(ctx: VnCtx&, rpi: i32) -> u32 {
    let slot = vn_slice_root_slot(ctx, rpi);
    if slot < 0 || slot >= ctx.param_arr0.len { return NO_ID; }
    if ctx.in_old {
        if slot < ctx.call_old_arrs.len && ctx.call_old_arrs[slot as i64] != NO_ID {
            return ctx.call_old_arrs[slot as i64];
        }
        return ctx.param_arr0[slot as i64];
    }
    let sv = vn_lookup_var(ctx, VN_SYN_SLICE_BASE | (slot as u32));
    if sv != NO_ID { return sv; }
    return ctx.param_arr0[slot as i64];
}

fn vn_set_slice_arr(ctx: VnCtx&, rpi: i32, arr_nid: u32) {
    let slot = vn_slice_root_slot(ctx, rpi);
    if slot < 0 { return; }
    vn_bind_var(ctx, VN_SYN_SLICE_BASE | (slot as u32), arr_nid);
}

fn vn_get_slice_len(ctx: VnCtx&, rpi: i32) -> u32 {
    if rpi < 0 || rpi >= ctx.param_slens.len { return NO_ID; }
    let slot = vn_slice_root_slot(ctx, rpi);
    if slot == rpi {
        if ctx.in_old {
            if slot < ctx.call_old_lens.len && ctx.call_old_lens[slot as i64] != NO_ID {
                return ctx.call_old_lens[slot as i64];
            }
            return ctx.param_slens[slot as i64];
        }
        let sv = vn_lookup_var(ctx, VN_SYN_LEN_BASE | (slot as u32));
        if sv != NO_ID { return sv; }
    }
    return ctx.param_slens[rpi as i64];
}

fn vn_set_slice_len(ctx: VnCtx&, rpi: i32, len_nid: u32) {
    let slot = vn_slice_root_slot(ctx, rpi);
    if slot < 0 { return; }
    vn_bind_var(ctx, VN_SYN_LEN_BASE | (slot as u32), len_nid);
}

fn vn_slice_cap(ctx: const VnCtx&, rpi: i32) -> i64 {
    let slot = vn_slice_root_slot(ctx, rpi);
    if slot >= 0 && slot < ctx.param_caps.len { return ctx.param_caps[slot as i64]; }
    return 0;
}

fn vn_soa_vid(slot: i32, fpos: u32) -> u32 {
    return VN_SYN_SOA_BASE | (((slot as u32) << 4) | (fpos & 15));
}

fn vn_get_soa_arr(ctx: VnCtx&, rpi: i32, fpos: u32) -> u32 {
    let slot = vn_slice_root_slot(ctx, rpi);
    if slot < 0 { return NO_ID; }
    let key = ((slot as u32) << 4) | (fpos & 15);
    if !ctx.in_old {
        let sv = vn_lookup_var(ctx, VN_SYN_SOA_BASE | key);
        if sv != NO_ID { return sv; }
    }
    return vn_new(ctx, VnNode { kind: VN_ARR, a: 0x10000 | key, b: 0 });
}

fn vn_set_soa_arr(ctx: VnCtx&, rpi: i32, fpos: u32, arr_nid: u32) {
    let slot = vn_slice_root_slot(ctx, rpi);
    if slot < 0 { return; }
    vn_bind_var(ctx, vn_soa_vid(slot, fpos), arr_nid);
}

// McCarthy read-over-write reduction: select(store(a, wi, wv), idx) == ite(idx == wi, wv, select(a, idx))
recursive fn vn_mk_select(ctx: VnCtx&, arr_nid: u32, idx_nid: u32, est: i32) -> u32 {
    if arr_nid == NO_ID { return NO_ID; }
    let an = ctx.nodes[arr_nid as i64];
    if an.kind == VN_ARR && an.a == VN_MAP_EMPTY_DOM { return vn_mk_bool(ctx, false); }
    if an.kind == VN_ARR && an.a == VN_SPEC_ZERO_ARR { return vn_mk_int(ctx, i128_zero()); }
    if an.kind == VN_STORE {
        if idx_nid == an.b { return an.c; }
        let ok_i, iv = vn_const_int(ctx, idx_nid);
        let ok_w, wv = vn_const_int(ctx, an.b);
        if ok_i && ok_w {
            if i128_eq(iv, wv) { return an.c; }
            return vn_mk_select(ctx, an.a, idx_nid, est);
        }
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
    if name.len == 8 && name[0] == 'r' && name[1] == 'e' && name[2] == 's' && name[3] == 'u' &&
       name[4] == 'l' && name[5] == 't' && name[6] == '_' && name[7] >= '0' && name[7] <= '7' &&
       ctx.result_vn != NO_ID && ctx.result_vn < ctx.nodes.len && ctx.nodes[ctx.result_vn as i64].kind == VN_STRUCT {
        let rsv = ctx.svals[ctx.nodes[ctx.result_vn as i64].a as i64];
        let ri = (name[7] - '0') as u32;
        if (rsv.st_id & VN_TUPLE_TAG_BASE) != 0 && ri < rsv.f_len {
            return ctx.sval_fields[(rsv.f_off + ri) as i64];
        }
    }
    let f = g_ast_fns[ctx.fn_id as i64];
    var pi: u32 = 0;
    while pi < f.params_len && pi < ctx.param_vns.len {
        if ast_span_eq_str(g_ast_params[(f.params_off + pi) as i64].name, name) {
            if ctx.in_old && pi < ctx.call_old_vns.len && ctx.call_old_vns[pi as i64] != NO_ID {
                return ctx.call_old_vns[pi as i64];
            }
            if !ctx.in_old && ctx.call_old_vns.len == 0 && ctx.sp_id != NO_ID && ctx.sp_id < g_tc_specs.len {
                let sp = g_tc_specs[ctx.sp_id as i64];
                if pi < sp.params_len {
                    let pv = g_tc_var_ids[(sp.params_off + pi) as i64];
                    var bi = ctx.binds.len;
                    while bi > 0 {
                        bi -= 1;
                        if ctx.binds[bi].vid == pv { return ctx.binds[bi].vn_id; }
                    }
                }
            }
            return ctx.param_vns[pi as i64];
        }
        pi += 1;
    }
    return NO_ID;
}

fn vn_ident_slice_root(ctx: VnCtx&, nid: u32) -> i32 {
    if nid == NO_ID || nid >= g_ast_nodes.len { return -1; }
    var cur = nid;
    let cn0 = g_ast_nodes[cur as i64];
    if cn0.kind == NK_SLICEEXPR && cn0.b == NO_ID && cn0.c == NO_ID { cur = cn0.a; }
    if cur == NO_ID || cur >= g_ast_nodes.len { return -1; }
    let n = g_ast_nodes[cur as i64];
    if n.kind != NK_IDENT { return -1; }
    if !ctx.in_spec && cur < g_tc_nsym.len && g_tc_nsym[cur as i64] != NO_ID {
        let vid = g_tc_nsym[cur as i64];
        var li = ctx.local_arr_vids.len;
        while li > 0 {
            li -= 1;
            if ctx.local_arr_vids[li] == vid { return ctx.local_arr_spis[li]; }
        }
        if ctx.sp_id != NO_ID {
            let sp = g_tc_specs[ctx.sp_id as i64];
            var pi: u32 = 0;
            while pi < sp.params_len && pi < ctx.param_spis.len {
                if g_tc_var_ids[(sp.params_off + pi) as i64] == vid {
                    return ctx.param_spis[pi as i64];
                }
                pi += 1;
            }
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

// Resolve destination type of an `NK_ASCAST`, falling back to its parsed AST
// target type `n.b` for unspecialized `requires`/`ensures` contract expressions.
fn vn_cast_dst_ty(nid: u32) -> u32 {
    let t = vn_node_ty(nid);
    if t != NO_ID { return t; }
    if nid != NO_ID && nid < g_ast_nodes.len && g_ast_nodes[nid as i64].kind == NK_ASCAST {
        let b = g_ast_nodes[nid as i64].b;
        if b != NO_ID && b < g_ast_types.len { return b; }
    }
    return NO_ID;
}

// Resolve expression type inside unspecialized contract ASTs (`requires`/`ensures`)
// where `g_tc_nty[nid]` is `NO_ID`; returns `NO_ID` (fail-closed) when unknown.
recursive fn vn_spec_expr_ty(fn_id: u32, sp_id: u32, nid: u32) -> u32 {
    let t = vn_node_ty(nid);
    if t != NO_ID { return vn_unwrap_ref(t); }
    if nid == NO_ID || nid >= g_ast_nodes.len { return NO_ID; }
    let n = g_ast_nodes[nid as i64];
    if n.kind == NK_ASCAST { return vn_unwrap_ref(vn_cast_dst_ty(nid)); }
    if n.kind == NK_IDENT {
        let nm = ast_str(n.text);
        if sp_id != NO_ID && sp_id < g_tc_specs.len {
            let sp = g_tc_specs[sp_id as i64];
            if sh_bytes_eq(nm, "result") && sp.rets_len == 1 {
                return vn_unwrap_ref(g_tc_type_ids[sp.rets_off as i64]);
            }
            if nm.len == 8 && nm[0] == 'r' && nm[1] == 'e' && nm[2] == 's' && nm[3] == 'u' &&
               nm[4] == 'l' && nm[5] == 't' && nm[6] == '_' && nm[7] >= '0' && nm[7] <= '7' {
                let ri = (nm[7] - '0') as u32;
                if ri < sp.rets_len { return vn_unwrap_ref(g_tc_type_ids[(sp.rets_off + ri) as i64]); }
            }
            if fn_id != NO_ID && fn_id < g_ast_fns.len {
                let f = g_ast_fns[fn_id as i64];
                var pi: u32 = 0;
                while pi < f.params_len && pi < sp.params_len {
                    if ast_span_eq_str(g_ast_params[(f.params_off + pi) as i64].name, nm) {
                        let pv = g_tc_var_ids[(sp.params_off + pi) as i64];
                        if pv != NO_ID && pv < g_tc_vars.len {
                            return vn_unwrap_ref(g_tc_vars[pv as i64].type_id);
                        }
                    }
                    pi += 1;
                }
            }
        }
        if nid < g_tc_nsym.len && g_tc_nsym[nid as i64] != NO_ID {
            let vid = g_tc_nsym[nid as i64];
            if vid < g_tc_vars.len { return vn_unwrap_ref(g_tc_vars[vid as i64].type_id); }
        }
    }
    // Contracts can retain untyped operator nodes after specialization.
    if n.kind == NK_UNARY && n.op == TK_BITNOT ||
       n.kind == NK_BINARY && (n.op == TK_BITAND || n.op == TK_BITOR || n.op == TK_XOR ||
                               n.op == TK_SHL || n.op == TK_SHR) {
           return vn_spec_expr_ty(fn_id, sp_id, n.a);
       }
    if n.kind == NK_DOT && ast_span_eq_str(n.text, "len") {
        return g_tc_prim_ints[IS_I64 as i64];
    }
    if n.kind == NK_INTLIT {
        return g_tc_prim_ints[(if (n.flags & NF_FLAG0) != 0 { IS_U64 } else { IS_I64 }) as i64];
    }
    if n.kind == NK_FLTLIT {
        return g_tc_prim_f64;
    }
    if n.kind == NK_CALL && n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_IDENT &&
       ast_span_eq_str(g_ast_nodes[n.a as i64].text, "old") {
        let cd = g_ast_calls[n.b as i64];
        if cd.args_len == 1 {
            return vn_spec_expr_ty(fn_id, sp_id, g_ast_node_ids[cd.args_off as i64]);
        }
    }
    return NO_ID;
}

// Formally verified sign rule for C/K truncating-toward-zero integer division:
// `a_sign` in {-1 (a<=0), 0 (unknown), 1 (a>=0)}, `b_sign` in {-1 (b<0), 1 (b>0)}.
// Returns +1 when `a / b >= 0`, -1 when `a / b <= 0`, 0 when unknown.
pure fn vn_trunc_div_quot_sign(a_sign: i64, b_sign: i64) -> i64
    requires valid_a: -1 <= a_sign && a_sign <= 1
    requires nonzero_b: b_sign == -1 || b_sign == 1
    ensures in_range: -1 <= result && result <= 1
    ensures matches_product: result == a_sign * b_sign
{
    if a_sign == 0 { return 0; }
    if (a_sign > 0 && b_sign > 0) || (a_sign < 0 && b_sign < 0) { return 1; }
    return -1;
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

fn vn_resolve_callee_spec(call_nid: u32) -> u32 {
    if call_nid == NO_ID || call_nid >= g_ast_nodes.len { return NO_ID; }
    if call_nid < g_tc_naux.len && g_tc_naux[call_nid as i64] != NO_ID {
        let cidx = g_tc_naux[call_nid as i64];
        if cidx < g_tc_calls.len {
            let sp_id = g_tc_calls[cidx as i64].spec_id;
            if sp_id != NO_ID && sp_id < g_tc_specs.len { return sp_id; }
        }
    }
    return NO_ID;
}

fn vn_fixed_arr_info(tid: u32) -> bool, u32, i64 {
    let ut = vn_unwrap_ref(tid);
    if ut == NO_ID || ut >= g_ast_types.len { return false, NO_ID, 0; }
    let t = g_ast_types[ut as i64];
    if t.kind != TY_ARRAY || t.akind != AK_FIXED || t.sub == NO_ID || t.sub >= g_ast_types.len {
        return false, NO_ID, 0;
    }
    let sz = if t.detail_id < g_tc_ty_size.len { g_tc_ty_size[t.detail_id as i64] } else { -1 };
    if sz <= 0 { return false, NO_ID, 0; }
    let ek = g_ast_types[t.sub as i64].kind;
    if ek != TY_INT && ek != TY_BOOL { return false, NO_ID, 0; }
    return true, t.sub, sz;
}

fn vn_arr_cap(tid: u32) -> i64 {
    let ut = vn_unwrap_ref(tid);
    if ut == NO_ID || ut >= g_ast_types.len { return 0; }
    let t = g_ast_types[ut as i64];
    if t.kind != TY_ARRAY { return 0; }
    if t.akind == AK_FIXED || t.akind == AK_LIMITED {
        let sz = if t.detail_id < g_tc_ty_size.len { g_tc_ty_size[t.detail_id as i64] } else { -1 };
        return if sz > 0 { sz } else { 0 };
    }
    if t.akind == AK_GROW || t.akind == AK_GROWSHRINK { return -1; }
    return 0;
}

fn vn_fixed_arr_expr_info(fn_id: u32, sp_id: u32, nid: u32) -> bool, u32, i64 {
    let ok0, et0, sz0 = vn_fixed_arr_info(vn_node_ty(nid));
    if ok0 { return true, et0, sz0; }
    if nid == NO_ID || nid >= g_ast_nodes.len { return false, NO_ID, 0; }
    let n = g_ast_nodes[nid as i64];
    if n.kind == NK_DOT && n.a != NO_ID && n.a < g_ast_nodes.len {
        var base_ty = vn_node_ty(n.a);
        if base_ty == NO_ID && g_ast_nodes[n.a as i64].kind == NK_IDENT {
            if n.a < g_tc_nsym.len && g_tc_nsym[n.a as i64] != NO_ID {
                base_ty = g_tc_vars[g_tc_nsym[n.a as i64] as i64].type_id;
            } else if fn_id != NO_ID && fn_id < g_ast_fns.len && sp_id != NO_ID && sp_id < g_tc_specs.len {
                let f = g_ast_fns[fn_id as i64];
                let sp = g_tc_specs[sp_id as i64];
                var pi: u32 = 0;
                while pi < f.params_len && pi < sp.params_len {
                    if ast_span_eq(g_ast_params[(f.params_off + pi) as i64].name, g_ast_nodes[n.a as i64].text) {
                        base_ty = g_tc_vars[g_tc_var_ids[(sp.params_off + pi) as i64] as i64].type_id;
                        break;
                    }
                    pi += 1;
                }
            }
        }
        let ok_st, st_id = vn_is_scalar_struct(base_ty);
        if ok_st {
            let st = g_ast_structs[st_id as i64];
            var fi: u32 = 0;
            while fi < st.fields_len {
                let fl = g_ast_fields[(st.fields_off + fi) as i64];
                if !fl.is_pad && ast_span_eq(fl.name, n.text) {
                    return vn_fixed_arr_info(fl.type_id);
                }
                fi += 1;
            }
        }
    }
    return false, NO_ID, 0;
}

fn vn_is_flat_scalar_struct(tid: u32) -> bool, u32 {
    let bt = vn_unwrap_ref(tid);
    if bt == NO_ID || bt >= g_ast_types.len { return false, NO_ID; }
    let t = g_ast_types[bt as i64];
    if t.kind != TY_STRUCT || t.sub == NO_ID || t.sub >= g_ast_structs.len { return false, NO_ID; }
    let st = g_ast_structs[t.sub as i64];
    if st.fields_len == 0 || st.fields_len > 8 { return false, NO_ID; }
    var cnt: u32 = 0;
    var i:   u32 = 0;
    while i < st.fields_len {
        let fl = g_ast_fields[(st.fields_off + i) as i64];
        if !fl.is_pad {
            if fl.type_id == NO_ID || fl.type_id >= g_ast_types.len { return false, NO_ID; }
            let fk = g_ast_types[fl.type_id as i64].kind;
            let ok_fe, _ = vn_is_fieldless_enum(fl.type_id);
            if fk != TY_INT && fk != TY_BOOL && fk != TY_FLT && !ok_fe { return false, NO_ID; }
            cnt += 1;
        }
        i += 1;
    }
    if cnt == 0 { return false, NO_ID; }
    return true, t.sub;
}

fn vn_is_array_elem_ok(et: u32) -> bool {
    if et == NO_ID || et >= g_ast_types.len { return false; }
    let ek = g_ast_types[et as i64].kind;
    if ek == TY_INT || ek == TY_BOOL { return true; }
    let ok_fs, _ = vn_is_flat_scalar_struct(et);
    return ok_fs;
}

fn vn_is_array_like(tid: u32) -> bool, u32, i64 {
    let ut = vn_unwrap_ref(tid);
    if ut == NO_ID || ut >= g_ast_types.len { return false, NO_ID, 0; }
    let t = g_ast_types[ut as i64];
    if t.kind == TY_SLICE && vn_is_array_elem_ok(t.sub) { return true, t.sub, -1; }
    if t.kind == TY_ARRAY && (t.akind == AK_GROW || t.akind == AK_GROWSHRINK) && vn_is_array_elem_ok(t.sub) {
        return true, t.sub, -2;
    }
    if t.kind == TY_ARRAY && t.akind == AK_LIMITED && vn_is_array_elem_ok(t.sub) {
        let sz = if t.detail_id < g_tc_ty_size.len { g_tc_ty_size[t.detail_id as i64] } else { -1 };
        if sz > 0 { return true, t.sub, -3; }
    }
    if t.kind == TY_ARRAY && t.akind == AK_FIXED && vn_is_array_elem_ok(t.sub) {
        let sz = if t.detail_id < g_tc_ty_size.len { g_tc_ty_size[t.detail_id as i64] } else { -1 };
        if sz > 0 { return true, t.sub, sz; }
    }
    return false, NO_ID, 0;
}

// Parse builtin container calls (`push`, `pop`, `pop_n`, `clear`, `cap`) in method or free-call form.
fn vn_container_call_info(nid: u32) -> i8, u32, u32 {
    if nid == NO_ID || nid >= g_ast_nodes.len { return B_NONE, NO_ID, NO_ID; }
    let n = g_ast_nodes[nid as i64];
    if n.kind != NK_CALL || n.b >= g_ast_calls.len { return B_NONE, NO_ID, NO_ID; }
    let cd = g_ast_calls[n.b as i64];
    var bi: i8 = if nid < g_tc_nbi.len { g_tc_nbi[nid as i64] } else { B_NONE };
    let is_dot = n.a != NO_ID && n.a < g_ast_nodes.len && g_ast_nodes[n.a as i64].kind == NK_DOT &&
                 (g_ast_nodes[n.a as i64].flags & NF_FLAG0) == 0;
    if bi == B_NONE && n.a != NO_ID && n.a < g_ast_nodes.len {
        let nm = ast_str(g_ast_nodes[n.a as i64].text);
        if sh_bytes_eq(nm, "push") { bi = B_PUSH; }
        else if sh_bytes_eq(nm, "pop") { bi = B_POP; }
        else if sh_bytes_eq(nm, "pop_n") { bi = B_POP_N; }
        else if sh_bytes_eq(nm, "clear") { bi = B_CLEAR; }
        else if sh_bytes_eq(nm, "cap") { bi = B_CAP; }
    }
    if bi != B_PUSH && bi != B_POP && bi != B_POP_N && bi != B_CLEAR && bi != B_CAP {
        return B_NONE, NO_ID, NO_ID;
    }
    if is_dot {
        let recv = g_ast_nodes[n.a as i64].a;
        let arg = if cd.args_len >= 1 { g_ast_node_ids[cd.args_off as i64] } else { NO_ID };
        return bi, recv, arg;
    }
    let recv = if cd.args_len >= 1 { g_ast_node_ids[cd.args_off as i64] } else { NO_ID };
    let arg = if cd.args_len >= 2 { g_ast_node_ids[(cd.args_off + 1) as i64] } else { NO_ID };
    return bi, recv, arg;
}

// Evaluate a constant AST initializer expression (literals, unary/binary arithmetic, and const refs).
recursive fn vn_eval_const_ast(nid: u32, depth: i32) -> bool, bool, I128 {
    if nid == NO_ID || nid >= g_ast_nodes.len || depth > 8 { return false, false, i128_zero(); }
    let n = g_ast_nodes[nid as i64];
    if n.kind == NK_INTLIT {
        let v = g_ast_i64s[n.a as i64];
        if (n.flags & NF_FLAG0) != 0 { return true, false, i128_from_u64(v as u64); }
        return true, false, i128_from_i64(v);
    }
    if n.kind == NK_BOOLLIT {
        return true, true, if (n.flags & NF_FLAG0) != 0 { i128_one() } else { i128_zero() };
    }
    if n.kind == NK_UNARY {
        let ok, is_b, v = vn_eval_const_ast(n.a, depth + 1);
        if !ok { return false, false, i128_zero(); }
        if n.op == TK_MINUS && !is_b { return true, false, i128_neg(v); }
        if n.op == TK_NOT && is_b { return true, true, if i128_is_zero(v) { i128_one() } else { i128_zero() }; }
        return false, false, i128_zero();
    }
    if n.kind == NK_BINARY {
        let ok1, b1, v1 = vn_eval_const_ast(n.a, depth + 1);
        let ok2, b2, v2 = vn_eval_const_ast(n.b, depth + 1);
        if !ok1 || !ok2 || b1 || b2 { return false, false, i128_zero(); }
        if n.op == TK_PLUS { let ok_r, r = i128_add(v1, v2); return ok_r, false, r; }
        if n.op == TK_MINUS { let ok_r, r = i128_sub(v1, v2); return ok_r, false, r; }
        if n.op == TK_MUL { let ok_r, r = i128_mul(v1, v2); return ok_r, false, r; }
        if n.op == TK_DIV { let ok_r, r = i128_div_trunc(v1, v2); return ok_r, false, r; }
        if n.op == TK_MOD { let ok_r, r = i128_mod_euclid(v1, v2); return ok_r, false, r; }
        return false, false, i128_zero();
    }
    if n.kind == NK_IDENT {
        let vid = if nid < g_tc_nsym.len { g_tc_nsym[nid as i64] } else { NO_ID };
        return vn_lookup_const_global_rec(vid, n.text, depth + 1);
    }
    return false, false, i128_zero();
}

// O(1) index of module-level immutable `const` declarations & `VF_CONSTLIT` globals.
var g_vn_cg_epoch:     u32       = 0;
var g_vn_cg_ntop:      i64       = -1;
var g_vn_cg_nvars:     i64       = -1;
var g_vn_cg_vid_init:  u32[>..<] = [];
var g_vn_cg_decls:     u32[>..<] = [];
var g_vn_cg_fhead:     i32[>..<] = [];
var g_vn_cg_fnext:     i32[>..<] = [];
var g_vn_cg_cglob_vid: u32[>..<] = [];
var g_vn_cg_ht_head:   i32[>..<] = [];
var g_vn_cg_ht_next:   i32[>..<] = [];
var g_vn_cg_ht_mask:   u32       = 0;

pure fn vn_const_hash_slot(h: u32, mask: u32) -> u32
    requires mask > 0 && mask <= 0x1000000
    ensures in_range: result <= mask
{
    let m: u32 = h & mask;
    ghost {
        prove((h & mask) <= mask) by(bit_vector);
    }
    return m;
}

fn vn_const_name_hash(s: const u8[:]) -> u32 {
    var h: u32 = 2166136261;
    var i: i64 = 0;
    while i < s.len {
        h = (h ^ s[i]) * 16777619;
        i += 1;
    }
    return h;
}

fn vn_ensure_const_cache() {
    if g_vn_cg_epoch == g_ast_epoch && g_vn_cg_ntop == g_ast_topdecls.len && g_vn_cg_nvars == g_tc_vars.len {
        return;
    }
    g_vn_cg_epoch = g_ast_epoch;
    g_vn_cg_ntop = g_ast_topdecls.len;
    g_vn_cg_nvars = g_tc_vars.len;
    g_vn_cg_vid_init.clear();
    g_vn_cg_vid_init.resize(g_tc_vars.len, NO_ID);
    g_vn_cg_decls.clear();
    g_vn_cg_fhead.clear();
    g_vn_cg_fhead.resize(g_prog_files.len, -1);
    g_vn_cg_fnext.clear();
    g_vn_cg_cglob_vid.clear();

    var ti: i64 = 0;
    while ti < g_ast_topdecls.len {
        let dnid = g_ast_topdecls[ti];
        let dn = g_ast_nodes[dnid as i64];
        if dn.kind == NK_VARDECL && (dn.flags & NF_FLAG3) != 0 && (dn.flags & NF_FLAG1) == 0 {
            let vd = g_ast_vardecls[dn.b as i64];
            if vd.names_len > 0 && vd.inits_len > 0 {
                let dvid = if dnid < g_tc_nsym.len { g_tc_nsym[dnid as i64] } else { NO_ID };
                if dvid != NO_ID && dvid < g_vn_cg_vid_init.len && g_vn_cg_vid_init[dvid as i64] == NO_ID {
                    g_vn_cg_vid_init[dvid as i64] = g_ast_node_ids[vd.inits_off as i64];
                }
                g_vn_cg_decls.push(dnid);
                g_vn_cg_fnext.push(-1);
            }
        }
        ti += 1;
    }
    // Link per-file chains in reverse so traversal matches ascending g_ast_topdecls order.
    var di = g_vn_cg_decls.len;
    while di > 0 {
        di -= 1;
        let dn = g_ast_nodes[g_vn_cg_decls[di] as i64];
        if dn.fileidx >= 0 && dn.fileidx < g_vn_cg_fhead.len {
            g_vn_cg_fnext[di] = g_vn_cg_fhead[dn.fileidx as i64];
            g_vn_cg_fhead[dn.fileidx as i64] = di as i32;
        }
    }

    var gi: i64 = 0;
    while gi < g_tc_vars.len {
        let v = g_tc_vars[gi];
        if v.owner_spec == NO_ID && (v.flags & VF_CONSTLIT) != 0 && (v.flags & VF_CONSTFLT) == 0 && v.name.len > 0 {
            g_vn_cg_cglob_vid.push(gi as u32);
        }
        gi += 1;
    }
    var cap: u32 = 64;
    let need = (g_vn_cg_cglob_vid.len as u32) * 2;
    while cap < need && cap < 0x1000000 { cap = cap * 2; }
    g_vn_cg_ht_mask = cap - 1;
    g_vn_cg_ht_head.clear();
    g_vn_cg_ht_head.resize(cap as i64, -1);
    g_vn_cg_ht_next.clear();
    g_vn_cg_ht_next.resize(g_vn_cg_cglob_vid.len, -1);
    var ci = g_vn_cg_cglob_vid.len;
    while ci > 0 {
        ci -= 1;
        let nm = ast_str(g_tc_vars[g_vn_cg_cglob_vid[ci] as i64].name);
        let slot = vn_const_hash_slot(vn_const_name_hash(nm), g_vn_cg_ht_mask) as i64;
        g_vn_cg_ht_next[ci] = g_vn_cg_ht_head[slot];
        g_vn_cg_ht_head[slot] = ci as i32;
    }
}

// Resolve module-level immutable `const`/`let` integer/bool declarations by VarId or name.
recursive fn vn_lookup_const_global_rec(vid: u32, name: AstSpan, depth: i32) -> bool, bool, I128 {
    if depth > 8 { return false, false, i128_zero(); }
    if vid != NO_ID && vid < g_tc_vars.len {
        let v = g_tc_vars[vid as i64];
        if (v.flags & VF_CONSTLIT) != 0 && (v.flags & VF_CONSTFLT) == 0 {
            let is_b = v.type_id != NO_ID && v.type_id < g_ast_types.len && g_ast_types[v.type_id as i64].kind == TY_BOOL;
            let iv = if (v.flags & VF_CONSTUNS) != 0 { i128_from_u64(v.const_val as u64) } else { i128_from_i64(v.const_val) };
            return true, is_b, iv;
        }
        // Only module-level variables (`owner_spec == NO_ID`) can resolve to top-level `const` declarations.
        if v.owner_spec != NO_ID { return false, false, i128_zero(); }
        vn_ensure_const_cache();
        let direct_init = g_vn_cg_vid_init[vid as i64];
        if direct_init != NO_ID {
            return vn_eval_const_ast(direct_init, depth + 1);
        }
        if v.fileidx >= 0 && v.fileidx < g_vn_cg_fhead.len {
            var cur = g_vn_cg_fhead[v.fileidx as i64];
            while cur >= 0 {
                let dnid = g_vn_cg_decls[cur as i64];
                let dn = g_ast_nodes[dnid as i64];
                let vd = g_ast_vardecls[dn.b as i64];
                if dn.line == v.line || ast_span_eq(g_ast_spans[vd.names_off as i64], name) {
                    return vn_eval_const_ast(g_ast_node_ids[vd.inits_off as i64], depth + 1);
                }
                cur = g_vn_cg_fnext[cur as i64];
            }
        }
        return false, false, i128_zero();
    }
    vn_ensure_const_cache();
    if name.len > 0 && g_vn_cg_ht_mask > 0 {
        let slot = vn_const_hash_slot(vn_const_name_hash(ast_str(name)), g_vn_cg_ht_mask) as i64;
        var cur = g_vn_cg_ht_head[slot];
        while cur >= 0 {
            let v = g_tc_vars[g_vn_cg_cglob_vid[cur as i64] as i64];
            if ast_span_eq(v.name, name) {
                let is_b = v.type_id != NO_ID && v.type_id < g_ast_types.len && g_ast_types[v.type_id as i64].kind == TY_BOOL;
                let iv = if (v.flags & VF_CONSTUNS) != 0 { i128_from_u64(v.const_val as u64) } else { i128_from_i64(v.const_val) };
                return true, is_b, iv;
            }
            cur = g_vn_cg_ht_next[cur as i64];
        }
    }
    // Fallback for unresolved AST name references.
    if name.len > 0 {
        var di: i64 = 0;
        while di < g_vn_cg_decls.len {
            let dn = g_ast_nodes[g_vn_cg_decls[di] as i64];
            let vd = g_ast_vardecls[dn.b as i64];
            if ast_span_eq(g_ast_spans[vd.names_off as i64], name) {
                return vn_eval_const_ast(g_ast_node_ids[vd.inits_off as i64], depth + 1);
            }
            di += 1;
        }
    }
    return false, false, i128_zero();
}

fn vn_lookup_const_global(vid: u32, name: AstSpan) -> bool, bool, I128 {
    return vn_lookup_const_global_rec(vid, name, 0);
}

// ============================================================================
// V13 (S-019): Fail-Closed Mutable Parameter Aliasing & Call-Site `distinct`
// ============================================================================

fn vn_root_ident_var(nid: u32) -> u32 {
    var cur = nid;
    var depth: i32 = 0;
    while cur != NO_ID && cur < g_ast_nodes.len && depth < 16 {
        let n = g_ast_nodes[cur as i64];
        if n.kind == NK_IDENT {
            return if cur < g_tc_nsym.len { g_tc_nsym[cur as i64] } else { NO_ID };
        }
        if n.kind == NK_SLICEEXPR || n.kind == NK_UNARY || n.kind == NK_DOT || n.kind == NK_INDEX {
            cur = n.a;
            depth += 1;
            continue;
        }
        break;
    }
    return NO_ID;
}

recursive fn vn_expr_has_distinct(nid: u32, na: const u8[:], nb: const u8[:]) -> bool {
    if nid == NO_ID || nid >= g_ast_nodes.len { return false; }
    let n = g_ast_nodes[nid as i64];
    if n.kind == NK_BINARY && n.op == TK_ANDAND {
        return vn_expr_has_distinct(n.a, na, nb) || vn_expr_has_distinct(n.b, na, nb);
    }
    if n.kind == NK_CALL && n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_IDENT &&
       ast_span_eq_str(g_ast_nodes[n.a as i64].text, "distinct") {
        let cd = g_ast_calls[n.b as i64];
        if cd.args_len == 2 {
            let a0 = g_ast_node_ids[cd.args_off as i64];
            let a1 = g_ast_node_ids[(cd.args_off + 1) as i64];
            if g_ast_nodes[a0 as i64].kind == NK_IDENT && g_ast_nodes[a1 as i64].kind == NK_IDENT {
                let s0 = ast_str(g_ast_nodes[a0 as i64].text);
                let s1 = ast_str(g_ast_nodes[a1 as i64].text);
                return (sh_bytes_eq(s0, na) && sh_bytes_eq(s1, nb)) || (sh_bytes_eq(s0, nb) && sh_bytes_eq(s1, na));
            }
        }
    }
    return false;
}

fn vn_fn_has_distinct(fn_id: u32, pi: u32, pj: u32) -> bool {
    if fn_id == NO_ID || fn_id >= g_ast_fns.len || pi == pj { return false; }
    let f = g_ast_fns[fn_id as i64];
    if pi >= f.params_len || pj >= f.params_len { return false; }
    let na = ast_str(g_ast_params[(f.params_off + pi) as i64].name);
    let nb = ast_str(g_ast_params[(f.params_off + pj) as i64].name);
    var ci: u32 = 0;
    while ci < f.contracts_len {
        let ct = g_ast_contracts[(f.contracts_off + ci) as i64];
        if !ct.is_ensures && vn_expr_has_distinct(ct.expr, na, nb) { return true; }
        ci += 1;
    }
    return false;
}

fn vn_is_aliasable_param(tid: u32) -> bool {
    if tid == NO_ID || tid >= g_ast_types.len { return false; }
    let t = g_ast_types[tid as i64];
    if t.kind == TY_REF && (t.flags & TYF_OPTIONAL) == 0 { return true; }
    let ok_a, _, _ = vn_is_array_like(tid);
    return ok_a;
}

fn vn_leaf_val_ty(tid: u32) -> u32 {
    let ok_a, et, _ = vn_is_array_like(tid);
    if ok_a { return et; }
    return vn_unwrap_ref(tid);
}

fn vn_val_ty_eq(t1: u32, t2: u32) -> bool {
    if t1 == NO_ID || t2 == NO_ID || t1 >= g_ast_types.len || t2 >= g_ast_types.len { return false; }
    if t1 == t2 { return true; }
    let a = g_ast_types[t1 as i64];
    let b = g_ast_types[t2 as i64];
    if a.kind != b.kind { return false; }
    if a.kind == TY_INT { return a.storage == b.storage; }
    if a.kind == TY_BOOL { return true; }
    if a.kind == TY_STRUCT || a.kind == TY_ENUM { return a.detail_id == b.detail_id; }
    return false;
}

fn vn_struct_contains_ty(st_ty: u32, target: u32) -> bool {
    let ok_st, st_id = vn_is_scalar_struct(st_ty);
    if !ok_st { return false; }
    let st = g_ast_structs[st_id as i64];
    var fi: u32 = 0;
    while fi < st.fields_len {
        let fl = g_ast_fields[(st.fields_off + fi) as i64];
        if !fl.is_pad && vn_val_ty_eq(fl.type_id, target) { return true; }
        fi += 1;
    }
    return false;
}

fn vn_params_may_alias(t1: u32, t2: u32) -> bool {
    if !vn_is_aliasable_param(t1) || !vn_is_aliasable_param(t2) { return false; }
    let v1 = vn_leaf_val_ty(t1);
    let v2 = vn_leaf_val_ty(t2);
    if vn_val_ty_eq(v1, v2) { return true; }
    if vn_struct_contains_ty(v1, v2) || vn_struct_contains_ty(v2, v1) { return true; }
    return false;
}

// Fail closed if any mutated reference/slice/fixed-array parameter can alias another
// reference/slice/fixed-array parameter without an explicit `requires distinct(a, b)`.
fn vn_check_param_aliasing(fn_id: u32, sp_id: u32, mods: const u32[:],
                           syn_slice_base: u32, fail_out: u8[>..]&) -> bool {
    let f = g_ast_fns[fn_id as i64];
    let sp = g_tc_specs[sp_id as i64];
    var pi: u32 = 0;
    while pi < sp.params_len && pi < f.params_len {
        let pv = g_tc_var_ids[(sp.params_off + pi) as i64];
        let pt = g_tc_vars[pv as i64].type_id;
        var is_mutated = false;
        var mi: i64 = 0;
        while mi < mods.len {
            let mv = mods[mi];
            if mv == pv || mv == (syn_slice_base | pi) || mv == (VN_SYN_LEN_BASE | pi) ||
               ((mv & 0xF0000000) == VN_SYN_SOA_BASE && ((mv & 0x0FFFFFFF) >> 4) == pi) {
                is_mutated = true; break;
            }
            mi += 1;
        }
        if is_mutated && vn_is_aliasable_param(pt) {
            var pj: u32 = 0;
            while pj < sp.params_len && pj < f.params_len {
                if pj != pi {
                    let qv = g_tc_var_ids[(sp.params_off + pj) as i64];
                    let qt = g_tc_vars[qv as i64].type_id;
                    if vn_params_may_alias(pt, qt) && !vn_fn_has_distinct(fn_id, pi, pj) {
                        fail_out.append("potential aliasing between mutated parameter '");
                        fail_out.append(ast_str(g_ast_params[(f.params_off + pi) as i64].name));
                        fail_out.append("' and parameter '");
                        fail_out.append(ast_str(g_ast_params[(f.params_off + pj) as i64].name));
                        fail_out.append("' (add 'requires distinct(");
                        fail_out.append(ast_str(g_ast_params[(f.params_off + pi) as i64].name));
                        fail_out.append(", ");
                        fail_out.append(ast_str(g_ast_params[(f.params_off + pj) as i64].name));
                        fail_out.append(")')");
                        return false;
                    }
                }
                pj += 1;
            }
        }
        pi += 1;
    }
    return true;
}

// Verify callee `requires distinct(pa, pb)` against caller arguments `arg_nids`.
fn vn_check_call_distinct(root_fn: u32, root_sp: u32, callee_fn: u32,
                          arg_nids: const u32[:], pa_nid: u32, pb_nid: u32) -> bool {
    if pa_nid == NO_ID || pb_nid == NO_ID || pa_nid >= g_ast_nodes.len || pb_nid >= g_ast_nodes.len { return false; }
    if g_ast_nodes[pa_nid as i64].kind != NK_IDENT || g_ast_nodes[pb_nid as i64].kind != NK_IDENT { return false; }
    let cf = g_ast_fns[callee_fn as i64];
    let na = ast_str(g_ast_nodes[pa_nid as i64].text);
    let nb = ast_str(g_ast_nodes[pb_nid as i64].text);
    var ia: i64 = -1;
    var ib: i64 = -1;
    var pi: u32 = 0;
    while pi < cf.params_len {
        let pn = ast_str(g_ast_params[(cf.params_off + pi) as i64].name);
        if sh_bytes_eq(pn, na) { ia = pi; }
        if sh_bytes_eq(pn, nb) { ib = pi; }
        pi += 1;
    }
    if ia < 0 || ib < 0 || ia >= arg_nids.len || ib >= arg_nids.len { return false; }
    let ra = vn_root_ident_var(arg_nids[ia]);
    let rb = vn_root_ident_var(arg_nids[ib]);
    if ra == NO_ID || rb == NO_ID || ra == rb { return false; }
    let fa = g_tc_vars[ra as i64].flags;
    let fb = g_tc_vars[rb as i64].flags;
    let ca = (fa & VF_ISPARAM) == 0 && !tc_is_ref_or_slice(g_tc_vars[ra as i64].type_id);
    let cb = (fb & VF_ISPARAM) == 0 && !tc_is_ref_or_slice(g_tc_vars[rb as i64].type_id);
    if ca && cb { return true; }
    if (ca && (fb & VF_ISPARAM) != 0) || (cb && (fa & VF_ISPARAM) != 0) { return true; }
    if (fa & VF_ISPARAM) != 0 && (fb & VF_ISPARAM) != 0 && root_sp != NO_ID && root_sp < g_tc_specs.len {
        let rsp = g_tc_specs[root_sp as i64];
        var cpa: i64 = -1;
        var cpb: i64 = -1;
        var rpi: u32 = 0;
        while rpi < rsp.params_len {
            let rpv = g_tc_var_ids[(rsp.params_off + rpi) as i64];
            if rpv == ra { cpa = rpi; }
            if rpv == rb { cpb = rpi; }
            rpi += 1;
        }
        if cpa >= 0 && cpb >= 0 && cpa != cpb {
            return vn_fn_has_distinct(root_fn, cpa as u32, cpb as u32);
        }
    }
    return false;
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
    if n.kind == NK_CALL && n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_DOT {
        let cn = ast_str(g_ast_nodes[n.a as i64].text);
        var fi: i64 = 0;
        while fi < g_ast_fns.len {
            let f = g_ast_fns[fi];
            if f.body != NO_ID && (f.flags & FNF_EXTERN) == 0 && ast_span_eq_str(f.name, cn) {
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

// Direct call-graph reachability check for sound mutual-recursion cycle detection (S-016).
recursive fn vn_collect_direct_callees(nid: u32, out: u32[>..]&) {
    if nid == NO_ID || nid >= g_ast_nodes.len { return; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_CALL {
        let cfid = vn_resolve_callee_fn(nid);
        if cfid != NO_ID {
            var seen = false;
            var i: i64 = 0;
            while i < out.len { if out[i] == cfid { seen = true; break; } i += 1; }
            if !seen { out.push(cfid); }
        }
        let cd = g_ast_calls[n.b as i64];
        var ai: u32 = 0;
        while ai < cd.args_len {
            vn_collect_direct_callees(g_ast_node_ids[(cd.args_off + ai) as i64], out);
            ai += 1;
        }
        return;
    }
    if k == NK_BLOCK {
        var i: u32 = 0;
        while i < n.b { vn_collect_direct_callees(g_ast_node_ids[(n.a + i) as i64], out); i += 1; }
        if n.c != NO_ID { vn_collect_direct_callees(n.c, out); }
        return;
    }
    if k == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        var i: u32 = 0;
        while i < vd.inits_len { vn_collect_direct_callees(g_ast_node_ids[(vd.inits_off + i) as i64], out); i += 1; }
        return;
    }
    if k == NK_RETURN {
        var i: u32 = 0;
        while i < n.b { vn_collect_direct_callees(g_ast_node_ids[(n.a + i) as i64], out); i += 1; }
        return;
    }
    if k == NK_FORLOOP {
        let fd = g_ast_fors[n.b as i64];
        vn_collect_direct_callees(fd.iter, out);
        vn_collect_direct_callees(fd.body, out);
        var ii: u32 = 0;
        while ii < fd.invs_len {
            vn_collect_direct_callees(g_ast_node_ids[(fd.invs_off + ii) as i64], out);
            ii += 1;
        }
        return;
    }
    if k == NK_WHILE {
        vn_collect_direct_callees(n.a, out);
        vn_collect_direct_callees(n.b, out);
        vn_collect_direct_callees(n.c, out);
        let ioff, ilen = ast_while_invs(nid);
        var ii: u32 = 0;
        while ii < ilen {
            vn_collect_direct_callees(g_ast_node_ids[(ioff + ii) as i64], out);
            ii += 1;
        }
        return;
    }
    if k == NK_ARRAYLIT && (n.flags & NF_FLAG1) == 0 {
        if (n.flags & NF_FLAG0) != 0 {
            vn_collect_direct_callees(n.a, out);
        } else {
            var ei: u32 = 0;
            while ei < n.b {
                vn_collect_direct_callees(g_ast_node_ids[(n.a + ei) as i64], out);
                ei += 1;
            }
        }
        return;
    }
    if k == NK_PROVE_BY {
        vn_collect_direct_callees(n.a, out);
        if (n.flags & (NF_FLAG0 | NF_FLAG1)) == 0 {
            vn_collect_direct_callees(n.b, out);
        }
        return;
    }
    if k == NK_MATCHEXPR {
        vn_collect_direct_callees(n.a, out);
        var ai: u32 = 0;
        while ai < n.c { vn_collect_direct_callees(g_ast_arms[(n.b + ai) as i64].body, out); ai += 1; }
        return;
    }
    if k == NK_STRUCTLIT {
        let sl = g_ast_slits[n.b as i64];
        if sl.spread != NO_ID { vn_collect_direct_callees(sl.spread, out); }
        var ii: u32 = 0;
        while ii < sl.inits_len { vn_collect_direct_callees(g_ast_inits[(sl.inits_off + ii) as i64].val, out); ii += 1; }
        return;
    }
    if k == NK_LOOPEXPR || k == NK_EARLYBLOCK || k == NK_DEFER || k == NK_UNARY || k == NK_ASCAST || k == NK_DOT || k == NK_INCDEC || k == NK_TRY_PROP || k == NK_FAIL {
        vn_collect_direct_callees(n.a, out);
        return;
    }
    if k == NK_BINARY || k == NK_ASSIGN || k == NK_INDEX || k == NK_RANGEEXPR {
        vn_collect_direct_callees(n.a, out);
        vn_collect_direct_callees(n.b, out);
        return;
    }
    if k == NK_IFEXPR || k == NK_SLICEEXPR || k == NK_QUANT {
        vn_collect_direct_callees(n.a, out);
        vn_collect_direct_callees(n.b, out);
        vn_collect_direct_callees(n.c, out);
        return;
    }
    if k == NK_FUNVAL && n.b < g_ast_fns.len {
        let fn_body = g_ast_fns[n.b as i64].body;
        if fn_body != NO_ID { vn_collect_direct_callees(fn_body, out); }
    }
}

fn vn_fn_can_reach(from_fid: u32, target_fid: u32) -> bool {
    if from_fid == NO_ID || target_fid == NO_ID { return false; }
    if from_fid == target_fid { return true; }
    var queue: u32[>..] = [];
    var vis:   u8[>..]  = [];
    var fi0:   i64      = 0;
    while fi0 < g_ast_fns.len { vis.push(0); fi0 += 1; }
    if from_fid >= vis.len { return false; }
    vis[from_fid as i64] = 1;
    queue.push(from_fid);
    var head: i64 = 0;
    while head < queue.len {
        let cur = queue[head];
        head += 1;
        let sp = vn_find_primary_spec(cur);
        let body = if sp != NO_ID && g_tc_specs[sp as i64].body != NO_ID { g_tc_specs[sp as i64].body }
                   else { g_ast_fns[cur as i64].body };
        if body == NO_ID { continue; }
        var edges: u32[>..] = [];
        vn_collect_direct_callees(body, edges);
        var ei: i64 = 0;
        while ei < edges.len {
            let nxt = edges[ei];
            if nxt == target_fid { return true; }
            if nxt < vis.len && vis[nxt as i64] == 0 {
                vis[nxt as i64] = 1;
                queue.push(nxt);
            }
            ei += 1;
        }
    }
    return false;
}

fn vn_is_fieldless_enum(tid: u32) -> bool, u32 {
    if tid == NO_ID || tid >= g_ast_types.len { return false, NO_ID; }
    let t = g_ast_types[tid as i64];
    if t.kind != TY_ENUM || t.sub == NO_ID || t.sub >= g_ast_enums.len { return false, NO_ID; }
    let en = g_ast_enums[t.sub as i64];
    if en.vars_len == 0 { return false, NO_ID; }
    var i: u32 = 0;
    while i < en.vars_len {
        if g_ast_variants[(en.vars_off + i) as i64].has_payload { return false, NO_ID; }
        i += 1;
    }
    return true, t.sub;
}

fn vn_find_enum_variant(en_id: u32, name: AstSpan) -> i32 {
    if en_id == NO_ID || en_id >= g_ast_enums.len { return -1; }
    let en = g_ast_enums[en_id as i64];
    var i: u32 = 0;
    while i < en.vars_len {
        if ast_span_eq(g_ast_variants[(en.vars_off + i) as i64].name, name) { return i as i32; }
        i += 1;
    }
    return -1;
}

fn vn_resolve_enum_dot(nid: u32, n: AstNode, active_en: u32) -> bool, i64 {
    if nid < g_tc_nflags.len && (g_tc_nflags[nid as i64] & TCNF_VARIANT_CONST) != 0 {
        return true, g_tc_naux[nid as i64];
    }
    if n.a != NO_ID && n.a < g_ast_nodes.len && g_ast_nodes[n.a as i64].kind == NK_IDENT {
        let ename = g_ast_nodes[n.a as i64].text;
        var ei: i64 = 0;
        while ei < g_ast_enums.len {
            if ast_span_eq(g_ast_enums[ei].name, ename) {
                let vi = vn_find_enum_variant(ei as u32, n.text);
                if vi >= 0 { return true, vi; }
            }
            ei += 1;
        }
    }
    if n.a == NO_ID {
        let nt = vn_node_ty(nid);
        let ok_e, en_id = vn_is_fieldless_enum(nt);
        let cand_en = if ok_e { en_id } else { active_en };
        let vi = vn_find_enum_variant(cand_en, n.text);
        if vi >= 0 { return true, vi; }
    }
    return false, 0;
}

recursive fn vn_is_scalar_adt_enum_rec(tid: u32, depth: i32) -> bool, u32 {
    if depth > 4 { return false, NO_ID; }
    let bt = vn_unwrap_ref(tid);
    if bt == NO_ID || bt >= g_ast_types.len { return false, NO_ID; }
    let t = g_ast_types[bt as i64];
    var en_id = NO_ID;
    if t.kind == TY_ENUM { en_id = t.sub; }
    else if t.kind == TY_VARIANT && t.sub != NO_ID && t.sub < g_ast_types.len && g_ast_types[t.sub as i64].kind == TY_ENUM {
        en_id = g_ast_types[t.sub as i64].sub;
    } else {
        return false, NO_ID;
    }
    if en_id == NO_ID || en_id >= g_ast_enums.len { return false, NO_ID; }
    let en = g_ast_enums[en_id as i64];
    if en.vars_len == 0 { return false, NO_ID; }
    var has_pay = false;
    var total_f: i64 = 0;
    var vi:      u32 = 0;
    while vi < en.vars_len {
        let vd = g_ast_variants[(en.vars_off + vi) as i64];
        if vd.has_payload {
            has_pay = true;
            var fi: u32 = 0;
            while fi < vd.fields_len {
                let fl = g_ast_fields[(vd.fields_off + fi) as i64];
                if !fl.is_pad {
                    if fl.type_id == NO_ID || fl.type_id >= g_ast_types.len { return false, NO_ID; }
                    let fk = g_ast_types[fl.type_id as i64].kind;
                    let is_fe, _ = vn_is_fieldless_enum(fl.type_id);
                    var is_na = false;
                    if fk != TY_INT && fk != TY_BOOL && !is_fe {
                        let na_ok, _ = vn_is_scalar_adt_enum_rec(fl.type_id, depth + 1);
                        is_na = na_ok;
                    }
                    if fk != TY_INT && fk != TY_BOOL && !is_fe && !is_na { return false, NO_ID; }
                    total_f += 1;
                }
                fi += 1;
            }
        }
        vi += 1;
    }
    if !has_pay || total_f == 0 || total_f > 15 { return false, NO_ID; }
    return true, en_id;
}

fn vn_is_scalar_adt_enum(tid: u32) -> bool, u32 {
    return vn_is_scalar_adt_enum_rec(tid, 0);
}

fn vn_adt_variant_slot_off(en_id: u32, target_vi: u32) -> u32, u32 {
    let en = g_ast_enums[en_id as i64];
    var off: u32 = 1; // slot 0 is the discriminant tag
    var vi:  u32 = 0;
    while vi < en.vars_len {
        let vd = g_ast_variants[(en.vars_off + vi) as i64];
        var cnt: u32 = 0;
        if vd.has_payload {
            var fi: u32 = 0;
            while fi < vd.fields_len {
                if !g_ast_fields[(vd.fields_off + fi) as i64].is_pad { cnt += 1; }
                fi += 1;
            }
        }
        if vi == target_vi { return off, cnt; }
        off += cnt;
        vi += 1;
    }
    return off, 0;
}

fn vn_adt_variant_field_idx(en_id: u32, vi: u32, fname: AstSpan) -> i32 {
    let en = g_ast_enums[en_id as i64];
    if vi >= en.vars_len { return -1; }
    let vd = g_ast_variants[(en.vars_off + vi) as i64];
    var pos: i32 = 0;
    var fi:  u32 = 0;
    while fi < vd.fields_len {
        let fl = g_ast_fields[(vd.fields_off + fi) as i64];
        if !fl.is_pad {
            if ast_span_eq(fl.name, fname) { return pos; }
            pos += 1;
        }
        fi += 1;
    }
    return -1;
}

recursive fn vn_mk_fresh_adt(ctx: VnCtx&, en_id: u32, param_pi: i32) -> u32 {
    let en = g_ast_enums[en_id as i64];
    var fvals: u32[16] = [0; 16];
    let tag_vn = vn_add_var(ctx, VnVarInfo {
        lo: i128_zero(), hi: i128_from_i64((en.vars_len as i64) - 1), param_pi: param_pi,
    });
    fvals[0] = tag_vn;
    var f_len: u32 = 1;
    var vi:    u32 = 0;
    while vi < en.vars_len {
        let vd = g_ast_variants[(en.vars_off + vi) as i64];
        if vd.has_payload {
            var fi: u32 = 0;
            while fi < vd.fields_len {
                let fl = g_ast_fields[(vd.fields_off + fi) as i64];
                if !fl.is_pad {
                    if f_len >= 16 { return NO_ID; }
                    let ft = g_ast_types[fl.type_id as i64];
                    if ft.kind == TY_INT {
                        let ok_b, lo, hi = vn_storage_bounds(ft.storage);
                        if !ok_b { return NO_ID; }
                        fvals[f_len as i64] = vn_add_var(ctx, VnVarInfo { lo: lo, hi: hi, param_pi: param_pi });
                    } else if ft.kind == TY_BOOL {
                        fvals[f_len as i64] = vn_add_var(ctx, VnVarInfo { lo: i128_zero(), hi: i128_one(), is_bool: true, param_pi: param_pi });
                    } else {
                        let is_fe, fe_id = vn_is_fieldless_enum(fl.type_id);
                        if is_fe {
                            let fen = g_ast_enums[fe_id as i64];
                            fvals[f_len as i64] = vn_add_var(ctx, VnVarInfo {
                                lo: i128_zero(), hi: i128_from_i64((fen.vars_len as i64) - 1), param_pi: param_pi,
                            });
                        } else {
                            let is_na, na_id = vn_is_scalar_adt_enum(fl.type_id);
                            if !is_na { return NO_ID; }
                            let sub_v = vn_mk_fresh_adt(ctx, na_id, -1);
                            if sub_v == NO_ID { return NO_ID; }
                            fvals[f_len as i64] = sub_v;
                        }
                    }
                    f_len += 1;
                }
                fi += 1;
            }
        }
        vi += 1;
    }
    let f_off = ctx.sval_fields.len as u32;
    var ci: u32 = 0;
    while ci < f_len { ctx.sval_fields.push(fvals[ci as i64]); ci += 1; }
    return vn_mk_struct_val(ctx, VN_ADT_TAG_BASE | en_id, f_off, f_len);
}

recursive fn vn_mk_adt_unit(ctx: VnCtx&, en_id: u32, vi: i64) -> u32 {
    let en = g_ast_enums[en_id as i64];
    var fvals: u32[16] = [0; 16];
    fvals[0] = vn_mk_int(ctx, i128_from_i64(vi));
    var f_len: u32 = 1;
    var vj:    u32 = 0;
    while vj < en.vars_len {
        let vd = g_ast_variants[(en.vars_off + vj) as i64];
        if vd.has_payload {
            var fi: u32 = 0;
            while fi < vd.fields_len {
                let fl = g_ast_fields[(vd.fields_off + fi) as i64];
                if !fl.is_pad && f_len < 16 {
                    let fk = g_ast_types[fl.type_id as i64].kind;
                    let is_na, na_id = vn_is_scalar_adt_enum(fl.type_id);
                    if is_na {
                        fvals[f_len as i64] = vn_mk_adt_unit(ctx, na_id, 0);
                    } else if fk == TY_BOOL {
                        fvals[f_len as i64] = vn_mk_bool(ctx, false);
                    } else {
                        fvals[f_len as i64] = vn_mk_int(ctx, i128_zero());
                    }
                    f_len += 1;
                }
                fi += 1;
            }
        }
        vj += 1;
    }
    let f_off = ctx.sval_fields.len as u32;
    var ci: u32 = 0;
    while ci < f_len { ctx.sval_fields.push(fvals[ci as i64]); ci += 1; }
    return vn_mk_struct_val(ctx, VN_ADT_TAG_BASE | en_id, f_off, f_len);
}

recursive fn vn_is_scalar_struct_rec(tid: u32, depth: i32) -> bool, u32 {
    if depth > 8 { return false, NO_ID; }
    let bt = vn_unwrap_ref(tid);
    if bt == NO_ID || bt >= g_ast_types.len { return false, NO_ID; }
    let t = g_ast_types[bt as i64];
    if t.kind != TY_STRUCT || t.sub == NO_ID || t.sub >= g_ast_structs.len { return false, NO_ID; }
    let st = g_ast_structs[t.sub as i64];
    if st.fields_len == 0 || st.fields_len > 8 { return false, NO_ID; }
    var cnt: u32 = 0;
    var i:   u32 = 0;
    while i < st.fields_len {
        let fl = g_ast_fields[(st.fields_off + i) as i64];
        if !fl.is_pad {
            if fl.type_id == NO_ID || fl.type_id >= g_ast_types.len { return false, NO_ID; }
            let fk = g_ast_types[fl.type_id as i64].kind;
            let ok_fe, _ = vn_is_fieldless_enum(fl.type_id);
            let ok_fa, _, fa_sz = vn_fixed_arr_info(fl.type_id);
            let ok_ns, _ = vn_is_scalar_struct_rec(fl.type_id, depth + 1);
            if fk != TY_INT && fk != TY_BOOL && fk != TY_FLT && !ok_fe && !(ok_fa && fa_sz <= 64) && !ok_ns { return false, NO_ID; }
            cnt += 1;
        }
        i += 1;
    }
    if cnt == 0 { return false, NO_ID; }
    return true, t.sub;
}

fn vn_is_scalar_struct(tid: u32) -> bool, u32 {
    return vn_is_scalar_struct_rec(tid, 0);
}

fn vn_struct_has_nested(st_id: u32) -> bool {
    if st_id == NO_ID || st_id >= g_ast_structs.len { return false; }
    let st = g_ast_structs[st_id as i64];
    var i: u32 = 0;
    while i < st.fields_len {
        let fl = g_ast_fields[(st.fields_off + i) as i64];
        if !fl.is_pad {
            let ok_ns, _ = vn_is_scalar_struct(fl.type_id);
            let ok_fa, _, _ = vn_fixed_arr_info(fl.type_id);
            if ok_ns || ok_fa { return true; }
        }
        i += 1;
    }
    return false;
}

fn vn_mk_struct_val(ctx: VnCtx&, st_id: u32, f_off: u32, f_len: u32) -> u32 {
    let idx = ctx.svals.len as u32;
    ctx.svals.push(VnStructVal { st_id: st_id, f_off: f_off, f_len: f_len });
    return vn_new(ctx, VnNode { kind: VN_STRUCT, a: idx });
}

fn vn_struct_field_idx(st_id: u32, name: AstSpan) -> i32 {
    if st_id == NO_ID || st_id >= g_ast_structs.len { return -1; }
    let st = g_ast_structs[st_id as i64];
    var pos: i32 = 0;
    var i:   u32 = 0;
    while i < st.fields_len {
        let fl = g_ast_fields[(st.fields_off + i) as i64];
        if !fl.is_pad {
            if ast_span_eq(fl.name, name) { return pos; }
            pos += 1;
        }
        i += 1;
    }
    return -1;
}

fn vn_struct_get_field(ctx: VnCtx&, sval_nid: u32, fname: AstSpan) -> u32 {
    if sval_nid == NO_ID || sval_nid >= ctx.nodes.len { return NO_ID; }
    let nd = ctx.nodes[sval_nid as i64];
    if nd.kind == VN_STRUCT && nd.a < ctx.svals.len {
        let sv = ctx.svals[nd.a as i64];
        if (sv.st_id & VN_VAR_TAG_BASE) != 0 {
            let packed = sv.st_id & 0x3FFFFFFF;
            let en_id = packed >> 12;
            let vi = packed & 0xFFF;
            let fi = vn_adt_variant_field_idx(en_id, vi, fname);
            if fi >= 0 && (fi as u32) < sv.f_len {
                return ctx.sval_fields[(sv.f_off + (fi as u32)) as i64];
            }
            return NO_ID;
        }
        let fi = vn_struct_field_idx(sv.st_id, fname);
        if fi >= 0 && (fi as u32) < sv.f_len {
            return ctx.sval_fields[(sv.f_off + (fi as u32)) as i64];
        }
    }
    return NO_ID;
}

recursive fn vn_mk_struct_eq(ctx: VnCtx&, l: u32, r: u32, is_neq: bool) -> u32 {
    let sv1 = ctx.svals[ctx.nodes[l as i64].a as i64];
    let sv2 = ctx.svals[ctx.nodes[r as i64].a as i64];
    let both_opt = (sv1.st_id & VN_OPT_TAG_BASE) != 0 && (sv2.st_id & VN_OPT_TAG_BASE) != 0;
    if (!both_opt && sv1.st_id != sv2.st_id) || sv1.f_len != sv2.f_len || sv1.f_len == 0 {
        return vn_mk_bool(ctx, is_neq);
    }
    var eq_all = vn_mk_bool(ctx, true);
    if sv1.st_id == VN_SEQ_TAG_BASE && sv1.f_len == 2 {
        let a1 = ctx.sval_fields[sv1.f_off as i64];
        let l1 = ctx.sval_fields[(sv1.f_off + 1) as i64];
        let a2 = ctx.sval_fields[sv2.f_off as i64];
        let l2 = ctx.sval_fields[(sv2.f_off + 1) as i64];
        let len_eq = vn_mk_bin(ctx, VN_EQ, l1, l2);
        if a1 == a2 {
            eq_all = len_eq;
        } else {
            let qid = ctx.next_qid;
            ctx.next_qid += 1;
            let qv = vn_new(ctx, VnNode { kind: VN_QVAR, aux: qid });
            let e1 = vn_mk_select(ctx, a1, qv, IS_MATH_INT);
            let e2 = vn_mk_select(ctx, a2, qv, IS_MATH_INT);
            let el_eq = vn_mk_bin(ctx, VN_EQ, e1, e2);
            let fa = vn_new(ctx, VnNode { kind: VN_FORALL, a: vn_mk_int(ctx, i128_zero()), b: l1, c: el_eq, aux: qid });
            eq_all = vn_mk_bin(ctx, VN_AND, len_eq, fa);
        }
    } else if sv1.st_id == VN_MAP_TAG_BASE && sv1.f_len == 2 {
        let d1 = ctx.sval_fields[sv1.f_off as i64];
        let v1 = ctx.sval_fields[(sv1.f_off + 1) as i64];
        let d2 = ctx.sval_fields[sv2.f_off as i64];
        let v2 = ctx.sval_fields[(sv2.f_off + 1) as i64];
        if d1 == d2 && v1 == v2 {
            eq_all = vn_mk_bool(ctx, true);
        } else {
            let qid = ctx.next_qid;
            ctx.next_qid += 1;
            let qv = vn_new(ctx, VnNode { kind: VN_QVAR, aux: qid });
            let dk1 = vn_mk_select(ctx, d1, qv, -2);
            let dk2 = vn_mk_select(ctx, d2, qv, -2);
            let vk1 = vn_mk_select(ctx, v1, qv, IS_MATH_INT);
            let vk2 = vn_mk_select(ctx, v2, qv, IS_MATH_INT);
            let dom_eq = vn_mk_bin(ctx, VN_EQ, dk1, dk2);
            let val_imp = vn_mk_bin(ctx, VN_OR, vn_mk_un(ctx, VN_NOT, dk1), vn_mk_bin(ctx, VN_EQ, vk1, vk2));
            let body = vn_mk_bin(ctx, VN_AND, dom_eq, val_imp);
            eq_all = vn_new(ctx, VnNode { kind: VN_FORALL, a: NO_ID, b: NO_ID, c: body, aux: qid });
        }
    } else if both_opt && sv1.f_len == 2 {
        let s1 = ctx.sval_fields[sv1.f_off as i64];
        let s2 = ctx.sval_fields[sv2.f_off as i64];
        let v1 = ctx.sval_fields[(sv1.f_off + 1) as i64];
        let v2 = ctx.sval_fields[(sv2.f_off + 1) as i64];
        let same_tag = vn_mk_bin(ctx, VN_EQ, s1, s2);
        let veq = if v1 != NO_ID && v2 != NO_ID && ctx.nodes[v1 as i64].kind == VN_STRUCT &&
                     ctx.nodes[v2 as i64].kind == VN_STRUCT {
            vn_mk_struct_eq(ctx, v1, v2, false)
        } else {
            vn_mk_bin(ctx, VN_EQ, v1, v2)
        };
        let both_eq = vn_mk_bin(ctx, VN_OR, vn_mk_un(ctx, VN_NOT, s1), veq);
        eq_all = vn_mk_bin(ctx, VN_AND, same_tag, both_eq);
    } else if (sv1.st_id & VN_ADT_TAG_BASE) != 0 {
        let en_id = sv1.st_id & 0x3FFFFFFF;
        let en = g_ast_enums[en_id as i64];
        let t1 = ctx.sval_fields[sv1.f_off as i64];
        let t2 = ctx.sval_fields[sv2.f_off as i64];
        eq_all = vn_mk_bin(ctx, VN_EQ, t1, t2);
        var vi: u32 = 0;
        while vi < en.vars_len {
            let voff, vcnt = vn_adt_variant_slot_off(en_id, vi);
            if vcnt > 0 {
                let is_vi = vn_mk_bin(ctx, VN_EQ, t1, vn_mk_int(ctx, i128_from_i64(vi)));
                var feq = vn_mk_bool(ctx, true);
                var fi: u32 = 0;
                while fi < vcnt {
                    let c = vn_mk_bin(ctx, VN_EQ, ctx.sval_fields[(sv1.f_off + voff + fi) as i64],
                                      ctx.sval_fields[(sv2.f_off + voff + fi) as i64]);
                    feq = if fi == 0 { c } else { vn_mk_bin(ctx, VN_AND, feq, c) };
                    fi += 1;
                }
                let imp = vn_mk_bin(ctx, VN_OR, vn_mk_un(ctx, VN_NOT, is_vi), feq);
                eq_all = vn_mk_bin(ctx, VN_AND, eq_all, imp);
            }
            vi += 1;
        }
    } else {
        var fi: u32 = 0;
        while fi < sv1.f_len {
            let f1 = ctx.sval_fields[(sv1.f_off + fi) as i64];
            let f2 = ctx.sval_fields[(sv2.f_off + fi) as i64];
            let c = if f1 != NO_ID && f2 != NO_ID && ctx.nodes[f1 as i64].kind == VN_STRUCT &&
                       ctx.nodes[f2 as i64].kind == VN_STRUCT {
                vn_mk_struct_eq(ctx, f1, f2, false)
            } else {
                vn_mk_bin(ctx, VN_EQ, f1, f2)
            };
            eq_all = if fi == 0 { c } else { vn_mk_bin(ctx, VN_AND, eq_all, c) };
            fi += 1;
        }
    }
    return if is_neq { vn_mk_un(ctx, VN_NOT, eq_all) } else { eq_all };
}

recursive fn vn_mk_ite_val(ctx: VnCtx&, c: u32, vt: u32, ve: u32) -> u32 {
    if vt == ve { return vt; }
    if c != NO_ID && c < ctx.nodes.len && ctx.nodes[c as i64].kind == VN_BOOL {
        return if ctx.nodes[c as i64].aux != 0 { vt } else { ve };
    }
    if vt != NO_ID && ve != NO_ID && vt < ctx.nodes.len && ve < ctx.nodes.len &&
       ctx.nodes[vt as i64].kind == VN_STRUCT && ctx.nodes[ve as i64].kind == VN_STRUCT {
        let sv1 = ctx.svals[ctx.nodes[vt as i64].a as i64];
        let sv2 = ctx.svals[ctx.nodes[ve as i64].a as i64];
        let both_opt = (sv1.st_id & VN_OPT_TAG_BASE) != 0 && (sv2.st_id & VN_OPT_TAG_BASE) != 0;
        if (sv1.st_id == sv2.st_id || both_opt) && sv1.f_len == sv2.f_len && sv1.f_len <= 16 {
            let out_st = if both_opt && (sv1.st_id & 0x0FFFFFFF) == 0 { sv2.st_id } else { sv1.st_id };
            var merged: u32[16] = [0; 16];
            var fi:     u32     = 0;
            while fi < sv1.f_len {
                let a1 = ctx.sval_fields[(sv1.f_off + fi) as i64];
                let a2 = ctx.sval_fields[(sv2.f_off + fi) as i64];
                merged[fi as i64] = vn_mk_ite_val(ctx, c, a1, a2);
                fi += 1;
            }
            let f_off = ctx.sval_fields.len as u32;
            fi = 0;
            while fi < sv1.f_len { ctx.sval_fields.push(merged[fi as i64]); fi += 1; }
            return vn_mk_struct_val(ctx, out_st, f_off, sv1.f_len);
        }
    }
    return vn_new(ctx, VnNode { kind: VN_ITE, a: c, b: vt, c: ve });
}

fn vn_is_opt_ref(tid: u32) -> bool, u32 {
    if tid == NO_ID || tid >= g_ast_types.len { return false, NO_ID; }
    let t = g_ast_types[tid as i64];
    if t.kind != TY_REF || (t.flags & TYF_OPTIONAL) == 0 { return false, NO_ID; }
    if t.sub == NO_ID || t.sub >= g_ast_types.len { return false, NO_ID; }
    let st = g_ast_types[t.sub as i64];
    let ok_fe, _ = vn_is_fieldless_enum(t.sub);
    let ok_ss, _ = vn_is_scalar_struct(t.sub);
    if st.kind == TY_INT || st.kind == TY_BOOL || ok_fe || ok_ss {
        return true, t.sub;
    }
    return false, NO_ID;
}

fn vn_is_opt_val(ctx: const VnCtx&, vid: u32) -> bool {
    if vid == NO_ID || vid >= ctx.nodes.len { return false; }
    if ctx.nodes[vid as i64].kind != VN_STRUCT { return false; }
    return (ctx.svals[ctx.nodes[vid as i64].a as i64].st_id & VN_OPT_TAG_BASE) != 0;
}

fn vn_opt_is_some(ctx: const VnCtx&, vid: u32) -> u32 {
    let sv = ctx.svals[ctx.nodes[vid as i64].a as i64];
    return ctx.sval_fields[sv.f_off as i64];
}

fn vn_opt_deref(ctx: VnCtx&, vid: u32) -> u32 {
    if !vn_is_opt_val(ctx, vid) { return vid; }
    let sv = ctx.svals[ctx.nodes[vid as i64].a as i64];
    let is_some = ctx.sval_fields[sv.f_off as i64];
    let val = ctx.sval_fields[(sv.f_off + 1) as i64];
    if !ctx.in_spec && !vn_in_spec_fn(ctx) { vn_add_ovf(ctx, is_some); }
    return val;
}

fn vn_mk_opt_val(ctx: VnCtx&, sub_tid: u32, is_some: u32, val: u32) -> u32 {
    let f_off = ctx.sval_fields.len as u32;
    ctx.sval_fields.push(is_some);
    ctx.sval_fields.push(val);
    let stag = if sub_tid == NO_ID { VN_OPT_TAG_BASE } else { VN_OPT_TAG_BASE | (sub_tid & 0x0FFFFFFF) };
    return vn_mk_struct_val(ctx, stag, f_off, 2);
}

recursive fn vn_struct_default_val(ctx: VnCtx&, tid: u32) -> u32 {
    if tid == NO_ID || tid >= g_ast_types.len { return vn_mk_int(ctx, i128_zero()); }
    let tk = g_ast_types[tid as i64].kind;
    if tk == TY_BOOL { return vn_mk_bool(ctx, false); }
    if tk == TY_FLT { ctx.has_float = true; return vn_mk_flt(ctx, i128_zero()); }
    let ok_fa, fa_et, fa_sz = vn_fixed_arr_info(tid);
    if ok_fa {
        let ver = ctx.next_arr_ver;
        ctx.next_arr_ver += 1;
        var arr = vn_new(ctx, VnNode { kind: VN_ARR, a: 0x20000 | ver, b: ver });
        let est = if g_ast_types[fa_et as i64].kind == TY_BOOL { -2 } else { g_ast_types[fa_et as i64].storage as i32 };
        let dv = if g_ast_types[fa_et as i64].kind == TY_BOOL { vn_mk_bool(ctx, false) } else { vn_mk_int(ctx, i128_zero()) };
        if fa_sz <= 16 {
            var ei: i64 = 0;
            while ei < fa_sz {
                arr = vn_new(ctx, VnNode { kind: VN_STORE, a: arr, b: vn_mk_int(ctx, i128_from_i64(ei)), c: dv, aux: est });
                ei += 1;
            }
        }
        return arr;
    }
    let ok_st, st_id = vn_is_scalar_struct(tid);
    if ok_st {
        let st = g_ast_structs[st_id as i64];
        var fvals: u32[8] = [0; 8];
        var f_len: u32    = 0;
        var fi:    u32    = 0;
        while fi < st.fields_len && f_len < 8 {
            let fl = g_ast_fields[(st.fields_off + fi) as i64];
            if !fl.is_pad {
                fvals[f_len as i64] = vn_struct_default_val(ctx, fl.type_id);
                f_len += 1;
            }
            fi += 1;
        }
        let sf_off = ctx.sval_fields.len as u32;
        fi = 0;
        while fi < f_len { ctx.sval_fields.push(fvals[fi as i64]); fi += 1; }
        return vn_mk_struct_val(ctx, st_id, sf_off, f_len);
    }
    return vn_mk_int(ctx, i128_zero());
}

fn vn_mk_opt_null(ctx: VnCtx&, sub_tid: u32) -> u32 {
    let def_v = vn_struct_default_val(ctx, sub_tid);
    return vn_mk_opt_val(ctx, sub_tid, vn_mk_bool(ctx, false), def_v);
}

fn vn_coerce_opt(ctx: VnCtx&, val: u32, target_ty: u32) -> u32 {
    if val == NO_ID || target_ty == NO_ID || target_ty >= g_ast_types.len { return val; }
    let ok_o, sub_t = vn_is_opt_ref(target_ty);
    if ok_o {
        if vn_is_opt_val(ctx, val) { return val; }
        return vn_mk_opt_val(ctx, sub_t, vn_mk_bool(ctx, true), val);
    }
    return vn_opt_deref(ctx, val);
}

recursive fn vn_subst_comp(ctx: VnCtx&, expr: u32, sym_v: u32, val_v: u32) -> u32 {
    if sym_v == NO_ID || val_v == NO_ID { return expr; }
    if ctx.nodes[sym_v as i64].kind == VN_VAR {
        return vn_subst_var(ctx, expr, ctx.nodes[sym_v as i64].a, val_v);
    }
    if ctx.nodes[sym_v as i64].kind == VN_STRUCT && ctx.nodes[val_v as i64].kind == VN_STRUCT {
        let rsv = ctx.svals[ctx.nodes[sym_v as i64].a as i64];
        let bsv = ctx.svals[ctx.nodes[val_v as i64].a as i64];
        var out = expr;
        var fi: u32 = 0;
        while fi < rsv.f_len && fi < bsv.f_len {
            out = vn_subst_comp(ctx, out, ctx.sval_fields[(rsv.f_off + fi) as i64],
                                ctx.sval_fields[(bsv.f_off + fi) as i64]);
            fi += 1;
        }
        return out;
    }
    return expr;
}

recursive fn vn_comp_neq(ctx: VnCtx&, a: u32, b: u32) -> u32 {
    if ctx.nodes[a as i64].kind == VN_STRUCT && ctx.nodes[b as i64].kind == VN_STRUCT {
        let sv1 = ctx.svals[ctx.nodes[a as i64].a as i64];
        let sv2 = ctx.svals[ctx.nodes[b as i64].a as i64];
        var acc = vn_mk_bool(ctx, false);
        var fi: u32 = 0;
        while fi < sv1.f_len && fi < sv2.f_len {
            let d = vn_comp_neq(ctx, ctx.sval_fields[(sv1.f_off + fi) as i64],
                                ctx.sval_fields[(sv2.f_off + fi) as i64]);
            acc = if fi == 0 { d } else { vn_mk_bin(ctx, VN_OR, acc, d) };
            fi += 1;
        }
        return acc;
    }
    return vn_mk_bin(ctx, VN_NEQ, a, b);
}

fn vn_wrap_cast_int(ctx: VnCtx&, s: u32, src_ty: u32, dst_ty: u32) -> u32 {
    let dst_st = g_ast_types[dst_ty as i64].storage;
    let ok_d, dlo, dhi = vn_storage_bounds(dst_st);
    if !ok_d { return NO_ID; }
    let dst_bw = vn_int_bit_width(dst_ty);
    let dst_unsigned = dst_st == IS_U8 || dst_st == IS_U16 || dst_st == IS_U32 || dst_st == IS_U64;
    let mod_n = if dst_bw == 64 { I128 { lo: 0, hi: 1, neg: false } }
                else { i128_from_u64((1 as u64) << (dst_bw as u64)) };
    var src_known_in_w = false;
    var src_unsigned = false;
    if src_ty != NO_ID && src_ty < g_ast_types.len && g_ast_types[src_ty as i64].kind == TY_INT {
        let sst = g_ast_types[src_ty as i64].storage;
        let ok_s, slo, shi = vn_storage_bounds(sst);
        if ok_s {
            if !i128_lt(slo, dlo) && !i128_gt(shi, dhi) { return s; }
            src_unsigned = sst == IS_U8 || sst == IS_U16 || sst == IS_U32 || sst == IS_U64;
            let src_bw = vn_int_bit_width(src_ty);
            if src_bw <= dst_bw { src_known_in_w = true; }
        }
    }
    if src_known_in_w {
        if dst_unsigned {
            let ge0 = vn_mk_bin(ctx, VN_GTEQ, s, vn_mk_int(ctx, i128_zero()));
            let wrapped = vn_mk_bin(ctx, VN_ADD, s, vn_mk_int(ctx, mod_n));
            return vn_mk_ite_val(ctx, ge0, s, wrapped);
        } else {
            let le_max = vn_mk_bin(ctx, VN_LTEQ, s, vn_mk_int(ctx, dhi));
            let wrapped = vn_mk_bin(ctx, VN_SUB, s, vn_mk_int(ctx, mod_n));
            return vn_mk_ite_val(ctx, le_max, s, wrapped);
        }
    }
    let mod_vn = vn_mk_int(ctx, mod_n);
    let rem = vn_mk_bin(ctx, VN_MOD, s, mod_vn);
    let uval = if src_unsigned {
        rem
    } else {
        vn_mk_ite_val(ctx, vn_mk_bin(ctx, VN_GTEQ, rem, vn_mk_int(ctx, i128_zero())),
                      rem, vn_mk_bin(ctx, VN_ADD, rem, mod_vn))
    };
    if dst_unsigned { return uval; }
    let le_hi = vn_mk_bin(ctx, VN_LTEQ, uval, vn_mk_int(ctx, dhi));
    return vn_mk_ite_val(ctx, le_hi, uval, vn_mk_bin(ctx, VN_SUB, uval, mod_vn));
}

recursive fn vn_mk_fresh_struct(ctx: VnCtx&, st_id: u32, param_pi: i32) -> u32 {
    let st = g_ast_structs[st_id as i64];
    var fvals: u32[8] = [0; 8];
    var f_len: u32    = 0;
    var i:     u32    = 0;
    while i < st.fields_len && f_len < 8 {
        let fl = g_ast_fields[(st.fields_off + i) as i64];
        if !fl.is_pad {
            let ft = g_ast_types[fl.type_id as i64];
            let ok_fe, fe_id = vn_is_fieldless_enum(fl.type_id);
            let ok_fa, _, _ = vn_fixed_arr_info(fl.type_id);
            let ok_ns, nst_id = vn_is_scalar_struct(fl.type_id);
            if ok_ns {
                let nfv = vn_mk_fresh_struct(ctx, nst_id, param_pi);
                if nfv == NO_ID { return NO_ID; }
                fvals[f_len as i64] = nfv;
            } else if ok_fa {
                let ver = ctx.next_arr_ver;
                ctx.next_arr_ver += 1;
                fvals[f_len as i64] = vn_new(ctx, VnNode { kind: VN_ARR, a: 0x20000 | ver, b: ver });
            } else if ft.kind == TY_INT {
                let ok_b, lo, hi = vn_storage_bounds(ft.storage);
                if !ok_b || ctx.vars.len >= VN_MAX_VARS { return NO_ID; }
                fvals[f_len as i64] = vn_add_var(ctx, VnVarInfo { lo: lo, hi: hi, param_pi: param_pi });
            } else if ft.kind == TY_FLT {
                if ctx.vars.len >= VN_MAX_VARS { return NO_ID; }
                ctx.has_float = true;
                let fb = vn_flt_max_box();
                fvals[f_len as i64] = vn_add_var(ctx, VnVarInfo { lo: i128_neg(fb), hi: fb, is_float: true, param_pi: param_pi });
            } else if ok_fe {
                if ctx.vars.len >= VN_MAX_VARS { return NO_ID; }
                fvals[f_len as i64] = vn_add_var(ctx, VnVarInfo {
                    lo: i128_zero(), hi: i128_from_i64((g_ast_enums[fe_id as i64].vars_len as i64) - 1), param_pi: param_pi,
                });
            } else {
                if ctx.vars.len >= VN_MAX_VARS { return NO_ID; }
                fvals[f_len as i64] = vn_add_var(ctx, VnVarInfo { lo: i128_zero(), hi: i128_one(), is_bool: true, param_pi: param_pi });
            }
            f_len += 1;
        }
        i += 1;
    }
    let f_off = ctx.sval_fields.len as u32;
    i = 0;
    while i < f_len { ctx.sval_fields.push(fvals[i as i64]); i += 1; }
    return vn_mk_struct_val(ctx, st_id, f_off, f_len);
}

// Recursively inject or check struct invariants for nested & outer structs.
// mode: 0 = push to req_nodes, 1 = vn_add_ovf, 2 = vn_add_scope_fact, 3 = push to ovf_checks
recursive fn vn_emit_struct_invs(ctx: VnCtx&, st_id: u32, s_vn: u32, mode: u8) -> bool {
    if st_id == NO_ID || st_id >= g_ast_structs.len || s_vn == NO_ID || s_vn >= ctx.nodes.len { return true; }
    if ctx.nodes[s_vn as i64].kind != VN_STRUCT { return true; }
    let sv = ctx.svals[ctx.nodes[s_vn as i64].a as i64];
    let st = g_ast_structs[st_id as i64];
    var fpos: u32 = 0;
    var fi:   u32 = 0;
    while fi < st.fields_len && fpos < sv.f_len {
        let fl = g_ast_fields[(st.fields_off + fi) as i64];
        if !fl.is_pad {
            let ok_ns, nst_id = vn_is_scalar_struct(fl.type_id);
            if ok_ns {
                if !vn_emit_struct_invs(ctx, nst_id, ctx.sval_fields[(sv.f_off + fpos) as i64], mode) {
                    return false;
                }
            }
            fpos += 1;
        }
        fi += 1;
    }
    if st.invs_len > 0 {
        let saved_siv = ctx.struct_inv_sval;
        let saved_sp = ctx.in_spec;
        ctx.struct_inv_sval = ctx.nodes[s_vn as i64].a as i32;
        ctx.in_spec = true;
        var ici: u32 = 0;
        while ici < st.invs_len && ctx.ok {
            let iv = vn_tr_expr(ctx, g_ast_contracts[(st.invs_off + ici) as i64].expr);
            if iv == NO_ID || !ctx.ok {
                ctx.in_spec = saved_sp;
                ctx.struct_inv_sval = saved_siv;
                return false;
            }
            if mode == 0 { ctx.req_nodes.push(iv); }
            else if mode == 1 { ctx.in_spec = false; vn_add_ovf(ctx, iv); ctx.in_spec = true; }
            else if mode == 2 { vn_add_scope_fact(ctx, iv); }
            else { ctx.ovf_checks.push(iv); }
            ici += 1;
        }
        ctx.in_spec = saved_sp;
        ctx.struct_inv_sval = saved_siv;
    }
    return ctx.ok;
}

recursive fn vn_resolve_or_mk_subslice(ctx: VnCtx&, nid: u32) -> i32 {
    if nid == NO_ID || nid >= g_ast_nodes.len { return -1; }
    let n = g_ast_nodes[nid as i64];
    if n.kind == NK_SLICEEXPR && (n.b != NO_ID || n.c != NO_ID) {
        let base_spi = vn_resolve_or_mk_subslice(ctx, n.a);
        if base_spi < 0 || base_spi >= ctx.param_slens.len { return -1; }
        let base_len = vn_get_slice_len(ctx, base_spi);
        if base_len == NO_ID { return -1; }
        let lo_v = if n.b != NO_ID { vn_opt_deref(ctx, vn_tr_expr(ctx, n.b)) } else { vn_mk_int(ctx, i128_zero()) };
        if lo_v == NO_ID || !ctx.ok { return -1; }
        let hi_v = if n.c != NO_ID { vn_opt_deref(ctx, vn_tr_expr(ctx, n.c)) } else { base_len };
        if hi_v == NO_ID || !ctx.ok { return -1; }
        if !ctx.in_spec && !vn_in_spec_fn(ctx) {
            let b_ok = vn_mk_bin(ctx, VN_AND,
                                 vn_mk_bin(ctx, VN_AND, vn_mk_bin(ctx, VN_LTEQ, vn_mk_int(ctx, i128_zero()), lo_v),
                                           vn_mk_bin(ctx, VN_LTEQ, lo_v, hi_v)),
                                 vn_mk_bin(ctx, VN_LTEQ, hi_v, base_len));
            vn_add_ovf(ctx, b_ok);
        }
        let root_spi = vn_slice_root_slot(ctx, base_spi);
        let base_off = if base_spi < ctx.param_boff.len { ctx.param_boff[base_spi as i64] } else { NO_ID };
        let eff_off = if base_off != NO_ID { vn_mk_bin(ctx, VN_ADD, base_off, lo_v) } else { lo_v };
        let eff_len = vn_mk_bin(ctx, VN_SUB, hi_v, lo_v);
        let sub_spi = ctx.param_arr0.len as i32;
        ctx.param_slens.push(eff_len);
        ctx.param_arr0.push(ctx.param_arr0[root_spi as i64]);
        ctx.param_est.push(ctx.param_est[root_spi as i64]);
        ctx.param_ety.push(ctx.param_ety[root_spi as i64]);
        ctx.param_parent.push(root_spi);
        ctx.param_boff.push(eff_off);
        ctx.param_caps.push(0);
        return sub_spi;
    }
    return vn_ident_slice_root(ctx, nid);
}

recursive fn vn_mk_fresh_ty_val_pi(ctx: VnCtx&, tid: u32, param_pi: i32) -> u32 {
    let ok_o, sub_t = vn_is_opt_ref(tid);
    if ok_o {
        if ctx.vars.len >= VN_MAX_VARS { return NO_ID; }
        let is_s = vn_add_var(ctx, VnVarInfo { lo: i128_zero(), hi: i128_one(), is_bool: true, param_pi: param_pi });
        let val = vn_mk_fresh_ty_val_pi(ctx, sub_t, param_pi);
        if val == NO_ID { return NO_ID; }
        return vn_mk_opt_val(ctx, sub_t, is_s, val);
    }
    let ut = vn_unwrap_ref(tid);
    if ut == NO_ID || ut >= g_ast_types.len { return NO_ID; }
    let ok_st, st_id = vn_is_scalar_struct(ut);
    if ok_st { return vn_mk_fresh_struct(ctx, st_id, param_pi); }
    let ok_adt, adt_en = vn_is_scalar_adt_enum(ut);
    if ok_adt { return vn_mk_fresh_adt(ctx, adt_en, param_pi); }
    let ok_en, en_id = vn_is_fieldless_enum(ut);
    if ok_en {
        if ctx.vars.len >= VN_MAX_VARS { return NO_ID; }
        return vn_add_var(ctx, VnVarInfo {
            lo: i128_zero(), hi: i128_from_i64((g_ast_enums[en_id as i64].vars_len as i64) - 1), param_pi: param_pi,
        });
    }
    let tk = g_ast_types[ut as i64].kind;
    if tk == TY_BOOL {
        if ctx.vars.len >= VN_MAX_VARS { return NO_ID; }
        return vn_add_var(ctx, VnVarInfo { lo: i128_zero(), hi: i128_one(), is_bool: true, param_pi: param_pi });
    }
    if tk == TY_INT {
        if ctx.vars.len >= VN_MAX_VARS { return NO_ID; }
        let ok_b, lo, hi = vn_storage_bounds(g_ast_types[ut as i64].storage);
        if !ok_b { return NO_ID; }
        return vn_add_var(ctx, VnVarInfo { lo: lo, hi: hi, param_pi: param_pi });
    }
    if tk == TY_FLT {
        if ctx.vars.len >= VN_MAX_VARS { return NO_ID; }
        ctx.has_float = true;
        let fb = vn_flt_max_box();
        return vn_add_var(ctx, VnVarInfo { lo: i128_neg(fb), hi: fb, is_float: true, param_pi: param_pi });
    }
    return NO_ID;
}

fn vn_mk_fresh_ty_val(ctx: VnCtx&, tid: u32) -> u32 {
    return vn_mk_fresh_ty_val_pi(ctx, tid, -1);
}

fn vn_ret_slot_ty(fn_id: u32, sp_id: u32, ri: u32) -> u32 {
    if sp_id != NO_ID && sp_id < g_tc_specs.len {
        let sp = g_tc_specs[sp_id as i64];
        if ri < sp.rets_len { return g_tc_type_ids[(sp.rets_off + ri) as i64]; }
    }
    let f = g_ast_fns[fn_id as i64];
    if ri < f.rets_len { return g_ast_type_ids[(f.rets_off + ri) as i64]; }
    return NO_ID;
}

fn vn_mk_fresh_tuple_ret(ctx: VnCtx&, fn_id: u32, sp_id: u32, nrets: u32) -> u32 {
    if nrets > 8 { return NO_ID; }
    var slots: u32[8] = [0; 8];
    var ri:    u32    = 0;
    while ri < nrets {
        let rti = vn_ret_slot_ty(fn_id, sp_id, ri);
        let sv = vn_mk_fresh_ty_val(ctx, rti);
        if sv == NO_ID { return NO_ID; }
        slots[ri as i64] = sv;
        ri += 1;
    }
    let f_off = ctx.sval_fields.len as u32;
    ri = 0;
    while ri < nrets { ctx.sval_fields.push(slots[ri as i64]); ri += 1; }
    return vn_mk_struct_val(ctx, VN_TUPLE_TAG_BASE | nrets, f_off, nrets);
}

// Modular Interprocedural Contract Composition (`requires` + inductive `decreases` + S-017 mutable havoc + `ensures`).
// Supports free calls, struct method calls (`w.shift(5)`), void calls (`inc_ref(x)`), and value-returning calls.
recursive fn vn_tr_modular_call(ctx: VnCtx&, nid: u32, is_stmt: bool) -> bool, u32 {
    if !ctx.ok || nid == NO_ID || nid >= g_ast_nodes.len { return false, NO_ID; }
    let n = g_ast_nodes[nid as i64];
    if n.kind != NK_CALL { return false, NO_ID; }
    let cd = g_ast_calls[n.b as i64];
    let cfid = vn_resolve_callee_fn(nid);
    if cfid == NO_ID { return false, NO_ID; }
    let cf = g_ast_fns[cfid as i64];
    if ctx.in_spec && (cf.flags2 & FNF2_PROOF) == 0 { return false, NO_ID; }
    if (cf.flags & FNF_EXTERN) != 0 || (cf.contracts_len == 0 && cf.fails_res_enum == NO_ID) { return false, NO_ID; }
    let has_recv = n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_DOT &&
                   g_ast_nodes[n.a as i64].a != NO_ID && (g_ast_nodes[n.a as i64].flags & NF_FLAG0) == 0 &&
                   (cd.args_len + 1) == cf.params_len;
    let total_args = if has_recv { cd.args_len + 1 } else { cd.args_len };
    if total_args != cf.params_len { return false, NO_ID; }
    let csp_exact = vn_resolve_callee_spec(nid);
    let csp = if csp_exact != NO_ID { csp_exact } else { vn_find_primary_spec(cfid) };
    let crets_len = if csp != NO_ID && csp < g_tc_specs.len { g_tc_specs[csp as i64].rets_len } else { cf.rets_len };
    let is_void_call = crets_len == 0;
    let is_tuple_call = crets_len >= 2 && crets_len <= 8;
    if is_void_call && !is_stmt { return false, NO_ID; }

    let is_rec_cycle = cfid == ctx.root_fn_id || vn_fn_can_reach(cfid, ctx.root_fn_id);
    if is_rec_cycle && (cf.decreases == NO_ID || ctx.fn_dec_entry == NO_ID) {
        vn_fail(ctx, "recursive/mutually-recursive call requires explicit decreases clauses for sound inductive verification");
        return false, NO_ID;
    }

    var crt = NO_ID;
    var ok_ce = false; var ce_id = NO_ID;
    var ok_cst = false; var cst_id = NO_ID;
    var ok_cadt = false; var cadt_en = NO_ID;
    var ok_copt = false;
    var call_res = NO_ID;
    if !is_void_call && !is_tuple_call {
        crt = vn_callee_ret_ty(cfid, csp);
        if crt == NO_ID || crt >= g_ast_types.len {
            vn_fail(ctx, "modular call requires scalar, enum, optional, struct, or tuple return type");
            return false, NO_ID;
        }
        let crtk = g_ast_types[crt as i64].kind;
        ok_ce, ce_id = vn_is_fieldless_enum(crt);
        ok_cst, cst_id = vn_is_scalar_struct(crt);
        ok_cadt, cadt_en = vn_is_scalar_adt_enum(crt);
        let ok_copt2, _ = vn_is_opt_ref(crt);
        ok_copt = ok_copt2;
        if crtk != TY_INT && crtk != TY_BOOL && crtk != TY_FLT && !ok_ce && !ok_cst && !ok_cadt && !ok_copt {
            vn_fail(ctx, "modular call supports integer, bool, float, enum, optional, and scalar-struct return types");
            return false, NO_ID;
        }
    } else if !is_void_call && !is_tuple_call {
        vn_fail(ctx, "modular call return arity exceeds 8");
        return false, NO_ID;
    }
    if ctx.vars.len >= VN_MAX_VARS {
        vn_fail(ctx, "modular call exceeded variable limit");
        return false, NO_ID;
    }

    // Evaluate arguments & record S-017 mutable-ref / mutable-array havoc targets.
    // snap_stack layout per arg (2 entries each):
    //   [0]: vid = 1 (array-like: vn_id = rpi) | 0 (scalar/struct/ADT: vn_id = pre_vn)
    //   [1]: vid = havoc_kind (0=none, 1=mut_ref vid in vn_id, 2=mut_arr rpi in vn_id)
    let amark = ctx.snap_stack.len;
    var ai: u32 = 0;
    while ai < total_args {
        let an = if has_recv && ai == 0 { g_ast_nodes[n.a as i64].a }
                 else { g_ast_node_ids[(cd.args_off + (if has_recv { ai - 1 } else { ai })) as i64] };
        let pt = vn_param_ty(cfid, csp, ai);
        let is_arr, _, _ = vn_is_array_like(pt);
        if is_arr {
            let rpi = vn_resolve_or_mk_subslice(ctx, an);
            if rpi < 0 {
                ctx.snap_stack.pop_n(ctx.snap_stack.len - amark);
                vn_fail(ctx, "slice/array argument to modular call must be a slice/array or sub-slice");
                return false, NO_ID;
            }
            let pt_raw = g_ast_types[pt as i64];
            let is_mut_arr = if pt_raw.kind == TY_SLICE { (pt_raw.flags & TYF_CONST) == 0 }
                             else if pt_raw.kind == TY_REF { (pt_raw.flags & TYF_CONST) == 0 }
                             else { false };
            ctx.snap_stack.push(VnAstBind { vid: 1, vn_id: rpi as u32 });
            ctx.snap_stack.push(VnAstBind { vid: if is_mut_arr { 2 } else { 0 }, vn_id: rpi as u32 });
        } else {
            var av = vn_tr_expr(ctx, an);
            if av == NO_ID {
                ctx.snap_stack.pop_n(ctx.snap_stack.len - amark);
                return false, NO_ID;
            }
            av = vn_coerce_opt(ctx, av, pt);
            let is_mut_ref = pt != NO_ID && pt < g_ast_types.len &&
                             g_ast_types[pt as i64].kind == TY_REF && (g_ast_types[pt as i64].flags & TYF_CONST) == 0 &&
                             (g_ast_types[pt as i64].flags & TYF_OPTIONAL) == 0;
            var hvid = NO_ID;
            if is_mut_ref {
                if an == NO_ID || an >= g_ast_nodes.len || g_ast_nodes[an as i64].kind != NK_IDENT ||
                   an >= g_tc_nsym.len || g_tc_nsym[an as i64] == NO_ID {
                    ctx.snap_stack.pop_n(ctx.snap_stack.len - amark);
                    vn_fail(ctx, "mutable ref argument to modular call must be a tracked local or parameter variable");
                    return false, NO_ID;
                }
                hvid = g_tc_nsym[an as i64];
            }
            ctx.snap_stack.push(VnAstBind { vid: 0, vn_id: av });
            ctx.snap_stack.push(VnAstBind { vid: if is_mut_ref { 1 } else { 0 }, vn_id: hvid });
        }
        ai += 1;
    }

    if !is_void_call {
        call_res = if is_tuple_call { vn_mk_fresh_tuple_ret(ctx, cfid, csp, crets_len) }
                   else { vn_mk_fresh_ty_val(ctx, crt) };
        if call_res == NO_ID {
            ctx.snap_stack.pop_n(ctx.snap_stack.len - amark);
            vn_fail(ctx, "unsupported return storage in modular call");
            return false, NO_ID;
        }
    }

    // Save caller frame and switch into callee contract evaluation context.
    let old_fn = ctx.fn_id;
    let old_sp = ctx.sp_id;
    let old_in = ctx.in_spec;
    let old_res = ctx.result_vn;
    let old_en = ctx.active_enum_id;
    let old_pvn_len = ctx.param_vns.len;
    let old_cov_len = ctx.call_old_vns.len;
    let old_coa_len = ctx.call_old_arrs.len;
    let old_col_len = ctx.call_old_lens.len;
    let old_can_len = ctx.call_arg_nids.len;
    let b_base, b_cnt = vn_snap_binds(ctx);
    let pv_mark = ctx.snap_stack.len;
    var k0: i64 = 0;
    while k0 < old_pvn_len {
        ctx.snap_stack.push(VnAstBind { vid: ctx.param_vns[k0], vn_id: ctx.param_spis[k0] as u32 });
        k0 += 1;
    }
    let cov_mark = ctx.snap_stack.len;
    k0 = 0;
    while k0 < old_cov_len { ctx.snap_stack.push(VnAstBind { vid: 0, vn_id: ctx.call_old_vns[k0] }); k0 += 1; }
    let coa_mark = ctx.snap_stack.len;
    k0 = 0;
    while k0 < old_coa_len { ctx.snap_stack.push(VnAstBind { vid: 0, vn_id: ctx.call_old_arrs[k0] }); k0 += 1; }
    let col_mark = ctx.snap_stack.len;
    k0 = 0;
    while k0 < old_col_len { ctx.snap_stack.push(VnAstBind { vid: 0, vn_id: ctx.call_old_lens[k0] }); k0 += 1; }
    let can_mark = ctx.snap_stack.len;
    k0 = 0;
    while k0 < old_can_len { ctx.snap_stack.push(VnAstBind { vid: 0, vn_id: ctx.call_arg_nids[k0] }); k0 += 1; }

    ctx.param_vns.clear();
    ctx.param_spis.clear();
    ctx.call_old_vns.clear();
    ctx.call_old_arrs.clear();
    ctx.call_old_lens.clear();
    ctx.call_arg_nids.clear();
    k0 = 0;
    while k0 < ctx.param_arr0.len { ctx.call_old_arrs.push(NO_ID); ctx.call_old_lens.push(NO_ID); k0 += 1; }
    var k1: i64 = 0;
    while k1 < total_args {
        let an_c = if has_recv && k1 == 0 { g_ast_nodes[n.a as i64].a }
                   else { g_ast_node_ids[(cd.args_off + (if has_recv { (k1 as u32) - 1 } else { k1 as u32 })) as i64] };
        ctx.call_arg_nids.push(an_c);
        let e0 = ctx.snap_stack[amark + k1 * 2];
        if e0.vid == 1 {
            ctx.param_vns.push(NO_ID);
            ctx.param_spis.push(e0.vn_id as i32);
            ctx.call_old_vns.push(NO_ID);
        } else {
            ctx.param_vns.push(e0.vn_id);
            ctx.param_spis.push(-1);
            ctx.call_old_vns.push(e0.vn_id);
        }
        k1 += 1;
    }
    var keep_b: i64 = 0;
    while keep_b < b_cnt && ((ctx.binds[keep_b].vid & 0xF0000000) == VN_SYN_SLICE_BASE ||
                             (ctx.binds[keep_b].vid & 0xF0000000) == VN_SYN_LEN_BASE ||
                             (ctx.binds[keep_b].vid & 0xF0000000) == VN_SYN_SOA_BASE) { keep_b += 1; }
    if ctx.binds.len > keep_b { ctx.binds.pop_n(ctx.binds.len - keep_b); }
    ctx.fn_id = cfid;
    ctx.sp_id = csp;
    ctx.result_vn = call_res;
    if ok_ce { ctx.active_enum_id = ce_id; }
    else if ok_cadt { ctx.active_enum_id = cadt_en; }

    // Step A: Prove EVERY callee `requires` clause on PRE-CALL state BEFORE havoc or assuming `ensures`!
    let call_assump = vn_conjoin_scope_assumps(ctx, ctx.path_cond, if ctx.loop_depth > 0 { ctx.cur_sa_mark } else { 0 });
    var ci: u32 = 0;
    while ci < cf.contracts_len && ctx.ok {
        let ct = g_ast_contracts[(cf.contracts_off + ci) as i64];
        if !ct.is_ensures {
            ctx.in_spec = true;
            let r_vn = vn_tr_expr(ctx, ct.expr);
            ctx.in_spec = false;
            if r_vn == NO_ID || !ctx.ok { break; }
            ctx.loop_vcs.push(VnLoopVc { assump: call_assump, goal: r_vn, kind: VN_LVC_CALL_REQ });
        }
        ci += 1;
    }
    // Step A2: For direct OR mutual recursion, prove strict well-founded `0 <= decreases(args) < decreases(params)`!
    if is_rec_cycle && ctx.ok {
        ctx.in_spec = true;
        let dec_rec = vn_tr_expr(ctx, cf.decreases);
        ctx.in_spec = false;
        if dec_rec != NO_ID && ctx.ok {
            let d_ge0 = vn_mk_bin(ctx, VN_GTEQ, dec_rec, vn_mk_int(ctx, i128_zero()));
            let d_lt = vn_mk_bin(ctx, VN_LT, dec_rec, ctx.fn_dec_entry);
            ctx.loop_vcs.push(VnLoopVc {
                assump: call_assump,
                goal:   vn_mk_bin(ctx, VN_AND, d_ge0, d_lt),
                kind:   VN_LVC_TERM,
            });
        }
    }

    // Step B (S-017): Havoc EVERY mutable `TY_REF` and mutable slice/array parameter BEFORE assuming `ensures`!
    let havoc_mark = ctx.snap_stack.len;
    k1 = 0;
    while k1 < total_args && ctx.ok {
        let e1 = ctx.snap_stack[amark + k1 * 2 + 1];
        if e1.vid == 1 {
            let pt = vn_param_ty(cfid, csp, k1 as u32);
            let post_v = vn_mk_fresh_ty_val(ctx, pt);
            if post_v == NO_ID {
                vn_fail(ctx, "unsupported mutable ref parameter type in modular call");
                break;
            }
            ctx.param_vns[k1] = post_v;
            ctx.snap_stack.push(VnAstBind { vid: e1.vn_id, vn_id: post_v });
            let ok_hst, hst_id = vn_is_scalar_struct(pt);
            if ok_hst {
                let _ = vn_emit_struct_invs(ctx, hst_id, post_v, 2);
            }
        } else if e1.vid == 2 {
            let sub_spi = e1.vn_id as i32;
            let rpi = vn_slice_root_slot(ctx, sub_spi);
            let pre_arr = vn_get_slice_arr(ctx, rpi);
            if rpi >= 0 && rpi < ctx.call_old_arrs.len { ctx.call_old_arrs[rpi as i64] = pre_arr; }
            let pre_len = vn_get_slice_len(ctx, rpi);
            if rpi >= 0 && rpi < ctx.call_old_lens.len { ctx.call_old_lens[rpi as i64] = pre_len; }
            let ver = ctx.next_arr_ver;
            ctx.next_arr_ver += 1;
            let post_arr = vn_new(ctx, VnNode { kind: VN_ARR, a: rpi as u32, b: ver });
            vn_set_slice_arr(ctx, rpi, post_arr);
            ctx.snap_stack.push(VnAstBind { vid: VN_SYN_SLICE_BASE | (rpi as u32), vn_id: post_arr });
            let pt_c = vn_param_ty(cfid, csp, k1 as u32);
            let _, _, fsz_c = vn_is_array_like(pt_c);
            if fsz_c <= -2 && rpi >= 0 {
                let post_len = vn_mk_fresh_var_for_ast(ctx, VN_SYN_LEN_BASE | (rpi as u32));
                if post_len == NO_ID { break; }
                vn_set_slice_len(ctx, rpi, post_len);
                ctx.snap_stack.push(VnAstBind { vid: VN_SYN_LEN_BASE | (rpi as u32), vn_id: post_len });
            }
            if sub_spi != rpi && sub_spi >= 0 && sub_spi < ctx.param_boff.len && ctx.param_boff[sub_spi as i64] != NO_ID {
                let off_s = ctx.param_boff[sub_spi as i64];
                let len_s = ctx.param_slens[sub_spi as i64];
                let rlen = ctx.param_slens[rpi as i64];
                let est_r = vn_slice_elem_storage(ctx, rpi);
                let qid_f = ctx.next_qid;
                ctx.next_qid += 1;
                let qv = vn_new(ctx, VnNode { kind: VN_QVAR, aux: qid_f });
                let outside = vn_mk_bin(ctx, VN_OR,
                                        vn_mk_bin(ctx, VN_LT, qv, off_s),
                                        vn_mk_bin(ctx, VN_GTEQ, qv, vn_mk_bin(ctx, VN_ADD, off_s, len_s)));
                let eq_el = vn_mk_bin(ctx, VN_EQ, vn_mk_select(ctx, post_arr, qv, est_r),
                                      vn_mk_select(ctx, pre_arr, qv, est_r));
                let body_f = vn_mk_bin(ctx, VN_OR, vn_mk_un(ctx, VN_NOT, outside), eq_el);
                let frame_f = vn_new(ctx, VnNode { kind: VN_FORALL, a: vn_mk_int(ctx, i128_zero()), b: rlen, c: body_f, aux: qid_f });
                vn_add_scope_fact(ctx, frame_f);
            }
        }
        k1 += 1;
    }

    // Step C: Assume returned struct invariant (if any) + EVERY callee `ensures` clause (with `old(...)` -> pre)!
    if !is_void_call && ok_cst && ctx.ok {
        let _ = vn_emit_struct_invs(ctx, cst_id, call_res, 2);
    }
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

    // Step D: Restore caller frame AND persist S-017 havoced ref/array bindings in caller's `ctx.binds`!
    ctx.fn_id = old_fn;
    ctx.sp_id = old_sp;
    ctx.in_spec = old_in;
    ctx.result_vn = old_res;
    ctx.active_enum_id = old_en;
    ctx.param_vns.clear();
    ctx.param_spis.clear();
    k0 = 0;
    while k0 < old_pvn_len {
        let sv = ctx.snap_stack[pv_mark + k0];
        ctx.param_vns.push(sv.vid);
        ctx.param_spis.push(sv.vn_id as i32);
        k0 += 1;
    }
    ctx.call_old_vns.clear();
    k0 = 0;
    while k0 < old_cov_len { ctx.call_old_vns.push(ctx.snap_stack[cov_mark + k0].vn_id); k0 += 1; }
    ctx.call_old_arrs.clear();
    k0 = 0;
    while k0 < old_coa_len { ctx.call_old_arrs.push(ctx.snap_stack[coa_mark + k0].vn_id); k0 += 1; }
    ctx.call_old_lens.clear();
    k0 = 0;
    while k0 < old_col_len { ctx.call_old_lens.push(ctx.snap_stack[col_mark + k0].vn_id); k0 += 1; }
    ctx.call_arg_nids.clear();
    k0 = 0;
    while k0 < old_can_len { ctx.call_arg_nids.push(ctx.snap_stack[can_mark + k0].vn_id); k0 += 1; }
    let havoc_end = ctx.snap_stack.len;
    vn_restore_binds(ctx, b_base, b_cnt, false);
    var hi = havoc_mark;
    while hi < havoc_end {
        let hb = ctx.snap_stack[hi];
        vn_bind_var(ctx, hb.vid, hb.vn_id);
        hi += 1;
    }
    ctx.snap_stack.pop_n(ctx.snap_stack.len - amark);
    if !ctx.ok { return false, NO_ID; }
    return true, call_res;
}

recursive fn vn_inline_spec_with_args(ctx: VnCtx&, cfid: u32, csp: u32, argc: u8, a0: u32, a1: u32, a2: u32) -> u32 {
    if !ctx.ok || cfid == NO_ID || cfid >= g_ast_fns.len || ctx.inline_depth >= 8 { return NO_ID; }
    let cf = g_ast_fns[cfid as i64];
    let cbody = if csp != NO_ID && csp < g_tc_specs.len { g_tc_specs[csp as i64].body } else { cf.body };
    if cbody == NO_ID { return NO_ID; }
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
    if argc >= 1 { ctx.param_vns.push(a0); ctx.param_spis.push(-1); }
    if argc >= 2 { ctx.param_vns.push(a1); ctx.param_spis.push(-1); }
    if argc >= 3 { ctx.param_vns.push(a2); ctx.param_spis.push(-1); }
    var keep_b: i64 = 0;
    while keep_b < b_cnt && ((ctx.binds[keep_b].vid & 0xF0000000) == VN_SYN_SLICE_BASE ||
                 (ctx.binds[keep_b].vid & 0xF0000000) == VN_SYN_LEN_BASE ||
                 (ctx.binds[keep_b].vid & 0xF0000000) == VN_SYN_SOA_BASE) { keep_b += 1; }
    if ctx.binds.len > keep_b { ctx.binds.pop_n(ctx.binds.len - keep_b); }
    ctx.fn_id = cfid;
    ctx.sp_id = csp;
    ctx.in_spec = true;
    let old_db = ctx.defer_base;
    let old_cb = ctx.cont_base;
    ctx.defer_base = ctx.defer_stack.len;
    ctx.cont_base = ctx.cont_blk.len;
    ctx.inline_depth += 1;
    let ok_cb, has_cb, res_cb = vn_tr_block(ctx, cbody, 0);
    ctx.inline_depth -= 1;
    ctx.defer_base = old_db;
    ctx.cont_base = old_cb;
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
    if ok_cb && has_cb { return res_cb; }
    return NO_ID;
}

recursive fn vn_instantiate_broadcast(ctx: VnCtx&, bfid: u32, argc: u8, a0: u32, a1: u32, a2: u32) {
    if !ctx.ok || ctx.in_broadcast || bfid == NO_ID || bfid >= g_ast_fns.len || ctx.inline_depth >= 6 { return; }
    let bf = g_ast_fns[bfid as i64];
    if bf.params_len != argc || bf.contracts_len == 0 { return; }
    ctx.in_broadcast = true;
    defer { ctx.in_broadcast = false; }
    let bsp = vn_find_primary_spec(bfid);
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
    if argc >= 1 { ctx.param_vns.push(a0); ctx.param_spis.push(-1); }
    if argc >= 2 { ctx.param_vns.push(a1); ctx.param_spis.push(-1); }
    if argc >= 3 { ctx.param_vns.push(a2); ctx.param_spis.push(-1); }
    ctx.fn_id = bfid;
    ctx.sp_id = bsp;
    ctx.in_spec = true;
    ctx.inline_depth += 1;
    var req_conj = NO_ID;
    var ci: u32 = 0;
    while ci < bf.contracts_len && ctx.ok {
        let ct = g_ast_contracts[(bf.contracts_off + ci) as i64];
        if !ct.is_ensures {
            let rv = vn_tr_expr(ctx, ct.expr);
            if rv != NO_ID {
                req_conj = if req_conj == NO_ID { rv } else { vn_mk_bin(ctx, VN_AND, req_conj, rv) };
            }
        }
        ci += 1;
    }
    ci = 0;
    while ci < bf.contracts_len && ctx.ok {
        let ct = g_ast_contracts[(bf.contracts_off + ci) as i64];
        if ct.is_ensures {
            let ev = vn_tr_expr(ctx, ct.expr);
            if ev != NO_ID {
                let imp = if req_conj == NO_ID { ev } else { vn_mk_bin(ctx, VN_OR, vn_mk_un(ctx, VN_NOT, req_conj), ev) };
                vn_add_scope_fact(ctx, imp);
            }
        }
        ci += 1;
    }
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
}

recursive fn vn_ast_has_opaque_call(nid: u32) -> bool {
    if nid == NO_ID || nid >= g_ast_nodes.len { return false; }
    let n = g_ast_nodes[nid as i64];
    if n.kind == NK_CALL {
        let cfid = vn_resolve_callee_fn(nid);
        if cfid != NO_ID && cfid < g_ast_fns.len && (g_ast_fns[cfid as i64].flags2 & FNF2_OPAQUE) != 0 {
            return true;
        }
        let cd = g_ast_calls[n.b as i64];
        var ai: u32 = 0;
        while ai < cd.args_len {
            if vn_ast_has_opaque_call(g_ast_node_ids[(cd.args_off + ai) as i64]) { return true; }
            ai += 1;
        }
        return vn_ast_has_opaque_call(n.a);
    }
    if n.kind == NK_UNARY || n.kind == NK_ASCAST {
        return vn_ast_has_opaque_call(n.a);
    }
    if n.kind == NK_BINARY || n.kind == NK_INDEX {
        return vn_ast_has_opaque_call(n.a) || vn_ast_has_opaque_call(n.b);
    }
    if n.kind == NK_IFEXPR {
        return vn_ast_has_opaque_call(n.a) || vn_ast_has_opaque_call(n.b) || vn_ast_has_opaque_call(n.c);
    }
    return false;
}

fn vn_fn_ensures_has_opaque(bfid: u32) -> bool {
    if bfid == NO_ID || bfid >= g_ast_fns.len { return false; }
    let bf = g_ast_fns[bfid as i64];
    var ci: u32 = 0;
    while ci < bf.contracts_len {
        let ct = g_ast_contracts[(bf.contracts_off + ci) as i64];
        if ct.is_ensures && vn_ast_has_opaque_call(ct.expr) { return true; }
        ci += 1;
    }
    return false;
}

recursive fn vn_fire_broadcast_lemma(ctx: VnCtx&, bfid: u32) {
    if !ctx.ok || bfid == NO_ID || bfid >= g_ast_fns.len { return; }
    let bf = g_ast_fns[bfid as i64];
    let pc = bf.params_len;
    if pc == 0 {
        vn_instantiate_broadcast(ctx, bfid, 0, NO_ID, NO_ID, NO_ID);
        return;
    }
    // Instantiate on every matching UF application currently recorded
    let ulim = ctx.uf_apps.len;
    var ui: i64 = 0;
    while ui < ulim {
        let u = ctx.uf_apps[ui];
        if u.argc == pc {
            vn_instantiate_broadcast(ctx, bfid, u.argc, u.a0, u.a1, u.a2);
        }
        ui += 1;
    }
    // Only instantiate on scalar parameters when the lemma has no opaque-spec trigger
    if pc == 1 && !vn_fn_ensures_has_opaque(bfid) {
        let plim = ctx.param_vns.len;
        var pi: i64 = 0;
        while pi < plim {
            let pv = ctx.param_vns[pi];
            if pv != NO_ID && ctx.nodes[pv as i64].kind == VN_VAR {
                vn_instantiate_broadcast(ctx, bfid, 1, pv, NO_ID, NO_ID);
            }
            pi += 1;
        }
    }
}

recursive fn vn_lookup_or_mk_uf(ctx: VnCtx&, cfid: u32, csp: u32, argc: u8, a0: u32, a1: u32, a2: u32) -> u32 {
    var ui: i64 = 0;
    while ui < ctx.uf_apps.len {
        let u = ctx.uf_apps[ui];
        if u.fid == cfid && u.argc == argc && u.a0 == a0 && u.a1 == a1 && u.a2 == a2 {
            return u.res_vn;
        }
        ui += 1;
    }
    if ctx.vars.len >= VN_MAX_VARS {
        vn_fail(ctx, "opaque spec call exceeded variable limit");
        return NO_ID;
    }
    let rt = vn_callee_ret_ty(cfid, csp);
    var vlo = I128 { neg: true, hi: 0x1000000000, lo: 0 };
    var vhi = I128 { neg: false, hi: 0x1000000000, lo: 0 };
    var is_b = false;
    var is_f = false;
    if rt != NO_ID && rt < g_ast_types.len {
        let rtt = g_ast_types[rt as i64];
        if rtt.kind == TY_BOOL { is_b = true; vlo = i128_zero(); vhi = i128_one(); }
        else if rtt.kind == TY_FLT { is_f = true; ctx.has_float = true; }
        else if rtt.kind == TY_INT {
            let ok_b, bl, bh = vn_storage_bounds(rtt.storage);
            if ok_b { vlo = bl; vhi = bh; }
        }
    }
    let res_vn = vn_add_var(ctx, VnVarInfo { lo: vlo, hi: vhi, is_bool: is_b, is_float: is_f });
    let prev_len = ctx.uf_apps.len;
    ctx.uf_apps.push(VnUfApp { fid: cfid, argc: argc, a0: a0, a1: a1, a2: a2, res_vn: res_vn });
    // Congruence axioms against prior apps of the same opaque spec fn
    ui = 0;
    while ui < prev_len {
        let u = ctx.uf_apps[ui];
        if u.fid == cfid && u.argc == argc {
            var eq_args = NO_ID;
            if argc >= 1 { eq_args = vn_mk_bin(ctx, VN_EQ, a0, u.a0); }
            if argc >= 2 { eq_args = vn_mk_bin(ctx, VN_AND, eq_args, vn_mk_bin(ctx, VN_EQ, a1, u.a1)); }
            if argc >= 3 { eq_args = vn_mk_bin(ctx, VN_AND, eq_args, vn_mk_bin(ctx, VN_EQ, a2, u.a2)); }
            let eq_res = vn_mk_bin(ctx, VN_EQ, res_vn, u.res_vn);
            let cong = if eq_args == NO_ID { eq_res } else { vn_mk_bin(ctx, VN_OR, vn_mk_un(ctx, VN_NOT, eq_args), eq_res) };
            vn_add_scope_fact(ctx, cong);
        }
        ui += 1;
    }
    // Fire active broadcast lemmas matching this argument arity
    let blim = ctx.broadcast_fns.len;
    var bi: i64 = 0;
    while bi < blim {
        let bfid = ctx.broadcast_fns[bi];
        if bfid < g_ast_fns.len && g_ast_fns[bfid as i64].params_len == argc {
            vn_instantiate_broadcast(ctx, bfid, argc, a0, a1, a2);
        }
        bi += 1;
    }
    return res_vn;
}

recursive fn vn_reveal_fn(ctx: VnCtx&, rfid: u32) -> bool {
    if !vn_is_revealed(ctx, rfid) {
        ctx.revealed_fns.push(rfid);
    }
    let rsp = vn_find_primary_spec(rfid);
    let ulim = ctx.uf_apps.len;
    var ui: i64 = 0;
    while ui < ulim && ctx.ok {
        let u = ctx.uf_apps[ui];
        if u.fid == rfid {
            let inl = vn_inline_spec_with_args(ctx, rfid, rsp, u.argc, u.a0, u.a1, u.a2);
            if inl == NO_ID { return false; }
            vn_add_scope_fact(ctx, vn_mk_bin(ctx, VN_EQ, u.res_vn, inl));
        }
        ui += 1;
    }
    return ctx.ok;
}

recursive fn vn_ast_mentions_result(nid: u32) -> bool {
    if nid == NO_ID || nid >= g_ast_nodes.len { return false; }
    let n = g_ast_nodes[nid as i64];
    if n.kind == NK_IDENT {
        let nm = ast_str(n.text);
        if ast_span_eq_str(n.text, "result") { return true; }
        if nm.len >= 8 && sh_starts_with(nm, "result_") { return true; }
        return false;
    }
    if n.kind == NK_DOT || n.kind == NK_UNARY || n.kind == NK_ASCAST { return vn_ast_mentions_result(n.a); }
    if n.kind == NK_BINARY || n.kind == NK_INDEX {
        return vn_ast_mentions_result(n.a) || vn_ast_mentions_result(n.b);
    }
    if n.kind == NK_IFEXPR || n.kind == NK_QUANT || n.kind == NK_SLICEEXPR {
        return vn_ast_mentions_result(n.a) || vn_ast_mentions_result(n.b) || vn_ast_mentions_result(n.c);
    }
    if n.kind == NK_MATCHEXPR {
        if vn_ast_mentions_result(n.a) { return true; }
        var mi: u32 = 0;
        while mi < n.c {
            if vn_ast_mentions_result(g_ast_arms[(n.b + mi) as i64].body) { return true; }
            mi += 1;
        }
        return false;
    }
    if n.kind == NK_CALL && n.b < g_ast_calls.len {
        if vn_ast_mentions_result(n.a) { return true; }
        let cd = g_ast_calls[n.b as i64];
        var ai: u32 = 0;
        while ai < cd.args_len {
            if vn_ast_mentions_result(g_ast_node_ids[(cd.args_off + ai) as i64]) { return true; }
            ai += 1;
        }
    }
    return false;
}

fn vn_read_soa_elem(ctx: VnCtx&, rpi: i32, st_id: u32, eff_idx: u32) -> u32 {
    let st = g_ast_structs[st_id as i64];
    var fvals: u32[8] = [0; 8];
    var fpos:  u32    = 0;
    var fi:    u32    = 0;
    while fi < st.fields_len && fpos < 8 {
        let fl = g_ast_fields[(st.fields_off + fi) as i64];
        if !fl.is_pad {
            let ft = g_ast_types[fl.type_id as i64];
            let fest = if ft.kind == TY_BOOL { -2 } else if ft.kind == TY_INT { ft.storage as i32 } else { IS_I64 };
            let farr = vn_get_soa_arr(ctx, rpi, fpos);
            fvals[fpos as i64] = vn_mk_select(ctx, farr, eff_idx, fest);
            fpos += 1;
        }
        fi += 1;
    }
    let f_off = ctx.sval_fields.len as u32;
    fi = 0;
    while fi < fpos { ctx.sval_fields.push(fvals[fi as i64]); fi += 1; }
    let sv = vn_mk_struct_val(ctx, st_id, f_off, fpos);
    if !ctx.in_spec && !vn_in_spec_fn(ctx) && st.invs_len > 0 {
        let _ = vn_emit_struct_invs(ctx, st_id, sv, 2);
    }
    return sv;
}

fn vn_write_soa_elem(ctx: VnCtx&, rpi: i32, st_id: u32, eff_idx: u32, s_vn: u32) -> bool {
    if s_vn == NO_ID || s_vn >= ctx.nodes.len || ctx.nodes[s_vn as i64].kind != VN_STRUCT {
        vn_fail(ctx, "struct slice element write requires scalar struct value");
        return false;
    }
    if !vn_emit_struct_invs(ctx, st_id, s_vn, 1) { return false; }
    let sv = ctx.svals[ctx.nodes[s_vn as i64].a as i64];
    let st = g_ast_structs[st_id as i64];
    var fpos: u32 = 0;
    var fi:   u32 = 0;
    while fi < st.fields_len && fpos < sv.f_len {
        let fl = g_ast_fields[(st.fields_off + fi) as i64];
        if !fl.is_pad {
            let ft = g_ast_types[fl.type_id as i64];
            let fest = if ft.kind == TY_BOOL { -2 } else if ft.kind == TY_INT { ft.storage as i32 } else { IS_I64 };
            let fv = ctx.sval_fields[(sv.f_off + fpos) as i64];
            if ft.kind == TY_INT { vn_add_range_ovf(ctx, fl.type_id, fv); }
            let cur_a = vn_get_soa_arr(ctx, rpi, fpos);
            let new_a = vn_new(ctx, VnNode { kind: VN_STORE, a: cur_a, b: eff_idx, c: fv, aux: fest });
            vn_set_soa_arr(ctx, rpi, fpos, new_a);
            fpos += 1;
        }
        fi += 1;
    }
    return true;
}

fn vn_tr_container_builtin(ctx: VnCtx&, nid: u32, is_stmt: bool) -> bool, u32 {
    let bi, recv_n, arg_n = vn_container_call_info(nid);
    if bi == B_NONE { return false, NO_ID; }
    let rpi = vn_ident_slice_root(ctx, recv_n);
    if rpi < 0 { return false, NO_ID; }
    let slot = vn_slice_root_slot(ctx, rpi);
    let cap = vn_slice_cap(ctx, slot);
    if bi == B_CAP {
        if cap > 0 { return true, vn_mk_int(ctx, i128_from_i64(cap)); }
        vn_fail(ctx, "cap() on unbounded growable array has non-constant capacity in native VC");
        return true, NO_ID;
    }
    let cur_len = vn_get_slice_len(ctx, slot);
    let cur_arr = vn_get_slice_arr(ctx, slot);
    let est = vn_slice_elem_storage(ctx, slot);
    let ety = vn_slice_elem_ty(ctx, slot);
    if cur_len == NO_ID || cur_arr == NO_ID { return false, NO_ID; }
    if bi == B_PUSH {
        if arg_n == NO_ID { vn_fail(ctx, "push requires element argument"); return true, NO_ID; }
        var val = vn_tr_expr(ctx, arg_n);
        if val == NO_ID { return true, NO_ID; }
        val = vn_opt_deref(ctx, val);
        if cap > 0 {
            vn_add_ovf(ctx, vn_mk_bin(ctx, VN_LT, cur_len, vn_mk_int(ctx, i128_from_i64(cap))));
        } else {
            vn_add_ovf(ctx, vn_mk_bin(ctx, VN_LT, cur_len, vn_mk_int(ctx, i128_from_i64(9223372036854775807))));
        }
        vn_add_range_ovf(ctx, ety, val);
        let new_arr = vn_new(ctx, VnNode { kind: VN_STORE, a: cur_arr, b: cur_len, c: val, aux: est });
        let new_len = vn_mk_bin(ctx, VN_ADD, cur_len, vn_mk_int(ctx, i128_one()));
        vn_set_slice_arr(ctx, slot, new_arr);
        vn_set_slice_len(ctx, slot, new_len);
        return true, if is_stmt { NO_ID } else { val };
    }
    if bi == B_POP {
        vn_add_ovf(ctx, vn_mk_bin(ctx, VN_GT, cur_len, vn_mk_int(ctx, i128_zero())));
        let new_len = vn_mk_bin(ctx, VN_SUB, cur_len, vn_mk_int(ctx, i128_one()));
        let res = vn_mk_select(ctx, cur_arr, new_len, est);
        vn_set_slice_len(ctx, slot, new_len);
        return true, if is_stmt { NO_ID } else { res };
    }
    if bi == B_POP_N {
        if arg_n == NO_ID { vn_fail(ctx, "pop_n requires count argument"); return true, NO_ID; }
        var cnt = vn_tr_expr(ctx, arg_n);
        if cnt == NO_ID { return true, NO_ID; }
        cnt = vn_opt_deref(ctx, cnt);
        let c1 = vn_mk_bin(ctx, VN_LTEQ, vn_mk_int(ctx, i128_zero()), cnt);
        let c2 = vn_mk_bin(ctx, VN_LTEQ, cnt, cur_len);
        vn_add_ovf(ctx, vn_mk_bin(ctx, VN_AND, c1, c2));
        let new_len = vn_mk_bin(ctx, VN_SUB, cur_len, cnt);
        vn_set_slice_len(ctx, slot, new_len);
        return true, NO_ID;
    }
    if bi == B_CLEAR {
        vn_set_slice_len(ctx, slot, vn_mk_int(ctx, i128_zero()));
        return true, NO_ID;
    }
    return false, NO_ID;
}

fn vn_is_std_math_fn(cf: AstFn) -> bool {
    if sh_bytes_eq(ast_str(cf.ns), "std") { return true; }
    if (cf.flags & FNF_EXTERN) != 0 && (sh_bytes_eq(ast_str(cf.cname), "fabs") || sh_bytes_eq(ast_str(cf.cname), "fabsf")) {
        return true;
    }
    if cf.fileidx >= 0 && cf.fileidx < g_prog_files.len {
        let p = ast_str(g_prog_files[cf.fileidx as i64].path);
        if p.len >= 5 && sh_bytes_eq(p[(p.len - 5)..p.len], "std.k") &&
           (p.len == 5 || p[p.len - 6] == '/' || p[p.len - 6] == '\\') {
            return true;
        }
    }
    return false;
}

fn vn_bitnot_int(ctx: VnCtx&, s: u32, tid: u32) -> u32 {
    let ut = vn_unwrap_ref(tid);
    if ut == NO_ID || ut >= g_ast_types.len || g_ast_types[ut as i64].kind != TY_INT { return NO_ID; }
    let st = g_ast_types[ut as i64].storage;
    if st == IS_I8 || st == IS_I16 || st == IS_I32 || st == IS_I64 {
        return vn_mk_bin(ctx, VN_SUB, vn_mk_int(ctx, i128_from_i64(-1)), s);
    }
    var umax = i128_from_u64(0xFFFFFFFFFFFFFFFF);
    if st == IS_U8 { umax = i128_from_u64(255); }
    else if st == IS_U16 { umax = i128_from_u64(65535); }
    else if st == IS_U32 { umax = i128_from_u64(4294967295); }
    return vn_mk_bin(ctx, VN_SUB, vn_mk_int(ctx, umax), s);
}

fn vn_mk_seq_val(ctx: VnCtx&, arr_nid: u32, len_nid: u32) -> u32 {
    let f_off = ctx.sval_fields.len as u32;
    ctx.sval_fields.push(arr_nid);
    ctx.sval_fields.push(len_nid);
    return vn_mk_struct_val(ctx, VN_SEQ_TAG_BASE, f_off, 2);
}

fn vn_mk_map_val(ctx: VnCtx&, dom_nid: u32, val_nid: u32) -> u32 {
    let f_off = ctx.sval_fields.len as u32;
    ctx.sval_fields.push(dom_nid);
    ctx.sval_fields.push(val_nid);
    return vn_mk_struct_val(ctx, VN_MAP_TAG_BASE, f_off, 2);
}

fn vn_tr_spec_coll_call(ctx: VnCtx&, cname: const u8[:], cd: AstCall) -> bool, u32 {
    let bi = comp_lookup_builtin(cname);
    if bi < B_SEQ_EMPTY || bi > B_MAP_REMOVE { return false, NO_ID; }
    if bi == B_SEQ_EMPTY && cd.args_len == 0 {
        let a0 = vn_new(ctx, VnNode { kind: VN_ARR, a: VN_SPEC_ZERO_ARR, b: 0 });
        return true, vn_mk_seq_val(ctx, a0, vn_mk_int(ctx, i128_zero()));
    }
    if bi == B_MAP_EMPTY && cd.args_len == 0 {
        let d0 = vn_new(ctx, VnNode { kind: VN_ARR, a: VN_MAP_EMPTY_DOM, b: 0 });
        let v0 = vn_new(ctx, VnNode { kind: VN_ARR, a: VN_SPEC_ZERO_ARR, b: 0 });
        return true, vn_mk_map_val(ctx, d0, v0);
    }
    if cd.args_len < 1 { vn_fail(ctx, "invalid spec collection builtin arity"); return true, NO_ID; }
    let s0 = vn_tr_expr(ctx, g_ast_node_ids[cd.args_off as i64]);
    if s0 == NO_ID || ctx.nodes[s0 as i64].kind != VN_STRUCT {
        vn_fail(ctx, "spec collection builtin expects Seq or Map value");
        return true, NO_ID;
    }
    let sv = ctx.svals[ctx.nodes[s0 as i64].a as i64];
    if bi >= B_SEQ_LEN && bi <= B_SEQ_POP {
        if sv.st_id != VN_SEQ_TAG_BASE || sv.f_len != 2 {
            vn_fail(ctx, "seq_* builtin requires a Seq value");
            return true, NO_ID;
        }
        let arr = ctx.sval_fields[sv.f_off as i64];
        let slen = ctx.sval_fields[(sv.f_off + 1) as i64];
        if bi == B_SEQ_LEN { return true, slen; }
        if bi == B_SEQ_POP {
            let z0 = vn_mk_int(ctx, i128_zero());
            let gt0 = vn_mk_bin(ctx, VN_GT, slen, z0);
            let dec = vn_mk_bin(ctx, VN_SUB, slen, vn_mk_int(ctx, i128_one()));
            let nlen = vn_mk_ite_val(ctx, gt0, dec, z0);
            return true, vn_mk_seq_val(ctx, arr, nlen);
        }
        if cd.args_len < 2 { return true, NO_ID; }
        let a1 = vn_tr_expr(ctx, g_ast_node_ids[(cd.args_off + 1) as i64]);
        if a1 == NO_ID { return true, NO_ID; }
        if bi == B_SEQ_GET {
            return true, vn_mk_select(ctx, arr, a1, IS_MATH_INT);
        }
        if bi == B_SEQ_PUSH {
            let narr = vn_new(ctx, VnNode { kind: VN_STORE, a: arr, b: slen, c: a1, aux: IS_MATH_INT });
            let nlen = vn_mk_bin(ctx, VN_ADD, slen, vn_mk_int(ctx, i128_one()));
            return true, vn_mk_seq_val(ctx, narr, nlen);
        }
        if cd.args_len < 3 { return true, NO_ID; }
        let a2 = vn_tr_expr(ctx, g_ast_node_ids[(cd.args_off + 2) as i64]);
        if a2 == NO_ID { return true, NO_ID; }
        let narr = vn_new(ctx, VnNode { kind: VN_STORE, a: arr, b: a1, c: a2, aux: IS_MATH_INT });
        return true, vn_mk_seq_val(ctx, narr, slen);
    }
    if sv.st_id != VN_MAP_TAG_BASE || sv.f_len != 2 || cd.args_len < 2 {
        vn_fail(ctx, "map_* builtin requires a Map value");
        return true, NO_ID;
    }
    let dom = ctx.sval_fields[sv.f_off as i64];
    let val = ctx.sval_fields[(sv.f_off + 1) as i64];
    let k = vn_tr_expr(ctx, g_ast_node_ids[(cd.args_off + 1) as i64]);
    if k == NO_ID { return true, NO_ID; }
    if bi == B_MAP_CONTAINS {
        return true, vn_mk_select(ctx, dom, k, -2);
    }
    if bi == B_MAP_GET {
        return true, vn_mk_select(ctx, val, k, IS_MATH_INT);
    }
    if bi == B_MAP_REMOVE {
        let ndom = vn_new(ctx, VnNode { kind: VN_STORE, a: dom, b: k, c: vn_mk_bool(ctx, false), aux: -2 });
        return true, vn_mk_map_val(ctx, ndom, val);
    }
    if cd.args_len < 3 { return true, NO_ID; }
    let v = vn_tr_expr(ctx, g_ast_node_ids[(cd.args_off + 2) as i64]);
    if v == NO_ID { return true, NO_ID; }
    let ndom = vn_new(ctx, VnNode { kind: VN_STORE, a: dom, b: k, c: vn_mk_bool(ctx, true), aux: -2 });
    let nval = vn_new(ctx, VnNode { kind: VN_STORE, a: val, b: k, c: v, aux: IS_MATH_INT });
    return true, vn_mk_map_val(ctx, ndom, nval);
}

// ============================================================================
// M2.1a: Pure-K Deterministic `by(compute)` Evaluator (Zero SMT Overhead)
// ============================================================================

fn vn_compute_mask_storage(st: i8, v: I128) -> bool, I128 {
    if st == IS_MATH_INT { return true, v; }
    if st == IS_MATH_NAT { return !v.neg, v; }
    var bits: u32 = 0;
    if st == IS_I8 || st == IS_U8 { bits = 8; }
    else if st == IS_I16 || st == IS_U16 { bits = 16; }
    else if st == IS_I32 || st == IS_U32 { bits = 32; }
    else if st == IS_I64 || st == IS_U64 { bits = 64; }
    if bits == 0 { return false, i128_zero(); }
    let is_u = st == IS_U8 || st == IS_U16 || st == IS_U32 || st == IS_U64;
    var raw: u64 = if v.neg { 0 - v.lo } else { v.lo };
    if bits < 64 {
        let mask: u64 = ((1 as u64) << bits) - 1;
        raw = raw & mask;
        if !is_u && ((raw & ((1 as u64) << (bits - 1))) != 0) {
            let sraw: i64 = (raw | (~mask)) as i64;
            return true, i128_from_i64(sraw);
        }
        return true, i128_from_u64(raw);
    }
    if is_u { return true, i128_from_u64(raw); }
    return true, i128_from_i64(raw as i64);
}

fn vn_compute_lookup_const(vid: u32, name: AstSpan) -> bool, bool, I128 {
    return vn_lookup_const_global_rec(vid, name, 0);
}

fn vn_intlit_i128(n: AstNode) -> I128 {
    let v = g_ast_i64s[n.a as i64];
    if (n.flags & NF_FLAG0) != 0 { return i128_from_u64(v as u64); }
    return i128_from_i64(v);
}

fn vn_intlit_u64(n: AstNode) -> u64 {
    return g_ast_i64s[n.a as i64] as u64;
}

recursive fn vn_eval_compute_expr(nid: u32, var_vids: u32[>..]&, var_vals: I128[>..]&, var_is_b: u8[>..]&,
                                  revealed_fns: const u32[:], steps: i64&, depth: i64) -> bool, bool, I128 {
    if nid == NO_ID || nid >= g_ast_nodes.len || depth > 64 || steps >= 4096 {
        return false, false, i128_zero();
    }
    steps += 1;
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_INTLIT { return true, false, vn_intlit_i128(n); }
    if k == NK_BOOLLIT {
        return true, true, if (n.flags & NF_FLAG0) != 0 { i128_one() } else { i128_zero() };
    }
    if k == NK_IDENT {
        let vid = if nid < g_tc_nsym.len { g_tc_nsym[nid as i64] } else { NO_ID };
        if vid != NO_ID {
            var bi = var_vids.len;
            while bi > 0 {
                bi -= 1;
                if var_vids[bi] == vid { return true, var_is_b[bi] != 0, var_vals[bi]; }
            }
        }
        let ok_c, is_bc, vc = vn_compute_lookup_const(vid, n.text);
        if ok_c { return true, is_bc, vc; }
        return false, false, i128_zero();
    }
    if k == NK_UNARY {
        let ok_a, is_b, va = vn_eval_compute_expr(n.a, var_vids, var_vals, var_is_b, revealed_fns, steps, depth + 1);
        if !ok_a { return false, false, i128_zero(); }
        if n.op == TK_NOT {
            if !is_b { return false, false, i128_zero(); }
            return true, true, if i128_is_zero(va) { i128_one() } else { i128_zero() };
        }
        if n.op == TK_MINUS {
            if is_b { return false, false, i128_zero(); }
            return true, false, i128_neg(va);
        }
        if n.op == TK_BITNOT {
            if is_b { return false, false, i128_zero(); }
            let nt = vn_unwrap_ref(vn_node_ty(nid));
            let st = if nt != NO_ID && g_ast_types[nt as i64].kind == TY_INT { g_ast_types[nt as i64].storage } else { IS_I64 };
            let raw: u64 = if va.neg { 0 - va.lo } else { va.lo };
            let ok_m, mv = vn_compute_mask_storage(st, i128_from_u64(~raw));
            return ok_m, false, mv;
        }
        return false, false, i128_zero();
    }
    if k == NK_ASCAST {
        let ok_a, is_b, va = vn_eval_compute_expr(n.a, var_vids, var_vals, var_is_b, revealed_fns, steps, depth + 1);
        if !ok_a { return false, false, i128_zero(); }
        let dt = vn_unwrap_ref(vn_node_ty(nid));
        if dt != NO_ID && g_ast_types[dt as i64].kind == TY_INT {
            let v0 = if is_b { if i128_is_zero(va) { i128_zero() } else { i128_one() } } else { va };
            let ok_m, mv = vn_compute_mask_storage(g_ast_types[dt as i64].storage, v0);
            return ok_m, false, mv;
        }
        return true, is_b, va;
    }
    if k == NK_BINARY {
        let op = n.op;
        if op == TK_ANDAND || op == TK_OROR {
            let ok_l, lb, lv = vn_eval_compute_expr(n.a, var_vids, var_vals, var_is_b, revealed_fns, steps, depth + 1);
            if !ok_l || !lb { return false, false, i128_zero(); }
            let lt = !i128_is_zero(lv);
            if op == TK_ANDAND && !lt { return true, true, i128_zero(); }
            if op == TK_OROR && lt { return true, true, i128_one(); }
            let ok_r, rb, rv = vn_eval_compute_expr(n.b, var_vids, var_vals, var_is_b, revealed_fns, steps, depth + 1);
            if !ok_r || !rb { return false, false, i128_zero(); }
            return true, true, if !i128_is_zero(rv) { i128_one() } else { i128_zero() };
        }
        let ok_l, lb, lv = vn_eval_compute_expr(n.a, var_vids, var_vals, var_is_b, revealed_fns, steps, depth + 1);
        if !ok_l { return false, false, i128_zero(); }
        let ok_r, rb, rv = vn_eval_compute_expr(n.b, var_vids, var_vals, var_is_b, revealed_fns, steps, depth + 1);
        if !ok_r || lb != rb { return false, false, i128_zero(); }
        if op == TK_EQ { return true, true, if i128_eq(lv, rv) { i128_one() } else { i128_zero() }; }
        if op == TK_NEQ { return true, true, if !i128_eq(lv, rv) { i128_one() } else { i128_zero() }; }
        if lb { return false, false, i128_zero(); }
        if op == TK_LT { return true, true, if i128_lt(lv, rv) { i128_one() } else { i128_zero() }; }
        if op == TK_LTEQ { return true, true, if i128_le(lv, rv) { i128_one() } else { i128_zero() }; }
        if op == TK_GT { return true, true, if i128_gt(lv, rv) { i128_one() } else { i128_zero() }; }
        if op == TK_GTEQ { return true, true, if i128_ge(lv, rv) { i128_one() } else { i128_zero() }; }
        if op == TK_PLUS { let ok, r = i128_add(lv, rv); return ok, false, r; }
        if op == TK_MINUS { let ok, r = i128_sub(lv, rv); return ok, false, r; }
        if op == TK_MUL { let ok, r = i128_mul(lv, rv); return ok, false, r; }
        if op == TK_DIV {
            if i128_is_zero(rv) { return false, false, i128_zero(); }
            let ok, r = i128_div_trunc(lv, rv); return ok, false, r;
        }
        if op == TK_MOD {
            if i128_is_zero(rv) { return false, false, i128_zero(); }
            let ok, r = i128_mod_euclid(lv, rv); return ok, false, r;
        }
        if op == TK_BITAND || op == TK_BITOR || op == TK_XOR || op == TK_SHL || op == TK_SHR {
            let lu: u64 = if lv.neg { 0 - lv.lo } else { lv.lo };
            let ru: u64 = if rv.neg { 0 - rv.lo } else { rv.lo };
            let nt = vn_unwrap_ref(vn_node_ty(nid));
            let st = if nt != NO_ID && g_ast_types[nt as i64].kind == TY_INT { g_ast_types[nt as i64].storage } else { IS_I64 };
            let is_u = st == IS_U8 || st == IS_U16 || st == IS_U32 || st == IS_U64;
            var res_u: u64 = 0;
            if op == TK_BITAND { res_u = lu & ru; }
            else if op == TK_BITOR { res_u = lu | ru; }
            else if op == TK_XOR { res_u = lu ^ ru; }
            else if op == TK_SHL {
                if rv.neg || ru >= 64 { return false, false, i128_zero(); }
                res_u = lu << (ru as u32);
            } else {
                if rv.neg || ru >= 64 { return false, false, i128_zero(); }
                if is_u { res_u = lu >> (ru as u32); }
                else { res_u = ((lu as i64) >> (ru as u32)) as u64; }
            }
            let ok_m, mv = vn_compute_mask_storage(st, i128_from_u64(res_u));
            return ok_m, false, mv;
        }
        return false, false, i128_zero();
    }
    if k == NK_IFEXPR {
        let ok_c, cb, cv = vn_eval_compute_expr(n.a, var_vids, var_vals, var_is_b, revealed_fns, steps, depth + 1);
        if !ok_c || !cb { return false, false, i128_zero(); }
        if !i128_is_zero(cv) {
            return vn_eval_compute_expr(n.b, var_vids, var_vals, var_is_b, revealed_fns, steps, depth + 1);
        }
        if n.c == NO_ID { return false, false, i128_zero(); }
        return vn_eval_compute_expr(n.c, var_vids, var_vals, var_is_b, revealed_fns, steps, depth + 1);
    }
    if k == NK_BLOCK {
        let saved = var_vids.len;
        var si: u32 = 0;
        while si < n.b {
            let sid = g_ast_node_ids[(n.a + si) as i64];
            let sn = g_ast_nodes[sid as i64];
            if sn.kind == NK_RETURN && sn.b == 1 {
                let ok_r, rb, rv = vn_eval_compute_expr(g_ast_node_ids[sn.a as i64], var_vids, var_vals, var_is_b, revealed_fns, steps, depth + 1);
                var_vids.pop_n(var_vids.len - saved);
                var_vals.pop_n(var_vals.len - saved);
                var_is_b.pop_n(var_is_b.len - saved);
                return ok_r, rb, rv;
            }
            if sn.kind == NK_VARDECL {
                let vd = g_ast_vardecls[sn.b as i64];
                if vd.names_len == 1 && vd.inits_len == 1 {
                    let ok_v, vb, vv = vn_eval_compute_expr(g_ast_node_ids[vd.inits_off as i64], var_vids, var_vals, var_is_b, revealed_fns, steps, depth + 1);
                    if !ok_v {
                        var_vids.pop_n(var_vids.len - saved);
                        var_vals.pop_n(var_vals.len - saved);
                        var_is_b.pop_n(var_is_b.len - saved);
                        return false, false, i128_zero();
                    }
                    let lvid = if sid < g_tc_nsym.len { g_tc_nsym[sid as i64] } else { NO_ID };
                    if lvid != NO_ID {
                        var_vids.push(lvid);
                        var_vals.push(vv);
                        var_is_b.push(if vb { 1 } else { 0 });
                    }
                    si += 1;
                    continue;
                }
            }
            if sn.kind == NK_IFEXPR {
                let ok_c, cb, cv = vn_eval_compute_expr(sn.a, var_vids, var_vals, var_is_b, revealed_fns, steps, depth + 1);
                if !ok_c || !cb {
                    var_vids.pop_n(var_vids.len - saved);
                    var_vals.pop_n(var_vals.len - saved);
                    var_is_b.pop_n(var_is_b.len - saved);
                    return false, false, i128_zero();
                }
                let br = if !i128_is_zero(cv) { sn.b } else { sn.c };
                if br != NO_ID {
                    let ok_br, brb, brv = vn_eval_compute_expr(br, var_vids, var_vals, var_is_b, revealed_fns, steps, depth + 1);
                    if ok_br {
                        var_vids.pop_n(var_vids.len - saved);
                        var_vals.pop_n(var_vals.len - saved);
                        var_is_b.pop_n(var_is_b.len - saved);
                        return true, brb, brv;
                    }
                }
                si += 1;
                continue;
            }
            var_vids.pop_n(var_vids.len - saved);
            var_vals.pop_n(var_vals.len - saved);
            var_is_b.pop_n(var_is_b.len - saved);
            return false, false, i128_zero();
        }
        var ok_t = false; var tb = false; var tv = i128_zero();
        if n.c != NO_ID {
            ok_t, tb, tv = vn_eval_compute_expr(n.c, var_vids, var_vals, var_is_b, revealed_fns, steps, depth + 1);
        }
        var_vids.pop_n(var_vids.len - saved);
        var_vals.pop_n(var_vals.len - saved);
        var_is_b.pop_n(var_is_b.len - saved);
        return ok_t, tb, tv;
    }
    if k == NK_CALL {
        let cfid = vn_resolve_callee_fn(nid);
        if cfid == NO_ID || cfid >= g_ast_fns.len { return false, false, i128_zero(); }
        let cf = g_ast_fns[cfid as i64];
        let cd = g_ast_calls[n.b as i64];
        if vn_is_std_math_fn(cf) {
            let nm = ast_str(cf.name);
            if cd.args_len == 2 && (sh_bytes_eq(nm, "min") || sh_bytes_eq(nm, "max")) {
                let ok0, b0, v0 = vn_eval_compute_expr(g_ast_node_ids[cd.args_off as i64], var_vids, var_vals, var_is_b, revealed_fns, steps, depth + 1);
                let ok1, b1, v1 = vn_eval_compute_expr(g_ast_node_ids[(cd.args_off + 1) as i64], var_vids, var_vals, var_is_b, revealed_fns, steps, depth + 1);
                if !ok0 || !ok1 || b0 || b1 { return false, false, i128_zero(); }
                let pick0 = if sh_bytes_eq(nm, "min") { i128_le(v0, v1) } else { i128_ge(v0, v1) };
                return true, false, if pick0 { v0 } else { v1 };
            }
            if cd.args_len == 1 && sh_bytes_eq(nm, "abs") {
                let ok0, b0, v0 = vn_eval_compute_expr(g_ast_node_ids[cd.args_off as i64], var_vids, var_vals, var_is_b, revealed_fns, steps, depth + 1);
                if !ok0 || b0 { return false, false, i128_zero(); }
                return true, false, if v0.neg { i128_neg(v0) } else { v0 };
            }
        }
        if (cf.flags & FNF_EXTERN) != 0 || cf.body == NO_ID || (cf.flags2 & FNF2_PROOF) != 0 {
            return false, false, i128_zero();
        }
        if (cf.flags2 & FNF2_OPAQUE) != 0 {
            var rev_ok = false;
            var ri: i64 = 0;
            while ri < revealed_fns.len {
                if revealed_fns[ri] == cfid { rev_ok = true; break; }
                ri += 1;
            }
            if !rev_ok { return false, false, i128_zero(); }
        }
        let is_ok_fn = (cf.flags & (FNF_SPEC | FNF_PURE)) != 0;
        if !is_ok_fn { return false, false, i128_zero(); }
        let csp = vn_find_primary_spec(cfid);
        if csp == NO_ID { return false, false, i128_zero(); }
        let sp = g_tc_specs[csp as i64];
        let has_recv = n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_DOT &&
                       g_ast_nodes[n.a as i64].a != NO_ID && (g_ast_nodes[n.a as i64].flags & NF_FLAG0) == 0 &&
                       (cd.args_len + 1) == sp.params_len;
        let total_a = if has_recv { cd.args_len + 1 } else { cd.args_len };
        if total_a != sp.params_len || total_a > 8 { return false, false, i128_zero(); }
        var a_vals: I128[8] = [I128 {}; 8];
        var a_bool: u8[8]   = [0; 8];
        var ai:     u32     = 0;
        while ai < total_a {
            let an = if has_recv && ai == 0 { g_ast_nodes[n.a as i64].a }
                     else { g_ast_node_ids[(cd.args_off + (if has_recv { ai - 1 } else { ai })) as i64] };
            let ok_a, ab, av = vn_eval_compute_expr(an, var_vids, var_vals, var_is_b, revealed_fns, steps, depth + 1);
            if !ok_a { return false, false, i128_zero(); }
            a_vals[ai as i64] = av;
            a_bool[ai as i64] = if ab { 1 } else { 0 };
            ai += 1;
        }
        let saved = var_vids.len;
        ai = 0;
        while ai < total_a {
            var_vids.push(g_tc_var_ids[(sp.params_off + ai) as i64]);
            var_vals.push(a_vals[ai as i64]);
            var_is_b.push(a_bool[ai as i64]);
            ai += 1;
        }
        let ok_res, rb, rv = vn_eval_compute_expr(sp.body, var_vids, var_vals, var_is_b, revealed_fns, steps, depth + 1);
        var_vids.pop_n(var_vids.len - saved);
        var_vals.pop_n(var_vals.len - saved);
        var_is_b.pop_n(var_is_b.len - saved);
        return ok_res, rb, rv;
    }
    return false, false, i128_zero();
}

fn vn_eval_compute_bool(nid: u32, revealed_fns: const u32[:]) -> bool, bool {
    var var_vids: u32[>..]  = [];
    var var_vals: I128[>..] = [];
    var var_is_b: u8[>..]   = [];
    var steps:    i64       = 0;
    let ok, is_b, v = vn_eval_compute_expr(nid, var_vids, var_vals, var_is_b, revealed_fns, steps, 0);
    if !ok || !is_b { return false, false; }
    return true, !i128_is_zero(v);
}

// ============================================================================
// M2.1b: Pure-K Isolated `by(bit_vector)` Decision Procedure
// ============================================================================

fn vn_bv_type_width(tid: u32) -> bool, u8, bool {
    let ut = vn_unwrap_ref(tid);
    if ut == NO_ID || ut >= g_ast_types.len { return false, 0, false; }
    let t = g_ast_types[ut as i64];
    if t.kind == TY_BOOL { return true, 1, false; }
    if t.kind != TY_INT { return false, 0, false; }
    if t.storage == IS_U8 { return true, 8, false; }
    if t.storage == IS_I8 { return true, 8, true; }
    if t.storage == IS_U16 { return true, 16, false; }
    if t.storage == IS_I16 { return true, 16, true; }
    if t.storage == IS_U32 { return true, 32, false; }
    if t.storage == IS_I32 { return true, 32, true; }
    if t.storage == IS_U64 { return true, 64, false; }
    if t.storage == IS_I64 { return true, 64, true; }
    return false, 0, false;
}

// A comparison returns bool. Its operands still need their common integer
// width before either equality or ordering can inspect the bit patterns.
fn vn_bv_common_width(a: u8, b: u8) -> u8
    requires 1 <= a && a <= 64 && 1 <= b && b <= 64
    ensures covers: result >= a && result >= b
    ensures minimal: result == a || result == b
{
    return if a >= b { a } else { b };
}

pure fn vn_bv_mask(bits: u8) -> u64 {
    if bits >= 64 { return 0xFFFFFFFFFFFFFFFF; }
    if bits == 0 { return 0; }
    return ((1 as u64) << bits) - 1;
}

pure fn vn_bv_sign_bit(bits: u8) -> u64
    requires bits == 8 || bits == 16 || bits == 32 || bits == 64
    ensures nonzero: result != 0
{
    if bits == 8 { return 0x80; }
    if bits == 16 { return 0x8000; }
    if bits == 32 { return 0x80000000; }
    return 0x8000000000000000;
}

pure fn vn_bv_shift_count_valid(raw: u64, target_w: u8) -> bool
    requires 1 <= target_w && target_w <= 64
    ensures in_range: result == (raw < target_w)
{
    return raw < target_w;
}

pure fn vn_bv_div_valid(esg: bool, ew: u8, lu: u64, ru: u64) -> bool
    requires ew == 8 || ew == 16 || ew == 32 || ew == 64
    ensures nonzero: !result || ru > 0
{
    if ru == 0 { return false; }
    if !esg { return true; }
    let mask = vn_bv_mask(ew);
    let sbit = vn_bv_sign_bit(ew);
    if ru == mask && lu == sbit { return false; }
    return true;
}

fn vn_bv_sext(v: u64, bits: u8) -> i64 {
    if bits >= 64 { return v as i64; }
    let m = vn_bv_mask(bits);
    let mv = v & m;
    let sbit: u64 = (1 as u64) << (bits - 1);
    if (mv & sbit) != 0 { return (mv | (~m)) as i64; }
    return mv as i64;
}

// Unwrap single-expression blocks (such as `if cond { expr } else { expr }` branches).
fn vn_bv_unwrap_expr(nid: u32) -> u32 {
    var cur = nid;
    var steps: i64 = 0;
    while steps < 16 && cur != NO_ID && cur < g_ast_nodes.len &&
          g_ast_nodes[cur as i64].kind == NK_BLOCK &&
          g_ast_nodes[cur as i64].b == 0 && g_ast_nodes[cur as i64].c != NO_ID
        invariant steps >= 0 && steps <= 16
    {
        cur = g_ast_nodes[cur as i64].c;
        steps += 1;
    }
    return cur;
}

recursive fn vn_collect_bv_vars(nid0: u32, vids: u32[>..]&, widths: u8[>..]&, signeds: u8[>..]&,
                                pure_bitwise: bool&, ok: bool&) {
    let nid = vn_bv_unwrap_expr(nid0);
    if !ok || nid == NO_ID || nid >= g_ast_nodes.len { return; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_INTLIT || k == NK_BOOLLIT { return; }
    if k == NK_IDENT {
        let vid = if nid < g_tc_nsym.len { g_tc_nsym[nid as i64] } else { NO_ID };
        let ok_c, _, _ = vn_compute_lookup_const(vid, n.text);
        if ok_c { return; }
        if vid == NO_ID { ok = false; return; }
        let wt, w, sg = vn_bv_type_width(g_tc_vars[vid as i64].type_id);
        if !wt { ok = false; return; }
        var i: i64 = 0;
        while i < vids.len {
            if vids[i] == vid { return; }
            i += 1;
        }
        if vids.len >= 6 { ok = false; return; }
        vids.push(vid);
        widths.push(w);
        signeds.push(if sg { 1 } else { 0 });
        return;
    }
    if k == NK_UNARY {
        if n.op == TK_MINUS { pure_bitwise = false; }
        else if n.op != TK_NOT && n.op != TK_BITNOT { ok = false; return; }
        vn_collect_bv_vars(n.a, vids, widths, signeds, pure_bitwise, ok);
        return;
    }
    if k == NK_ASCAST {
        pure_bitwise = false;
        let wt, _, _ = vn_bv_type_width(vn_node_ty(nid));
        if !wt { ok = false; return; }
        vn_collect_bv_vars(n.a, vids, widths, signeds, pure_bitwise, ok);
        return;
    }
    if k == NK_BINARY {
        let op = n.op;
        if op == TK_PLUS || op == TK_MINUS || op == TK_MUL || op == TK_DIV || op == TK_MOD ||
           op == TK_SHL || op == TK_SHR || op == TK_LT || op == TK_LTEQ || op == TK_GT || op == TK_GTEQ {
            pure_bitwise = false;
        } else if op != TK_BITAND && op != TK_BITOR && op != TK_XOR &&
                  op != TK_EQ && op != TK_NEQ && op != TK_ANDAND && op != TK_OROR {
            ok = false;
            return;
        }
        vn_collect_bv_vars(n.a, vids, widths, signeds, pure_bitwise, ok);
        vn_collect_bv_vars(n.b, vids, widths, signeds, pure_bitwise, ok);
        return;
    }
    if k == NK_IFEXPR {
        pure_bitwise = false;
        vn_collect_bv_vars(n.a, vids, widths, signeds, pure_bitwise, ok);
        vn_collect_bv_vars(n.b, vids, widths, signeds, pure_bitwise, ok);
        vn_collect_bv_vars(n.c, vids, widths, signeds, pure_bitwise, ok);
        return;
    }
    ok = false;
}

recursive fn vn_eval_bv_slice(nid: u32, vids: const u32[:], bit_assign: u32, bit_pos: u8) -> bool, u8 {
    if nid == NO_ID || nid >= g_ast_nodes.len { return false, 0; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_INTLIT {
        let b: u8 = ((vn_intlit_u64(n) >> bit_pos) & 1) as u8;
        return true, b;
    }
    if k == NK_BOOLLIT {
        return true, if (n.flags & NF_FLAG0) != 0 { 1 } else { 0 };
    }
    if k == NK_IDENT {
        let vid = if nid < g_tc_nsym.len { g_tc_nsym[nid as i64] } else { NO_ID };
        let ok_c, _, vc = vn_compute_lookup_const(vid, n.text);
        if ok_c {
            let raw: u64 = if vc.neg { 0 - vc.lo } else { vc.lo };
            return true, ((raw >> bit_pos) & 1) as u8;
        }
        var i: i64 = 0;
        while i < vids.len {
            if vids[i] == vid { return true, ((bit_assign >> (i as u32)) & 1) as u8; }
            i += 1;
        }
        return false, 0;
    }
    if k == NK_UNARY {
        let ok_a, va = vn_eval_bv_slice(n.a, vids, bit_assign, bit_pos);
        if !ok_a { return false, 0; }
        if n.op == TK_BITNOT || n.op == TK_NOT { return true, 1 - va; }
        return false, 0;
    }
    if k == NK_BINARY {
        let ok_l, vl = vn_eval_bv_slice(n.a, vids, bit_assign, bit_pos);
        let ok_r, vr = vn_eval_bv_slice(n.b, vids, bit_assign, bit_pos);
        if !ok_l || !ok_r { return false, 0; }
        if n.op == TK_BITAND || n.op == TK_ANDAND { return true, vl & vr; }
        if n.op == TK_BITOR || n.op == TK_OROR { return true, vl | vr; }
        if n.op == TK_XOR { return true, vl ^ vr; }
        // Nested equality reduces a whole word to one boolean. Only the
        // outer equality in vn_prove_bv_bitslice may be split across bits.
        // Fall back to whole-value evaluation for nested comparisons.
    }
    return false, 0;
}

recursive fn vn_prove_bv_bitslice(nid: u32, vids: const u32[:], widths: const u8[:]) -> u8 {
    if nid == NO_ID || nid >= g_ast_nodes.len { return 3; }
    let n = g_ast_nodes[nid as i64];
    if n.kind == NK_BINARY && n.op == TK_ANDAND {
        let r1 = vn_prove_bv_bitslice(n.a, vids, widths);
        if r1 != 1 { return r1; }
        return vn_prove_bv_bitslice(n.b, vids, widths);
    }
    if n.kind == NK_BINARY && n.op == TK_EQ {
        let ok_w, w, _ = vn_bv_type_width(vn_node_ty(n.a));
        if !ok_w || w == 0 { return 3; }
        let ok_w2, w2, _ = vn_bv_type_width(vn_node_ty(n.b));
        if !ok_w2 || w != w2 { return 3; }
        var vi: i64 = 0;
        while vi < vids.len {
            if widths[vi] != w { return 3; }
            vi += 1;
        }
        let ncomb: u32 = (1 as u32) << (vids.len as u32);
        var bp: u8 = 0;
        while bp < w {
            var m: u32 = 0;
            while m < ncomb {
                let ok_l, vl = vn_eval_bv_slice(n.a, vids, m, bp);
                let ok_r, vr = vn_eval_bv_slice(n.b, vids, m, bp);
                if !ok_l || !ok_r { return 3; }
                if vl != vr { return 2; }
                m += 1;
            }
            bp += 1;
        }
        return 1;
    }
    return 3;
}

recursive fn vn_eval_bv_concrete(nid0: u32, vids: const u32[:], vals: const u64[:],
                                 dom_err: bool&) -> bool, bool, u64, u8, bool {
    let nid = vn_bv_unwrap_expr(nid0);
    if nid == NO_ID || nid >= g_ast_nodes.len { return false, false, 0, 0, false; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_INTLIT {
        let ok_w, w, sg = vn_bv_type_width(vn_node_ty(nid));
        let ew: u8 = if ok_w { w } else { 64 };
        return true, false, vn_intlit_u64(n) & vn_bv_mask(ew), ew, sg;
    }
    if k == NK_BOOLLIT {
        return true, true, if (n.flags & NF_FLAG0) != 0 { 1 } else { 0 }, 1, false;
    }
    if k == NK_IDENT {
        let vid = if nid < g_tc_nsym.len { g_tc_nsym[nid as i64] } else { NO_ID };
        let ok_c, is_bc, vc = vn_compute_lookup_const(vid, n.text);
        if ok_c {
            if is_bc { return true, true, if i128_is_zero(vc) { 0 } else { 1 }, 1, false; }
            let ok_w, w, sg = vn_bv_type_width(vn_node_ty(nid));
            let ew:  u8  = if ok_w { w } else { 64 };
            let raw: u64 = if vc.neg { 0 - vc.lo } else { vc.lo };
            return true, false, raw & vn_bv_mask(ew), ew, sg;
        }
        var i: i64 = 0;
        while i < vids.len {
            if vids[i] == vid {
                let ok_w, w, sg = vn_bv_type_width(g_tc_vars[vid as i64].type_id);
                if !ok_w { return false, false, 0, 0, false; }
                return true, w == 1, vals[i] & vn_bv_mask(w), w, sg;
            }
            i += 1;
        }
        return false, false, 0, 0, false;
    }
    if k == NK_UNARY {
        let ok_a, ab, av, aw, asg = vn_eval_bv_concrete(n.a, vids, vals, dom_err);
        if !ok_a { return false, false, 0, 0, false; }
        if n.op == TK_NOT { return ab, true, if av == 0 { 1 } else { 0 }, 1, false; }
        if ab { return false, false, 0, 0, false; }
        let m = vn_bv_mask(aw);
        if n.op == TK_BITNOT { return true, false, (~av) & m, aw, asg; }
        if n.op == TK_MINUS { return true, false, (0 - av) & m, aw, asg; }
        return false, false, 0, 0, false;
    }
    if k == NK_ASCAST {
        let ok_a, ab, av, aw, asg = vn_eval_bv_concrete(n.a, vids, vals, dom_err);
        if !ok_a { return false, false, 0, 0, false; }
        let ok_w, dw, dsg = vn_bv_type_width(vn_cast_dst_ty(nid));
        if !ok_w || dw == 1 { return false, false, 0, 0, false; }
        let extended: u64 = if !ab && asg && dw > aw { vn_bv_sext(av, aw) as u64 } else { av };
        return true, false, extended & vn_bv_mask(dw), dw, dsg;
    }
    if k == NK_IFEXPR {
        let ok_c, cb, cv, _, _ = vn_eval_bv_concrete(n.a, vids, vals, dom_err);
        if !ok_c || !cb { return false, false, 0, 0, false; }
        return vn_eval_bv_concrete(if cv != 0 { n.b } else { n.c }, vids, vals, dom_err);
    }
    if k == NK_BINARY {
        let op = n.op;
        if op == TK_ANDAND || op == TK_OROR {
            let ok_l, lb, lv, _, _ = vn_eval_bv_concrete(n.a, vids, vals, dom_err);
            if !ok_l || !lb { return false, false, 0, 0, false; }
            if op == TK_ANDAND && lv == 0 { return true, true, 0, 1, false; }
            if op == TK_OROR && lv != 0 { return true, true, 1, 1, false; }
            let ok_r, rb, rv, _, _ = vn_eval_bv_concrete(n.b, vids, vals, dom_err);
            if !ok_r || !rb { return false, false, 0, 0, false; }
            return true, true, if rv != 0 { 1 } else { 0 }, 1, false;
        }
        let ok_l, lb, lv, lw, lsg = vn_eval_bv_concrete(n.a, vids, vals, dom_err);
        if !ok_l { return false, false, 0, 0, false; }
        let ok_r, rb, rv, rw, rsg = vn_eval_bv_concrete(n.b, vids, vals, dom_err);
        if !ok_r || lb != rb { return false, false, 0, 0, false; }
        let ok_tw, tw, tsg = vn_bv_type_width(vn_node_ty(nid));
        if op == TK_SHL || op == TK_SHR {
            if lb { return false, false, 0, 0, false; }
            let sw: u8 = if ok_tw && tw > 1 { tw } else { lw };
            let ssg = if ok_tw && tw > 1 { tsg } else { lsg };
            if sw < 2 || sw > 64 { return false, false, 0, 0, false; }
            let sm = vn_bv_mask(sw);
            let sl = if lsg && sw > lw { (vn_bv_sext(lv, lw) as u64) & sm } else { lv & sm };
            let full_rv = rv & vn_bv_mask(rw);
            if !vn_bv_shift_count_valid(full_rv, sw) {
                dom_err = true;
                return false, false, 0, 0, false;
            }
            if op == TK_SHL {
                return true, false, (sl << (full_rv as u32)) & sm, sw, ssg;
            }
            if ssg {
                let ls = vn_bv_sext(sl, sw);
                return true, false, ((ls >> (full_rv as u32)) as u64) & sm, sw, ssg;
            }
            return true, false, (sl >> (full_rv as u32)) & sm, sw, ssg;
        }
        let ew: u8 = if ok_tw && tw > 1 { tw } else { vn_bv_common_width(lw, rw) };
        let esg = if ok_tw && tw > 1 { tsg } else { lsg || rsg };
        let m = vn_bv_mask(ew);
        let lu = if lsg && ew > lw { (vn_bv_sext(lv, lw) as u64) & m } else { lv & m };
        let ru = if rsg && ew > rw { (vn_bv_sext(rv, rw) as u64) & m } else { rv & m };
        if op == TK_EQ { return true, true, if lu == ru { 1 } else { 0 }, 1, false; }
        if op == TK_NEQ { return true, true, if lu != ru { 1 } else { 0 }, 1, false; }
        if lb || ew < 2 || ew > 64 { return false, false, 0, 0, false; }
        if op == TK_LT || op == TK_LTEQ || op == TK_GT || op == TK_GTEQ {
            var res_b = false;
            if esg {
                let ls = vn_bv_sext(lu, ew);
                let rs = vn_bv_sext(ru, ew);
                res_b = if op == TK_LT { ls < rs } else if op == TK_LTEQ { ls <= rs } else if op == TK_GT { ls > rs } else { ls >= rs };
            } else {
                res_b = if op == TK_LT { lu < ru } else if op == TK_LTEQ { lu <= ru } else if op == TK_GT { lu > ru } else { lu >= ru };
            }
            return true, true, if res_b { 1 } else { 0 }, 1, false;
        }
        if op == TK_BITAND { return true, false, (lu & ru) & m, ew, esg; }
        if op == TK_BITOR { return true, false, (lu | ru) & m, ew, esg; }
        if op == TK_XOR { return true, false, (lu ^ ru) & m, ew, esg; }
        if op == TK_PLUS { return true, false, (lu + ru) & m, ew, esg; }
        if op == TK_MINUS { return true, false, (lu - ru) & m, ew, esg; }
        if op == TK_MUL { return true, false, (lu * ru) & m, ew, esg; }
        if op == TK_DIV {
            if ew != 8 && ew != 16 && ew != 32 && ew != 64 { return false, false, 0, 0, false; }
            if !vn_bv_div_valid(esg, ew, lu, ru) {
                dom_err = true;
                return false, false, 0, 0, false;
            }
            if esg {
                let ls = vn_bv_sext(lu, ew);
                let rs = vn_bv_sext(ru, ew);
                return true, false, ((ls / rs) as u64) & m, ew, esg;
            }
            return true, false, (lu / ru) & m, ew, esg;
        }
        if op == TK_MOD {
            if ew != 8 && ew != 16 && ew != 32 && ew != 64 { return false, false, 0, 0, false; }
            if !vn_bv_div_valid(esg, ew, lu, ru) {
                dom_err = true;
                return false, false, 0, 0, false;
            }
            if esg {
                let ls = vn_bv_sext(lu, ew);
                let rs = vn_bv_sext(ru, ew);
                return true, false, ((ls % rs) as u64) & m, ew, esg;
            }
            return true, false, (lu % ru) & m, ew, esg;
        }
    }
    return false, false, 0, 0, false;
}

fn vn_bv_const_u64(nid: u32) -> bool, u64 {
    if nid == NO_ID || nid >= g_ast_nodes.len { return false, 0; }
    let n = g_ast_nodes[nid as i64];
    if n.kind == NK_INTLIT { return true, vn_intlit_u64(n); }
    if n.kind == NK_IDENT {
        let vid = if nid < g_tc_nsym.len { g_tc_nsym[nid as i64] } else { NO_ID };
        let ok_c, is_b, vc = vn_compute_lookup_const(vid, n.text);
        if ok_c && !is_b && !vc.neg { return true, vc.lo; }
    }
    return false, 0;
}

fn vn_bv_same_ident(a: u32, b: u32) -> bool {
    if a == NO_ID || b == NO_ID || a >= g_ast_nodes.len || b >= g_ast_nodes.len { return false; }
    if g_ast_nodes[a as i64].kind != NK_IDENT || g_ast_nodes[b as i64].kind != NK_IDENT { return false; }
    if a >= g_tc_nsym.len || b >= g_tc_nsym.len { return false; }
    return g_tc_nsym[a as i64] != NO_ID && g_tc_nsym[a as i64] == g_tc_nsym[b as i64];
}

// Conservatively verify that no partial div/mod/out-of-range shift hides inside an algebraic rule match.
recursive fn vn_bv_expr_always_total(nid0: u32) -> bool {
    let nid = vn_bv_unwrap_expr(nid0);
    if nid == NO_ID || nid >= g_ast_nodes.len { return false; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_IDENT || k == NK_INTLIT || k == NK_BOOLLIT { return true; }
    if k == NK_UNARY || k == NK_ASCAST { return vn_bv_expr_always_total(n.a); }
    if k == NK_IFEXPR {
        return vn_bv_expr_always_total(n.a) && vn_bv_expr_always_total(n.b) && vn_bv_expr_always_total(n.c);
    }
    if k == NK_BINARY {
        if n.op == TK_DIV || n.op == TK_MOD { return false; }
        if n.op == TK_SHL || n.op == TK_SHR {
            let ok_w, wt, _ = vn_bv_type_width(vn_node_ty(n.a));
            let ok_s, sv = vn_bv_const_u64(n.b);
            if !ok_w || !ok_s || sv >= wt { return false; }
            return vn_bv_expr_always_total(n.a);
        }
        return vn_bv_expr_always_total(n.a) && vn_bv_expr_always_total(n.b);
    }
    return false;
}

recursive fn vn_prove_bv_algebraic(nid: u32) -> bool {
    if nid == NO_ID || nid >= g_ast_nodes.len { return false; }
    if !vn_bv_expr_always_total(nid) { return false; }
    let n = g_ast_nodes[nid as i64];
    if n.kind != NK_BINARY { return false; }
    let op = n.op;
    if op == TK_ANDAND { return vn_prove_bv_algebraic(n.a) && vn_prove_bv_algebraic(n.b); }
    let l = g_ast_nodes[n.a as i64];
    let r = g_ast_nodes[n.b as i64];
    if (op == TK_LTEQ || op == TK_LT) && l.kind == NK_BINARY && l.op == TK_BITAND {
        let ok_w, wt, sg = vn_bv_type_width(vn_node_ty(n.a));
        let ok_m1, m1 = vn_bv_const_u64(l.b);
        let ok_m0, m0 = vn_bv_const_u64(l.a);
        let ok_c, cv = vn_bv_const_u64(n.b);
        if ok_w && ok_c && (ok_m1 || ok_m0) {
            let mask = if ok_m1 { m1 } else { m0 };
            if !sg {
                if op == TK_LTEQ && mask <= cv { return true; }
                if op == TK_LT && mask < cv { return true; }
            } else {
                let sbit: u64 = if wt > 1 { (1 as u64) << (wt - 1) } else { 0 };
                if sbit != 0 && (mask & sbit) == 0 && (cv & sbit) == 0 {
                    if op == TK_LTEQ && mask <= cv { return true; }
                    if op == TK_LT && mask < cv { return true; }
                }
            }
        }
        if ok_w && !sg && op == TK_LTEQ && (vn_bv_same_ident(l.a, n.b) || vn_bv_same_ident(l.b, n.b)) {
            return true;
        }
    }
    if op == TK_GTEQ && l.kind == NK_BINARY && l.op == TK_BITAND {
        let ok_c, cv = vn_bv_const_u64(n.b);
        let ok_w, wt, sg = vn_bv_type_width(vn_node_ty(n.a));
        let ok_m1, m1 = vn_bv_const_u64(l.b);
        let ok_m0, m0 = vn_bv_const_u64(l.a);
        if ok_w && ok_c && cv == 0 {
            if !sg { return true; }
            if ok_m1 || ok_m0 {
                let mask = if ok_m1 { m1 } else { m0 };
                let sbit: u64 = (1 as u64) << (wt - 1);
                if (mask & sbit) == 0 { return true; }
            }
        }
    }
    if op == TK_GTEQ && l.kind == NK_BINARY && l.op == TK_BITOR {
        let ok_w, _, sg = vn_bv_type_width(vn_node_ty(n.a));
        if ok_w && !sg && (vn_bv_same_ident(l.a, n.b) || vn_bv_same_ident(l.b, n.b)) { return true; }
    }
    if (op == TK_LTEQ || op == TK_LT) && l.kind == NK_BINARY && l.op == TK_SHR {
        let ok_w, wt, sg = vn_bv_type_width(vn_node_ty(n.a));
        let ok_s, sv = vn_bv_const_u64(l.b);
        let ok_c, cv = vn_bv_const_u64(n.b);
        if ok_w && !sg && ok_s && ok_c && sv < wt {
            let max_s = vn_bv_mask(wt) >> (sv as u32);
            if op == TK_LTEQ && max_s <= cv { return true; }
            if op == TK_LT && max_s < cv { return true; }
        }
    }
    if op == TK_EQ && l.kind == NK_BINARY && l.op == TK_SHR && r.kind == NK_BINARY && r.op == TK_BITAND {
        let ll = g_ast_nodes[l.a as i64];
        let ok_w, wt, sg = vn_bv_type_width(vn_node_ty(n.a));
        if ok_w && !sg && ll.kind == NK_BINARY && ll.op == TK_SHL {
            let ok_s1, s1 = vn_bv_const_u64(ll.b);
            let ok_s2, s2 = vn_bv_const_u64(l.b);
            let ok_m, mv = vn_bv_const_u64(r.b);
            if ok_s1 && ok_s2 && ok_m && s1 == s2 && s1 < wt && vn_bv_same_ident(ll.a, r.a) {
                let want_m = vn_bv_mask(wt) >> (s1 as u32);
                if mv == want_m { return true; }
            }
        }
    }
    if op == TK_EQ && l.kind == NK_BINARY && l.op == TK_PLUS && r.kind == NK_BINARY && r.op == TK_PLUS {
        let la = g_ast_nodes[l.a as i64];
        let lb = g_ast_nodes[l.b as i64];
        if la.kind == NK_BINARY && la.op == TK_XOR && lb.kind == NK_BINARY && lb.op == TK_SHL {
            let ok_one, onev = vn_bv_const_u64(lb.b);
            let carry = g_ast_nodes[lb.a as i64];
            if ok_one && onev == 1 && carry.kind == NK_BINARY && carry.op == TK_BITAND {
                let m_ab = vn_bv_same_ident(la.a, r.a) && vn_bv_same_ident(la.b, r.b) &&
                           vn_bv_same_ident(carry.a, r.a) && vn_bv_same_ident(carry.b, r.b);
                if m_ab { return true; }
            }
        }
    }
    if op == TK_EQ && l.kind == NK_BINARY && l.op == TK_SHL && r.kind == NK_BINARY && r.op == TK_BITAND {
        let ll = g_ast_nodes[l.a as i64];
        let ok_w, wt, sg = vn_bv_type_width(vn_node_ty(n.a));
        if ok_w && !sg && ll.kind == NK_BINARY && ll.op == TK_SHR {
            let ok_s1, s1 = vn_bv_const_u64(ll.b);
            let ok_s2, s2 = vn_bv_const_u64(l.b);
            let ok_m, mv = vn_bv_const_u64(r.b);
            if ok_s1 && ok_s2 && ok_m && s1 == s2 && s1 < wt && vn_bv_same_ident(ll.a, r.a) {
                let want_m = vn_bv_mask(wt) & (~vn_bv_mask(s1 as u8));
                if mv == want_m { return true; }
            }
        }
    }
    return false;
}

fn vn_prove_bit_vector(cond_nid: u32) -> u8 {
    var vids:    u32[>..] = [];
    var widths:  u8[>..]  = [];
    var signeds: u8[>..]  = [];
    var pure_bw = true;
    var ok = true;
    vn_collect_bv_vars(cond_nid, vids, widths, signeds, pure_bw, ok);
    if !ok { return 3; }

    if vids.len == 0 {
        var empty_v: u64[>..] = [];
        var dom_err = false;
        let ok_e, is_b, v, _, _ = vn_eval_bv_concrete(cond_nid, vids[..], empty_v[..], dom_err);
        if dom_err { return 2; }
        if !ok_e || !is_b { return 3; }
        return if v != 0 { 1 } else { 2 };
    }

    if pure_bw {
        let bs_r = vn_prove_bv_bitslice(cond_nid, vids[..], widths[..]);
        if bs_r == 1 || bs_r == 2 { return bs_r; }
    }

    if vids.len == 1 && (widths[0] == 1 || widths[0] == 8 || widths[0] == 16) {
        let lim: u64 = (1 as u64) << widths[0];
        var vals: u64[1] = [0];
        var x:    u64    = 0;
        while x < lim {
            vals[0] = x;
            var dom_err = false;
            let ok_e, is_b, v, _, _ = vn_eval_bv_concrete(cond_nid, vids[..], vals[..], dom_err);
            if dom_err { return 2; }
            if !ok_e || !is_b { return 3; }
            if v == 0 { return 2; }
            x += 1;
        }
        return 1;
    }
    if vids.len == 2 && widths[0] <= 8 && widths[1] <= 8 {
        let l0: u64 = (1 as u64) << widths[0];
        let l1: u64 = (1 as u64) << widths[1];
        var vals: u64[2] = [0, 0];
        var x0:   u64    = 0;
        while x0 < l0 {
            vals[0] = x0;
            var x1: u64 = 0;
            while x1 < l1 {
                vals[1] = x1;
                var dom_err = false;
                let ok_e, is_b, v, _, _ = vn_eval_bv_concrete(cond_nid, vids[..], vals[..], dom_err);
                if dom_err { return 2; }
                if !ok_e || !is_b { return 3; }
                if v == 0 { return 2; }
                x1 += 1;
            }
            x0 += 1;
        }
        return 1;
    }

    var rng:    u64    = 0x9E3779B97F4A7C15;
    var vals_f: u64[6] = [0, 0, 0, 0, 0, 0];
    let nvars = vids.len;
    var trial: i64 = 0;
    while trial < 128 {
        var vi: i64 = 0;
        while vi < nvars {
            let m = vn_bv_mask(widths[vi]);
            if trial == 0 { vals_f[vi] = 0; }
            else if trial == 1 { vals_f[vi] = 1 & m; }
            else if trial == 2 { vals_f[vi] = m; }
            else if trial == 3 { vals_f[vi] = ((1 as u64) << (widths[vi] - 1)) & m; }
            else if trial == 4 { vals_f[vi] = 0x5555555555555555 & m; }
            else if trial == 5 { vals_f[vi] = 0xAAAAAAAAAAAAAAAA & m; }
            else {
                rng = rng ^ (rng << 13);
                rng = rng ^ (rng >> 7);
                rng = rng ^ (rng << 17);
                vals_f[vi] = rng & m;
            }
            vi += 1;
        }
        var dom_err = false;
        let ok_e, is_b, v, _, _ = vn_eval_bv_concrete(cond_nid, vids[..], vals_f[0..nvars], dom_err);
        if dom_err { return 2; }
        if ok_e && is_b && v == 0 { return 2; }
        trial += 1;
    }

    if vn_prove_bv_algebraic(cond_nid) { return 1; }
    return 3;
}

fn vn_tr_std_math_call(ctx: VnCtx&, nid: u32, cf: AstFn, cd: AstCall) -> u32 {
    if !vn_is_std_math_fn(cf) { return NO_ID; }
    let rty = vn_unwrap_ref(vn_node_ty(nid));
    if rty == NO_ID || rty >= g_ast_types.len { return NO_ID; }
    let rk = g_ast_types[rty as i64].kind;
    if rk != TY_INT && rk != TY_FLT { return NO_ID; }
    let nm = ast_str(cf.name);
    if cd.args_len == 2 && (sh_bytes_eq(nm, "min") || sh_bytes_eq(nm, "max")) {
        var a = vn_tr_expr(ctx, g_ast_node_ids[cd.args_off as i64]);
        var b = vn_tr_expr(ctx, g_ast_node_ids[(cd.args_off + 1) as i64]);
        if a == NO_ID || b == NO_ID { return NO_ID; }
        a = vn_opt_deref(ctx, a);
        b = vn_opt_deref(ctx, b);
        let cmp = if sh_bytes_eq(nm, "min") { vn_mk_bin(ctx, VN_LT, b, a) } else { vn_mk_bin(ctx, VN_LT, a, b) };
        return vn_mk_ite_val(ctx, cmp, b, a);
    }
    if cd.args_len == 1 && sh_bytes_eq(nm, "abs") {
        var x = vn_tr_expr(ctx, g_ast_node_ids[cd.args_off as i64]);
        if x == NO_ID { return NO_ID; }
        x = vn_opt_deref(ctx, x);
        if rk == TY_INT {
            let ok_b, lo_b, _ = vn_storage_bounds(g_ast_types[rty as i64].storage);
            if ok_b && lo_b.neg {
                vn_add_ovf(ctx, vn_mk_bin(ctx, VN_GT, x, vn_mk_int(ctx, lo_b)));
            }
        }
        let cond = vn_mk_bin(ctx, VN_LT, x, vn_mk_int(ctx, i128_zero()));
        return vn_mk_ite_val(ctx, cond, vn_mk_un(ctx, VN_NEG, x), x);
    }
    if cd.args_len == 3 && sh_bytes_eq(nm, "clamp") {
        var x = vn_tr_expr(ctx, g_ast_node_ids[cd.args_off as i64]);
        var lo = vn_tr_expr(ctx, g_ast_node_ids[(cd.args_off + 1) as i64]);
        var hi = vn_tr_expr(ctx, g_ast_node_ids[(cd.args_off + 2) as i64]);
        if x == NO_ID || lo == NO_ID || hi == NO_ID { return NO_ID; }
        x = vn_opt_deref(ctx, x);
        lo = vn_opt_deref(ctx, lo);
        hi = vn_opt_deref(ctx, hi);
        let c_hi = vn_mk_bin(ctx, VN_LT, hi, x);
        let mid_v = vn_mk_ite_val(ctx, c_hi, hi, x);
        let c_lo = vn_mk_bin(ctx, VN_LT, x, lo);
        return vn_mk_ite_val(ctx, c_lo, lo, mid_v);
    }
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
    if k == NK_FLTLIT {
        let ok_fl, sv = vn_parse_flt_scaled(ast_str(n.text));
        if !ok_fl {
            vn_fail(ctx, "unsupported floating-point literal in native VC");
            return NO_ID;
        }
        ctx.has_float = true;
        return vn_mk_flt(ctx, sv);
    }
    if k == NK_NULLLIT {
        let ok_o, sub_t = vn_is_opt_ref(vn_node_ty(nid));
        return vn_mk_opt_null(ctx, if ok_o { sub_t } else { NO_ID });
    }
    if k == NK_IDENT {
        let vid = if nid < g_tc_nsym.len { g_tc_nsym[nid as i64] } else { NO_ID };
        if ctx.struct_inv_sval >= 0 && ctx.struct_inv_sval < ctx.svals.len {
            let sv_inv = ctx.svals[ctx.struct_inv_sval as i64];
            let fi_inv = vn_struct_field_idx(sv_inv.st_id, n.text);
            if fi_inv >= 0 && (fi_inv as u32) < sv_inv.f_len {
                return ctx.sval_fields[(sv_inv.f_off + (fi_inv as u32)) as i64];
            }
        }
        var qi = ctx.qbinds.len;
        while qi > 0 {
            qi -= 1;
            let qb = ctx.qbinds[qi];
            if (vid != NO_ID && qb.vid == vid) || ast_span_eq_str(qb.name, ast_str(n.text)) {
                return vn_new(ctx, VnNode { kind: VN_QVAR, aux: qb.qid });
            }
        }
        var abi = ctx.arm_binds.len;
        while abi > 0 {
            abi -= 1;
            let ab = ctx.arm_binds[abi];
            if (vid != NO_ID && ab.vid == vid) || ast_span_eq(ab.name, n.text) {
                return ab.qid as u32;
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
            let ok_cg, is_cb, cv = vn_lookup_const_global(vid, n.text);
            if ok_cg { return if is_cb { vn_mk_bool(ctx, !i128_is_zero(cv)) } else { vn_mk_int(ctx, cv) }; }
            vn_fail(ctx, "unknown identifier in contract");
            return NO_ID;
        }
        if vid != NO_ID {
            let lv = vn_lookup_var(ctx, vid);
            if lv != NO_ID { return lv; }
        }
        let pid2 = vn_lookup_param_name(ctx, ast_str(n.text));
        if pid2 != NO_ID { return pid2; }
        let ok_cg2, is_cb2, cv2 = vn_lookup_const_global(vid, n.text);
        if ok_cg2 { return if is_cb2 { vn_mk_bool(ctx, !i128_is_zero(cv2)) } else { vn_mk_int(ctx, cv2) }; }
        vn_fail(ctx, "unsupported variable reference in native VC");
        return NO_ID;
    }
    if k == NK_DOT {
        let ok_ev, ev_idx = vn_resolve_enum_dot(nid, n, ctx.active_enum_id);
        if ok_ev {
            let ok_adt, adt_en = vn_is_scalar_adt_enum(vn_node_ty(nid));
            if ok_adt {
                return vn_mk_adt_unit(ctx, adt_en, ev_idx);
            }
            if ctx.active_enum_id != NO_ID && ctx.active_enum_id < g_ast_enums.len {
                let en_c = g_ast_enums[ctx.active_enum_id as i64];
                var has_p = false;
                var vi_c: u32 = 0;
                while vi_c < en_c.vars_len {
                    if g_ast_variants[(en_c.vars_off + vi_c) as i64].has_payload { has_p = true; break; }
                    vi_c += 1;
                }
                if has_p { return vn_mk_adt_unit(ctx, ctx.active_enum_id, ev_idx); }
            }
            return vn_mk_int(ctx, i128_from_i64(ev_idx));
        }
        if ast_span_eq_str(n.text, "len") {
            let rpi = vn_resolve_or_mk_subslice(ctx, n.a);
            let slen = vn_get_slice_len(ctx, rpi);
            if slen != NO_ID { return slen; }
            let ok_fa, _, fa_sz = vn_fixed_arr_expr_info(ctx.fn_id, ctx.sp_id, n.a);
            if ok_fa { return vn_mk_int(ctx, i128_from_i64(fa_sz)); }
        }
        if ast_span_eq_str(n.text, "cap") {
            let rpi = vn_resolve_or_mk_subslice(ctx, n.a);
            let cap = vn_slice_cap(ctx, rpi);
            if cap > 0 { return vn_mk_int(ctx, i128_from_i64(cap)); }
        }
        var base_vn = vn_tr_expr(ctx, n.a);
        if base_vn != NO_ID {
            base_vn = vn_opt_deref(ctx, base_vn);
            let fld_vn = vn_struct_get_field(ctx, base_vn, n.text);
            if fld_vn != NO_ID { return fld_vn; }
        }
        vn_fail(ctx, "unsupported field access in native VC");
        return NO_ID;
    }
    if k == NK_STRUCTLIT {
        let st_ty = vn_node_ty(nid);
        let ok_adt, adt_en = vn_is_scalar_adt_enum(st_ty);
        if ok_adt {
            let sl = g_ast_slits[n.b as i64];
            let en = g_ast_enums[adt_en as i64];
            var vi: i32 = -1;
            if st_ty != NO_ID && st_ty < g_ast_types.len && g_ast_types[st_ty as i64].kind == TY_VARIANT {
                vi = g_ast_types[st_ty as i64].variant_idx as i32;
            } else if sl.type_id != NO_ID && sl.type_id < g_ast_types.len && g_ast_types[sl.type_id as i64].kind == TY_VARIANT {
                vi = g_ast_types[sl.type_id as i64].variant_idx as i32;
            } else if sl.implicit_variant.len > 0 {
                vi = vn_find_enum_variant(adt_en, sl.implicit_variant);
            }
            if vi < 0 || (vi as u32) >= en.vars_len {
                vn_fail(ctx, "cannot resolve enum variant literal in native VC");
                return NO_ID;
            }
            var fvals: u32[16] = [0; 16];
            fvals[0] = vn_mk_int(ctx, i128_from_i64(vi));
            var f_len: u32 = 1;
            var vj:    u32 = 0;
            while vj < en.vars_len {
                let vd = g_ast_variants[(en.vars_off + vj) as i64];
                if vd.has_payload {
                    var fi: u32 = 0;
                    while fi < vd.fields_len {
                        let fl = g_ast_fields[(vd.fields_off + fi) as i64];
                        if !fl.is_pad {
                            if f_len >= 16 { return NO_ID; }
                            var val_vn = NO_ID;
                            if vj == (vi as u32) {
                                var ii: u32 = 0;
                                while ii < sl.inits_len {
                                    let ini = g_ast_inits[(sl.inits_off + ii) as i64];
                                    if ast_span_eq(ini.name, fl.name) {
                                        val_vn = vn_tr_expr(ctx, ini.val);
                                        if val_vn == NO_ID { return NO_ID; }
                                        break;
                                    }
                                    ii += 1;
                                }
                                if val_vn == NO_ID && fl.default_val != NO_ID {
                                    val_vn = vn_tr_expr(ctx, fl.default_val);
                                    if val_vn == NO_ID { return NO_ID; }
                                }
                            }
                            if val_vn == NO_ID {
                                let fk = g_ast_types[fl.type_id as i64].kind;
                                let is_na, na_id = vn_is_scalar_adt_enum(fl.type_id);
                                if is_na { val_vn = vn_mk_adt_unit(ctx, na_id, 0); }
                                else if fk == TY_BOOL { val_vn = vn_mk_bool(ctx, false); }
                                else { val_vn = vn_mk_int(ctx, i128_zero()); }
                            }
                            if vj == (vi as u32) && g_ast_types[fl.type_id as i64].kind == TY_INT {
                                vn_add_range_ovf(ctx, fl.type_id, val_vn);
                            }
                            fvals[f_len as i64] = val_vn;
                            f_len += 1;
                        }
                        fi += 1;
                    }
                }
                vj += 1;
            }
            let f_off = ctx.sval_fields.len as u32;
            var ci: u32 = 0;
            while ci < f_len { ctx.sval_fields.push(fvals[ci as i64]); ci += 1; }
            return vn_mk_struct_val(ctx, VN_ADT_TAG_BASE | adt_en, f_off, f_len);
        }
        let ok_st, st_id = vn_is_scalar_struct(st_ty);
        if !ok_st {
            vn_fail(ctx, "native VC supports scalar-field struct literals");
            return NO_ID;
        }
        let sl = g_ast_slits[n.b as i64];
        let st = g_ast_structs[st_id as i64];
        var spread_vn = NO_ID;
        if sl.spread != NO_ID {
            spread_vn = vn_tr_expr(ctx, sl.spread);
            if spread_vn == NO_ID { return NO_ID; }
        }
        var fvals: u32[8] = [0; 8];
        var f_len: u32    = 0;
        var fi:    u32    = 0;
        while fi < st.fields_len && f_len < 8 {
            let fl = g_ast_fields[(st.fields_off + fi) as i64];
            if !fl.is_pad {
                var val_vn = NO_ID;
                var ii: u32 = 0;
                while ii < sl.inits_len {
                    let ini = g_ast_inits[(sl.inits_off + ii) as i64];
                    if ast_span_eq(ini.name, fl.name) {
                        val_vn = vn_tr_expr(ctx, ini.val);
                        if val_vn == NO_ID { return NO_ID; }
                        val_vn = vn_coerce_opt(ctx, val_vn, fl.type_id);
                        break;
                    }
                    ii += 1;
                }
                if val_vn == NO_ID && spread_vn != NO_ID {
                    val_vn = vn_struct_get_field(ctx, spread_vn, fl.name);
                }
                if val_vn == NO_ID && fl.default_val != NO_ID {
                    val_vn = vn_tr_expr(ctx, fl.default_val);
                    if val_vn == NO_ID { return NO_ID; }
                }
                if val_vn == NO_ID {
                    val_vn = vn_struct_default_val(ctx, fl.type_id);
                }
                if g_ast_types[fl.type_id as i64].kind == TY_INT {
                    vn_add_range_ovf(ctx, fl.type_id, val_vn);
                }
                fvals[f_len as i64] = val_vn;
                f_len += 1;
            }
            fi += 1;
        }
        let f_off = ctx.sval_fields.len as u32;
        fi = 0;
        while fi < f_len { ctx.sval_fields.push(fvals[fi as i64]); fi += 1; }
        let s_vn = vn_mk_struct_val(ctx, st_id, f_off, f_len);
        if !ctx.in_spec {
            if !vn_emit_struct_invs(ctx, st_id, s_vn, 1) { return NO_ID; }
        }
        return s_vn;
    }
    if k == NK_ARRAYLIT && (n.flags & NF_FLAG1) == 0 {
        let ok_fa, fa_et, fa_sz = vn_fixed_arr_info(vn_node_ty(nid));
        if ok_fa && fa_sz > 0 && fa_sz <= 16 {
            let est = if g_ast_types[fa_et as i64].kind == TY_BOOL { -2 } else { g_ast_types[fa_et as i64].storage as i32 };
            let ver = ctx.next_arr_ver;
            ctx.next_arr_ver += 1;
            var cur_a = vn_new(ctx, VnNode { kind: VN_ARR, a: 0x20000 | ver, b: ver });
            if (n.flags & NF_FLAG0) != 0 {
                let ev = vn_tr_expr(ctx, n.a);
                if ev == NO_ID { return NO_ID; }
                vn_add_range_ovf(ctx, fa_et, ev);
                var ei: i64 = 0;
                while ei < fa_sz {
                    cur_a = vn_new(ctx, VnNode { kind: VN_STORE, a: cur_a, b: vn_mk_int(ctx, i128_from_i64(ei)), c: ev, aux: est });
                    ei += 1;
                }
            } else if n.b == fa_sz {
                var ei: i64 = 0;
                while ei < fa_sz {
                    let ev = vn_tr_expr(ctx, g_ast_node_ids[(n.a + (ei as u32)) as i64]);
                    if ev == NO_ID { return NO_ID; }
                    vn_add_range_ovf(ctx, fa_et, ev);
                    cur_a = vn_new(ctx, VnNode { kind: VN_STORE, a: cur_a, b: vn_mk_int(ctx, i128_from_i64(ei)), c: ev, aux: est });
                    ei += 1;
                }
            } else {
                vn_fail(ctx, "fixed array literal length mismatch in native VC");
                return NO_ID;
            }
            return cur_a;
        }
    }
    if k == NK_INDEX {
        let rpi = vn_resolve_or_mk_subslice(ctx, n.a);
        if rpi >= 0 {
            var idx_id = vn_tr_expr(ctx, n.b);
            if idx_id == NO_ID { return NO_ID; }
            idx_id = vn_opt_deref(ctx, idx_id);
            vn_add_bounds_ovf(ctx, rpi, idx_id);
            let eff_idx = vn_slice_eff_idx(ctx, rpi, idx_id);
            let ety = vn_slice_elem_ty(ctx, rpi);
            let ok_fs, fs_id = vn_is_flat_scalar_struct(ety);
            if ok_fs { return vn_read_soa_elem(ctx, rpi, fs_id, eff_idx); }
            let est = vn_slice_elem_storage(ctx, rpi);
            let arr_nid = vn_get_slice_arr(ctx, rpi);
            return vn_mk_select(ctx, arr_nid, eff_idx, est);
        }
        let ok_fa, fa_et, fa_sz = vn_fixed_arr_expr_info(ctx.fn_id, ctx.sp_id, n.a);
        if ok_fa {
            let arr_vn = vn_tr_expr(ctx, n.a);
            if arr_vn == NO_ID { return NO_ID; }
            var idx_id = vn_tr_expr(ctx, n.b);
            if idx_id == NO_ID { return NO_ID; }
            idx_id = vn_opt_deref(ctx, idx_id);
            let b1 = vn_mk_bin(ctx, VN_LTEQ, vn_mk_int(ctx, i128_zero()), idx_id);
            let b2 = vn_mk_bin(ctx, VN_LT, idx_id, vn_mk_int(ctx, i128_from_i64(fa_sz)));
            vn_add_ovf(ctx, vn_mk_bin(ctx, VN_AND, b1, b2));
            let est = if g_ast_types[fa_et as i64].kind == TY_BOOL { -2 } else { g_ast_types[fa_et as i64].storage as i32 };
            return vn_mk_select(ctx, arr_vn, idx_id, est);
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
                if ctx.call_arg_nids.len > 0 {
                    let pa_n = g_ast_node_ids[cd.args_off as i64];
                    let pb_n = g_ast_node_ids[(cd.args_off + 1) as i64];
                    let ok_d = vn_check_call_distinct(ctx.root_fn_id, ctx.root_sp_id, ctx.fn_id, ctx.call_arg_nids[..], pa_n, pb_n);
                    if ok_d { return vn_mk_bool(ctx, true); }
                    let sa = vn_ident_slice_root(ctx, pa_n);
                    let sb = vn_ident_slice_root(ctx, pb_n);
                    if sa >= 0 && sb >= 0 && vn_slice_root_slot(ctx, sa) == vn_slice_root_slot(ctx, sb) {
                        let oa = if sa < ctx.param_boff.len && ctx.param_boff[sa as i64] != NO_ID { ctx.param_boff[sa as i64] } else { vn_mk_int(ctx, i128_zero()) };
                        let ob = if sb < ctx.param_boff.len && ctx.param_boff[sb as i64] != NO_ID { ctx.param_boff[sb as i64] } else { vn_mk_int(ctx, i128_zero()) };
                        let la = ctx.param_slens[sa as i64];
                        let lb = ctx.param_slens[sb as i64];
                        let ea = vn_mk_bin(ctx, VN_ADD, oa, la);
                        let eb = vn_mk_bin(ctx, VN_ADD, ob, lb);
                        let z0 = vn_mk_int(ctx, i128_zero());
                        let d1 = vn_mk_bin(ctx, VN_OR, vn_mk_bin(ctx, VN_LTEQ, ea, ob), vn_mk_bin(ctx, VN_LTEQ, eb, oa));
                        let d2 = vn_mk_bin(ctx, VN_OR, vn_mk_bin(ctx, VN_EQ, la, z0), vn_mk_bin(ctx, VN_EQ, lb, z0));
                        return vn_mk_bin(ctx, VN_OR, d1, d2);
                    }
                    return vn_mk_bool(ctx, false);
                }
                return vn_mk_bool(ctx, true);
            }
            if sh_bytes_eq(cname, "len") && cd.args_len == 1 {
                let rpi = vn_resolve_or_mk_subslice(ctx, g_ast_node_ids[cd.args_off as i64]);
                let slen = vn_get_slice_len(ctx, rpi);
                if slen != NO_ID { return slen; }
            }
            let is_sc, sc_res = vn_tr_spec_coll_call(ctx, cname, cd);
            if is_sc { return sc_res; }
        }
        let is_cb, cb_res = vn_tr_container_builtin(ctx, nid, false);
        if is_cb { return cb_res; }
        let cfid = vn_resolve_callee_fn(nid);
        if cfid != NO_ID {
            let cf = g_ast_fns[cfid as i64];
            let sm_r = vn_tr_std_math_call(ctx, nid, cf, cd);
            if sm_r != NO_ID { return sm_r; }
            if !ctx.ok { return NO_ID; }
            let is_proof_fn = (cf.flags2 & FNF2_PROOF) != 0;
            let is_opaque_hidden = (cf.flags2 & FNF2_OPAQUE) != 0 && !vn_is_revealed(ctx, cfid);
            if is_opaque_hidden && (cf.flags & FNF_EXTERN) == 0 && cf.body != NO_ID && cd.args_len <= 3 {
                let csp_u = vn_find_primary_spec(cfid);
                var ua0 = NO_ID; var ua1 = NO_ID; var ua2 = NO_ID;
                var ai_u: u32 = 0;
                while ai_u < cd.args_len {
                    let av_u = vn_tr_expr(ctx, g_ast_node_ids[(cd.args_off + ai_u) as i64]);
                    if av_u == NO_ID { return NO_ID; }
                    if ai_u == 0 { ua0 = av_u; } else if ai_u == 1 { ua1 = av_u; } else { ua2 = av_u; }
                    ai_u += 1;
                }
                return vn_lookup_or_mk_uf(ctx, cfid, csp_u, cd.args_len as u8, ua0, ua1, ua2);
            }
            // 0. Closed constant evaluation for recursive `spec fn` calls before symbolic inlining
            if (cf.flags & FNF_SPEC) != 0 && (cf.flags & FNF_REC) != 0 && !is_proof_fn && !is_opaque_hidden {
                var ev_vids:  u32[>..]  = [];
                var ev_vals:  I128[>..] = [];
                var ev_isb:   u8[>..]   = [];
                var ev_steps: i64       = 0;
                let ok_ev, is_ev_b, ev_val = vn_eval_compute_expr(nid, ev_vids, ev_vals, ev_isb, ctx.revealed_fns[..], ev_steps, 0);
                if ok_ev {
                    return if is_ev_b { vn_mk_bool(ctx, !i128_is_zero(ev_val)) } else { vn_mk_int(ctx, ev_val) };
                }
            }
            let is_spec_inline = ((cf.flags & FNF_SPEC) != 0 && !is_proof_fn) ||
                                 ((cf.flags & FNF_PURE) != 0 && cf.contracts_len == 0 && !is_proof_fn);
            // 1. Symbolic body inlining for `spec fn` and contractless `pure fn` (never `proof fn` or hidden `opaque spec fn`)
            if is_spec_inline && (cf.flags & FNF_EXTERN) == 0 && cf.body != NO_ID && ctx.inline_depth < 8 {
                let csp = vn_find_primary_spec(cfid);
                let cbody = if csp != NO_ID { g_tc_specs[csp as i64].body } else { cf.body };
                let has_recv = n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_DOT &&
                               g_ast_nodes[n.a as i64].a != NO_ID && (g_ast_nodes[n.a as i64].flags & NF_FLAG0) == 0 &&
                               (cd.args_len + 1) == cf.params_len;
                let total_a = if has_recv { cd.args_len + 1 } else { cd.args_len };
                let amark = ctx.snap_stack.len;
                var ai: u32 = 0;
                while ai < total_a {
                    let an = if has_recv && ai == 0 { g_ast_nodes[n.a as i64].a }
                             else { g_ast_node_ids[(cd.args_off + (if has_recv { ai - 1 } else { ai })) as i64] };
                    let pt = vn_param_ty(cfid, csp, ai);
                    if pt != NO_ID && g_ast_types[pt as i64].kind == TY_SLICE {
                        let rpi = vn_resolve_or_mk_subslice(ctx, an);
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
                let old_in_old = ctx.in_old;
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
                while k1 < total_a {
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
                while keep_b < b_cnt && ((ctx.binds[keep_b].vid & 0xF0000000) == VN_SYN_SLICE_BASE ||
                             (ctx.binds[keep_b].vid & 0xF0000000) == VN_SYN_LEN_BASE ||
                             (ctx.binds[keep_b].vid & 0xF0000000) == VN_SYN_SOA_BASE) { keep_b += 1; }
                if ctx.binds.len > keep_b { ctx.binds.pop_n(ctx.binds.len - keep_b); }
                ctx.fn_id = cfid;
                ctx.sp_id = csp;
                ctx.in_spec = false;
                ctx.in_old = false;
                let old_db = ctx.defer_base;
                let old_cb = ctx.cont_base;
                ctx.defer_base = ctx.defer_stack.len;
                ctx.cont_base = ctx.cont_blk.len;
                ctx.inline_depth += 1;
                let ok_cb, has_cb, res_cb = vn_tr_block(ctx, cbody, 0);
                ctx.inline_depth -= 1;
                ctx.defer_base = old_db;
                ctx.cont_base = old_cb;
                ctx.fn_id = old_fn;
                ctx.sp_id = old_sp;
                ctx.in_spec = old_in;
                ctx.in_old = old_in_old;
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
            // 2. Modular Interprocedural Contract Composition (`requires` + `decreases` + S-017 havoc + `ensures`)
            let ok_mc, mc_res = vn_tr_modular_call(ctx, nid, false);
            if ok_mc { return mc_res; }
            if !ctx.ok { return NO_ID; }
        }
        vn_fail(ctx, "unsupported function call in native VC");
        return NO_ID;
    }
    if k == NK_UNARY {
        var s = vn_tr_expr(ctx, n.a);
        if s == NO_ID { return NO_ID; }
        if n.op == TK_MINUS {
            s = vn_opt_deref(ctx, s);
            let r = vn_mk_un(ctx, VN_NEG, s);
            if !vn_is_flt_ty(vn_node_ty(nid)) && !vn_ir_is_flt(ctx, s) { vn_add_range_ovf(ctx, vn_node_ty(nid), r); }
            return r;
        }
        if n.op == TK_NOT {
            if vn_is_opt_val(ctx, s) { return vn_mk_un(ctx, VN_NOT, vn_opt_is_some(ctx, s)); }
            return vn_mk_un(ctx, VN_NOT, s);
        }
        if n.op == TK_BITNOT {
            s = vn_opt_deref(ctx, s);
            var bnt = vn_node_ty(nid);
            if bnt == NO_ID { bnt = vn_node_ty(n.a); }
            if bnt == NO_ID { bnt = vn_spec_expr_ty(ctx.fn_id, ctx.sp_id, n.a); }
            let bn_r = vn_bitnot_int(ctx, s, bnt);
            if bn_r != NO_ID { return bn_r; }
        }
        vn_fail(ctx, "unsupported unary operator in native VC");
        return NO_ID;
    }
    if k == NK_ASCAST {
        var s = vn_tr_expr(ctx, n.a);
        if s == NO_ID { return NO_ID; }
        s = vn_opt_deref(ctx, s);
        let dt = vn_cast_dst_ty(nid);
        if dt != NO_ID && dt < g_ast_types.len && g_ast_types[dt as i64].kind == TY_INT {
            if (n.flags & NF_FLAG0) != 0 {
                let st_ty = vn_spec_expr_ty(ctx.fn_id, ctx.sp_id, n.a);
                let wr = vn_wrap_cast_int(ctx, s, st_ty, dt);
                if wr != NO_ID { return wr; }
                vn_fail(ctx, "unsupported wrapping cast in native VC");
                return NO_ID;
            }
            let d_st = g_ast_types[dt as i64].storage;
            if d_st == IS_MATH_INT {
                return s;
            }
            if d_st == IS_MATH_NAT {
                let st_ty = vn_spec_expr_ty(ctx.fn_id, ctx.sp_id, n.a);
                let s_nonneg = st_ty != NO_ID && st_ty < g_ast_types.len &&
                    g_ast_types[st_ty as i64].kind == TY_INT &&
                    (g_ast_types[st_ty as i64].storage == IS_U8 ||
                     g_ast_types[st_ty as i64].storage == IS_U16 ||
                     g_ast_types[st_ty as i64].storage == IS_U32 ||
                     g_ast_types[st_ty as i64].storage == IS_U64 ||
                     g_ast_types[st_ty as i64].storage == IS_MATH_NAT);
                if !s_nonneg {
                    let nn_cond = vn_mk_bin(ctx, VN_LTEQ, vn_mk_int(ctx, i128_zero()), s);
                    let nn_assump = vn_conjoin_scope_assumps(ctx, ctx.path_cond, if ctx.loop_depth > 0 { ctx.cur_sa_mark } else { 0 });
                    ctx.loop_vcs.push(VnLoopVc { assump: nn_assump, goal: nn_cond, kind: VN_LVC_ASSERT });
                }
                return s;
            }
            if ctx.in_spec {
                let st_ty = vn_spec_expr_ty(ctx.fn_id, ctx.sp_id, n.a);
                let ok_d, dlo, dhi = vn_storage_bounds(d_st);
                var ok_widen = false;
                if ok_d && st_ty != NO_ID && st_ty < g_ast_types.len && g_ast_types[st_ty as i64].kind == TY_INT {
                    let ok_s, slo, shi = vn_storage_bounds(g_ast_types[st_ty as i64].storage);
                    if ok_s && !i128_lt(slo, dlo) && !i128_gt(shi, dhi) { ok_widen = true; }
                }
                if !ok_widen {
                    vn_fail(ctx, "narrowing or sign-changing cast inside contract spec is unsupported");
                    return NO_ID;
                }
            }
            vn_add_range_ovf(ctx, dt, s);
            return s;
        }
        if dt != NO_ID && dt < g_ast_types.len && g_ast_types[dt as i64].kind == TY_FLT {
            let st_ty = vn_spec_expr_ty(ctx.fn_id, ctx.sp_id, n.a);
            if st_ty != NO_ID && st_ty < g_ast_types.len && g_ast_types[st_ty as i64].kind == TY_FLT {
                ctx.has_float = true;
                return s;
            }
            if st_ty != NO_ID && st_ty < g_ast_types.len && g_ast_types[st_ty as i64].kind == TY_INT {
                ctx.has_float = true;
                return vn_mk_bin(ctx, VN_MUL, s, vn_mk_flt(ctx, i128_from_i64(VN_FLT_SCALE)));
            }
        }
        vn_fail(ctx, "unsupported cast in native VC");
        return NO_ID;
    }
    if k == NK_BINARY {
        let op = n.op;
        if op == TK_QQUESTION {
            let l = vn_tr_expr(ctx, n.a);
            if l == NO_ID { return NO_ID; }
            if !vn_is_opt_val(ctx, l) { return l; }
            let sv_l = ctx.svals[ctx.nodes[l as i64].a as i64];
            let is_s = ctx.sval_fields[sv_l.f_off as i64];
            let lv = ctx.sval_fields[(sv_l.f_off + 1) as i64];
            let old_p = vn_push_path(ctx, is_s, true);
            let r = vn_tr_expr(ctx, n.b);
            ctx.path_cond = old_p;
            if r == NO_ID { return NO_ID; }
            if vn_is_opt_val(ctx, r) { return vn_mk_ite_val(ctx, is_s, l, r); }
            return vn_mk_ite_val(ctx, is_s, lv, r);
        }
        if op == TK_ANDAND || op == TK_OROR {
            var l = vn_tr_expr(ctx, n.a);
            if l == NO_ID { return NO_ID; }
            if vn_is_opt_val(ctx, l) { l = vn_opt_is_some(ctx, l); }
            let old_p = vn_push_path(ctx, l, op == TK_OROR);
            var r = vn_tr_expr(ctx, n.b);
            ctx.path_cond = old_p;
            if r == NO_ID { return NO_ID; }
            if vn_is_opt_val(ctx, r) { r = vn_opt_is_some(ctx, r); }
            return vn_mk_bin(ctx, if op == TK_ANDAND { VN_AND } else { VN_OR }, l, r);
        }
        if op == TK_EQ || op == TK_NEQ {
            let l_null = n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_NULLLIT;
            let r_null = n.b != NO_ID && g_ast_nodes[n.b as i64].kind == NK_NULLLIT;
            if l_null && r_null { return vn_mk_bool(ctx, op == TK_EQ); }
            if r_null {
                let l = vn_tr_expr(ctx, n.a);
                if l == NO_ID { return NO_ID; }
                if vn_is_opt_val(ctx, l) {
                    let is_s = vn_opt_is_some(ctx, l);
                    return if op == TK_EQ { vn_mk_un(ctx, VN_NOT, is_s) } else { is_s };
                }
                return vn_mk_bool(ctx, op == TK_NEQ);
            }
            if l_null {
                let r = vn_tr_expr(ctx, n.b);
                if r == NO_ID { return NO_ID; }
                if vn_is_opt_val(ctx, r) {
                    let is_s = vn_opt_is_some(ctx, r);
                    return if op == TK_EQ { vn_mk_un(ctx, VN_NOT, is_s) } else { is_s };
                }
                return vn_mk_bool(ctx, op == TK_NEQ);
            }
            var l = vn_tr_expr(ctx, n.a);
            var r = vn_tr_expr(ctx, n.b);
            if l == NO_ID || r == NO_ID { return NO_ID; }
            let l_opt = vn_is_opt_val(ctx, l);
            let r_opt = vn_is_opt_val(ctx, r);
            if l_opt && !r_opt { l = vn_opt_deref(ctx, l); }
            else if r_opt && !l_opt { r = vn_opt_deref(ctx, r); }
            if ctx.nodes[l as i64].kind == VN_STRUCT && ctx.nodes[r as i64].kind == VN_STRUCT {
                return vn_mk_struct_eq(ctx, l, r, op == TK_NEQ);
            }
            return vn_mk_bin(ctx, if op == TK_EQ { VN_EQ } else { VN_NEQ }, l, r);
        }
        var l = vn_tr_expr(ctx, n.a);
        var r = vn_tr_expr(ctx, n.b);
        if l == NO_ID || r == NO_ID { return NO_ID; }
        l = vn_opt_deref(ctx, l);
        r = vn_opt_deref(ctx, r);
        if op == TK_PLUS || op == TK_MINUS || op == TK_MUL {
            let is_flt_op = vn_is_flt_ty(vn_node_ty(nid)) || vn_is_flt_ty(vn_node_ty(n.a)) ||
                            vn_is_flt_ty(vn_node_ty(n.b)) || vn_ir_is_flt(ctx, l) || vn_ir_is_flt(ctx, r);
            if is_flt_op {
                ctx.has_float = true;
                if op == TK_PLUS || op == TK_MINUS {
                    return vn_mk_bin(ctx, if op == TK_PLUS { VN_ADD } else { VN_SUB }, l, r);
                }
                let is_cl, cvl = vn_const_int(ctx, l);
                let is_cr, cvr = vn_const_int(ctx, r);
                let sc = i128_from_i64(VN_FLT_SCALE);
                if is_cl && is_cr {
                    let ok_p, prod = i128_mul(cvl, cvr);
                    if ok_p {
                        let ok_q, q = i128_div_trunc(prod, sc);
                        let ok_m, rm = i128_mod_trunc(prod, sc);
                        if ok_q && ok_m && i128_is_zero(rm) { return vn_mk_flt(ctx, q); }
                    }
                }
                if is_cr {
                    let ok_m, rm = i128_mod_trunc(cvr, sc);
                    let ok_q, q = i128_div_trunc(cvr, sc);
                    if ok_m && ok_q && i128_is_zero(rm) { return vn_mk_bin(ctx, VN_MUL, l, vn_mk_int(ctx, q)); }
                }
                if is_cl {
                    let ok_m, rm = i128_mod_trunc(cvl, sc);
                    let ok_q, q = i128_div_trunc(cvl, sc);
                    if ok_m && ok_q && i128_is_zero(rm) { return vn_mk_bin(ctx, VN_MUL, r, vn_mk_int(ctx, q)); }
                }
                return vn_mk_bin(ctx, VN_REAL_MUL, l, r);
            }
            let vk = if op == TK_PLUS { VN_ADD } else if op == TK_MINUS { VN_SUB } else { VN_MUL };
            let res = vn_mk_bin(ctx, vk, l, r);
            vn_add_range_ovf(ctx, vn_node_ty(nid), res);
            return res;
        }
        if op == TK_DIV || op == TK_MOD {
            let is_flt_op = vn_is_flt_ty(vn_node_ty(nid)) || vn_is_flt_ty(vn_node_ty(n.a)) ||
                            vn_is_flt_ty(vn_node_ty(n.b)) || vn_ir_is_flt(ctx, l) || vn_ir_is_flt(ctx, r);
            if is_flt_op {
                ctx.has_float = true;
                if op == TK_MOD {
                    vn_fail(ctx, "floating-point modulo is unsupported in native VC");
                    return NO_ID;
                }
                vn_add_ovf(ctx, vn_mk_bin(ctx, VN_NEQ, r, vn_mk_int(ctx, i128_zero())));
                return vn_mk_bin(ctx, VN_REAL_DIV, l, r);
            }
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
                if is_c && !cv.neg && cv.hi == 0 && cv.lo < (bw as u64) && cv.lo <= 63 {
                    let pow2 = i128_from_u64((1 as u64) << cv.lo);
                    let res = vn_mk_bin(ctx, VN_MUL, l, vn_mk_int(ctx, pow2));
                    vn_add_range_ovf(ctx, dt, res);
                    return res;
                }
                let sh_res = vn_mk_bin(ctx, VN_SHL, l, r);
                vn_add_range_ovf(ctx, dt, sh_res);
                return sh_res;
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
        vn_fail(ctx, "unsupported binary operator in native VC");
        return NO_ID;
    }
    if k == NK_IFEXPR && n.c != NO_ID {
        var c = vn_tr_expr(ctx, n.a);
        if c == NO_ID { return NO_ID; }
        if vn_is_opt_val(ctx, c) { c = vn_opt_is_some(ctx, c); }
        let sb, sc = vn_snap_binds(ctx);
        let old_p = vn_push_path(ctx, c, false);
        let ok_t, has_t, tid0 = vn_tr_stmt_or_expr(ctx, n.b);
        let tid = if ok_t && has_t { vn_coerce_opt(ctx, tid0, vn_node_ty(nid)) } else { tid0 };
        let sb_then, _ = vn_snap_binds(ctx);
        vn_restore_binds(ctx, sb, sc, false);
        ctx.path_cond = old_p;
        if !ok_t || !has_t {
            ctx.snap_stack.pop_n(ctx.snap_stack.len - sb);
            vn_fail(ctx, "unsupported if/else value in native VC");
            return NO_ID;
        }
        let _ = vn_push_path(ctx, c, true);
        let ok_e, has_e, eid0 = vn_tr_stmt_or_expr(ctx, n.c);
        let eid = if ok_e && has_e { vn_coerce_opt(ctx, eid0, vn_node_ty(nid)) } else { eid0 };
        ctx.path_cond = old_p;
        if !ok_e || !has_e {
            vn_restore_binds(ctx, sb, sc, true);
            vn_fail(ctx, "unsupported if/else value in native VC");
            return NO_ID;
        }
        var bi_if: i64 = 0;
        while bi_if < sc {
            let vt = ctx.snap_stack[sb_then + bi_if].vn_id;
            let ve = ctx.binds[bi_if].vn_id;
            if vt != ve { ctx.binds[bi_if].vn_id = vn_mk_ite_val(ctx, c, vt, ve); }
            bi_if += 1;
        }
        ctx.snap_stack.pop_n(ctx.snap_stack.len - sb);
        return vn_mk_ite_val(ctx, c, tid, eid);
    }
    if k == NK_MATCHEXPR {
        let scr = vn_tr_expr(ctx, n.a);
        if scr == NO_ID || n.c == 0 { return NO_ID; }
        let scr_ty = vn_node_ty(n.a);
        let is_enum_scr, scr_en_id = vn_is_fieldless_enum(scr_ty);
        var is_adt_scr, adt_en_id = vn_is_scalar_adt_enum(scr_ty);
        if !is_adt_scr && ctx.nodes[scr as i64].kind == VN_STRUCT {
            let s_st = ctx.svals[ctx.nodes[scr as i64].a as i64].st_id;
            if (s_st & VN_ADT_TAG_BASE) != 0 {
                is_adt_scr = true;
                adt_en_id = s_st & 0x7FFFFFFF;
            }
        }
        let scr_cmp = if is_adt_scr && ctx.nodes[scr as i64].kind == VN_STRUCT {
            ctx.sval_fields[ctx.svals[ctx.nodes[scr as i64].a as i64].f_off as i64]
        } else {
            scr
        };
        let sb, sc = vn_snap_binds(ctx);
        let old_p = ctx.path_cond;
        let arm_mark = ctx.snap_stack.len;
        var prev_miss = NO_ID;
        var has_wild = false;
        var wild_val = NO_ID;
        var ai: u32 = 0;
        while ai < n.c {
            let aidx = (n.b + ai) as i64;
            let arm = g_ast_arms[aidx];
            var arm_c = NO_ID;
            var arm_vi: i32 = -1;
            if arm.is_wildcard {
                has_wild = true;
            } else {
                var pi: u32 = 0;
                while pi < arm.items_len {
                    let pit = g_ast_patitems[(arm.items_off + pi) as i64];
                    var lo_v = NO_ID;
                    if (is_enum_scr || is_adt_scr) && pit.lo != NO_ID && g_ast_nodes[pit.lo as i64].kind == NK_IDENT {
                        let evi = vn_find_enum_variant(if is_adt_scr { adt_en_id } else { scr_en_id }, g_ast_nodes[pit.lo as i64].text);
                        if evi >= 0 {
                            if arm_vi < 0 { arm_vi = evi; }
                            lo_v = vn_mk_int(ctx, i128_from_i64(evi));
                        }
                    } else if (is_enum_scr || is_adt_scr) && pit.lo != NO_ID && g_ast_nodes[pit.lo as i64].kind == NK_DOT {
                        let ok_ed, evi_d = vn_resolve_enum_dot(pit.lo, g_ast_nodes[pit.lo as i64], if is_adt_scr { adt_en_id } else { scr_en_id });
                        if ok_ed && evi_d >= 0 {
                            if arm_vi < 0 { arm_vi = evi_d as i32; }
                            lo_v = vn_mk_int(ctx, i128_from_i64(evi_d));
                        }
                    } else {
                        lo_v = vn_tr_expr(ctx, pit.lo);
                    }
                    if lo_v == NO_ID {
                        ctx.snap_stack.pop_n(ctx.snap_stack.len - sb);
                        ctx.path_cond = old_p;
                        return NO_ID;
                    }
                    var item_c = NO_ID;
                    if pit.hi != NO_ID {
                        let hi_v = vn_tr_expr(ctx, pit.hi);
                        if hi_v == NO_ID {
                            ctx.snap_stack.pop_n(ctx.snap_stack.len - sb);
                            ctx.path_cond = old_p;
                            return NO_ID;
                        }
                        let hi_op = if pit.incl { VN_LTEQ } else { VN_LT };
                        item_c = vn_mk_bin(ctx, VN_AND, vn_mk_bin(ctx, VN_GTEQ, scr_cmp, lo_v), vn_mk_bin(ctx, hi_op, scr_cmp, hi_v));
                    } else {
                        item_c = vn_mk_bin(ctx, VN_EQ, scr_cmp, lo_v);
                    }
                    arm_c = if arm_c == NO_ID { item_c } else { vn_mk_bin(ctx, VN_OR, arm_c, item_c) };
                    pi += 1;
                }
            }
            vn_restore_binds(ctx, sb, sc, false);
            let ab_mark = ctx.arm_binds.len;
            if is_adt_scr && arm.binder.len > 0 && arm_vi >= 0 && ctx.nodes[scr as i64].kind == VN_STRUCT {
                let bvid = if aidx < g_tc_arm_binder.len { g_tc_arm_binder[aidx] } else { NO_ID };
                let asv = ctx.svals[ctx.nodes[scr as i64].a as i64];
                let voff, vcnt = vn_adt_variant_slot_off(adt_en_id, arm_vi as u32);
                let packed = VN_VAR_TAG_BASE | (adt_en_id << 12) | ((arm_vi as u32) & 0xFFF);
                let vview = vn_mk_struct_val(ctx, packed, asv.f_off + voff, vcnt);
                if bvid != NO_ID { vn_bind_var(ctx, bvid, vview); }
                ctx.arm_binds.push(VnQBind { vid: bvid, name: arm.binder, qid: vview as i32 });
            }
            var branch_p = old_p;
            if prev_miss != NO_ID {
                branch_p = if branch_p != NO_ID { vn_mk_bin(ctx, VN_AND, branch_p, prev_miss) } else { prev_miss };
            }
            if arm_c != NO_ID {
                branch_p = if branch_p != NO_ID { vn_mk_bin(ctx, VN_AND, branch_p, arm_c) } else { arm_c };
            }
            ctx.path_cond = branch_p;
            let ok_a, has_a, av = vn_tr_stmt_or_expr(ctx, arm.body);
            ctx.path_cond = old_p;
            if ctx.arm_binds.len > ab_mark { ctx.arm_binds.pop_n(ctx.arm_binds.len - ab_mark); }
            if !ok_a || !has_a || av == NO_ID {
                vn_restore_binds(ctx, sb, sc, false);
                ctx.snap_stack.pop_n(ctx.snap_stack.len - sb);
                vn_fail(ctx, "unsupported match arm value in native VC");
                return NO_ID;
            }
            if arm.is_wildcard {
                wild_val = av;
                break;
            }
            ctx.snap_stack.push(VnAstBind { vid: arm_c, vn_id: av });
            let n_ac = vn_mk_un(ctx, VN_NOT, arm_c);
            prev_miss = if prev_miss == NO_ID { n_ac } else { vn_mk_bin(ctx, VN_AND, prev_miss, n_ac) };
            ai += 1;
        }
        var acc = wild_val;
        var k_idx = ctx.snap_stack.len;
        if !has_wild && k_idx > arm_mark {
            k_idx -= 1;
            acc = ctx.snap_stack[k_idx].vn_id;
        }
        while k_idx > arm_mark {
            k_idx -= 1;
            let ac = ctx.snap_stack[k_idx].vid;
            let av = ctx.snap_stack[k_idx].vn_id;
            acc = vn_mk_ite_val(ctx, ac, av, acc);
        }
        vn_restore_binds(ctx, sb, sc, false);
        ctx.snap_stack.pop_n(ctx.snap_stack.len - sb);
        ctx.path_cond = old_p;
        if acc == NO_ID {
            vn_fail(ctx, "empty match expression in native VC");
            return NO_ID;
        }
        return acc;
    }
    if k == NK_INLINEBLOCK {
        let ok_b, has_b, bid = vn_tr_stmt_or_expr(ctx, n.c);
        if ok_b && has_b { return bid; }
        vn_fail(ctx, "unsupported inline block in native VC");
        return NO_ID;
    }
    if k == NK_EARLYBLOCK {
        let ok_b, has_b, bid = vn_tr_stmt_or_expr(ctx, n.a);
        if ok_b && has_b { return bid; }
        vn_fail(ctx, "unsupported early block in native VC");
        return NO_ID;
    }
    if k == NK_BLOCK {
        let old_cb = ctx.cont_base;
        ctx.cont_base = ctx.cont_blk.len;
        let ok_b, has_b, bid = vn_tr_block(ctx, nid, 0);
        ctx.cont_base = old_cb;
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
    if n.kind == NK_INLINEBLOCK { return vn_tr_stmt_or_expr(ctx, n.c); }
    if n.kind == NK_EARLYBLOCK { return vn_tr_stmt_or_expr(ctx, n.a); }
    if n.kind == NK_BLOCK { return vn_tr_block(ctx, nid, 0); }
    if n.kind == NK_ASSIGN { return vn_tr_assign_stmt(ctx, n), false, NO_ID; }
    if n.kind == NK_INCDEC { return vn_tr_incdec_stmt(ctx, n), false, NO_ID; }
    if n.kind == NK_WHILE { return vn_tr_while_loop(ctx, nid), false, NO_ID; }
    if n.kind == NK_FORLOOP { return vn_tr_for_loop(ctx, nid), false, NO_ID; }
    if n.kind == NK_CALL {
        let ok_mc, mc_r = vn_tr_modular_call(ctx, nid, true);
        if ok_mc { return true, mc_r != NO_ID, mc_r; }
        if !ctx.ok { return false, false, NO_ID; }
    }
    if n.kind == NK_RETURN {
        let is_err_ret = n.text.len > 0 || (n.flags & NF_FLAG1) != 0;
        var rv_r = NO_ID;
        if n.b == 0 {
            rv_r = NO_ID;
        } else if n.b == 1 {
            rv_r = vn_tr_expr(ctx, g_ast_node_ids[n.a as i64]);
            if rv_r == NO_ID { return false, false, NO_ID; }
            rv_r = vn_coerce_opt(ctx, rv_r, vn_ret_slot_ty(ctx.fn_id, ctx.sp_id, 0));
        } else if n.b >= 2 && n.b <= 8 {
            var rvals: u32[8] = [0; 8];
            var ri:    u32    = 0;
            while ri < n.b {
                var rv = vn_tr_expr(ctx, g_ast_node_ids[(n.a + ri) as i64]);
                if rv == NO_ID { return false, false, NO_ID; }
                rv = vn_coerce_opt(ctx, rv, vn_ret_slot_ty(ctx.fn_id, ctx.sp_id, ri));
                rvals[ri as i64] = rv;
                ri += 1;
            }
            let f_off = ctx.sval_fields.len as u32;
            ri = 0;
            while ri < n.b { ctx.sval_fields.push(rvals[ri as i64]); ri += 1; }
            rv_r = vn_mk_struct_val(ctx, VN_TUPLE_TAG_BASE | n.b, f_off, n.b);
        } else {
            vn_fail(ctx, "native VC supports 0 to 8 return values");
            return false, false, NO_ID;
        }
        if !vn_run_defers(ctx, ctx.defer_base, is_err_ret) { return false, false, NO_ID; }
        return true, true, rv_r;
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
    let assert_assump = vn_conjoin_scope_assumps(ctx, ctx.path_cond, if ctx.loop_depth > 0 { ctx.cur_sa_mark } else { 0 });
    ctx.loop_vcs.push(VnLoopVc { assump: assert_assump, goal: cond, kind: VN_LVC_ASSERT });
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
                let rroot = vn_slice_root_slot(ctx, rpi);
                if rroot >= 0 {
                    let ety_m = vn_slice_elem_ty(ctx, rroot);
                    let ok_fs, fs_id = vn_is_flat_scalar_struct(ety_m);
                    if ok_fs {
                        let st_m = g_ast_structs[fs_id as i64];
                        var fp_m: u32 = 0; var fi_m: u32 = 0;
                        while fi_m < st_m.fields_len && fp_m < 8 {
                            if !g_ast_fields[(st_m.fields_off + fi_m) as i64].is_pad {
                                vn_push_mod_uniq(ctx, vn_soa_vid(rroot, fp_m), base);
                                fp_m += 1;
                            }
                            fi_m += 1;
                        }
                    } else {
                        vn_push_mod_uniq(ctx, VN_SYN_SLICE_BASE | (rroot as u32), base);
                    }
                } else if lvn.a != NO_ID && lvn.a < g_ast_nodes.len && g_ast_nodes[lvn.a as i64].kind == NK_DOT {
                    let svid_a = vn_root_ident_var(lvn.a);
                    if svid_a != NO_ID && vn_lookup_var(ctx, svid_a) != NO_ID { vn_push_mod_uniq(ctx, svid_a, base); }
                }
            } else if lvn.kind == NK_DOT {
                if lvn.a != NO_ID && lvn.a < g_ast_nodes.len && g_ast_nodes[lvn.a as i64].kind == NK_INDEX {
                    let ixn = g_ast_nodes[lvn.a as i64];
                    let rpi = vn_ident_slice_root(ctx, ixn.a);
                    let rroot = vn_slice_root_slot(ctx, rpi);
                    if rroot >= 0 {
                        let ety_m = vn_slice_elem_ty(ctx, rroot);
                        let ok_fs, fs_id = vn_is_flat_scalar_struct(ety_m);
                        if ok_fs {
                            let fi_d = vn_struct_field_idx(fs_id, lvn.text);
                            if fi_d >= 0 { vn_push_mod_uniq(ctx, vn_soa_vid(rroot, fi_d as u32), base); }
                        }
                    }
                } else {
                    let svid = vn_root_ident_var(n.a);
                    if svid != NO_ID && vn_lookup_var(ctx, svid) != NO_ID { vn_push_mod_uniq(ctx, svid, base); }
                }
            }
        }
        if n.b != NO_ID { vn_collect_mods(ctx, n.b, base); }
        return;
    }
    if k == NK_CALL {
        let cbi, crecv, carg = vn_container_call_info(nid);
        if cbi == B_PUSH || cbi == B_POP || cbi == B_POP_N || cbi == B_CLEAR {
            let rpi = vn_ident_slice_root(ctx, crecv);
            let rroot = vn_slice_root_slot(ctx, rpi);
            if rroot >= 0 {
                if cbi == B_PUSH { vn_push_mod_uniq(ctx, VN_SYN_SLICE_BASE | (rroot as u32), base); }
                vn_push_mod_uniq(ctx, VN_SYN_LEN_BASE | (rroot as u32), base);
            }
            if carg != NO_ID { vn_collect_mods(ctx, carg, base); }
            return;
        }
        let cfid = vn_resolve_callee_fn(nid);
        if cfid != NO_ID {
            let cf = g_ast_fns[cfid as i64];
            let cd = g_ast_calls[n.b as i64];
            let has_recv = n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_DOT &&
                           g_ast_nodes[n.a as i64].a != NO_ID && (g_ast_nodes[n.a as i64].flags & NF_FLAG0) == 0 &&
                           (cd.args_len + 1) == cf.params_len;
            let total_args = if has_recv { cd.args_len + 1 } else { cd.args_len };
            if total_args == cf.params_len {
                let csp_e = vn_resolve_callee_spec(nid);
                let csp = if csp_e != NO_ID { csp_e } else { vn_find_primary_spec(cfid) };
                var ai: u32 = 0;
                while ai < total_args {
                    let an = if has_recv && ai == 0 { g_ast_nodes[n.a as i64].a }
                             else { g_ast_node_ids[(cd.args_off + (if has_recv { ai - 1 } else { ai })) as i64] };
                    let pt = vn_param_ty(cfid, csp, ai);
                    let is_arr, _, _ = vn_is_array_like(pt);
                    if is_arr {
                        let rpi = vn_ident_slice_root(ctx, an);
                        let rroot = vn_slice_root_slot(ctx, rpi);
                        let pty = g_ast_types[pt as i64];
                        if rroot >= 0 && (pty.flags & TYF_CONST) == 0 {
                            vn_push_mod_uniq(ctx, VN_SYN_SLICE_BASE | (rroot as u32), base);
                            let _, _, fsz_m = vn_is_array_like(pt);
                            if fsz_m <= -2 { vn_push_mod_uniq(ctx, VN_SYN_LEN_BASE | (rroot as u32), base); }
                        }
                    } else if pt != NO_ID && pt < g_ast_types.len && g_ast_types[pt as i64].kind == TY_REF &&
                              (g_ast_types[pt as i64].flags & TYF_CONST) == 0 &&
                              an != NO_ID && an < g_ast_nodes.len && g_ast_nodes[an as i64].kind == NK_IDENT &&
                              an < g_tc_nsym.len && g_tc_nsym[an as i64] != NO_ID {
                        let vid = g_tc_nsym[an as i64];
                        if vn_lookup_var(ctx, vid) != NO_ID { vn_push_mod_uniq(ctx, vid, base); }
                    }
                    ai += 1;
                }
            }
        }
        return;
    }
    if k == NK_RETURN {
        var ri: u32 = 0;
        while ri < n.b { vn_collect_mods(ctx, g_ast_node_ids[(n.a + ri) as i64], base); ri += 1; }
        return;
    }
    if k == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        var vi: u32 = 0;
        while vi < vd.inits_len { vn_collect_mods(ctx, g_ast_node_ids[(vd.inits_off + vi) as i64], base); vi += 1; }
        return;
    }
    if k == NK_BINARY {
        vn_collect_mods(ctx, n.a, base);
        vn_collect_mods(ctx, n.b, base);
        return;
    }
    if k == NK_UNARY || k == NK_ASCAST || k == NK_DOT {
        vn_collect_mods(ctx, n.a, base);
        return;
    }
    if k == NK_MATCHEXPR {
        vn_collect_mods(ctx, n.a, base);
        var mi: u32 = 0;
        while mi < n.c {
            vn_collect_mods(ctx, g_ast_arms[(n.b + mi) as i64].body, base);
            mi += 1;
        }
        return;
    }
    if k == NK_INLINEBLOCK { vn_collect_mods(ctx, n.c, base); return; }
    if k == NK_EARLYBLOCK { vn_collect_mods(ctx, n.a, base); return; }
    if k == NK_DEFER { vn_collect_mods(ctx, n.a, base); return; }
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
    if (vid & 0xF0000000) == VN_SYN_SOA_BASE {
        let key = vid & 0x0FFFFFFF;
        let ver = ctx.next_arr_ver;
        ctx.next_arr_ver += 1;
        return vn_new(ctx, VnNode { kind: VN_ARR, a: 0x10000 | key, b: ver });
    }
    if (vid & 0xF0000000) == VN_SYN_SLICE_BASE {
        let rpi = vid & 0x0FFFFFFF;
        let ver = ctx.next_arr_ver;
        ctx.next_arr_ver += 1;
        return vn_new(ctx, VnNode { kind: VN_ARR, a: rpi, b: ver });
    }
    if (vid & 0xF0000000) == VN_SYN_LEN_BASE {
        if ctx.vars.len >= VN_MAX_VARS {
            vn_fail(ctx, "loop verification exceeded variable limit");
            return NO_ID;
        }
        let rpi = (vid & 0x0FFFFFFF) as i32;
        let cap = vn_slice_cap(ctx, rpi);
        let hi_lim = if cap > 0 { cap } else { 9223372036854775807 };
        return vn_add_var(ctx, VnVarInfo { lo: i128_zero(), hi: i128_from_i64(hi_lim), param_pi: -1 });
    }
    if vid == NO_ID || vid >= g_tc_vars.len {
        vn_fail(ctx, "unknown loop variable in native VC");
        return NO_ID;
    }
    if ctx.vars.len >= VN_MAX_VARS {
        vn_fail(ctx, "loop verification exceeded variable limit");
        return NO_ID;
    }
    let tid = vn_unwrap_ref(g_tc_vars[vid as i64].type_id);
    let tk = g_ast_types[tid as i64].kind;
    if tk == TY_INT {
        let ok_b, lo, hi = vn_storage_bounds(g_ast_types[tid as i64].storage);
        if !ok_b { vn_fail(ctx, "unsupported integer loop variable storage"); return NO_ID; }
        return vn_add_var(ctx, VnVarInfo { lo: lo, hi: hi, param_pi: -1 });
    }
    if tk == TY_BOOL {
        return vn_add_var(ctx, VnVarInfo { lo: i128_zero(), hi: i128_one(), is_bool: true, param_pi: -1 });
    }
    if tk == TY_FLT {
        ctx.has_float = true;
        let fb = vn_flt_max_box();
        return vn_add_var(ctx, VnVarInfo { lo: i128_neg(fb), hi: fb, is_float: true, param_pi: -1 });
    }
    let ok_st, st_id = vn_is_scalar_struct(tid);
    if ok_st {
        return vn_mk_fresh_struct(ctx, st_id, -1);
    }
    let ok_adt, adt_en = vn_is_scalar_adt_enum(tid);
    if ok_adt {
        return vn_mk_fresh_adt(ctx, adt_en, -1);
    }
    let ok_en, en_id = vn_is_fieldless_enum(tid);
    if ok_en {
        return vn_add_var(ctx, VnVarInfo {
            lo: i128_zero(), hi: i128_from_i64((g_ast_enums[en_id as i64].vars_len as i64) - 1), param_pi: -1,
        });
    }
    vn_fail(ctx, "loop verification supports integer, bool, enum, struct, and slice modified variables");
    return NO_ID;
}

fn vn_apply_assign_op(ctx: VnCtx&, op: u8, ty: u32, cur_v: u32, rv: u32) -> bool, u32 {
    let uty = vn_unwrap_ref(ty);
    let is_flt = uty != NO_ID && uty < g_ast_types.len && g_ast_types[uty as i64].kind == TY_FLT;
    if op == TK_ASSIGN {
        if !is_flt { vn_add_range_ovf(ctx, ty, rv); }
        return true, rv;
    }
    if is_flt {
        if op == TK_PLUSEQ { return true, vn_mk_bin(ctx, VN_ADD, cur_v, rv); }
        if op == TK_MINUSEQ { return true, vn_mk_bin(ctx, VN_SUB, cur_v, rv); }
        if op == TK_MULEQ { return true, vn_mk_bin(ctx, VN_REAL_MUL, cur_v, rv); }
        if op == TK_DIVEQ {
            vn_add_ovf(ctx, vn_mk_bin(ctx, VN_NEQ, rv, vn_mk_int(ctx, i128_zero())));
            return true, vn_mk_bin(ctx, VN_REAL_DIV, cur_v, rv);
        }
        vn_fail(ctx, "unsupported compound float assignment in native VC");
        return false, NO_ID;
    }
    if op == TK_PLUSEQ || op == TK_MINUSEQ || op == TK_MULEQ {
        let vk = if op == TK_PLUSEQ { VN_ADD } else if op == TK_MINUSEQ { VN_SUB } else { VN_MUL };
        let nv = vn_mk_bin(ctx, vk, cur_v, rv);
        vn_add_range_ovf(ctx, ty, nv);
        return true, nv;
    }
    if op == TK_DIVEQ || op == TK_MODEQ {
        vn_add_div_ovf(ctx, uty, cur_v, rv);
        return true, vn_mk_bin(ctx, if op == TK_DIVEQ { VN_DIV } else { VN_MOD }, cur_v, rv);
    }
    if op == TK_ANDEQ {
        let is_c, cv = vn_const_int(ctx, rv);
        if is_c && i128_is_zero(cv) { return true, vn_mk_int(ctx, i128_zero()); }
        return true, vn_mk_bin(ctx, VN_BITAND, cur_v, rv);
    }
    if op == TK_OREQ {
        let is_c, cv = vn_const_int(ctx, rv);
        if is_c && i128_is_zero(cv) { return true, cur_v; }
        return true, vn_mk_bin(ctx, VN_BITOR, cur_v, rv);
    }
    if op == TK_XOREQ {
        let is_c, cv = vn_const_int(ctx, rv);
        if is_c && i128_is_zero(cv) { return true, cur_v; }
        if cur_v == rv { return true, vn_mk_int(ctx, i128_zero()); }
        return true, vn_mk_bin(ctx, VN_XOR, cur_v, rv);
    }
    if op == TK_SHLEQ || op == TK_SHREQ {
        let bw = vn_int_bit_width(uty);
        let sh_ok = vn_mk_bin(ctx, VN_AND,
                              vn_mk_bin(ctx, VN_LTEQ, vn_mk_int(ctx, i128_zero()), rv),
                              vn_mk_bin(ctx, VN_LT, rv, vn_mk_int(ctx, i128_from_i64(bw))));
        vn_add_ovf(ctx, sh_ok);
        if op == TK_SHLEQ {
            let is_c, cv = vn_const_int(ctx, rv);
            if is_c && !cv.neg && cv.hi == 0 && cv.lo < (bw as u64) && cv.lo <= 63 {
                let pow2 = i128_from_u64((1 as u64) << cv.lo);
                let res = vn_mk_bin(ctx, VN_MUL, cur_v, vn_mk_int(ctx, pow2));
                vn_add_range_ovf(ctx, ty, res);
                return true, res;
            }
            let sh_res = vn_mk_bin(ctx, VN_SHL, cur_v, rv);
            vn_add_range_ovf(ctx, ty, sh_res);
            return true, sh_res;
        }
        return true, vn_mk_bin(ctx, VN_SHR, cur_v, rv);
    }
    vn_fail(ctx, "unsupported compound assignment in native VC");
    return false, NO_ID;
}

fn vn_tr_assign_core(ctx: VnCtx&, lhs_nid: u32, op: u8, rhs_nid: u32) -> bool {
    if lhs_nid == NO_ID || lhs_nid >= g_ast_nodes.len {
        vn_fail(ctx, "unsupported assignment target in native VC");
        return false;
    }
    let lvn = g_ast_nodes[lhs_nid as i64];
    if lvn.kind == NK_INDEX {
        let rpi = vn_resolve_or_mk_subslice(ctx, lvn.a);
        if rpi >= 0 {
            var idx = vn_tr_expr(ctx, lvn.b);
            if idx == NO_ID { return false; }
            idx = vn_opt_deref(ctx, idx);
            vn_add_bounds_ovf(ctx, rpi, idx);
            let eff_idx = vn_slice_eff_idx(ctx, rpi, idx);
            var rv = if rhs_nid == NO_ID { vn_mk_int(ctx, i128_one()) } else { vn_tr_expr(ctx, rhs_nid) };
            if rv == NO_ID { return false; }
            rv = vn_opt_deref(ctx, rv);
            let ety = vn_slice_elem_ty(ctx, rpi);
            let ok_fs, fs_id = vn_is_flat_scalar_struct(ety);
            if ok_fs {
                if op != TK_ASSIGN {
                    vn_fail(ctx, "compound assignment on struct slice element unsupported");
                    return false;
                }
                return vn_write_soa_elem(ctx, rpi, fs_id, eff_idx, rv);
            }
            let cur_arr = vn_get_slice_arr(ctx, rpi);
            let est = vn_slice_elem_storage(ctx, rpi);
            let cur_v = if op == TK_ASSIGN { NO_ID } else { vn_mk_select(ctx, cur_arr, eff_idx, est) };
            let ok_op, val_nid = vn_apply_assign_op(ctx, op, ety, cur_v, rv);
            if !ok_op { return false; }
            let new_arr = vn_new(ctx, VnNode { kind: VN_STORE, a: cur_arr, b: eff_idx, c: val_nid, aux: est });
            vn_set_slice_arr(ctx, rpi, new_arr);
            return true;
        }
        // Fixed-size scalar array field inside a tracked struct (including guarded `T&?`): `s.data[i] = v` / `+= v` / `++`
        if lvn.a != NO_ID && lvn.a < g_ast_nodes.len && g_ast_nodes[lvn.a as i64].kind == NK_DOT {
            let dotn = g_ast_nodes[lvn.a as i64];
            let ok_fa, fa_et, fa_sz = vn_fixed_arr_info(vn_node_ty(lvn.a));
            let svid = vn_root_ident_var(dotn.a);
            if ok_fa && svid != NO_ID {
                var cur_s = vn_lookup_var(ctx, svid);
                var fa_opt_wrap = false;
                var fa_opt_tag:  u32 = 0;
                var fa_opt_some: u32 = NO_ID;
                if cur_s != NO_ID && vn_is_opt_val(ctx, cur_s) {
                    fa_opt_wrap = true;
                    fa_opt_tag = ctx.svals[ctx.nodes[cur_s as i64].a as i64].st_id;
                    fa_opt_some = vn_opt_is_some(ctx, cur_s);
                    vn_add_ovf(ctx, fa_opt_some);
                    cur_s = vn_opt_deref(ctx, cur_s);
                }
                if cur_s != NO_ID && cur_s < ctx.nodes.len && ctx.nodes[cur_s as i64].kind == VN_STRUCT {
                    let sv = ctx.svals[ctx.nodes[cur_s as i64].a as i64];
                    let fi = vn_struct_field_idx(sv.st_id, dotn.text);
                    if fi >= 0 && (fi as u32) < sv.f_len {
                        var idx = vn_tr_expr(ctx, lvn.b);
                        if idx == NO_ID { return false; }
                        idx = vn_opt_deref(ctx, idx);
                        let b1 = vn_mk_bin(ctx, VN_LTEQ, vn_mk_int(ctx, i128_zero()), idx);
                        let b2 = vn_mk_bin(ctx, VN_LT, idx, vn_mk_int(ctx, i128_from_i64(fa_sz)));
                        vn_add_ovf(ctx, vn_mk_bin(ctx, VN_AND, b1, b2));
                        var rv = if rhs_nid == NO_ID { vn_mk_int(ctx, i128_one()) } else { vn_tr_expr(ctx, rhs_nid) };
                        if rv == NO_ID { return false; }
                        rv = vn_opt_deref(ctx, rv);
                        let cur_arr = ctx.sval_fields[(sv.f_off + (fi as u32)) as i64];
                        let est = if g_ast_types[fa_et as i64].kind == TY_BOOL { -2 } else { g_ast_types[fa_et as i64].storage as i32 };
                        let cur_v = if op == TK_ASSIGN { NO_ID } else { vn_mk_select(ctx, cur_arr, idx, est) };
                        let ok_op, val_nid = vn_apply_assign_op(ctx, op, fa_et, cur_v, rv);
                        if !ok_op { return false; }
                        let new_arr = vn_new(ctx, VnNode { kind: VN_STORE, a: cur_arr, b: idx, c: val_nid, aux: est });
                        let nf_off = ctx.sval_fields.len as u32;
                        var k_f: u32 = 0;
                        while k_f < sv.f_len {
                            ctx.sval_fields.push(if k_f == (fi as u32) { new_arr } else { ctx.sval_fields[(sv.f_off + k_f) as i64] });
                            k_f += 1;
                        }
                        var new_s = vn_mk_struct_val(ctx, sv.st_id, nf_off, sv.f_len);
                        if !vn_emit_struct_invs(ctx, sv.st_id, new_s, 1) { return false; }
                        if fa_opt_wrap {
                            let of_off = ctx.sval_fields.len as u32;
                            ctx.sval_fields.push(fa_opt_some);
                            ctx.sval_fields.push(new_s);
                            new_s = vn_mk_struct_val(ctx, fa_opt_tag, of_off, 2);
                        }
                        vn_bind_var(ctx, svid, new_s);
                        return true;
                    }
                }
            }
        }
        vn_fail(ctx, "unsupported slice assignment target in native VC");
        return false;
    }
    if lvn.kind == NK_DOT {
        // Struct-slice element field assignment: `xs[i].field = v` / `+= v` / `++`
        if lvn.a != NO_ID && lvn.a < g_ast_nodes.len && g_ast_nodes[lvn.a as i64].kind == NK_INDEX {
            let ixn = g_ast_nodes[lvn.a as i64];
            let rpi = vn_resolve_or_mk_subslice(ctx, ixn.a);
            if rpi >= 0 {
                let ety = vn_slice_elem_ty(ctx, rpi);
                let ok_fs, fs_id = vn_is_flat_scalar_struct(ety);
                if ok_fs {
                    let fi = vn_struct_field_idx(fs_id, lvn.text);
                    if fi >= 0 {
                        var idx = vn_tr_expr(ctx, ixn.b);
                        if idx == NO_ID { return false; }
                        idx = vn_opt_deref(ctx, idx);
                        vn_add_bounds_ovf(ctx, rpi, idx);
                        let eff_idx = vn_slice_eff_idx(ctx, rpi, idx);
                        let cur_el = vn_read_soa_elem(ctx, rpi, fs_id, eff_idx);
                        let cur_sv = ctx.svals[ctx.nodes[cur_el as i64].a as i64];
                        let walk = ctx.sval_fields[(cur_sv.f_off + (fi as u32)) as i64];
                        var rv = if rhs_nid == NO_ID { vn_mk_int(ctx, i128_one()) } else { vn_tr_expr(ctx, rhs_nid) };
                        if rv == NO_ID { return false; }
                        rv = vn_opt_deref(ctx, rv);
                        var fty = NO_ID;
                        let st_f = g_ast_structs[fs_id as i64];
                        var fp2: i32 = 0; var fii2: u32 = 0;
                        while fii2 < st_f.fields_len {
                            let fl2 = g_ast_fields[(st_f.fields_off + fii2) as i64];
                            if !fl2.is_pad {
                                if fp2 == fi { fty = fl2.type_id; break; }
                                fp2 += 1;
                            }
                            fii2 += 1;
                        }
                        let ok_op, new_fv = vn_apply_assign_op(ctx, op, fty, walk, rv);
                        if !ok_op { return false; }
                        let nf_off = ctx.sval_fields.len as u32;
                        var k_f: u32 = 0;
                        while k_f < cur_sv.f_len {
                            ctx.sval_fields.push(if k_f == (fi as u32) { new_fv } else { ctx.sval_fields[(cur_sv.f_off + k_f) as i64] });
                            k_f += 1;
                        }
                        let new_el = vn_mk_struct_val(ctx, fs_id, nf_off, cur_sv.f_len);
                        if !vn_emit_struct_invs(ctx, fs_id, new_el, 1) { return false; }
                        let fest = if fty != NO_ID && g_ast_types[fty as i64].kind == TY_BOOL { -2 }
                                   else if fty != NO_ID && g_ast_types[fty as i64].kind == TY_INT { g_ast_types[fty as i64].storage as i32 }
                                   else { IS_I64 };
                        let cur_a = vn_get_soa_arr(ctx, rpi, fi as u32);
                        let new_a = vn_new(ctx, VnNode { kind: VN_STORE, a: cur_a, b: eff_idx, c: new_fv, aux: fest });
                        vn_set_soa_arr(ctx, rpi, fi as u32, new_a);
                        return true;
                    }
                }
            }
        }
        // Support arbitrary nested field chains `r.origin.x = v` / `+= v` / `++` (up to depth 8).
        var chain: u32[8] = [0; 8];
        var depth: i64    = 0;
        var cur_n = lhs_nid;
        while cur_n != NO_ID && cur_n < g_ast_nodes.len && g_ast_nodes[cur_n as i64].kind == NK_DOT && depth < 8 {
            chain[depth] = cur_n;
            depth += 1;
            cur_n = g_ast_nodes[cur_n as i64].a;
        }
        if cur_n != NO_ID && cur_n < g_ast_nodes.len && g_ast_nodes[cur_n as i64].kind == NK_IDENT {
            let svid = if cur_n < g_tc_nsym.len { g_tc_nsym[cur_n as i64] } else { NO_ID };
            var cur_s = if svid != NO_ID { vn_lookup_var(ctx, svid) } else { NO_ID };
            var opt_wrap = false;
            var opt_tag:  u32 = 0;
            var opt_some: u32 = NO_ID;
            if cur_s != NO_ID && vn_is_opt_val(ctx, cur_s) {
                opt_wrap = true;
                opt_tag = ctx.svals[ctx.nodes[cur_s as i64].a as i64].st_id;
                opt_some = vn_opt_is_some(ctx, cur_s);
                vn_add_ovf(ctx, opt_some);
                cur_s = vn_opt_deref(ctx, cur_s);
            }
            if cur_s != NO_ID && cur_s < ctx.nodes.len && ctx.nodes[cur_s as i64].kind == VN_STRUCT {
                var parents: u32[8] = [0; 8];
                var fidxs:   i32[8] = [0; 8];
                var ok_chain = true;
                var ci = depth - 1;
                var walk = cur_s;
                var lev: i64 = 0;
                while ci >= 0 {
                    if walk == NO_ID || walk >= ctx.nodes.len || ctx.nodes[walk as i64].kind != VN_STRUCT {
                        ok_chain = false; break;
                    }
                    let sv = ctx.svals[ctx.nodes[walk as i64].a as i64];
                    let fi = vn_struct_field_idx(sv.st_id, g_ast_nodes[chain[ci] as i64].text);
                    if fi < 0 || (fi as u32) >= sv.f_len { ok_chain = false; break; }
                    parents[lev] = walk;
                    fidxs[lev] = fi;
                    walk = ctx.sval_fields[(sv.f_off + (fi as u32)) as i64];
                    lev += 1;
                    ci -= 1;
                }
                if ok_chain && lev == depth {
                    var rv = if rhs_nid == NO_ID { vn_mk_int(ctx, i128_one()) } else { vn_tr_expr(ctx, rhs_nid) };
                    if rv == NO_ID { return false; }
                    rv = vn_opt_deref(ctx, rv);
                    let leaf_p = parents[depth - 1];
                    let leaf_sv = ctx.svals[ctx.nodes[leaf_p as i64].a as i64];
                    let leaf_fi = fidxs[depth - 1];
                    var leaf_ty = vn_node_ty(lhs_nid);
                    if leaf_sv.st_id < g_ast_structs.len {
                        let pst = g_ast_structs[leaf_sv.st_id as i64];
                        var fpos: i32 = 0;
                        var fii:  u32 = 0;
                        while fii < pst.fields_len {
                            let fl = g_ast_fields[(pst.fields_off + fii) as i64];
                            if !fl.is_pad {
                                if fpos == leaf_fi { leaf_ty = fl.type_id; break; }
                                fpos += 1;
                            }
                            fii += 1;
                        }
                    }
                    let ok_op, new_fv = vn_apply_assign_op(ctx, op, leaf_ty, walk, rv);
                    if !ok_op { return false; }
                    var rebuilt = new_fv;
                    var ri = depth - 1;
                    while ri >= 0 {
                        let psv = ctx.svals[ctx.nodes[parents[ri] as i64].a as i64];
                        let pfi = fidxs[ri] as u32;
                        let f_off = ctx.sval_fields.len as u32;
                        var j: u32 = 0;
                        while j < psv.f_len {
                            ctx.sval_fields.push(if j == pfi { rebuilt } else { ctx.sval_fields[(psv.f_off + j) as i64] });
                            j += 1;
                        }
                        rebuilt = vn_mk_struct_val(ctx, psv.st_id, f_off, psv.f_len);
                        ri -= 1;
                    }
                    if opt_wrap {
                        let of_off = ctx.sval_fields.len as u32;
                        ctx.sval_fields.push(opt_some);
                        ctx.sval_fields.push(rebuilt);
                        rebuilt = vn_mk_struct_val(ctx, opt_tag, of_off, 2);
                    }
                    vn_bind_var(ctx, svid, rebuilt);
                    return true;
                }
            }
        }
    }
    if lvn.kind != NK_IDENT || lhs_nid >= g_tc_nsym.len || g_tc_nsym[lhs_nid as i64] == NO_ID {
        vn_fail(ctx, "unsupported assignment target in native VC");
        return false;
    }
    let vid = g_tc_nsym[lhs_nid as i64];
    var rv = if rhs_nid == NO_ID { vn_mk_int(ctx, i128_one()) } else { vn_tr_expr(ctx, rhs_nid) };
    if rv == NO_ID { return false; }
    let vty = g_tc_vars[vid as i64].type_id;
    let ok_opt_v, opt_sub = vn_is_opt_ref(vty);
    if ok_opt_v {
        if op == TK_ASSIGN && vn_is_opt_val(ctx, rv) {
            vn_bind_var(ctx, vid, rv);
            return true;
        }
        let cur_opt = vn_lookup_var(ctx, vid);
        let is_param_ref = (g_tc_vars[vid as i64].flags & VF_ISPARAM) != 0 && (g_tc_vars[vid as i64].flags & VF_ISVAR) == 0;
        if op == TK_ASSIGN && !is_param_ref {
            vn_bind_var(ctx, vid, vn_mk_opt_val(ctx, opt_sub, vn_mk_bool(ctx, true), rv));
            return true;
        }
        if cur_opt == NO_ID || !vn_is_opt_val(ctx, cur_opt) {
            vn_fail(ctx, "untracked optional ref assignment in native VC");
            return false;
        }
        let is_s = vn_opt_is_some(ctx, cur_opt);
        vn_add_ovf(ctx, is_s);
        let cur_val = vn_opt_deref(ctx, cur_opt);
        rv = vn_opt_deref(ctx, rv);
        let ok_op, nv = vn_apply_assign_op(ctx, op, opt_sub, cur_val, rv);
        if !ok_op { return false; }
        vn_bind_var(ctx, vid, vn_mk_opt_val(ctx, opt_sub, is_s, nv));
        return true;
    }
    rv = vn_opt_deref(ctx, rv);
    if op == TK_ASSIGN {
        vn_bind_var(ctx, vid, rv);
        return true;
    }
    let cv = vn_lookup_var(ctx, vid);
    if cv == NO_ID { vn_fail(ctx, "untracked compound assignment var in native VC"); return false; }
    let ok_op, nv = vn_apply_assign_op(ctx, op, vty, cv, rv);
    if !ok_op { return false; }
    vn_bind_var(ctx, vid, nv);
    return true;
}

fn vn_tr_assign_stmt(ctx: VnCtx&, sn: AstNode) -> bool {
    return vn_tr_assign_core(ctx, sn.a, sn.op, sn.b);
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
    return vn_tr_assign_core(ctx, sn.a, if sn.op == TK_DEC { TK_MINUSEQ } else { TK_PLUSEQ }, NO_ID);
}

// Symbolically execute a structured loop body (including nested loops, slice writes,
// modular calls, assert/prove, ghost blocks, and early return/break/continue),
// merging `if/else` modified vars & slices via `vn_mk_ite_val`.
// Returns `(ok, exited)` where `exited` is true iff all control-flow paths exited via return/break/continue.
recursive fn vn_tr_loop_stmt(ctx: VnCtx&, nid: u32) -> bool, bool {
    if !ctx.ok || nid == NO_ID || nid >= g_ast_nodes.len { return false, false; }
    let sn = g_ast_nodes[nid as i64];
    let sk = sn.kind;
    if vn_is_contract_call(nid) { return true, false; }
    let is_ap, ok_ap = vn_tr_assert_or_prove_stmt(ctx, nid);
    if is_ap { return ok_ap, false; }
    if sk == NK_BLOCK {
        let saved_b = ctx.binds.len;
        let saved_d = ctx.defer_stack.len;
        let is_g = (sn.flags & NF_FLAG6) != 0;
        let saved_sp = ctx.in_spec;
        if is_g { ctx.in_spec = true; }
        var i: u32 = 0;
        while i < sn.b {
            let ok_s, ex_s = vn_tr_loop_stmt(ctx, g_ast_node_ids[(sn.a + i) as i64]);
            if !ok_s {
                ctx.in_spec = saved_sp;
                ctx.defer_stack.pop_n(ctx.defer_stack.len - saved_d);
                ctx.binds.pop_n(ctx.binds.len - saved_b);
                return false, false;
            }
            if ex_s {
                ctx.in_spec = saved_sp;
                ctx.defer_stack.pop_n(ctx.defer_stack.len - saved_d);
                ctx.binds.pop_n(ctx.binds.len - saved_b);
                return true, true;
            }
            i += 1;
        }
        if sn.c != NO_ID {
            let ok_c, ex_c = vn_tr_loop_stmt(ctx, sn.c);
            if ok_c && !ex_c && !vn_run_defers(ctx, saved_d) {
                ctx.in_spec = saved_sp;
                ctx.defer_stack.pop_n(ctx.defer_stack.len - saved_d);
                ctx.binds.pop_n(ctx.binds.len - saved_b);
                return false, false;
            }
            ctx.in_spec = saved_sp;
            ctx.defer_stack.pop_n(ctx.defer_stack.len - saved_d);
            ctx.binds.pop_n(ctx.binds.len - saved_b);
            return ok_c, ex_c;
        }
        let ok_df = vn_run_defers(ctx, saved_d);
        ctx.in_spec = saved_sp;
        ctx.defer_stack.pop_n(ctx.defer_stack.len - saved_d);
        ctx.binds.pop_n(ctx.binds.len - saved_b);
        return ok_df, false;
    }
    if sk == NK_VARDECL {
        let vd = g_ast_vardecls[sn.b as i64];
        let dc = bce_vardecl_def_count(nid);
        let is_g = (sn.flags & NF_FLAG6) != 0;
        let saved_sp = ctx.in_spec;
        if is_g { ctx.in_spec = true; }
        if dc >= 2 && dc <= 8 && vd.inits_len == 1 {
            let iv = vn_tr_expr(ctx, g_ast_node_ids[vd.inits_off as i64]);
            ctx.in_spec = saved_sp;
            if iv == NO_ID || ctx.nodes[iv as i64].kind != VN_STRUCT {
                vn_fail(ctx, "multi-variable declaration expects tuple call result");
                return false, false;
            }
            let tsv = ctx.svals[ctx.nodes[iv as i64].a as i64];
            if (tsv.st_id & VN_TUPLE_TAG_BASE) == 0 || tsv.f_len != dc {
                vn_fail(ctx, "multi-variable declaration arity mismatch");
                return false, false;
            }
            var di: u32 = 0;
            while di < dc {
                let dvid = bce_vardecl_def_at(nid, di);
                let dvty = if dvid != NO_ID && dvid < g_tc_vars.len { g_tc_vars[dvid as i64].type_id } else { NO_ID };
                vn_bind_var(ctx, dvid, vn_coerce_opt(ctx, ctx.sval_fields[(tsv.f_off + di) as i64], dvty));
                di += 1;
            }
            return true, false;
        }
        if dc != 1 || vd.inits_len != 1 {
            ctx.in_spec = saved_sp;
            vn_fail(ctx, "unsupported multi-variable declaration in loop body");
            return false, false;
        }
        let vid = bce_vardecl_def_at(nid, 0);
        let iv0 = vn_tr_expr(ctx, g_ast_node_ids[vd.inits_off as i64]);
        ctx.in_spec = saved_sp;
        if iv0 == NO_ID { return false, false; }
        let vty = if vid != NO_ID && vid < g_tc_vars.len { g_tc_vars[vid as i64].type_id } else { NO_ID };
        vn_bind_var(ctx, vid, vn_coerce_opt(ctx, iv0, vty));
        return true, false;
    }
    if sk == NK_DEFER {
        ctx.defer_stack.push(nid);
        return true, false;
    }
    if sk == NK_ASSIGN { return vn_tr_assign_stmt(ctx, sn), false; }
    if sk == NK_INCDEC { return vn_tr_incdec_stmt(ctx, sn), false; }
    if sk == NK_WHILE { return vn_tr_while_loop(ctx, nid), false; }
    if sk == NK_FORLOOP { return vn_tr_for_loop(ctx, nid), false; }
    if sk == NK_CALL {
        let ok_mc, _ = vn_tr_modular_call(ctx, nid, true);
        if ok_mc { return true, false; }
        if !ctx.ok { return false, false; }
    }
    if sk == NK_RETURN {
        if ctx.ens_expr_nid == NO_ID {
            vn_fail(ctx, "early return in loop requires active postcondition");
            return false, false;
        }
        var rv = NO_ID;
        if sn.b == 1 {
            rv = vn_tr_expr(ctx, g_ast_node_ids[sn.a as i64]);
            if rv == NO_ID { return false, false; }
            rv = vn_coerce_opt(ctx, rv, vn_ret_slot_ty(ctx.fn_id, ctx.sp_id, 0));
        } else if sn.b >= 2 && sn.b <= 8 {
            var rvals: u32[8] = [0; 8];
            var ri:    u32    = 0;
            while ri < sn.b {
                var rvi = vn_tr_expr(ctx, g_ast_node_ids[(sn.a + ri) as i64]);
                if rvi == NO_ID { return false, false; }
                rvi = vn_coerce_opt(ctx, rvi, vn_ret_slot_ty(ctx.fn_id, ctx.sp_id, ri));
                rvals[ri as i64] = rvi;
                ri += 1;
            }
            let f_off = ctx.sval_fields.len as u32;
            ri = 0;
            while ri < sn.b { ctx.sval_fields.push(rvals[ri as i64]); ri += 1; }
            rv = vn_mk_struct_val(ctx, VN_TUPLE_TAG_BASE | sn.b, f_off, sn.b);
        } else if sn.b != 0 {
            vn_fail(ctx, "native VC supports 0 to 8 early return values");
            return false, false;
        }
        let is_err_ret = sn.text.len > 0 || (sn.flags & NF_FLAG1) != 0;
        if !vn_run_defers(ctx, ctx.defer_base, is_err_ret) { return false, false; }
        let ret_assump = vn_conjoin_scope_assumps(ctx, ctx.path_cond, ctx.cur_sa_mark);
        let saved_res = ctx.result_vn;
        let saved_sp = ctx.in_spec;
        ctx.result_vn = rv;
        ctx.in_spec = true;
        let ret_goal = vn_tr_expr(ctx, ctx.ens_expr_nid);
        ctx.in_spec = saved_sp;
        ctx.result_vn = saved_res;
        if ret_goal == NO_ID || !ctx.ok { return false, false; }
        ctx.loop_vcs.push(VnLoopVc { assump: ret_assump, goal: ret_goal, kind: VN_LVC_EARLY_RET });
        return true, true;
    }
    if sk == NK_BREAK {
        if sn.a != NO_ID {
            vn_fail(ctx, "break with value unsupported in verified loop");
            return false, false;
        }
        ctx.cur_has_break = true;
        if ctx.bmc_unwind > 0 {
            let p_now = if ctx.path_cond != NO_ID { ctx.path_cond } else { vn_mk_bool(ctx, true) };
            ctx.bmc_broke = if ctx.bmc_broke == NO_ID { p_now } else { vn_mk_bin(ctx, VN_OR, ctx.bmc_broke, p_now) };
            return true, true;
        }
        if !vn_run_defers(ctx, ctx.cur_loop_d) { return false, false; }
        let brk_assump = vn_conjoin_scope_assumps(ctx, ctx.path_cond, ctx.cur_sa_mark);
        let inv_brk = vn_tr_invs(ctx, ctx.cur_inv_off, ctx.cur_inv_len);
        if inv_brk == NO_ID || !ctx.ok { return false, false; }
        ctx.loop_vcs.push(VnLoopVc { assump: brk_assump, goal: inv_brk, kind: VN_LVC_STEP });
        return true, true;
    }
    if sk == NK_CONTINUE {
        if ctx.bmc_unwind > 0 { return true, false; }
        if !vn_run_defers(ctx, ctx.cur_loop_d) { return false, false; }
        let cont_assump = vn_conjoin_scope_assumps(ctx, ctx.path_cond, ctx.cur_sa_mark);
        let saved_for_b = ctx.binds.len;
        if ctx.cur_for_vid != NO_ID && ctx.cur_for_iarb != NO_ID {
            vn_bind_var(ctx, ctx.cur_for_vid, vn_mk_bin(ctx, VN_ADD, ctx.cur_for_iarb, vn_mk_int(ctx, i128_one())));
        }
        let inv_cont = vn_tr_invs(ctx, ctx.cur_inv_off, ctx.cur_inv_len);
        if inv_cont == NO_ID || !ctx.ok {
            if ctx.binds.len > saved_for_b { ctx.binds.pop_n(ctx.binds.len - saved_for_b); }
            return false, false;
        }
        ctx.loop_vcs.push(VnLoopVc { assump: cont_assump, goal: inv_cont, kind: VN_LVC_STEP });
        if ctx.cur_dec_nid != NO_ID && ctx.cur_dec_before != NO_ID {
            let dec_c = vn_tr_expr(ctx, ctx.cur_dec_nid);
            if dec_c == NO_ID || !ctx.ok {
                if ctx.binds.len > saved_for_b { ctx.binds.pop_n(ctx.binds.len - saved_for_b); }
                return false, false;
            }
            let d_ge0 = vn_mk_bin(ctx, VN_GTEQ, dec_c, vn_mk_int(ctx, i128_zero()));
            let d_lt = vn_mk_bin(ctx, VN_LT, dec_c, ctx.cur_dec_before);
            ctx.loop_vcs.push(VnLoopVc { assump: cont_assump, goal: vn_mk_bin(ctx, VN_AND, d_ge0, d_lt), kind: VN_LVC_TERM });
        }
        if ctx.binds.len > saved_for_b { ctx.binds.pop_n(ctx.binds.len - saved_for_b); }
        return true, true;
    }
    if sk == NK_CALL {
        let is_cb, _ = vn_tr_container_builtin(ctx, nid, true);
        if is_cb { return ctx.ok, false; }
        let ok_mc, _ = vn_tr_modular_call(ctx, nid, true);
        return ok_mc, false;
    }
    if sk == NK_IFEXPR {
        var c = vn_tr_expr(ctx, sn.a);
        if c == NO_ID { return false, false; }
        if vn_is_opt_val(ctx, c) { c = vn_opt_is_some(ctx, c); }
        let sb_pre, sc_pre = vn_snap_binds(ctx);
        let old_p = vn_push_path(ctx, c, false);
        let ok_t, ex_t = vn_tr_loop_stmt(ctx, sn.b);
        ctx.path_cond = old_p;
        if !ok_t {
            vn_restore_binds(ctx, sb_pre, sc_pre, true);
            return false, false;
        }
        let sb_then, _ = vn_snap_binds(ctx);
        vn_restore_binds(ctx, sb_pre, sc_pre, false);
        var ok_e = true;
        var ex_e = false;
        if sn.c != NO_ID {
            let _ = vn_push_path(ctx, c, true);
            ok_e, ex_e = vn_tr_loop_stmt(ctx, sn.c);
            ctx.path_cond = old_p;
            if !ok_e {
                vn_restore_binds(ctx, sb_pre, sc_pre, true);
                return false, false;
            }
        }
        if ex_t && ex_e {
            vn_restore_binds(ctx, sb_pre, sc_pre, true);
            return true, true;
        }
        if ex_t && !ex_e {
            ctx.snap_stack.pop_n(ctx.snap_stack.len - sb_pre);
            let nc = vn_mk_un(ctx, VN_NOT, c);
            ctx.path_cond = if old_p != NO_ID { vn_mk_bin(ctx, VN_AND, old_p, nc) } else { nc };
            return true, false;
        }
        if !ex_t && ex_e {
            var bi0: i64 = 0;
            while bi0 < sc_pre {
                ctx.binds[bi0].vn_id = ctx.snap_stack[sb_then + bi0].vn_id;
                bi0 += 1;
            }
            ctx.snap_stack.pop_n(ctx.snap_stack.len - sb_pre);
            ctx.path_cond = if old_p != NO_ID { vn_mk_bin(ctx, VN_AND, old_p, c) } else { c };
            return true, false;
        }
        var bi: i64 = 0;
        while bi < sc_pre {
            let vt = ctx.snap_stack[sb_then + bi].vn_id;
            let ve = ctx.binds[bi].vn_id;
            if vt != ve {
                ctx.binds[bi].vn_id = vn_mk_ite_val(ctx, c, vt, ve);
            }
            bi += 1;
        }
        ctx.snap_stack.pop_n(ctx.snap_stack.len - sb_pre);
        return true, false;
    }
    vn_fail(ctx, "unsupported statement inside verified loop body");
    return false, false;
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
    if ctx.bmc_unwind > 0 && ilen == 0 {
        // Zero-dependency Built-in Pure-K Bounded Loop Unrolling (linear exit-chain up to `ctx.bmc_unwind`)!
        let path_pre = ctx.path_cond;
        let saved_broke = ctx.bmc_broke;
        ctx.bmc_broke = NO_ID;
        let sc_outer = ctx.binds.len;
        let exit_mark = ctx.snap_stack.len;
        var n_exits: i64 = 0;
        var active = vn_mk_bool(ctx, true);
        var step: i64 = 0;
        while step < ctx.bmc_unwind {
            let cond = vn_tr_expr(ctx, sn.a);
            if cond == NO_ID || !ctx.ok {
                ctx.snap_stack.pop_n(ctx.snap_stack.len - exit_mark);
                ctx.bmc_broke = saved_broke;
                ctx.path_cond = path_pre;
                return false;
            }
            let exit_c = vn_mk_un(ctx, VN_NOT, cond);
            ctx.snap_stack.push(VnAstBind { vid: 0, vn_id: exit_c });
            var bi0: i64 = 0;
            while bi0 < sc_outer { ctx.snap_stack.push(ctx.binds[bi0]); bi0 += 1; }
            n_exits += 1;
            let run_c = vn_mk_bin(ctx, VN_AND, active, cond);
            ctx.path_cond = if path_pre != NO_ID { vn_mk_bin(ctx, VN_AND, path_pre, run_c) } else { run_c };
            ctx.bmc_broke = NO_ID;
            let ok_b, _ = vn_tr_loop_stmt(ctx, sn.b);
            ctx.path_cond = path_pre;
            if !ok_b || !ctx.ok {
                ctx.snap_stack.pop_n(ctx.snap_stack.len - exit_mark);
                ctx.bmc_broke = saved_broke;
                return false;
            }
            if ctx.binds.len > sc_outer { ctx.binds.pop_n(ctx.binds.len - sc_outer); }
            if ctx.bmc_broke != NO_ID {
                ctx.snap_stack.push(VnAstBind { vid: 0, vn_id: ctx.bmc_broke });
                bi0 = 0;
                while bi0 < sc_outer { ctx.snap_stack.push(ctx.binds[bi0]); bi0 += 1; }
                n_exits += 1;
                active = vn_mk_bin(ctx, VN_AND, run_c, vn_mk_un(ctx, VN_NOT, ctx.bmc_broke));
                ctx.bmc_broke = NO_ID;
            } else {
                active = run_c;
            }
            step += 1;
        }
        // Bound assumption: restrict BMC verification to traces finishing within `ctx.bmc_unwind` steps.
        let end_cond = vn_tr_expr(ctx, sn.a);
        ctx.bmc_broke = saved_broke;
        if end_cond == NO_ID || !ctx.ok {
            ctx.snap_stack.pop_n(ctx.snap_stack.len - exit_mark);
            ctx.path_cond = path_pre;
            return false;
        }
        let stride = 1 + sc_outer;
        var ei = n_exits;
        while ei > 0 {
            ei -= 1;
            let base = exit_mark + ei * stride;
            let ec = ctx.snap_stack[base].vn_id;
            var bi: i64 = 0;
            while bi < sc_outer {
                let ev = ctx.snap_stack[base + 1 + bi].vn_id;
                if ev != ctx.binds[bi].vn_id {
                    ctx.binds[bi].vn_id = vn_mk_ite_val(ctx, ec, ev, ctx.binds[bi].vn_id);
                }
                bi += 1;
            }
        }
        ctx.snap_stack.pop_n(ctx.snap_stack.len - exit_mark);
        let bound_ok = vn_mk_un(ctx, VN_NOT, vn_mk_bin(ctx, VN_AND, active, end_cond));
        if ctx.loop_depth == 0 {
            ctx.exit_assumps.push(bound_ok);
            ctx.path_cond = if path_pre != NO_ID { vn_mk_bin(ctx, VN_AND, path_pre, bound_ok) } else { bound_ok };
        } else {
            vn_add_scope_fact(ctx, bound_ok);
        }
        return true;
    }
    if ilen == 0 {
        return vn_tr_while_loop_houdini(ctx, sid);
    }
    let path_pre = ctx.path_cond;

    // 1. Base Case (Initiation): invariant must hold on loop entry under current path_cond & bindings.
    let inv_entry = vn_tr_invs(ctx, ioff, ilen);
    if inv_entry == NO_ID || !ctx.ok { return false; }
    let base_assump = vn_conjoin_scope_assumps(ctx, path_pre, if ctx.loop_depth > 0 { ctx.cur_sa_mark } else { 0 });
    ctx.loop_vcs.push(VnLoopVc { assump: base_assump, goal: inv_entry, kind: VN_LVC_BASE });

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

    let sv_ioff = ctx.cur_inv_off; let sv_ilen = ctx.cur_inv_len;
    let sv_dnid = ctx.cur_dec_nid; let sv_dbef = ctx.cur_dec_before;
    let sv_fvid = ctx.cur_for_vid; let sv_fiar = ctx.cur_for_iarb;
    let sv_sam = ctx.cur_sa_mark;  let sv_brk = ctx.cur_has_break; let sv_ld = ctx.cur_loop_d;
    ctx.cur_inv_off = ioff; ctx.cur_inv_len = ilen;
    ctx.cur_dec_nid = sn.c; ctx.cur_dec_before = dec_before;
    ctx.cur_for_vid = NO_ID; ctx.cur_for_iarb = NO_ID;
    ctx.cur_sa_mark = sa_mark; ctx.cur_has_break = false; ctx.cur_loop_d = ctx.defer_stack.len;

    ctx.loop_depth += 1;
    let ok_body, exited_body = vn_tr_loop_stmt(ctx, sn.b);
    ctx.loop_depth -= 1;
    let had_break = ctx.cur_has_break;
    ctx.cur_inv_off = sv_ioff; ctx.cur_inv_len = sv_ilen;
    ctx.cur_dec_nid = sv_dnid; ctx.cur_dec_before = sv_dbef;
    ctx.cur_for_vid = sv_fvid; ctx.cur_for_iarb = sv_fiar;
    ctx.cur_sa_mark = sv_sam;  ctx.cur_has_break = sv_brk; ctx.cur_loop_d = sv_ld;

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

    if !exited_body {
        let back_assump = vn_conjoin_scope_assumps(ctx, ctx.path_cond, sa_mark);
        // Invariant preservation at back-edge.
        let inv_after = vn_tr_invs(ctx, ioff, ilen);
        if inv_after == NO_ID || !ctx.ok {
            ctx.path_cond = path_pre;
            if ctx.scope_assumps.len > sa_mark { ctx.scope_assumps.pop_n(ctx.scope_assumps.len - sa_mark); }
            ctx.mod_scratch.pop_n(mod_cnt);
            vn_restore_binds(ctx, sb_pre, sc_pre, true);
            return false;
        }
        ctx.loop_vcs.push(VnLoopVc { assump: back_assump, goal: inv_after, kind: VN_LVC_STEP });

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
                assump: back_assump,
                goal:   vn_mk_bin(ctx, VN_AND, d_ge0, d_lt),
                kind:   VN_LVC_TERM,
            });
        }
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
    if inv_exit == NO_ID || !ctx.ok { return false; }
    var exit_fact = inv_exit;
    if !had_break {
        let cond_exit = vn_tr_expr(ctx, sn.a);
        if cond_exit == NO_ID || !ctx.ok { return false; }
        exit_fact = vn_mk_bin(ctx, VN_AND, inv_exit, vn_mk_un(ctx, VN_NOT, cond_exit));
    }
    if ctx.loop_depth == 0 {
        ctx.exit_assumps.push(exit_fact);
        ctx.path_cond = if path_pre != NO_ID { vn_mk_bin(ctx, VN_AND, path_pre, exit_fact) } else { exit_fact };
    } else {
        vn_add_scope_fact(ctx, exit_fact);
    }
    return true;
}

fn vn_tr_while_loop_houdini(ctx: VnCtx&, sid: u32) -> bool {
    let sn = g_ast_nodes[sid as i64];
    let path_pre = ctx.path_cond;
    let wbase_assump = vn_conjoin_scope_assumps(ctx, path_pre, if ctx.loop_depth > 0 { ctx.cur_sa_mark } else { 0 });

    let mod_base = ctx.mod_scratch.len;
    vn_collect_mods(ctx, sn.b, mod_base);
    let mod_cnt = ctx.mod_scratch.len - mod_base;
    if mod_cnt == 0 || mod_cnt > 8 {
        ctx.mod_scratch.pop_n(mod_cnt);
        vn_fail(ctx, "while loop requires an explicit invariant clause in native VC");
        return false;
    }

    var mod_vids:   u32[8] = [0; 8];
    var entry_vals: u32[8] = [0; 8];
    var arb_vals:   u32[8] = [0; 8];
    var after_vals: u32[8] = [0; 8];
    var exit_vals:  u32[8] = [0; 8];
    var mi:         i64    = 0;
    while mi < mod_cnt {
        let vid = ctx.mod_scratch[mod_base + mi];
        mod_vids[mi] = vid;
        entry_vals[mi] = vn_lookup_var(ctx, vid);
        mi += 1;
    }
    ctx.mod_scratch.pop_n(mod_cnt);

    // 1. Snapshot pre-loop bindings and evaluate condition & 1 symbolic body step on `sigma_arb`.
    let sb_pre, sc_pre = vn_snap_binds(ctx);
    mi = 0;
    while mi < mod_cnt {
        let fv = vn_mk_fresh_var_for_ast(ctx, mod_vids[mi]);
        if fv == NO_ID { vn_restore_binds(ctx, sb_pre, sc_pre, true); return false; }
        arb_vals[mi] = fv;
        vn_bind_var(ctx, mod_vids[mi], fv);
        mi += 1;
    }
    let ovf_mark = ctx.ovf_checks.len;
    let sa_mark = ctx.scope_assumps.len;
    ctx.path_cond = path_pre;
    let cond_arb = vn_tr_expr(ctx, sn.a);
    if cond_arb == NO_ID || !ctx.ok {
        ctx.path_cond = path_pre;
        if ctx.scope_assumps.len > sa_mark { ctx.scope_assumps.pop_n(ctx.scope_assumps.len - sa_mark); }
        vn_restore_binds(ctx, sb_pre, sc_pre, true);
        return false;
    }
    let cond_ovf_end = ctx.ovf_checks.len;
    let step_base_a = if path_pre != NO_ID { vn_mk_bin(ctx, VN_AND, path_pre, cond_arb) } else { cond_arb };
    ctx.path_cond = step_base_a;

    // Synthesize termination measure (explicit `decreases` or inferred from `while` condition comparison).
    var dec_mode: i32 = 0; // 1 = explicit sn.c, 2 = rhs - lhs, 3 = lhs - rhs, 4 = lhs
    var dec_arb = NO_ID;
    let cn = g_ast_nodes[sn.a as i64];
    if sn.c != NO_ID {
        dec_mode = 1;
        dec_arb = vn_tr_expr(ctx, sn.c);
    } else if cn.kind == NK_BINARY && (cn.op == TK_LT || cn.op == TK_LTEQ) {
        let dl = vn_tr_expr(ctx, cn.a);
        let dr = vn_tr_expr(ctx, cn.b);
        if dl != NO_ID && dr != NO_ID && !vn_ir_is_flt(ctx, dl) && !vn_ir_is_flt(ctx, dr) {
            dec_mode = 2;
            dec_arb = vn_mk_bin(ctx, VN_SUB, dr, dl);
        }
    } else if cn.kind == NK_BINARY && (cn.op == TK_GT || cn.op == TK_GTEQ) {
        let dl = vn_tr_expr(ctx, cn.a);
        let dr = vn_tr_expr(ctx, cn.b);
        if dl != NO_ID && dr != NO_ID && !vn_ir_is_flt(ctx, dl) && !vn_ir_is_flt(ctx, dr) {
            dec_mode = 3;
            dec_arb = vn_mk_bin(ctx, VN_SUB, dl, dr);
        }
    } else if cn.kind == NK_BINARY && cn.op == TK_NEQ {
        let dl = vn_tr_expr(ctx, cn.a);
        let dr = vn_tr_expr(ctx, cn.b);
        let is_z, zv = vn_const_int(ctx, dr);
        if dl != NO_ID && is_z && i128_is_zero(zv) && !vn_ir_is_flt(ctx, dl) {
            dec_mode = 4;
            dec_arb = dl;
        }
    }
    if dec_mode == 0 || dec_arb == NO_ID || !ctx.ok {
        ctx.path_cond = path_pre;
        if ctx.scope_assumps.len > sa_mark { ctx.scope_assumps.pop_n(ctx.scope_assumps.len - sa_mark); }
        if ctx.ovf_checks.len > ovf_mark { ctx.ovf_checks.pop_n(ctx.ovf_checks.len - ovf_mark); }
        vn_restore_binds(ctx, sb_pre, sc_pre, true);
        vn_fail(ctx, "while loop requires an explicit invariant clause in native VC");
        return false;
    }

    let sv_ioff = ctx.cur_inv_off; let sv_ilen = ctx.cur_inv_len;
    let sv_dnid = ctx.cur_dec_nid; let sv_dbef = ctx.cur_dec_before;
    let sv_fvid = ctx.cur_for_vid; let sv_fiar = ctx.cur_for_iarb;
    let sv_sam = ctx.cur_sa_mark;  let sv_brk = ctx.cur_has_break; let sv_ld = ctx.cur_loop_d;
    ctx.cur_inv_off = 0; ctx.cur_inv_len = 0;
    ctx.cur_dec_nid = NO_ID; ctx.cur_dec_before = NO_ID;
    ctx.cur_for_vid = NO_ID; ctx.cur_for_iarb = NO_ID;
    ctx.cur_sa_mark = sa_mark; ctx.cur_has_break = false; ctx.cur_loop_d = ctx.defer_stack.len;
    ctx.loop_depth += 1;
    let ok_b, exited_body = vn_tr_loop_stmt(ctx, sn.b);
    ctx.loop_depth -= 1;
    let had_break = ctx.cur_has_break;
    ctx.cur_inv_off = sv_ioff; ctx.cur_inv_len = sv_ilen;
    ctx.cur_dec_nid = sv_dnid; ctx.cur_dec_before = sv_dbef;
    ctx.cur_for_vid = sv_fvid; ctx.cur_for_iarb = sv_fiar;
    ctx.cur_sa_mark = sv_sam;  ctx.cur_has_break = sv_brk; ctx.cur_loop_d = sv_ld;

    if !ok_b || !ctx.ok || had_break || exited_body {
        ctx.path_cond = path_pre;
        if ctx.scope_assumps.len > sa_mark { ctx.scope_assumps.pop_n(ctx.scope_assumps.len - sa_mark); }
        if ctx.ovf_checks.len > ovf_mark { ctx.ovf_checks.pop_n(ctx.ovf_checks.len - ovf_mark); }
        vn_restore_binds(ctx, sb_pre, sc_pre, true);
        if ctx.ok { vn_fail(ctx, "while loop requires an explicit invariant clause in native VC"); }
        return false;
    }

    // Evaluate post-body termination measure while post-body bindings are live.
    var dec_after = NO_ID;
    if dec_mode == 1 { dec_after = vn_tr_expr(ctx, sn.c); }
    else if dec_mode == 2 {
        let dl = vn_tr_expr(ctx, cn.a); let dr = vn_tr_expr(ctx, cn.b);
        if dl != NO_ID && dr != NO_ID { dec_after = vn_mk_bin(ctx, VN_SUB, dr, dl); }
    } else if dec_mode == 3 {
        let dl = vn_tr_expr(ctx, cn.a); let dr = vn_tr_expr(ctx, cn.b);
        if dl != NO_ID && dr != NO_ID { dec_after = vn_mk_bin(ctx, VN_SUB, dl, dr); }
    } else if dec_mode == 4 {
        dec_after = vn_tr_expr(ctx, cn.a);
    }

    mi = 0;
    while mi < mod_cnt { after_vals[mi] = vn_lookup_var(ctx, mod_vids[mi]); mi += 1; }
    let body_sa_assump = vn_conjoin_scope_assumps(ctx, step_base_a, sa_mark);
    if ctx.scope_assumps.len > sa_mark { ctx.scope_assumps.pop_n(ctx.scope_assumps.len - sa_mark); }

    // Create fresh exit values.
    mi = 0;
    while mi < mod_cnt {
        let ev = vn_mk_fresh_var_for_ast(ctx, mod_vids[mi]);
        if ev == NO_ID {
            ctx.path_cond = path_pre;
            if ctx.ovf_checks.len > ovf_mark { ctx.ovf_checks.pop_n(ctx.ovf_checks.len - ovf_mark); }
            vn_restore_binds(ctx, sb_pre, sc_pre, true);
            return false;
        }
        exit_vals[mi] = ev;
        mi += 1;
    }

    // 2. Generate candidate invariant templates over modified integer/len variables & condition bounds.
    var c_entry: u32[20]  = [0; 20];
    var c_arb:   u32[20]  = [0; 20];
    var c_after: u32[20]  = [0; 20];
    var c_exit:  u32[20]  = [0; 20];
    var active:  bool[20] = [false; 20];
    var nc:      i64      = 0;
    let z0 = vn_mk_int(ctx, i128_zero());

    // Condition-bound template: `lhs <= rhs` (for `<`/`<=`) or `lhs >= rhs` (for `>`/`>=`)
    if cn.kind == NK_BINARY && (cn.op == TK_LT || cn.op == TK_LTEQ || cn.op == TK_GT || cn.op == TK_GTEQ) && nc < 20 {
        let b_op = if cn.op == TK_LT || cn.op == TK_LTEQ { VN_LTEQ } else { VN_GTEQ };
        let sb_c, sc_c = vn_snap_binds(ctx);
        vn_restore_binds(ctx, sb_pre, sc_pre, false);
        let el_e = vn_tr_expr(ctx, cn.a); let er_e = vn_tr_expr(ctx, cn.b);
        mi = 0; while mi < mod_cnt { vn_bind_var(ctx, mod_vids[mi], arb_vals[mi]); mi += 1; }
        let el_a = vn_tr_expr(ctx, cn.a); let er_a = vn_tr_expr(ctx, cn.b);
        mi = 0; while mi < mod_cnt { vn_bind_var(ctx, mod_vids[mi], after_vals[mi]); mi += 1; }
        let el_f = vn_tr_expr(ctx, cn.a); let er_f = vn_tr_expr(ctx, cn.b);
        mi = 0; while mi < mod_cnt { vn_bind_var(ctx, mod_vids[mi], exit_vals[mi]); mi += 1; }
        let el_x = vn_tr_expr(ctx, cn.a); let er_x = vn_tr_expr(ctx, cn.b);
        vn_restore_binds(ctx, sb_c, sc_c, true);
        if ctx.ok && el_e != NO_ID && er_e != NO_ID && el_a != NO_ID && er_a != NO_ID &&
           el_f != NO_ID && er_f != NO_ID && el_x != NO_ID && er_x != NO_ID {
            c_entry[nc] = vn_mk_bin(ctx, b_op, el_e, er_e);
            c_arb[nc] = vn_mk_bin(ctx, b_op, el_a, er_a);
            c_after[nc] = vn_mk_bin(ctx, b_op, el_f, er_f);
            c_exit[nc] = vn_mk_bin(ctx, b_op, el_x, er_x);
            active[nc] = true; nc += 1;
        } else {
            ctx.ok = true; ctx.fail_why.clear();
        }
    }

    var int_idxs: i64[8] = [0; 8];
    var n_ints:   i64    = 0;
    mi = 0;
    while mi < mod_cnt && nc < 18 {
        let vid = mod_vids[mi];
        let is_len_syn = (vid & 0xF0000000) == VN_SYN_LEN_BASE;
        let is_int_v = if is_len_syn { true }
                       else if (vid & 0xF0000000) != VN_SYN_SLICE_BASE && (vid & 0xF0000000) != VN_SYN_SOA_BASE && vid < g_tc_vars.len {
            let vty = vn_unwrap_ref(g_tc_vars[vid as i64].type_id);
            vty != NO_ID && vty < g_ast_types.len && g_ast_types[vty as i64].kind == TY_INT
        } else { false };
        if is_int_v && entry_vals[mi] != NO_ID && arb_vals[mi] != NO_ID && after_vals[mi] != NO_ID {
            int_idxs[n_ints] = mi; n_ints += 1;
            let ven = entry_vals[mi]; let varb = arb_vals[mi]; let vaf = after_vals[mi]; let vex = exit_vals[mi];
            // v >= 0
            c_entry[nc] = vn_mk_bin(ctx, VN_GTEQ, ven, z0);
            c_arb[nc] = vn_mk_bin(ctx, VN_GTEQ, varb, z0);
            c_after[nc] = vn_mk_bin(ctx, VN_GTEQ, vaf, z0);
            c_exit[nc] = vn_mk_bin(ctx, VN_GTEQ, vex, z0);
            active[nc] = true; nc += 1;
            if nc < 18 {
                // v >= v_entry
                c_entry[nc] = vn_mk_bin(ctx, VN_GTEQ, ven, ven);
                c_arb[nc] = vn_mk_bin(ctx, VN_GTEQ, varb, ven);
                c_after[nc] = vn_mk_bin(ctx, VN_GTEQ, vaf, ven);
                c_exit[nc] = vn_mk_bin(ctx, VN_GTEQ, vex, ven);
                active[nc] = true; nc += 1;
            }
            if nc < 18 {
                // v <= v_entry
                c_entry[nc] = vn_mk_bin(ctx, VN_LTEQ, ven, ven);
                c_arb[nc] = vn_mk_bin(ctx, VN_LTEQ, varb, ven);
                c_after[nc] = vn_mk_bin(ctx, VN_LTEQ, vaf, ven);
                c_exit[nc] = vn_mk_bin(ctx, VN_LTEQ, vex, ven);
                active[nc] = true; nc += 1;
            }
        }
        mi += 1;
    }

    // Pairwise affine conservation (`v1 + v2 == e1 + e2`) & offset (`v1 - v2 == e1 - e2`) invariants!
    var p1: i64 = 0;
    while p1 < n_ints && nc < 20 {
        var p2 = p1 + 1;
        while p2 < n_ints && nc < 20 {
            let i1 = int_idxs[p1]; let i2 = int_idxs[p2];
            let s_en = vn_mk_bin(ctx, VN_ADD, entry_vals[i1], entry_vals[i2]);
            c_entry[nc] = vn_mk_bin(ctx, VN_EQ, s_en, s_en);
            c_arb[nc] = vn_mk_bin(ctx, VN_EQ, vn_mk_bin(ctx, VN_ADD, arb_vals[i1], arb_vals[i2]), s_en);
            c_after[nc] = vn_mk_bin(ctx, VN_EQ, vn_mk_bin(ctx, VN_ADD, after_vals[i1], after_vals[i2]), s_en);
            c_exit[nc] = vn_mk_bin(ctx, VN_EQ, vn_mk_bin(ctx, VN_ADD, exit_vals[i1], exit_vals[i2]), s_en);
            active[nc] = true; nc += 1;
            if nc < 20 {
                let d_en = vn_mk_bin(ctx, VN_SUB, entry_vals[i1], entry_vals[i2]);
                c_entry[nc] = vn_mk_bin(ctx, VN_EQ, d_en, d_en);
                c_arb[nc] = vn_mk_bin(ctx, VN_EQ, vn_mk_bin(ctx, VN_SUB, arb_vals[i1], arb_vals[i2]), d_en);
                c_after[nc] = vn_mk_bin(ctx, VN_EQ, vn_mk_bin(ctx, VN_SUB, after_vals[i1], after_vals[i2]), d_en);
                c_exit[nc] = vn_mk_bin(ctx, VN_EQ, vn_mk_bin(ctx, VN_SUB, exit_vals[i1], exit_vals[i2]), d_en);
                active[nc] = true; nc += 1;
            }
            p2 += 1;
        }
        p1 += 1;
    }

    // 3. Houdini Fixed-Point Elimination (drops any candidate not proved on Base or Step).
    let req_h = if ctx.req_all_vn != NO_ID { ctx.req_all_vn } else { vn_mk_bool(ctx, true) };
    let base_h = if wbase_assump != NO_ID { vn_mk_bin(ctx, VN_AND, req_h, wbase_assump) } else { req_h };
    var k: i64 = 0;
    while k < nc {
        if active[k] {
            let bf = vn_mk_bin(ctx, VN_AND, base_h, vn_mk_un(ctx, VN_NOT, c_entry[k]));
            if vn_solve_formula(ctx, bf, NO_ID, -1, ctx.vars.len) != VN_RES_UNSAT { active[k] = false; }
        }
        k += 1;
    }
    let step_h0 = vn_mk_bin(ctx, VN_AND, req_h, body_sa_assump);
    var round: i64 = 0;
    while round <= nc {
        var cur_arb = vn_mk_bool(ctx, true);
        var has_a = false;
        k = 0;
        while k < nc {
            if active[k] {
                cur_arb = if !has_a { c_arb[k] } else { vn_mk_bin(ctx, VN_AND, cur_arb, c_arb[k]) };
                has_a = true;
            }
            k += 1;
        }
        let step_h = vn_mk_bin(ctx, VN_AND, step_h0, cur_arb);
        var dropped = false;
        k = 0;
        while k < nc {
            if active[k] {
                let sf = vn_mk_bin(ctx, VN_AND, step_h, vn_mk_un(ctx, VN_NOT, c_after[k]));
                if vn_solve_formula(ctx, sf, NO_ID, -1, ctx.vars.len) != VN_RES_UNSAT {
                    active[k] = false;
                    dropped = true;
                }
            }
            k += 1;
        }
        if !dropped { break; }
        round += 1;
    }

    // 4. Conjoin surviving inductive candidates and emit full Zero-TCB Hoare Base/Step/Safety/Term VCs!
    var inv_entry = vn_mk_bool(ctx, true);
    var inv_arb = vn_mk_bool(ctx, true);
    var inv_after = vn_mk_bool(ctx, true);
    var inv_exit = vn_mk_bool(ctx, true);
    var any_act = false;
    k = 0;
    while k < nc {
        if active[k] {
            if !any_act {
                inv_entry = c_entry[k]; inv_arb = c_arb[k]; inv_after = c_after[k]; inv_exit = c_exit[k];
                any_act = true;
            } else {
                inv_entry = vn_mk_bin(ctx, VN_AND, inv_entry, c_entry[k]);
                inv_arb = vn_mk_bin(ctx, VN_AND, inv_arb, c_arb[k]);
                inv_after = vn_mk_bin(ctx, VN_AND, inv_after, c_after[k]);
                inv_exit = vn_mk_bin(ctx, VN_AND, inv_exit, c_exit[k]);
            }
        }
        k += 1;
    }
    if !any_act || dec_after == NO_ID {
        ctx.path_cond = path_pre;
        if ctx.ovf_checks.len > ovf_mark { ctx.ovf_checks.pop_n(ctx.ovf_checks.len - ovf_mark); }
        vn_restore_binds(ctx, sb_pre, sc_pre, true);
        vn_fail(ctx, "while loop requires an explicit invariant clause in native VC");
        return false;
    }

    let cond_assump = if path_pre != NO_ID { vn_mk_bin(ctx, VN_AND, path_pre, inv_arb) } else { inv_arb };
    let full_step_a = vn_mk_bin(ctx, VN_AND, body_sa_assump, inv_arb);
    ctx.loop_vcs.push(VnLoopVc { assump: wbase_assump, goal: inv_entry, kind: VN_LVC_BASE });
    var oi = ovf_mark;
    while oi < cond_ovf_end {
        ctx.loop_vcs.push(VnLoopVc { assump: cond_assump, goal: ctx.ovf_checks[oi], kind: VN_LVC_SAFETY });
        oi += 1;
    }
    while oi < ctx.ovf_checks.len {
        ctx.loop_vcs.push(VnLoopVc { assump: full_step_a, goal: ctx.ovf_checks[oi], kind: VN_LVC_SAFETY });
        oi += 1;
    }
    if ctx.ovf_checks.len > ovf_mark { ctx.ovf_checks.pop_n(ctx.ovf_checks.len - ovf_mark); }
    ctx.loop_vcs.push(VnLoopVc { assump: full_step_a, goal: inv_after, kind: VN_LVC_STEP });
    let d_ge0_b = vn_mk_bin(ctx, VN_GTEQ, dec_arb, z0);
    let d_ge0_a = vn_mk_bin(ctx, VN_GTEQ, dec_after, z0);
    let d_lt = vn_mk_bin(ctx, VN_LT, dec_after, dec_arb);
    ctx.loop_vcs.push(VnLoopVc { assump: full_step_a, goal: vn_mk_bin(ctx, VN_AND, d_ge0_b, vn_mk_bin(ctx, VN_AND, d_ge0_a, d_lt)), kind: VN_LVC_TERM });
    ctx.used_houdini = true;

    // 5. Bind exit state & record `inv_exit && !cond_exit`.
    vn_restore_binds(ctx, sb_pre, sc_pre, true);
    ctx.path_cond = path_pre;
    mi = 0;
    while mi < mod_cnt { vn_bind_var(ctx, mod_vids[mi], exit_vals[mi]); mi += 1; }
    let cond_exit = vn_tr_expr(ctx, sn.a);
    if cond_exit == NO_ID || !ctx.ok { return false; }
    let exit_fact = vn_mk_bin(ctx, VN_AND, inv_exit, vn_mk_un(ctx, VN_NOT, cond_exit));
    if ctx.loop_depth == 0 {
        ctx.exit_assumps.push(exit_fact);
        ctx.path_cond = if path_pre != NO_ID { vn_mk_bin(ctx, VN_AND, path_pre, exit_fact) } else { exit_fact };
    } else {
        vn_add_scope_fact(ctx, exit_fact);
    }
    return true;
}

// Find a top-level universal quantifier `forall(k in lo..hi) body` in a postcondition expression
// so Zero-TCB Template Houdini can propose the prefix invariant `forall(k in lo..i) body`.
recursive fn vn_find_post_forall(nid: u32) -> u32 {
    if nid == NO_ID || nid >= g_ast_nodes.len { return NO_ID; }
    let n = g_ast_nodes[nid as i64];
    if n.kind == NK_QUANT && (n.flags & NF_FLAG0) == 0 { return nid; }
    if n.kind == NK_BINARY && n.op == TK_ANDAND {
        let l = vn_find_post_forall(n.a);
        if l != NO_ID { return l; }
        return vn_find_post_forall(n.b);
    }
    return NO_ID;
}

fn vn_mk_prefix_forall(ctx: VnCtx&, qnid: u32, hi_override: u32) -> u32 {
    if qnid == NO_ID || qnid >= g_ast_nodes.len { return NO_ID; }
    let n = g_ast_nodes[qnid as i64];
    if n.kind != NK_QUANT || (n.flags & NF_FLAG0) != 0 { return NO_ID; }
    let saved_sp = ctx.in_spec;
    ctx.in_spec = true;
    let lo_id = vn_tr_expr(ctx, n.a);
    if lo_id == NO_ID || !ctx.ok { ctx.in_spec = saved_sp; return NO_ID; }
    let qid = ctx.next_qid;
    ctx.next_qid += 1;
    let qvid = if qnid < g_tc_nsym.len { g_tc_nsym[qnid as i64] } else { NO_ID };
    ctx.qbinds.push(VnQBind { vid: qvid, name: n.text, qid: qid });
    let bd_id = vn_tr_expr(ctx, n.c);
    ctx.qbinds.pop();
    ctx.in_spec = saved_sp;
    if bd_id == NO_ID || !ctx.ok { return NO_ID; }
    return vn_new(ctx, VnNode { kind: VN_FORALL, a: lo_id, b: hi_override, c: bd_id, aux: qid });
}

fn vn_tr_for_loop_houdini(ctx: VnCtx&, sid: u32, loop_vid: u32, lo_vn: u32, hi_vn: u32) -> bool {
    let sn = g_ast_nodes[sid as i64];
    let fd = g_ast_fors[sn.b as i64];
    let path_pre = ctx.path_cond;
    let hi_eff = vn_mk_fresh_var_for_ast(ctx, loop_vid);
    if hi_eff == NO_ID { return false; }
    let hi_def = vn_mk_bin(ctx, VN_OR,
                           vn_mk_bin(ctx, VN_AND, vn_mk_bin(ctx, VN_LTEQ, lo_vn, hi_vn), vn_mk_bin(ctx, VN_EQ, hi_eff, hi_vn)),
                           vn_mk_bin(ctx, VN_AND, vn_mk_bin(ctx, VN_GT, lo_vn, hi_vn), vn_mk_bin(ctx, VN_EQ, hi_eff, lo_vn)));
    let path_with_hi = if path_pre != NO_ID { vn_mk_bin(ctx, VN_AND, path_pre, hi_def) } else { hi_def };
    let fbase_assump = vn_conjoin_scope_assumps(ctx, path_with_hi, if ctx.loop_depth > 0 { ctx.cur_sa_mark } else { 0 });

    let mod_base = ctx.mod_scratch.len;
    vn_collect_mods(ctx, fd.body, mod_base);
    let mod_cnt = ctx.mod_scratch.len - mod_base;
    if mod_cnt > 8 {
        ctx.mod_scratch.pop_n(mod_cnt);
        vn_fail(ctx, "for loop requires an explicit invariant clause in native VC");
        return false;
    }

    var mod_vids:   u32[8] = [0; 8];
    var entry_vals: u32[8] = [0; 8];
    var arb_vals:   u32[8] = [0; 8];
    var after_vals: u32[8] = [0; 8];
    var exit_vals:  u32[8] = [0; 8];
    var mi:         i64    = 0;
    while mi < mod_cnt {
        let vid = ctx.mod_scratch[mod_base + mi];
        mod_vids[mi] = vid;
        entry_vals[mi] = vn_lookup_var(ctx, vid);
        mi += 1;
    }
    ctx.mod_scratch.pop_n(mod_cnt);

    // 1. Create symbolic arbitrary iteration state `(i_arb, arb_vals)` and translate loop body ONCE.
    let sb_pre, sc_pre = vn_snap_binds(ctx);
    let i_arb = vn_mk_fresh_var_for_ast(ctx, loop_vid);
    if i_arb == NO_ID {
        vn_restore_binds(ctx, sb_pre, sc_pre, true);
        return false;
    }
    vn_bind_var(ctx, loop_vid, i_arb);
    mi = 0;
    while mi < mod_cnt {
        let fv = vn_mk_fresh_var_for_ast(ctx, mod_vids[mi]);
        if fv == NO_ID {
            vn_restore_binds(ctx, sb_pre, sc_pre, true);
            return false;
        }
        arb_vals[mi] = fv;
        vn_bind_var(ctx, mod_vids[mi], fv);
        mi += 1;
    }
    let range_c = vn_mk_bin(ctx, VN_AND,
                            vn_mk_bin(ctx, VN_LTEQ, lo_vn, i_arb),
                            vn_mk_bin(ctx, VN_LT, i_arb, hi_eff));
    let step_base = vn_mk_bin(ctx, VN_AND, path_with_hi, range_c);
    let ovf_mark = ctx.ovf_checks.len;
    let sa_mark = ctx.scope_assumps.len;
    let lvc_mark = ctx.loop_vcs.len;
    ctx.path_cond = step_base;

    let sv_ioff = ctx.cur_inv_off; let sv_ilen = ctx.cur_inv_len;
    let sv_dnid = ctx.cur_dec_nid; let sv_dbef = ctx.cur_dec_before;
    let sv_fvid = ctx.cur_for_vid; let sv_fiar = ctx.cur_for_iarb;
    let sv_sam = ctx.cur_sa_mark;  let sv_brk = ctx.cur_has_break; let sv_ld = ctx.cur_loop_d;
    ctx.cur_inv_off = 0;        ctx.cur_inv_len = 0;
    ctx.cur_dec_nid = NO_ID;    ctx.cur_dec_before = NO_ID;
    ctx.cur_for_vid = loop_vid; ctx.cur_for_iarb = i_arb;
    ctx.cur_sa_mark = sa_mark;  ctx.cur_has_break = false; ctx.cur_loop_d = ctx.defer_stack.len;

    ctx.loop_depth += 1;
    let ok_body, exited_body = vn_tr_loop_stmt(ctx, fd.body);
    ctx.loop_depth -= 1;
    let had_break = ctx.cur_has_break;
    ctx.cur_inv_off = sv_ioff; ctx.cur_inv_len = sv_ilen;
    ctx.cur_dec_nid = sv_dnid; ctx.cur_dec_before = sv_dbef;
    ctx.cur_for_vid = sv_fvid; ctx.cur_for_iarb = sv_fiar;
    ctx.cur_sa_mark = sv_sam;  ctx.cur_has_break = sv_brk; ctx.cur_loop_d = sv_ld;

    if !ok_body || !ctx.ok || had_break {
        ctx.path_cond = path_pre;
        if ctx.scope_assumps.len > sa_mark { ctx.scope_assumps.pop_n(ctx.scope_assumps.len - sa_mark); }
        vn_restore_binds(ctx, sb_pre, sc_pre, true);
        if ctx.ok { vn_fail(ctx, "for loop requires an explicit invariant clause in native VC"); }
        return false;
    }
    mi = 0;
    while mi < mod_cnt {
        after_vals[mi] = vn_lookup_var(ctx, mod_vids[mi]);
        mi += 1;
    }
    let body_sa_assump = vn_conjoin_scope_assumps(ctx, ctx.path_cond, sa_mark);
    let i_next = vn_mk_bin(ctx, VN_ADD, i_arb, vn_mk_int(ctx, i128_one()));

    // Allocate exit values early so candidate templates evaluate in all 4 states cleanly.
    mi = 0;
    while mi < mod_cnt {
        let ev = vn_mk_fresh_var_for_ast(ctx, mod_vids[mi]);
        if ev == NO_ID {
            ctx.path_cond = path_pre;
            if ctx.scope_assumps.len > sa_mark { ctx.scope_assumps.pop_n(ctx.scope_assumps.len - sa_mark); }
            vn_restore_binds(ctx, sb_pre, sc_pre, true);
            return false;
        }
        exit_vals[mi] = ev;
        mi += 1;
    }

    // 2. Propose candidate invariant templates (Zero-TCB: every candidate MUST pass Base & Step VCs).
    var c_entry: u32[16]  = [0; 16];
    var c_arb:   u32[16]  = [0; 16];
    var c_after: u32[16]  = [0; 16];
    var c_exit:  u32[16]  = [0; 16];
    var active:  bool[16] = [false; 16];
    var nc:      i64      = 0;

    let z0 = vn_mk_int(ctx, i128_zero());
    let d_en = z0;
    let d_ar = vn_mk_bin(ctx, VN_SUB, i_arb, lo_vn);
    let d_af = vn_mk_bin(ctx, VN_SUB, i_next, lo_vn);
    let d_ex = vn_mk_bin(ctx, VN_SUB, hi_eff, lo_vn);

    mi = 0;
    while mi < mod_cnt && nc < 14 {
        let vid = mod_vids[mi];
        let is_len_syn = (vid & 0xF0000000) == VN_SYN_LEN_BASE;
        if is_len_syn || ((vid & 0xF0000000) != VN_SYN_SLICE_BASE && vid < g_tc_vars.len) {
            let is_int_v = if is_len_syn { true } else {
                let vty = vn_unwrap_ref(g_tc_vars[vid as i64].type_id);
                vty != NO_ID && vty < g_ast_types.len && g_ast_types[vty as i64].kind == TY_INT
            };
            if is_int_v && entry_vals[mi] != NO_ID && arb_vals[mi] != NO_ID && after_vals[mi] != NO_ID {
                let ven = entry_vals[mi];
                let varb = arb_vals[mi];
                let vaf = after_vals[mi];
                let vex = exit_vals[mi];
                // Template 1: v >= 0
                c_entry[nc] = vn_mk_bin(ctx, VN_GTEQ, ven, z0);
                c_arb[nc] = vn_mk_bin(ctx, VN_GTEQ, varb, z0);
                c_after[nc] = vn_mk_bin(ctx, VN_GTEQ, vaf, z0);
                c_exit[nc] = vn_mk_bin(ctx, VN_GTEQ, vex, z0);
                active[nc] = true; nc += 1;
                if nc < 14 {
                    // Template 2: v >= v_entry
                    c_entry[nc] = vn_mk_bin(ctx, VN_GTEQ, ven, ven);
                    c_arb[nc] = vn_mk_bin(ctx, VN_GTEQ, varb, ven);
                    c_after[nc] = vn_mk_bin(ctx, VN_GTEQ, vaf, ven);
                    c_exit[nc] = vn_mk_bin(ctx, VN_GTEQ, vex, ven);
                    active[nc] = true; nc += 1;
                }
                if nc < 14 {
                    // Template 3: v <= v_entry + (i - lo)
                    c_entry[nc] = vn_mk_bin(ctx, VN_LTEQ, ven, vn_mk_bin(ctx, VN_ADD, ven, d_en));
                    c_arb[nc] = vn_mk_bin(ctx, VN_LTEQ, varb, vn_mk_bin(ctx, VN_ADD, ven, d_ar));
                    c_after[nc] = vn_mk_bin(ctx, VN_LTEQ, vaf, vn_mk_bin(ctx, VN_ADD, ven, d_af));
                    c_exit[nc] = vn_mk_bin(ctx, VN_LTEQ, vex, vn_mk_bin(ctx, VN_ADD, ven, d_ex));
                    active[nc] = true; nc += 1;
                }
                if nc < 14 {
                    // Template 4: v >= v_entry + (i - lo)
                    c_entry[nc] = vn_mk_bin(ctx, VN_GTEQ, ven, vn_mk_bin(ctx, VN_ADD, ven, d_en));
                    c_arb[nc] = vn_mk_bin(ctx, VN_GTEQ, varb, vn_mk_bin(ctx, VN_ADD, ven, d_ar));
                    c_after[nc] = vn_mk_bin(ctx, VN_GTEQ, vaf, vn_mk_bin(ctx, VN_ADD, ven, d_af));
                    c_exit[nc] = vn_mk_bin(ctx, VN_GTEQ, vex, vn_mk_bin(ctx, VN_ADD, ven, d_ex));
                    active[nc] = true; nc += 1;
                }
            }
        }
        mi += 1;
    }

    // Template 5: Prefix universal invariant `forall(k in lo..i) P(k)` extracted from postcondition!
    let qnid = vn_find_post_forall(ctx.ens_expr_nid);
    if qnid != NO_ID && nc < 16 {
        let sb_q, sc_q = vn_snap_binds(ctx);
        // Entry state
        vn_restore_binds(ctx, sb_pre, sc_pre, false);
        let qe = vn_mk_prefix_forall(ctx, qnid, lo_vn);
        // Arb state
        mi = 0;
        while mi < mod_cnt { vn_bind_var(ctx, mod_vids[mi], arb_vals[mi]); mi += 1; }
        let qar = vn_mk_prefix_forall(ctx, qnid, i_arb);
        // After state
        mi = 0;
        while mi < mod_cnt { vn_bind_var(ctx, mod_vids[mi], after_vals[mi]); mi += 1; }
        let qaf = vn_mk_prefix_forall(ctx, qnid, i_next);
        // Exit state
        mi = 0;
        while mi < mod_cnt { vn_bind_var(ctx, mod_vids[mi], exit_vals[mi]); mi += 1; }
        let qex = vn_mk_prefix_forall(ctx, qnid, hi_eff);
        vn_restore_binds(ctx, sb_q, sc_q, true);
        if ctx.ok && qe != NO_ID && qar != NO_ID && qaf != NO_ID && qex != NO_ID {
            c_entry[nc] = qe; c_arb[nc] = qar; c_after[nc] = qaf; c_exit[nc] = qex;
            active[nc] = true; nc += 1;
        } else {
            ctx.ok = true; ctx.fail_why.clear();
        }
    }

    // 3. Houdini Fixed-Point Elimination (drops any candidate not proved on Base or Step).
    let req_h = if ctx.req_all_vn != NO_ID { ctx.req_all_vn } else { vn_mk_bool(ctx, true) };
    let base_h = vn_mk_bin(ctx, VN_AND, req_h, fbase_assump);
    var k: i64 = 0;
    while k < nc {
        if active[k] {
            let bf = vn_mk_bin(ctx, VN_AND, base_h, vn_mk_un(ctx, VN_NOT, c_entry[k]));
            if vn_solve_formula(ctx, bf, NO_ID, -1, ctx.vars.len) != VN_RES_UNSAT {
                active[k] = false;
            }
        }
        k += 1;
    }
    if !exited_body {
        let step_h0 = vn_mk_bin(ctx, VN_AND, req_h, body_sa_assump);
        var round: i64 = 0;
        while round <= nc {
            var cur_arb = vn_mk_bool(ctx, true);
            var has_a = false;
            k = 0;
            while k < nc {
                if active[k] {
                    cur_arb = if !has_a { c_arb[k] } else { vn_mk_bin(ctx, VN_AND, cur_arb, c_arb[k]) };
                    has_a = true;
                }
                k += 1;
            }
            let step_h = vn_mk_bin(ctx, VN_AND, step_h0, cur_arb);
            var dropped = false;
            k = 0;
            while k < nc {
                if active[k] {
                    let sf = vn_mk_bin(ctx, VN_AND, step_h, vn_mk_un(ctx, VN_NOT, c_after[k]));
                    if vn_solve_formula(ctx, sf, NO_ID, -1, ctx.vars.len) != VN_RES_UNSAT {
                        active[k] = false;
                        dropped = true;
                    }
                }
                k += 1;
            }
            if !dropped { break; }
            round += 1;
        }
    }

    // 4. Conjoin surviving inductive candidates and emit full Zero-TCB Hoare VCs!
    var inv_entry = vn_mk_bool(ctx, true);
    var inv_arb = vn_mk_bool(ctx, true);
    var inv_after = vn_mk_bool(ctx, true);
    var inv_exit = vn_mk_bool(ctx, true);
    var any_act = false;
    k = 0;
    while k < nc {
        if active[k] {
            if !any_act {
                inv_entry = c_entry[k]; inv_arb = c_arb[k]; inv_after = c_after[k]; inv_exit = c_exit[k];
                any_act = true;
            } else {
                inv_entry = vn_mk_bin(ctx, VN_AND, inv_entry, c_entry[k]);
                inv_arb = vn_mk_bin(ctx, VN_AND, inv_arb, c_arb[k]);
                inv_after = vn_mk_bin(ctx, VN_AND, inv_after, c_after[k]);
                inv_exit = vn_mk_bin(ctx, VN_AND, inv_exit, c_exit[k]);
            }
        }
        k += 1;
    }

    // Verify body safety (ovf_checks) under synthesized `inv_arb`; if insufficient, fail closed as Unknown!
    let step_full = vn_conjoin_scope_assumps(ctx, vn_mk_bin(ctx, VN_AND, step_base, inv_arb), sa_mark);
    let step_check_a = vn_mk_bin(ctx, VN_AND, req_h, step_full);
    var oi_h = ovf_mark;
    while oi_h < ctx.ovf_checks.len {
        let of_h = vn_mk_bin(ctx, VN_AND, step_check_a, vn_mk_un(ctx, VN_NOT, ctx.ovf_checks[oi_h]));
        if vn_solve_formula(ctx, of_h, NO_ID, -1, ctx.vars.len) != VN_RES_UNSAT {
            ctx.ovf_checks.pop_n(ctx.ovf_checks.len - ovf_mark);
            ctx.loop_vcs.pop_n(ctx.loop_vcs.len - lvc_mark);
            if ctx.scope_assumps.len > sa_mark { ctx.scope_assumps.pop_n(ctx.scope_assumps.len - sa_mark); }
            vn_restore_binds(ctx, sb_pre, sc_pre, true);
            ctx.path_cond = path_pre;
            vn_fail(ctx, "for loop requires an explicit invariant clause (auto-synthesized invariant insufficient)");
            return false;
        }
        oi_h += 1;
    }
    ctx.used_houdini = true;

    // Strengthen any body-emitted VCs (early-return/assert/call-req) with synthesized `inv_arb`.
    var li = lvc_mark;
    while li < ctx.loop_vcs.len {
        let old_a = ctx.loop_vcs[li].assump;
        ctx.loop_vcs[li].assump = if old_a != NO_ID { vn_mk_bin(ctx, VN_AND, old_a, inv_arb) } else { inv_arb };
        li += 1;
    }
    ctx.loop_vcs.push(VnLoopVc { assump: fbase_assump, goal: inv_entry, kind: VN_LVC_BASE });
    vn_drain_ovf_to_loop_vcs(ctx, ovf_mark, step_full);
    if !exited_body {
        let back_assump = vn_mk_bin(ctx, VN_AND, body_sa_assump, inv_arb);
        ctx.loop_vcs.push(VnLoopVc { assump: back_assump, goal: inv_after, kind: VN_LVC_STEP });
    }

    // 5. Transition to Exit State (`i := hi_eff`, fresh `exit_vals`, `inv_exit`).
    if ctx.scope_assumps.len > sa_mark { ctx.scope_assumps.pop_n(ctx.scope_assumps.len - sa_mark); }
    vn_restore_binds(ctx, sb_pre, sc_pre, true);
    ctx.path_cond = path_pre;
    mi = 0;
    while mi < mod_cnt {
        vn_bind_var(ctx, mod_vids[mi], exit_vals[mi]);
        mi += 1;
    }
    let exit_fact = vn_mk_bin(ctx, VN_AND, hi_def, inv_exit);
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

    if ctx.bmc_unwind > 0 && fd.invs_len == 0 {
        // Zero-dependency Built-in Pure-K Bounded Loop Unrolling (linear exit-chain for `for` loops)!
        let path_pre = ctx.path_cond;
        let saved_broke = ctx.bmc_broke;
        ctx.bmc_broke = NO_ID;
        let sc_outer = ctx.binds.len;
        let exit_mark = ctx.snap_stack.len;
        var n_exits: i64 = 0;
        var active = vn_mk_bool(ctx, true);
        var cur_i = lo_vn;
        var step: i64 = 0;
        while step < ctx.bmc_unwind {
            let cond = vn_mk_bin(ctx, VN_LT, cur_i, hi_vn);
            let exit_c = vn_mk_un(ctx, VN_NOT, cond);
            ctx.snap_stack.push(VnAstBind { vid: 0, vn_id: exit_c });
            var bi0: i64 = 0;
            while bi0 < sc_outer { ctx.snap_stack.push(ctx.binds[bi0]); bi0 += 1; }
            n_exits += 1;
            let run_c = vn_mk_bin(ctx, VN_AND, active, cond);
            vn_bind_var(ctx, loop_vid, cur_i);
            ctx.path_cond = if path_pre != NO_ID { vn_mk_bin(ctx, VN_AND, path_pre, run_c) } else { run_c };
            ctx.bmc_broke = NO_ID;
            let ok_b, _ = vn_tr_loop_stmt(ctx, fd.body);
            ctx.path_cond = path_pre;
            if !ok_b || !ctx.ok {
                ctx.snap_stack.pop_n(ctx.snap_stack.len - exit_mark);
                ctx.bmc_broke = saved_broke;
                return false;
            }
            if ctx.binds.len > sc_outer { ctx.binds.pop_n(ctx.binds.len - sc_outer); }
            if ctx.bmc_broke != NO_ID {
                ctx.snap_stack.push(VnAstBind { vid: 0, vn_id: ctx.bmc_broke });
                bi0 = 0;
                while bi0 < sc_outer { ctx.snap_stack.push(ctx.binds[bi0]); bi0 += 1; }
                n_exits += 1;
                active = vn_mk_bin(ctx, VN_AND, run_c, vn_mk_un(ctx, VN_NOT, ctx.bmc_broke));
                ctx.bmc_broke = NO_ID;
            } else {
                active = run_c;
            }
            cur_i = vn_mk_bin(ctx, VN_ADD, cur_i, vn_mk_int(ctx, i128_one()));
            step += 1;
        }
        ctx.bmc_broke = saved_broke;
        let stride = 1 + sc_outer;
        var ei = n_exits;
        while ei > 0 {
            ei -= 1;
            let base = exit_mark + ei * stride;
            let ec = ctx.snap_stack[base].vn_id;
            var bi: i64 = 0;
            while bi < sc_outer {
                let ev = ctx.snap_stack[base + 1 + bi].vn_id;
                if ev != ctx.binds[bi].vn_id {
                    ctx.binds[bi].vn_id = vn_mk_ite_val(ctx, ec, ev, ctx.binds[bi].vn_id);
                }
                bi += 1;
            }
        }
        ctx.snap_stack.pop_n(ctx.snap_stack.len - exit_mark);
        let end_cond = vn_mk_bin(ctx, VN_LT, cur_i, hi_vn);
        let bound_ok = vn_mk_un(ctx, VN_NOT, end_cond);
        if ctx.loop_depth == 0 {
            ctx.exit_assumps.push(bound_ok);
            ctx.path_cond = if path_pre != NO_ID { vn_mk_bin(ctx, VN_AND, path_pre, bound_ok) } else { bound_ok };
        } else {
            vn_add_scope_fact(ctx, bound_ok);
        }
        return true;
    }

    if fd.invs_len == 0 {
        return vn_tr_for_loop_houdini(ctx, sid, loop_vid, lo_vn, hi_vn);
    }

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
    let fbase_assump = vn_conjoin_scope_assumps(ctx, path_with_hi, if ctx.loop_depth > 0 { ctx.cur_sa_mark } else { 0 });
    ctx.loop_vcs.push(VnLoopVc { assump: fbase_assump, goal: inv_entry, kind: VN_LVC_BASE });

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

    let sv_ioff = ctx.cur_inv_off; let sv_ilen = ctx.cur_inv_len;
    let sv_dnid = ctx.cur_dec_nid; let sv_dbef = ctx.cur_dec_before;
    let sv_fvid = ctx.cur_for_vid; let sv_fiar = ctx.cur_for_iarb;
    let sv_sam = ctx.cur_sa_mark;  let sv_brk = ctx.cur_has_break; let sv_ld = ctx.cur_loop_d;
    ctx.cur_inv_off = fd.invs_off; ctx.cur_inv_len = fd.invs_len;
    ctx.cur_dec_nid = NO_ID;       ctx.cur_dec_before = NO_ID;
    ctx.cur_for_vid = loop_vid;    ctx.cur_for_iarb = i_arb;
    ctx.cur_sa_mark = sa_mark;     ctx.cur_has_break = false; ctx.cur_loop_d = ctx.defer_stack.len;

    ctx.loop_depth += 1;
    let ok_body, exited_body = vn_tr_loop_stmt(ctx, fd.body);
    ctx.loop_depth -= 1;
    let had_break = ctx.cur_has_break;
    ctx.cur_inv_off = sv_ioff; ctx.cur_inv_len = sv_ilen;
    ctx.cur_dec_nid = sv_dnid; ctx.cur_dec_before = sv_dbef;
    ctx.cur_for_vid = sv_fvid; ctx.cur_for_iarb = sv_fiar;
    ctx.cur_sa_mark = sv_sam;  ctx.cur_has_break = sv_brk; ctx.cur_loop_d = sv_ld;

    if !ok_body || !ctx.ok {
        ctx.path_cond = path_pre;
        if ctx.scope_assumps.len > sa_mark { ctx.scope_assumps.pop_n(ctx.scope_assumps.len - sa_mark); }
        ctx.mod_scratch.pop_n(mod_cnt);
        vn_restore_binds(ctx, sb_pre, sc_pre, true);
        return false;
    }
    let step_full = vn_conjoin_scope_assumps(ctx, step_assump, sa_mark);
    vn_drain_ovf_to_loop_vcs(ctx, ovf_mark, step_full);

    if !exited_body {
        let back_assump = vn_conjoin_scope_assumps(ctx, ctx.path_cond, sa_mark);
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
        ctx.loop_vcs.push(VnLoopVc { assump: back_assump, goal: inv_after, kind: VN_LVC_STEP });
    }

    // 3. Exit State: fresh modified vars/slices with `i := hi_eff` (or `lo <= i_exit <= hi_eff` if `break`).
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
    var exit_i = hi_eff;
    var exit_irange = hi_def;
    if had_break {
        exit_i = vn_mk_fresh_var_for_ast(ctx, loop_vid);
        if exit_i == NO_ID { return false; }
        exit_irange = vn_mk_bin(ctx, VN_AND, hi_def,
                                vn_mk_bin(ctx, VN_AND, vn_mk_bin(ctx, VN_LTEQ, lo_vn, exit_i),
                                          vn_mk_bin(ctx, VN_LTEQ, exit_i, hi_eff)));
    }
    vn_bind_var(ctx, loop_vid, exit_i);
    let inv_exit = vn_tr_invs(ctx, fd.invs_off, fd.invs_len);
    ctx.binds.pop_n(ctx.binds.len - saved_b1);
    if inv_exit == NO_ID || !ctx.ok { return false; }
    let exit_fact = vn_mk_bin(ctx, VN_AND, exit_irange, inv_exit);
    if ctx.loop_depth == 0 {
        ctx.exit_assumps.push(exit_fact);
        ctx.path_cond = if path_pre != NO_ID { vn_mk_bin(ctx, VN_AND, path_pre, exit_fact) } else { exit_fact };
    } else {
        vn_add_scope_fact(ctx, exit_fact);
    }
    return true;
}

recursive fn vn_run_defers(ctx: VnCtx&, to_len: i64, on_error: bool = false) -> bool {
    var di = ctx.defer_stack.len - 1;
    while di >= to_len {
        let dnode = g_ast_nodes[ctx.defer_stack[di] as i64];
        let erronly = dnode.kind == NK_DEFER && (dnode.flags & NF_FLAG0) != 0;
        if !erronly || on_error {
            let dn = if dnode.kind == NK_DEFER { dnode.a } else { ctx.defer_stack[di] };
            let old_cb = ctx.cont_base;
            let old_db = ctx.defer_base;
            ctx.cont_base = ctx.cont_blk.len;
            ctx.defer_base = ctx.defer_stack.len;
            let ok_d, _, _ = vn_tr_block_ex(ctx, dn, 0, ctx.defer_stack.len);
            ctx.cont_base = old_cb;
            ctx.defer_base = old_db;
            if !ok_d || !ctx.ok { return false; }
        }
        di -= 1;
    }
    return true;
}

recursive fn vn_tr_cont(ctx: VnCtx&, cur_blk: u32, cur_idx: u32, cur_saved_d: i64) -> bool, bool, u32 {
    let ok_1, has_1, val_1 = vn_tr_block_ex(ctx, cur_blk, cur_idx, cur_saved_d);
    if !ok_1 || has_1 { return ok_1, has_1, val_1; }
    if ctx.cont_blk.len <= ctx.cont_base { return true, false, NO_ID; }
    let stash_mark = ctx.defer_stash.len;
    var di = cur_saved_d;
    while di < ctx.defer_stack.len {
        ctx.defer_stash.push(ctx.defer_stack[di]);
        di += 1;
    }
    if ctx.defer_stack.len > cur_saved_d { ctx.defer_stack.pop_n(ctx.defer_stack.len - cur_saved_d); }
    let top = ctx.cont_blk.len - 1;
    let nb = ctx.cont_blk[top];
    let ni = ctx.cont_idx[top];
    let nd = ctx.cont_saved_d[top];
    ctx.cont_blk.pop();
    ctx.cont_idx.pop();
    ctx.cont_saved_d.pop();
    let ok_2, has_2, val_2 = vn_tr_cont(ctx, nb, ni, nd);
    ctx.cont_blk.push(nb);
    ctx.cont_idx.push(ni);
    ctx.cont_saved_d.push(nd);
    var si = stash_mark;
    while si < ctx.defer_stash.len {
        ctx.defer_stack.push(ctx.defer_stash[si]);
        si += 1;
    }
    if ctx.defer_stash.len > stash_mark { ctx.defer_stash.pop_n(ctx.defer_stash.len - stash_mark); }
    return ok_2, has_2, val_2;
}

recursive fn vn_tr_block(ctx: VnCtx&, blk_nid: u32, start_idx: u32) -> bool, bool, u32 {
    return vn_tr_block_ex(ctx, blk_nid, start_idx, ctx.defer_stack.len);
}

recursive fn vn_tr_block_ex(ctx: VnCtx&, blk_nid: u32, start_idx: u32, saved_d: i64) -> bool, bool, u32 {
    if !ctx.ok || blk_nid == NO_ID || blk_nid >= g_ast_nodes.len { return false, false, NO_ID; }
    let bn = g_ast_nodes[blk_nid as i64];
    if bn.kind != NK_BLOCK { return vn_tr_stmt_or_expr(ctx, blk_nid); }
    let saved_b = ctx.binds.len;
    let init_d = ctx.defer_stack.len;
    var tail_is_stmt = false;
    if bn.c != NO_ID && bn.c < g_ast_nodes.len {
        let tk = g_ast_nodes[bn.c as i64].kind;
        if tk == NK_IFEXPR {
            let tty = vn_node_ty(bn.c);
            if g_ast_nodes[bn.c as i64].c == NO_ID || tty == NO_ID || tty >= g_ast_types.len ||
               g_ast_types[tty as i64].kind == TY_VOID {
                tail_is_stmt = true;
            }
        }
    }
    let stmt_lim = if tail_is_stmt { bn.b + 1 } else { bn.b };
    var i = start_idx;
    while i < stmt_lim {
        let sid = if i < bn.b { g_ast_node_ids[(bn.a + i) as i64] } else { bn.c };
        let sn = g_ast_nodes[sid as i64];
        let sk = sn.kind;
        if vn_is_contract_call(sid) { i += 1; continue; }
        if sk == NK_DEFER {
            ctx.defer_stack.push(sid);
            i += 1; continue;
        }
        if sk == NK_REVEAL {
            let rfid = if sid < g_tc_naux.len { g_tc_naux[sid as i64] } else { NO_ID };
            if rfid != NO_ID && rfid < g_ast_fns.len {
                if !vn_reveal_fn(ctx, rfid) {
                    ctx.defer_stack.pop_n(ctx.defer_stack.len - init_d);
                    ctx.binds.pop_n(ctx.binds.len - saved_b);
                    return false, false, NO_ID;
                }
            }
            i += 1; continue;
        }
        if sk == NK_BROADCAST_USE {
            let bfid = if sid < g_tc_naux.len { g_tc_naux[sid as i64] } else { NO_ID };
            if bfid != NO_ID && bfid < g_ast_fns.len {
                ctx.broadcast_fns.push(bfid);
                vn_fire_broadcast_lemma(ctx, bfid);
            }
            i += 1; continue;
        }
        if sk == NK_PROVE_BY {
            if (sn.flags & NF_FLAG0) != 0 {
                let ok_cm, val_cm = vn_eval_compute_bool(sn.a, ctx.revealed_fns[..]);
                if !ok_cm {
                    vn_fail(ctx, "prove(...) by(compute) requires a closed computable expression within step budget");
                    ctx.defer_stack.pop_n(ctx.defer_stack.len - init_d);
                    ctx.binds.pop_n(ctx.binds.len - saved_b);
                    return false, false, NO_ID;
                }
                if !val_cm {
                    let assump_cm = vn_conjoin_scope_assumps(ctx, ctx.path_cond, if ctx.loop_depth > 0 { ctx.cur_sa_mark } else { 0 });
                    ctx.loop_vcs.push(VnLoopVc { assump: assump_cm, goal: vn_mk_bool(ctx, false), kind: VN_LVC_ASSERT });
                } else {
                    let pb_sp = ctx.in_spec;
                    ctx.in_spec = true;
                    let outer_cm = vn_tr_expr(ctx, sn.a);
                    ctx.in_spec = pb_sp;
                    if outer_cm != NO_ID && ctx.ok {
                        vn_add_scope_fact(ctx, outer_cm);
                    } else {
                        ctx.ok = true;
                        ctx.fail_why.clear();
                    }
                }
                i += 1; continue;
            }
            if (sn.flags & NF_FLAG1) != 0 {
                let bv_r = vn_prove_bit_vector(sn.a);
                if bv_r == 3 {
                    vn_fail(ctx, "prove(...) by(bit_vector) could not decide expression (unknown)");
                    ctx.defer_stack.pop_n(ctx.defer_stack.len - init_d);
                    ctx.binds.pop_n(ctx.binds.len - saved_b);
                    return false, false, NO_ID;
                }
                if bv_r == 2 {
                    let assump_bv = vn_conjoin_scope_assumps(ctx, ctx.path_cond, if ctx.loop_depth > 0 { ctx.cur_sa_mark } else { 0 });
                    ctx.loop_vcs.push(VnLoopVc { assump: assump_bv, goal: vn_mk_bool(ctx, false), kind: VN_LVC_ASSERT });
                } else {
                    let pb_sp = ctx.in_spec;
                    ctx.in_spec = true;
                    let outer_bv = vn_tr_expr(ctx, sn.a);
                    ctx.in_spec = pb_sp;
                    if outer_bv != NO_ID && ctx.ok {
                        vn_add_scope_fact(ctx, outer_bv);
                    } else {
                        ctx.ok = true;
                        ctx.fail_why.clear();
                    }
                }
                i += 1; continue;
            }
            let pb_b, pb_c = vn_snap_binds(ctx);
            let pb_sa = ctx.scope_assumps.len;
            let pb_rev = ctx.revealed_fns.len;
            let pb_bc = ctx.broadcast_fns.len;
            let pb_uf = ctx.uf_apps.len;
            let pb_sp = ctx.in_spec;
            ctx.in_spec = true;
            let ok_pb, _, _ = vn_tr_block(ctx, sn.b, 0);
            if !ok_pb || !ctx.ok {
                ctx.in_spec = pb_sp;
                vn_restore_binds(ctx, pb_b, pb_c, true);
                if ctx.scope_assumps.len > pb_sa { ctx.scope_assumps.pop_n(ctx.scope_assumps.len - pb_sa); }
                if ctx.revealed_fns.len > pb_rev { ctx.revealed_fns.pop_n(ctx.revealed_fns.len - pb_rev); }
                if ctx.broadcast_fns.len > pb_bc { ctx.broadcast_fns.pop_n(ctx.broadcast_fns.len - pb_bc); }
                if ctx.uf_apps.len > pb_uf { ctx.uf_apps.pop_n(ctx.uf_apps.len - pb_uf); }
                ctx.defer_stack.pop_n(ctx.defer_stack.len - init_d);
                ctx.binds.pop_n(ctx.binds.len - saved_b);
                return false, false, NO_ID;
            }
            let goal_pb = vn_tr_expr(ctx, sn.a);
            let assump_pb = vn_conjoin_scope_assumps(ctx, ctx.path_cond, if ctx.loop_depth > 0 { ctx.cur_sa_mark } else { 0 });
            if goal_pb != NO_ID && ctx.ok {
                ctx.loop_vcs.push(VnLoopVc { assump: assump_pb, goal: goal_pb, kind: VN_LVC_ASSERT });
            }
            vn_restore_binds(ctx, pb_b, pb_c, true);
            if ctx.scope_assumps.len > pb_sa { ctx.scope_assumps.pop_n(ctx.scope_assumps.len - pb_sa); }
            if ctx.revealed_fns.len > pb_rev { ctx.revealed_fns.pop_n(ctx.revealed_fns.len - pb_rev); }
            if ctx.broadcast_fns.len > pb_bc { ctx.broadcast_fns.pop_n(ctx.broadcast_fns.len - pb_bc); }
            if ctx.uf_apps.len > pb_uf { ctx.uf_apps.pop_n(ctx.uf_apps.len - pb_uf); }
            let outer_pb = vn_tr_expr(ctx, sn.a);
            ctx.in_spec = pb_sp;
            if outer_pb == NO_ID || !ctx.ok {
                ctx.defer_stack.pop_n(ctx.defer_stack.len - init_d);
                ctx.binds.pop_n(ctx.binds.len - saved_b);
                return false, false, NO_ID;
            }
            vn_add_scope_fact(ctx, outer_pb);
            i += 1; continue;
        }
        let is_ap, ok_ap = vn_tr_assert_or_prove_stmt(ctx, sid);
        if is_ap {
            if !ok_ap {
                ctx.defer_stack.pop_n(ctx.defer_stack.len - init_d);
                ctx.binds.pop_n(ctx.binds.len - saved_b);
                return false, false, NO_ID;
            }
            i += 1; continue;
        }
        if sk == NK_VARDECL {
            let vd = g_ast_vardecls[sn.b as i64];
            let dc = bce_vardecl_def_count(sid);
            if dc >= 2 && dc <= 8 && vd.inits_len == 1 {
                let is_g = (sn.flags & NF_FLAG6) != 0;
                let saved_sp = ctx.in_spec;
                if is_g { ctx.in_spec = true; }
                let iv = vn_tr_expr(ctx, g_ast_node_ids[vd.inits_off as i64]);
                ctx.in_spec = saved_sp;
                if iv == NO_ID || ctx.nodes[iv as i64].kind != VN_STRUCT {
                    vn_fail(ctx, "multi-variable declaration expects tuple call result");
                    ctx.binds.pop_n(ctx.binds.len - saved_b);
                    return false, false, NO_ID;
                }
                let tsv = ctx.svals[ctx.nodes[iv as i64].a as i64];
                if (tsv.st_id & VN_TUPLE_TAG_BASE) == 0 || tsv.f_len != dc {
                    vn_fail(ctx, "multi-variable declaration arity mismatch");
                    ctx.binds.pop_n(ctx.binds.len - saved_b);
                    return false, false, NO_ID;
                }
                var di: u32 = 0;
                while di < dc {
                    let dvid = bce_vardecl_def_at(sid, di);
                    let dvty = if dvid != NO_ID && dvid < g_tc_vars.len { g_tc_vars[dvid as i64].type_id } else { NO_ID };
                    vn_bind_var(ctx, dvid, vn_coerce_opt(ctx, ctx.sval_fields[(tsv.f_off + di) as i64], dvty));
                    di += 1;
                }
                i += 1; continue;
            }
            if dc >= 2 && dc <= 8 && vd.inits_len == dc {
                let is_g = (sn.flags & NF_FLAG6) != 0;
                let saved_sp = ctx.in_spec;
                if is_g { ctx.in_spec = true; }
                var di: u32 = 0;
                while di < dc {
                    let dvid = bce_vardecl_def_at(sid, di);
                    let iv = vn_tr_expr(ctx, g_ast_node_ids[(vd.inits_off + di) as i64]);
                    if iv == NO_ID {
                        ctx.in_spec = saved_sp;
                        ctx.binds.pop_n(ctx.binds.len - saved_b);
                        return false, false, NO_ID;
                    }
                    let dvty = if dvid != NO_ID && dvid < g_tc_vars.len { g_tc_vars[dvid as i64].type_id } else { NO_ID };
                    vn_bind_var(ctx, dvid, vn_coerce_opt(ctx, iv, dvty));
                    di += 1;
                }
                ctx.in_spec = saved_sp;
                i += 1; continue;
            }
            if dc != 1 || vd.inits_len != 1 {
                vn_fail(ctx, "unsupported multi-variable declaration in native VC");
                ctx.binds.pop_n(ctx.binds.len - saved_b);
                return false, false, NO_ID;
            }
            let vid = bce_vardecl_def_at(sid, 0);
            let init_nid = g_ast_node_ids[vd.inits_off as i64];
            let vty = if vid != NO_ID && vid < g_tc_vars.len { g_tc_vars[vid as i64].type_id } else { NO_ID };
            let ok_la, la_et, la_sz = vn_is_array_like(vty);
            if ok_la && la_sz > 0 && la_sz <= 16 && init_nid != NO_ID &&
               g_ast_nodes[init_nid as i64].kind == NK_ARRAYLIT &&
               (g_ast_nodes[init_nid as i64].flags & NF_FLAG1) == 0 {
                let aln = g_ast_nodes[init_nid as i64];
                let est = if g_ast_types[la_et as i64].kind == TY_BOOL { -2 }
                          else { g_ast_types[la_et as i64].storage as i32 };
                let lspi = ctx.param_arr0.len as i32;
                let arr0 = vn_new(ctx, VnNode { kind: VN_ARR, a: lspi as u32, b: 0 });
                ctx.param_slens.push(vn_mk_int(ctx, i128_from_i64(la_sz)));
                ctx.param_arr0.push(arr0);
                ctx.param_est.push(est);
                ctx.param_ety.push(la_et);
                ctx.param_parent.push(-1);
                ctx.param_boff.push(NO_ID);
                ctx.param_caps.push(la_sz);
                var cur_a = arr0;
                if (aln.flags & NF_FLAG0) != 0 {
                    let ev = vn_tr_expr(ctx, aln.a);
                    if ev == NO_ID { ctx.binds.pop_n(ctx.binds.len - saved_b); return false, false, NO_ID; }
                    vn_add_range_ovf(ctx, la_et, ev);
                    var ei: i64 = 0;
                    while ei < la_sz {
                        cur_a = vn_new(ctx, VnNode { kind: VN_STORE, a: cur_a, b: vn_mk_int(ctx, i128_from_i64(ei)), c: ev, aux: est });
                        ei += 1;
                    }
                } else if aln.b == la_sz {
                    var ei: i64 = 0;
                    while ei < la_sz {
                        let ev = vn_tr_expr(ctx, g_ast_node_ids[(aln.a + (ei as u32)) as i64]);
                        if ev == NO_ID { ctx.binds.pop_n(ctx.binds.len - saved_b); return false, false, NO_ID; }
                        vn_add_range_ovf(ctx, la_et, ev);
                        cur_a = vn_new(ctx, VnNode { kind: VN_STORE, a: cur_a, b: vn_mk_int(ctx, i128_from_i64(ei)), c: ev, aux: est });
                        ei += 1;
                    }
                } else {
                    vn_fail(ctx, "local fixed array literal length mismatch in native VC");
                    ctx.binds.pop_n(ctx.binds.len - saved_b);
                    return false, false, NO_ID;
                }
                vn_bind_var(ctx, VN_SYN_SLICE_BASE | (lspi as u32), cur_a);
                ctx.local_arr_vids.push(vid);
                ctx.local_arr_spis.push(lspi);
                i += 1; continue;
            }
            if ok_la && la_sz <= -2 && init_nid != NO_ID &&
               g_ast_nodes[init_nid as i64].kind == NK_ARRAYLIT &&
               (g_ast_nodes[init_nid as i64].flags & NF_FLAG1) == 0 {
                let aln = g_ast_nodes[init_nid as i64];
                let cap_la = vn_arr_cap(vty);
                let est = if g_ast_types[la_et as i64].kind == TY_BOOL { -2 }
                          else { g_ast_types[la_et as i64].storage as i32 };
                let lspi = ctx.param_arr0.len as i32;
                let arr0 = vn_new(ctx, VnNode { kind: VN_ARR, a: lspi as u32, b: 0 });
                var cur_a = arr0;
                var init_cnt: i64 = 0;
                if (aln.flags & NF_FLAG0) != 0 {
                    let ok_c, is_cb, cv = vn_eval_const_ast(aln.b, 0);
                    let ok_c64, cnt64 = i128_to_i64_exact(cv);
                    if !ok_c || is_cb || !ok_c64 || cnt64 < 0 || cnt64 > 16 || (cap_la > 0 && cnt64 > cap_la) {
                        vn_fail(ctx, "unsupported dynamic array repeat initializer in native VC");
                        ctx.binds.pop_n(ctx.binds.len - saved_b);
                        return false, false, NO_ID;
                    }
                    let ev = vn_tr_expr(ctx, aln.a);
                    if ev == NO_ID { ctx.binds.pop_n(ctx.binds.len - saved_b); return false, false, NO_ID; }
                    vn_add_range_ovf(ctx, la_et, ev);
                    init_cnt = cnt64;
                    var ei: i64 = 0;
                    while ei < init_cnt {
                        cur_a = vn_new(ctx, VnNode { kind: VN_STORE, a: cur_a, b: vn_mk_int(ctx, i128_from_i64(ei)), c: ev, aux: est });
                        ei += 1;
                    }
                } else {
                    if aln.b > 16 || (cap_la > 0 && aln.b > cap_la) {
                        vn_fail(ctx, "local dynamic array literal exceeds supported inline limit in native VC");
                        ctx.binds.pop_n(ctx.binds.len - saved_b);
                        return false, false, NO_ID;
                    }
                    init_cnt = aln.b;
                    var ei: i64 = 0;
                    while ei < init_cnt {
                        let ev = vn_tr_expr(ctx, g_ast_node_ids[(aln.a + (ei as u32)) as i64]);
                        if ev == NO_ID { ctx.binds.pop_n(ctx.binds.len - saved_b); return false, false, NO_ID; }
                        vn_add_range_ovf(ctx, la_et, ev);
                        cur_a = vn_new(ctx, VnNode { kind: VN_STORE, a: cur_a, b: vn_mk_int(ctx, i128_from_i64(ei)), c: ev, aux: est });
                        ei += 1;
                    }
                }
                let len0 = vn_mk_int(ctx, i128_from_i64(init_cnt));
                ctx.param_slens.push(len0);
                ctx.param_arr0.push(arr0);
                ctx.param_est.push(est);
                ctx.param_ety.push(la_et);
                ctx.param_parent.push(-1);
                ctx.param_boff.push(NO_ID);
                ctx.param_caps.push(cap_la);
                vn_bind_var(ctx, VN_SYN_SLICE_BASE | (lspi as u32), cur_a);
                vn_bind_var(ctx, VN_SYN_LEN_BASE | (lspi as u32), len0);
                ctx.local_arr_vids.push(vid);
                ctx.local_arr_spis.push(lspi);
                i += 1; continue;
            }
            if ok_la && la_sz == -1 && init_nid != NO_ID {
                let sub_spi = vn_resolve_or_mk_subslice(ctx, init_nid);
                if sub_spi >= 0 {
                    ctx.local_arr_vids.push(vid);
                    ctx.local_arr_spis.push(sub_spi);
                    i += 1; continue;
                }
            }
            let is_g = (sn.flags & NF_FLAG6) != 0;
            let saved_sp = ctx.in_spec;
            if is_g { ctx.in_spec = true; }
            // Modular `?` propagation lowering: `let v = match callee() { .Ok __k_ok => __k_ok.val, .Err __k_er => return ... }`
            if !is_g && init_nid != NO_ID && init_nid < g_ast_nodes.len && g_ast_nodes[init_nid as i64].kind == NK_MATCHEXPR &&
               g_ast_nodes[init_nid as i64].c == 2 {
                let mn = g_ast_nodes[init_nid as i64];
                let scr_ty = vn_node_ty(mn.a);
                let ok_adt, adt_en = vn_is_scalar_adt_enum(scr_ty);
                let a1 = g_ast_arms[(mn.b + 1) as i64];
                let a1_k = if a1.body != NO_ID && a1.body < g_ast_nodes.len { g_ast_nodes[a1.body as i64].kind } else { 0 };
                let a1_ret = a1_k == NK_RETURN || a1_k == NK_BLOCK || a1_k == NK_MATCHEXPR;
                if ok_adt && g_ast_enums[adt_en as i64].is_fails_res && a1_ret {
                    let scr = vn_tr_expr(ctx, mn.a);
                    ctx.in_spec = saved_sp;
                    if scr == NO_ID || ctx.nodes[scr as i64].kind != VN_STRUCT {
                        ctx.defer_stack.pop_n(ctx.defer_stack.len - init_d);
                        ctx.binds.pop_n(ctx.binds.len - saved_b);
                        return false, false, NO_ID;
                    }
                    let asv = ctx.svals[ctx.nodes[scr as i64].a as i64];
                    let tag_v = ctx.sval_fields[asv.f_off as i64];
                    let is_err = vn_mk_bin(ctx, VN_EQ, tag_v, vn_mk_int(ctx, i128_one()));
                    let sb, sc = vn_snap_binds(ctx);
                    let old_p = vn_push_path(ctx, is_err, false);
                    // Err arm (index 1): bind `__k_er` and translate `return ...`
                    let ab_mark1 = ctx.arm_binds.len;
                    let a1_idx = (mn.b + 1) as i64;
                    let bvid1 = if a1_idx < g_tc_arm_binder.len { g_tc_arm_binder[a1_idx] } else { NO_ID };
                    let voff1, vcnt1 = vn_adt_variant_slot_off(adt_en, 1);
                    let vview1 = vn_mk_struct_val(ctx, VN_VAR_TAG_BASE | (adt_en << 12) | 1, asv.f_off + voff1, vcnt1);
                    if bvid1 != NO_ID { vn_bind_var(ctx, bvid1, vview1); }
                    if a1.binder.len > 0 { ctx.arm_binds.push(VnQBind { vid: bvid1, name: a1.binder, qid: vview1 as i32 }); }
                    let ok_er, has_er, er_ret = vn_tr_stmt_or_expr(ctx, a1.body);
                    if ctx.arm_binds.len > ab_mark1 { ctx.arm_binds.pop_n(ctx.arm_binds.len - ab_mark1); }
                    vn_restore_binds(ctx, sb, sc, false);
                    ctx.path_cond = old_p;
                    if !ok_er || !has_er || er_ret == NO_ID {
                        ctx.snap_stack.pop_n(ctx.snap_stack.len - sb);
                        ctx.defer_stack.pop_n(ctx.defer_stack.len - init_d);
                        ctx.binds.pop_n(ctx.binds.len - saved_b);
                        return false, false, NO_ID;
                    }
                    // Ok arm (index 0): bind `__k_ok`, evaluate `__k_ok.val`, bind `vid`, continue rest of block
                    let _ = vn_push_path(ctx, is_err, true);
                    let ab_mark0 = ctx.arm_binds.len;
                    let a0_idx = mn.b as i64;
                    let a0 = g_ast_arms[a0_idx];
                    let bvid0 = if a0_idx < g_tc_arm_binder.len { g_tc_arm_binder[a0_idx] } else { NO_ID };
                    let voff0, vcnt0 = vn_adt_variant_slot_off(adt_en, 0);
                    let vview0 = vn_mk_struct_val(ctx, VN_VAR_TAG_BASE | (adt_en << 12), asv.f_off + voff0, vcnt0);
                    if bvid0 != NO_ID { vn_bind_var(ctx, bvid0, vview0); }
                    if a0.binder.len > 0 { ctx.arm_binds.push(VnQBind { vid: bvid0, name: a0.binder, qid: vview0 as i32 }); }
                    let ok_val = vn_tr_expr(ctx, a0.body);
                    if ctx.arm_binds.len > ab_mark0 { ctx.arm_binds.pop_n(ctx.arm_binds.len - ab_mark0); }
                    if ok_val == NO_ID {
                        ctx.path_cond = old_p;
                        vn_restore_binds(ctx, sb, sc, true);
                        ctx.defer_stack.pop_n(ctx.defer_stack.len - init_d);
                        ctx.binds.pop_n(ctx.binds.len - saved_b);
                        return false, false, NO_ID;
                    }
                    vn_bind_var(ctx, vid, vn_coerce_opt(ctx, ok_val, vty));
                    let ok_c, has_c, ok_ret = vn_tr_cont(ctx, blk_nid, i + 1, saved_d);
                    ctx.path_cond = old_p;
                    ctx.snap_stack.pop_n(ctx.snap_stack.len - sb);
                    ctx.defer_stack.pop_n(ctx.defer_stack.len - init_d);
                    ctx.binds.pop_n(ctx.binds.len - saved_b);
                    if !ok_c || !has_c || ok_ret == NO_ID { return false, false, NO_ID; }
                    return true, true, vn_mk_ite_val(ctx, is_err, er_ret, ok_ret);
                }
            }
            let iv = vn_tr_expr(ctx, init_nid);
            ctx.in_spec = saved_sp;
            if iv == NO_ID { ctx.binds.pop_n(ctx.binds.len - saved_b); return false, false, NO_ID; }
            vn_bind_var(ctx, vid, vn_coerce_opt(ctx, iv, vty));
            i += 1; continue;
        }
        if sk == NK_MATCHEXPR && sn.c == 2 {
            // Void modular `?` propagation statement: `callee()?;`
            let scr_ty = vn_node_ty(sn.a);
            let ok_adt, adt_en = vn_is_scalar_adt_enum(scr_ty);
            let a1 = g_ast_arms[(sn.b + 1) as i64];
            let a1_k = if a1.body != NO_ID && a1.body < g_ast_nodes.len { g_ast_nodes[a1.body as i64].kind } else { 0 };
            let a1_ret = a1_k == NK_RETURN || a1_k == NK_BLOCK || a1_k == NK_MATCHEXPR;
            if ok_adt && g_ast_enums[adt_en as i64].is_fails_res && a1_ret {
                let scr = vn_tr_expr(ctx, sn.a);
                if scr == NO_ID || ctx.nodes[scr as i64].kind != VN_STRUCT {
                    ctx.defer_stack.pop_n(ctx.defer_stack.len - init_d);
                    ctx.binds.pop_n(ctx.binds.len - saved_b);
                    return false, false, NO_ID;
                }
                let asv = ctx.svals[ctx.nodes[scr as i64].a as i64];
                let tag_v = ctx.sval_fields[asv.f_off as i64];
                let is_err = vn_mk_bin(ctx, VN_EQ, tag_v, vn_mk_int(ctx, i128_one()));
                let sb, sc = vn_snap_binds(ctx);
                let old_p = vn_push_path(ctx, is_err, false);
                let ab_mark1 = ctx.arm_binds.len;
                let a1_idx = (sn.b + 1) as i64;
                let bvid1 = if a1_idx < g_tc_arm_binder.len { g_tc_arm_binder[a1_idx] } else { NO_ID };
                let voff1, vcnt1 = vn_adt_variant_slot_off(adt_en, 1);
                let vview1 = vn_mk_struct_val(ctx, VN_VAR_TAG_BASE | (adt_en << 12) | 1, asv.f_off + voff1, vcnt1);
                if bvid1 != NO_ID { vn_bind_var(ctx, bvid1, vview1); }
                if a1.binder.len > 0 { ctx.arm_binds.push(VnQBind { vid: bvid1, name: a1.binder, qid: vview1 as i32 }); }
                let ok_er, has_er, er_ret = vn_tr_stmt_or_expr(ctx, a1.body);
                if ctx.arm_binds.len > ab_mark1 { ctx.arm_binds.pop_n(ctx.arm_binds.len - ab_mark1); }
                vn_restore_binds(ctx, sb, sc, false);
                ctx.path_cond = old_p;
                if !ok_er || !has_er || er_ret == NO_ID {
                    ctx.snap_stack.pop_n(ctx.snap_stack.len - sb);
                    ctx.defer_stack.pop_n(ctx.defer_stack.len - init_d);
                    ctx.binds.pop_n(ctx.binds.len - saved_b);
                    return false, false, NO_ID;
                }
                let _ = vn_push_path(ctx, is_err, true);
                let ok_c, has_c, ok_ret = vn_tr_cont(ctx, blk_nid, i + 1, saved_d);
                ctx.path_cond = old_p;
                ctx.snap_stack.pop_n(ctx.snap_stack.len - sb);
                ctx.defer_stack.pop_n(ctx.defer_stack.len - init_d);
                ctx.binds.pop_n(ctx.binds.len - saved_b);
                if !ok_c || !has_c || ok_ret == NO_ID { return false, false, NO_ID; }
                return true, true, vn_mk_ite_val(ctx, is_err, er_ret, ok_ret);
            }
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
        if sk == NK_CALL {
            let is_cb, _ = vn_tr_container_builtin(ctx, sid, true);
            if is_cb {
                if !ctx.ok { ctx.binds.pop_n(ctx.binds.len - saved_b); return false, false, NO_ID; }
                i += 1; continue;
            }
            let ok_mc, _ = vn_tr_modular_call(ctx, sid, true);
            if ok_mc { i += 1; continue; }
            ctx.binds.pop_n(ctx.binds.len - saved_b);
            return false, false, NO_ID;
        }
        if sk == NK_RETURN {
            var ret_v = NO_ID;
            if sn.b == 0 {
                ret_v = NO_ID;
            } else if sn.b == 1 {
                ret_v = vn_tr_expr(ctx, g_ast_node_ids[sn.a as i64]);
                if ret_v == NO_ID {
                    ctx.defer_stack.pop_n(ctx.defer_stack.len - init_d);
                    ctx.binds.pop_n(ctx.binds.len - saved_b);
                    return false, false, NO_ID;
                }
                ret_v = vn_coerce_opt(ctx, ret_v, vn_ret_slot_ty(ctx.fn_id, ctx.sp_id, 0));
            } else if sn.b >= 2 && sn.b <= 8 {
                var rvals: u32[8] = [0; 8];
                var ri:    u32    = 0;
                while ri < sn.b {
                    var rv = vn_tr_expr(ctx, g_ast_node_ids[(sn.a + ri) as i64]);
                    if rv == NO_ID {
                        ctx.defer_stack.pop_n(ctx.defer_stack.len - init_d);
                        ctx.binds.pop_n(ctx.binds.len - saved_b);
                        return false, false, NO_ID;
                    }
                    rv = vn_coerce_opt(ctx, rv, vn_ret_slot_ty(ctx.fn_id, ctx.sp_id, ri));
                    rvals[ri as i64] = rv;
                    ri += 1;
                }
                let f_off = ctx.sval_fields.len as u32;
                ri = 0;
                while ri < sn.b { ctx.sval_fields.push(rvals[ri as i64]); ri += 1; }
                ret_v = vn_mk_struct_val(ctx, VN_TUPLE_TAG_BASE | sn.b, f_off, sn.b);
            } else {
                vn_fail(ctx, "native VC supports 0 to 8 return values");
                ctx.defer_stack.pop_n(ctx.defer_stack.len - init_d);
                ctx.binds.pop_n(ctx.binds.len - saved_b);
                return false, false, NO_ID;
            }
            let is_err_ret = sn.text.len > 0 || (sn.flags & NF_FLAG1) != 0;
            let ok_df = vn_run_defers(ctx, ctx.defer_base, is_err_ret);
            ctx.defer_stack.pop_n(ctx.defer_stack.len - init_d);
            ctx.binds.pop_n(ctx.binds.len - saved_b);
            if !ok_df { return false, false, NO_ID; }
            return true, true, ret_v;
        }
        if sk == NK_BLOCK {
            let is_g = (sn.flags & NF_FLAG6) != 0;
            let saved_sp = ctx.in_spec;
            if is_g { ctx.in_spec = true; }
            ctx.cont_blk.push(blk_nid);
            ctx.cont_idx.push(i + 1);
            ctx.cont_saved_d.push(saved_d);
            let ok_b, has_b, bid = vn_tr_block(ctx, sid, 0);
            ctx.cont_blk.pop();
            ctx.cont_idx.pop();
            ctx.cont_saved_d.pop();
            ctx.in_spec = saved_sp;
            if !ok_b {
                ctx.defer_stack.pop_n(ctx.defer_stack.len - init_d);
                ctx.binds.pop_n(ctx.binds.len - saved_b);
                return false, false, NO_ID;
            }
            if has_b {
                ctx.defer_stack.pop_n(ctx.defer_stack.len - init_d);
                ctx.binds.pop_n(ctx.binds.len - saved_b);
                return true, true, bid;
            }
            i += 1; continue;
        }
        if sk == NK_IFEXPR {
            var c = vn_tr_expr(ctx, sn.a);
            if c == NO_ID {
                ctx.defer_stack.pop_n(ctx.defer_stack.len - init_d);
                ctx.binds.pop_n(ctx.binds.len - saved_b);
                return false, false, NO_ID;
            }
            if vn_is_opt_val(ctx, c) { c = vn_opt_is_some(ctx, c); }
            let sb, sc = vn_snap_binds(ctx);
            let old_p = vn_push_path(ctx, c, false);
            ctx.cont_blk.push(blk_nid);
            ctx.cont_idx.push(i + 1);
            ctx.cont_saved_d.push(saved_d);
            var ok_t, has_t, tid = vn_tr_block(ctx, sn.b, 0);
            let sb_then, _ = vn_snap_binds(ctx);
            vn_restore_binds(ctx, sb, sc, false);
            ctx.path_cond = old_p;
            if !ok_t {
                ctx.cont_blk.pop(); ctx.cont_idx.pop(); ctx.cont_saved_d.pop();
                ctx.snap_stack.pop_n(ctx.snap_stack.len - sb);
                ctx.defer_stack.pop_n(ctx.defer_stack.len - init_d);
                ctx.binds.pop_n(ctx.binds.len - saved_b);
                return false, false, NO_ID;
            }
            var ok_e = true; var has_e = false; var eid = NO_ID;
            if sn.c != NO_ID {
                let _ = vn_push_path(ctx, c, true);
                ok_e, has_e, eid = vn_tr_block(ctx, sn.c, 0);
                ctx.path_cond = old_p;
            }
            ctx.cont_blk.pop(); ctx.cont_idx.pop(); ctx.cont_saved_d.pop();
            if !ok_e {
                vn_restore_binds(ctx, sb, sc, true);
                ctx.defer_stack.pop_n(ctx.defer_stack.len - init_d);
                ctx.binds.pop_n(ctx.binds.len - saved_b);
                return false, false, NO_ID;
            }
            if !has_t && !has_e {
                var bi: i64 = 0;
                while bi < sc {
                    let vt = ctx.snap_stack[sb_then + bi].vn_id;
                    let ve = ctx.binds[bi].vn_id;
                    if vt != ve { ctx.binds[bi].vn_id = vn_mk_ite_val(ctx, c, vt, ve); }
                    bi += 1;
                }
                ctx.snap_stack.pop_n(ctx.snap_stack.len - sb);
                i += 1; continue;
            }
            if has_t && !has_e {
                let _ = vn_push_path(ctx, c, true);
                ok_e, has_e, eid = vn_tr_cont(ctx, blk_nid, i + 1, saved_d);
                ctx.path_cond = old_p;
                if !ok_e {
                    vn_restore_binds(ctx, sb, sc, true);
                    ctx.defer_stack.pop_n(ctx.defer_stack.len - init_d);
                    ctx.binds.pop_n(ctx.binds.len - saved_b);
                    return false, false, NO_ID;
                }
                var bi: i64 = 0;
                while bi < sc {
                    let vt = ctx.snap_stack[sb_then + bi].vn_id;
                    let ve = ctx.binds[bi].vn_id;
                    if vt != ve { ctx.binds[bi].vn_id = vn_mk_ite_val(ctx, c, vt, ve); }
                    bi += 1;
                }
                ctx.snap_stack.pop_n(ctx.snap_stack.len - sb);
                ctx.defer_stack.pop_n(ctx.defer_stack.len - init_d);
                ctx.binds.pop_n(ctx.binds.len - saved_b);
                if tid == NO_ID && eid == NO_ID { return true, true, NO_ID; }
                if tid != NO_ID && eid != NO_ID { return true, true, vn_mk_ite_val(ctx, c, tid, eid); }
                return false, false, NO_ID;
            }
            if !has_t && has_e {
                let sb_else, _ = vn_snap_binds(ctx);
                var bi0: i64 = 0;
                while bi0 < sc {
                    ctx.binds[bi0].vn_id = ctx.snap_stack[sb_then + bi0].vn_id;
                    bi0 += 1;
                }
                let _ = vn_push_path(ctx, c, false);
                ok_t, has_t, tid = vn_tr_cont(ctx, blk_nid, i + 1, saved_d);
                ctx.path_cond = old_p;
                if !ok_t {
                    vn_restore_binds(ctx, sb, sc, true);
                    ctx.defer_stack.pop_n(ctx.defer_stack.len - init_d);
                    ctx.binds.pop_n(ctx.binds.len - saved_b);
                    return false, false, NO_ID;
                }
                var bi: i64 = 0;
                while bi < sc {
                    let vt = ctx.binds[bi].vn_id;
                    let ve = ctx.snap_stack[sb_else + bi].vn_id;
                    if vt != ve { ctx.binds[bi].vn_id = vn_mk_ite_val(ctx, c, vt, ve); }
                    bi += 1;
                }
                ctx.snap_stack.pop_n(ctx.snap_stack.len - sb);
                ctx.defer_stack.pop_n(ctx.defer_stack.len - init_d);
                ctx.binds.pop_n(ctx.binds.len - saved_b);
                if tid == NO_ID && eid == NO_ID { return true, true, NO_ID; }
                if tid != NO_ID && eid != NO_ID { return true, true, vn_mk_ite_val(ctx, c, tid, eid); }
                return false, false, NO_ID;
            }
            // Both branches returned (`has_t && has_e`).
            var bi: i64 = 0;
            while bi < sc {
                let vt = ctx.snap_stack[sb_then + bi].vn_id;
                let ve = ctx.binds[bi].vn_id;
                if vt != ve { ctx.binds[bi].vn_id = vn_mk_ite_val(ctx, c, vt, ve); }
                bi += 1;
            }
            ctx.snap_stack.pop_n(ctx.snap_stack.len - sb);
            ctx.defer_stack.pop_n(ctx.defer_stack.len - init_d);
            ctx.binds.pop_n(ctx.binds.len - saved_b);
            if tid == NO_ID && eid == NO_ID { return true, true, NO_ID; }
            if tid != NO_ID && eid != NO_ID { return true, true, vn_mk_ite_val(ctx, c, tid, eid); }
            return false, false, NO_ID;
        }
        vn_fail(ctx, "unsupported statement in native VC (loops or side effects)");
        ctx.defer_stack.pop_n(ctx.defer_stack.len - init_d);
        ctx.binds.pop_n(ctx.binds.len - saved_b);
        return false, false, NO_ID;
    }
    if bn.c != NO_ID && !tail_is_stmt {
        let ok_c, has_c, cid = vn_tr_stmt_or_expr(ctx, bn.c);
        if ok_c && !vn_run_defers(ctx, saved_d) {
            ctx.defer_stack.pop_n(ctx.defer_stack.len - init_d);
            ctx.binds.pop_n(ctx.binds.len - saved_b);
            return false, false, NO_ID;
        }
        ctx.defer_stack.pop_n(ctx.defer_stack.len - init_d);
        ctx.binds.pop_n(ctx.binds.len - saved_b);
        return ok_c, has_c, cid;
    }
    let ok_df_end = vn_run_defers(ctx, saved_d);
    ctx.defer_stack.pop_n(ctx.defer_stack.len - init_d);
    ctx.binds.pop_n(ctx.binds.len - saved_b);
    return ok_df_end, false, NO_ID;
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

fn vn_exp_get(t: VnTerm, v: i64) -> u64 {
    if v < 16 { return (t.e0 >> ((v * 4) as u64)) & 0xF; }
    if v < 32 { return (t.e1 >> (((v - 16) * 4) as u64)) & 0xF; }
    if v < 48 { return (t.e2 >> (((v - 32) * 4) as u64)) & 0xF; }
    return (t.e3 >> (((v - 48) * 4) as u64)) & 0xF;
}

fn vn_exp_is_zero(t: VnTerm) -> bool {
    return t.e0 == 0 && t.e1 == 0 && t.e2 == 0 && t.e3 == 0;
}

fn vn_exp_gt(a: VnTerm, b: VnTerm) -> bool {
    if a.e3 != b.e3 { return a.e3 > b.e3; }
    if a.e2 != b.e2 { return a.e2 > b.e2; }
    if a.e1 != b.e1 { return a.e1 > b.e1; }
    return a.e0 > b.e0;
}

fn vn_exp_eq(a: VnTerm, b: VnTerm) -> bool {
    return a.e0 == b.e0 && a.e1 == b.e1 && a.e2 == b.e2 && a.e3 == b.e3;
}

fn vn_exp_mul_word(a: u64, b: u64) -> bool, u64 {
    if a == 0 { return true, b; }
    if b == 0 { return true, a; }
    var out: u64 = 0;
    var v:   i64 = 0;
    while v < 16 {
        let sh = (v * 4) as u64;
        let s = ((a >> sh) & 0xF) + ((b >> sh) & 0xF);
        if s > 15 { return false, 0; }
        out = out | (s << sh);
        v += 1;
    }
    return true, out;
}

fn vn_exp_mul(a: VnTerm, b: VnTerm) -> bool, VnTerm {
    let ok0, o0 = vn_exp_mul_word(a.e0, b.e0);
    if !ok0 { return false, VnTerm {}; }
    let ok1, o1 = vn_exp_mul_word(a.e1, b.e1);
    if !ok1 { return false, VnTerm {}; }
    let ok2, o2 = vn_exp_mul_word(a.e2, b.e2);
    if !ok2 { return false, VnTerm {}; }
    let ok3, o3 = vn_exp_mul_word(a.e3, b.e3);
    if !ok3 { return false, VnTerm {}; }
    return true, VnTerm { e0: o0, e1: o1, e2: o2, e3: o3 };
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
    if !i128_is_zero(v) { ctx.pterms.push(VnTerm { c: v }); }
    return VnPolyRef { ok: true, off: off, len: ctx.pterms.len - off };
}

fn vn_poly_var(ctx: VnCtx&, vid: u32) -> VnPolyRef {
    if vid >= VN_MAX_VARS { return VnPolyRef { ok: false }; }
    let off = ctx.pterms.len;
    if vid < 16 {
        ctx.pterms.push(VnTerm { c: i128_one(), e0: (1 as u64) << ((vid as u64) * 4) });
    } else if vid < 32 {
        ctx.pterms.push(VnTerm { c: i128_one(), e1: (1 as u64) << (((vid - 16) as u64) * 4) });
    } else if vid < 48 {
        ctx.pterms.push(VnTerm { c: i128_one(), e2: (1 as u64) << (((vid - 32) as u64) * 4) });
    } else {
        ctx.pterms.push(VnTerm { c: i128_one(), e3: (1 as u64) << (((vid - 48) as u64) * 4) });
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
        var t = ctx.pterms[b.off + i];
        if sub_b { t.c = i128_neg(t.c); }
        ctx.p_tmp.push(t);
        i += 1;
    }
    return vn_poly_commit_tmp(ctx, tb);
}

fn vn_poly_linear_coeff(ctx: const VnCtx&, p: VnPolyRef, vid: u32) -> bool, I128 {
    if !p.ok || vid >= VN_MAX_VARS { return false, i128_zero(); }
    let m0: u64 = if vid < 16 { (1 as u64) << ((vid as u64) * 4) } else { 0 };
    let m1: u64 = if vid >= 16 && vid < 32 { (1 as u64) << (((vid - 16) as u64) * 4) } else { 0 };
    let m2: u64 = if vid >= 32 && vid < 48 { (1 as u64) << (((vid - 32) as u64) * 4) } else { 0 };
    let m3: u64 = if vid >= 48 { (1 as u64) << (((vid - 48) as u64) * 4) } else { 0 };
    var found = false;
    var coeff = i128_zero();
    var i: i64 = 0;
    while i < p.len {
        let t = ctx.pterms[p.off + i];
        let ev = vn_exp_get(t, vid);
        if ev != 0 {
            if t.e0 != m0 || t.e1 != m1 || t.e2 != m2 || t.e3 != m3 { return false, i128_zero(); }
            found = true;
            coeff = t.c;
        }
        i += 1;
    }
    return found, coeff;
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
            let ok_e, et = vn_exp_mul(ta, tb2);
            if !ok_c || !ok_e {
                ctx.p_tmp.pop_n(ctx.p_tmp.len - tb);
                return VnPolyRef { ok: false };
            }
            ctx.p_tmp.push(VnTerm { c: pc, e0: et.e0, e1: et.e1, e2: et.e2, e3: et.e3 });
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

recursive fn vn_expr_poly_eq(ctx: VnCtx&, e1: u32, e2: u32) -> bool {
    if e1 == e2 { return true; }
    if ctx.in_poly_eq >= 2 { return false; }
    ctx.in_poly_eq += 1;
    defer { ctx.in_poly_eq -= 1; }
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
        if info.op_kind == okind {
            if info.op_a == oa && info.op_b == ob { return vi as u32; }
            if okind != VN_REAL_MUL && okind != VN_REAL_DIV &&
               vn_expr_poly_eq(ctx, info.op_a, oa) && vn_expr_poly_eq(ctx, info.op_b, ob) {
                return vi as u32;
            }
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
    let word_hi = i128_from_u64(U64_MAX_V);
    if kind == VN_SHR && is_cb && !cb.neg && cb.hi == 0 && cb.lo <= 63 {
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
            lo:       i64_lo, hi: word_hi,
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
                    lo:       i64_lo, hi: word_hi,
                    slice_pi: r_vid as i32, op_kind: VN_SHR, op_a: a_nid, op_b: d_nid,
                });
            }
        }
        return r_vid;
    }
    if (kind == VN_DIV || kind == VN_MOD) && is_cb && !i128_is_zero(cb) {
        let ex_q = vn_find_intern_op(ctx, VN_DIV, a_nid, b_nid);
        if ex_q != NO_ID {
            return if kind == VN_DIV { ex_q } else { ctx.vars[ex_q as i64].slice_pi as u32 };
        }
        let abs_cb = i128_abs(cb);
        let ok_m1, dm1 = i128_sub(abs_cb, i128_one());
        if !ok_m1 { return NO_ID; }
        let r_vid = vn_push_solver_var(ctx, VnVarInfo {
            lo:       i128_zero(), hi: dm1,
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
    if (kind == VN_DIV || kind == VN_MOD) && !is_cb {
        let ex_q = vn_find_intern_op(ctx, kind, a_nid, b_nid);
        if ex_q != NO_ID { return ex_q; }
        return vn_push_solver_var(ctx, VnVarInfo {
            lo:       i64_lo, hi: i64_hi,
            slice_pi: -1, op_kind: kind, op_a: a_nid, op_b: b_nid,
        });
    }
    if kind == VN_BITAND || kind == VN_BITOR || kind == VN_XOR || kind == VN_SHL || kind == VN_SHR {
        let ex = vn_find_intern_op(ctx, kind, a_nid, b_nid);
        if ex != NO_ID { return ex; }
        // Left shift safety must see the untruncated product, up to (2^64-1)*2^63.
        let max_shift = I128 { hi: I128_HI_MAX, lo: 0x8000000000000000 };
        // For k in range, (x & (C >> k)) * 2^k <= C for every nonnegative C.
        // Match the same shift term, never two independent counts.
        if kind == VN_SHL && ctx.nodes[a_nid as i64].kind == VN_BITAND {
            let mask = ctx.nodes[ctx.nodes[a_nid as i64].b as i64];
            if mask.kind == VN_SHR && mask.b == b_nid {
                let known, bound = vn_const_int(ctx, mask.a);
                if known && !bound.neg && bound.hi == 0 {
                    return vn_push_solver_var(ctx, VnVarInfo {
                        lo:       i128_zero(), hi: bound,
                        slice_pi: -1, op_kind: kind, op_a: a_nid, op_b: b_nid,
                    });
                }
            }
        }
        return vn_push_solver_var(ctx, VnVarInfo {
            lo:       if kind == VN_SHL { i128_neg(max_shift) } else { i64_lo },
            hi:       if kind == VN_SHL { max_shift } else { word_hi },
            slice_pi: -1, op_kind: kind, op_a: a_nid, op_b: b_nid,
        });
    }
    if kind == VN_REAL_MUL || kind == VN_REAL_DIV {
        let ex = vn_find_intern_op(ctx, kind, a_nid, b_nid);
        if ex != NO_ID { return ex; }
        let fb = vn_flt_max_box();
        return vn_push_solver_var(ctx, VnVarInfo {
            lo:       i128_neg(fb), hi: fb, is_float: true,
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
       n.kind == VN_BITAND || n.kind == VN_BITOR || n.kind == VN_XOR ||
       n.kind == VN_REAL_MUL || n.kind == VN_REAL_DIV {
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
            } else if na.kind == VN_SUB {
                let s1 = ctx.nodes[na.a as i64];
                let s2 = ctx.nodes[na.b as i64];
                if s2.kind == VN_VAR && (s1.kind != VN_VAR || s2.a > s1.a) {
                    vn_eq_try_add(ctx, s2.a, vn_mk_bin(ctx, VN_SUB, na.a, n.b));
                } else if s1.kind == VN_VAR {
                    vn_eq_try_add(ctx, s1.a, vn_mk_bin(ctx, VN_ADD, n.b, na.b));
                }
            } else if na.kind == VN_ADD {
                let s1 = ctx.nodes[na.a as i64];
                let s2 = ctx.nodes[na.b as i64];
                if s2.kind == VN_VAR && (s1.kind != VN_VAR || s2.a > s1.a) {
                    vn_eq_try_add(ctx, s2.a, vn_mk_bin(ctx, VN_SUB, n.b, na.a));
                } else if s1.kind == VN_VAR {
                    vn_eq_try_add(ctx, s1.a, vn_mk_bin(ctx, VN_SUB, n.b, na.b));
                }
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
    if n.kind == VN_DIV || n.kind == VN_MOD || n.kind == VN_SHL || n.kind == VN_SHR ||
       n.kind == VN_BITAND || n.kind == VN_BITOR || n.kind == VN_XOR ||
       n.kind == VN_REAL_MUL || n.kind == VN_REAL_DIV {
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
            let e = vn_exp_get(t, v);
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
    if p.len == 1 && vn_exp_is_zero(ctx.pterms[p.off]) {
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
        if vn_exp_is_zero(t) { c0 = t.c; }
        else if (t.e0 & 0x1111111111111111) != 0 || (t.e1 & 0x1111111111111111) != 0 ||
                (t.e2 & 0x1111111111111111) != 0 || (t.e3 & 0x1111111111111111) != 0 { all_even = false; }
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
        if vn_exp_is_zero(t) { qc = t.c; }
        else {
            var vfound: i64 = -1;
            var deg:    u64 = 0;
            var v:      i64 = 0;
            while v < VN_MAX_VARS {
                let e = vn_exp_get(t, v);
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
// + Omega/Gomory-Chvatal Integer GCD Row Normalization (`g*S + c <= 0 => S + ceil(c/g) <= 0`)
// ============================================================================

fn i128_gcd(a0: I128, b0: I128) -> I128 {
    var a = i128_abs(a0);
    var b = i128_abs(b0);
    var steps: i32 = 0;
    while !i128_is_zero(b) && steps < 256 {
        let ok_m, r = i128_mod_trunc(a, b);
        if !ok_m { return i128_one(); }
        a = b;
        b = r;
        steps += 1;
    }
    return if i128_is_zero(a) { i128_one() } else { a };
}

fn vn_fm_gcd_norm(ctx: VnCtx&, nvars: i64, off: i64, c0: I128) -> I128 {
    var g = i128_zero();
    var k: i64 = 0;
    while k < nvars {
        let a = ctx.lin_coeffs[off + k];
        if !i128_is_zero(a) {
            g = if i128_is_zero(g) { i128_abs(a) } else { i128_gcd(g, a) };
            if i128_eq(g, i128_one()) { return c0; }
        }
        k += 1;
    }
    if i128_is_zero(g) || i128_eq(g, i128_one()) { return c0; }
    let ok_d, q = i128_div_trunc(c0, g);
    let ok_m, r = i128_mod_trunc(c0, g);
    if !ok_d || !ok_m { return c0; }
    var nc = q;
    if !i128_is_zero(r) && !r.neg {
        let ok_a, q1 = i128_add(q, i128_one());
        if !ok_a { return c0; }
        nc = q1;
    }
    k = 0;
    while k < nvars {
        let a = ctx.lin_coeffs[off + k];
        if !i128_is_zero(a) {
            let ok_dk, ak = i128_div_trunc(a, g);
            if ok_dk { ctx.lin_coeffs[off + k] = ak; }
        }
        k += 1;
    }
    return nc;
}

fn vn_fm_real_gcd_norm(ctx: VnCtx&, nvars: i64, off: i64, c0: I128) -> I128 {
    var g = if i128_is_zero(c0) { i128_zero() } else { i128_abs(c0) };
    var k: i64 = 0;
    while k < nvars {
        let a = ctx.lin_coeffs[off + k];
        if !i128_is_zero(a) {
            g = if i128_is_zero(g) { i128_abs(a) } else { i128_gcd(g, a) };
            if i128_eq(g, i128_one()) { return c0; }
        }
        k += 1;
    }
    if i128_is_zero(g) || i128_eq(g, i128_one()) { return c0; }
    let ok_dc, nc = i128_div_trunc(c0, g);
    if !ok_dc { return c0; }
    k = 0;
    while k < nvars {
        let a = ctx.lin_coeffs[off + k];
        if !i128_is_zero(a) {
            let ok_dk, ak = i128_div_trunc(a, g);
            if ok_dk { ctx.lin_coeffs[off + k] = ak; }
        }
        k += 1;
    }
    return nc;
}

fn vn_fm_add_row(ctx: VnCtx&, nvars: i64, p: VnPolyRef, negate_p: bool, strict: bool) -> bool {
    if !p.ok || nvars <= 0 { return false; }
    var c0 = i128_zero();
    var i: i64 = 0;
    while i < p.len {
        let t = ctx.pterms[p.off + i];
        if !vn_exp_is_zero(t) {
            var vcnt: i32 = 0;
            var v:    i64 = 0;
            while v < nvars {
                let e = vn_exp_get(t, v);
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
        if vn_exp_is_zero(t) { c0 = tc; }
        else {
            var v2: i64 = 0;
            while v2 < nvars {
                if vn_exp_get(t, v2) == 1 { ctx.lin_coeffs[coff + v2] = tc; break; }
                v2 += 1;
            }
        }
        i += 1;
    }
    var nz_v:     i64  = -1;
    var nz_cnt:   i32  = 0;
    var row_real: bool = false;
    v = 0;
    while v < nvars {
        if !i128_is_zero(ctx.lin_coeffs[coff + v]) {
            nz_v = v;
            nz_cnt += 1;
            if v < ctx.vars.len && ctx.vars[v].is_float { row_real = true; }
        }
        v += 1;
    }
    var row_strict = false;
    if strict {
        if row_real {
            row_strict = true;
        } else {
            let ok_s, nc = i128_add(c0, i128_one());
            if !ok_s { ctx.lin_coeffs.pop_n(nvars); return false; }
            c0 = nc;
        }
    }
    if nz_cnt == 1 {
        let a = ctx.lin_coeffs[coff + nz_v];
        let rhs = i128_neg(c0);
        if !a.neg {
            var ok_u = false;
            var ub = i128_zero();
            if row_real { ok_u, ub = vn_i128_ceil_div_pos(rhs, a); }
            else { ok_u, ub = vn_i128_floor_div_pos(rhs, a); }
            if ok_u && i128_lt(ub, ctx.hi_cur[nz_v]) { ctx.hi_cur[nz_v] = ub; }
        } else {
            let aa = i128_abs(a);
            var ok_l = false;
            var lb = i128_zero();
            if row_real { ok_l, lb = vn_i128_floor_div_pos(c0, aa); }
            else { ok_l, lb = vn_i128_ceil_div_pos(c0, aa); }
            if ok_l && i128_gt(lb, ctx.lo_cur[nz_v]) { ctx.lo_cur[nz_v] = lb; }
        }
    }
    c0 = if row_real { vn_fm_real_gcd_norm(ctx, nvars, coff, c0) } else { vn_fm_gcd_norm(ctx, nvars, coff, c0) };
    ctx.lin_rows.push(VnLinRow { c: c0, off: coff, strict: row_strict, is_real: row_real });
    return true;
}

// Tighten interval `[lo, hi]` of a linear polynomial `p` using exact matching rows in `ctx.lin_rows`.
fn vn_fm_tighten_poly_bounds(ctx: const VnCtx&, nvars: i64, p: VnPolyRef, lo: I128&, hi: I128&) {
    if !p.ok || nvars <= 0 || nvars > VN_MAX_VARS || ctx.lin_rows.len == 0 { return; }
    var pc: I128[64] = [i128_zero(); 64];
    var p_c0 = i128_zero();
    var nz_p: i32 = 0;
    var i:    i64 = 0;
    while i < p.len {
        let t = ctx.pterms[p.off + i];
        if vn_exp_is_zero(t) {
            p_c0 = t.c;
        } else {
            var vcnt: i32 = 0;
            var vid:  i64 = -1;
            var v:    i64 = 0;
            while v < nvars {
                let e = vn_exp_get(t, v);
                if e > 1 { return; }
                if e == 1 { vcnt += 1; vid = v; }
                v += 1;
            }
            if vcnt != 1 { return; }
            pc[vid] = t.c;
            nz_p += 1;
        }
        i += 1;
    }
    if nz_p < 2 { return; }
    var ri: i64 = 0;
    while ri < ctx.lin_rows.len {
        let r = ctx.lin_rows[ri];
        var eq_pos = true;
        var eq_neg = true;
        var v: i64 = 0;
        while v < nvars && (eq_pos || eq_neg) {
            let rc = ctx.lin_coeffs[r.off + v];
            if !i128_eq(rc, pc[v]) { eq_pos = false; }
            if !i128_eq(rc, i128_neg(pc[v])) { eq_neg = false; }
            v += 1;
        }
        if eq_pos {
            let ok_u, ub = i128_sub(p_c0, r.c);
            if ok_u && i128_lt(ub, hi) { hi = ub; }
        } else if eq_neg {
            let ok_l, lb = i128_add(p_c0, r.c);
            if ok_l && i128_gt(lb, lo) { lo = lb; }
        }
        ri += 1;
    }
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
    // Substitute all pinned constant variables (`lo == hi`) into every row before elimination
    // and re-run integer GCD normalization so parity/modulo rows (`2*q1 - 2*q2 = 1`) simplify immediately!
    var ri_p: i64 = 0;
    while ri_p < ctx.lin_rows.len {
        let roff = ctx.lin_rows[ri_p].off;
        var rc = ctx.lin_rows[ri_p].c;
        var sub_any = false;
        var sub_ok = true;
        var vp: i64 = 0;
        while vp < nvars {
            let a = ctx.lin_coeffs[roff + vp];
            if !i128_is_zero(a) && i128_eq(ctx.lo_cur[vp], ctx.hi_cur[vp]) {
                let ok_m, av = i128_mul(a, ctx.lo_cur[vp]);
                var ok_a = false;
                var nrc = rc;
                if ok_m { ok_a, nrc = i128_add(rc, av); }
                if ok_a {
                    rc = nrc;
                    ctx.lin_coeffs[roff + vp] = i128_zero();
                    sub_any = true;
                } else {
                    sub_ok = false;
                    break;
                }
            }
            vp += 1;
        }
        if sub_any && sub_ok {
            var all_zp = true;
            vp = 0;
            while vp < nvars {
                if !i128_is_zero(ctx.lin_coeffs[roff + vp]) { all_zp = false; break; }
                vp += 1;
            }
            if all_zp {
                if ctx.lin_rows[ri_p].strict {
                    if i128_ge(rc, i128_zero()) { return true; }
                } else if i128_gt(rc, i128_zero()) {
                    return true;
                }
            } else {
                rc = if ctx.lin_rows[ri_p].is_real { vn_fm_real_gcd_norm(ctx, nvars, roff, rc) }
                     else { vn_fm_gcd_norm(ctx, nvars, roff, rc) };
            }
            ctx.lin_rows[ri_p].c = rc;
        }
        ri_p += 1;
    }
    let pre_fm_rows = ctx.lin_rows.len;
    let pre_fm_coeffs = ctx.lin_coeffs.len;
    defer {
        ctx.lin_rows.pop_n(ctx.lin_rows.len - pre_fm_rows);
        ctx.lin_coeffs.pop_n(ctx.lin_coeffs.len - pre_fm_coeffs);
    }
    // Add current variable box bounds as linear rows (only for variables that appear in at least one row).
    var var_used: bool[64] = [false; 64];
    var ru_i:     i64      = 0;
    while ru_i < pre_fm_rows {
        let roff_u = ctx.lin_rows[ru_i].off;
        var vu: i64 = 0;
        while vu < nvars && vu < 64 {
            if !i128_is_zero(ctx.lin_coeffs[roff_u + vu]) { var_used[vu] = true; }
            vu += 1;
        }
        ru_i += 1;
    }
    v0 = 0;
    while v0 < nvars && v0 < 64 {
        if var_used[v0] {
            // x_v - hi <= 0
            let off1 = ctx.lin_coeffs.len;
            var k: i64 = 0;
            while k < nvars { ctx.lin_coeffs.push(if k == v0 { i128_one() } else { i128_zero() }); k += 1; }
            ctx.lin_rows.push(VnLinRow { c: i128_neg(ctx.hi_cur[v0]), off: off1, is_real: v0 < ctx.vars.len && ctx.vars[v0].is_float });
            // -x_v + lo <= 0
            let off2 = ctx.lin_coeffs.len;
            k = 0;
            while k < nvars { ctx.lin_coeffs.push(if k == v0 { i128_neg(i128_one()) } else { i128_zero() }); k += 1; }
            ctx.lin_rows.push(VnLinRow { c: ctx.lo_cur[v0], off: off2, is_real: v0 < ctx.vars.len && ctx.vars[v0].is_float });
        }
        v0 += 1;
    }

    var active_start: i64      = 0;
    var active_end:   i64      = ctx.lin_rows.len;
    var elim_done:    bool[64] = [false; 64];
    var step_v:       i64      = 0;
    while step_v < nvars && step_v < 64 {
        // Min-fill-in heuristic (Omega Test order): eliminate unit-coeff (|a| == 1) variables before
        // non-unit (|a| >= 2, e.g. div/mod quotients) so GCD parity rows (2*q1 - 2*q2 = 1) stay intact!
        var elim_v:    i64 = -1;
        var best_cost: i64 = 1000000000;
        var cand_v:    i64 = 0;
        while cand_v < nvars && cand_v < 64 {
            if !elim_done[cand_v] {
                var pc: i64 = 0;
                var nc: i64 = 0;
                var has_nonunit = false;
                var ri_c = active_start;
                while ri_c < active_end {
                    let ac = ctx.lin_coeffs[ctx.lin_rows[ri_c].off + cand_v];
                    if !i128_is_zero(ac) {
                        if ac.hi != 0 || ac.lo > 1 { has_nonunit = true; }
                        if ac.neg { nc += 1; } else { pc += 1; }
                    }
                    ri_c += 1;
                }
                let cost = pc * nc + (if has_nonunit && pc > 0 && nc > 0 { 100000 } else { 0 });
                if cost < best_cost {
                    best_cost = cost;
                    elim_v = cand_v;
                    if cost == 0 { break; }
                }
            }
            cand_v += 1;
        }
        if elim_v < 0 { break; }
        elim_done[elim_v] = true;
        let next_start = ctx.lin_rows.len;
        var ri = active_start;
        while ri < active_end {
            let row = ctx.lin_rows[ri];
            let a = ctx.lin_coeffs[row.off + elim_v];
            if i128_is_zero(a) {
                var all_z = true;
                var k: i64 = 0;
                while k < nvars { if !i128_is_zero(ctx.lin_coeffs[row.off + k]) { all_z = false; break; } k += 1; }
                if all_z {
                    if row.strict {
                        if i128_ge(row.c, i128_zero()) { return true; }
                    } else if i128_gt(row.c, i128_zero()) {
                        return true;
                    }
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
                                if k == elim_v || (k < 64 && elim_done[k]) {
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
                                let cstrict = rpos.strict || rneg.strict;
                                if cstrict {
                                    if i128_ge(nc, i128_zero()) { return true; }
                                } else if i128_gt(nc, i128_zero()) {
                                    return true;
                                }
                            } else {
                                let creal = rpos.is_real || rneg.is_real;
                                let cstrict = rpos.strict || rneg.strict;
                                nc = if creal { vn_fm_real_gcd_norm(ctx, nvars, noff, nc) }
                                     else { vn_fm_gcd_norm(ctx, nvars, noff, nc) };
                                // Exact same-direction deduplication / dominance pruning
                                var dup_idx: i64 = -1;
                                var di = next_start;
                                while di < ctx.lin_rows.len {
                                    let doff = ctx.lin_rows[di].off;
                                    var same_c = true;
                                    var dk: i64 = 0;
                                    while dk < nvars {
                                        if !i128_eq(ctx.lin_coeffs[doff + dk], ctx.lin_coeffs[noff + dk]) { same_c = false; break; }
                                        dk += 1;
                                    }
                                    if same_c { dup_idx = di; break; }
                                    di += 1;
                                }
                                if dup_idx >= 0 {
                                    ctx.lin_coeffs.pop_n(ctx.lin_coeffs.len - noff);
                                    if i128_gt(nc, ctx.lin_rows[dup_idx].c) ||
                                       (i128_eq(nc, ctx.lin_rows[dup_idx].c) && cstrict && !ctx.lin_rows[dup_idx].strict) {
                                        ctx.lin_rows[dup_idx].c = nc;
                                        ctx.lin_rows[dup_idx].strict = cstrict;
                                    }
                                } else {
                                    ctx.lin_rows.push(VnLinRow { c: nc, off: noff, strict: cstrict, is_real: creal });
                                }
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
        if active_end > ctx.fm_rows_pk { ctx.fm_rows_pk = active_end; }
        if active_start >= active_end { break; }
        step_v += 1;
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
        if an.b > 0 { return true, ctx.slice_e1_m[spi]; }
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
        return i128_mod_euclid(v1, v2);
    }
    if n.kind == VN_REAL_MUL || n.kind == VN_REAL_DIV {
        let ok1, v1 = vn_eval_int(ctx, n.a);
        let ok2, v2 = vn_eval_int(ctx, n.b);
        if !ok1 || !ok2 { return false, i128_zero(); }
        let sc = i128_from_i64(VN_FLT_SCALE);
        if n.kind == VN_REAL_MUL {
            let ok_p, pr = i128_mul(v1, v2);
            if !ok_p { return false, i128_zero(); }
            let ok_q, q = i128_div_trunc(pr, sc);
            let ok_r, r = i128_mod_trunc(pr, sc);
            if !ok_q || !ok_r || !i128_is_zero(r) { return false, i128_zero(); }
            return true, q;
        }
        if i128_is_zero(v2) { return false, i128_zero(); }
        let ok_n, num = i128_mul(v1, sc);
        if !ok_n { return false, i128_zero(); }
        let ok_q, q = i128_div_trunc(num, v2);
        let ok_r, r = i128_mod_trunc(num, v2);
        if !ok_q || !ok_r || !i128_is_zero(r) { return false, i128_zero(); }
        return true, q;
    }
    if n.kind == VN_SHL || n.kind == VN_SHR || n.kind == VN_BITAND || n.kind == VN_BITOR || n.kind == VN_XOR {
        let ok1, v1 = vn_eval_int(ctx, n.a);
        let ok2, v2 = vn_eval_int(ctx, n.b);
        if !ok1 || !ok2 { return false, i128_zero(); }
        if n.kind == VN_SHL {
            if v2.neg || v2.hi != 0 || v2.lo >= 64 { return false, i128_zero(); }
            return i128_mul(v1, i128_from_u64((1 as u64) << v2.lo));
        }
        if !v1.neg && !v2.neg && v1.hi == 0 && v2.hi == 0 {
            if n.kind == VN_SHR {
                if v2.lo >= 64 { return false, i128_zero(); }
                return true, i128_from_u64(v1.lo >> v2.lo);
            }
            if n.kind == VN_BITAND { return true, i128_from_u64(v1.lo & v2.lo); }
            if n.kind == VN_BITOR { return true, i128_from_u64(v1.lo | v2.lo); }
            return true, i128_from_u64(v1.lo ^ v2.lo);
        }
        let ok_i1, a64 = i128_to_i64_exact(v1);
        let ok_i2, b64 = i128_to_i64_exact(v2);
        if !ok_i1 || !ok_i2 { return false, i128_zero(); }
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
        if n.a == NO_ID || n.b == NO_ID { return false, false; }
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

// Check whether any existing linear row in `ctx.lin_rows` directly proves `pa >= 0` or `pa <= 0`.
// Each row represents `sum_k row_k * x_k + row.c <= 0`; `pa` is `sum_k a_k * x_k + cp`.
fn vn_rows_check_poly_sign(ctx: VnCtx&, nvars: i64, pa: VnPolyRef) -> bool, bool {
    if !pa.ok || ctx.lin_rows.len == 0 { return false, false; }
    // Extract linear coefficients of `pa` into a temporary tail slice of `ctx.lin_coeffs`.
    let base = ctx.lin_coeffs.len;
    var k: i64 = 0;
    while k < nvars { ctx.lin_coeffs.push(i128_zero()); k += 1; }
    var cp = i128_zero();
    var is_lin = true;
    var ti: i64 = 0;
    while ti < pa.len {
        let t = ctx.pterms[pa.off + ti];
        if vn_exp_is_zero(t) {
            let ok_c, nc = i128_add(cp, t.c);
            if !ok_c { is_lin = false; break; }
            cp = nc;
        } else {
            var v_idx: i64 = -1;
            var vcnt:  i32 = 0;
            var vk:    i64 = 0;
            while vk < nvars {
                let e = vn_exp_get(t, vk);
                if e > 1 { vcnt = 2; break; }
                if e == 1 { v_idx = vk; vcnt += 1; }
                vk += 1;
            }
            if vcnt != 1 || v_idx < 0 { is_lin = false; break; }
            let ok_a, na = i128_add(ctx.lin_coeffs[base + v_idx], t.c);
            if !ok_a { is_lin = false; break; }
            ctx.lin_coeffs[base + v_idx] = na;
        }
        ti += 1;
    }
    var nonneg = false;
    var nonpos = false;
    if is_lin {
        var ri: i64 = 0;
        while ri < ctx.lin_rows.len && (!nonneg || !nonpos) {
            let row = ctx.lin_rows[ri];
            var match_neg = true;
            var match_pos = true;
            k = 0;
            while k < nvars && (match_neg || match_pos) {
                let rv = ctx.lin_coeffs[row.off + k];
                let av = ctx.lin_coeffs[base + k];
                if match_neg && !i128_eq(rv, i128_neg(av)) { match_neg = false; }
                if match_pos && !i128_eq(rv, av) { match_pos = false; }
                k += 1;
            }
            if match_neg {
                // -sum a_k x_k + row.c <= 0 => sum a_k x_k + cp >= row.c + cp
                let ok_s, s = i128_add(row.c, cp);
                if ok_s && i128_ge(s, i128_zero()) { nonneg = true; }
            }
            if match_pos {
                // sum a_k x_k + row.c <= 0 => sum a_k x_k + cp <= cp - row.c
                if i128_ge(row.c, cp) { nonpos = true; }
            }
            ri += 1;
        }
    }
    ctx.lin_coeffs.pop_n(ctx.lin_coeffs.len - base);
    return nonneg, nonpos;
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
            if is_cd && !i128_is_zero(dval) {
                let pa = vn_to_poly(ctx, info.op_a);
                let ok_iv, alo, ahi = vn_poly_interval(ctx, pa);
                let r_vid = info.slice_pi as i64;
                let abs_d = i128_abs(dval);
                let ok_m1, dm1 = i128_sub(abs_d, i128_one());
                var is_nn = ok_iv && i128_ge(alo, i128_zero());
                var is_np = ok_iv && i128_le(ahi, i128_zero());
                if !is_nn && !is_np {
                    let rnn, rnp = vn_rows_check_poly_sign(ctx, nvars, pa);
                    if rnn { is_nn = true; }
                    if rnp { is_np = true; }
                }
                let a_sign: i64 = if is_nn { 1 } else if is_np { -1 } else { 0 };
                let b_sign: i64 = if dval.neg { -1 } else { 1 };
                let q_sign = vn_trunc_div_quot_sign(a_sign, b_sign);
                let pq = vn_poly_var(ctx, vi as u32);
                let pr = vn_poly_var(ctx, info.slice_pi as u32);
                let pdq = vn_poly_mul(ctx, vn_poly_const(ctx, dval), pq);
                let rem_p = vn_poly_add(ctx, pa, pdq, true); // truncating remainder: a - d * q
                if ok_m1 {
                    // `r_vid` is Euclidean modulo (`0 <= r_vid < |d|`), not truncating remainder.
                    ctx.lo_cur[r_vid] = i128_max(ctx.lo_cur[r_vid], i128_zero());
                    ctx.hi_cur[r_vid] = i128_min(ctx.hi_cur[r_vid], dm1);
                    if q_sign > 0 { ctx.lo_cur[vi] = i128_max(ctx.lo_cur[vi], i128_zero()); }
                    else if q_sign < 0 { ctx.hi_cur[vi] = i128_min(ctx.hi_cur[vi], i128_zero()); }
                    if i128_gt(ctx.lo_cur[r_vid], ctx.hi_cur[r_vid]) || i128_gt(ctx.lo_cur[vi], ctx.hi_cur[vi]) {
                        return true;
                    }
                    if rem_p.ok {
                        let r_lo = if is_nn { i128_zero() } else { i128_neg(dm1) };
                        let r_hi = if is_np { i128_zero() } else { dm1 };
                        let r_ub = vn_poly_add(ctx, rem_p, vn_poly_const(ctx, r_hi), true);
                        let r_lb = vn_poly_add(ctx, vn_poly_const(ctx, r_lo), rem_p, true);
                        if r_ub.ok { let _ = vn_fm_add_row(ctx, nvars, r_ub, false, false); }
                        if r_lb.ok { let _ = vn_fm_add_row(ctx, nvars, r_lb, false, false); }
                    }
                }
                if is_nn {
                    // When `a >= 0`, truncating `/` agrees with Euclidean `%`: `d * q + r == a`.
                    let prhs = vn_poly_add(ctx, pdq, pr, false);
                    let diff = vn_poly_add(ctx, pa, prhs, true);
                    if diff.ok {
                        let _ = vn_fm_add_row(ctx, nvars, diff, false, false);
                        let _ = vn_fm_add_row(ctx, nvars, diff, true, false);
                    }
                } else if rem_p.ok {
                    // For any signed `a`, `a - d * q` is either `r` or `r - |d|`: `r - |d| <= a - d * q <= r`.
                    let d_hi = vn_poly_add(ctx, rem_p, pr, true);
                    let r_minus_d = vn_poly_add(ctx, pr, vn_poly_const(ctx, abs_d), true);
                    let d_lo = vn_poly_add(ctx, r_minus_d, rem_p, true);
                    if d_hi.ok { let _ = vn_fm_add_row(ctx, nvars, d_hi, false, false); }
                    if d_lo.ok { let _ = vn_fm_add_row(ctx, nvars, d_lo, false, false); }
                }
                let ok_ia2, alo2, ahi2 = vn_poly_interval(ctx, pa);
                if ok_ia2 && !i128_is_zero(dval) {
                    let ok_ql2, qlo2 = i128_div_trunc(alo2, dval);
                    let ok_qh2, qhi2 = i128_div_trunc(ahi2, dval);
                    if ok_ql2 && ok_qh2 {
                        let q_min = if i128_lt(qlo2, qhi2) { qlo2 } else { qhi2 };
                        let q_max = if i128_gt(qlo2, qhi2) { qlo2 } else { qhi2 };
                        ctx.lo_cur[vi] = i128_max(ctx.lo_cur[vi], q_min);
                        ctx.hi_cur[vi] = i128_min(ctx.hi_cur[vi], q_max);
                        if i128_gt(ctx.lo_cur[vi], ctx.hi_cur[vi]) { return true; }
                    }
                }
            }
        } else if info.op_kind == VN_DIV && info.slice_pi == -1 {
            let pa = vn_to_poly(ctx, info.op_a);
            let pb = vn_to_poly(ctx, info.op_b);
            var ok_ia = false; var alo = i128_zero(); var ahi = i128_zero();
            ok_ia, alo, ahi = vn_poly_interval(ctx, pa);
            var ok_ib = false; var blo = i128_zero(); var bhi = i128_zero();
            ok_ib, blo, bhi = vn_poly_interval(ctx, pb);
            if ok_ia { vn_fm_tighten_poly_bounds(ctx, nvars, pa, alo, ahi); }
            if ok_ib { vn_fm_tighten_poly_bounds(ctx, nvars, pb, blo, bhi); }
            let pq = vn_poly_var(ctx, vi as u32);
            if ok_ib && i128_eq(blo, bhi) && !i128_is_zero(blo) {
                // Divisor deduced constant (positive or negative): exact linear remainder sandwich & monotone bounds
                let dval = blo;
                let abs_d = i128_abs(dval);
                let ok_m1, dm1 = i128_sub(abs_d, i128_one());
                var is_nn = ok_ia && i128_ge(alo, i128_zero());
                var is_np = ok_ia && i128_le(ahi, i128_zero());
                if !is_nn && !is_np {
                    let rnn, rnp = vn_rows_check_poly_sign(ctx, nvars, pa);
                    if rnn { is_nn = true; }
                    if rnp { is_np = true; }
                }
                let a_sign: i64 = if is_nn { 1 } else if is_np { -1 } else { 0 };
                let b_sign: i64 = if dval.neg { -1 } else { 1 };
                let q_sign = vn_trunc_div_quot_sign(a_sign, b_sign);
                if q_sign > 0 { ctx.lo_cur[vi] = i128_max(ctx.lo_cur[vi], i128_zero()); }
                else if q_sign < 0 { ctx.hi_cur[vi] = i128_min(ctx.hi_cur[vi], i128_zero()); }
                if ok_m1 {
                    let pdq = vn_poly_mul(ctx, vn_poly_const(ctx, dval), pq);
                    let rem_p = vn_poly_add(ctx, pa, pdq, true);
                    if rem_p.ok {
                        let r_lo = if is_nn { i128_zero() } else { i128_neg(dm1) };
                        let r_hi = if is_np { i128_zero() } else { dm1 };
                        let r_ub = vn_poly_add(ctx, rem_p, vn_poly_const(ctx, r_hi), true);
                        let r_lb = vn_poly_add(ctx, vn_poly_const(ctx, r_lo), rem_p, true);
                        if r_ub.ok { let _ = vn_fm_add_row(ctx, nvars, r_ub, false, false); }
                        if r_lb.ok { let _ = vn_fm_add_row(ctx, nvars, r_lb, false, false); }
                    }
                }
                if ok_ia {
                    let ok_ql, qlo = i128_div_trunc(alo, dval);
                    let ok_qh, qhi = i128_div_trunc(ahi, dval);
                    if ok_ql && ok_qh {
                        let q_min = if i128_lt(qlo, qhi) { qlo } else { qhi };
                        let q_max = if i128_gt(qlo, qhi) { qlo } else { qhi };
                        ctx.lo_cur[vi] = i128_max(ctx.lo_cur[vi], q_min);
                        ctx.hi_cur[vi] = i128_min(ctx.hi_cur[vi], q_max);
                        let dl = vn_poly_add(ctx, vn_poly_const(ctx, q_min), pq, true);
                        let dh = vn_poly_add(ctx, pq, vn_poly_const(ctx, q_max), true);
                        if dl.ok { let _ = vn_fm_add_row(ctx, nvars, dl, false, false); }
                        if dh.ok { let _ = vn_fm_add_row(ctx, nvars, dh, false, false); }
                    }
                }
                if i128_gt(ctx.lo_cur[vi], ctx.hi_cur[vi]) { return true; }
            } else if ok_ia && ok_ib && (i128_ge(blo, i128_one()) || i128_le(bhi, i128_neg(i128_one()))) {
                let ok_q0, q0 = i128_div_trunc(alo, blo);
                let ok_q1, q1 = i128_div_trunc(alo, bhi);
                let ok_q2, q2 = i128_div_trunc(ahi, blo);
                let ok_q3, q3 = i128_div_trunc(ahi, bhi);
                if ok_q0 && ok_q1 && ok_q2 && ok_q3 {
                    let q_min = i128_min(i128_min(q0, q1), i128_min(q2, q3));
                    let q_max = i128_max(i128_max(q0, q1), i128_max(q2, q3));
                    ctx.lo_cur[vi] = i128_max(ctx.lo_cur[vi], q_min);
                    ctx.hi_cur[vi] = i128_min(ctx.hi_cur[vi], q_max);
                    let dl = vn_poly_add(ctx, vn_poly_const(ctx, q_min), pq, true);
                    let dh = vn_poly_add(ctx, pq, vn_poly_const(ctx, q_max), true);
                    if dl.ok { let _ = vn_fm_add_row(ctx, nvars, dl, false, false); }
                    if dh.ok { let _ = vn_fm_add_row(ctx, nvars, dh, false, false); }
                }
                if i128_ge(alo, i128_zero()) && i128_ge(blo, i128_one()) {
                    // V23 (S-033): Monotonicity `a / b <= a` for `a >= 0, b >= 1`
                    let d_qa = vn_poly_add(ctx, pq, pa, true);
                    if d_qa.ok { let _ = vn_fm_add_row(ctx, nvars, d_qa, false, false); }
                    // Unit-ratio: `a <= b => a / b <= 1`, `a < b => a / b == 0`
                    let d_ba = vn_poly_add(ctx, pb, pa, true);
                    var ok_dba = false; var dbaL = i128_zero(); var dbaU = i128_zero();
                    ok_dba, dbaL, dbaU = vn_poly_interval(ctx, d_ba);
                    if ok_dba {
                        vn_fm_tighten_poly_bounds(ctx, nvars, d_ba, dbaL, dbaU);
                        if i128_ge(dbaL, i128_one()) {
                            ctx.hi_cur[vi] = i128_min(ctx.hi_cur[vi], i128_zero());
                            let d0 = vn_poly_add(ctx, pq, vn_poly_const(ctx, i128_zero()), true);
                            if d0.ok { let _ = vn_fm_add_row(ctx, nvars, d0, false, false); }
                        } else if i128_ge(dbaL, i128_zero()) {
                            ctx.hi_cur[vi] = i128_min(ctx.hi_cur[vi], i128_one());
                            let d1 = vn_poly_add(ctx, pq, vn_poly_const(ctx, i128_one()), true);
                            if d1.ok { let _ = vn_fm_add_row(ctx, nvars, d1, false, false); }
                        }
                    }
                    // Scaled-ratio: `0 <= p <= b && b >= 1 && K >= 1 => (p * K) / b <= K` (and `p >= b => >= K`)
                    let na_d = ctx.nodes[info.op_a as i64];
                    if na_d.kind == VN_MUL {
                        let is_cl, cvl = vn_const_int(ctx, na_d.a);
                        let is_cr, cvr = vn_const_int(ctx, na_d.b);
                        var k_val = i128_zero();
                        var p_nid = NO_ID;
                        if is_cr && i128_ge(cvr, i128_one()) { k_val = cvr; p_nid = na_d.a; }
                        else if is_cl && i128_ge(cvl, i128_one()) { k_val = cvl; p_nid = na_d.b; }
                        if p_nid != NO_ID {
                            let pp = vn_to_poly(ctx, p_nid);
                            let d_bp = vn_poly_add(ctx, pb, pp, true);
                            var ok_dbp = false; var dbpL = i128_zero(); var dbpU = i128_zero();
                            ok_dbp, dbpL, dbpU = vn_poly_interval(ctx, d_bp);
                            if ok_dbp {
                                vn_fm_tighten_poly_bounds(ctx, nvars, d_bp, dbpL, dbpU);
                                if i128_ge(dbpL, i128_zero()) {
                                    ctx.hi_cur[vi] = i128_min(ctx.hi_cur[vi], k_val);
                                    let dk = vn_poly_add(ctx, pq, vn_poly_const(ctx, k_val), true);
                                    if dk.ok { let _ = vn_fm_add_row(ctx, nvars, dk, false, false); }
                                }
                                if i128_le(dbpU, i128_zero()) {
                                    ctx.lo_cur[vi] = i128_max(ctx.lo_cur[vi], k_val);
                                    let dk2 = vn_poly_add(ctx, vn_poly_const(ctx, k_val), pq, true);
                                    if dk2.ok { let _ = vn_fm_add_row(ctx, nvars, dk2, false, false); }
                                }
                            }
                        }
                    }
                } else if i128_ge(alo, i128_zero()) && i128_le(bhi, i128_neg(i128_one())) {
                    // `a >= 0, b <= -1 => -a <= a / b <= 0`
                    let d_lb = vn_poly_add(ctx, pa, pq, false);
                    if d_lb.ok { let _ = vn_fm_add_row(ctx, nvars, d_lb, true, false); }
                } else if i128_le(ahi, i128_zero()) && i128_ge(blo, i128_one()) {
                    // `a <= 0, b >= 1 => a <= a / b <= 0`
                    let d_lb = vn_poly_add(ctx, pa, pq, true);
                    if d_lb.ok { let _ = vn_fm_add_row(ctx, nvars, d_lb, false, false); }
                } else if i128_le(ahi, i128_zero()) && i128_le(bhi, i128_neg(i128_one())) {
                    // `a <= 0, b <= -1 => 0 <= a / b <= -a`
                    let d_ub = vn_poly_add(ctx, pq, pa, false);
                    if d_ub.ok { let _ = vn_fm_add_row(ctx, nvars, d_ub, false, false); }
                }
                if i128_gt(ctx.lo_cur[vi], ctx.hi_cur[vi]) { return true; }
            }
        } else if info.op_kind == VN_MOD && info.slice_pi == -1 {
            // Symbolic & deduced-constant remainder bounds across all four sign quadrants
            let pa = vn_to_poly(ctx, info.op_a);
            let pb = vn_to_poly(ctx, info.op_b);
            var ok_ia = false; var alo = i128_zero(); var ahi = i128_zero();
            ok_ia, alo, ahi = vn_poly_interval(ctx, pa);
            var ok_ib = false; var blo = i128_zero(); var bhi = i128_zero();
            ok_ib, blo, bhi = vn_poly_interval(ctx, pb);
            if ok_ia { vn_fm_tighten_poly_bounds(ctx, nvars, pa, alo, ahi); }
            if ok_ib { vn_fm_tighten_poly_bounds(ctx, nvars, pb, blo, bhi); }
            let pr = vn_poly_var(ctx, vi as u32);
            if ok_ib && i128_eq(blo, bhi) && !i128_is_zero(blo) {
                let dval = blo;
                if ok_ia && i128_eq(alo, ahi) {
                    let ok_rv, rv = i128_mod_euclid(alo, dval);
                    if ok_rv {
                        ctx.lo_cur[vi] = i128_max(ctx.lo_cur[vi], rv);
                        ctx.hi_cur[vi] = i128_min(ctx.hi_cur[vi], rv);
                        let deq = vn_poly_add(ctx, pr, vn_poly_const(ctx, rv), true);
                        if deq.ok {
                            let _ = vn_fm_add_row(ctx, nvars, deq, false, false);
                            let _ = vn_fm_add_row(ctx, nvars, deq, true, false);
                        }
                    }
                } else {
                    // Euclidean modulo: 0 <= a % d < |d| for every signed/unsigned dividend `a`.
                    let abs_d = i128_abs(dval);
                    let ok_m1, dm1 = i128_sub(abs_d, i128_one());
                    var is_nn = ok_ia && i128_ge(alo, i128_zero());
                    if !is_nn {
                        let rnn, _ = vn_rows_check_poly_sign(ctx, nvars, pa);
                        if rnn { is_nn = true; }
                    }
                    if ok_m1 {
                        ctx.lo_cur[vi] = i128_max(ctx.lo_cur[vi], i128_zero());
                        ctx.hi_cur[vi] = i128_min(ctx.hi_cur[vi], dm1);
                        let dl = vn_poly_add(ctx, vn_poly_const(ctx, i128_zero()), pr, true);
                        let dh = vn_poly_add(ctx, pr, vn_poly_const(ctx, dm1), true);
                        if dl.ok { let _ = vn_fm_add_row(ctx, nvars, dl, false, false); }
                        if dh.ok { let _ = vn_fm_add_row(ctx, nvars, dh, false, false); }
                    }
                    if is_nn {
                        let d_ra = vn_poly_add(ctx, pr, pa, true);
                        if d_ra.ok { let _ = vn_fm_add_row(ctx, nvars, d_ra, false, false); }
                    }
                }
                // `b * (a / b) + a % b == a` only holds when truncating `/` agrees with Euclidean `div_euclid` (a >= 0).
                if ok_ia && i128_ge(alo, i128_zero()) {
                    let q_vid = vn_find_intern_op(ctx, VN_DIV, info.op_a, info.op_b);
                    if q_vid != NO_ID && q_vid < nvars {
                        let pq = vn_poly_var(ctx, q_vid);
                        let pdq = vn_poly_mul(ctx, vn_poly_const(ctx, dval), pq);
                        let prhs = vn_poly_add(ctx, pdq, pr, false);
                        let diff = vn_poly_add(ctx, pa, prhs, true);
                        if diff.ok {
                            let _ = vn_fm_add_row(ctx, nvars, diff, false, false);
                            let _ = vn_fm_add_row(ctx, nvars, diff, true, false);
                        }
                    }
                }
                if i128_gt(ctx.lo_cur[vi], ctx.hi_cur[vi]) { return true; }
            } else if ok_ib && i128_ge(blo, i128_one()) {
                // Euclidean modulo with positive divisor: `0 <= a % b < b` for all `a`.
                ctx.lo_cur[vi] = i128_max(ctx.lo_cur[vi], i128_zero());
                let ok_bm1, bm1 = i128_sub(bhi, i128_one());
                if ok_bm1 { ctx.hi_cur[vi] = i128_min(ctx.hi_cur[vi], bm1); }
                let d_r0 = vn_poly_add(ctx, vn_poly_const(ctx, i128_zero()), pr, true);
                if d_r0.ok { let _ = vn_fm_add_row(ctx, nvars, d_r0, false, false); }
                let d_rb = vn_poly_add(ctx, pr, pb, true);
                if d_rb.ok { let _ = vn_fm_add_row(ctx, nvars, d_rb, false, true); }
                if ok_ia && i128_ge(alo, i128_zero()) {
                    ctx.hi_cur[vi] = i128_min(ctx.hi_cur[vi], ahi);
                    let d_ra = vn_poly_add(ctx, pr, pa, true);
                    if d_ra.ok { let _ = vn_fm_add_row(ctx, nvars, d_ra, false, false); }
                    let d_ba = vn_poly_add(ctx, pb, pa, true);
                    var ok_dba = false; var dbaL = i128_zero(); var dbaU = i128_zero();
                    ok_dba, dbaL, dbaU = vn_poly_interval(ctx, d_ba);
                    if ok_dba {
                        vn_fm_tighten_poly_bounds(ctx, nvars, d_ba, dbaL, dbaU);
                        if i128_ge(dbaL, i128_one()) && d_ra.ok {
                            let _ = vn_fm_add_row(ctx, nvars, d_ra, true, false);
                        }
                    }
                }
                if i128_gt(ctx.lo_cur[vi], ctx.hi_cur[vi]) { return true; }
            } else if ok_ib && i128_le(bhi, i128_neg(i128_one())) {
                // Euclidean modulo with negative divisor: `0 <= a % b < -b` for all `a`.
                ctx.lo_cur[vi] = i128_max(ctx.lo_cur[vi], i128_zero());
                let ok_bm1, bm1 = i128_sub(i128_abs(blo), i128_one());
                if ok_bm1 { ctx.hi_cur[vi] = i128_min(ctx.hi_cur[vi], bm1); }
                let d_r0 = vn_poly_add(ctx, vn_poly_const(ctx, i128_zero()), pr, true);
                if d_r0.ok { let _ = vn_fm_add_row(ctx, nvars, d_r0, false, false); }
                let d_rb = vn_poly_add(ctx, pr, pb, false);
                if d_rb.ok { let _ = vn_fm_add_row(ctx, nvars, d_rb, false, true); }
                if ok_ia && i128_ge(alo, i128_zero()) {
                    ctx.hi_cur[vi] = i128_min(ctx.hi_cur[vi], ahi);
                    let d_ra = vn_poly_add(ctx, pr, pa, true);
                    if d_ra.ok { let _ = vn_fm_add_row(ctx, nvars, d_ra, false, false); }
                }
                if i128_gt(ctx.lo_cur[vi], ctx.hi_cur[vi]) { return true; }
            }
        } else if info.op_kind == VN_BITAND {
            let pa = vn_to_poly(ctx, info.op_a);
            let pb = vn_to_poly(ctx, info.op_b);
            let ok_a, alo, _ = vn_poly_interval(ctx, pa);
            let ok_b, blo, _ = vn_poly_interval(ctx, pb);
            let pv = vn_poly_var(ctx, vi as u32);
            if ok_a && i128_ge(alo, i128_zero()) {
                ctx.lo_cur[vi] = i128_max(ctx.lo_cur[vi], i128_zero());
                if i128_gt(ctx.lo_cur[vi], ctx.hi_cur[vi]) { return true; }
                let d_le = vn_poly_add(ctx, pv, pa, true);
                if d_le.ok { let _ = vn_fm_add_row(ctx, nvars, d_le, false, false); }
            }
            if ok_b && i128_ge(blo, i128_zero()) {
                ctx.lo_cur[vi] = i128_max(ctx.lo_cur[vi], i128_zero());
                if i128_gt(ctx.lo_cur[vi], ctx.hi_cur[vi]) { return true; }
                let d_le2 = vn_poly_add(ctx, pv, pb, true);
                if d_le2.ok { let _ = vn_fm_add_row(ctx, nvars, d_le2, false, false); }
            }
        } else if info.op_kind == VN_SHR && info.slice_pi == -1 {
            let pa = vn_to_poly(ctx, info.op_a);
            let pb = vn_to_poly(ctx, info.op_b);
            let ok_a, alo, ahi = vn_poly_interval(ctx, pa);
            let ok_b, blo, bhi = vn_poly_interval(ctx, pb);
            if ok_a && ok_b && i128_ge(alo, i128_zero()) && i128_ge(blo, i128_zero()) {
                ctx.lo_cur[vi] = i128_max(ctx.lo_cur[vi], i128_zero());
                let pv = vn_poly_var(ctx, vi as u32);
                let d_le = vn_poly_add(ctx, pv, pa, true);
                if d_le.ok { let _ = vn_fm_add_row(ctx, nvars, d_le, false, false); }
                if !bhi.neg && bhi.hi == 0 && bhi.lo <= 62 {
                    let ok_bl, bl64 = i128_to_i64_exact(blo);
                    let ok_bh, bh64 = i128_to_i64_exact(bhi);
                    if ok_bl && ok_bh && bl64 >= 0 && bh64 <= 62 {
                        let p_lo = i128_from_u64((1 as u64) << (bl64 as u64));
                        let p_hi = i128_from_u64((1 as u64) << (bh64 as u64));
                        let ok_ql, qlo = i128_div_trunc(alo, p_hi);
                        let ok_qh, qhi = i128_div_trunc(ahi, p_lo);
                        if ok_ql { ctx.lo_cur[vi] = i128_max(ctx.lo_cur[vi], qlo); }
                        if ok_qh { ctx.hi_cur[vi] = i128_min(ctx.hi_cur[vi], qhi); }
                        let d_lo = vn_poly_add(ctx, vn_poly_const(ctx, ctx.lo_cur[vi]), pv, true);
                        let d_hi = vn_poly_add(ctx, pv, vn_poly_const(ctx, ctx.hi_cur[vi]), true);
                        if d_lo.ok { let _ = vn_fm_add_row(ctx, nvars, d_lo, false, false); }
                        if d_hi.ok { let _ = vn_fm_add_row(ctx, nvars, d_hi, false, false); }
                    }
                }
                if i128_gt(ctx.lo_cur[vi], ctx.hi_cur[vi]) { return true; }
            }
        } else if info.op_kind == VN_SHL {
            let pa = vn_to_poly(ctx, info.op_a);
            let pb = vn_to_poly(ctx, info.op_b);
            let ok_a, alo, ahi = vn_poly_interval(ctx, pa);
            let ok_b, blo, bhi = vn_poly_interval(ctx, pb);
            if ok_a && ok_b && i128_ge(alo, i128_zero()) && i128_ge(blo, i128_zero()) {
                ctx.lo_cur[vi] = i128_max(ctx.lo_cur[vi], i128_zero());
                let pv = vn_poly_var(ctx, vi as u32);
                let d_ge = vn_poly_add(ctx, pa, pv, true);
                if d_ge.ok { let _ = vn_fm_add_row(ctx, nvars, d_ge, false, false); }
                if !bhi.neg && bhi.hi == 0 && bhi.lo <= 62 {
                    let ok_bl, bl64 = i128_to_i64_exact(blo);
                    let ok_bh, bh64 = i128_to_i64_exact(bhi);
                    if ok_bl && ok_bh && bl64 >= 0 && bh64 <= 62 {
                        let p_lo = i128_from_u64((1 as u64) << (bl64 as u64));
                        let p_hi = i128_from_u64((1 as u64) << (bh64 as u64));
                        let ok_ml, mlo = i128_mul(alo, p_lo);
                        let ok_mh, mhi = i128_mul(ahi, p_hi);
                        if ok_ml { ctx.lo_cur[vi] = i128_max(ctx.lo_cur[vi], mlo); }
                        if ok_mh { ctx.hi_cur[vi] = i128_min(ctx.hi_cur[vi], mhi); }
                        let d_lo = vn_poly_add(ctx, vn_poly_const(ctx, ctx.lo_cur[vi]), pv, true);
                        let d_hi = vn_poly_add(ctx, pv, vn_poly_const(ctx, ctx.hi_cur[vi]), true);
                        if d_lo.ok { let _ = vn_fm_add_row(ctx, nvars, d_lo, false, false); }
                        if d_hi.ok { let _ = vn_fm_add_row(ctx, nvars, d_hi, false, false); }
                    }
                }
                if i128_gt(ctx.lo_cur[vi], ctx.hi_cur[vi]) { return true; }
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
        } else if info.op_kind == VN_REAL_MUL {
            let sc = i128_from_i64(VN_FLT_SCALE);
            let is_ca, cva = vn_const_int(ctx, info.op_a);
            let is_cb, cvb = vn_const_int(ctx, info.op_b);
            let pz = vn_poly_var(ctx, vi as u32);
            if is_cb {
                let pa = vn_to_poly(ctx, info.op_a);
                let g = i128_gcd(cvb, sc);
                let ok_dn, dn = i128_div_trunc(sc, g);
                let ok_nm, nm = i128_div_trunc(cvb, g);
                if pa.ok && ok_dn && ok_nm {
                    let lhs = vn_poly_mul(ctx, vn_poly_const(ctx, dn), pz);
                    let rhs = vn_poly_mul(ctx, vn_poly_const(ctx, nm), pa);
                    let diff = vn_poly_add(ctx, lhs, rhs, true);
                    if diff.ok {
                        let _ = vn_fm_add_row(ctx, nvars, diff, false, false);
                        let _ = vn_fm_add_row(ctx, nvars, diff, true, false);
                    }
                }
            } else if is_ca {
                let pb = vn_to_poly(ctx, info.op_b);
                let g = i128_gcd(cva, sc);
                let ok_dn, dn = i128_div_trunc(sc, g);
                let ok_nm, nm = i128_div_trunc(cva, g);
                if pb.ok && ok_dn && ok_nm {
                    let lhs = vn_poly_mul(ctx, vn_poly_const(ctx, dn), pz);
                    let rhs = vn_poly_mul(ctx, vn_poly_const(ctx, nm), pb);
                    let diff = vn_poly_add(ctx, lhs, rhs, true);
                    if diff.ok {
                        let _ = vn_fm_add_row(ctx, nvars, diff, false, false);
                        let _ = vn_fm_add_row(ctx, nvars, diff, true, false);
                    }
                }
            } else {
                let pa = vn_to_poly(ctx, info.op_a);
                let pb = vn_to_poly(ctx, info.op_b);
                var ok_a = false; var aL = i128_zero(); var aU = i128_zero();
                ok_a, aL, aU = vn_poly_interval(ctx, pa);
                var ok_b = false; var bL = i128_zero(); var bU = i128_zero();
                ok_b, bL, bU = vn_poly_interval(ctx, pb);
                if ok_a { vn_fm_tighten_poly_bounds(ctx, nvars, pa, aL, aU); }
                if ok_b { vn_fm_tighten_poly_bounds(ctx, nvars, pb, bL, bU); }
                if ok_a && ok_b {
                    // V23 (S-033): Square SOS `x * x >= 0`
                    if info.op_a == info.op_b {
                        if i128_lt(ctx.lo_cur[vi], i128_zero()) { ctx.lo_cur[vi] = i128_zero(); }
                        let dsq = vn_poly_add(ctx, vn_poly_const(ctx, i128_zero()), pz, true);
                        if dsq.ok { let _ = vn_fm_add_row(ctx, nvars, dsq, false, false); }
                    }
                    // V23 (S-033): Unit-factor monotonicity (`0 <= a <= 1 && b >= 0 => 0 <= a*b <= b`, e.g. Kalman `(1-K)*P <= P`)
                    if !aL.neg && i128_le(aU, sc) && !bL.neg {
                        if i128_lt(ctx.lo_cur[vi], i128_zero()) { ctx.lo_cur[vi] = i128_zero(); }
                        let d0 = vn_poly_add(ctx, vn_poly_const(ctx, i128_zero()), pz, true);
                        let db = vn_poly_add(ctx, pz, pb, true);
                        if d0.ok { let _ = vn_fm_add_row(ctx, nvars, d0, false, false); }
                        if db.ok { let _ = vn_fm_add_row(ctx, nvars, db, false, false); }
                    }
                    if !bL.neg && i128_le(bU, sc) && !aL.neg {
                        if i128_lt(ctx.lo_cur[vi], i128_zero()) { ctx.lo_cur[vi] = i128_zero(); }
                        let d0 = vn_poly_add(ctx, vn_poly_const(ctx, i128_zero()), pz, true);
                        let da = vn_poly_add(ctx, pz, pa, true);
                        if d0.ok { let _ = vn_fm_add_row(ctx, nvars, d0, false, false); }
                        if da.ok { let _ = vn_fm_add_row(ctx, nvars, da, false, false); }
                    }
                    // V23 (S-033): Unit-interval Hermite smoothstep SOS: `0 <= t <= 1 => 0 <= t^2 * (3 - 2*t) <= 1`
                    // Algebraic proof: `1 - t^2(3 - 2t) = (1 - t)^2 * (1 + 2t) >= 0`!
                    let na_h = ctx.nodes[info.op_a as i64];
                    let nb_h = ctx.nodes[info.op_b as i64];
                    var h_t_nid = NO_ID;
                    var h_other_p = VnPolyRef { ok: false };
                    if na_h.kind == VN_REAL_MUL && na_h.a == na_h.b {
                        h_t_nid = na_h.a; h_other_p = pb;
                    } else if nb_h.kind == VN_REAL_MUL && nb_h.a == nb_h.b {
                        h_t_nid = nb_h.a; h_other_p = pa;
                    }
                    if h_t_nid != NO_ID && h_other_p.ok {
                        let pt_h = vn_to_poly(ctx, h_t_nid);
                        var ok_ht = false; var htL = i128_zero(); var htU = i128_zero();
                        ok_ht, htL, htU = vn_poly_interval(ctx, pt_h);
                        if ok_ht {
                            vn_fm_tighten_poly_bounds(ctx, nvars, pt_h, htL, htU);
                            if !htL.neg && i128_le(htU, sc) {
                                let ok_3, sc3 = i128_mul(i128_from_i64(3), sc);
                                if ok_3 {
                                    let p_chk = vn_poly_add(ctx,
                                                            vn_poly_add(ctx, h_other_p, vn_poly_mul(ctx, vn_poly_const(ctx, i128_from_i64(2)), pt_h), false),
                                                            vn_poly_const(ctx, sc3), true);
                                    var ok_hc = false; var hcL = i128_zero(); var hcU = i128_zero();
                                    ok_hc, hcL, hcU = vn_poly_interval(ctx, p_chk);
                                    if ok_hc {
                                        vn_fm_tighten_poly_bounds(ctx, nvars, p_chk, hcL, hcU);
                                        if i128_is_zero(hcL) && i128_is_zero(hcU) {
                                            if i128_lt(ctx.lo_cur[vi], i128_zero()) { ctx.lo_cur[vi] = i128_zero(); }
                                            if i128_gt(ctx.hi_cur[vi], sc) { ctx.hi_cur[vi] = sc; }
                                            let dh0 = vn_poly_add(ctx, vn_poly_const(ctx, i128_zero()), pz, true);
                                            let dh1 = vn_poly_add(ctx, pz, vn_poly_const(ctx, sc), true);
                                            if dh0.ok { let _ = vn_fm_add_row(ctx, nvars, dh0, false, false); }
                                            if dh1.ok { let _ = vn_fm_add_row(ctx, nvars, dh1, false, false); }
                                        }
                                    }
                                }
                            }
                        }
                    }
                    // Convex combination hull: if z = (x - y) * t with 0 <= t <= 1, then min(xL,yL) <= y + z <= max(xU,yU).
                    let na = ctx.nodes[info.op_a as i64];
                    if na.kind == VN_SUB && !bL.neg && i128_le(bU, sc) {
                        let px = vn_to_poly(ctx, na.a);
                        let py = vn_to_poly(ctx, na.b);
                        let ok_x, xL, xU = vn_poly_interval(ctx, px);
                        let ok_y, yL, yU = vn_poly_interval(ctx, py);
                        if ok_x && ok_y {
                            let ypz = vn_poly_add(ctx, py, pz, false);
                            let cmin = i128_min(xL, yL);
                            let cmax = i128_max(xU, yU);
                            let cl = vn_poly_add(ctx, vn_poly_const(ctx, cmin), ypz, true);
                            let cu = vn_poly_add(ctx, ypz, vn_poly_const(ctx, cmax), true);
                            if cl.ok { let _ = vn_fm_add_row(ctx, nvars, cl, false, false); }
                            if cu.ok { let _ = vn_fm_add_row(ctx, nvars, cu, false, false); }
                        }
                    }
                    let nb = ctx.nodes[info.op_b as i64];
                    if nb.kind == VN_SUB && !aL.neg && i128_le(aU, sc) {
                        let px = vn_to_poly(ctx, nb.a);
                        let py = vn_to_poly(ctx, nb.b);
                        let ok_x, xL, xU = vn_poly_interval(ctx, px);
                        let ok_y, yL, yU = vn_poly_interval(ctx, py);
                        if ok_x && ok_y {
                            let ypz = vn_poly_add(ctx, py, pz, false);
                            let cmin = i128_min(xL, yL);
                            let cmax = i128_max(xU, yU);
                            let cl = vn_poly_add(ctx, vn_poly_const(ctx, cmin), ypz, true);
                            let cu = vn_poly_add(ctx, ypz, vn_poly_const(ctx, cmax), true);
                            if cl.ok { let _ = vn_fm_add_row(ctx, nvars, cl, false, false); }
                            if cu.ok { let _ = vn_fm_add_row(ctx, nvars, cu, false, false); }
                        }
                    }
                    let ok1, p1 = i128_mul(aL, bL);
                    let ok2, p2 = i128_mul(aL, bU);
                    let ok3, p3 = i128_mul(aU, bL);
                    let ok4, p4 = i128_mul(aU, bU);
                    if ok1 && ok2 && ok3 && ok4 {
                        let pmin = i128_min(i128_min(p1, p2), i128_min(p3, p4));
                        let pmax = i128_max(i128_max(p1, p2), i128_max(p3, p4));
                        let ok_zl, zL = vn_i128_floor_div_pos(pmin, sc);
                        let ok_zu, zU = vn_i128_ceil_div_pos(pmax, sc);
                        if ok_zl && i128_gt(zL, ctx.lo_cur[vi]) { ctx.lo_cur[vi] = zL; }
                        if ok_zu && i128_lt(zU, ctx.hi_cur[vi]) { ctx.hi_cur[vi] = zU; }
                        if i128_gt(ctx.lo_cur[vi], ctx.hi_cur[vi]) { return true; }
                        let sz = vn_poly_mul(ctx, vn_poly_const(ctx, sc), pz);
                        let m1 = vn_poly_add(ctx, vn_poly_add(ctx, vn_poly_mul(ctx, vn_poly_const(ctx, bL), pa), vn_poly_mul(ctx, vn_poly_const(ctx, aL), pb), false), vn_poly_add(ctx, sz, vn_poly_const(ctx, p1), false), true);
                        let m2 = vn_poly_add(ctx, vn_poly_add(ctx, vn_poly_mul(ctx, vn_poly_const(ctx, bU), pa), vn_poly_mul(ctx, vn_poly_const(ctx, aU), pb), false), vn_poly_add(ctx, sz, vn_poly_const(ctx, p4), false), true);
                        let m3 = vn_poly_add(ctx, vn_poly_add(ctx, sz, vn_poly_const(ctx, p2), false), vn_poly_add(ctx, vn_poly_mul(ctx, vn_poly_const(ctx, bU), pa), vn_poly_mul(ctx, vn_poly_const(ctx, aL), pb), false), true);
                        let m4 = vn_poly_add(ctx, vn_poly_add(ctx, sz, vn_poly_const(ctx, p3), false), vn_poly_add(ctx, vn_poly_mul(ctx, vn_poly_const(ctx, bL), pa), vn_poly_mul(ctx, vn_poly_const(ctx, aU), pb), false), true);
                        if m1.ok { let _ = vn_fm_add_row(ctx, nvars, m1, false, false); }
                        if m2.ok { let _ = vn_fm_add_row(ctx, nvars, m2, false, false); }
                        if m3.ok { let _ = vn_fm_add_row(ctx, nvars, m3, false, false); }
                        if m4.ok { let _ = vn_fm_add_row(ctx, nvars, m4, false, false); }
                    }
                }
            }
        } else if info.op_kind == VN_REAL_DIV {
            let sc = i128_from_i64(VN_FLT_SCALE);
            let is_cb, cvb = vn_const_int(ctx, info.op_b);
            let pq = vn_poly_var(ctx, vi as u32);
            let pa = vn_to_poly(ctx, info.op_a);
            if is_cb && !i128_is_zero(cvb) {
                let g = i128_gcd(cvb, sc);
                let ok_dn, dn = i128_div_trunc(cvb, g);
                let ok_nm, nm = i128_div_trunc(sc, g);
                if pa.ok && ok_dn && ok_nm {
                    let lhs = vn_poly_mul(ctx, vn_poly_const(ctx, dn), pq);
                    let rhs = vn_poly_mul(ctx, vn_poly_const(ctx, nm), pa);
                    let diff = vn_poly_add(ctx, lhs, rhs, true);
                    if diff.ok {
                        let _ = vn_fm_add_row(ctx, nvars, diff, false, false);
                        let _ = vn_fm_add_row(ctx, nvars, diff, true, false);
                    }
                }
            } else {
                let pb = vn_to_poly(ctx, info.op_b);
                var ok_a = false; var aL = i128_zero(); var aU = i128_zero();
                ok_a, aL, aU = vn_poly_interval(ctx, pa);
                var ok_b = false; var bL = i128_zero(); var bU = i128_zero();
                ok_b, bL, bU = vn_poly_interval(ctx, pb);
                if ok_a { vn_fm_tighten_poly_bounds(ctx, nvars, pa, aL, aU); }
                if ok_b { vn_fm_tighten_poly_bounds(ctx, nvars, pb, bL, bU); }
                // V23 (S-033): Unit-interval ratio / Kalman gain axiom (`0 <= a <= b && b > 0 => 0 <= a / b <= 1.0`)
                if ok_a && ok_b && !aL.neg && i128_gt(bL, i128_zero()) {
                    let d_rba = vn_poly_add(ctx, pb, pa, true);
                    var ok_dr = false; var drL = i128_zero(); var drU = i128_zero();
                    ok_dr, drL, drU = vn_poly_interval(ctx, d_rba);
                    if ok_dr {
                        vn_fm_tighten_poly_bounds(ctx, nvars, d_rba, drL, drU);
                        if !drL.neg {
                            if i128_lt(ctx.lo_cur[vi], i128_zero()) { ctx.lo_cur[vi] = i128_zero(); }
                            if i128_gt(ctx.hi_cur[vi], sc) { ctx.hi_cur[vi] = sc; }
                            let dk0 = vn_poly_add(ctx, vn_poly_const(ctx, i128_zero()), pq, true);
                            let dk1 = vn_poly_add(ctx, pq, vn_poly_const(ctx, sc), true);
                            if dk0.ok { let _ = vn_fm_add_row(ctx, nvars, dk0, false, false); }
                            if dk1.ok { let _ = vn_fm_add_row(ctx, nvars, dk1, false, false); }
                            if i128_gt(ctx.lo_cur[vi], ctx.hi_cur[vi]) { return true; }
                        }
                    }
                    if i128_ge(bL, sc) {
                        let dqa = vn_poly_add(ctx, pq, pa, true);
                        if dqa.ok { let _ = vn_fm_add_row(ctx, nvars, dqa, false, false); }
                    }
                }
                if ok_a && ok_b && (i128_gt(bL, i128_zero()) || i128_lt(bU, i128_zero())) {
                    let ok_nL, nL = i128_mul(aL, sc);
                    let ok_nU, nU = i128_mul(aU, sc);
                    if ok_nL && ok_nU {
                        var qL = ctx.lo_cur[vi];
                        var qU = ctx.hi_cur[vi];
                        var got_q = false;
                        if i128_gt(bL, i128_zero()) {
                            let ok1, r1 = vn_i128_floor_div_pos(nL, bL);
                            let ok2, r2 = vn_i128_floor_div_pos(nL, bU);
                            let ok3, r3 = vn_i128_ceil_div_pos(nU, bL);
                            let ok4, r4 = vn_i128_ceil_div_pos(nU, bU);
                            if ok1 && ok2 && ok3 && ok4 {
                                qL = i128_min(r1, r2);
                                qU = i128_max(r3, r4);
                                got_q = true;
                            }
                        } else {
                            let abL = i128_abs(bU);
                            let abU = i128_abs(bL);
                            let ok1, r1 = vn_i128_floor_div_pos(i128_neg(nU), abL);
                            let ok2, r2 = vn_i128_floor_div_pos(i128_neg(nU), abU);
                            let ok3, r3 = vn_i128_ceil_div_pos(i128_neg(nL), abL);
                            let ok4, r4 = vn_i128_ceil_div_pos(i128_neg(nL), abU);
                            if ok1 && ok2 && ok3 && ok4 {
                                qL = i128_min(r1, r2);
                                qU = i128_max(r3, r4);
                                got_q = true;
                            }
                        }
                        if got_q {
                            if i128_gt(qL, ctx.lo_cur[vi]) { ctx.lo_cur[vi] = qL; }
                            if i128_lt(qU, ctx.hi_cur[vi]) { ctx.hi_cur[vi] = qU; }
                            if i128_gt(ctx.lo_cur[vi], ctx.hi_cur[vi]) { return true; }
                            let dl = vn_poly_add(ctx, vn_poly_const(ctx, ctx.lo_cur[vi]), pq, true);
                            let dh = vn_poly_add(ctx, pq, vn_poly_const(ctx, ctx.hi_cur[vi]), true);
                            if dl.ok { let _ = vn_fm_add_row(ctx, nvars, dl, false, false); }
                            if dh.ok { let _ = vn_fm_add_row(ctx, nvars, dh, false, false); }
                            let ok1, p1 = i128_mul(ctx.lo_cur[vi], bL);
                            let ok2, p2 = i128_mul(ctx.lo_cur[vi], bU);
                            let ok3, p3 = i128_mul(ctx.hi_cur[vi], bL);
                            let ok4, p4 = i128_mul(ctx.hi_cur[vi], bU);
                            if ok1 && ok2 && ok3 && ok4 {
                                let sa = vn_poly_mul(ctx, vn_poly_const(ctx, sc), pa);
                                let m1 = vn_poly_add(ctx, vn_poly_add(ctx, vn_poly_mul(ctx, vn_poly_const(ctx, bL), pq), vn_poly_mul(ctx, vn_poly_const(ctx, ctx.lo_cur[vi]), pb), false), vn_poly_add(ctx, sa, vn_poly_const(ctx, p1), false), true);
                                let m2 = vn_poly_add(ctx, vn_poly_add(ctx, vn_poly_mul(ctx, vn_poly_const(ctx, bU), pq), vn_poly_mul(ctx, vn_poly_const(ctx, ctx.hi_cur[vi]), pb), false), vn_poly_add(ctx, sa, vn_poly_const(ctx, p4), false), true);
                                let m3 = vn_poly_add(ctx, vn_poly_add(ctx, sa, vn_poly_const(ctx, p2), false), vn_poly_add(ctx, vn_poly_mul(ctx, vn_poly_const(ctx, bU), pq), vn_poly_mul(ctx, vn_poly_const(ctx, ctx.lo_cur[vi]), pb), false), true);
                                let m4 = vn_poly_add(ctx, vn_poly_add(ctx, sa, vn_poly_const(ctx, p3), false), vn_poly_add(ctx, vn_poly_mul(ctx, vn_poly_const(ctx, bL), pq), vn_poly_mul(ctx, vn_poly_const(ctx, ctx.hi_cur[vi]), pb), false), true);
                                if m1.ok { let _ = vn_fm_add_row(ctx, nvars, m1, false, false); }
                                if m2.ok { let _ = vn_fm_add_row(ctx, nvars, m2, false, false); }
                                if m3.ok { let _ = vn_fm_add_row(ctx, nvars, m3, false, false); }
                                if m4.ok { let _ = vn_fm_add_row(ctx, nvars, m4, false, false); }
                            }
                        }
                    }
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
    var pre_v: i64 = 0;
    while pre_v < ctx.vars.len {
        if ctx.vars[pre_v].op_kind != 0 {
            let _ = vn_to_poly(ctx, ctx.vars[pre_v].op_a);
            let _ = vn_to_poly(ctx, ctx.vars[pre_v].op_b);
        }
        pre_v += 1;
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

    // Keep explicit FM equality rows for every `eq_sub` entry so `ctx.lin_rows` retains `a == b` after `eq_sub` clears!
    var eq_ri: i64 = 0;
    while eq_ri < ctx.eq_sub_vid.len {
        let ev = ctx.eq_sub_vid[eq_ri] as u32;
        let en = ctx.eq_sub_nid[eq_ri];
        let pe_r = vn_to_poly(ctx, en);
        if pe_r.ok && ev < nvars {
            let pe_d = vn_poly_add(ctx, vn_poly_var(ctx, ev), pe_r, true);
            if pe_d.ok {
                let _ = vn_fm_add_row(ctx, nvars, pe_d, false, false);
                let _ = vn_fm_add_row(ctx, nvars, pe_d, true, false);
            }
        }
        eq_ri += 1;
    }

    // Propagate 2-variable difference bounds (`x - y <= c`) into `lo_cur`/`hi_cur`,
    // emit exact div/mod/shift/bitwise linear axioms,
    // discover implied equalities (`lo == hi` pinned constants & antisymmetric `x <= y && y <= x`),
    // then re-check polynomial relations (proves nonlinear overflow bounds, identities & array congruence!).
    if vn_tighten_diff_bounds(ctx, nvars) { return true; }
    if vn_cube_add_arith_axioms(ctx, nvars) { return true; }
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
        if i128_is_zero(r1.c) && !r1.strict {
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

    // V22 (S-032): Dynamic array-read congruence (`sel_idx1 == sel_idx2 => xs[idx1] == xs[idx2]`)
    // Works for BOTH single vars AND multi-variable expressions like `sk == lo + (hi - lo) / 2`!
    var sv1: i64 = 0;
    while sv1 < nvars {
        if ctx.vars[sv1].is_sel {
            var sv2 = sv1 + 1;
            while sv2 < nvars {
                if ctx.vars[sv2].is_sel && vn_arr_same(ctx, ctx.vars[sv1].sel_arr, ctx.vars[sv2].sel_arr) {
                    var idx_eq = vn_expr_poly_eq(ctx, ctx.vars[sv1].sel_idx, ctx.vars[sv2].sel_idx);
                    if !idx_eq {
                        let p1 = vn_to_poly(ctx, ctx.vars[sv1].sel_idx);
                        let p2 = vn_to_poly(ctx, ctx.vars[sv2].sel_idx);
                        let idiff = vn_poly_add(ctx, p1, p2, true);
                        var ok_id = false; var idL = i128_zero(); var idU = i128_zero();
                        ok_id, idL, idU = vn_poly_interval(ctx, idiff);
                        if ok_id {
                            vn_fm_tighten_poly_bounds(ctx, nvars, idiff, idL, idU);
                            if i128_is_zero(idL) && i128_is_zero(idU) { idx_eq = true; }
                        }
                    }
                    if idx_eq {
                        vn_eq_try_add(ctx, sv2 as u32, vn_new(ctx, VnNode { kind: VN_VAR, a: sv1 as u32 }));
                        let pd = vn_poly_add(ctx, vn_poly_var(ctx, sv1 as u32), vn_poly_var(ctx, sv2 as u32), true);
                        if pd.ok {
                            let _ = vn_fm_add_row(ctx, nvars, pd, false, false);
                            let _ = vn_fm_add_row(ctx, nvars, pd, true, false);
                        }
                    }
                }
                sv2 += 1;
            }
        }
        sv1 += 1;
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

    // Collect scaled linear-in-v polynomial equalities (`k * v + R(others) == 0`, e.g. `2 * call_res == n * (n - 1)`)
    // for exact sign-preserving pseudo-division elimination (`|k| * q - sign(k) * c_v * eq_p`).
    var peq_p:   VnPolyRef[>..] = [];
    var peq_vid: u32[>..]       = [];
    var peq_k:   I128[>..]      = [];
    li = 0;
    while li < ctx.cube_lits.len {
        let n = ctx.nodes[ctx.cube_lits[li] as i64];
        if n.kind == VN_EQ {
            let pa = vn_to_poly(ctx, n.a);
            let pb = vn_to_poly(ctx, n.b);
            let d = vn_poly_add(ctx, pa, pb, true);
            if d.ok && d.len > 0 {
                // Pick the highest-indexed variable that appears purely linearly in `d`.
                var best_v: i64 = -1;
                var best_k = i128_zero();
                var tv = nvars - 1;
                while tv >= 0 && tv >= VN_MAX_VARS { tv -= 1; }
                while tv >= 0 {
                    let ok_l, kv = vn_poly_linear_coeff(ctx, d, tv as u32);
                    if ok_l && !i128_is_zero(kv) {
                        best_v = tv;
                        best_k = kv;
                        break;
                    }
                    tv -= 1;
                }
                if best_v >= 0 {
                    peq_p.push(d);
                    peq_vid.push(best_v as u32);
                    peq_k.push(best_k);
                }
            }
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
            var d = vn_poly_add(ctx, pa, pb, true);
            if d.ok {
                if vn_poly_rel_is_unsat(ctx, d, n.kind) { return true; }
                // Reduce `d` modulo each scaled linear-in-v polynomial equality (preserves exact sign since |k| > 0).
                var ei: i64 = 0;
                while ei < peq_p.len && d.ok {
                    let ok_cv, cv = vn_poly_linear_coeff(ctx, d, peq_vid[ei]);
                    if ok_cv && !i128_is_zero(cv) {
                        let kv = peq_k[ei];
                        let abs_k = if kv.neg { i128_neg(kv) } else { kv };
                        let s_cv = if kv.neg { i128_neg(cv) } else { cv };
                        let dq = vn_poly_mul(ctx, vn_poly_const(ctx, abs_k), d);
                        let de = vn_poly_mul(ctx, vn_poly_const(ctx, s_cv), peq_p[ei]);
                        let red = vn_poly_add(ctx, dq, de, true);
                        if red.ok {
                            d = red;
                            if vn_poly_rel_is_unsat(ctx, d, n.kind) { return true; }
                        }
                    }
                    ei += 1;
                }
            }
        }
        li += 1;
    }

    return vn_fm_check_unsat(ctx, nvars);
}

// Check if `a <= b` is entailed on the current cube (fast O(R) linear-row check first, then FM fallback).
fn vn_cube_entails_le(ctx: VnCtx&, nvars: i64, a: u32, b: u32, strict: bool) -> bool {
    let pmark = ctx.pterms.len;
    let pa = vn_to_poly(ctx, a);
    let pb = vn_to_poly(ctx, b);
    let diff = vn_poly_add(ctx, pb, pa, true);
    var fast_ok = false;
    if diff.ok {
        var ok_i = false; var dL = i128_zero(); var dU = i128_zero();
        ok_i, dL, dU = vn_poly_interval(ctx, diff);
        if ok_i {
            vn_fm_tighten_poly_bounds(ctx, nvars, diff, dL, dU);
            if i128_ge(dL, if strict { i128_one() } else { i128_zero() }) { fast_ok = true; }
        }
    }
    ctx.pterms.pop_n(ctx.pterms.len - pmark);
    if fast_ok { return true; }
    if ctx.lin_rows.len > 64 { return false; }
    let saved_l = ctx.cube_lits.len;
    let saved_v = ctx.vars.len;
    var saved_lo: I128[>..]     = [];
    var saved_hi: I128[>..]     = [];
    var saved_lr: VnLinRow[>..] = [];
    var saved_lc: I128[>..]     = [];
    var v:        i64           = 0;
    while v < saved_v { saved_lo.push(ctx.lo_cur[v]); saved_hi.push(ctx.hi_cur[v]); v += 1; }
    var ri_s: i64 = 0;
    while ri_s < ctx.lin_rows.len { saved_lr.push(ctx.lin_rows[ri_s]); ri_s += 1; }
    var ci_s: i64 = 0;
    while ci_s < ctx.lin_coeffs.len { saved_lc.push(ctx.lin_coeffs[ci_s]); ci_s += 1; }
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
    ctx.lin_rows.clear();
    ri_s = 0;
    while ri_s < saved_lr.len { ctx.lin_rows.push(saved_lr[ri_s]); ri_s += 1; }
    ctx.lin_coeffs.clear();
    ci_s = 0;
    while ci_s < saved_lc.len { ctx.lin_coeffs.push(saved_lc[ci_s]); ci_s += 1; }
    return proved;
}

fn vn_push_quant_uniq(ctx: VnCtx&, qnid: u32, is_neg: u8) -> bool {
    if ctx.cube_quants.len >= 64 { return false; }
    var qi: i64 = 0;
    while qi < ctx.cube_quants.len {
        if ctx.cube_quants[qi] == qnid && ctx.cube_qneg[qi] == is_neg { return false; }
        qi += 1;
    }
    ctx.cube_quants.push(qnid);
    ctx.cube_qneg.push(is_neg);
    return true;
}

recursive fn vn_push_conj_lits(ctx: VnCtx&, lit: u32) {
    if lit == NO_ID { return; }
    let n = ctx.nodes[lit as i64];
    if n.kind == VN_AND {
        vn_push_conj_lits(ctx, n.a);
        vn_push_conj_lits(ctx, n.b);
        return;
    }
    if n.kind == VN_FORALL {
        let _ = vn_push_quant_uniq(ctx, lit, 0);
        return;
    }
    if n.kind == VN_NOT && n.a != NO_ID && ctx.nodes[n.a as i64].kind == VN_EXISTS {
        let _ = vn_push_quant_uniq(ctx, n.a, 1);
        return;
    }
    let norm = vn_norm_neg_lit(ctx, lit);
    var li: i64 = 0;
    while li < ctx.cube_lits.len {
        if ctx.cube_lits[li] == norm { return; }
        li += 1;
    }
    ctx.cube_lits.push(norm);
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
    // Collect ground index candidates from current cube literals FIRST + constant 0 (avoid global node bloat).
    var cands: u32[>..] = [];
    var li:    i64      = 0;
    while li < ctx.cube_lits.len && cands.len < 12 {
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
    if !has_zero && cands.len < 12 { cands.push(vn_mk_int(ctx, i128_zero())); }
    var added = false;
    var qi: i64 = 0;
    while qi < ctx.cube_quants.len && ctx.cube_lits.len < 512 {
        let qnid = ctx.cube_quants[qi];
        let qn = ctx.nodes[qnid as i64];
        let is_neg = ctx.cube_qneg[qi] != 0;
        // Universal applies if (FORALL && !is_neg) or (EXISTS && is_neg).
        let is_univ = (qn.kind == VN_FORALL && !is_neg) || (qn.kind == VN_EXISTS && is_neg);
        if is_univ {
            var ci: i64 = 0;
            while ci < cands.len && ctx.cube_lits.len < 512 {
                let t = cands[ci];
                let nv = ctx.vars.len;
                let ok1 = qn.a == NO_ID || vn_cube_entails_le(ctx, nv, qn.a, t, false);
                let ok2 = ok1 && (qn.b == NO_ID || vn_cube_entails_le(ctx, nv, t, qn.b, true));
                if ok2 {
                    ctx.quant_insts += 1;
                    let inst = vn_subst_qvar(ctx, qn.c, qn.aux, t);
                    let final_lit = if is_neg { vn_mk_un(ctx, VN_NOT, inst) } else { inst };
                    let pre_l = ctx.cube_lits.len;
                    let pre_q = ctx.cube_quants.len;
                    vn_push_conj_lits(ctx, final_lit);
                    if ctx.cube_lits.len > pre_l || ctx.cube_quants.len > pre_q { added = true; }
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

fn vn_build_var_cands(lo: I128, hi: I128, is_bool: bool, is_slice_l: bool, is_float: bool, out: I128[>..]&) {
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
    if is_float {
        let sc = i128_from_i64(VN_FLT_SCALE);
        let half = i128_from_i64(VN_FLT_SCALE / 2);
        vn_push_cand(out, i128_zero(), lo, hi);
        vn_push_cand(out, lo, lo, hi);
        vn_push_cand(out, hi, lo, hi);
        vn_push_cand(out, sc, lo, hi);
        vn_push_cand(out, i128_neg(sc), lo, hi);
        vn_push_cand(out, half, lo, hi);
        vn_push_cand(out, i128_neg(half), lo, hi);
        let ok1, lp = i128_add(lo, sc);
        if ok1 { vn_push_cand(out, lp, lo, hi); }
        let ok2, hm = i128_sub(hi, sc);
        if ok2 { vn_push_cand(out, hm, lo, hi); }
        let ok_s, sm = i128_add(lo, hi);
        if ok_s {
            let ok_d, mid = i128_div_trunc(sm, i128_from_i64(2));
            if ok_d { vn_push_cand(out, mid, lo, hi); }
        }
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
        vn_build_var_cands(ctx.lo_cur[vid], ctx.hi_cur[vid], ctx.vars[vid].is_bool, ctx.vars[vid].is_slice_l, ctx.vars[vid].is_float, cands);
        let saved = ctx.model_vals[vid];
        var ci: i64 = 0;
        while ci < cands.len {
            ctx.model_vals[vid] = cands[ci];
            if vn_test_model_on_root(ctx, root_formula, body_vn, res_vid) { return true; }
            // Also try slice element = 0, 1, -1 (both pre/idx0 and post-havoc/idx1) if any slice params exist
            if ctx.slice_e0_m.len > 0 {
                ctx.slice_e0_m[0] = i128_zero();
                ctx.slice_e1_m[0] = i128_zero();
                if vn_test_model_on_root(ctx, root_formula, body_vn, res_vid) { return true; }
                ctx.slice_e1_m[0] = i128_one();
                if vn_test_model_on_root(ctx, root_formula, body_vn, res_vid) { return true; }
                ctx.slice_e1_m[0] = i128_from_i64(-1);
                if vn_test_model_on_root(ctx, root_formula, body_vn, res_vid) { return true; }
                ctx.slice_e0_m[0] = i128_one();
                ctx.slice_e1_m[0] = i128_zero();
                if vn_test_model_on_root(ctx, root_formula, body_vn, res_vid) { return true; }
                ctx.slice_e0_m[0] = i128_from_i64(-1);
                if vn_test_model_on_root(ctx, root_formula, body_vn, res_vid) { return true; }
                ctx.slice_e0_m[0] = i128_zero();
                ctx.slice_e1_m[0] = i128_zero();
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
                vn_build_var_cands(ctx.lo_cur[v0], ctx.hi_cur[v0], ctx.vars[v0].is_bool, ctx.vars[v0].is_slice_l, ctx.vars[v0].is_float, c0);
                vn_build_var_cands(ctx.lo_cur[v1], ctx.hi_cur[v1], ctx.vars[v1].is_bool, ctx.vars[v1].is_slice_l, ctx.vars[v1].is_float, c1);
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
    if n.kind == VN_ITE {
        let rc = vn_find_ite(ctx, n.a);
        if rc != NO_ID { return rc; }
        return n.a;
    }
    if n.kind == VN_INT || n.kind == VN_BOOL || n.kind == VN_VAR || n.kind == VN_QVAR ||
       n.kind == VN_ARR { return NO_ID; }
    if n.kind == VN_FORALL || n.kind == VN_EXISTS {
        let r0 = vn_find_ite(ctx, n.a);
        if r0 != NO_ID { return r0; }
        return vn_find_ite(ctx, n.b);
    }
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

// Replace every `VN_ITE(cond, t, e)` where `cond` matches `target_cond` (or its complement).
recursive fn vn_elim_ite(ctx: VnCtx&, nid: u32, target_cond: u32, pick_then: bool) -> u32 {
    if nid == NO_ID { return NO_ID; }
    let n = ctx.nodes[nid as i64];
    if n.kind == VN_ITE {
        if vn_lit_same(ctx, n.a, target_cond) {
            return vn_elim_ite(ctx, if pick_then { n.b } else { n.c }, target_cond, pick_then);
        }
        if vn_lit_compl(ctx, n.a, target_cond) {
            return vn_elim_ite(ctx, if pick_then { n.c } else { n.b }, target_cond, pick_then);
        }
    }
    if n.kind == VN_INT || n.kind == VN_BOOL || n.kind == VN_VAR || n.kind == VN_QVAR ||
       n.kind == VN_ARR { return nid; }
    if n.kind == VN_FORALL || n.kind == VN_EXISTS {
        let na = vn_elim_ite(ctx, n.a, target_cond, pick_then);
        let nb = vn_elim_ite(ctx, n.b, target_cond, pick_then);
        if na == n.a && nb == n.b { return nid; }
        return vn_new(ctx, VnNode { kind: n.kind, a: na, b: nb, c: n.c, aux: n.aux });
    }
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

recursive fn vn_is_bool_node(ctx: const VnCtx&, nid: u32) -> bool {
    if nid == NO_ID || nid >= ctx.nodes.len { return false; }
    let n = ctx.nodes[nid as i64];
    if n.kind == VN_BOOL || n.kind == VN_NOT || n.kind == VN_AND || n.kind == VN_OR ||
       n.kind == VN_EQ || n.kind == VN_NEQ || n.kind == VN_LT || n.kind == VN_LTEQ ||
       n.kind == VN_GT || n.kind == VN_GTEQ || n.kind == VN_FORALL || n.kind == VN_EXISTS { return true; }
    if n.kind == VN_VAR && n.a < ctx.vars.len { return ctx.vars[n.a as i64].is_bool; }
    if n.kind == VN_SELECT { return n.aux == -2; }
    if n.kind == VN_ITE { return vn_is_bool_node(ctx, n.b) || vn_is_bool_node(ctx, n.c); }
    return false;
}

fn vn_atom_same(ctx: const VnCtx&, a: u32, b: u32) -> bool {
    if a == b { return true; }
    if a == NO_ID || b == NO_ID || a >= ctx.nodes.len || b >= ctx.nodes.len { return false; }
    let na = ctx.nodes[a as i64];
    let nb = ctx.nodes[b as i64];
    if na.kind != nb.kind { return false; }
    if na.kind == VN_VAR { return na.a == nb.a; }
    if na.kind == VN_INT { return na.aux == nb.aux && i128_eq(na.val, nb.val); }
    if na.kind == VN_BOOL { return na.aux == nb.aux; }
    return false;
}

recursive fn vn_lit_same(ctx: const VnCtx&, a: u32, b: u32) -> bool {
    if a == b { return true; }
    if a == NO_ID || b == NO_ID || a >= ctx.nodes.len || b >= ctx.nodes.len { return false; }
    let na = ctx.nodes[a as i64];
    let nb = ctx.nodes[b as i64];
    if na.kind != nb.kind { return false; }
    if na.kind == VN_EQ || na.kind == VN_NEQ || na.kind == VN_LT || na.kind == VN_LTEQ || na.kind == VN_GT || na.kind == VN_GTEQ {
        return vn_atom_same(ctx, na.a, nb.a) && vn_atom_same(ctx, na.b, nb.b);
    }
    if na.kind == VN_NOT { return vn_lit_same(ctx, na.a, nb.a); }
    return false;
}

fn vn_lit_compl(ctx: const VnCtx&, a: u32, b: u32) -> bool {
    if a == NO_ID || b == NO_ID || a >= ctx.nodes.len || b >= ctx.nodes.len { return false; }
    let na = ctx.nodes[a as i64];
    let nb = ctx.nodes[b as i64];
    if na.kind == VN_NOT && vn_lit_same(ctx, na.a, b) { return true; }
    if nb.kind == VN_NOT && vn_lit_same(ctx, nb.a, a) { return true; }
    if vn_atom_same(ctx, na.a, nb.a) && vn_atom_same(ctx, na.b, nb.b) {
        if (na.kind == VN_EQ && nb.kind == VN_NEQ) || (na.kind == VN_NEQ && nb.kind == VN_EQ) { return true; }
        if (na.kind == VN_LT && nb.kind == VN_GTEQ) || (na.kind == VN_GTEQ && nb.kind == VN_LT) { return true; }
        if (na.kind == VN_GT && nb.kind == VN_LTEQ) || (na.kind == VN_LTEQ && nb.kind == VN_GT) { return true; }
    }
    return false;
}

// Sound prefix-UNSAT pruning: if atomic literals in `cube_lits[0..cur]` are already UNSAT,
// any conjunction extending them is guaranteed UNSAT without splitting downstream OR/De Morgan trees.
fn vn_check_prefix_unsat(ctx: VnCtx&, cur: i64) -> bool {
    if cur <= 0 || cur >= ctx.cube_lits.len { return false; }
    var tail: u32[>..] = [];
    var ti = cur;
    while ti < ctx.cube_lits.len {
        tail.push(ctx.cube_lits[ti]);
        ti += 1;
    }
    ctx.cube_lits.pop_n(ctx.cube_lits.len - cur);
    let saved_vars = ctx.vars.len;
    ctx.lo_cur.clear();
    ctx.hi_cur.clear();
    var v: i64 = 0;
    while v < ctx.vars.len {
        ctx.lo_cur.push(ctx.vars[v].lo);
        ctx.hi_cur.push(ctx.vars[v].hi);
        v += 1;
    }
    let is_u = vn_cube_check_unsat_core(ctx, ctx.vars.len);
    ctx.vars.pop_n(ctx.vars.len - saved_vars);
    var ri: i64 = 0;
    while ri < tail.len {
        ctx.cube_lits.push(tail[ri]);
        ri += 1;
    }
    return is_u;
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

        // 0. Short-circuit constant booleans without burning a cube!
        if n.kind == VN_BOOL {
            if n.aux == 0 { return VN_RES_UNSAT; }
            cur += 1;
            continue;
        }

        // 1. Flatten conjunctions `a && b` before splitting ITEs so assumptions propagate first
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

        // 2. Push `VN_NOT` inward over `VN_NOT`/`VN_OR` (conjunction-only, 0 splits) before ITEs
        if n.kind == VN_NOT {
            let sn0 = ctx.nodes[n.a as i64];
            if sn0.kind == VN_NOT {
                let saved_l = ctx.cube_lits.len;
                let saved_q = ctx.cube_quants.len;
                ctx.cube_lits[cur] = sn0.a;
                let r = vn_explore_cubes(ctx, cur, root_formula, body_vn, res_vid, base_vars);
                ctx.cube_lits.pop_n(ctx.cube_lits.len - saved_l);
                ctx.cube_quants.pop_n(ctx.cube_quants.len - saved_q);
                ctx.cube_qneg.pop_n(ctx.cube_qneg.len - saved_q);
                ctx.cube_lits[cur] = lit;
                return r;
            }
            if sn0.kind == VN_OR {
                let saved_l = ctx.cube_lits.len;
                let saved_q = ctx.cube_quants.len;
                ctx.cube_lits[cur] = vn_mk_un(ctx, VN_NOT, sn0.b);
                ctx.cube_lits.push(vn_mk_un(ctx, VN_NOT, sn0.a));
                let r = vn_explore_cubes(ctx, cur, root_formula, body_vn, res_vid, base_vars);
                ctx.cube_lits.pop_n(ctx.cube_lits.len - saved_l);
                ctx.cube_quants.pop_n(ctx.cube_quants.len - saved_q);
                ctx.cube_qneg.pop_n(ctx.cube_qneg.len - saved_q);
                ctx.cube_lits[cur] = lit;
                return r;
            }
        }

        // 3. Split any `VN_ITE` inside this literal BEFORE `VN_OR` so disjuncts share ITE splits!
        let ite_c = vn_find_ite(ctx, lit);
        if ite_c != NO_ID {
            var know_t = false;
            var know_f = false;
            var kj: i64 = 0;
            while kj < ctx.cube_lits.len {
                if kj != cur {
                    let kl = ctx.cube_lits[kj];
                    if vn_lit_same(ctx, kl, ite_c) { know_t = true; break; }
                    if vn_lit_compl(ctx, kl, ite_c) { know_f = true; break; }
                }
                kj += 1;
            }
            let saved_l = ctx.cube_lits.len;
            let saved_q = ctx.cube_quants.len;
            if know_t {
                ctx.cube_lits[cur] = vn_elim_ite(ctx, lit, ite_c, true);
                let rt = vn_explore_cubes(ctx, cur, root_formula, body_vn, res_vid, base_vars);
                ctx.cube_lits.pop_n(ctx.cube_lits.len - saved_l);
                ctx.cube_quants.pop_n(ctx.cube_quants.len - saved_q);
                ctx.cube_qneg.pop_n(ctx.cube_qneg.len - saved_q);
                ctx.cube_lits[cur] = lit;
                return rt;
            }
            if know_f {
                ctx.cube_lits[cur] = vn_elim_ite(ctx, lit, ite_c, false);
                let rf = vn_explore_cubes(ctx, cur, root_formula, body_vn, res_vid, base_vars);
                ctx.cube_lits.pop_n(ctx.cube_lits.len - saved_l);
                ctx.cube_quants.pop_n(ctx.cube_quants.len - saved_q);
                ctx.cube_qneg.pop_n(ctx.cube_qneg.len - saved_q);
                ctx.cube_lits[cur] = lit;
                return rf;
            }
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

        // 4. Split disjunctions `a || b`
        if n.kind == VN_OR {
            if vn_check_prefix_unsat(ctx, cur) { return VN_RES_UNSAT; }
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

        // 5. Push `VN_NOT` inward (De Morgan, flipped comparisons, negated quantifiers)
        if n.kind == VN_NOT {
            let sn = ctx.nodes[n.a as i64];
            if sn.kind == VN_AND {
                if vn_check_prefix_unsat(ctx, cur) { return VN_RES_UNSAT; }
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
                        lo:       I128 { neg: true, hi: 0, lo: 0x8000000000000000 },
                        hi:       I128 { neg: false, hi: 0, lo: 0xFFFFFFFFFFFFFFFF },
                        param_pi: -1,
                    });
                    let p_sk = vn_subst_qvar(ctx, sn.c, sn.aux, sk);
                    if sn.a != NO_ID && sn.b != NO_ID {
                        let c_lo = vn_mk_bin(ctx, VN_LTEQ, sn.a, sk);
                        let c_hi = vn_mk_bin(ctx, VN_LT, sk, sn.b);
                        ctx.cube_lits[cur] = c_lo;
                        ctx.cube_lits.push(c_hi);
                        ctx.cube_lits.push(vn_mk_un(ctx, VN_NOT, p_sk));
                    } else {
                        ctx.cube_lits[cur] = vn_mk_un(ctx, VN_NOT, p_sk);
                    }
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
                lo:       I128 { neg: true, hi: 0, lo: 0x8000000000000000 },
                hi:       I128 { neg: false, hi: 0, lo: 0xFFFFFFFFFFFFFFFF },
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

        // 5b. Split boolean biconditional `a == b` and boolean XOR `a != b`!
        if (n.kind == VN_EQ || n.kind == VN_NEQ) && (vn_is_bool_node(ctx, n.a) || vn_is_bool_node(ctx, n.b)) {
            let saved_l = ctx.cube_lits.len;
            let saved_q = ctx.cube_quants.len;
            let rhs_t = if n.kind == VN_EQ { n.b } else { vn_mk_un(ctx, VN_NOT, n.b) };
            let rhs_f = if n.kind == VN_EQ { vn_mk_un(ctx, VN_NOT, n.b) } else { n.b };
            ctx.cube_lits[cur] = n.a;
            ctx.cube_lits.push(rhs_t);
            let r1 = vn_explore_cubes(ctx, cur, root_formula, body_vn, res_vid, base_vars);
            ctx.cube_lits.pop_n(ctx.cube_lits.len - saved_l);
            ctx.cube_quants.pop_n(ctx.cube_quants.len - saved_q);
            ctx.cube_qneg.pop_n(ctx.cube_qneg.len - saved_q);
            ctx.cube_lits[cur] = lit;
            if r1 == VN_RES_SAT { return VN_RES_SAT; }
            ctx.cube_lits[cur] = vn_mk_un(ctx, VN_NOT, n.a);
            ctx.cube_lits.push(rhs_f);
            let r2 = vn_explore_cubes(ctx, cur, root_formula, body_vn, res_vid, base_vars);
            ctx.cube_lits.pop_n(ctx.cube_lits.len - saved_l);
            ctx.cube_quants.pop_n(ctx.cube_quants.len - saved_q);
            ctx.cube_qneg.pop_n(ctx.cube_qneg.len - saved_q);
            ctx.cube_lits[cur] = lit;
            if r2 == VN_RES_SAT { return VN_RES_SAT; }
            if r1 == VN_RES_UNSAT && r2 == VN_RES_UNSAT { return VN_RES_UNSAT; }
            return VN_RES_UNKNOWN;
        }

        // 6. Split `a != b` into `(a < b) || (a > b)` as leaf fallback if needed.
        cur += 1;
    }

    // Leaf conjunctive cube! Solve via Algebra + Interval + Fourier-Motzkin + Quantifiers.
    ctx.cubes_used += 1;
    ctx.total_cubes += 1;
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

    // Leaf fallback: split the first integer `a != b` into `(a < b) || (a > b)` so
    // Fourier-Motzkin closes linear equality transitivity (`x == y && y == z && x != z`) and `r % 2 != 0`!
    if ctx.cubes_used < 192 {
        var ni_q: i64 = 0;
        while ni_q < ctx.cube_lits.len {
            let qlit = ctx.cube_lits[ni_q];
            let qn_neq = ctx.nodes[qlit as i64];
            if qn_neq.kind == VN_NEQ && !vn_is_bool_node(ctx, qn_neq.a) && !vn_is_bool_node(ctx, qn_neq.b) {
                ctx.vars.pop_n(ctx.vars.len - saved_vars);
                let saved_lq = ctx.cube_lits.len;
                let saved_qq = ctx.cube_quants.len;
                ctx.cube_lits[ni_q] = vn_mk_bin(ctx, VN_LT, qn_neq.a, qn_neq.b);
                let rl = vn_explore_cubes(ctx, ctx.cube_lits.len, root_formula, body_vn, res_vid, base_vars);
                ctx.cube_lits.pop_n(ctx.cube_lits.len - saved_lq);
                ctx.cube_quants.pop_n(ctx.cube_quants.len - saved_qq);
                ctx.cube_qneg.pop_n(ctx.cube_qneg.len - saved_qq);
                ctx.cube_lits[ni_q] = qlit;
                if rl == VN_RES_SAT { return VN_RES_SAT; }
                ctx.cube_lits[ni_q] = vn_mk_bin(ctx, VN_GT, qn_neq.a, qn_neq.b);
                let rg = vn_explore_cubes(ctx, ctx.cube_lits.len, root_formula, body_vn, res_vid, base_vars);
                ctx.cube_lits.pop_n(ctx.cube_lits.len - saved_lq);
                ctx.cube_quants.pop_n(ctx.cube_quants.len - saved_qq);
                ctx.cube_qneg.pop_n(ctx.cube_qneg.len - saved_qq);
                ctx.cube_lits[ni_q] = qlit;
                if rg == VN_RES_SAT { return VN_RES_SAT; }
                if rl == VN_RES_UNSAT && rg == VN_RES_UNSAT { return VN_RES_UNSAT; }
                return VN_RES_UNKNOWN;
            }
            ni_q += 1;
        }
    }

    // Try quantifier E-matching instantiation (including 2-variable nested quantifiers & compound bodies!)
    let saved_l2 = ctx.cube_lits.len;
    let saved_q2 = ctx.cube_quants.len;
    if vn_cube_instantiate_quants(ctx, base_vars) {
        if vn_cube_check_unsat_core(ctx, ctx.vars.len) {
            ctx.cube_lits.pop_n(ctx.cube_lits.len - saved_l2);
            ctx.cube_quants.pop_n(ctx.cube_quants.len - saved_q2);
            ctx.cube_qneg.pop_n(ctx.cube_qneg.len - saved_q2);
            ctx.vars.pop_n(ctx.vars.len - saved_vars);
            return VN_RES_UNSAT;
        }
        // If newly instantiated literals contain disjunctive/implication/ITE connectives, split them in explore_cubes!
        var has_compound = false;
        var ci_inst = saved_l2;
        while ci_inst < ctx.cube_lits.len {
            let ck_i = ctx.nodes[ctx.cube_lits[ci_inst] as i64].kind;
            if ck_i == VN_OR || ck_i == VN_ITE || ck_i == VN_NOT ||
               ck_i == VN_EXISTS || vn_find_ite(ctx, ctx.cube_lits[ci_inst]) != NO_ID {
                has_compound = true;
                break;
            }
            ci_inst += 1;
        }
        if has_compound && ctx.cubes_used < 180 {
            ctx.vars.pop_n(ctx.vars.len - saved_vars);
            let r_inst = vn_explore_cubes(ctx, saved_l2, root_formula, body_vn, res_vid, base_vars);
            ctx.cube_lits.pop_n(ctx.cube_lits.len - saved_l2);
            ctx.cube_quants.pop_n(ctx.cube_quants.len - saved_q2);
            ctx.cube_qneg.pop_n(ctx.cube_qneg.len - saved_q2);
            if r_inst == VN_RES_UNSAT || r_inst == VN_RES_SAT { return r_inst; }
            // Restore lo_cur / hi_cur if unknown
            ctx.lo_cur.clear();
            ctx.hi_cur.clear();
            var vr_i: i64 = 0;
            while vr_i < ctx.vars.len { ctx.lo_cur.push(ctx.vars[vr_i].lo); ctx.hi_cur.push(ctx.vars[vr_i].hi); vr_i += 1; }
        } else {
            ctx.cube_lits.pop_n(ctx.cube_lits.len - saved_l2);
            // Keep any newly produced nested inner quantifiers only for the boundary-split step below!
        }
    }

    // V22 (S-032): Piecewise & nested quantifier boundary split!
    // If a universal quantifier `forall k in a..b. P(k)` has a ground index `t` straddling `a` or `b`
    // (e.g. `sk < lo` vs `sk >= lo` for binary-search exit, or `mid < sk + 1` vs `mid >= sk + 1` for
    // 2-variable sortedness), split into two sub-cubes via `vn_explore_cubes`!
    if ctx.cube_quants.len > 0 && ctx.cubes_used < 48 {
        var split_t = NO_ID;
        var split_b = NO_ID;
        {
            var cands_b: u32[>..] = [];
            var li_b:    i64      = 0;
            while li_b < ctx.cube_lits.len && cands_b.len < 8 {
                vn_collect_select_idxs(ctx, ctx.cube_lits[li_b], cands_b);
                li_b += 1;
            }
            var qi_s: i64 = 0;
            while qi_s < ctx.cube_quants.len && split_t == NO_ID {
                let qn_s = ctx.nodes[ctx.cube_quants[qi_s] as i64];
                let is_neg_s = ctx.cube_qneg[qi_s] != 0;
                let is_univ_s = (qn_s.kind == VN_FORALL && !is_neg_s) || (qn_s.kind == VN_EXISTS && is_neg_s);
                if is_univ_s && qn_s.a != NO_ID && qn_s.b != NO_ID {
                    var ci_s: i64 = 0;
                    while ci_s < cands_b.len && split_t == NO_ID {
                        let t = cands_b[ci_s];
                        let nv_s = ctx.vars.len;
                        let ge_a = vn_cube_entails_le(ctx, nv_s, qn_s.a, t, false);
                        let lt_b = vn_cube_entails_le(ctx, nv_s, t, qn_s.b, true);
                        if ge_a && !lt_b && !vn_cube_entails_le(ctx, nv_s, qn_s.b, t, false) {
                            split_t = t;
                            split_b = qn_s.b;
                        } else if lt_b && !ge_a && !vn_cube_entails_le(ctx, nv_s, t, qn_s.a, true) {
                            split_t = t;
                            split_b = qn_s.a;
                        }
                        ci_s += 1;
                    }
                }
                qi_s += 1;
            }
        }
        if split_t != NO_ID {
            ctx.vars.pop_n(ctx.vars.len - saved_vars);
            let sl_p = ctx.cube_lits.len;
            let sq_p = ctx.cube_quants.len;
            ctx.cube_lits.push(vn_mk_bin(ctx, VN_LT, split_t, split_b));
            let r_lt = vn_explore_cubes(ctx, sl_p, root_formula, body_vn, res_vid, base_vars);
            ctx.cube_lits.pop_n(ctx.cube_lits.len - sl_p);
            ctx.cube_quants.pop_n(ctx.cube_quants.len - sq_p);
            ctx.cube_qneg.pop_n(ctx.cube_qneg.len - sq_p);
            if r_lt == VN_RES_SAT {
                ctx.cube_quants.pop_n(ctx.cube_quants.len - saved_q2);
                ctx.cube_qneg.pop_n(ctx.cube_qneg.len - saved_q2);
                return VN_RES_SAT;
            }
            if r_lt == VN_RES_UNSAT {
                ctx.cube_lits.push(vn_mk_bin(ctx, VN_GTEQ, split_t, split_b));
                let r_ge = vn_explore_cubes(ctx, sl_p, root_formula, body_vn, res_vid, base_vars);
                ctx.cube_lits.pop_n(ctx.cube_lits.len - sl_p);
                ctx.cube_quants.pop_n(ctx.cube_quants.len - sq_p);
                ctx.cube_qneg.pop_n(ctx.cube_qneg.len - sq_p);
                ctx.cube_quants.pop_n(ctx.cube_quants.len - saved_q2);
                ctx.cube_qneg.pop_n(ctx.cube_qneg.len - saved_q2);
                if r_ge == VN_RES_UNSAT || r_ge == VN_RES_SAT { return r_ge; }
                return VN_RES_UNKNOWN;
            }
            ctx.cube_quants.pop_n(ctx.cube_quants.len - saved_q2);
            ctx.cube_qneg.pop_n(ctx.cube_qneg.len - saved_q2);
            return VN_RES_UNKNOWN;
        }
    }
    if ctx.cube_quants.len > saved_q2 {
        ctx.cube_quants.pop_n(ctx.cube_quants.len - saved_q2);
        ctx.cube_qneg.pop_n(ctx.cube_qneg.len - saved_q2);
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
    return vn_verify_ensure_clause_ex(fn_id, sp_id, c, no_mutant, 0, detail_out, cex_vals_nul_out);
}

fn vn_verify_ensure_clause_ex(fn_id: u32, sp_id: u32, c: AstContract,
                              no_mutant: bool, bmc_unwind: i64,
                              detail_out: u8[>..]&, cex_vals_nul_out: u8[>..]&) -> u8 {
    detail_out.clear();
    cex_vals_nul_out.clear();

    let f = g_ast_fns[fn_id as i64];
    let sp = g_tc_specs[sp_id as i64];
    if sp.body == NO_ID || sp.rets_len > 8 {
        detail_out.append("native prover supports 0 to 8 return values");
        return 3; // VSMT_UNKNOWN
    }
    let has_ret = sp.rets_len >= 1;
    let is_tuple_ret = sp.rets_len >= 2;
    var rt:          u32  = NO_ID;
    var rtk:         u8   = 0;
    var ret_st_id:   u32  = NO_ID;
    var is_st_ret:   bool = false;
    var ret_en_id:   u32  = NO_ID;
    var is_en_ret:   bool = false;
    var is_adt_ret:  bool = false;
    var is_opt_ret:  bool = false;
    var ret_opt_sub: u32  = NO_ID;
    if has_ret && !is_tuple_ret {
        rt = g_tc_type_ids[sp.rets_off as i64];
        rtk = g_ast_types[rt as i64].kind;
        let ok_rst, rst_id = vn_is_scalar_struct(rt);
        let ok_ren, ren_id = vn_is_fieldless_enum(rt);
        let ok_radt, radt_en = vn_is_scalar_adt_enum(rt);
        let ok_ropt, ropt_sub = vn_is_opt_ref(rt);
        if ok_rst {
            is_st_ret = true;
            ret_st_id = rst_id;
        } else if ok_radt {
            is_adt_ret = true;
            ret_en_id = radt_en;
        } else if ok_ren {
            is_en_ret = true;
            ret_en_id = ren_id;
        } else if ok_ropt {
            is_opt_ret = true;
            ret_opt_sub = ropt_sub;
        } else if rtk != TY_INT && rtk != TY_BOOL && rtk != TY_FLT && rtk != TY_SPEC_SEQ && rtk != TY_SPEC_MAP {
            detail_out.append("native prover supports integer, float, bool, enum, optional, Seq/Map, and scalar-struct return types");
            return 3;
        }
    }

    var ctx = VnCtx {
        fn_id:   fn_id, sp_id: sp_id, root_fn_id: fn_id, root_sp_id: sp_id, active_enum_id: ret_en_id,
        in_spec: true, ok: true, ens_expr_nid: c.expr, bmc_unwind: bmc_unwind,
    };
    var has_slice = false;
    var has_struct_param = false;
    var pi: u32 = 0;
    while pi < sp.params_len {
        let pv = g_tc_var_ids[(sp.params_off + pi) as i64];
        let raw_pt = g_tc_vars[pv as i64].type_id;
        let ok_popt, popt_sub = vn_is_opt_ref(raw_pt);
        let is_ref_p = g_ast_types[raw_pt as i64].kind == TY_REF;
        let is_mut_ref = is_ref_p && (g_ast_types[raw_pt as i64].flags & TYF_CONST) == 0;
        let pt = vn_unwrap_ref(raw_pt);
        let ptk = g_ast_types[pt as i64].kind;
        let ok_pst, pst_id = vn_is_scalar_struct(pt);
        let ok_pen, pen_id = vn_is_fieldless_enum(pt);
        let ok_padt, padt_en = vn_is_scalar_adt_enum(pt);
        if ok_popt {
            has_struct_param = true;
            let vn_o = vn_mk_fresh_ty_val_pi(ctx, raw_pt, pi as i32);
            if vn_o == NO_ID { detail_out.append("unsupported optional parameter storage"); return 3; }
            ctx.param_vns.push(vn_o);
            ctx.param_slens.push(NO_ID);
            ctx.param_arr0.push(NO_ID);
            ctx.param_est.push(IS_I64);
            ctx.param_ety.push(NO_ID);
            ctx.param_parent.push(-1);
            ctx.param_boff.push(NO_ID);
            ctx.param_caps.push(0);
            ctx.param_spis.push(-1);
            if is_mut_ref { ctx.binds.push(VnAstBind { vid: pv, vn_id: vn_o }); }
            let ok_ost, ost_id = vn_is_scalar_struct(popt_sub);
            if ok_ost && g_ast_structs[ost_id as i64].invs_len > 0 {
                let ost = g_ast_structs[ost_id as i64];
                let o_sv = ctx.svals[ctx.nodes[vn_o as i64].a as i64];
                let o_some = ctx.sval_fields[o_sv.f_off as i64];
                let o_val = ctx.sval_fields[(o_sv.f_off + 1) as i64];
                let saved_siv = ctx.struct_inv_sval;
                ctx.struct_inv_sval = ctx.nodes[o_val as i64].a as i32;
                var ici_o: u32 = 0;
                while ici_o < ost.invs_len {
                    let ic_vn = vn_tr_expr(ctx, g_ast_contracts[(ost.invs_off + ici_o) as i64].expr);
                    if ic_vn == NO_ID || !ctx.ok {
                        ctx.struct_inv_sval = saved_siv;
                        detail_out.append("cannot translate optional struct invariant");
                        return 3;
                    }
                    ctx.req_nodes.push(vn_mk_bin(ctx, VN_OR, vn_mk_un(ctx, VN_NOT, o_some), ic_vn));
                    ici_o += 1;
                }
                ctx.struct_inv_sval = saved_siv;
            }
        } else if ptk == TY_INT {
            let ok_b, lo, hi = vn_storage_bounds(g_ast_types[pt as i64].storage);
            if !ok_b { detail_out.append("unsupported integer parameter storage"); return 3; }
            let vn_p = vn_add_var(ctx, VnVarInfo { lo: lo, hi: hi, param_pi: pi as i32 });
            ctx.param_vns.push(vn_p);
            ctx.param_slens.push(NO_ID);
            ctx.param_arr0.push(NO_ID);
            ctx.param_est.push(IS_I64);
            ctx.param_ety.push(NO_ID);
            ctx.param_parent.push(-1);
            ctx.param_boff.push(NO_ID);
            ctx.param_caps.push(0);
            ctx.param_spis.push(-1);
            if is_mut_ref { ctx.binds.push(VnAstBind { vid: pv, vn_id: vn_p }); }
        } else if ptk == TY_FLT {
            let pname = ast_str(g_ast_params[(f.params_off + pi) as i64].name);
            if !vn_fn_bounds_flt_param(fn_id, pname) {
                detail_out.append("float parameter requires explicit finite bounds in requires");
                return 3;
            }
            ctx.has_float = true;
            let fb = vn_flt_max_box();
            let vn_p = vn_add_var(ctx, VnVarInfo { lo: i128_neg(fb), hi: fb, is_float: true, param_pi: pi as i32 });
            ctx.param_vns.push(vn_p);
            ctx.param_slens.push(NO_ID);
            ctx.param_arr0.push(NO_ID);
            ctx.param_est.push(IS_I64);
            ctx.param_ety.push(NO_ID);
            ctx.param_parent.push(-1);
            ctx.param_boff.push(NO_ID);
            ctx.param_caps.push(0);
            ctx.param_spis.push(-1);
            if is_mut_ref { ctx.binds.push(VnAstBind { vid: pv, vn_id: vn_p }); }
        } else if ptk == TY_SPEC_SEQ {
            has_struct_param = true;
            let s_arr = vn_new(ctx, VnNode { kind: VN_ARR, a: 0x30010000 + pi, b: 0 });
            let s_len = vn_add_var(ctx, VnVarInfo { lo: i128_zero(), hi: i128_from_i64(9223372036854775807), param_pi: -1 });
            let vn_sq = vn_mk_seq_val(ctx, s_arr, s_len);
            ctx.param_vns.push(vn_sq);
            ctx.param_slens.push(NO_ID);
            ctx.param_arr0.push(NO_ID);
            ctx.param_est.push(IS_MATH_INT);
            ctx.param_ety.push(NO_ID);
            ctx.param_parent.push(-1);
            ctx.param_boff.push(NO_ID);
            ctx.param_caps.push(0);
            ctx.param_spis.push(-1);
        } else if ptk == TY_SPEC_MAP {
            has_struct_param = true;
            let m_dom = vn_new(ctx, VnNode { kind: VN_ARR, a: 0x30020000 + pi, b: 0 });
            let m_val = vn_new(ctx, VnNode { kind: VN_ARR, a: 0x30030000 + pi, b: 0 });
            let vn_mp = vn_mk_map_val(ctx, m_dom, m_val);
            ctx.param_vns.push(vn_mp);
            ctx.param_slens.push(NO_ID);
            ctx.param_arr0.push(NO_ID);
            ctx.param_est.push(IS_MATH_INT);
            ctx.param_ety.push(NO_ID);
            ctx.param_parent.push(-1);
            ctx.param_boff.push(NO_ID);
            ctx.param_caps.push(0);
            ctx.param_spis.push(-1);
        } else if ptk == TY_BOOL {
            let vn_p = vn_add_var(ctx, VnVarInfo { lo: i128_zero(), hi: i128_one(), is_bool: true, param_pi: pi as i32 });
            ctx.param_vns.push(vn_p);
            ctx.param_slens.push(NO_ID);
            ctx.param_arr0.push(NO_ID);
            ctx.param_est.push(IS_I64);
            ctx.param_ety.push(NO_ID);
            ctx.param_parent.push(-1);
            ctx.param_boff.push(NO_ID);
            ctx.param_caps.push(0);
            ctx.param_spis.push(-1);
            if is_mut_ref { ctx.binds.push(VnAstBind { vid: pv, vn_id: vn_p }); }
        } else if ok_pen {
            if ctx.active_enum_id == NO_ID { ctx.active_enum_id = pen_id; }
            let vn_p = vn_add_var(ctx, VnVarInfo {
                lo: i128_zero(), hi: i128_from_i64((g_ast_enums[pen_id as i64].vars_len as i64) - 1), param_pi: pi as i32,
            });
            ctx.param_vns.push(vn_p);
            ctx.param_slens.push(NO_ID);
            ctx.param_arr0.push(NO_ID);
            ctx.param_est.push(IS_I64);
            ctx.param_ety.push(NO_ID);
            ctx.param_parent.push(-1);
            ctx.param_boff.push(NO_ID);
            ctx.param_caps.push(0);
            ctx.param_spis.push(-1);
            if is_mut_ref { ctx.binds.push(VnAstBind { vid: pv, vn_id: vn_p }); }
        } else if ok_padt {
            has_struct_param = true;
            if ctx.active_enum_id == NO_ID { ctx.active_enum_id = padt_en; }
            let vn_a = vn_mk_fresh_adt(ctx, padt_en, pi as i32);
            if vn_a == NO_ID { detail_out.append("unsupported enum payload field storage"); return 3; }
            ctx.param_vns.push(vn_a);
            ctx.param_slens.push(NO_ID);
            ctx.param_arr0.push(NO_ID);
            ctx.param_est.push(IS_I64);
            ctx.param_ety.push(NO_ID);
            ctx.param_parent.push(-1);
            ctx.param_boff.push(NO_ID);
            ctx.param_caps.push(0);
            ctx.param_spis.push(-1);
            if is_mut_ref { ctx.binds.push(VnAstBind { vid: pv, vn_id: vn_a }); }
        } else if ok_pst {
            let pname_st = ast_str(g_ast_params[(f.params_off + pi) as i64].name);
            if !vn_struct_flt_fields_bounded(fn_id, pname_st, pst_id) {
                detail_out.append("float struct field requires explicit finite bounds in requires or struct invariant");
                return 3;
            }
            has_struct_param = true;
            let vn_s = vn_mk_fresh_struct(ctx, pst_id, pi as i32);
            if vn_s == NO_ID { detail_out.append("unsupported struct parameter field storage"); return 3; }
            ctx.param_vns.push(vn_s);
            ctx.param_slens.push(NO_ID);
            ctx.param_arr0.push(NO_ID);
            ctx.param_est.push(IS_I64);
            ctx.param_ety.push(NO_ID);
            ctx.param_parent.push(-1);
            ctx.param_boff.push(NO_ID);
            ctx.param_caps.push(0);
            ctx.param_spis.push(-1);
            if is_mut_ref { ctx.binds.push(VnAstBind { vid: pv, vn_id: vn_s }); }
            // Automatically inject every `struct invariant` clause (nested + outer) as a precondition!
            if !vn_emit_struct_invs(ctx, pst_id, vn_s, 0) {
                detail_out.append("cannot translate struct invariant: ");
                detail_out.append(ctx.fail_why[..]);
                return 3;
            }
        } else {
            let ok_arr, et, fixed_sz = vn_is_array_like(raw_pt);
            if ok_arr {
                has_slice = true;
                let cap_p = vn_arr_cap(raw_pt);
                let ok_fs_p, fs_p_id = vn_is_flat_scalar_struct(et);
                let est = if ok_fs_p { IS_I64 }
                          else if g_ast_types[et as i64].kind == TY_BOOL { -2 }
                          else { g_ast_types[et as i64].storage as i32 };
                let hi_l = if cap_p > 0 { cap_p } else { 9223372036854775807 };
                let vn_len = if fixed_sz > 0 {
                    vn_mk_int(ctx, i128_from_i64(fixed_sz))
                } else {
                    vn_add_var(ctx, VnVarInfo {
                        lo:         i128_zero(), hi: i128_from_i64(hi_l),
                        is_slice_l: true, slice_pi: pi as i32, param_pi: pi as i32,
                    })
                };
                let arr0 = vn_new(ctx, VnNode { kind: VN_ARR, a: pi, b: 0 });
                ctx.param_vns.push(NO_ID);
                ctx.param_slens.push(vn_len);
                ctx.param_arr0.push(arr0);
                ctx.param_est.push(est);
                ctx.param_ety.push(et);
                ctx.param_parent.push(-1);
                ctx.param_boff.push(NO_ID);
                ctx.param_caps.push(cap_p);
                ctx.param_spis.push(pi as i32);
                ctx.binds.push(VnAstBind { vid: VN_SYN_SLICE_BASE | pi, vn_id: arr0 });
                if ok_fs_p {
                    let st_p = g_ast_structs[fs_p_id as i64];
                    var fp_p: u32 = 0; var fi_p: u32 = 0;
                    while fi_p < st_p.fields_len && fp_p < 8 {
                        if !g_ast_fields[(st_p.fields_off + fi_p) as i64].is_pad {
                            let key_p = (pi << 4) | fp_p;
                            ctx.binds.push(VnAstBind { vid: VN_SYN_SOA_BASE | key_p, vn_id: vn_new(ctx, VnNode { kind: VN_ARR, a: 0x10000 | key_p, b: 0 }) });
                            fp_p += 1;
                        }
                        fi_p += 1;
                    }
                }
                if fixed_sz <= -2 {
                    ctx.binds.push(VnAstBind { vid: VN_SYN_LEN_BASE | pi, vn_id: vn_len });
                }
            } else {
                detail_out.append("native prover supports integer, bool, enum, scalar-struct, and slice/array parameters");
                return 3;
            }
        }
        pi += 1;
    }
    let n_param_vars = ctx.vars.len;

    // S-019: Fail closed if any mutated reference/slice/array param can alias another param without `requires distinct`.
    let alias_mbase = ctx.mod_scratch.len;
    ctx.in_spec = false;
    vn_collect_mods(ctx, sp.body, alias_mbase);
    ctx.in_spec = true;
    if !vn_check_param_aliasing(fn_id, sp_id, ctx.mod_scratch[alias_mbase..ctx.mod_scratch.len], VN_SYN_SLICE_BASE, detail_out) {
        ctx.mod_scratch.pop_n(ctx.mod_scratch.len - alias_mbase);
        return 3;
    }
    ctx.mod_scratch.pop_n(ctx.mod_scratch.len - alias_mbase);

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
    ctx.req_all_vn = req_all;

    // Translate function-level `decreases` measure (if any) for sound inductive recursion.
    if f.decreases != NO_ID {
        ctx.in_spec = true;
        let dec0 = vn_tr_expr(ctx, f.decreases);
        if dec0 == NO_ID || !ctx.ok {
            detail_out.append("cannot translate decreases: ");
            detail_out.append(ctx.fail_why[..]);
            return 3;
        }
        ctx.fn_dec_entry = dec0;
        ctx.loop_vcs.push(VnLoopVc {
            assump: NO_ID,
            goal:   vn_mk_bin(ctx, VN_GTEQ, dec0, vn_mk_int(ctx, i128_zero())),
            kind:   VN_LVC_TERM,
        });
    }

    // 2. Translate function body + path-sensitive overflow/bounds/call-requires/assert checks.
    ctx.in_spec = false;
    let ok_b, has_b, body_vn = vn_tr_block(ctx, sp.body, 0);
    if !ok_b || !ctx.ok || (has_ret && (!has_b || body_vn == NO_ID)) {
        detail_out.append(if ctx.fail_why.len > 0 { ctx.fail_why[..] } else { "cannot translate function body in native prover" });
        return 3;
    }

    // Create symbolic `k_result` variable (or flattened struct result) for single-return functions.
    var rlo = i128_zero(); var rhi = i128_one();
    var res_vid:    i64 = -1;
    var res_sv_idx: u32 = NO_ID;
    if has_ret {
        if is_tuple_ret {
            let res_tv = vn_mk_fresh_tuple_ret(ctx, fn_id, sp_id, sp.rets_len);
            if res_tv == NO_ID { detail_out.append("unsupported multi-return slot type"); return 3; }
            res_sv_idx = ctx.nodes[res_tv as i64].a;
            ctx.result_vn = res_tv;
        } else if is_opt_ret {
            let res_ov = vn_mk_fresh_ty_val(ctx, rt);
            if res_ov == NO_ID { detail_out.append("unsupported optional return type"); return 3; }
            res_sv_idx = ctx.nodes[res_ov as i64].a;
            ctx.result_vn = res_ov;
        } else if is_st_ret {
            let res_sv = vn_mk_fresh_struct(ctx, ret_st_id, -1);
            if res_sv == NO_ID { detail_out.append("unsupported struct return field storage"); return 3; }
            res_sv_idx = ctx.nodes[res_sv as i64].a;
            ctx.result_vn = res_sv;
        } else if is_adt_ret {
            let res_av = vn_mk_fresh_adt(ctx, ret_en_id, -1);
            if res_av == NO_ID { detail_out.append("unsupported enum return field storage"); return 3; }
            res_sv_idx = ctx.nodes[res_av as i64].a;
            ctx.result_vn = res_av;
        } else if rtk == TY_SPEC_SEQ || rtk == TY_SPEC_MAP {
            ctx.result_vn = body_vn;
        } else {
            if rtk == TY_INT {
                let ok_rb, rlo2, rhi2 = vn_storage_bounds(g_ast_types[rt as i64].storage);
                if ok_rb { rlo = rlo2; rhi = rhi2; }
            } else if rtk == TY_FLT {
                ctx.has_float = true;
                let fb = vn_flt_max_box();
                rlo = i128_neg(fb); rhi = fb;
            } else if is_en_ret {
                rlo = i128_zero();
                rhi = i128_from_i64((g_ast_enums[ret_en_id as i64].vars_len as i64) - 1);
            }
            res_vid = ctx.vars.len;
            let res_vn = vn_add_var(ctx, VnVarInfo { lo: rlo, hi: rhi, is_bool: rtk == TY_BOOL, is_float: rtk == TY_FLT });
            ctx.result_vn = res_vn;
        }
    }

    // Re-check struct invariants on post-body values of mutable `TY_REF` struct parameters.
    var rpi: u32 = 0;
    while rpi < sp.params_len {
        let rpv = g_tc_var_ids[(sp.params_off + rpi) as i64];
        let raw_rpt = g_tc_vars[rpv as i64].type_id;
        if raw_rpt != NO_ID && raw_rpt < g_ast_types.len && g_ast_types[raw_rpt as i64].kind == TY_REF {
            let rpt = vn_unwrap_ref(raw_rpt);
            let ok_rst_p, rst_p_id = vn_is_scalar_struct(rpt);
            if ok_rst_p {
                let post_sv = vn_lookup_var(ctx, rpv);
                if post_sv != NO_ID && post_sv < ctx.nodes.len && ctx.nodes[post_sv as i64].kind == VN_STRUCT {
                    if !vn_emit_struct_invs(ctx, rst_p_id, post_sv, 3) {
                        detail_out.append("cannot verify post-state struct invariant: ");
                        detail_out.append(ctx.fail_why[..]);
                        return 3;
                    }
                }
            }
        }
        rpi += 1;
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
    let is_comp_ret_l = is_st_ret || is_adt_ret || is_opt_ret || is_tuple_ret;
    var lvi: i64 = 0;
    while lvi < ctx.loop_vcs.len {
        let lvc = ctx.loop_vcs[lvi];
        var l_assump = req_all;
        if lvc.assump != NO_ID {
            l_assump = vn_mk_bin(ctx, VN_AND, l_assump, lvc.assump);
        }
        var l_goal = lvc.goal;
        if has_ret {
            if is_comp_ret_l && ctx.result_vn != NO_ID && body_vn != NO_ID {
                l_assump = vn_subst_comp(ctx, l_assump, ctx.result_vn, body_vn);
                l_goal = vn_subst_comp(ctx, l_goal, ctx.result_vn, body_vn);
            } else if !is_comp_ret_l {
                l_assump = vn_subst_var(ctx, l_assump, res_vid as u32, body_vn);
                l_goal = vn_subst_var(ctx, l_goal, res_vid as u32, body_vn);
            }
        }
        let l_formula = vn_mk_bin(ctx, VN_AND, l_assump, vn_mk_un(ctx, VN_NOT, l_goal));
        let l_res = vn_solve_formula(ctx, l_formula, NO_ID, -1, ctx.vars.len);
        if l_res != VN_RES_UNSAT {
            let lbl = if lvc.kind == VN_LVC_BASE { "loop invariant base case failed" }
                      else if lvc.kind == VN_LVC_STEP { "loop invariant preservation failed" }
                      else if lvc.kind == VN_LVC_TERM { "loop decreases termination failed" }
                      else if lvc.kind == VN_LVC_ASSERT { "assertion check failed" }
                      else if lvc.kind == VN_LVC_CALL_REQ { "callee requires precondition failed" }
                      else if lvc.kind == VN_LVC_EARLY_RET { "early return postcondition failed" }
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
                        } else if info.is_float {
                            vn_append_flt_scaled(detail_out, ctx.model_vals[vi_l]);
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
    let is_comp_ret = is_st_ret || is_adt_ret || is_opt_ret || is_tuple_ret || rtk == TY_SPEC_SEQ || rtk == TY_SPEC_MAP;
    var ens_sub = ens_vn;
    if has_ret {
        if is_comp_ret && ctx.result_vn != NO_ID && body_vn != NO_ID {
            ens_sub = vn_subst_comp(ctx, ens_vn, ctx.result_vn, body_vn);
            post_assump = vn_subst_comp(ctx, post_assump, ctx.result_vn, body_vn);
        } else if !is_comp_ret {
            ens_sub = vn_subst_var(ctx, ens_vn, res_vid as u32, body_vn);
            post_assump = vn_subst_var(ctx, post_assump, res_vid as u32, body_vn);
        }
    }
    let solve_body_vn = if is_comp_ret { NO_ID } else { body_vn };
    var p_res:     u8  = VN_RES_UNSAT;
    var sum_cubes: i64 = 0;
    // Check overflow/bounds obligations independently so multi-arm functions do not starve one shared cube budget.
    var oi: i64 = 0;
    while oi < ctx.ovf_checks.len {
        let neg_ovf = vn_mk_un(ctx, VN_NOT, ctx.ovf_checks[oi]);
        let ovf_f = vn_mk_bin(ctx, VN_AND, post_assump, neg_ovf);
        let o_res = vn_solve_formula(ctx, ovf_f, solve_body_vn, res_vid, ctx.vars.len);
        sum_cubes += ctx.total_cubes;
        if o_res == VN_RES_SAT { p_res = VN_RES_SAT; break; }
        if o_res != VN_RES_UNSAT { p_res = VN_RES_UNKNOWN; }
        oi += 1;
    }
    if p_res != VN_RES_SAT {
        let neg_ens = vn_mk_un(ctx, VN_NOT, ens_sub);
        let ens_f = vn_mk_bin(ctx, VN_AND, post_assump, neg_ens);
        let e_res = vn_solve_formula(ctx, ens_f, solve_body_vn, res_vid, ctx.vars.len);
        sum_cubes += ctx.total_cubes;
        if e_res == VN_RES_SAT { p_res = VN_RES_SAT; }
        else if e_res != VN_RES_UNSAT { p_res = VN_RES_UNKNOWN; }
    }
    g_vn_last_cubes = sum_cubes;
    g_vn_last_vars = ctx.vars.len;
    g_vn_last_fm_rows = if ctx.lin_rows.len > ctx.fm_rows_pk { ctx.lin_rows.len } else { ctx.fm_rows_pk };
    g_vn_last_quants = ctx.quant_insts;

    if p_res == VN_RES_SAT && ctx.model_valid {
        if ctx.used_houdini {
            detail_out.append("auto-synthesized loop invariant insufficient to prove postcondition (add explicit invariant or use --bmc)");
            return 3; // VSMT_UNKNOWN
        }
        detail_out.append("counterexample: ");
        var first = true;
        var all_scalar = !has_slice && !has_struct_param && !is_comp_ret && ctx.loop_vcs.len == 0 && has_ret;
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
                } else if info.is_float {
                    vn_append_flt_scaled(vtxt, ctx.model_vals[vi]);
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
            } else if rtk == TY_FLT {
                vn_append_flt_scaled(detail_out, ctx.model_vals[res_vid]);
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
            let ens_has_res = has_ret && vn_ast_mentions_result(c.expr);
            if ens_has_res && is_comp_ret && ctx.result_vn != NO_ID && body_vn != NO_ID && ctx.nodes[body_vn as i64].kind == VN_STRUCT {
                let mut_sv = if is_tuple_ret { vn_mk_fresh_tuple_ret(ctx, fn_id, sp_id, sp.rets_len) }
                             else if is_opt_ret { vn_mk_fresh_ty_val(ctx, rt) }
                             else if is_st_ret { vn_mk_fresh_struct(ctx, ret_st_id, -1) }
                             else { vn_mk_fresh_adt(ctx, ret_en_id, -1) };
                if mut_sv != NO_ID {
                    let ens_mut_s = vn_subst_comp(ctx, ens_vn, ctx.result_vn, mut_sv);
                    let neq_s = vn_comp_neq(ctx, mut_sv, body_vn);
                    let mut_f_s = vn_mk_bin(ctx, VN_AND, post_assump,
                                            vn_mk_bin(ctx, VN_AND, neq_s, vn_mk_un(ctx, VN_NOT, ens_mut_s)));
                    let m_res_s = vn_solve_formula(ctx, mut_f_s, NO_ID, -1, ctx.vars.len);
                    if m_res_s == VN_RES_UNSAT {
                        detail_out.append("tautological/unfalsifiable ensures (planted mutant survived — able-to-fail unsat)");
                        return 6; // VSMT_WEAK_SPEC
                    }
                    if m_res_s == VN_RES_SAT { mut_note.append(", mutant caught"); }
                    else { mut_note.append(", mutant inconclusive"); }
                }
            } else if ens_has_res {
                let mut_vid = ctx.vars.len;
                let mut_vn = vn_add_var(ctx, VnVarInfo { lo: rlo, hi: rhi, is_bool: rtk == TY_BOOL, is_float: rtk == TY_FLT });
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
                // Check if this is a pure mathematical void `proof fn` (no mutable ref/slice params)
                var has_mut_out = false;
                var bi_chk: i64 = 0;
                while bi_chk < ctx.binds.len {
                    if (ctx.binds[bi_chk].vid & 0xF0000000) == VN_SYN_SLICE_BASE ||
                       (ctx.binds[bi_chk].vid & 0xF0000000) == VN_SYN_SOA_BASE ||
                       (ctx.binds[bi_chk].vid & 0xF0000000) == VN_SYN_LEN_BASE {
                        has_mut_out = true;
                        break;
                    }
                    if ctx.binds[bi_chk].vid < g_tc_vars.len &&
                       g_ast_types[g_tc_vars[ctx.binds[bi_chk].vid as i64].type_id as i64].kind == TY_REF {
                        has_mut_out = true;
                        break;
                    }
                    bi_chk += 1;
                }
                if (f.flags2 & FNF2_PROOF) != 0 && !has_mut_out {
                    if vn_is_syntactic_tautology(c.expr) {
                        detail_out.append("tautological/unfalsifiable ensures on proof fn");
                        return 6; // VSMT_WEAK_SPEC
                    }
                    mut_note.append(", lemma theorem");
                } else {
                    // Void function mutant: replace all modified slices & mutable ref params with fresh unconstrained values!
                    var bi_m: i64 = 0;
                    while bi_m < ctx.binds.len {
                        if (ctx.binds[bi_m].vid & 0xF0000000) == VN_SYN_SLICE_BASE {
                            let spi_m = ctx.binds[bi_m].vid & 0x0FFFFFFF;
                            if spi_m < sp.params_len {
                                let ver_m = ctx.next_arr_ver;
                                ctx.next_arr_ver += 1;
                                ctx.binds[bi_m].vn_id = vn_new(ctx, VnNode { kind: VN_ARR, a: spi_m, b: ver_m });
                            }
                        } else if (ctx.binds[bi_m].vid & 0xF0000000) == VN_SYN_SOA_BASE {
                            let key_m = ctx.binds[bi_m].vid & 0x0FFFFFFF;
                            if (key_m >> 4) < sp.params_len {
                                let ver_m = ctx.next_arr_ver;
                                ctx.next_arr_ver += 1;
                                ctx.binds[bi_m].vn_id = vn_new(ctx, VnNode { kind: VN_ARR, a: 0x10000 | key_m, b: ver_m });
                            }
                        } else if (ctx.binds[bi_m].vid & 0xF0000000) == VN_SYN_LEN_BASE {
                            let spi_m = ctx.binds[bi_m].vid & 0x0FFFFFFF;
                            if spi_m < sp.params_len {
                                let fv_l = vn_mk_fresh_var_for_ast(ctx, ctx.binds[bi_m].vid);
                                if fv_l != NO_ID { ctx.binds[bi_m].vn_id = fv_l; }
                            }
                        } else if ctx.binds[bi_m].vid < g_tc_vars.len &&
                                  g_ast_types[g_tc_vars[ctx.binds[bi_m].vid as i64].type_id as i64].kind == TY_REF {
                            let fv_m = vn_mk_fresh_var_for_ast(ctx, ctx.binds[bi_m].vid);
                            if fv_m != NO_ID { ctx.binds[bi_m].vn_id = fv_m; }
                        }
                        bi_m += 1;
                    }
                    ctx.in_spec = true;
                    let ens_mut_v = vn_tr_expr(ctx, c.expr);
                    if ens_mut_v != NO_ID && ctx.ok {
                        let mut_f_v = vn_mk_bin(ctx, VN_AND, req_all, vn_mk_un(ctx, VN_NOT, ens_mut_v));
                        let m_res_v = vn_solve_formula(ctx, mut_f_v, NO_ID, -1, ctx.vars.len);
                        if m_res_v == VN_RES_UNSAT {
                            detail_out.append("tautological/unfalsifiable ensures (planted mutant survived — able-to-fail unsat)");
                            return 6; // VSMT_WEAK_SPEC
                        }
                        if m_res_v == VN_RES_SAT { mut_note.append(", mutant caught"); }
                        else { mut_note.append(", mutant inconclusive"); }
                    }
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

// Standalone overflow-freedom prover for `nowrap fn`: verifies ALL integer arithmetic
// (`+`, `-`, `*`, `/`, `%`, `<<`, unary `-`, casts) and loop/slice obligations never overflow.
fn vn_verify_nowrap_fn(fn_id: u32, sp_id: u32, detail_out: u8[>..]&) -> u8 {
    detail_out.clear();
    let f = g_ast_fns[fn_id as i64];
    let sp = g_tc_specs[sp_id as i64];
    if sp.body == NO_ID {
        detail_out.append("nowrap function has no body");
        return 3;
    }
    var ctx = VnCtx { fn_id: fn_id, sp_id: sp_id, root_fn_id: fn_id, root_sp_id: sp_id, in_spec: true, ok: true };
    var pi: u32 = 0;
    while pi < sp.params_len {
        let pv = g_tc_var_ids[(sp.params_off + pi) as i64];
        let raw_pt = g_tc_vars[pv as i64].type_id;
        let ok_popt, _ = vn_is_opt_ref(raw_pt);
        let is_mut_ref = g_ast_types[raw_pt as i64].kind == TY_REF && (g_ast_types[raw_pt as i64].flags & TYF_CONST) == 0;
        let pt = vn_unwrap_ref(raw_pt);
        let ptk = g_ast_types[pt as i64].kind;
        let ok_pst, pst_id = vn_is_scalar_struct(pt);
        let ok_pen, pen_id = vn_is_fieldless_enum(pt);
        let ok_padt, padt_en = vn_is_scalar_adt_enum(pt);
        if ok_popt {
            let vn_o = vn_mk_fresh_ty_val_pi(ctx, raw_pt, pi as i32);
            if vn_o == NO_ID { detail_out.append("unsupported optional parameter"); return 3; }
            ctx.param_vns.push(vn_o); ctx.param_slens.push(NO_ID); ctx.param_arr0.push(NO_ID);
            ctx.param_est.push(IS_I64); ctx.param_ety.push(NO_ID); ctx.param_parent.push(-1); ctx.param_boff.push(NO_ID); ctx.param_caps.push(0); ctx.param_spis.push(-1);
            if is_mut_ref { ctx.binds.push(VnAstBind { vid: pv, vn_id: vn_o }); }
        } else if ptk == TY_INT {
            let ok_b, lo, hi = vn_storage_bounds(g_ast_types[pt as i64].storage);
            if !ok_b { detail_out.append("unsupported integer parameter storage"); return 3; }
            let vn_p = vn_add_var(ctx, VnVarInfo { lo: lo, hi: hi, param_pi: pi as i32 });
            ctx.param_vns.push(vn_p); ctx.param_slens.push(NO_ID); ctx.param_arr0.push(NO_ID);
            ctx.param_est.push(IS_I64); ctx.param_ety.push(NO_ID); ctx.param_parent.push(-1); ctx.param_boff.push(NO_ID); ctx.param_caps.push(0); ctx.param_spis.push(-1);
            if is_mut_ref { ctx.binds.push(VnAstBind { vid: pv, vn_id: vn_p }); }
        } else if ptk == TY_FLT {
            let pname = ast_str(g_ast_params[(f.params_off + pi) as i64].name);
            if !vn_fn_bounds_flt_param(fn_id, pname) {
                detail_out.append("float parameter requires explicit finite bounds in requires");
                return 3;
            }
            ctx.has_float = true;
            let fb = vn_flt_max_box();
            let vn_p = vn_add_var(ctx, VnVarInfo { lo: i128_neg(fb), hi: fb, is_float: true, param_pi: pi as i32 });
            ctx.param_vns.push(vn_p); ctx.param_slens.push(NO_ID); ctx.param_arr0.push(NO_ID);
            ctx.param_est.push(IS_I64); ctx.param_ety.push(NO_ID); ctx.param_parent.push(-1); ctx.param_boff.push(NO_ID); ctx.param_caps.push(0); ctx.param_spis.push(-1);
            if is_mut_ref { ctx.binds.push(VnAstBind { vid: pv, vn_id: vn_p }); }
        } else if ptk == TY_BOOL {
            let vn_p = vn_add_var(ctx, VnVarInfo { lo: i128_zero(), hi: i128_one(), is_bool: true, param_pi: pi as i32 });
            ctx.param_vns.push(vn_p); ctx.param_slens.push(NO_ID); ctx.param_arr0.push(NO_ID);
            ctx.param_est.push(IS_I64); ctx.param_ety.push(NO_ID); ctx.param_parent.push(-1); ctx.param_boff.push(NO_ID); ctx.param_caps.push(0); ctx.param_spis.push(-1);
            if is_mut_ref { ctx.binds.push(VnAstBind { vid: pv, vn_id: vn_p }); }
        } else if ok_pen {
            let vn_p = vn_add_var(ctx, VnVarInfo {
                lo: i128_zero(), hi: i128_from_i64((g_ast_enums[pen_id as i64].vars_len as i64) - 1), param_pi: pi as i32,
            });
            ctx.param_vns.push(vn_p); ctx.param_slens.push(NO_ID); ctx.param_arr0.push(NO_ID);
            ctx.param_est.push(IS_I64); ctx.param_ety.push(NO_ID); ctx.param_parent.push(-1); ctx.param_boff.push(NO_ID); ctx.param_caps.push(0); ctx.param_spis.push(-1);
            if is_mut_ref { ctx.binds.push(VnAstBind { vid: pv, vn_id: vn_p }); }
        } else if ok_padt {
            let vn_a = vn_mk_fresh_adt(ctx, padt_en, pi as i32);
            if vn_a == NO_ID { detail_out.append("unsupported enum payload parameter"); return 3; }
            ctx.param_vns.push(vn_a); ctx.param_slens.push(NO_ID); ctx.param_arr0.push(NO_ID);
            ctx.param_est.push(IS_I64); ctx.param_ety.push(NO_ID); ctx.param_parent.push(-1); ctx.param_boff.push(NO_ID); ctx.param_caps.push(0); ctx.param_spis.push(-1);
            if is_mut_ref { ctx.binds.push(VnAstBind { vid: pv, vn_id: vn_a }); }
        } else if ok_pst {
            let vn_s = vn_mk_fresh_struct(ctx, pst_id, pi as i32);
            if vn_s == NO_ID { detail_out.append("unsupported struct parameter"); return 3; }
            ctx.param_vns.push(vn_s); ctx.param_slens.push(NO_ID); ctx.param_arr0.push(NO_ID);
            ctx.param_est.push(IS_I64); ctx.param_ety.push(NO_ID); ctx.param_parent.push(-1); ctx.param_boff.push(NO_ID); ctx.param_caps.push(0); ctx.param_spis.push(-1);
            if is_mut_ref { ctx.binds.push(VnAstBind { vid: pv, vn_id: vn_s }); }
            if !vn_emit_struct_invs(ctx, pst_id, vn_s, 0) {
                detail_out.append(ctx.fail_why[..]);
                return 3;
            }
        } else {
            let ok_arr, et, fixed_sz = vn_is_array_like(raw_pt);
            if ok_arr {
                let cap_p = vn_arr_cap(raw_pt);
                let ok_fs_p, fs_p_id = vn_is_flat_scalar_struct(et);
                let est = if ok_fs_p { IS_I64 } else if g_ast_types[et as i64].kind == TY_BOOL { -2 } else { g_ast_types[et as i64].storage as i32 };
                let hi_l = if cap_p > 0 { cap_p } else { 9223372036854775807 };
                let vn_len = if fixed_sz > 0 {
                    vn_mk_int(ctx, i128_from_i64(fixed_sz))
                } else {
                    vn_add_var(ctx, VnVarInfo {
                        lo:         i128_zero(), hi: i128_from_i64(hi_l),
                        is_slice_l: true, slice_pi: pi as i32, param_pi: pi as i32,
                    })
                };
                let arr0 = vn_new(ctx, VnNode { kind: VN_ARR, a: pi, b: 0 });
                ctx.param_vns.push(NO_ID); ctx.param_slens.push(vn_len); ctx.param_arr0.push(arr0);
                ctx.param_est.push(est); ctx.param_ety.push(et); ctx.param_parent.push(-1); ctx.param_boff.push(NO_ID); ctx.param_caps.push(cap_p); ctx.param_spis.push(pi as i32);
                ctx.binds.push(VnAstBind { vid: VN_SYN_SLICE_BASE | pi, vn_id: arr0 });
                if ok_fs_p {
                    let st_p = g_ast_structs[fs_p_id as i64];
                    var fp_p: u32 = 0; var fi_p: u32 = 0;
                    while fi_p < st_p.fields_len && fp_p < 8 {
                        if !g_ast_fields[(st_p.fields_off + fi_p) as i64].is_pad {
                            let key_p = (pi << 4) | fp_p;
                            ctx.binds.push(VnAstBind { vid: VN_SYN_SOA_BASE | key_p, vn_id: vn_new(ctx, VnNode { kind: VN_ARR, a: 0x10000 | key_p, b: 0 }) });
                            fp_p += 1;
                        }
                        fi_p += 1;
                    }
                }
                if fixed_sz <= -2 {
                    ctx.binds.push(VnAstBind { vid: VN_SYN_LEN_BASE | pi, vn_id: vn_len });
                }
            } else {
                detail_out.append("nowrap prover supports integer, bool, enum, struct, and slice/array parameters");
                return 3;
            }
        }
        pi += 1;
    }
    let n_param_vars = ctx.vars.len;
    let nw_mbase = ctx.mod_scratch.len;
    ctx.in_spec = false;
    vn_collect_mods(ctx, sp.body, nw_mbase);
    ctx.in_spec = true;
    if !vn_check_param_aliasing(fn_id, sp_id, ctx.mod_scratch[nw_mbase..ctx.mod_scratch.len], VN_SYN_SLICE_BASE, detail_out) {
        ctx.mod_scratch.pop_n(ctx.mod_scratch.len - nw_mbase);
        return 3;
    }
    ctx.mod_scratch.pop_n(ctx.mod_scratch.len - nw_mbase);
    var ci: u32 = 0;
    while ci < f.contracts_len {
        let rc = g_ast_contracts[(f.contracts_off + ci) as i64];
        if !rc.is_ensures {
            let r_vn = vn_tr_expr(ctx, rc.expr);
            if r_vn == NO_ID || !ctx.ok { detail_out.append(ctx.fail_why[..]); return 3; }
            ctx.req_nodes.push(r_vn);
        }
        ci += 1;
    }
    var req_all = vn_mk_bool(ctx, true);
    var ri: i64 = 0;
    while ri < ctx.req_nodes.len {
        req_all = if ri == 0 { ctx.req_nodes[ri] } else { vn_mk_bin(ctx, VN_AND, req_all, ctx.req_nodes[ri]) };
        ri += 1;
    }
    ctx.req_all_vn = req_all;
    if f.decreases != NO_ID {
        let dec0 = vn_tr_expr(ctx, f.decreases);
        if dec0 == NO_ID || !ctx.ok { detail_out.append(ctx.fail_why[..]); return 3; }
        ctx.fn_dec_entry = dec0;
    }
    ctx.in_spec = false;
    let ok_b, _, _ = vn_tr_block(ctx, sp.body, 0);
    if !ok_b || !ctx.ok {
        detail_out.append(if ctx.fail_why.len > 0 { ctx.fail_why[..] } else { "cannot translate nowrap body" });
        return 3;
    }
    var rpi: u32 = 0;
    while rpi < sp.params_len {
        let rpv = g_tc_var_ids[(sp.params_off + rpi) as i64];
        let r_raw = g_tc_vars[rpv as i64].type_id;
        if g_ast_types[r_raw as i64].kind == TY_REF && (g_ast_types[r_raw as i64].flags & TYF_CONST) == 0 {
            let ok_rst_p, rst_p_id = vn_is_scalar_struct(vn_unwrap_ref(r_raw));
            if ok_rst_p {
                let post_sv = vn_lookup_var(ctx, rpv);
                if post_sv != NO_ID && post_sv < ctx.nodes.len && ctx.nodes[post_sv as i64].kind == VN_STRUCT {
                    if !vn_emit_struct_invs(ctx, rst_p_id, post_sv, 1) {
                        detail_out.append(ctx.fail_why[..]);
                        return 3;
                    }
                }
            }
        }
        rpi += 1;
    }
    var lvi: i64 = 0;
    while lvi < ctx.loop_vcs.len {
        let lvc = ctx.loop_vcs[lvi];
        var l_assump = req_all;
        if lvc.assump != NO_ID { l_assump = vn_mk_bin(ctx, VN_AND, l_assump, lvc.assump); }
        let lf = vn_mk_bin(ctx, VN_AND, l_assump, vn_mk_un(ctx, VN_NOT, lvc.goal));
        let lr = vn_solve_formula(ctx, lf, NO_ID, -1, ctx.vars.len);
        if lr != VN_RES_UNSAT {
            detail_out.append("nowrap loop/call overflow or invariant check failed");
            return if lr == VN_RES_SAT { 2 } else { 3 };
        }
        lvi += 1;
    }
    if ctx.ovf_checks.len == 0 {
        detail_out.append("nowrap proven overflow-free");
        return 1;
    }
    var post_assump = req_all;
    var ei: i64 = 0;
    while ei < ctx.exit_assumps.len { post_assump = vn_mk_bin(ctx, VN_AND, post_assump, ctx.exit_assumps[ei]); ei += 1; }
    var si_a: i64 = 0;
    while si_a < ctx.scope_assumps.len { post_assump = vn_mk_bin(ctx, VN_AND, post_assump, ctx.scope_assumps[si_a]); si_a += 1; }
    var bad_ovf = vn_mk_un(ctx, VN_NOT, ctx.ovf_checks[0]);
    var oi: i64 = 1;
    while oi < ctx.ovf_checks.len {
        bad_ovf = vn_mk_bin(ctx, VN_OR, bad_ovf, vn_mk_un(ctx, VN_NOT, ctx.ovf_checks[oi]));
        oi += 1;
    }
    let pf = vn_mk_bin(ctx, VN_AND, post_assump, bad_ovf);
    let pr = vn_solve_formula(ctx, pf, NO_ID, -1, ctx.vars.len);
    if pr == VN_RES_UNSAT {
        detail_out.append("nowrap proven overflow-free");
        return 1;
    }
    if pr == VN_RES_SAT && ctx.model_valid {
        detail_out.append("integer overflow possible; counterexample: ");
        var first = true;
        var vi: i64 = 0;
        while vi < n_param_vars {
            let info = ctx.vars[vi];
            if info.param_pi >= 0 && (info.param_pi as u32) < f.params_len {
                if !first { detail_out.append(", "); }
                detail_out.append(ast_str(g_ast_params[(f.params_off + (info.param_pi as u32)) as i64].name));
                if info.is_slice_l { detail_out.append(".len"); }
                detail_out.append(" = ");
                if info.is_bool { detail_out.append(if i128_is_zero(ctx.model_vals[vi]) { "false" } else { "true" }); }
                else { i128_append(detail_out, ctx.model_vals[vi]); }
                first = false;
            }
            vi += 1;
        }
        return 2;
    }
    detail_out.append("could not prove nowrap overflow-free");
    return 3;
}

// Zero-dependency Built-in Pure-K Bounded Model Checker (`k verify --bmc --unwind N`):
// Symbolically unrolls loops (even without manual `invariant` clauses!) up to `unwind` steps
// and checks every `ensures`, `assert`, overflow, and bounds obligation.
// Returns 1 = Bounded-Checked, 2 = Counterexample, 3 = Unknown.
fn vn_verify_bmc_program(sel_fns: const u32[:], unwind: i64, detail_out: u8[>..]&) -> u8 {
    detail_out.clear();
    let u_bound = if unwind > 0 { unwind } else { 8 };
    var checked: i64 = 0;
    var fi:      i64 = 0;
    while fi < sel_fns.len {
        let fid = sel_fns[fi];
        let f = g_ast_fns[fid as i64];
        let sp = vn_find_primary_spec(fid);
        if sp != NO_ID && f.contracts_len > 0 {
            var ci: u32 = 0;
            while ci < f.contracts_len {
                let ct = g_ast_contracts[(f.contracts_off + ci) as i64];
                if ct.is_ensures {
                    var det: u8[>..] = [];
                    var cex: u8[>..] = [];
                    let st = vn_verify_ensure_clause_ex(fid, sp, ct, false, u_bound, det, cex);
                    if st == 2 || st == 5 || st == 6 {
                        detail_out.append(ast_str(f.qname));
                        detail_out.append(": ");
                        detail_out.append(det[..]);
                        return 2;
                    }
                    if st != 1 {
                        detail_out.append(ast_str(f.qname));
                        detail_out.append(": ");
                        detail_out.append(det[..]);
                        return 3;
                    }
                    checked += 1;
                }
                ci += 1;
            }
        }
        fi += 1;
    }
    detail_out.append("builtin pure-K BMC verified ");
    sh_append_i64(detail_out, checked);
    detail_out.append(" ensures obligation(s) up to unwind=");
    sh_append_i64(detail_out, u_bound);
    return 1;
}
