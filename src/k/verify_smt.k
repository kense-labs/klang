// Optional Platinum formal verification backend (`k verify`):
// Translates K function contracts (`requires`/`ensures`) and pure integer/branch
// function bodies that exceed BCE's linear difference domain into SMT-LIB2 VCs
// with path-sensitive machine-integer overflow checks, invokes an external SMT
// solver (Z3), translates `sat` models back to K parameter names as source-level
// counterexamples, and emits a strictly tiered certificate:
//   Compiler-Proved | SMT-Verified | Counterexample | Unknown | Failed | Assumed (FFI)

import os;
import .strutil;
import .fsutil;
import .compiler.token;
import .compiler.ast;
import .compiler.builtins;
import .compiler.tc_state;
import .compiler.tc_types;
import .compiler.program;
import .compiler.bce_domain;
import .compiler.bce_terms;
import .compiler.bce;

const VSMT_COMPILER_PROVED: u8 = 0;
const VSMT_SMT_VERIFIED:    u8 = 1;
const VSMT_COUNTEREXAMPLE:  u8 = 2;
const VSMT_UNKNOWN:         u8 = 3;
const VSMT_FAILED:          u8 = 4;

struct VsmtBind {
    vid: u32 = NO_ID,
    off: i64 = 0,
    len: i64 = 0,
}

// Arena-backed context: recursive translation functions hold zero resizable locals (K §7.8).
root struct VsmtCtx {
    fn_id:      u32 = NO_ID,
    sp_id:      u32 = NO_ID,
    in_spec:    bool = false,
    has_ovf:    bool = false,
    ok:         bool = true,
    path_o:     i64 = 0,
    path_l:     i64 = 0,
    fail_why:   u8[>..] = [],
    binds:      VsmtBind[>..] = [],
    snap_stack: VsmtBind[>..] = [],
    tmp_buf:    u8[>..] = [],
    ovf_buf:    u8[>..] = [],
}

struct VsmtClauseRes {
    name_o:   i64 = 0, name_l:   i64 = 0,
    expr_o:   i64 = 0, expr_l:   i64 = 0,
    detail_o: i64 = 0, detail_l: i64 = 0,
    line:     u32 = 0,
    status:   u8 = VSMT_UNKNOWN,
}

fn vsmt_find_solver(requested: const u8[:], out_path: u8[>..]&) -> bool {
    out_path.clear();
    let req = if requested.len > 0 { requested } else { "z3" };
    var has_sep = false;
    var i: i64 = 0;
    while i < req.len {
        if fs_is_sep(req[i]) { has_sep = true; break; }
        i += 1;
    }
    if has_sep {
        if file_exists(req) {
            out_path.append(req);
            return true;
        }
        return false;
    }
    if fs_find_on_path(req, out_path) { return true; }
    if sh_bytes_eq(req, "z3") {
        if file_exists("/opt/homebrew/bin/z3") { out_path.append("/opt/homebrew/bin/z3"); return true; }
        if file_exists("/usr/local/bin/z3") { out_path.append("/usr/local/bin/z3"); return true; }
        if file_exists("/usr/bin/z3") { out_path.append("/usr/bin/z3"); return true; }
    }
    return false;
}

fn vsmt_int_lo_str(storage: i8) -> const u8[:] {
    if storage == IS_I8 { return "(- 128)"; }
    if storage == IS_I16 { return "(- 32768)"; }
    if storage == IS_I32 { return "(- 2147483648)"; }
    if storage == IS_I64 { return "(- 9223372036854775808)"; }
    if storage == IS_U8 || storage == IS_U16 || storage == IS_U32 || storage == IS_U64 { return "0"; }
    return "";
}

fn vsmt_int_hi_str(storage: i8) -> const u8[:] {
    if storage == IS_I8 { return "127"; }
    if storage == IS_I16 { return "32767"; }
    if storage == IS_I32 { return "2147483647"; }
    if storage == IS_I64 { return "9223372036854775807"; }
    if storage == IS_U8 { return "255"; }
    if storage == IS_U16 { return "65535"; }
    if storage == IS_U32 { return "4294967295"; }
    if storage == IS_U64 { return "18446744073709551615"; }
    return "";
}

fn vsmt_is_signed_storage(st: i8) -> bool {
    return st == IS_I8 || st == IS_I16 || st == IS_I32 || st == IS_I64;
}

fn vsmt_set_fail(ctx: VsmtCtx&, msg: const u8[:]) {
    if ctx.ok {
        ctx.ok = false;
        ctx.fail_why.clear();
        ctx.fail_why.append(msg);
    }
}

fn vsmt_append_slice(buf: u8[>..]&, off: i64, len: i64) {
    var i: i64 = 0;
    while i < len {
        buf.push(buf[off + i]);
        i += 1;
    }
}

fn vsmt_ovf_begin(ctx: VsmtCtx&) {
    if ctx.has_ovf { ctx.ovf_buf.push(' '); }
    if ctx.path_l > 0 {
        ctx.ovf_buf.append("(=> ");
        ctx.ovf_buf.append(ctx.tmp_buf[ctx.path_o..(ctx.path_o + ctx.path_l)]);
        ctx.ovf_buf.push(' ');
    }
}

fn vsmt_ovf_end(ctx: VsmtCtx&) {
    if ctx.path_l > 0 { ctx.ovf_buf.push(')'); }
    ctx.has_ovf = true;
}

fn vsmt_add_range_ovf(ctx: VsmtCtx&, tid: u32, eo: i64, el: i64) {
    if !ctx.ok || ctx.in_spec || tid == NO_ID || tid >= g_ast_types.len { return; }
    let t = g_ast_types[tid as i64];
    if t.kind != TY_INT { return; }
    let lo = vsmt_int_lo_str(t.storage);
    let hi = vsmt_int_hi_str(t.storage);
    if lo.len == 0 || hi.len == 0 { return; }
    vsmt_ovf_begin(ctx);
    ctx.ovf_buf.append("(and (<= ");
    ctx.ovf_buf.append(lo);
    ctx.ovf_buf.push(' ');
    ctx.ovf_buf.append(ctx.tmp_buf[eo..(eo + el)]);
    ctx.ovf_buf.append(") (<= ");
    ctx.ovf_buf.append(ctx.tmp_buf[eo..(eo + el)]);
    ctx.ovf_buf.push(' ');
    ctx.ovf_buf.append(hi);
    ctx.ovf_buf.append("))");
    vsmt_ovf_end(ctx);
}

fn vsmt_add_div_ovf(ctx: VsmtCtx&, tid: u32, lo_o: i64, lo_l: i64, ro_o: i64, ro_l: i64) {
    if !ctx.ok || ctx.in_spec { return; }
    vsmt_ovf_begin(ctx);
    ctx.ovf_buf.append("(not (= ");
    ctx.ovf_buf.append(ctx.tmp_buf[ro_o..(ro_o + ro_l)]);
    ctx.ovf_buf.append(" 0))");
    vsmt_ovf_end(ctx);
    if tid != NO_ID && tid < g_ast_types.len && g_ast_types[tid as i64].kind == TY_INT &&
       vsmt_is_signed_storage(g_ast_types[tid as i64].storage) {
        let min_s = vsmt_int_lo_str(g_ast_types[tid as i64].storage);
        if min_s.len > 0 {
            vsmt_ovf_begin(ctx);
            ctx.ovf_buf.append("(not (and (= ");
            ctx.ovf_buf.append(ctx.tmp_buf[lo_o..(lo_o + lo_l)]);
            ctx.ovf_buf.push(' ');
            ctx.ovf_buf.append(min_s);
            ctx.ovf_buf.append(") (= ");
            ctx.ovf_buf.append(ctx.tmp_buf[ro_o..(ro_o + ro_l)]);
            ctx.ovf_buf.append(" (- 1))))");
            vsmt_ovf_end(ctx);
        }
    }
}

fn vsmt_bind_var(ctx: VsmtCtx&, vid: u32, off: i64, len: i64) {
    var i = ctx.binds.len;
    while i > 0 {
        i -= 1;
        if ctx.binds[i].vid == vid {
            ctx.binds[i].off = off;
            ctx.binds[i].len = len;
            return;
        }
    }
    ctx.binds.push(VsmtBind { vid: vid, off: off, len: len });
}

fn vsmt_lookup_var(ctx: VsmtCtx&, vid: u32) -> bool, i64, i64 {
    var i = ctx.binds.len;
    while i > 0 {
        i -= 1;
        if ctx.binds[i].vid == vid {
            return true, ctx.binds[i].off, ctx.binds[i].len;
        }
    }
    let sp = g_tc_specs[ctx.sp_id as i64];
    var pi: u32 = 0;
    while pi < sp.params_len {
        if g_tc_var_ids[(sp.params_off + pi) as i64] == vid {
            let off = ctx.tmp_buf.len;
            ctx.tmp_buf.append("p_");
            sh_append_i64(ctx.tmp_buf, pi);
            return true, off, ctx.tmp_buf.len - off;
        }
        pi += 1;
    }
    return false, 0, 0;
}

fn vsmt_lookup_param_name(ctx: VsmtCtx&, name: const u8[:]) -> bool, i64, i64 {
    if sh_bytes_eq(name, "result") {
        let off = ctx.tmp_buf.len;
        ctx.tmp_buf.append("k_result");
        return true, off, ctx.tmp_buf.len - off;
    }
    let f = g_ast_fns[ctx.fn_id as i64];
    var pi: u32 = 0;
    while pi < f.params_len {
        let p = g_ast_params[(f.params_off + pi) as i64];
        if ast_span_eq_str(p.name, name) {
            let off = ctx.tmp_buf.len;
            ctx.tmp_buf.append("p_");
            sh_append_i64(ctx.tmp_buf, pi);
            return true, off, ctx.tmp_buf.len - off;
        }
        pi += 1;
    }
    return false, 0, 0;
}

fn vsmt_node_ty(nid: u32) -> u32 {
    if nid == NO_ID || nid >= g_tc_nty.len { return NO_ID; }
    return g_tc_nty[nid as i64];
}

fn vsmt_push_path(ctx: VsmtCtx&, cond_o: i64, cond_l: i64, negate: bool) -> i64, i64 {
    let old_o = ctx.path_o;
    let old_l = ctx.path_l;
    let off = ctx.tmp_buf.len;
    if old_l > 0 {
        ctx.tmp_buf.append("(and ");
        vsmt_append_slice(ctx.tmp_buf, old_o, old_l);
        ctx.tmp_buf.push(' ');
        if negate { ctx.tmp_buf.append("(not "); }
        vsmt_append_slice(ctx.tmp_buf, cond_o, cond_l);
        if negate { ctx.tmp_buf.push(')'); }
        ctx.tmp_buf.push(')');
    } else {
        if negate { ctx.tmp_buf.append("(not "); }
        vsmt_append_slice(ctx.tmp_buf, cond_o, cond_l);
        if negate { ctx.tmp_buf.push(')'); }
    }
    ctx.path_o = off;
    ctx.path_l = ctx.tmp_buf.len - off;
    return old_o, old_l;
}

fn vsmt_snap_binds(ctx: VsmtCtx&) -> i64, i64 {
    let base = ctx.snap_stack.len;
    let cnt = ctx.binds.len;
    var i: i64 = 0;
    while i < cnt {
        ctx.snap_stack.push(ctx.binds[i]);
        i += 1;
    }
    return base, cnt;
}

fn vsmt_restore_binds(ctx: VsmtCtx&, base: i64, cnt: i64, pop_snap: bool) {
    if ctx.binds.len > cnt { ctx.binds.pop_n(ctx.binds.len - cnt); }
    var i: i64 = 0;
    while i < cnt {
        ctx.binds[i] = ctx.snap_stack[base + i];
        i += 1;
    }
    if pop_snap && ctx.snap_stack.len > base {
        ctx.snap_stack.pop_n(ctx.snap_stack.len - base);
    }
}

recursive fn vsmt_expr(ctx: VsmtCtx&, nid: u32) -> bool, i64, i64 {
    if !ctx.ok || nid == NO_ID || nid >= g_ast_nodes.len {
        vsmt_set_fail(ctx, "missing expression in VC translation");
        return false, 0, 0;
    }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_INTLIT {
        let off = ctx.tmp_buf.len;
        let v = g_ast_i64s[n.a as i64];
        if (n.flags & NF_FLAG0) != 0 {
            sh_append_u64(ctx.tmp_buf, v as u64);
        } else if v < 0 {
            ctx.tmp_buf.append("(- ");
            if v == (-9223372036854775807 - 1) {
                ctx.tmp_buf.append("9223372036854775808");
            } else {
                sh_append_i64(ctx.tmp_buf, -v);
            }
            ctx.tmp_buf.push(')');
        } else {
            sh_append_i64(ctx.tmp_buf, v);
        }
        return true, off, ctx.tmp_buf.len - off;
    }
    if k == NK_BOOLLIT {
        let off = ctx.tmp_buf.len;
        ctx.tmp_buf.append(if (n.flags & NF_FLAG0) != 0 { "true" } else { "false" });
        return true, off, ctx.tmp_buf.len - off;
    }
    if k == NK_IDENT {
        if ctx.in_spec {
            let ok_p, po, pl = vsmt_lookup_param_name(ctx, ast_str(n.text));
            if ok_p { return true, po, pl; }
            vsmt_set_fail(ctx, "unknown identifier in contract");
            return false, 0, 0;
        }
        let vid = if nid < g_tc_nsym.len { g_tc_nsym[nid as i64] } else { NO_ID };
        if vid != NO_ID {
            let ok_v, vo, vl = vsmt_lookup_var(ctx, vid);
            if ok_v { return true, vo, vl; }
        }
        vsmt_set_fail(ctx, "unsupported variable reference in SMT VC");
        return false, 0, 0;
    }
    if k == NK_UNARY {
        let ok_s, so, sl = vsmt_expr(ctx, n.a);
        if !ok_s { return false, 0, 0; }
        if n.op == TK_MINUS {
            let off = ctx.tmp_buf.len;
            ctx.tmp_buf.append("(- ");
            vsmt_append_slice(ctx.tmp_buf, so, sl);
            ctx.tmp_buf.push(')');
            let len = ctx.tmp_buf.len - off;
            vsmt_add_range_ovf(ctx, vsmt_node_ty(nid), off, len);
            return true, off, len;
        }
        if n.op == TK_NOT {
            let off = ctx.tmp_buf.len;
            ctx.tmp_buf.append("(not ");
            vsmt_append_slice(ctx.tmp_buf, so, sl);
            ctx.tmp_buf.push(')');
            return true, off, ctx.tmp_buf.len - off;
        }
        vsmt_set_fail(ctx, "unsupported unary operator in SMT VC");
        return false, 0, 0;
    }
    if k == NK_ASCAST {
        let ok_s, so, sl = vsmt_expr(ctx, n.a);
        if !ok_s { return false, 0, 0; }
        let dt = vsmt_node_ty(nid);
        if dt != NO_ID && dt < g_ast_types.len && g_ast_types[dt as i64].kind == TY_INT {
            vsmt_add_range_ovf(ctx, dt, so, sl);
            return true, so, sl;
        }
        vsmt_set_fail(ctx, "unsupported cast in SMT VC");
        return false, 0, 0;
    }
    if k == NK_BINARY {
        let ok_l, lo, ll = vsmt_expr(ctx, n.a);
        if !ok_l { return false, 0, 0; }
        let ok_r, ro, rl = vsmt_expr(ctx, n.b);
        if !ok_r { return false, 0, 0; }
        let op = n.op;
        if op == TK_PLUS || op == TK_MINUS || op == TK_MUL {
            let off = ctx.tmp_buf.len;
            ctx.tmp_buf.push('(');
            if op == TK_PLUS { ctx.tmp_buf.push('+'); }
            else if op == TK_MINUS { ctx.tmp_buf.push('-'); }
            else { ctx.tmp_buf.push('*'); }
            ctx.tmp_buf.push(' ');
            vsmt_append_slice(ctx.tmp_buf, lo, ll);
            ctx.tmp_buf.push(' ');
            vsmt_append_slice(ctx.tmp_buf, ro, rl);
            ctx.tmp_buf.push(')');
            let len = ctx.tmp_buf.len - off;
            vsmt_add_range_ovf(ctx, vsmt_node_ty(nid), off, len);
            return true, off, len;
        }
        if op == TK_DIV || op == TK_MOD {
            vsmt_add_div_ovf(ctx, vsmt_node_ty(nid), lo, ll, ro, rl);
            let off = ctx.tmp_buf.len;
            ctx.tmp_buf.append("(ite (>= ");
            vsmt_append_slice(ctx.tmp_buf, lo, ll);
            ctx.tmp_buf.append(" 0) (");
            ctx.tmp_buf.append(if op == TK_DIV { "div " } else { "mod " });
            vsmt_append_slice(ctx.tmp_buf, lo, ll);
            ctx.tmp_buf.push(' ');
            vsmt_append_slice(ctx.tmp_buf, ro, rl);
            ctx.tmp_buf.append(") (- (");
            ctx.tmp_buf.append(if op == TK_DIV { "div " } else { "mod " });
            ctx.tmp_buf.append("(- ");
            vsmt_append_slice(ctx.tmp_buf, lo, ll);
            ctx.tmp_buf.append(") ");
            vsmt_append_slice(ctx.tmp_buf, ro, rl);
            ctx.tmp_buf.append(")))");
            return true, off, ctx.tmp_buf.len - off;
        }
        if op == TK_LT || op == TK_LTEQ || op == TK_GT || op == TK_GTEQ || op == TK_EQ {
            let off = ctx.tmp_buf.len;
            ctx.tmp_buf.push('(');
            if op == TK_LT { ctx.tmp_buf.push('<'); }
            else if op == TK_LTEQ { ctx.tmp_buf.append("<="); }
            else if op == TK_GT { ctx.tmp_buf.push('>'); }
            else if op == TK_GTEQ { ctx.tmp_buf.append(">="); }
            else { ctx.tmp_buf.push('='); }
            ctx.tmp_buf.push(' ');
            vsmt_append_slice(ctx.tmp_buf, lo, ll);
            ctx.tmp_buf.push(' ');
            vsmt_append_slice(ctx.tmp_buf, ro, rl);
            ctx.tmp_buf.push(')');
            return true, off, ctx.tmp_buf.len - off;
        }
        if op == TK_NEQ {
            let off = ctx.tmp_buf.len;
            ctx.tmp_buf.append("(not (= ");
            vsmt_append_slice(ctx.tmp_buf, lo, ll);
            ctx.tmp_buf.push(' ');
            vsmt_append_slice(ctx.tmp_buf, ro, rl);
            ctx.tmp_buf.append("))");
            return true, off, ctx.tmp_buf.len - off;
        }
        if op == TK_ANDAND || op == TK_OROR {
            let off = ctx.tmp_buf.len;
            ctx.tmp_buf.push('(');
            ctx.tmp_buf.append(if op == TK_ANDAND { "and " } else { "or " });
            vsmt_append_slice(ctx.tmp_buf, lo, ll);
            ctx.tmp_buf.push(' ');
            vsmt_append_slice(ctx.tmp_buf, ro, rl);
            ctx.tmp_buf.push(')');
            return true, off, ctx.tmp_buf.len - off;
        }
        vsmt_set_fail(ctx, "unsupported binary operator in SMT VC");
        return false, 0, 0;
    }
    if k == NK_IFEXPR && n.c != NO_ID {
        let ok_c, co, cl = vsmt_expr(ctx, n.a);
        if !ok_c { return false, 0, 0; }
        let sbase, scnt = vsmt_snap_binds(ctx);
        let old_po, old_pl = vsmt_push_path(ctx, co, cl, false);
        let ok_t, has_t, to, tl = vsmt_stmt_or_expr(ctx, n.b);
        vsmt_restore_binds(ctx, sbase, scnt, false);
        ctx.path_o = old_po;
        ctx.path_l = old_pl;
        let _, _ = vsmt_push_path(ctx, co, cl, true);
        let ok_e, has_e, eo, el = vsmt_stmt_or_expr(ctx, n.c);
        vsmt_restore_binds(ctx, sbase, scnt, true);
        ctx.path_o = old_po;
        ctx.path_l = old_pl;
        if !ok_t || !ok_e || !has_t || !has_e {
            vsmt_set_fail(ctx, "unsupported if/else value in SMT VC");
            return false, 0, 0;
        }
        let off = ctx.tmp_buf.len;
        ctx.tmp_buf.append("(ite ");
        vsmt_append_slice(ctx.tmp_buf, co, cl);
        ctx.tmp_buf.push(' ');
        vsmt_append_slice(ctx.tmp_buf, to, tl);
        ctx.tmp_buf.push(' ');
        vsmt_append_slice(ctx.tmp_buf, eo, el);
        ctx.tmp_buf.push(')');
        return true, off, ctx.tmp_buf.len - off;
    }
    if k == NK_BLOCK {
        let ok_b, has_b, bo, bl = vsmt_block_value(ctx, nid, 0);
        if ok_b && has_b { return true, bo, bl; }
        vsmt_set_fail(ctx, "unsupported block expression in SMT VC");
        return false, 0, 0;
    }
    vsmt_set_fail(ctx, "unsupported expression kind in SMT VC (loops, calls, or memory)");
    return false, 0, 0;
}

recursive fn vsmt_stmt_or_expr(ctx: VsmtCtx&, nid: u32) -> bool, bool, i64, i64 {
    if !ctx.ok || nid == NO_ID || nid >= g_ast_nodes.len { return false, false, 0, 0; }
    let n = g_ast_nodes[nid as i64];
    if n.kind == NK_BLOCK { return vsmt_block_value(ctx, nid, 0); }
    if n.kind == NK_RETURN {
        if n.b != 1 {
            vsmt_set_fail(ctx, "SMT VC requires single-value return");
            return false, false, 0, 0;
        }
        let ok_r, ro, rl = vsmt_expr(ctx, g_ast_node_ids[n.a as i64]);
        return ok_r, ok_r, ro, rl;
    }
    let ok_e, eo, el = vsmt_expr(ctx, nid);
    return ok_e, ok_e, eo, el;
}

fn vsmt_is_contract_call(nid: u32) -> bool {
    if nid == NO_ID || nid >= g_ast_nodes.len { return false; }
    if g_ast_nodes[nid as i64].kind != NK_CALL { return false; }
    let bi = if nid < g_tc_nbi.len { g_tc_nbi[nid as i64] } else { B_NONE };
    return bi == B_REQUIRE || bi == B_ENSURE || bi == B_PROVE;
}

// Translates a block starting at statement `start_idx` into a single SMT return value.
// Handles sequential `let`/`var`, assignments, lowered contract wrappers, and early-return `if`.
recursive fn vsmt_block_value(ctx: VsmtCtx&, blk_nid: u32, start_idx: u32) -> bool, bool, i64, i64 {
    if !ctx.ok || blk_nid == NO_ID || blk_nid >= g_ast_nodes.len { return false, false, 0, 0; }
    let bn = g_ast_nodes[blk_nid as i64];
    if bn.kind != NK_BLOCK { return vsmt_stmt_or_expr(ctx, blk_nid); }
    let saved_binds = ctx.binds.len;
    var i = start_idx;
    while i < bn.b {
        let sid = g_ast_node_ids[(bn.a + i) as i64];
        let sn = g_ast_nodes[sid as i64];
        let sk = sn.kind;
        if vsmt_is_contract_call(sid) {
            i += 1;
            continue;
        }
        if sk == NK_VARDECL {
            let vd = g_ast_vardecls[sn.b as i64];
            let dc = bce_vardecl_def_count(sid);
            if dc != 1 || vd.inits_len != 1 {
                vsmt_set_fail(ctx, "unsupported multi-variable declaration in SMT VC");
                ctx.binds.pop_n(ctx.binds.len - saved_binds);
                return false, false, 0, 0;
            }
            let vid = bce_vardecl_def_at(sid, 0);
            let ok_i, io, il = vsmt_expr(ctx, g_ast_node_ids[vd.inits_off as i64]);
            if !ok_i {
                ctx.binds.pop_n(ctx.binds.len - saved_binds);
                return false, false, 0, 0;
            }
            vsmt_bind_var(ctx, vid, io, il);
            i += 1;
            continue;
        }
        if sk == NK_ASSIGN {
            let lvn = g_ast_nodes[sn.a as i64];
            if lvn.kind != NK_IDENT || sn.a >= g_tc_nsym.len || g_tc_nsym[sn.a as i64] == NO_ID {
                vsmt_set_fail(ctx, "unsupported assignment target in SMT VC");
                ctx.binds.pop_n(ctx.binds.len - saved_binds);
                return false, false, 0, 0;
            }
            let vid = g_tc_nsym[sn.a as i64];
            let ok_r, ro, rl = vsmt_expr(ctx, sn.b);
            if !ok_r {
                ctx.binds.pop_n(ctx.binds.len - saved_binds);
                return false, false, 0, 0;
            }
            if sn.op == TK_ASSIGN {
                vsmt_bind_var(ctx, vid, ro, rl);
            } else if sn.op == TK_PLUSEQ || sn.op == TK_MINUSEQ || sn.op == TK_MULEQ {
                let ok_c, co, cl = vsmt_lookup_var(ctx, vid);
                if !ok_c {
                    vsmt_set_fail(ctx, "untracked compound assignment var in SMT VC");
                    ctx.binds.pop_n(ctx.binds.len - saved_binds);
                    return false, false, 0, 0;
                }
                let off = ctx.tmp_buf.len;
                ctx.tmp_buf.push('(');
                if sn.op == TK_PLUSEQ { ctx.tmp_buf.push('+'); }
                else if sn.op == TK_MINUSEQ { ctx.tmp_buf.push('-'); }
                else { ctx.tmp_buf.push('*'); }
                ctx.tmp_buf.push(' ');
                vsmt_append_slice(ctx.tmp_buf, co, cl);
                ctx.tmp_buf.push(' ');
                vsmt_append_slice(ctx.tmp_buf, ro, rl);
                ctx.tmp_buf.push(')');
                let len = ctx.tmp_buf.len - off;
                vsmt_add_range_ovf(ctx, g_tc_vars[vid as i64].type_id, off, len);
                vsmt_bind_var(ctx, vid, off, len);
            } else {
                vsmt_set_fail(ctx, "unsupported compound assignment in SMT VC");
                ctx.binds.pop_n(ctx.binds.len - saved_binds);
                return false, false, 0, 0;
            }
            i += 1;
            continue;
        }
        if sk == NK_RETURN {
            if sn.b != 1 {
                vsmt_set_fail(ctx, "SMT VC requires single-value return");
                ctx.binds.pop_n(ctx.binds.len - saved_binds);
                return false, false, 0, 0;
            }
            let ok_r, ro, rl = vsmt_expr(ctx, g_ast_node_ids[sn.a as i64]);
            ctx.binds.pop_n(ctx.binds.len - saved_binds);
            return ok_r, ok_r, ro, rl;
        }
        if sk == NK_BLOCK {
            let ok_b, has_b, bo, bl = vsmt_block_value(ctx, sid, 0);
            if !ok_b {
                ctx.binds.pop_n(ctx.binds.len - saved_binds);
                return false, false, 0, 0;
            }
            if has_b {
                ctx.binds.pop_n(ctx.binds.len - saved_binds);
                return true, true, bo, bl;
            }
            i += 1;
            continue;
        }
        if sk == NK_IFEXPR {
            let ok_c, co, cl = vsmt_expr(ctx, sn.a);
            if !ok_c {
                ctx.binds.pop_n(ctx.binds.len - saved_binds);
                return false, false, 0, 0;
            }
            let sbase, scnt = vsmt_snap_binds(ctx);
            let old_po, old_pl = vsmt_push_path(ctx, co, cl, false);

            var ok_t, has_t, to, tl = vsmt_block_value(ctx, sn.b, 0);
            if ok_t && !has_t {
                ok_t, has_t, to, tl = vsmt_block_value(ctx, blk_nid, i + 1);
            }
            vsmt_restore_binds(ctx, sbase, scnt, false);
            ctx.path_o = old_po;
            ctx.path_l = old_pl;
            if !ok_t || !has_t {
                vsmt_restore_binds(ctx, sbase, scnt, true);
                ctx.binds.pop_n(ctx.binds.len - saved_binds);
                return false, false, 0, 0;
            }

            let _, _ = vsmt_push_path(ctx, co, cl, true);
            var ok_e = false;
            var has_e = false;
            var eo: i64 = 0;
            var el: i64 = 0;
            if sn.c != NO_ID {
                ok_e, has_e, eo, el = vsmt_block_value(ctx, sn.c, 0);
                if ok_e && !has_e {
                    ok_e, has_e, eo, el = vsmt_block_value(ctx, blk_nid, i + 1);
                }
            } else {
                ok_e, has_e, eo, el = vsmt_block_value(ctx, blk_nid, i + 1);
            }
            vsmt_restore_binds(ctx, sbase, scnt, true);
            ctx.path_o = old_po;
            ctx.path_l = old_pl;
            if !ok_e || !has_e {
                ctx.binds.pop_n(ctx.binds.len - saved_binds);
                return false, false, 0, 0;
            }

            let off = ctx.tmp_buf.len;
            ctx.tmp_buf.append("(ite ");
            vsmt_append_slice(ctx.tmp_buf, co, cl);
            ctx.tmp_buf.push(' ');
            vsmt_append_slice(ctx.tmp_buf, to, tl);
            ctx.tmp_buf.push(' ');
            vsmt_append_slice(ctx.tmp_buf, eo, el);
            ctx.tmp_buf.push(')');
            ctx.binds.pop_n(ctx.binds.len - saved_binds);
            return true, true, off, ctx.tmp_buf.len - off;
        }
        vsmt_set_fail(ctx, "unsupported statement in SMT VC (loops or side effects)");
        ctx.binds.pop_n(ctx.binds.len - saved_binds);
        return false, false, 0, 0;
    }
    if bn.c != NO_ID {
        let ok_c, has_c, co, cl = vsmt_stmt_or_expr(ctx, bn.c);
        ctx.binds.pop_n(ctx.binds.len - saved_binds);
        return ok_c, has_c, co, cl;
    }
    ctx.binds.pop_n(ctx.binds.len - saved_binds);
    return true, false, 0, 0;
}

// Parse a Z3 `(get-value (...))` entry for `sym` (e.g. `(p_0 0)` or `(p_0 (- 5))`)
// into `val_out` (e.g. `0` or `-5`).
fn vsmt_parse_z3_val(z3_out: const u8[:], sym: const u8[:], val_out: u8[>..]&) -> bool {
    val_out.clear();
    var pat: u8[>..] = [];
    pat.push('(');
    pat.append(sym);
    pat.push(' ');
    let at = sh_find_sub(z3_out, 0, pat[..]);
    if at < 0 { return false; }
    var p = at + pat.len;
    while p < z3_out.len && (z3_out[p] == ' ' || z3_out[p] == '\t' || z3_out[p] == '\n' || z3_out[p] == '\r') { p += 1; }
    if p >= z3_out.len { return false; }
    if z3_out[p] == '(' {
        // Negative integer `(- 123)`
        p += 1;
        while p < z3_out.len && (z3_out[p] == ' ' || z3_out[p] == '\t') { p += 1; }
        if p < z3_out.len && z3_out[p] == '-' {
            val_out.push('-');
            p += 1;
            while p < z3_out.len && (z3_out[p] == ' ' || z3_out[p] == '\t') { p += 1; }
            let start = p;
            while p < z3_out.len && z3_out[p] != ')' && z3_out[p] != ' ' && z3_out[p] != '\n' { p += 1; }
            if p > start {
                val_out.append(z3_out[start..p]);
                return true;
            }
        }
        return false;
    }
    let start = p;
    while p < z3_out.len && z3_out[p] != ')' && z3_out[p] != ' ' && z3_out[p] != '\n' && z3_out[p] != '\r' { p += 1; }
    if p > start {
        val_out.append(z3_out[start..p]);
        return true;
    }
    return false;
}

fn vsmt_verify_ensure_clause(fn_id: u32, sp_id: u32, c: AstContract,
                             solver_path: const u8[:], timeout_ms: i64,
                             detail_out: u8[>..]&) -> u8 {
    detail_out.clear();

    if solver_path.len == 0 {
        detail_out.append("SMT solver not found on PATH (install z3 or pass --solver)");
        return VSMT_UNKNOWN;
    }

    let f = g_ast_fns[fn_id as i64];
    let sp = g_tc_specs[sp_id as i64];
    if sp.body == NO_ID || sp.rets_len != 1 {
        detail_out.append("SMT VC currently supports single-return functions");
        return VSMT_UNKNOWN;
    }
    let rt = g_tc_type_ids[sp.rets_off as i64];
    let rtk = g_ast_types[rt as i64].kind;
    if rtk != TY_INT && rtk != TY_BOOL {
        detail_out.append("SMT VC currently supports integer and bool return types");
        return VSMT_UNKNOWN;
    }

    var smt: u8[>..] = [];
    smt.append("(set-logic ALL)\n");

    // Declare parameters with exact machine integer range bounds.
    var pi: u32 = 0;
    while pi < sp.params_len {
        let pv = g_tc_var_ids[(sp.params_off + pi) as i64];
        let pt = g_tc_vars[pv as i64].type_id;
        let ptk = g_ast_types[pt as i64].kind;
        if ptk == TY_INT {
            let lo = vsmt_int_lo_str(g_ast_types[pt as i64].storage);
            let hi = vsmt_int_hi_str(g_ast_types[pt as i64].storage);
            if lo.len == 0 || hi.len == 0 {
                detail_out.append("unsupported integer parameter storage in SMT VC");
                return VSMT_UNKNOWN;
            }
            smt.append("(declare-const p_");
            sh_append_i64(smt, pi);
            smt.append(" Int)\n(assert (and (<= ");
            smt.append(lo);
            smt.append(" p_");
            sh_append_i64(smt, pi);
            smt.append(") (<= p_");
            sh_append_i64(smt, pi);
            smt.push(' ');
            smt.append(hi);
            smt.append(")))\n");
        } else if ptk == TY_BOOL {
            smt.append("(declare-const p_");
            sh_append_i64(smt, pi);
            smt.append(" Bool)\n");
        } else {
            detail_out.append("SMT VC currently supports integer and bool parameters");
            return VSMT_UNKNOWN;
        }
        pi += 1;
    }

    var ctx = VsmtCtx { fn_id: fn_id, sp_id: sp_id, in_spec: true, ok: true };

    // Assert all `requires` clauses as preconditions.
    var ci: u32 = 0;
    while ci < f.contracts_len {
        let rc = g_ast_contracts[(f.contracts_off + ci) as i64];
        if !rc.is_ensures {
            let ok_r, ro, rl = vsmt_expr(ctx, rc.expr);
            if !ok_r {
                detail_out.append("cannot translate requires clause: ");
                detail_out.append(ctx.fail_why[..]);
                return VSMT_UNKNOWN;
            }
            smt.append("(assert ");
            smt.append(ctx.tmp_buf[ro..(ro + rl)]);
            smt.append(")\n");
        }
        ci += 1;
    }

    // Translate function body into a single SMT return term + path-sensitive overflow checks.
    ctx.in_spec = false;
    let ok_b, has_b, bo, bl = vsmt_block_value(ctx, sp.body, 0);
    if !ok_b || !has_b || !ctx.ok {
        detail_out.append(if ctx.fail_why.len > 0 { ctx.fail_why[..] } else { "cannot translate function body to SMT-LIB2" });
        return VSMT_UNKNOWN;
    }

    smt.append("(declare-const k_result ");
    smt.append(if rtk == TY_BOOL { "Bool)\n" } else { "Int)\n" });
    smt.append("(assert (= k_result ");
    smt.append(ctx.tmp_buf[bo..(bo + bl)]);
    smt.append("))\n");

    // Translate target `ensures` clause.
    ctx.in_spec = true;
    let ok_e, eo, el = vsmt_expr(ctx, c.expr);
    if !ok_e {
        detail_out.append("cannot translate ensures clause: ");
        detail_out.append(ctx.fail_why[..]);
        return VSMT_UNKNOWN;
    }

    // Verification condition: check if EITHER an arithmetic overflow/div-by-zero occurs
    // OR the ensures postcondition is violated. UNSAT proves both!
    if ctx.has_ovf {
        smt.append("(assert (or (not (and ");
        smt.append(ctx.ovf_buf[..]);
        smt.append(")) (not ");
        smt.append(ctx.tmp_buf[eo..(eo + el)]);
        smt.append(")))\n");
    } else {
        smt.append("(assert (not ");
        smt.append(ctx.tmp_buf[eo..(eo + el)]);
        smt.append("))\n");
    }
    smt.append("(check-sat)\n");
    smt.append("(get-value (");
    pi = 0;
    while pi < sp.params_len {
        if pi > 0 { smt.push(' '); }
        smt.append("p_");
        sh_append_i64(smt, pi);
        pi += 1;
    }
    if sp.params_len > 0 { smt.push(' '); }
    smt.append("k_result))\n");

    // Write temporary SMT-LIB2 file and invoke Z3.
    var tdir: u8[>..] = [];
    if !fs_make_temp_dir("k_verify_", tdir) {
        detail_out.append("cannot create temporary directory for SMT-LIB2 file");
        return VSMT_UNKNOWN;
    }
    defer fs_remove_all(tdir[..]);
    var vc_path: u8[>..] = [];
    fs_join_path(tdir[..], "vc.smt2", vc_path);
    if !write_file(vc_path[..], smt[..]) {
        detail_out.append("cannot write temporary SMT-LIB2 file");
        return VSMT_UNKNOWN;
    }

    var t_sec = (timeout_ms + 999) / 1000;
    if t_sec < 1 { t_sec = 1; }
    var tflag: u8[>..] = "-T:";
    sh_append_i64(tflag, t_sec);

    var argv_nul: u8[>..] = [];
    argv_nul.append(solver_path); argv_nul.push(0);
    argv_nul.append(tflag[..]); argv_nul.push(0);
    argv_nul.append("-smt2"); argv_nul.push(0);
    argv_nul.append(vc_path[..]); argv_nul.push(0);

    var z3_out: u8[>..] = [];
    let _, rflags = fs_run_proc_capture(argv_nul[..], timeout_ms + 2000, 65536, z3_out);
    if (rflags & 1) == 0 {
        detail_out.append("failed to spawn SMT solver");
        return VSMT_UNKNOWN;
    }
    if (rflags & 2) != 0 {
        detail_out.append("SMT solver timed out");
        return VSMT_UNKNOWN;
    }

    // Parse first line of solver output: unsat | sat | unknown
    let nl = sh_find_byte(z3_out[..], 0, '\n');
    let line0 = if nl >= 0 { z3_out[0..nl] } else { z3_out[..] };
    var l0_end = line0.len;
    while l0_end > 0 && (line0[l0_end - 1] == '\r' || line0[l0_end - 1] == ' ') { l0_end -= 1; }
    let verdict = line0[0..l0_end];

    if sh_bytes_eq(verdict, "unsat") {
        detail_out.append("proved overflow-free and postcondition valid");
        return VSMT_SMT_VERIFIED;
    }
    if sh_bytes_eq(verdict, "sat") {
        detail_out.append("counterexample: ");
        var first = true;
        var pval: u8[>..] = [];
        var psym: u8[>..] = [];
        pi = 0;
        while pi < f.params_len && pi < sp.params_len {
            psym.clear();
            psym.append("p_");
            sh_append_i64(psym, pi);
            if vsmt_parse_z3_val(z3_out[..], psym[..], pval) {
                if !first { detail_out.append(", "); }
                detail_out.append(ast_str(g_ast_params[(f.params_off + pi) as i64].name));
                detail_out.append(" = ");
                detail_out.append(pval[..]);
                first = false;
            }
            pi += 1;
        }
        if vsmt_parse_z3_val(z3_out[..], "k_result", pval) {
            if !first { detail_out.append(", "); }
            detail_out.append("result = ");
            detail_out.append(pval[..]);
        }
        return VSMT_COUNTEREXAMPLE;
    }
    detail_out.append("solver returned ");
    if verdict.len > 0 { detail_out.append(verdict); } else { detail_out.append("no verdict"); }
    return VSMT_UNKNOWN;
}

// Runs `k verify` (BCE + optional SMT-LIB2 / Z3 discharge for unproved ensures) and formats
// a strictly tiered verification report (text or JSON). Returns 0 iff all obligations are
// Compiler-Proved or SMT-Verified; returns 1 on any counterexample, unknown, or failed check.
fn comp_verify_smt(out: u8[>..]&, only_prefix: const u8[:], solver_req: const u8[:],
                   timeout_ms: i64, json_mode: bool) -> i64 {
    if g_bce_fn_spans.len == 0 {
        var fi0: i64 = 0;
        while fi0 < g_ast_fns.len {
            if g_ast_fns[fi0].body != NO_ID { g_bce_fn_spans.push(bce_span_of_fn(fi0 as u32)); }
            fi0 += 1;
        }
    }
    var solver_path: u8[>..] = [];
    let has_solver = vsmt_find_solver(solver_req, solver_path);
    let solver_label = if solver_req.len > 0 { solver_req } else { "z3" };

    // Attribute BCE claim checks to source functions.
    var chk_owner: u32[>..] = [];
    var ci: i64 = 0;
    while ci < g_bce_claim_checks.len {
        let c = g_bce_claim_checks[ci];
        let w = bce_innermost_span(g_bce_fn_spans[..], c.fileidx, c.line);
        if w >= 0 { chk_owner.push(g_bce_fn_spans[w].fn_id); }
        else { chk_owner.push(c.fn_id); }
        ci += 1;
    }

    // Program-wide reachable FFI (Assumed tier).
    var all_seeds: u32[>..] = [];
    var spi0: i64 = 0;
    while spi0 < g_tc_specs.len {
        if (g_tc_specs[spi0].flags & SPF_LIVE) != 0 { all_seeds.push(spi0 as u32); }
        spi0 += 1;
    }
    var prog_ffi: u32[>..] = [];
    bce_collect_reachable_ffi(all_seeds[..], prog_ffi);

    // Select user functions.
    var sel_fns: u32[>..] = [];
    var fi: i64 = 0;
    while fi < g_ast_fns.len {
        let f = g_ast_fns[fi];
        let fid = fi as u32;
        if f.body == NO_ID || (f.flags & FNF_EXTERN) != 0 || (f.flags & FNF_SYNTH_MAIN) != 0 {
            fi += 1;
            continue;
        }
        let qn = ast_str(f.qname);
        if only_prefix.len > 0 {
            if !sh_starts_with(qn, only_prefix) { fi += 1; continue; }
        } else if bce_fn_is_stdlib(fid) {
            fi += 1;
            continue;
        }
        var has_act = (f.flags & FNF_CHECKFREE) != 0 || f.contracts_len > 0;
        var si: i64 = 0;
        while !has_act && si < g_tc_specs.len {
            if g_tc_specs[si].fn_id == fid && (g_tc_specs[si].flags & SPF_STALE) == 0 { has_act = true; }
            si += 1;
        }
        if has_act { sel_fns.push(fid); }
        fi += 1;
    }

    // Deduplicate BCE claim checks.
    var uniq_idx: i64[>..] = [];
    var ccnt: i64 = 0;
    while ccnt < g_bce_claim_checks.len {
        let c = g_bce_claim_checks[ccnt];
        let ow = chk_owner[ccnt];
        var dup = false;
        var uj: i64 = 0;
        while uj < uniq_idx.len {
            let ui = uniq_idx[uj];
            let prev = g_bce_claim_checks[ui];
            if chk_owner[ui] == ow && prev.fileidx == c.fileidx && prev.line == c.line &&
               prev.col == c.col && prev.kind == c.kind && prev.proven == c.proven &&
               ast_span_eq_str(prev.why, ast_str(c.why)) {
                dup = true;
                break;
            }
            uj += 1;
        }
        if !dup { uniq_idx.push(ccnt); }
        ccnt += 1;
    }

    var cnt_comp_proved: i64 = 0;
    var cnt_smt_verified: i64 = 0;
    var cnt_cex: i64 = 0;
    var cnt_unknown: i64 = 0;
    var cnt_failed: i64 = 0;

    // Build per-function results first so summary totals precede functions in JSON.
    var body_out: u8[>..] = [];
    var idx: i64 = 0;
    while idx < sel_fns.len {
        let fid = sel_fns[idx];
        let f = g_ast_fns[fid as i64];
        let path = if f.fileidx >= 0 && f.fileidx < g_prog_files.len { ast_str(g_prog_files[f.fileidx as i64].path) } else { "<input>" };

        // Pick primary live specialization for SMT translation.
        var primary_sp = NO_ID;
        var spi: i64 = 0;
        while spi < g_tc_specs.len {
            let sp = g_tc_specs[spi];
            if sp.fn_id == fid && (sp.flags & SPF_STALE) == 0 && sp.body != NO_ID {
                primary_sp = spi as u32;
                if (sp.flags & SPF_LIVE) != 0 { break; }
            }
            spi += 1;
        }

        // Run SMT modularly on every `ensures` clause (catches bugs even when callers
        // pass concrete constants, and discharges nonlinear/overflow-checked obligations).
        var smt_pool: u8[>..] = [];
        var smt_results: VsmtClauseRes[>..] = [];
        var smt_lines: u32[>..] = [];
        var ec: u32 = 0;
        while ec < f.contracts_len {
            let ct = g_ast_contracts[(f.contracts_off + ec) as i64];
            if ct.is_ensures {
                var bce_failed_here = false;
                var bce_proved_here = false;
                var ui: i64 = 0;
                while ui < uniq_idx.len {
                    let chk = g_bce_claim_checks[uniq_idx[ui]];
                    if chk_owner[uniq_idx[ui]] == fid && chk.kind == BCK_ENSURE && chk.line == ct.line {
                        if chk.proven { bce_proved_here = true; }
                        else { bce_failed_here = true; }
                    }
                    ui += 1;
                }
                var cdetail: u8[>..] = [];
                var cstatus = VSMT_UNKNOWN;
                if primary_sp != NO_ID {
                    cstatus = vsmt_verify_ensure_clause(fid, primary_sp, ct,
                                                        if has_solver { solver_path[..] } else { "" },
                                                        timeout_ms, cdetail);
                } else {
                    cdetail.append("no specialization available for SMT translation");
                }
                // If BCE already proved this clause and SMT couldn't model the body (e.g., loops/slices),
                // keep BCE's Compiler-Proved verdict; otherwise SMT's modular result (Verified / Counterexample / Unknown) stands.
                let use_smt = bce_failed_here || !bce_proved_here ||
                              cstatus == VSMT_SMT_VERIFIED || cstatus == VSMT_COUNTEREXAMPLE;
                if use_smt {
                    let no = smt_pool.len;
                    smt_pool.append(ast_str(ct.name));
                    let nl2 = smt_pool.len - no;
                    let eo = smt_pool.len;
                    bce_expr_text_into(smt_pool, ct.expr);
                    let el2 = smt_pool.len - eo;
                    let do2 = smt_pool.len;
                    smt_pool.append(cdetail[..]);
                    let dl2 = smt_pool.len - do2;
                    if cstatus == VSMT_SMT_VERIFIED { cnt_smt_verified += 1; }
                    else if cstatus == VSMT_COUNTEREXAMPLE { cnt_cex += 1; }
                    else { cnt_unknown += 1; }
                    smt_lines.push(ct.line);
                    smt_results.push(VsmtClauseRes {
                        name_o: no, name_l: nl2,
                        expr_o: eo, expr_l: el2,
                        detail_o: do2, detail_l: dl2,
                        line: ct.line, status: cstatus,
                    });
                }
            }
            ec += 1;
        }

        let fn_is_af = (f.flags & FNF_ABORTFREE) != 0;
        let fn_is_cf = (f.flags & FNF_CHECKFREE) != 0;

        if json_mode {
            if idx > 0 { body_out.push(','); }
            body_out.append("{\"name\":");
            bce_json_append(body_out, ast_str(f.qname));
            body_out.append(",\"file\":");
            bce_json_append(body_out, path);
            body_out.append(",\"line\":");
            sh_append_i64(body_out, f.line);
            body_out.append(",\"obligations\":[");
            var ob_cnt: i64 = 0;
            var ui: i64 = 0;
            while ui < uniq_idx.len {
                let cidx = uniq_idx[ui];
                let chk = g_bce_claim_checks[cidx];
                if chk_owner[cidx] != fid { ui += 1; continue; }
                var handled_smt = false;
                if chk.kind == BCK_ENSURE {
                    var sl: i64 = 0;
                    while sl < smt_lines.len {
                        if smt_lines[sl] == chk.line { handled_smt = true; break; }
                        sl += 1;
                    }
                }
                if handled_smt { ui += 1; continue; }
                let rt_guarded = !chk.proven &&
                    ((chk.kind == BCK_REQUIRE && !fn_is_af) ||
                     ((chk.kind == BCK_INDEX || chk.kind == BCK_SLICE || chk.kind == BCK_INDEX_CAST) && !fn_is_cf));
                if chk.proven { cnt_comp_proved += 1; }
                else if !rt_guarded { cnt_failed += 1; }
                if ob_cnt > 0 { body_out.push(','); }
                body_out.append("{\"tier\":");
                bce_json_append(body_out, if chk.proven { "Compiler-Proved" } else if rt_guarded { "Runtime-Guarded" } else { "Failed" });
                body_out.append(",\"kind\":");
                bce_json_append(body_out, bce_check_kind_str(chk.kind));
                body_out.append(",\"line\":");
                sh_append_i64(body_out, chk.line);
                body_out.append(",\"detail\":");
                bce_json_append(body_out, ast_str(chk.why));
                body_out.push('}');
                ob_cnt += 1;
                ui += 1;
            }
            var si2: i64 = 0;
            while si2 < smt_results.len {
                let sr = smt_results[si2];
                if ob_cnt > 0 { body_out.push(','); }
                body_out.append("{\"tier\":");
                if sr.status == VSMT_SMT_VERIFIED { bce_json_append(body_out, "SMT-Verified"); }
                else if sr.status == VSMT_COUNTEREXAMPLE { bce_json_append(body_out, "Counterexample"); }
                else { bce_json_append(body_out, "Unknown"); }
                body_out.append(",\"solver\":");
                bce_json_append(body_out, solver_label);
                body_out.append(",\"kind\":\"ensures\",\"clause\":");
                bce_json_append(body_out, smt_pool[sr.name_o..(sr.name_o + sr.name_l)]);
                body_out.append(",\"expr\":");
                bce_json_append(body_out, smt_pool[sr.expr_o..(sr.expr_o + sr.expr_l)]);
                body_out.append(",\"line\":");
                sh_append_i64(body_out, sr.line);
                body_out.append(",\"detail\":");
                bce_json_append(body_out, smt_pool[sr.detail_o..(sr.detail_o + sr.detail_l)]);
                body_out.push('}');
                ob_cnt += 1;
                si2 += 1;
            }
            body_out.append("]}");
        } else {
            body_out.append("fn ");
            body_out.append(ast_str(f.qname));
            body_out.append(" (");
            body_out.append(path);
            body_out.push(':');
            sh_append_i64(body_out, f.line);
            body_out.append(")\n");
            var ui: i64 = 0;
            while ui < uniq_idx.len {
                let cidx = uniq_idx[ui];
                let chk = g_bce_claim_checks[cidx];
                if chk_owner[cidx] != fid { ui += 1; continue; }
                var handled_smt = false;
                if chk.kind == BCK_ENSURE {
                    var sl: i64 = 0;
                    while sl < smt_lines.len {
                        if smt_lines[sl] == chk.line { handled_smt = true; break; }
                        sl += 1;
                    }
                }
                if handled_smt { ui += 1; continue; }
                let rt_guarded = !chk.proven &&
                    ((chk.kind == BCK_REQUIRE && !fn_is_af) ||
                     ((chk.kind == BCK_INDEX || chk.kind == BCK_SLICE || chk.kind == BCK_INDEX_CAST) && !fn_is_cf));
                if chk.proven { cnt_comp_proved += 1; }
                else if !rt_guarded { cnt_failed += 1; }
                body_out.append(if chk.proven { "  [Compiler-Proved] " } else if rt_guarded { "  [Runtime-Guarded] " } else { "  [Failed] " });
                body_out.append(bce_check_kind_str(chk.kind));
                body_out.append(" line ");
                sh_append_i64(body_out, chk.line);
                body_out.append(": ");
                body_out.append(ast_str(chk.why));
                body_out.push('\n');
                ui += 1;
            }
            var si2: i64 = 0;
            while si2 < smt_results.len {
                let sr = smt_results[si2];
                if sr.status == VSMT_SMT_VERIFIED {
                    body_out.append("  [SMT-Verified (");
                    body_out.append(solver_label);
                    body_out.append(")] ensures ");
                } else if sr.status == VSMT_COUNTEREXAMPLE {
                    body_out.append("  [Counterexample (");
                    body_out.append(solver_label);
                    body_out.append(")] ensures ");
                } else {
                    body_out.append("  [Unknown (");
                    body_out.append(solver_label);
                    body_out.append(")] ensures ");
                }
                if sr.name_l > 0 {
                    body_out.append(smt_pool[sr.name_o..(sr.name_o + sr.name_l)]);
                    body_out.append(": ");
                }
                body_out.append(smt_pool[sr.expr_o..(sr.expr_o + sr.expr_l)]);
                body_out.append(" (line ");
                sh_append_i64(body_out, sr.line);
                body_out.append(") -> ");
                body_out.append(smt_pool[sr.detail_o..(sr.detail_o + sr.detail_l)]);
                body_out.push('\n');
                si2 += 1;
            }
        }
        idx += 1;
    }

    // Check if any un-discharged BCE hard failure remains (excluding ensures handled by SMT).
    var undis_cf: i64 = 0;
    var cfi: i64 = 0;
    while cfi < g_bce_cf_fails.len {
        let cf = g_bce_cf_fails[cfi];
        let msg = ast_str(cf.msg);
        if sh_find_sub(msg, 0, "ensures ") >= 0 && sh_find_sub(msg, 0, "failed:") >= 0 {
            // Covered by SMT results above (counted in cnt_cex / cnt_unknown if not discharged).
        } else {
            undis_cf += 1;
        }
        cfi += 1;
    }

    let ok_all = cnt_cex == 0 && cnt_unknown == 0 && cnt_failed == 0 && undis_cf == 0 && !g_bce_budget_hit;

    if json_mode {
        out.append("{\"ok\":");
        out.append(if ok_all { "true" } else { "false" });
        out.append(",\"solver\":");
        bce_json_append(out, solver_label);
        out.append(",\"summary\":{\"compiler_proved\":");
        sh_append_i64(out, cnt_comp_proved);
        out.append(",\"smt_verified\":");
        sh_append_i64(out, cnt_smt_verified);
        out.append(",\"counterexamples\":");
        sh_append_i64(out, cnt_cex);
        out.append(",\"unknown\":");
        sh_append_i64(out, cnt_unknown);
        out.append(",\"failed\":");
        sh_append_i64(out, cnt_failed + undis_cf);
        out.append(",\"assumed_ffi\":");
        sh_append_i64(out, prog_ffi.len);
        out.append("},\"assumed_ffi\":[");
        var pfi: i64 = 0;
        while pfi < prog_ffi.len {
            let ef = g_ast_fns[prog_ffi[pfi] as i64];
            if pfi > 0 { out.push(','); }
            out.append("{\"tier\":\"Assumed (FFI)\",\"name\":");
            bce_json_append(out, ast_str(ef.qname));
            out.append(",\"line\":");
            sh_append_i64(out, ef.line);
            out.push('}');
            pfi += 1;
        }
        out.append("],\"functions\":[");
        out.append(body_out[..]);
        out.append("]}\n");
    } else {
        out.append(body_out[..]);
        if prog_ffi.len > 0 {
            out.append("assumed_ffi:\n");
            var pfi: i64 = 0;
            while pfi < prog_ffi.len {
                let ef = g_ast_fns[prog_ffi[pfi] as i64];
                out.append("  [Assumed (FFI)] extern fn ");
                out.append(ast_str(ef.qname));
                out.push('\n');
                pfi += 1;
            }
        }
        out.append("summary: compiler_proved=");
        sh_append_i64(out, cnt_comp_proved);
        out.append(" smt_verified=");
        sh_append_i64(out, cnt_smt_verified);
        out.append(" counterexamples=");
        sh_append_i64(out, cnt_cex);
        out.append(" unknown=");
        sh_append_i64(out, cnt_unknown);
        out.append(" failed=");
        sh_append_i64(out, cnt_failed + undis_cf);
        out.append(" assumed_ffi=");
        sh_append_i64(out, prog_ffi.len);
        out.push('\n');
    }
    return if ok_all { 0 } else { 1 };
}
