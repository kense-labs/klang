// Pure-K self-hosted compiler — BCE term extraction, condition facts,
// judging/checkfree diagnostics, prescan (`BceMark`), and static loop/step
// pattern recognizers (`src/bce.h` expression & pattern layer).

import strutil;
import .token;
import .ast;
import .dump;
import .builtins;
import .tc_state;
import .tc_types;
import .bce_domain;

// ============================================================================
// Common AST / Call / VarDecl Helpers
// ============================================================================

fn bce_cast_totype(ac_nid: u32) -> u32 {
    if ac_nid == NO_ID { return NO_ID; }
    if ac_nid < g_tc_nsym.len && g_tc_nsym[ac_nid as i64] != NO_ID {
        return g_tc_nsym[ac_nid as i64];
    }
    return bce_node_ty(ac_nid);
}

fn bce_has_cinfo(nid: u32) -> bool {
    if nid == NO_ID || nid >= g_tc_nflags.len { return false; }
    return (g_tc_nflags[nid as i64] & TCNF_HAS_CINFO) != 0 &&
           g_tc_naux[nid as i64] < g_tc_calls.len;
}

fn bce_call_builtin(nid: u32) -> i8 {
    if nid == NO_ID || nid >= g_tc_nbi.len { return B_NONE; }
    return g_tc_nbi[nid as i64];
}

fn bce_call_defaultinit(nid: u32) -> u32 {
    if nid == NO_ID || nid >= g_tc_nflags.len { return NO_ID; }
    if bce_has_cinfo(nid) {
        let di = g_tc_calls[g_tc_naux[nid as i64] as i64].default_init;
        if di != NO_ID && di < g_ast_nodes.len { return di; }
    }
    if (g_tc_nflags[nid as i64] & TCNF_HAS_DEFAULTINIT) != 0 && !bce_has_cinfo(nid) {
        let aux = g_tc_naux[nid as i64];
        if aux != NO_ID && aux < g_ast_nodes.len { return aux; }
    }
    return NO_ID;
}

fn bce_call_push_argnodes(call_nid: u32, dst: u32[>..<]&) {
    let n = g_ast_nodes[call_nid as i64];
    if bce_has_cinfo(call_nid) {
        let ci = g_tc_calls[g_tc_naux[call_nid as i64] as i64];
        if ci.val_args_len > 0 {
            var i: u32 = 0;
            while i < ci.val_args_len {
                dst.push(g_tc_call_args[(ci.val_args_off + i) as i64]);
                i += 1;
            }
            return;
        }
    }
    if n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_DOT {
        dst.push(g_ast_nodes[n.a as i64].a);
    }
    let cd = g_ast_calls[n.b as i64];
    var i: u32 = 0;
    while i < cd.args_len {
        dst.push(g_ast_node_ids[(cd.args_off + i) as i64]);
        i += 1;
    }
}

fn bce_call_first_arg(call_nid: u32) -> u32 {
    let n = g_ast_nodes[call_nid as i64];
    if bce_has_cinfo(call_nid) {
        let ci = g_tc_calls[g_tc_naux[call_nid as i64] as i64];
        if ci.val_args_len > 0 { return g_tc_call_args[ci.val_args_off as i64]; }
    }
    if n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_DOT {
        return g_ast_nodes[n.a as i64].a;
    }
    let cd = g_ast_calls[n.b as i64];
    if cd.args_len > 0 { return g_ast_node_ids[cd.args_off as i64]; }
    return NO_ID;
}

fn bce_vardecl_def_count(nid: u32) -> u32 {
    let vd = g_ast_vardecls[g_ast_nodes[nid as i64].b as i64];
    if vd.destruct_len > 0 { return vd.destruct_len; }
    if vd.names_len > 1 { return vd.names_len; }
    return if g_tc_nsym[nid as i64] != NO_ID { 1 } else { 0 };
}

fn bce_vardecl_def_at(nid: u32, idx: u32) -> u32 {
    let vd = g_ast_vardecls[g_ast_nodes[nid as i64].b as i64];
    if vd.destruct_len > 0 || vd.names_len > 1 {
        let voff = g_tc_naux[nid as i64];
        if voff != NO_ID && (voff + idx) < g_tc_var_ids.len {
            return g_tc_var_ids[(voff + idx) as i64];
        }
        return NO_ID;
    }
    return g_tc_nsym[nid as i64];
}

fn bce_inline_arg(st_nid: u32) -> bool {
    if st_nid == NO_ID || g_ast_nodes[st_nid as i64].kind != NK_VARDECL { return false; }
    return (g_tc_nflags[st_nid as i64] & TCNF_INLINE_ARG) != 0;
}

fn bce_in_inline_arg(vd_nid: u32) -> bool {
    if !bce_inline_arg(vd_nid) || g_bce_inlined.len == 0 { return false; }
    let ib = g_bce_inlined[g_bce_inlined.len - 1];
    let body = g_ast_nodes[ib as i64].c;
    if body == NO_ID { return false; }
    let bn = g_ast_nodes[body as i64];
    var i: u32 = 0;
    while i < bn.b {
        if g_ast_node_ids[(bn.a + i) as i64] == vd_nid { return true; }
        i += 1;
    }
    return false;
}

fn bce_structlit_init_for(sl_nid: u32, fname: AstSpan) -> u32 {
    let sl = g_ast_slits[g_ast_nodes[sl_nid as i64].b as i64];
    var i: u32 = 0;
    while i < sl.inits_len {
        let ini = g_ast_inits[(sl.inits_off + i) as i64];
        if ast_span_eq(ini.name, fname) { return ini.val; }
        i += 1;
    }
    return NO_ID;
}

// ============================================================================
// Derived Term Memoization & Effectful Terms
// ============================================================================

fn bce_is_effectful(nid: u32) -> bool {
    var i: i64 = 0;
    while i < g_bce_effterms.len {
        if g_bce_effterms[i] == nid { return true; }
        i += 1;
    }
    return false;
}

fn bce_mark_effectful(nid: u32) {
    if nid == NO_ID { return; }
    if !bce_is_effectful(nid) { g_bce_effterms.push(nid); }
}

fn bce_derived_clear() {
    g_bce_der_tag += 1;
    if g_bce_der_tag == 0 {
        var i: i64 = 0;
        while i < DER_HT_SIZE { g_bce_der_ep[i] = 0; i += 1; }
        g_bce_der_tag = 1;
    }
}

fn bce_der_slot(nid: u32) -> i64 {
    let h = ((nid as u64) * 2654435761) & DER_HT_MASK;
    var s = h as i64;
    var p: i64 = 0;
    while p < DER_HT_SIZE {
        if g_bce_der_ep[s] != g_bce_der_tag || g_bce_der_nid[s] == nid { return s; }
        s = (s + 1) & (DER_HT_SIZE - 1);
        p += 1;
    }
    return -1;
}

fn bce_derived_lookup(nid: u32) -> bool, BceTerm {
    if g_bce_no_derived || g_bce_mode == BM_KILLS || nid == NO_ID || g_bce_der_tag == 0 {
        return false, BceTerm {};
    }
    let s = bce_der_slot(nid);
    if s >= 0 && g_bce_der_ep[s] == g_bce_der_tag && g_bce_der_nid[s] == nid {
        if g_bce_der_gen[s] < 0 { return false, BceTerm {}; }
        if g_bce_der_gen[s] == g_bce_nextgen { return true, g_bce_der_term[s]; }
        return true, BceTerm {};
    }
    return false, BceTerm {};
}

fn bce_derived_store(nid: u32, t: BceTerm) {
    if g_bce_no_derived || nid == NO_ID || g_bce_der_tag == 0 { return; }
    let s = bce_der_slot(nid);
    if s < 0 { return; }
    if g_bce_probing {
        g_bce_probe_undo.push(BceDerivedUndo {
            slot: s as i32,
            nid:  g_bce_der_nid[s],
            ep:   g_bce_der_ep[s],
            gen:  g_bce_der_gen[s],
            term: g_bce_der_term[s],
        });
    }
    g_bce_der_nid[s] = nid;
    g_bce_der_ep[s] = g_bce_der_tag;
    g_bce_der_gen[s] = g_bce_nextgen;
    g_bce_der_term[s] = t;
}

fn bce_derived_erase(nid: u32) {
    if nid == NO_ID || g_bce_der_tag == 0 { return; }
    let s = bce_der_slot(nid);
    if s < 0 || g_bce_der_ep[s] != g_bce_der_tag || g_bce_der_nid[s] != nid { return; }
    if g_bce_probing {
        g_bce_probe_undo.push(BceDerivedUndo {
            slot: s as i32,
            nid:  g_bce_der_nid[s],
            ep:   g_bce_der_ep[s],
            gen:  g_bce_der_gen[s],
            term: g_bce_der_term[s],
        });
    }
    g_bce_der_gen[s] = -1;
}

fn bce_compound_sum(as_nid: u32) -> u32 {
    var i: i64 = 0;
    while i < g_bce_comp_keys.len {
        if g_bce_comp_keys[i] == as_nid { return g_bce_comp_vals[i]; }
        i += 1;
    }
    let an = g_ast_nodes[as_nid as i64];
    let op = if an.op == TK_PLUSEQ { TK_PLUS } else { TK_MINUS };
    let bn = ast_new_node(AstNode {
        kind:    NK_BINARY,
        op:      op,
        fileidx: an.fileidx,
        line:    an.line,
        col:     an.col,
        a:       an.a,
        b:       an.b,
    });
    tc_ensure_node_tables();
    bce_ensure_node_tables();
    tc_set_node_ty(bn, bce_node_ty(an.a));
    g_bce_comp_keys.push(as_nid);
    g_bce_comp_vals.push(bn);
    return bn;
}

// ============================================================================
// ReturnsTo (matching `src/clone.h:681` / `opt_returns_to`)
// ============================================================================

recursive fn bce_returns_to(nid: u32, fn_id: u32) -> bool {
    if nid == NO_ID { return false; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_RETURN { return g_tc_naux[nid as i64] == fn_id; }
    if k == NK_FUNVAL || k == NK_FNDECL { return false; }
    if k == NK_BLOCK {
        var i: u32 = 0;
        while i < n.b {
            if bce_returns_to(g_ast_node_ids[(n.a + i) as i64], fn_id) { return true; }
            i += 1;
        }
        return bce_returns_to(n.c, fn_id);
    }
    if k == NK_INLINEBLOCK { return bce_returns_to(n.c, fn_id); }
    if k == NK_EARLYBLOCK || k == NK_LOOPEXPR || k == NK_DEFER {
        return bce_returns_to(n.a, fn_id);
    }
    if k == NK_IFEXPR {
        return bce_returns_to(n.a, fn_id) || bce_returns_to(n.b, fn_id) || bce_returns_to(n.c, fn_id);
    }
    if k == NK_WHILE {
        return bce_returns_to(n.a, fn_id) || bce_returns_to(n.b, fn_id);
    }
    if k == NK_FORLOOP {
        let fd = g_ast_fors[n.b as i64];
        return bce_returns_to(fd.iter, fn_id) || bce_returns_to(fd.body, fn_id);
    }
    if k == NK_MATCHEXPR {
        if bce_returns_to(n.a, fn_id) { return true; }
        var i: u32 = 0;
        while i < n.c {
            let arm = g_ast_arms[(n.b + i) as i64];
            if bce_returns_to(arm.body, fn_id) { return true; }
            i += 1;
        }
        return false;
    }
    if k == NK_CALL {
        if bce_has_cinfo(nid) {
            let ci = g_tc_calls[g_tc_naux[nid as i64] as i64];
            if ci.val_args_len > 0 {
                if n.a != NO_ID && g_ast_nodes[n.a as i64].kind != NK_DOT {
                    if bce_returns_to(n.a, fn_id) { return true; }
                }
                var i: u32 = 0;
                while i < ci.val_args_len {
                    if bce_returns_to(g_tc_call_args[(ci.val_args_off + i) as i64], fn_id) { return true; }
                    i += 1;
                }
            } else {
                if bce_returns_to(n.a, fn_id) { return true; }
                let cd = g_ast_calls[n.b as i64];
                var i: u32 = 0;
                while i < cd.args_len {
                    if bce_returns_to(g_ast_node_ids[(cd.args_off + i) as i64], fn_id) { return true; }
                    i += 1;
                }
            }
            if bce_returns_to(ci.fv_body, fn_id) { return true; }
        } else {
            if bce_returns_to(n.a, fn_id) { return true; }
            let cd = g_ast_calls[n.b as i64];
            var i: u32 = 0;
            while i < cd.args_len {
                if bce_returns_to(g_ast_node_ids[(cd.args_off + i) as i64], fn_id) { return true; }
                i += 1;
            }
            if bce_returns_to(bce_call_defaultinit(nid), fn_id) { return true; }
        }
        return false;
    }
    if k == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        var i: u32 = 0;
        while i < vd.inits_len {
            if bce_returns_to(g_ast_node_ids[(vd.inits_off + i) as i64], fn_id) { return true; }
            i += 1;
        }
        return false;
    }
    if k == NK_ASSIGN || k == NK_BINARY || k == NK_INDEX || k == NK_RANGEEXPR {
        return bce_returns_to(n.a, fn_id) || bce_returns_to(n.b, fn_id);
    }
    if k == NK_SLICEEXPR {
        return bce_returns_to(n.a, fn_id) || bce_returns_to(n.b, fn_id) || bce_returns_to(n.c, fn_id);
    }
    if k == NK_UNARY || k == NK_DOT || k == NK_ASCAST || k == NK_INCDEC || k == NK_BREAK {
        return bce_returns_to(n.a, fn_id);
    }
    if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG1) != 0 { return bce_returns_to(n.c, fn_id); }
        if (n.flags & NF_FLAG0) != 0 { return bce_returns_to(n.a, fn_id) || bce_returns_to(n.b, fn_id); }
        var i: u32 = 0;
        while i < n.b {
            if bce_returns_to(g_ast_node_ids[(n.a + i) as i64], fn_id) { return true; }
            i += 1;
        }
        return false;
    }
    if k == NK_STRUCTLIT {
        let sl = g_ast_slits[n.b as i64];
        var i: u32 = 0;
        while i < sl.inits_len {
            if bce_returns_to(g_ast_inits[(sl.inits_off + i) as i64].val, fn_id) { return true; }
            i += 1;
        }
        return bce_returns_to(sl.spread, fn_id);
    }
    return false;
}

// ============================================================================
// Term Extraction (`TermOf`, `LenTermOf`, `MulTerm`, `QuotTerm`, etc.)
// ============================================================================

fn bce_len_term_of(obj: u32) -> BceTerm {
    if obj == NO_ID { return BceTerm {}; }
    var t = bce_node_ty(obj);
    if t != NO_ID && g_ast_types[t as i64].kind == TY_REF { t = g_ast_types[t as i64].sub; }
    if t != NO_ID && g_ast_types[t as i64].kind == TY_ARRAY && g_ast_types[t as i64].akind == AK_FIXED {
        let sz = bce_arr_size(t);
        if sz >= 0 { return BceTerm { ok: true, b: bce_zero(), off: sz }; }
    }
    if g_ast_nodes[obj as i64].kind == NK_IDENT {
        let vid = g_tc_nsym[obj as i64];
        if vid != NO_ID && vid < g_tc_vars.len {
            var vt = g_tc_vars[vid as i64].type_id;
            if vt != NO_ID && g_ast_types[vt as i64].kind == TY_REF { vt = g_ast_types[vt as i64].sub; }
            if vt != NO_ID && g_ast_types[vt as i64].kind == TY_ARRAY && g_ast_types[vt as i64].akind == AK_FIXED {
                let sz = bce_arr_size(vt);
                if sz >= 0 { return BceTerm { ok: true, b: bce_zero(), off: sz }; }
            }
        }
    }
    let pid = bce_place_of(obj);
    if pid >= 0 { return BceTerm { ok: true, b: bce_len_base(pid), off: 0 }; }
    return BceTerm {};
}

fn bce_type_range_term(nid: u32) -> BceTerm {
    if g_bce_mode == BM_KILLS { return BceTerm {}; }
    let tid = bce_node_ty(nid);
    if tid == NO_ID || g_ast_types[tid as i64].kind != TY_INT { return BceTerm {}; }
    let st = g_ast_types[tid as i64].storage;
    if st == IS_VARINT || bce_int_bits(st) >= 64 { return BceTerm {}; }
    let lo, hi = bce_int_range(st);
    return bce_ival_term(tid, lo, hi);
}

fn bce_scaled_term(tid: u32, x: BceTerm, m: i64) -> BceTerm {
    let xi = bce_bounds_of(x);
    if !xi.ok { return BceTerm {}; }
    let ok1, lo = bce_mul_in(xi.lo, m);
    let ok2, hi = bce_mul_in(xi.hi, m);
    if !ok1 || !ok2 || !bce_fits_type(tid, lo, hi) { return BceTerm {}; }
    if x.b.kind == BK_ZERO { return bce_ival_term(tid, lo, hi); }
    if m == 1 { return x; }
    var i: i64 = 0;
    while i < g_bf_lins.len {
        let e = g_bf_lins[i];
        if !e.quot && e.m == m && bce_base_eq(e.x.b, x.b) {
            let dok, d = bce_mul_in(x.off - e.x.off, m);
            if dok && bce_small_off(d) {
                return BceTerm { ok: true, b: bce_tmp_b(e.tmp), off: d };
            }
        }
        i += 1;
    }
    let r = bce_ival_term(tid, lo, hi);
    if !r.ok { return BceTerm {}; }
    if xi.lo >= 0 { bce_add_fact_b(x.b, r.b, bce_sat_sub(0, x.off)); }
    bce_lin_relate(BceLin { tmp: r.b.id, x: x, m: m, quot: false, exact: true });
    return r;
}

fn bce_narrow_step_term(tid: u32, x: BceTerm, d: i64) -> BceTerm {
    if g_bce_mode == BM_KILLS || !bce_cmp_admissible(x) { return BceTerm {}; }
    let lo, hi = bce_int_range(g_ast_types[tid as i64].storage);
    if d <= lo - hi - 1 || d >= hi - lo + 1 { return BceTerm {}; }
    let off = bce_sat_add(x.off, d);
    if !bce_small_off(off) { return BceTerm {}; }
    let s = bce_ival_term(tid, lo, hi);
    if !s.ok { return BceTerm {}; }
    let fits = if d >= 0 { bce_query(x.b, bce_zero(), bce_sat_sub(hi, off)) }
               else { bce_query(bce_zero(), x.b, bce_sat_sub(off, lo)) };
    if d >= 0 || fits { bce_add_fact_b(s.b, x.b, off); }
    if d <= 0 || fits { bce_add_fact_b(x.b, s.b, bce_sat_sub(0, off)); }
    return s;
}

fn bce_ival_sum_term(bin_nid: u32, lt: BceTerm, rt: BceTerm) -> BceTerm {
    if g_bce_mode == BM_KILLS { return BceTerm {}; }
    let li = bce_bounds_of(lt);
    let ri = bce_bounds_of(rt);
    if !li.ok || !ri.ok { return BceTerm {}; }
    let minus = g_ast_nodes[bin_nid as i64].op == TK_MINUS;
    let lo = if minus { li.lo - ri.hi } else { li.lo + ri.lo };
    let hi = if minus { li.hi - ri.lo } else { li.hi + ri.hi };
    if lo < -BCE_CCAP || hi > BCE_CCAP { return BceTerm {}; }
    let ty = bce_op_type(bin_nid);
    if g_ast_types[ty as i64].storage == IS_I64 && lt.b.kind != BK_ZERO && rt.b.kind != BK_ZERO {
        let off = if minus { bce_sat_sub(lt.off, rt.off) } else { bce_sat_add(lt.off, rt.off) };
        if bce_small_off(off) {
            if minus && bce_base_eq(lt.b, rt.b) {
                return BceTerm { ok: true, b: bce_zero(), off: off };
            }
            let alo0 = li.lo - lt.off;
            let ahi0 = li.hi - lt.off;
            let blo0 = ri.lo - rt.off;
            let bhi0 = ri.hi - rt.off;
            var a = lt.b;
            var b = rt.b;
            var alo = alo0;
            var ahi = ahi0;
            var blo = blo0;
            var bhi = bhi0;
            if !minus && bce_base_lt(b, a) {
                a = rt.b;
                b = lt.b;
                alo = blo0;
                ahi = bhi0;
                blo = alo0;
                bhi = ahi0;
            }
            var si: i64 = 0;
            while si < g_bf_sums.len {
                let e = g_bf_sums[si];
                if e.minus == minus && bce_base_eq(e.a, a) && bce_base_eq(e.b, b) {
                    return BceTerm { ok: true, b: bce_tmp_b(e.tmp), off: off };
                }
                si += 1;
            }
            let slo = if minus { alo - bhi } else { alo + blo };
            let shi = if minus { ahi - blo } else { ahi + bhi };
            if slo >= -BCE_CCAP && shi <= BCE_CCAP {
                let s = bce_ival_term(ty, slo, shi);
                if s.ok {
                    if minus {
                        if blo >= 0 {
                            let step = if blo < BCE_OFFCAP { blo } else { 0 };
                            bce_add_fact_b(s.b, a, bce_sat_sub(0, step));
                        }
                        if bhi <= 0 {
                            let step = if bhi > -BCE_OFFCAP { bhi } else { 0 };
                            bce_add_fact_b(a, s.b, step);
                        }
                        if bce_query(b, a, -1) {
                            bce_add_fact_b(bce_zero(), s.b, -1);
                        } else if bce_query(b, a, 0) {
                            bce_add_fact_b(bce_zero(), s.b, 0);
                        }
                        let plo = -bhi;
                        let phi = -blo;
                        if bce_small_off(plo) && bce_small_off(phi) && bce_small_off(phi - plo) {
                            bce_add_fact_b(s.b, a, phi);
                            bce_add_fact_b(a, s.b, bce_sat_sub(0, plo));
                        }
                    } else {
                        if blo >= 0 {
                            let step = if blo < BCE_OFFCAP { blo } else { 0 };
                            bce_add_fact_b(a, s.b, bce_sat_sub(0, step));
                        }
                        if bhi <= 0 {
                            let step = if bhi > -BCE_OFFCAP { bhi } else { 0 };
                            bce_add_fact_b(s.b, a, step);
                        }
                        if alo >= 0 {
                            let step = if alo < BCE_OFFCAP { alo } else { 0 };
                            bce_add_fact_b(b, s.b, bce_sat_sub(0, step));
                        }
                        if ahi <= 0 {
                            let step = if ahi > -BCE_OFFCAP { ahi } else { 0 };
                            bce_add_fact_b(s.b, b, step);
                        }
                        if bce_small_off(blo) && bce_small_off(bhi) && bce_small_off(bhi - blo) {
                            bce_add_fact_b(s.b, a, bhi);
                            bce_add_fact_b(a, s.b, bce_sat_sub(0, blo));
                        }
                        if bce_small_off(alo) && bce_small_off(ahi) && bce_small_off(ahi - alo) {
                            bce_add_fact_b(s.b, b, ahi);
                            bce_add_fact_b(b, s.b, bce_sat_sub(0, alo));
                        }
                    }
                    bce_sum_relate(BceSum { tmp: s.b.id, a: a, b: b, minus: minus });
                    return BceTerm { ok: true, b: s.b, off: off };
                }
            }
        }
    }
    let s = bce_ival_term(ty, lo, hi);
    if !s.ok { return BceTerm {}; }
    if minus {
        let plo = -ri.hi;
        let phi = -ri.lo;
        if bce_small_off(plo) && bce_small_off(phi) && bce_small_off(phi - plo) {
            bce_add_fact_b(s.b, lt.b, bce_sat_add(lt.off, phi));
            bce_add_fact_b(lt.b, s.b, bce_sat_sub(0, bce_sat_add(lt.off, plo)));
        }
    } else {
        if bce_small_off(ri.lo) && bce_small_off(ri.hi) && bce_small_off(ri.hi - ri.lo) {
            bce_add_fact_b(s.b, lt.b, bce_sat_add(lt.off, ri.hi));
            bce_add_fact_b(lt.b, s.b, bce_sat_sub(0, bce_sat_add(lt.off, ri.lo)));
        }
        if bce_small_off(li.lo) && bce_small_off(li.hi) && bce_small_off(li.hi - li.lo) {
            bce_add_fact_b(s.b, rt.b, bce_sat_add(rt.off, li.hi));
            bce_add_fact_b(rt.b, s.b, bce_sat_sub(0, bce_sat_add(rt.off, li.lo)));
        }
    }
    return s;
}

recursive fn bce_term_of(nid: u32) -> BceTerm {
    if nid == NO_ID { return BceTerm {}; }
    if g_ast_nodes[nid as i64].kind == NK_CALL || g_ast_nodes[nid as i64].kind == NK_INLINEBLOCK {
        let hit, cached = bce_derived_lookup(nid);
        if hit { return cached; }
    }
    if bce_is_effectful(nid) { return BceTerm {}; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_INTLIT {
        let iv = g_ast_i64s[n.a as i64];
        if (n.flags & NF_FLAG0) != 0 || iv >= BCE_CCAP || iv <= -BCE_CCAP { return BceTerm {}; }
        return BceTerm { ok: true, b: bce_zero(), off: iv };
    }
    if k == NK_IDENT {
        let vid = g_tc_nsym[nid as i64];
        if !bce_int_base_var(vid) { return BceTerm {}; }
        return BceTerm { ok: true, b: bce_var_base(vid), off: 0 };
    }
    if k == NK_DOT {
        if nid < g_tc_nbi.len && g_tc_nbi[nid as i64] == B_LEN {
            return bce_len_term_of(n.a);
        }
        let okf, sv, fi, ft = bce_track_field(nid);
        if okf { return BceTerm { ok: true, b: bce_field_base(sv, fi, ft), off: 0 }; }
    }
    if k == NK_BINARY {
        let op = n.op;
        if op == TK_PLUS || op == TK_MINUS {
            let t = bce_op_type(nid);
            if !bce_machine_int(t) { return BceTerm {}; }
            var lt = bce_term_of(n.a);
            var rt = bce_term_of(n.b);
            if !lt.ok || !rt.ok { return BceTerm {}; }
            if op == TK_PLUS && lt.b.kind == BK_ZERO {
                let sw = lt;
                lt = rt;
                rt = sw;
            }
            if rt.b.kind != BK_ZERO {
                if g_bce_mode == BM_KILLS { return BceTerm {}; }
                let hit, cached = bce_derived_lookup(nid);
                if hit { return cached; }
                let r = bce_ival_sum_term(nid, lt, rt);
                bce_derived_store(nid, r);
                return r;
            }
            if g_ast_types[t as i64].storage != IS_I64 {
                if g_bce_mode == BM_KILLS { return BceTerm {}; }
                let hit, cached = bce_derived_lookup(nid);
                if hit { return cached; }
                let d = if op == TK_PLUS { rt.off } else { bce_sat_sub(0, rt.off) };
                let r = bce_narrow_step_term(t, lt, d);
                bce_derived_store(nid, r);
                return r;
            }
            let off = if op == TK_PLUS { bce_sat_add(lt.off, rt.off) } else { bce_sat_sub(lt.off, rt.off) };
            if off == BCE_INF { return BceTerm {}; }
            if lt.b.kind != BK_ZERO && !bce_small_off(off) { return BceTerm {}; }
            return BceTerm { ok: true, b: lt.b, off: off };
        }
        if op == TK_MUL {
            if g_bce_mode == BM_KILLS { return BceTerm {}; }
            let hit, cached = bce_derived_lookup(nid);
            if hit { return cached; }
            let r = bce_mul_term(nid);
            bce_derived_store(nid, r);
            return r;
        }
        if op == TK_SHL {
            if g_bce_mode == BM_KILLS { return BceTerm {}; }
            let hit, cached = bce_derived_lookup(nid);
            if hit { return cached; }
            let r = bce_shl_term(nid);
            bce_derived_store(nid, r);
            return r;
        }
        if op == TK_MOD || op == TK_BITAND {
            if g_bce_mode == BM_KILLS { return BceTerm {}; }
            let hit, cached = bce_derived_lookup(nid);
            if hit { return cached; }
            let r = bce_ranged_op_term(nid);
            bce_derived_store(nid, r);
            return r;
        }
        if op == TK_DIV || op == TK_SHR {
            if g_bce_mode == BM_KILLS { return BceTerm {}; }
            let hit, cached = bce_derived_lookup(nid);
            if hit { return cached; }
            let r = bce_quot_term(nid);
            bce_derived_store(nid, r);
            return r;
        }
    }
    if k == NK_ASCAST {
        if g_bce_mode == BM_KILLS { return BceTerm {}; }
        let hit, cached = bce_derived_lookup(nid);
        if hit { return cached; }
        var r = bce_cast_term(nid);
        if !r.ok { r = bce_index_type_term(bce_cast_totype(nid)); }
        bce_derived_store(nid, r);
        return r;
    }
    if k == NK_INLINEBLOCK {
        let t = bce_block_value_term(n.c, n.a);
        if t.ok || !bce_is_index_t(bce_node_ty(nid)) { return t; }
    } else if k == NK_BLOCK {
        let t = bce_block_value_term(nid, NO_ID);
        if t.ok || !bce_is_index_t(bce_node_ty(nid)) { return t; }
    }
    if k == NK_INDEX || k == NK_DOT || k == NK_CALL {
        if g_bce_mode == BM_KILLS { return BceTerm {}; }
        let hit, cached = bce_derived_lookup(nid);
        if hit { return cached; }
        let nty = bce_node_ty(nid);
        let r = if bce_is_index_t(nty) { bce_index_type_term(nty) } else { bce_type_range_term(nid) };
        bce_derived_store(nid, r);
        return r;
    }
    if k == NK_IFEXPR && !bce_is_index_t(bce_node_ty(nid)) {
        let hit, cached = bce_derived_lookup(nid);
        return if hit { cached } else { BceTerm {} };
    }
    if bce_is_index_t(bce_node_ty(nid)) {
        if g_bce_mode == BM_KILLS { return BceTerm {}; }
        let hit, cached = bce_derived_lookup(nid);
        if hit { return cached; }
        let r = bce_index_type_term(bce_node_ty(nid));
        bce_derived_store(nid, r);
        return r;
    }
    return BceTerm {};
}

recursive fn bce_mul_term(bin_nid: u32) -> BceTerm {
    if g_bce_mode == BM_KILLS { return BceTerm {}; }
    let t = bce_op_type(bin_nid);
    if !bce_machine_int(t) { return BceTerm {}; }
    let bn = g_ast_nodes[bin_nid as i64];
    let lt = bce_term_of(bn.a);
    let rt = bce_term_of(bn.b);
    if !lt.ok || !rt.ok { return BceTerm {}; }
    if rt.b.kind == BK_ZERO && rt.off >= 1 { return bce_scaled_term(t, lt, rt.off); }
    if lt.b.kind == BK_ZERO && lt.off >= 1 { return bce_scaled_term(t, rt, lt.off); }
    let li = bce_bounds_of(lt);
    let ri = bce_bounds_of(rt);
    if !li.ok || !ri.ok { return BceTerm {}; }
    let ok0, c0 = bce_mul_in(li.lo, ri.lo);
    let ok1, c1 = bce_mul_in(li.lo, ri.hi);
    let ok2, c2 = bce_mul_in(li.hi, ri.lo);
    let ok3, c3 = bce_mul_in(li.hi, ri.hi);
    if !ok0 || !ok1 || !ok2 || !ok3 { return BceTerm {}; }
    var lo = c0;
    var hi = c0;
    if c1 < lo { lo = c1; }
    if c1 > hi { hi = c1; }
    if c2 < lo { lo = c2; }
    if c2 > hi { hi = c2; }
    if c3 < lo { lo = c3; }
    if c3 > hi { hi = c3; }
    return bce_ival_term(t, lo, hi);
}

recursive fn bce_shl_term(bin_nid: u32) -> BceTerm {
    if g_bce_mode == BM_KILLS { return BceTerm {}; }
    let t = bce_op_type(bin_nid);
    if !bce_machine_int(t) { return BceTerm {}; }
    let bn = g_ast_nodes[bin_nid as i64];
    let kt = bce_term_of(bn.b);
    if !kt.ok || kt.b.kind != BK_ZERO { return BceTerm {}; }
    let k = kt.off & (bce_int_bits(g_ast_types[t as i64].storage) - 1);
    if k >= 60 { return BceTerm {}; }
    let xt = bce_term_of(bn.a);
    if !xt.ok { return BceTerm {}; }
    return bce_scaled_term(t, xt, 1 << k);
}

recursive fn bce_ranged_op_term(bin_nid: u32) -> BceTerm {
    if g_bce_mode == BM_KILLS { return BceTerm {}; }
    let t = bce_op_type(bin_nid);
    if t == NO_ID || g_ast_types[t as i64].kind != TY_INT || g_ast_types[t as i64].storage == IS_VARINT {
        return BceTerm {};
    }
    let bn = g_ast_nodes[bin_nid as i64];
    let rt = bce_term_of(bn.b);
    if !rt.ok { return BceTerm {}; }
    let m = bce_tmp_base();
    if bn.op == TK_MOD {
        bce_add_fact_b(bce_zero(), m, 0);
        if bce_cmp_admissible(rt) && bce_no_wrap(rt, g_ast_types[t as i64].storage) && bce_query(bce_zero(), rt.b, rt.off) {
            bce_add_fact_b(m, rt.b, bce_sat_sub(rt.off, 1));
        } else if rt.b.kind == BK_ZERO && rt.off < 0 {
            bce_add_fact_b(m, bce_zero(), bce_sat_sub(bce_sat_sub(0, rt.off), 1));
        }
    } else if bce_cmp_admissible(rt) && bce_no_wrap(rt, g_ast_types[t as i64].storage) && bce_query(bce_zero(), rt.b, rt.off) {
        bce_add_fact_b(bce_zero(), m, 0);
        bce_add_fact_b(m, rt.b, rt.off);
    }
    return BceTerm { ok: true, b: m, off: 0 };
}

recursive fn bce_quot_term(bin_nid: u32) -> BceTerm {
    if g_bce_mode == BM_KILLS { return BceTerm {}; }
    let t = bce_op_type(bin_nid);
    if !bce_machine_int(t) { return BceTerm {}; }
    let bn = g_ast_nodes[bin_nid as i64];
    let shift = bn.op == TK_SHR;
    let xt = bce_term_of(bn.a);
    if !xt.ok { return BceTerm {}; }
    let st = g_ast_types[t as i64].storage;
    let nonneg = bce_no_wrap(xt, st) && bce_query(bce_zero(), xt.b, xt.off);
    let kt = bce_term_of(bn.b);
    if !kt.ok || kt.b.kind != BK_ZERO {
        if !nonneg { return BceTerm {}; }
        if !shift && !(kt.ok && bce_no_wrap(kt, st) && bce_query(bce_zero(), kt.b, kt.off)) {
            return BceTerm {};
        }
        let q = bce_tmp_base();
        bce_add_fact_b(bce_zero(), q, 0);
        bce_add_fact_b(q, xt.b, xt.off);
        return BceTerm { ok: true, b: q, off: 0 };
    }
    let k = if shift { kt.off & (bce_int_bits(st) - 1) } else { kt.off };
    if !shift && k < 1 { return BceTerm {}; }
    if k == (if shift { 0 } else { 1 }) { return xt; }
    let iv = bce_bounds_of(xt);
    let bounded = iv.ok && (shift || iv.lo >= 0);
    let m: i64 = if shift { if k < 60 { 1 << k } else { 0 } } else { k };
    let lin = m >= 2 && m < BCE_CCAP && xt.b.kind != BK_ZERO && (shift || nonneg);
    if !nonneg && !bounded && !lin { return BceTerm {}; }
    let exact = if shift { bce_no_wrap(xt, st) } else { nonneg };
    if lin {
        var i: i64 = 0;
        while i < g_bf_lins.len {
            let e = g_bf_lins[i];
            if e.quot && e.m == m && bce_base_eq(e.x.b, xt.b) {
                let d = xt.off - e.x.off;
                if d == 0 { return BceTerm { ok: true, b: bce_tmp_b(e.tmp), off: 0 }; }
                if exact && (d % m) == 0 {
                    var ec = e;
                    let ex = bce_lin_exact(ec);
                    g_bf_lins[i] = ec;
                    if ex { return BceTerm { ok: true, b: bce_tmp_b(ec.tmp), off: d / m }; }
                }
            }
            i += 1;
        }
    }
    let q = bce_tmp_base();
    if bounded {
        g_bce_tmpival_has[q.id as i64] = 1;
        if shift {
            g_bce_tmpival_lo[q.id as i64] = iv.lo >> k;
            g_bce_tmpival_hi[q.id as i64] = iv.hi >> k;
        } else {
            g_bce_tmpival_lo[q.id as i64] = iv.lo / k;
            g_bce_tmpival_hi[q.id as i64] = iv.hi / k;
        }
    }
    if nonneg {
        bce_add_fact_b(bce_zero(), q, 0);
        let below = (shift || k >= 2) && bce_query(bce_zero(), xt.b, bce_sat_sub(xt.off, 1));
        bce_add_fact_b(q, xt.b, if below { bce_sat_sub(xt.off, 1) } else { xt.off });
    }
    if lin { bce_lin_relate(BceLin { tmp: q.id, x: xt, m: m, quot: true, exact: exact }); }
    return BceTerm { ok: true, b: q, off: 0 };
}

recursive fn bce_cast_term(ac_nid: u32) -> BceTerm {
    if g_bce_mode == BM_KILLS { return BceTerm {}; }
    let an = g_ast_nodes[ac_nid as i64];
    let tt = bce_cast_totype(ac_nid);
    let st = bce_node_ty(an.a);
    if tt == NO_ID || g_ast_types[tt as i64].kind != TY_INT || g_ast_types[tt as i64].storage == IS_VARINT {
        return BceTerm {};
    }
    if st == NO_ID || g_ast_types[st as i64].kind != TY_INT || g_ast_types[st as i64].storage == IS_VARINT {
        return BceTerm {};
    }
    let ct = bce_term_of(an.a);
    if !ct.ok || !bce_no_wrap(ct, g_ast_types[st as i64].storage) { return BceTerm {}; }
    let slo, shi = bce_int_range(g_ast_types[st as i64].storage);
    let tlo, thi = bce_int_range(g_ast_types[tt as i64].storage);
    if slo < tlo && !bce_query(bce_zero(), ct.b, bce_sat_sub(ct.off, tlo)) { return BceTerm {}; }
    if shi > thi && !bce_query(ct.b, bce_zero(), bce_sat_sub(thi, ct.off)) { return BceTerm {}; }
    return ct;
}

recursive fn bce_block_value_term(blk_nid: u32, fn_id: u32) -> BceTerm {
    if blk_nid == NO_ID { return BceTerm {}; }
    let bn = g_ast_nodes[blk_nid as i64];
    if fn_id != NO_ID {
        let last = if bn.c == NO_ID && bn.b > 0 { g_ast_node_ids[(bn.a + bn.b - 1) as i64] } else { NO_ID };
        let last_is_ret = last != NO_ID && g_ast_nodes[last as i64].kind == NK_RETURN;
        var i: u32 = 0;
        while i < bn.b {
            let st = g_ast_node_ids[(bn.a + i) as i64];
            if (!last_is_ret || st != last) && bce_returns_to(st, fn_id) { return BceTerm {}; }
            i += 1;
        }
        if bce_returns_to(bn.c, fn_id) { return BceTerm {}; }
        if last_is_ret {
            let rn = g_ast_nodes[last as i64];
            var vi: u32 = 0;
            while vi < rn.b {
                if bce_returns_to(g_ast_node_ids[(rn.a + vi) as i64], fn_id) { return BceTerm {}; }
                vi += 1;
            }
        }
    }
    var i: u32 = 0;
    while i < bn.b {
        if g_ast_nodes[g_ast_node_ids[(bn.a + i) as i64] as i64].kind == NK_DEFER { return BceTerm {}; }
        i += 1;
    }
    if bn.c != NO_ID { return bce_term_of(bn.c); }
    if bn.b == 0 { return BceTerm {}; }
    let last = g_ast_node_ids[(bn.a + bn.b - 1) as i64];
    let rn = g_ast_nodes[last as i64];
    if fn_id != NO_ID && rn.kind == NK_RETURN && g_tc_naux[last as i64] == fn_id && rn.b == 1 {
        return bce_term_of(g_ast_node_ids[rn.a as i64]);
    }
    return BceTerm {};
}

fn bce_fresh_len_of(init_nid: u32) -> BceTerm {
    if init_nid == NO_ID { return BceTerm {}; }
    let n = g_ast_nodes[init_nid as i64];
    if n.kind == NK_ARRAYLIT {
        if (n.flags & NF_FLAG1) != 0 { return BceTerm { ok: true, b: bce_zero(), off: 0 }; }
        if (n.flags & NF_FLAG0) != 0 { return bce_term_of(n.b); }
        return BceTerm { ok: true, b: bce_zero(), off: n.b };
    }
    if n.kind == NK_STRLIT {
        return BceTerm { ok: true, b: bce_zero(), off: n.text.len };
    }
    return BceTerm {};
}

fn bce_bound_len_of(init_in: u32) -> BceTerm {
    if init_in == NO_ID { return BceTerm {}; }
    var init = init_in;
    let n0 = g_ast_nodes[init as i64];
    if n0.kind == NK_UNARY && n0.op == TK_BITAND { init = n0.a; }
    if init == NO_ID { return BceTerm {}; }
    let n = g_ast_nodes[init as i64];
    if n.kind == NK_CALL && bce_call_builtin(init) == B_BYTES_OF {
        let cd = g_ast_calls[n.b as i64];
        let arg0 = if n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_DOT {
            g_ast_nodes[n.a as i64].a
        } else if cd.args_len == 1 {
            g_ast_node_ids[cd.args_off as i64]
        } else { NO_ID };
        if arg0 != NO_ID {
            var t = bce_node_ty(arg0);
            if t != NO_ID && g_ast_types[t as i64].kind == TY_REF { t = g_ast_types[t as i64].sub; }
            if t == NO_ID || g_ast_types[t as i64].kind != TY_ARRAY || g_ast_types[t as i64].akind != AK_FIXED {
                return BceTerm {};
            }
            let sz = bce_arr_size(t);
            if sz < 0 { return BceTerm {}; }
            let e = g_ast_types[t as i64].sub;
            var w: i64 = 0;
            if e != NO_ID {
                let et = g_ast_types[e as i64];
                if et.kind == TY_INT { w = bce_int_bits(et.storage) / 8; }
                else if et.kind == TY_FLT { w = if et.storage == FS_F32 { 4 } else { 8 }; }
            }
            if w == 0 || sz >= BCE_CCAP / w { return BceTerm {}; }
            return BceTerm { ok: true, b: bce_zero(), off: sz * w };
        }
    }
    if n.kind != NK_IDENT && n.kind != NK_DOT { return BceTerm {}; }
    if n.kind == NK_DOT {
        let nt = bce_node_ty(init);
        if nt != NO_ID && g_ast_types[nt as i64].kind == TY_SLICE {
            let ft = bce_field_type_of(init);
            if ft != NO_ID && g_ast_types[ft as i64].kind == TY_ARRAY && g_ast_types[ft as i64].akind != AK_FIXED {
                let pid, _, _ = bce_place_of_ex(init, ft);
                return if pid >= 0 { BceTerm { ok: true, b: bce_len_base(pid), off: 0 } } else { BceTerm {} };
            }
        }
    }
    return bce_len_term_of(init);
}

fn bce_arg_len_term(a_in: u32, slen: BceTerm) -> BceTerm {
    if a_in == NO_ID { return BceTerm {}; }
    var a = a_in;
    let n0 = g_ast_nodes[a as i64];
    if n0.kind == NK_UNARY && n0.op == TK_BITAND { a = n0.a; }
    if a == NO_ID { return BceTerm {}; }
    if g_ast_nodes[a as i64].kind == NK_SLICEEXPR { return slen; }
    let ft = bce_fresh_len_of(a);
    if ft.ok { return ft; }
    return bce_len_term_of(a);
}

fn bce_slice_bound(bn: u32, fromend: bool, lent: BceTerm, dflt: BceTerm) -> BceTerm {
    if bn == NO_ID { return dflt; }
    let t = bce_term_of(bn);
    if !t.ok { return BceTerm {}; }
    if !fromend { return t; }
    if t.b.kind != BK_ZERO || !lent.ok { return BceTerm {}; }
    return BceTerm { ok: true, b: lent.b, off: bce_sat_sub(lent.off, t.off) };
}

fn bce_slice_len_term(lot: BceTerm, hit: BceTerm) -> BceTerm {
    if !lot.ok || !hit.ok { return BceTerm {}; }
    let d = bce_sat_sub(hit.off, lot.off);
    if !bce_small_off(d) { return BceTerm {}; }
    if bce_base_eq(lot.b, hit.b) {
        return if d < 0 { BceTerm {} } else { BceTerm { ok: true, b: bce_zero(), off: d } };
    }
    if lot.b.kind == BK_ZERO { return BceTerm { ok: true, b: hit.b, off: d }; }
    return BceTerm {};
}

// ============================================================================
// NonNeg, JudgeUnsigned, SetWrite, SetFieldWrite & Condition Facts
// ============================================================================

fn bce_nonneg(nid: u32) -> bool {
    let t = bce_term_of(nid);
    if t.ok && bce_cmp_admissible(t) && bce_query(bce_zero(), t.b, t.off) { return true; }
    if nid == NO_ID { return false; }
    let n = g_ast_nodes[nid as i64];
    if n.kind != NK_BINARY || n.op != TK_MINUS || bce_is_effectful(nid) { return false; }
    if !bce_machine_int(bce_op_type(nid)) { return false; }
    let lt = bce_term_of(n.a);
    let rt = bce_term_of(n.b);
    return lt.ok && rt.ok && bce_cmp_admissible(lt) && bce_cmp_admissible(rt) &&
           bce_query(bce_zero(), rt.b, rt.off) && bce_query(rt.b, lt.b, bce_sat_sub(lt.off, rt.off));
}

fn bce_judge_unsigned(bin_nid: u32) {
    if g_bce_mode != BM_JUDGE || bce_is_effectful(bin_nid) { return; }
    let t = bce_op_type(bin_nid);
    if t == NO_ID || g_ast_types[t as i64].kind != TY_INT { return; }
    let st = g_ast_types[t as i64].storage;
    if st == IS_VARINT || ast_int_is_unsigned(st) { return; }
    let bn = g_ast_nodes[bin_nid as i64];
    if !bce_nonneg(bn.a) { return; }
    if bn.op != TK_SHR {
        let rt = bce_term_of(bn.b);
        if !rt.ok || !bce_cmp_admissible(rt) || !bce_query(bce_zero(), rt.b, bce_sat_sub(rt.off, 1)) {
            return;
        }
    }
    g_bce_nonneg[bin_nid as i64] = 1;
}

fn bce_set_write(vid: u32, rhs: u32, isdecl: bool) {
    bce_note_int(bce_owner_target(vid));
    let t = if g_bce_mode == BM_KILLS { BceTerm {} } else { bce_term_of(rhs) };
    if g_bce_mode == BM_RECORD {
        if t.ok && bce_base_eq(t.b, bce_var_base(vid)) { bce_record_shift(vid, t.off); }
        else { bce_record_set(vid, t, isdecl); }
        if !isdecl { bce_record_set_dir(vid, t); }
    }
    if g_bce_mode == BM_KILLS { bce_bump_var(vid, !isdecl); return; }
    if t.ok && bce_base_eq(t.b, bce_var_base(vid)) { bce_shift_core(vid, t.off); return; }
    bce_bump_var(vid, !isdecl);
    if bce_no_wrap(t, g_ast_types[g_tc_vars[vid as i64].type_id as i64].storage) {
        let nb = bce_var_base(vid);
        bce_add_fact_b(nb, t.b, t.off);
        bce_add_fact_b(t.b, nb, bce_sat_sub(0, t.off));
    }
    if g_bce_mode == BM_JUDGE { bce_state_lelen(vid); }
}

fn bce_set_field_write(vid: u32, fidx: i32, ft: u32, rhs: u32, isdecl: bool) {
    let fid = bce_field_id(vid, fidx, ft);
    let t = if g_bce_mode == BM_KILLS { BceTerm {} } else { bce_term_of(rhs) };
    if g_bce_mode == BM_RECORD { bce_record_field_set(fid, t, isdecl); }
    if g_bce_mode == BM_KILLS { bce_bump_field(fid); return; }
    bce_bump_field(fid);
    if bce_no_wrap(t, g_ast_types[ft as i64].storage) {
        let nb = BceBase { kind: BK_FIELD, id: fid, gen: bce_gen_get(g_bf_fgen[..], fid) };
        bce_add_fact_b(nb, t.b, t.off);
        bce_add_fact_b(t.b, nb, bce_sat_sub(0, t.off));
    }
}

fn bce_move_subtrahend(nid: u32, constant: BceTerm) -> bool, BceTerm, BceTerm {
    if nid == NO_ID || bce_is_effectful(nid) { return false, BceTerm {}, BceTerm {}; }
    let n = g_ast_nodes[nid as i64];
    if n.kind != NK_BINARY || n.op != TK_MINUS { return false, BceTerm {}, BceTerm {}; }
    let ot = bce_op_type(nid);
    if !bce_machine_int(ot) || g_ast_types[ot as i64].storage != IS_I64 {
        return false, BceTerm {}, BceTerm {};
    }
    if !constant.ok || constant.b.kind != BK_ZERO || !bce_small_off(constant.off) {
        return false, BceTerm {}, BceTerm {};
    }
    let x = bce_term_of(n.a);
    var y = bce_term_of(n.b);
    if !bce_cmp_admissible(x) || !bce_cmp_admissible(y) || y.off <= -BCE_CCAP || y.off >= BCE_CCAP ||
       !bce_query(bce_zero(), x.b, x.off) || !bce_query(bce_zero(), y.b, y.off) {
        return false, BceTerm {}, BceTerm {};
    }
    y.off += constant.off;
    return true, x, y;
}

recursive fn bce_cond_facts(c: u32, truth: bool) {
    if g_bce_mode == BM_KILLS || c == NO_ID { return; }
    let n = g_ast_nodes[c as i64];
    if n.kind == NK_UNARY && n.op == TK_NOT {
        bce_cond_facts(n.a, !truth);
        return;
    }
    if n.kind != NK_BINARY { return; }
    var op = n.op;
    if (op == TK_ANDAND && truth) || (op == TK_OROR && !truth) {
        bce_cond_facts(n.a, truth);
        bce_cond_facts(n.b, truth);
        return;
    }
    if op != TK_LT && op != TK_GT && op != TK_LTEQ && op != TK_GTEQ && op != TK_EQ && op != TK_NEQ {
        return;
    }
    if !bce_machine_int(bce_node_ty(n.a)) || !bce_machine_int(bce_node_ty(n.b)) { return; }
    var lt = bce_term_of(n.a);
    var rt = bce_term_of(n.b);
    var moved = false;
    if g_ast_types[bce_op_type(c) as i64].storage == IS_I64 {
        let ok1, nl1, nr1 = bce_move_subtrahend(n.a, rt);
        if ok1 {
            lt = nl1;
            rt = nr1;
            moved = true;
        } else {
            let ok2, nr2, nl2 = bce_move_subtrahend(n.b, lt);
            if ok2 {
                rt = nr2;
                lt = nl2;
                moved = true;
            }
        }
    }
    if !moved && (!bce_cmp_admissible(lt) || !bce_cmp_admissible(rt)) { return; }
    if !truth {
        if op == TK_LT { op = TK_GTEQ; }
        else if op == TK_LTEQ { op = TK_GT; }
        else if op == TK_GT { op = TK_LTEQ; }
        else if op == TK_GTEQ { op = TK_LT; }
        else if op == TK_EQ { op = TK_NEQ; }
        else { op = TK_EQ; }
    }
    if op == TK_LT {
        bce_add_fact_b(lt.b, rt.b, bce_sat_add(bce_sat_sub(rt.off, lt.off), -1));
    } else if op == TK_LTEQ {
        bce_add_fact_b(lt.b, rt.b, bce_sat_sub(rt.off, lt.off));
    } else if op == TK_GT {
        bce_add_fact_b(rt.b, lt.b, bce_sat_add(bce_sat_sub(lt.off, rt.off), -1));
    } else if op == TK_GTEQ {
        bce_add_fact_b(rt.b, lt.b, bce_sat_sub(lt.off, rt.off));
    } else if op == TK_EQ {
        bce_add_fact_b(lt.b, rt.b, bce_sat_sub(rt.off, lt.off));
        bce_add_fact_b(rt.b, lt.b, bce_sat_sub(lt.off, rt.off));
    } else {
        if bce_query(rt.b, lt.b, bce_sat_sub(lt.off, rt.off)) {
            bce_add_fact_b(rt.b, lt.b, bce_sat_add(bce_sat_sub(lt.off, rt.off), -1));
        } else if bce_query(lt.b, rt.b, bce_sat_sub(rt.off, lt.off)) {
            bce_add_fact_b(lt.b, rt.b, bce_sat_add(bce_sat_sub(rt.off, lt.off), -1));
        }
    }
}

// Symmetric dual of bce_cond_facts: returns true iff `c == truth` is provable
// from the current difference-constraint flow state.
recursive fn bce_cond_provable(c: u32, truth: bool) -> bool {
    if c == NO_ID || c >= g_ast_nodes.len { return false; }
    let n = g_ast_nodes[c as i64];
    if n.kind == NK_BOOLLIT {
        return ((n.flags & NF_FLAG0) != 0) == truth;
    }
    if n.kind == NK_UNARY && n.op == TK_NOT {
        return bce_cond_provable(n.a, !truth);
    }
    if n.kind != NK_BINARY { return false; }
    var op = n.op;
    if (op == TK_ANDAND && truth) || (op == TK_OROR && !truth) {
        return bce_cond_provable(n.a, truth) && bce_cond_provable(n.b, truth);
    }
    if (op == TK_OROR && truth) || (op == TK_ANDAND && !truth) {
        return bce_cond_provable(n.a, truth) || bce_cond_provable(n.b, truth);
    }
    if op != TK_LT && op != TK_GT && op != TK_LTEQ && op != TK_GTEQ && op != TK_EQ && op != TK_NEQ {
        return false;
    }
    if !bce_machine_int(bce_node_ty(n.a)) || !bce_machine_int(bce_node_ty(n.b)) { return false; }
    var lt = bce_term_of(n.a);
    var rt = bce_term_of(n.b);
    var moved = false;
    if g_ast_types[bce_op_type(c) as i64].storage == IS_I64 {
        let ok1, nl1, nr1 = bce_move_subtrahend(n.a, rt);
        if ok1 {
            lt = nl1;
            rt = nr1;
            moved = true;
        } else {
            let ok2, nr2, nl2 = bce_move_subtrahend(n.b, lt);
            if ok2 {
                rt = nr2;
                lt = nl2;
                moved = true;
            }
        }
    }
    if !moved && (!bce_cmp_admissible(lt) || !bce_cmp_admissible(rt)) { return false; }
    if !lt.ok || !rt.ok { return false; }
    if !truth {
        if op == TK_LT { op = TK_GTEQ; }
        else if op == TK_LTEQ { op = TK_GT; }
        else if op == TK_GT { op = TK_LTEQ; }
        else if op == TK_GTEQ { op = TK_LT; }
        else if op == TK_EQ { op = TK_NEQ; }
        else { op = TK_EQ; }
    }
    if op == TK_LT {
        return bce_query(lt.b, rt.b, bce_sat_add(bce_sat_sub(rt.off, lt.off), -1));
    }
    if op == TK_LTEQ {
        return bce_query(lt.b, rt.b, bce_sat_sub(rt.off, lt.off));
    }
    if op == TK_GT {
        return bce_query(rt.b, lt.b, bce_sat_add(bce_sat_sub(lt.off, rt.off), -1));
    }
    if op == TK_GTEQ {
        return bce_query(rt.b, lt.b, bce_sat_sub(lt.off, rt.off));
    }
    if op == TK_EQ {
        return bce_query(lt.b, rt.b, bce_sat_sub(rt.off, lt.off)) &&
               bce_query(rt.b, lt.b, bce_sat_sub(lt.off, rt.off));
    }
    return bce_query(lt.b, rt.b, bce_sat_add(bce_sat_sub(rt.off, lt.off), -1)) ||
           bce_query(rt.b, lt.b, bce_sat_add(bce_sat_sub(lt.off, rt.off), -1));
}

// Proves integer division/modulo `a / b` cannot trap (neither `b == 0` nor signed `INT_MIN / -1`).
fn bce_div_provably_safe(a_nid: u32, b_nid: u32, op_ty: u32) -> bool {
    if b_nid == NO_ID || b_nid >= g_ast_nodes.len { return false; }
    let bt = bce_term_of(b_nid);
    if !bt.ok { return false; }
    // b > 0 rules out both b == 0 and b == -1 for signed and unsigned alike.
    if bce_query(bce_zero(), bt.b, bce_sat_sub(bt.off, 1)) { return true; }
    if op_ty == NO_ID || op_ty >= g_ast_types.len { return false; }
    let sto = g_ast_types[op_ty as i64].storage;
    // Unsigned division only needs b > 0 (already checked above).
    if sto >= IS_U8 && sto <= IS_U64 { return false; }
    // Signed division: b <= -2 rules out both b == 0 and b == -1.
    if bce_query(bt.b, bce_zero(), bce_sat_sub(-2, bt.off)) { return true; }
    // Signed division: b < 0 && a >= 0 rules out both b == 0 and a == INT_MIN.
    if bce_query(bt.b, bce_zero(), bce_sat_sub(-1, bt.off)) && a_nid != NO_ID && a_nid < g_ast_nodes.len {
        let at = bce_term_of(a_nid);
        if at.ok && bce_query(bce_zero(), at.b, at.off) { return true; }
    }
    return false;
}

// Proves shift amount `rhs` satisfies `0 <= rhs < bit_width(lhs_ty)`.
fn bce_shift_provably_safe(lhs_ty: u32, rhs_nid: u32) -> bool {
    if lhs_ty == NO_ID || lhs_ty >= g_ast_types.len || rhs_nid == NO_ID || rhs_nid >= g_ast_nodes.len {
        return false;
    }
    let lt = g_ast_types[lhs_ty as i64];
    if lt.kind != TY_INT { return false; }
    let w = bce_int_bits(lt.storage);
    if w <= 0 { return false; }
    let rt = bce_term_of(rhs_nid);
    if !rt.ok { return false; }
    return bce_query(bce_zero(), rt.b, rt.off) &&
           bce_query(rt.b, bce_zero(), bce_sat_sub(w - 1, rt.off));
}

fn bce_fail_prove(fileidx: i32, line: u32, col: u32, why: const u8[:]) {
    var i: i64 = 0;
    while i < g_bce_cf_fails.len {
        let f = g_bce_cf_fails[i];
        if f.fileidx == fileidx && f.line == line && ast_span_eq_str(f.why, why) { return; }
        i += 1;
    }
    g_bce_tmp_str2.clear();
    g_bce_tmp_str2.append("prove(...) failed: ");
    g_bce_tmp_str2.append(why);
    g_bce_cf_fails.push(BceKeptCheck {
        fileidx: fileidx,
        line:    line,
        col:     col,
        why:     ast_text_add(why),
        msg:     ast_text_add(g_bce_tmp_str2[..]),
    });
}

fn bce_in_total(fileidx: i32, line: u32) -> bool, u32 {
    if g_bce_tot_spans.len == 0 { return false, NO_ID; }
    let own = bce_innermost_span(g_bce_tot_spans[..], fileidx, line);
    if own >= 0 { return true, g_bce_tot_spans[own].fn_id; }
    if g_bce_judging != NO_ID && g_bce_judging < g_bce_tot_owner.len && g_bce_tot_owner[g_bce_judging as i64] != NO_ID {
        return true, g_bce_tot_owner[g_bce_judging as i64];
    }
    if g_bce_judging != NO_ID && g_bce_judging < g_tc_specs.len {
        let jfn = g_tc_specs[g_bce_judging as i64].fn_id;
        if jfn != NO_ID && (g_ast_fns[jfn as i64].flags & FNF_TOTAL) != 0 { return true, jfn; }
    }
    var j: i64 = 0;
    while j < g_bce_inlined.len {
        let isp = g_ast_nodes[g_bce_inlined[j] as i64].b;
        if isp != NO_ID && isp < g_tc_specs.len {
            let ifn = g_tc_specs[isp as i64].fn_id;
            if ifn != NO_ID && (g_ast_fns[ifn as i64].flags & FNF_TOTAL) != 0 { return true, ifn; }
        }
        j += 1;
    }
    return false, NO_ID;
}

fn bce_fail_total(fileidx: i32, line: u32, col: u32, tot_fn: u32, why: const u8[:]) {
    var i: i64 = 0;
    while i < g_bce_cf_fails.len {
        let f = g_bce_cf_fails[i];
        if f.fileidx == fileidx && f.line == line && ast_span_eq_str(f.why, why) { return; }
        i += 1;
    }
    g_bce_tmp_str2.clear();
    g_bce_tmp_str2.append("total fn");
    if tot_fn != NO_ID && tot_fn < g_ast_fns.len {
        g_bce_tmp_str2.push(' ');
        g_bce_tmp_str2.append(ast_str(g_ast_fns[tot_fn as i64].qname));
    }
    g_bce_tmp_str2.append(" termination check failed: ");
    g_bce_tmp_str2.append(why);
    g_bce_cf_fails.push(BceKeptCheck {
        fileidx: fileidx,
        line:    line,
        col:     col,
        why:     ast_text_add(why),
        msg:     ast_text_add(g_bce_tmp_str2[..]),
    });
}

fn bce_fail_invariant(fileidx: i32, line: u32, col: u32, st_name: const u8[:], inv_name: const u8[:], why: const u8[:]) {
    var i: i64 = 0;
    while i < g_bce_cf_fails.len {
        let f = g_bce_cf_fails[i];
        if f.fileidx == fileidx && f.line == line && ast_span_eq_str(f.why, why) { return; }
        i += 1;
    }
    g_bce_tmp_str2.clear();
    g_bce_tmp_str2.append("struct ");
    g_bce_tmp_str2.append(st_name);
    g_bce_tmp_str2.append(" invariant ");
    if inv_name.len > 0 {
        g_bce_tmp_str2.append(inv_name);
        g_bce_tmp_str2.append(" ");
    }
    g_bce_tmp_str2.append("failed: ");
    g_bce_tmp_str2.append(why);
    g_bce_cf_fails.push(BceKeptCheck {
        fileidx: fileidx,
        line:    line,
        col:     col,
        why:     ast_text_add(why),
        msg:     ast_text_add(g_bce_tmp_str2[..]),
    });
}

fn bce_fail_ensure(fileidx: i32, line: u32, col: u32, cname: const u8[:], why: const u8[:]) {
    var i: i64 = 0;
    while i < g_bce_cf_fails.len {
        let f = g_bce_cf_fails[i];
        if f.fileidx == fileidx && f.line == line && ast_span_eq_str(f.why, why) { return; }
        i += 1;
    }
    g_bce_tmp_str2.clear();
    g_bce_tmp_str2.append("ensures ");
    if cname.len > 0 {
        g_bce_tmp_str2.append(cname);
        g_bce_tmp_str2.append(" ");
    }
    g_bce_tmp_str2.append("failed: ");
    g_bce_tmp_str2.append(why);
    g_bce_cf_fails.push(BceKeptCheck {
        fileidx: fileidx,
        line:    line,
        col:     col,
        why:     ast_text_add(why),
        msg:     ast_text_add(g_bce_tmp_str2[..]),
    });
}

fn bce_abort_in_abortfree(fileidx: i32, line: u32, col: u32, why: const u8[:]) {
    if g_bce_af_spans.len == 0 { return; }
    var in_af = bce_innermost_span(g_bce_af_spans[..], fileidx, line) >= 0;
    var af_fn = NO_ID;
    let own = bce_innermost_span(g_bce_af_spans[..], fileidx, line);
    if own >= 0 {
        af_fn = g_bce_af_spans[own].fn_id;
    } else if g_bce_judging != NO_ID && g_bce_judging < g_bce_af_owner.len && g_bce_af_owner[g_bce_judging as i64] != NO_ID {
        in_af = true;
        af_fn = g_bce_af_owner[g_bce_judging as i64];
    } else if g_bce_judging != NO_ID && g_bce_judging < g_tc_specs.len {
        let jfn = g_tc_specs[g_bce_judging as i64].fn_id;
        if jfn != NO_ID && (g_ast_fns[jfn as i64].flags & FNF_ABORTFREE) != 0 {
            in_af = true;
            af_fn = jfn;
        }
    }
    if !in_af {
        var j: i64 = 0;
        while j < g_bce_inlined.len {
            let isp = g_ast_nodes[g_bce_inlined[j] as i64].b;
            if isp != NO_ID && isp < g_tc_specs.len {
                let ifn = g_tc_specs[isp as i64].fn_id;
                if ifn != NO_ID && (g_ast_fns[ifn as i64].flags & FNF_ABORTFREE) != 0 {
                    in_af = true;
                    af_fn = ifn;
                    break;
                }
            }
            j += 1;
        }
    }
    if !in_af { return; }
    if g_bce_collect_claims {
        bce_record_claim_check(fileidx, line, col, BCK_ABORT, false, why);
    }
    var i: i64 = 0;
    while i < g_bce_cf_fails.len {
        let f = g_bce_cf_fails[i];
        if f.fileidx == fileidx && f.line == line && ast_span_eq_str(f.why, why) { return; }
        i += 1;
    }
    g_bce_tmp_str2.clear();
    g_bce_tmp_str2.append("abortfree fn ");
    if af_fn != NO_ID { g_bce_tmp_str2.append(ast_str(g_ast_fns[af_fn as i64].qname)); }
    g_bce_tmp_str2.append(" may abort: ");
    g_bce_tmp_str2.append(why);
    g_bce_cf_fails.push(BceKeptCheck {
        fileidx: fileidx,
        line:    line,
        col:     col,
        why:     ast_text_add(why),
        msg:     ast_text_add(g_bce_tmp_str2[..]),
    });
}

// ============================================================================
// Judging, Line Outcomes & Checkfree Diagnostics
// ============================================================================

var g_bce_tmp_str:  u8[>..<]  = [];
var g_bce_tmp_str2: u8[>..<]  = [];
var g_bce_tmp_in:   u32[>..<] = [];
var g_bce_tmp_ch:   u32[>..<] = [];
var g_bce_tmp_why:  u8[>..]   = [];

fn bce_line_hash(fileidx: i32, line: u32) -> u64 {
    return ((fileidx as u64) * 1000003) ^ ((line as u64) * 2654435761);
}

fn bce_line_rehash(new_cap: i64) {
    g_bce_line_ht.clear();
    g_bce_line_ht.resize(new_cap, -1);
    let mask = (new_cap - 1) as u64;
    var i: i64 = 0;
    while i < g_bce_lineout.len {
        let r = g_bce_lineout[i];
        var s = (bce_line_hash(r.fileidx, r.line) & mask) as i64;
        while g_bce_line_ht[s] >= 0 { s = (s + 1) & (new_cap - 1); }
        g_bce_line_ht[s] = i as i32;
        i += 1;
    }
}

fn bce_record_line(fileidx: i32, line: u32, elided: bool) {
    if g_bce_line_ht.len == 0 {
        g_bce_line_ht.resize(256, -1);
    } else if (g_bce_lineout.len + 1) * 5 >= g_bce_line_ht.len * 3 {
        bce_line_rehash(g_bce_line_ht.len * 2);
    }
    let mask = (g_bce_line_ht.len - 1) as u64;
    var s = (bce_line_hash(fileidx, line) & mask) as i64;
    while true {
        let idx = g_bce_line_ht[s];
        if idx < 0 {
            let nidx = g_bce_lineout.len as i32;
            g_bce_lineout.push(BceLineRec {
                fileidx: fileidx,
                line:    line,
                elided:  if elided { 1 } else { 0 },
                kept:    if elided { 0 } else { 1 },
            });
            g_bce_line_ht[s] = nidx;
            return;
        }
        let r = g_bce_lineout[idx as i64];
        if r.fileidx == fileidx && r.line == line {
            if elided { g_bce_lineout[idx as i64].elided += 1; }
            else { g_bce_lineout[idx as i64].kept += 1; }
            return;
        }
        s = (s + 1) & (g_bce_line_ht.len - 1);
    }
}

fn bce_written_node(nid_in: u32) -> u32 {
    var cur = nid_in;
    while cur != NO_ID {
        let n = g_ast_nodes[cur as i64];
        if n.kind == NK_ASCAST && (g_tc_nflags[cur as i64] & TCNF_IMPLICIT) != 0 {
            cur = n.a;
            continue;
        }
        if n.kind == NK_UNARY && n.op == TK_BITAND && (n.flags & NF_FLAG0) != 0 {
            cur = n.a;
            continue;
        }
        break;
    }
    return cur;
}

recursive fn bce_expr_text_into(out: u8[>..]&, nid_in: u32) {
    let nid = bce_written_node(nid_in);
    if nid == NO_ID { return; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_IDENT {
        if n.ns.len > 0 { out.append(ast_str(n.ns)); out.append("::"); }
        out.append(ast_str(n.text));
        return;
    }
    if k == NK_DOT {
        if n.a != NO_ID {
            let obj = bce_written_node(n.a);
            let ok = g_ast_nodes[obj as i64].kind;
            let par = ok == NK_BINARY || ok == NK_UNARY || ok == NK_ASCAST || ok == NK_INTLIT || ok == NK_FLTLIT;
            if par { out.push('('); }
            bce_expr_text_into(out, obj);
            if par { out.push(')'); }
        }
        if (n.flags & NF_FLAG0) != 0 { out.append("?."); }
        else { out.push('.'); }
        out.append(ast_str(n.text));
        return;
    }
    if k == NK_INDEX {
        let obj = bce_written_node(n.a);
        let ok = g_ast_nodes[obj as i64].kind;
        let par = ok == NK_BINARY || ok == NK_UNARY || ok == NK_ASCAST;
        if par { out.push('('); }
        bce_expr_text_into(out, obj);
        if par { out.push(')'); }
        out.push('[');
        bce_expr_text_into(out, n.b);
        out.push(']');
        return;
    }
    if k == NK_SLICEEXPR {
        let obj = bce_written_node(n.a);
        let ok = g_ast_nodes[obj as i64].kind;
        let par = ok == NK_BINARY || ok == NK_UNARY || ok == NK_ASCAST;
        if par { out.push('('); }
        bce_expr_text_into(out, obj);
        if par { out.push(')'); }
        out.push('[');
        if n.b != NO_ID {
            if (n.flags & NF_FLAG0) != 0 { out.push('^'); }
            bce_expr_text_into(out, n.b);
        }
        out.append("..");
        if n.c != NO_ID {
            if (n.flags & NF_FLAG1) != 0 { out.push('^'); }
            bce_expr_text_into(out, n.c);
        }
        out.push(']');
        return;
    }
    if k == NK_BINARY {
        out.push('(');
        bce_expr_text_into(out, n.a);
        out.push(' ');
        out.append(tok_name(n.op));
        out.push(' ');
        bce_expr_text_into(out, n.b);
        out.push(')');
        return;
    }
    if k == NK_UNARY {
        out.append(tok_name(n.op));
        let ch = bce_written_node(n.a);
        let ck = g_ast_nodes[ch as i64].kind;
        let par = ck == NK_BINARY;
        if par { out.push('('); }
        bce_expr_text_into(out, ch);
        if par { out.push(')'); }
        return;
    }
    if k == NK_ASCAST {
        out.push('(');
        bce_expr_text_into(out, n.a);
        out.append(if (n.flags & NF_FLAG0) != 0 { " as! " } else { " as " });
        dump_type(out, n.b);
        out.push(')');
        return;
    }
    if k == NK_CALL {
        bce_expr_text_into(out, n.a);
        out.push('(');
        let cd = g_ast_calls[n.b as i64];
        var i: u32 = 0;
        while i < cd.args_len {
            if i > 0 { out.append(", "); }
            bce_expr_text_into(out, g_ast_node_ids[(cd.args_off + i) as i64]);
            i += 1;
        }
        out.push(')');
        return;
    }
    if k == NK_QUANT {
        out.append(if (n.flags & NF_FLAG0) != 0 { "exists(" } else { "forall(" });
        out.append(ast_str(n.text));
        out.append(" in ");
        bce_expr_text_into(out, n.a);
        out.append("..");
        bce_expr_text_into(out, n.b);
        out.append(") ");
        bce_expr_text_into(out, n.c);
        return;
    }
    dump_node(out, nid, 0);
}

recursive fn bce_span_walk_update(nid: u32, fileidx: i32, hi: u32&) {
    if nid == NO_ID { return; }
    let n = g_ast_nodes[nid as i64];
    if n.fileidx == fileidx && n.line > hi { hi = n.line; }
    let k = n.kind;
    if k == NK_BLOCK {
        var i: u32 = 0;
        while i < n.b { bce_span_walk_rec(g_ast_node_ids[(n.a + i) as i64], fileidx, hi); i += 1; }
        bce_span_walk_rec(n.c, fileidx, hi);
    } else if k == NK_IFEXPR || k == NK_SLICEEXPR {
        bce_span_walk_rec(n.a, fileidx, hi);
        bce_span_walk_rec(n.b, fileidx, hi);
        bce_span_walk_rec(n.c, fileidx, hi);
    } else if k == NK_WHILE || k == NK_BINARY || k == NK_ASSIGN || k == NK_INDEX || k == NK_RANGEEXPR {
        bce_span_walk_rec(n.a, fileidx, hi);
        bce_span_walk_rec(n.b, fileidx, hi);
    } else if k == NK_INLINEBLOCK {
        bce_span_walk_rec(n.c, fileidx, hi);
    } else if k == NK_LOOPEXPR || k == NK_EARLYBLOCK || k == NK_DEFER {
        bce_span_walk_rec(n.a, fileidx, hi);
    } else if k == NK_FORLOOP {
        let fd = g_ast_fors[n.b as i64];
        bce_span_walk_rec(fd.iter, fileidx, hi);
        bce_span_walk_rec(fd.body, fileidx, hi);
    } else if k == NK_MATCHEXPR {
        bce_span_walk_rec(n.a, fileidx, hi);
        var i: u32 = 0;
        while i < n.c {
            let arm = g_ast_arms[(n.b + i) as i64];
            bce_span_walk_rec(arm.body, fileidx, hi);
            i += 1;
        }
    } else if k == NK_CALL {
        bce_span_walk_rec(n.a, fileidx, hi);
        let cd = g_ast_calls[n.b as i64];
        var i: u32 = 0;
        while i < cd.args_len { bce_span_walk_rec(g_ast_node_ids[(cd.args_off + i) as i64], fileidx, hi); i += 1; }
        bce_span_walk_rec(cd.trailing, fileidx, hi);
    } else if k == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        var i: u32 = 0;
        while i < vd.inits_len { bce_span_walk_rec(g_ast_node_ids[(vd.inits_off + i) as i64], fileidx, hi); i += 1; }
    } else if k == NK_RETURN {
        var i: u32 = 0;
        while i < n.b { bce_span_walk_rec(g_ast_node_ids[(n.a + i) as i64], fileidx, hi); i += 1; }
    } else if k == NK_UNARY || k == NK_DOT || k == NK_ASCAST || k == NK_INCDEC || k == NK_BREAK {
        bce_span_walk_rec(n.a, fileidx, hi);
    } else if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG1) != 0 { bce_span_walk_rec(n.c, fileidx, hi); }
        else if (n.flags & NF_FLAG0) != 0 { bce_span_walk_rec(n.a, fileidx, hi); bce_span_walk_rec(n.b, fileidx, hi); }
        else {
            var i: u32 = 0;
            while i < n.b { bce_span_walk_rec(g_ast_node_ids[(n.a + i) as i64], fileidx, hi); i += 1; }
        }
    } else if k == NK_STRUCTLIT {
        let sl = g_ast_slits[n.b as i64];
        var i: u32 = 0;
        while i < sl.inits_len { bce_span_walk_rec(g_ast_inits[(sl.inits_off + i) as i64].val, fileidx, hi); i += 1; }
        bce_span_walk_rec(sl.spread, fileidx, hi);
    } else if k == NK_FUNVAL {
        bce_span_walk_rec(g_ast_funvals[n.b as i64].body, fileidx, hi);
    } else if k == NK_FNDECL {
        if n.a != NO_ID { bce_span_walk_rec(g_ast_fns[n.a as i64].body, fileidx, hi); }
    }
}

recursive fn bce_span_walk_rec(nid: u32, fileidx: i32, hi: u32&) {
    bce_span_walk_update(nid, fileidx, hi);
}

fn bce_span_of_fn(fn_id: u32) -> BceSpan {
    let f = g_ast_fns[fn_id as i64];
    var hi = f.line;
    bce_span_walk_rec(f.body, f.fileidx, hi);
    return BceSpan { fn_id: fn_id, fileidx: f.fileidx, lo: f.line, hi: hi };
}

fn bce_innermost_span(spans: const BceSpan[:], fileidx: i32, line: u32) -> i64 {
    var best: i64 = -1;
    var i:    i64 = 0;
    while i < spans.len {
        let sp = spans[i];
        if sp.fileidx == fileidx && line >= sp.lo && line <= sp.hi {
            if best < 0 || (sp.hi - sp.lo) < (spans[best].hi - spans[best].lo) {
                best = i;
            }
        }
        i += 1;
    }
    return best;
}

fn bce_chain_of_in(in_specs: const u32[:], out_chain: u32[>..<]&) {
    out_chain.clear();
    if in_specs.len == 0 { return; }
    var k: i64 = 0;
    let s0 = in_specs[0];
    if s0 != NO_ID && s0 < g_bce_ver_has.len && g_bce_ver_has[s0 as i64] != 0 {
        let voff = g_bce_ver_off[s0 as i64];
        let vlen = g_bce_ver_len[s0 as i64];
        var j: u32 = 0;
        while j < vlen { out_chain.push(g_bce_ver_chains[(voff + j) as i64]); j += 1; }
    } else {
        k = 1;
        while k < in_specs.len {
            let sk = in_specs[k];
            if sk != NO_ID && (g_ast_fns[g_tc_specs[sk as i64].fn_id as i64].flags & FNF_CHECKFREE) != 0 {
                break;
            }
            k += 1;
        }
        if k >= in_specs.len { return; }
        out_chain.push(in_specs[k]);
    }
    var i = k + 1;
    while i < in_specs.len {
        if in_specs[i] != NO_ID { out_chain.push(in_specs[i]); }
        i += 1;
    }
}

fn bce_kept_in_checkfree(fileidx: i32, line: u32, col: u32, why: const u8[:]) {
    var i: i64 = 0;
    while i < g_bce_cf_fails.len {
        let f = g_bce_cf_fails[i];
        if f.fileidx == fileidx && f.line == line && ast_span_eq_str(f.why, why) { return; }
        i += 1;
    }
    g_bce_tmp_str2.clear();
    let own = bce_innermost_span(g_bce_cf_spans[..], fileidx, line);
    if own >= 0 {
        g_bce_tmp_str2.append("checkfree fn ");
        g_bce_tmp_str2.append(ast_str(g_ast_fns[g_bce_cf_spans[own].fn_id as i64].qname));
        g_bce_tmp_str2.append(" keeps a bounds check: ");
        g_bce_tmp_str2.append(why);
    } else {
        g_bce_tmp_in.clear();
        g_bce_tmp_in.push(g_bce_judging);
        var j: i64 = 0;
        while j < g_bce_inlined.len {
            g_bce_tmp_in.push(g_ast_nodes[g_bce_inlined[j] as i64].b);
            j += 1;
        }
        bce_chain_of_in(g_bce_tmp_in[..], g_bce_tmp_ch);
        if g_bce_tmp_ch.len == 0 { return; }
        g_bce_tmp_str2.append("checkfree fn ");
        g_bce_tmp_str2.append(ast_str(g_ast_fns[g_tc_specs[g_bce_tmp_ch[0] as i64].fn_id as i64].qname));
        j = 1;
        while j < g_bce_tmp_ch.len {
            g_bce_tmp_str2.append(if j == 1 { " calls " } else { ", which calls " });
            g_bce_tmp_str2.append(ast_str(g_ast_fns[g_tc_specs[g_bce_tmp_ch[j] as i64].fn_id as i64].qname));
            j += 1;
        }
        if g_bce_tmp_ch.len > 1 { g_bce_tmp_str2.append(", which"); }
        g_bce_tmp_str2.append(" keeps a bounds check");
        if g_bce_fn_spans.len == 0 {
            var fi: i64 = 0;
            while fi < g_ast_fns.len {
                if g_ast_fns[fi].body != NO_ID { g_bce_fn_spans.push(bce_span_of_fn(fi as u32)); }
                fi += 1;
            }
        }
        let writer = bce_innermost_span(g_bce_fn_spans[..], fileidx, line);
        let last_fn = g_tc_specs[g_bce_tmp_ch[g_bce_tmp_ch.len - 1] as i64].fn_id;
        if writer < 0 {
            g_bce_tmp_str2.append(" in code written in a global initializer");
        } else if g_bce_fn_spans[writer].fn_id != last_fn {
            g_bce_tmp_str2.append(" in code written in fn ");
            g_bce_tmp_str2.append(ast_str(g_ast_fns[g_bce_fn_spans[writer].fn_id as i64].qname));
        }
        g_bce_tmp_str2.append(": ");
        g_bce_tmp_str2.append(why);
    }
    g_bce_cf_fails.push(BceKeptCheck {
        fileidx: fileidx,
        line:    line,
        col:     col,
        why:     ast_text_add(why),
        msg:     ast_text_add(g_bce_tmp_str2[..]),
    });
}

fn bce_kept_why(out: u8[>..]&, x: u32, obj: u32, xt: BceTerm, lent: BceTerm, slack: i64, into: u32) {
    if !lent.ok {
        out.append("the length of ");
        if obj != NO_ID { bce_expr_text_into(out, obj); }
        else { out.append(ast_str(g_tc_vars[bce_ix_arr(into) as i64].name)); }
        out.append(" is not one the analysis tracks here");
        return;
    }
    let t = bce_node_ty(x);
    let xk = g_ast_nodes[x as i64].kind;
    if (xk == NK_INDEX || xk == NK_DOT || xk == NK_CALL) && !bce_is_index_t(t) {
        bce_expr_text_into(out, x);
        out.append(" is read out of an element, a field or a call result, whose value the analysis does not know; an index type (`u32 in a`) for what is stored there carries it (§3.11)");
        return;
    }
    if !xt.ok {
        if xk == NK_IDENT && t != NO_ID && g_ast_types[t as i64].kind == TY_INT && g_ast_types[t as i64].storage == IS_U64 {
            bce_expr_text_into(out, x);
            out.append(" is a u64 variable, which the analysis does not track; an i64 or an index type is");
            return;
        }
        out.append("the analysis cannot relate ");
        bce_expr_text_into(out, x);
        out.append(" to ");
        if obj != NO_ID { bce_expr_text_into(out, obj); }
        else { out.append(ast_str(g_tc_vars[bce_ix_arr(into) as i64].name)); }
        out.append(".len");
        return;
    }
    if !bce_query(bce_zero(), xt.b, xt.off) {
        out.append("nothing shows ");
        bce_expr_text_into(out, x);
        out.append(" >= 0");
        return;
    }
    out.append("nothing shows ");
    bce_expr_text_into(out, x);
    out.append(if slack < 0 { " < " } else { " <= " });
    if obj != NO_ID { bce_expr_text_into(out, obj); }
    else { out.append(ast_str(g_tc_vars[bce_ix_arr(into) as i64].name)); }
    out.append(".len");
    if bce_is_index_t(t) && obj != NO_ID {
        out.append("; ");
        bce_expr_text_into(out, x);
        out.append(" is a ");
        dump_type(out, t);
        out.append(", so `assert(");
        bce_expr_text_into(out, obj);
        out.append(".len >= ");
        out.append(ast_str(g_tc_vars[bce_ix_arr(t) as i64].name));
        out.append(".len)` where neither changes after it would settle it");
    }
}

fn bce_proven_why(out: u8[>..]&, x: u32, obj: u32, xt: BceTerm, lent: BceTerm, slack: i64, into: u32) {
    let t = bce_node_ty(x);
    if bce_is_index_t(t) {
        out.append("index type ");
        dump_type(out, t);
        return;
    }
    let xk = g_ast_nodes[x as i64].kind;
    if xk == NK_INTLIT {
        out.append("constant ");
        bce_expr_text_into(out, x);
        out.append(if slack < 0 { " < " } else { " <= " });
        if obj != NO_ID { bce_expr_text_into(out, obj); }
        else { out.append(ast_str(g_tc_vars[bce_ix_arr(into) as i64].name)); }
        out.append(".len");
        return;
    }
    out.append("flow facts show 0 <= ");
    bce_expr_text_into(out, x);
    out.append(if slack < 0 { " < " } else { " <= " });
    if obj != NO_ID { bce_expr_text_into(out, obj); }
    else { out.append(ast_str(g_tc_vars[bce_ix_arr(into) as i64].name)); }
    out.append(".len");
}

fn bce_record_claim_check(fileidx: i32, line: u32, col: u32, kind: u8, proven: bool, why: const u8[:]) {
    if !g_bce_collect_claims { return; }
    let sp_id = g_bce_judging;
    let fn_id = if sp_id != NO_ID && sp_id < g_tc_specs.len { g_tc_specs[sp_id as i64].fn_id } else { NO_ID };
    g_bce_claim_checks.push(BceClaimCheck {
        spec_id: sp_id,
        fn_id:   fn_id,
        fileidx: fileidx,
        line:    line,
        col:     col,
        kind:    kind,
        proven:  proven,
        why:     ast_text_add(why),
    });
}

fn bce_judge_index(ix_nid: u32, lent: BceTerm) {
    if g_bce_mode == BM_KILLS { return; }
    let ix = g_ast_nodes[ix_nid as i64];
    let it = bce_term_of(ix.b);
    let proven = lent.ok && it.ok && bce_query(bce_zero(), it.b, it.off) &&
                 bce_query(it.b, lent.b, bce_sat_sub(bce_sat_sub(lent.off, it.off), 1));
    if g_bce_probing {
        if !proven && !bce_index_in_range_by_type(ix_nid) { g_bce_probefail = true; }
        return;
    }
    if g_bce_mode == BM_JUDGE {
        g_bce_idxtotal += 1;
        if proven {
            g_bce_nobc[ix_nid as i64] = 1;
            g_bce_idxelided += 1;
        }
        bce_record_line(ix.fileidx, ix.line, proven);
        if g_bce_collect_claims {
            g_bce_tmp_why.clear();
            if proven { bce_proven_why(g_bce_tmp_why, ix.b, ix.a, it, lent, -1, NO_ID); }
            else { bce_kept_why(g_bce_tmp_why, ix.b, ix.a, it, lent, -1, NO_ID); }
            bce_record_claim_check(ix.fileidx, ix.line, ix.col, BCK_INDEX, proven, g_bce_tmp_why[..]);
        }
        if !proven && g_bce_cf_spans.len > 0 {
            g_bce_tmp_why.clear();
            bce_kept_why(g_bce_tmp_why, ix.b, ix.a, it, lent, -1, NO_ID);
            bce_kept_in_checkfree(ix.fileidx, ix.line, ix.col, g_bce_tmp_why[..]);
        }
    }
    bce_checked_facts(it, lent, -1);
}

fn bce_judge_index_cast(ac_nid: u32) {
    if g_bce_mode == BM_KILLS { return; }
    let ac = g_ast_nodes[ac_nid as i64];
    let t = bce_cast_totype(ac_nid);
    let arr = bce_ix_arr(t);
    let pid = if arr != NO_ID && arr < g_bce_ixpid.len { g_bce_ixpid[arr as i64] } else { -1 };
    let lent = if pid >= 0 { BceTerm { ok: true, b: bce_len_base(pid), off: 0 } } else { BceTerm {} };
    let slack: i64 = if bce_ix_upto(t) { 0 } else { -1 };
    let xt = bce_term_of(ac.a);
    let proven = lent.ok && xt.ok && bce_query(bce_zero(), xt.b, xt.off) &&
                 bce_query(xt.b, lent.b, bce_sat_add(bce_sat_sub(lent.off, xt.off), slack));
    if g_bce_probing {
        if !proven { g_bce_probefail = true; }
        return;
    }
    if g_bce_mode == BM_JUDGE {
        g_bce_idxtotal += 1;
        if proven {
            g_bce_nobc[ac_nid as i64] = 1;
            g_bce_idxelided += 1;
        }
        bce_record_line(ac.fileidx, ac.line, proven);
        if g_bce_collect_claims {
            g_bce_tmp_why.clear();
            if proven { bce_proven_why(g_bce_tmp_why, ac.a, NO_ID, xt, lent, slack, t); }
            else { bce_kept_why(g_bce_tmp_why, ac.a, NO_ID, xt, lent, slack, t); }
            bce_record_claim_check(ac.fileidx, ac.line, ac.col, BCK_INDEX_CAST, proven, g_bce_tmp_why[..]);
        }
        if !proven && g_bce_cf_spans.len > 0 {
            g_bce_tmp_why.clear();
            bce_kept_why(g_bce_tmp_why, ac.a, NO_ID, xt, lent, slack, t);
            bce_kept_in_checkfree(ac.fileidx, ac.line, ac.col, g_bce_tmp_why[..]);
        }
    }
    bce_checked_facts(xt, lent, slack);
}

fn bce_judge_slice(se_nid: u32, lent: BceTerm, lot: BceTerm, hit: BceTerm) {
    if g_bce_probing {
        g_bce_probefail = true;
        return;
    }
    let se = g_ast_nodes[se_nid as i64];
    g_bce_sltotal += 1;
    let exactlo = bce_cmp_admissible(lot);
    let exacthi = bce_cmp_admissible(hit);
    let currentlen = lent.b.kind != BK_LEN || bce_base_eq(lent.b, bce_len_base(lent.b.id));
    let lower = lot.ok && exactlo && bce_query(bce_zero(), lot.b, lot.off);
    let ordered = lot.ok && hit.ok && exactlo && exacthi && bce_query(lot.b, hit.b, bce_sat_sub(hit.off, lot.off));
    let upper = hit.ok && lent.ok && exacthi && currentlen && bce_cmp_admissible(lent) &&
                bce_query(hit.b, lent.b, bce_sat_sub(lent.off, hit.off));
    let ok = lower && ordered && upper;
    if ok {
        g_bce_slice_bc[se_nid as i64] = 0;
        g_bce_slelided += 1;
    } else {
        var bc: u8 = 0;
        if !lower { bc = bc | SBC_LOWER; }
        if !ordered { bc = bc | SBC_ORDER; }
        if !upper { bc = bc | SBC_UPPER; }
        g_bce_slice_bc[se_nid as i64] = bc;
    }
    bce_record_line(se.fileidx, se.line, ok);
    if g_bce_collect_claims {
        g_bce_tmp_why.clear();
        if ok {
            g_bce_tmp_why.append("flow facts show 0 <= lo <= hi <= ");
            bce_expr_text_into(g_bce_tmp_why, se.a);
            g_bce_tmp_why.append(".len");
        } else {
            g_bce_tmp_why.append("slice ");
            bce_expr_text_into(g_bce_tmp_why, se_nid);
            g_bce_tmp_why.append(": ");
            if !lent.ok {
                g_bce_tmp_why.append("the length of ");
                bce_expr_text_into(g_bce_tmp_why, se.a);
                g_bce_tmp_why.append(" is not one the analysis tracks here");
            } else if !lot.ok || !hit.ok {
                g_bce_tmp_why.append("the analysis cannot relate the slice's bounds to the length");
            } else if !lower {
                g_bce_tmp_why.append("nothing shows the lower bound >= 0");
            } else if !ordered {
                g_bce_tmp_why.append("nothing shows the lower bound <= the upper bound");
            } else {
                g_bce_tmp_why.append("nothing shows the upper bound <= ");
                bce_expr_text_into(g_bce_tmp_why, se.a);
                g_bce_tmp_why.append(".len");
            }
        }
        bce_record_claim_check(se.fileidx, se.line, se.col, BCK_SLICE, ok, g_bce_tmp_why[..]);
    }
    if !ok && g_bce_cf_spans.len > 0 {
        g_bce_tmp_why.clear();
        g_bce_tmp_why.append("slice ");
        bce_expr_text_into(g_bce_tmp_why, se_nid);
        g_bce_tmp_why.append(": ");
        if !lent.ok {
            g_bce_tmp_why.append("the length of ");
            bce_expr_text_into(g_bce_tmp_why, se.a);
            g_bce_tmp_why.append(" is not one the analysis tracks here");
        } else if !lot.ok || !hit.ok {
            g_bce_tmp_why.append("the analysis cannot relate the slice's bounds to the length");
        } else if !lower {
            g_bce_tmp_why.append("nothing shows the lower bound >= 0");
        } else if !ordered {
            g_bce_tmp_why.append("nothing shows the lower bound <= the upper bound");
        } else {
            g_bce_tmp_why.append("nothing shows the upper bound <= ");
            bce_expr_text_into(g_bce_tmp_why, se.a);
            g_bce_tmp_why.append(".len");
        }
        bce_kept_in_checkfree(se.fileidx, se.line, se.col, g_bce_tmp_why[..]);
    }
}

// ============================================================================
// Unit Steps, Step Counters & Bounded Accumulator Loop Recognition
// ============================================================================

recursive fn bce_in_unit(nid: u32) -> bool {
    if nid == NO_ID { return false; }
    let n = g_ast_nodes[nid as i64];
    if n.kind == NK_INTLIT {
        let iv = g_ast_i64s[n.a as i64];
        return (n.flags & NF_FLAG0) == 0 && (iv == 0 || iv == 1);
    }
    if n.kind == NK_BLOCK { return n.b == 0 && n.c != NO_ID && bce_in_unit(n.c); }
    if n.kind == NK_IFEXPR { return n.c != NO_ID && bce_in_unit(n.b) && bce_in_unit(n.c); }
    return false;
}

recursive fn bce_writes_var(nid: u32, vid: u32) -> bool {
    if nid == NO_ID { return false; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_ASSIGN || k == NK_INCDEC {
        if n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_IDENT && g_tc_nsym[n.a as i64] == vid {
            return true;
        }
    } else if k == NK_VARDECL {
        let cnt = bce_vardecl_def_count(nid);
        var i: u32 = 0;
        while i < cnt {
            if bce_vardecl_def_at(nid, i) == vid { return true; }
            i += 1;
        }
    }
    if k == NK_BLOCK {
        var i: u32 = 0;
        while i < n.b { if bce_writes_var(g_ast_node_ids[(n.a + i) as i64], vid) { return true; } i += 1; }
        return bce_writes_var(n.c, vid);
    }
    if k == NK_IFEXPR || k == NK_SLICEEXPR {
        return bce_writes_var(n.a, vid) || bce_writes_var(n.b, vid) || bce_writes_var(n.c, vid);
    }
    if k == NK_WHILE || k == NK_BINARY || k == NK_ASSIGN || k == NK_INDEX || k == NK_RANGEEXPR {
        return bce_writes_var(n.a, vid) || bce_writes_var(n.b, vid);
    }
    if k == NK_INLINEBLOCK { return bce_writes_var(n.c, vid); }
    if k == NK_LOOPEXPR || k == NK_EARLYBLOCK || k == NK_DEFER {
        return bce_writes_var(n.a, vid);
    }
    if k == NK_FORLOOP {
        let fd = g_ast_fors[n.b as i64];
        return bce_writes_var(fd.iter, vid) || bce_writes_var(fd.body, vid);
    }
    if k == NK_MATCHEXPR {
        if bce_writes_var(n.a, vid) { return true; }
        var i: u32 = 0;
        while i < n.c {
            if bce_writes_var(g_ast_arms[(n.b + i) as i64].body, vid) { return true; }
            i += 1;
        }
        return false;
    }
    if k == NK_CALL {
        if bce_writes_var(n.a, vid) { return true; }
        let cd = g_ast_calls[n.b as i64];
        var i: u32 = 0;
        while i < cd.args_len { if bce_writes_var(g_ast_node_ids[(cd.args_off + i) as i64], vid) { return true; } i += 1; }
        return bce_writes_var(cd.trailing, vid);
    }
    if k == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        var i: u32 = 0;
        while i < vd.inits_len { if bce_writes_var(g_ast_node_ids[(vd.inits_off + i) as i64], vid) { return true; } i += 1; }
        return false;
    }
    if k == NK_RETURN {
        var i: u32 = 0;
        while i < n.b { if bce_writes_var(g_ast_node_ids[(n.a + i) as i64], vid) { return true; } i += 1; }
        return false;
    }
    if k == NK_UNARY || k == NK_DOT || k == NK_ASCAST || k == NK_INCDEC || k == NK_BREAK {
        return bce_writes_var(n.a, vid);
    }
    if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG1) != 0 { return bce_writes_var(n.c, vid); }
        if (n.flags & NF_FLAG0) != 0 { return bce_writes_var(n.a, vid) || bce_writes_var(n.b, vid); }
        var i: u32 = 0;
        while i < n.b { if bce_writes_var(g_ast_node_ids[(n.a + i) as i64], vid) { return true; } i += 1; }
        return false;
    }
    if k == NK_STRUCTLIT {
        let sl = g_ast_slits[n.b as i64];
        var i: u32 = 0;
        while i < sl.inits_len { if bce_writes_var(g_ast_inits[(sl.inits_off + i) as i64].val, vid) { return true; } i += 1; }
        return bce_writes_var(sl.spread, vid);
    }
    if k == NK_FUNVAL { return bce_writes_var(g_ast_funvals[n.b as i64].body, vid); }
    return false;
}

fn bce_is_unit_step(as_nid: u32, vid: u32) -> bool {
    let n = g_ast_nodes[as_nid as i64];
    return n.op == TK_PLUSEQ && (g_tc_nflags[as_nid as i64] & TCNF_ASSIGN_POINTEE) == 0 &&
           bce_in_unit(n.b) && !bce_writes_var(n.b, vid);
}

recursive fn bce_steps_of(nid: u32, vid: u32) -> i64 {
    if nid == NO_ID { return 0; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_ASSIGN {
        if n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_IDENT && g_tc_nsym[n.a as i64] == vid {
            return if bce_is_unit_step(nid, vid) { 1 } else { BCE_INF };
        }
        return bce_sat_add(bce_steps_of(n.a, vid), bce_steps_of(n.b, vid));
    }
    if k == NK_INCDEC {
        if n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_IDENT && g_tc_nsym[n.a as i64] == vid {
            return if n.op == TK_INC { 1 } else { BCE_INF };
        }
        return bce_steps_of(n.a, vid);
    }
    if k == NK_VARDECL {
        let cnt = bce_vardecl_def_count(nid);
        var i: u32 = 0;
        while i < cnt { if bce_vardecl_def_at(nid, i) == vid { return BCE_INF; } i += 1; }
        let vd = g_ast_vardecls[n.b as i64];
        var s: i64 = 0;
        i = 0;
        while i < vd.inits_len { s = bce_sat_add(s, bce_steps_of(g_ast_node_ids[(vd.inits_off + i) as i64], vid)); i += 1; }
        return s;
    }
    if k == NK_WHILE || k == NK_LOOPEXPR || k == NK_FORLOOP || k == NK_FUNVAL {
        return if bce_writes_var(nid, vid) { BCE_INF } else { 0 };
    }
    if k == NK_IFEXPR {
        let tb = bce_steps_of(n.b, vid);
        let eb = bce_steps_of(n.c, vid);
        return bce_sat_add(bce_steps_of(n.a, vid), if tb > eb { tb } else { eb });
    }
    if k == NK_MATCHEXPR {
        var arms: i64 = 0;
        var i:    u32 = 0;
        while i < n.c {
            let as_s = bce_steps_of(g_ast_arms[(n.b + i) as i64].body, vid);
            if as_s > arms { arms = as_s; }
            i += 1;
        }
        return bce_sat_add(bce_steps_of(n.a, vid), arms);
    }
    if k == NK_BLOCK {
        var s: i64 = 0;
        var i: u32 = 0;
        while i < n.b { s = bce_sat_add(s, bce_steps_of(g_ast_node_ids[(n.a + i) as i64], vid)); i += 1; }
        return bce_sat_add(s, bce_steps_of(n.c, vid));
    }
    if k == NK_INLINEBLOCK { return bce_steps_of(n.c, vid); }
    if k == NK_EARLYBLOCK || k == NK_DEFER {
        return bce_steps_of(n.a, vid);
    }
    if k == NK_BINARY || k == NK_INDEX || k == NK_RANGEEXPR {
        return bce_sat_add(bce_steps_of(n.a, vid), bce_steps_of(n.b, vid));
    }
    if k == NK_SLICEEXPR {
        return bce_sat_add(bce_sat_add(bce_steps_of(n.a, vid), bce_steps_of(n.b, vid)), bce_steps_of(n.c, vid));
    }
    if k == NK_CALL {
        var s = bce_steps_of(n.a, vid);
        let cd = g_ast_calls[n.b as i64];
        var i: u32 = 0;
        while i < cd.args_len { s = bce_sat_add(s, bce_steps_of(g_ast_node_ids[(cd.args_off + i) as i64], vid)); i += 1; }
        return bce_sat_add(s, bce_steps_of(cd.trailing, vid));
    }
    if k == NK_RETURN {
        var s: i64 = 0;
        var i: u32 = 0;
        while i < n.b { s = bce_sat_add(s, bce_steps_of(g_ast_node_ids[(n.a + i) as i64], vid)); i += 1; }
        return s;
    }
    if k == NK_UNARY || k == NK_DOT || k == NK_ASCAST || k == NK_BREAK {
        return bce_steps_of(n.a, vid);
    }
    if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG1) != 0 { return bce_steps_of(n.c, vid); }
        if (n.flags & NF_FLAG0) != 0 { return bce_sat_add(bce_steps_of(n.a, vid), bce_steps_of(n.b, vid)); }
        var s: i64 = 0;
        var i: u32 = 0;
        while i < n.b { s = bce_sat_add(s, bce_steps_of(g_ast_node_ids[(n.a + i) as i64], vid)); i += 1; }
        return s;
    }
    if k == NK_STRUCTLIT {
        let sl = g_ast_slits[n.b as i64];
        var s: i64 = 0;
        var i: u32 = 0;
        while i < sl.inits_len { s = bce_sat_add(s, bce_steps_of(g_ast_inits[(sl.inits_off + i) as i64].val, vid)); i += 1; }
        return bce_sat_add(s, bce_steps_of(sl.spread, vid));
    }
    return 0;
}

recursive fn bce_scan_written_vars(nid: u32, dst: u32[>..<]&, base: i64) {
    if nid == NO_ID { return; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_ASSIGN || k == NK_INCDEC {
        if n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_IDENT {
            let vid = g_tc_nsym[n.a as i64];
            if vid != NO_ID {
                var dup = false;
                var j = base;
                while j < dst.len { if dst[j] == vid { dup = true; break; } j += 1; }
                if !dup { dst.push(vid); }
            }
        }
    }
    if k == NK_BLOCK {
        var i: u32 = 0;
        while i < n.b { bce_scan_written_vars(g_ast_node_ids[(n.a + i) as i64], dst, base); i += 1; }
        bce_scan_written_vars(n.c, dst, base);
    } else if k == NK_IFEXPR || k == NK_SLICEEXPR {
        bce_scan_written_vars(n.a, dst, base);
        bce_scan_written_vars(n.b, dst, base);
        bce_scan_written_vars(n.c, dst, base);
    } else if k == NK_WHILE || k == NK_BINARY || k == NK_ASSIGN || k == NK_INDEX || k == NK_RANGEEXPR {
        bce_scan_written_vars(n.a, dst, base);
        bce_scan_written_vars(n.b, dst, base);
    } else if k == NK_INLINEBLOCK {
        bce_scan_written_vars(n.c, dst, base);
    } else if k == NK_LOOPEXPR || k == NK_EARLYBLOCK || k == NK_DEFER {
        bce_scan_written_vars(n.a, dst, base);
    } else if k == NK_FORLOOP {
        let fd = g_ast_fors[n.b as i64];
        bce_scan_written_vars(fd.iter, dst, base);
        bce_scan_written_vars(fd.body, dst, base);
    } else if k == NK_MATCHEXPR {
        bce_scan_written_vars(n.a, dst, base);
        var i: u32 = 0;
        while i < n.c { bce_scan_written_vars(g_ast_arms[(n.b + i) as i64].body, dst, base); i += 1; }
    } else if k == NK_CALL {
        bce_scan_written_vars(n.a, dst, base);
        let cd = g_ast_calls[n.b as i64];
        var i: u32 = 0;
        while i < cd.args_len { bce_scan_written_vars(g_ast_node_ids[(cd.args_off + i) as i64], dst, base); i += 1; }
        bce_scan_written_vars(cd.trailing, dst, base);
    } else if k == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        var i: u32 = 0;
        while i < vd.inits_len { bce_scan_written_vars(g_ast_node_ids[(vd.inits_off + i) as i64], dst, base); i += 1; }
    } else if k == NK_RETURN {
        var i: u32 = 0;
        while i < n.b { bce_scan_written_vars(g_ast_node_ids[(n.a + i) as i64], dst, base); i += 1; }
    } else if k == NK_UNARY || k == NK_DOT || k == NK_ASCAST || k == NK_INCDEC || k == NK_BREAK {
        bce_scan_written_vars(n.a, dst, base);
    } else if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG1) != 0 { bce_scan_written_vars(n.c, dst, base); }
        else if (n.flags & NF_FLAG0) != 0 { bce_scan_written_vars(n.a, dst, base); bce_scan_written_vars(n.b, dst, base); }
        else {
            var i: u32 = 0;
            while i < n.b { bce_scan_written_vars(g_ast_node_ids[(n.a + i) as i64], dst, base); i += 1; }
        }
    } else if k == NK_STRUCTLIT {
        let sl = g_ast_slits[n.b as i64];
        var i: u32 = 0;
        while i < sl.inits_len { bce_scan_written_vars(g_ast_inits[(sl.inits_off + i) as i64].val, dst, base); i += 1; }
        bce_scan_written_vars(sl.spread, dst, base);
    } else if k == NK_FUNVAL {
        bce_scan_written_vars(g_ast_funvals[n.b as i64].body, dst, base);
    }
}

struct BceBoundedAcc {
    ok:  bool = false,
    acc: u32  = NO_ID,
    hi:  i64  = 0,
}

fn bce_strip_int_casts(nid_in: u32) -> u32 {
    var cur = nid_in;
    while cur != NO_ID && g_ast_nodes[cur as i64].kind == NK_ASCAST {
        // Never strip wrapping/narrowing `as!` casts (NF_FLAG0) or casts whose destination cannot represent source.
        if (g_ast_nodes[cur as i64].flags & NF_FLAG0) != 0 { break; }
        let src_ty = bce_node_ty(g_ast_nodes[cur as i64].a);
        let dst_ty = bce_node_ty(cur);
        if src_ty == NO_ID || dst_ty == NO_ID ||
           g_ast_types[src_ty as i64].kind != TY_INT || g_ast_types[dst_ty as i64].kind != TY_INT {
            break;
        }
        let slo, shi = bce_int_range(g_ast_types[src_ty as i64].storage);
        let dlo, dhi = bce_int_range(g_ast_types[dst_ty as i64].storage);
        if slo < dlo || shi > dhi { break; }
        cur = g_ast_nodes[cur as i64].a;
    }
    return cur;
}

recursive fn bce_same_pure_expr(a_in: u32, b_in: u32) -> bool {
    let a = bce_strip_int_casts(a_in);
    let b = bce_strip_int_casts(b_in);
    if a == NO_ID || b == NO_ID { return false; }
    let na = g_ast_nodes[a as i64];
    let nb = g_ast_nodes[b as i64];
    if na.kind != nb.kind { return false; }
    if na.kind == NK_IDENT {
        let va = g_tc_nsym[a as i64];
        return va != NO_ID && va == g_tc_nsym[b as i64];
    }
    if na.kind == NK_INDEX {
        return bce_same_pure_expr(na.a, nb.a) && bce_same_pure_expr(na.b, nb.b);
    }
    if na.kind == NK_INTLIT {
        return (na.flags & NF_FLAG0) == 0 && (nb.flags & NF_FLAG0) == 0 &&
               g_ast_i64s[na.a as i64] == g_ast_i64s[nb.a as i64];
    }
    return false;
}

recursive fn bce_count_var_writes(nid: u32, vid: u32) -> i32 {
    if nid == NO_ID || vid == NO_ID { return 0; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    var count: i32 = 0;
    if k == NK_ASSIGN || k == NK_INCDEC {
        if n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_IDENT && g_tc_nsym[n.a as i64] == vid {
            count += 1;
        }
    } else if k == NK_VARDECL {
        let cnt = bce_vardecl_def_count(nid);
        var i: u32 = 0;
        while i < cnt { if bce_vardecl_def_at(nid, i) == vid { count += 1; } i += 1; }
    }
    if k == NK_BLOCK {
        var i: u32 = 0;
        while i < n.b { count += bce_count_var_writes(g_ast_node_ids[(n.a + i) as i64], vid); i += 1; }
        count += bce_count_var_writes(n.c, vid);
    } else if k == NK_IFEXPR || k == NK_SLICEEXPR {
        count += bce_count_var_writes(n.a, vid) + bce_count_var_writes(n.b, vid) + bce_count_var_writes(n.c, vid);
    } else if k == NK_WHILE || k == NK_BINARY || k == NK_ASSIGN || k == NK_INDEX || k == NK_RANGEEXPR {
        count += bce_count_var_writes(n.a, vid) + bce_count_var_writes(n.b, vid);
    } else if k == NK_INLINEBLOCK {
        count += bce_count_var_writes(n.c, vid);
    } else if k == NK_LOOPEXPR || k == NK_EARLYBLOCK || k == NK_DEFER {
        count += bce_count_var_writes(n.a, vid);
    } else if k == NK_FORLOOP {
        let fd = g_ast_fors[n.b as i64];
        count += bce_count_var_writes(fd.iter, vid) + bce_count_var_writes(fd.body, vid);
    } else if k == NK_MATCHEXPR {
        count += bce_count_var_writes(n.a, vid);
        var i: u32 = 0;
        while i < n.c { count += bce_count_var_writes(g_ast_arms[(n.b + i) as i64].body, vid); i += 1; }
    } else if k == NK_CALL {
        count += bce_count_var_writes(n.a, vid);
        let cd = g_ast_calls[n.b as i64];
        var i: u32 = 0;
        while i < cd.args_len { count += bce_count_var_writes(g_ast_node_ids[(cd.args_off + i) as i64], vid); i += 1; }
        count += bce_count_var_writes(cd.trailing, vid);
    } else if k == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        var i: u32 = 0;
        while i < vd.inits_len { count += bce_count_var_writes(g_ast_node_ids[(vd.inits_off + i) as i64], vid); i += 1; }
    } else if k == NK_RETURN {
        var i: u32 = 0;
        while i < n.b { count += bce_count_var_writes(g_ast_node_ids[(n.a + i) as i64], vid); i += 1; }
    } else if k == NK_UNARY || k == NK_DOT || k == NK_ASCAST || k == NK_INCDEC || k == NK_BREAK {
        count += bce_count_var_writes(n.a, vid);
    } else if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG1) != 0 { count += bce_count_var_writes(n.c, vid); }
        else if (n.flags & NF_FLAG0) != 0 { count += bce_count_var_writes(n.a, vid) + bce_count_var_writes(n.b, vid); }
        else {
            var i: u32 = 0;
            while i < n.b { count += bce_count_var_writes(g_ast_node_ids[(n.a + i) as i64], vid); i += 1; }
        }
    } else if k == NK_STRUCTLIT {
        let sl = g_ast_slits[n.b as i64];
        var i: u32 = 0;
        while i < sl.inits_len { count += bce_count_var_writes(g_ast_inits[(sl.inits_off + i) as i64].val, vid); i += 1; }
        count += bce_count_var_writes(sl.spread, vid);
    } else if k == NK_FUNVAL {
        count += bce_count_var_writes(g_ast_funvals[n.b as i64].body, vid);
    }
    return count;
}

recursive fn bce_always_exits_node(nid: u32) -> bool {
    if nid == NO_ID { return false; }
    let n = g_ast_nodes[nid as i64];
    if n.kind == NK_RETURN || n.kind == NK_BREAK || n.kind == NK_CONTINUE { return true; }
    if n.kind == NK_BLOCK {
        var i: u32 = 0;
        while i < n.b {
            if bce_always_exits_node(g_ast_node_ids[(n.a + i) as i64]) { return true; }
            i += 1;
        }
        return bce_always_exits_node(n.c);
    }
    return false;
}

recursive fn bce_pure_no_side_effects(nid: u32) -> bool {
    if nid == NO_ID { return true; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_ASSIGN || k == NK_INCDEC || k == NK_CALL || k == NK_DEFER { return false; }
    if k == NK_BLOCK {
        var i: u32 = 0;
        while i < n.b { if !bce_pure_no_side_effects(g_ast_node_ids[(n.a + i) as i64]) { return false; } i += 1; }
        return bce_pure_no_side_effects(n.c);
    }
    if k == NK_IFEXPR || k == NK_SLICEEXPR {
        return bce_pure_no_side_effects(n.a) && bce_pure_no_side_effects(n.b) && bce_pure_no_side_effects(n.c);
    }
    if k == NK_WHILE || k == NK_BINARY || k == NK_INDEX || k == NK_RANGEEXPR {
        return bce_pure_no_side_effects(n.a) && bce_pure_no_side_effects(n.b);
    }
    if k == NK_INLINEBLOCK { return bce_pure_no_side_effects(n.c); }
    if k == NK_LOOPEXPR || k == NK_EARLYBLOCK { return bce_pure_no_side_effects(n.a); }
    if k == NK_FORLOOP {
        let fd = g_ast_fors[n.b as i64];
        return bce_pure_no_side_effects(fd.iter) && bce_pure_no_side_effects(fd.body);
    }
    if k == NK_MATCHEXPR {
        if !bce_pure_no_side_effects(n.a) { return false; }
        var i: u32 = 0;
        while i < n.c { if !bce_pure_no_side_effects(g_ast_arms[(n.b + i) as i64].body) { return false; } i += 1; }
        return true;
    }
    if k == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        var i: u32 = 0;
        while i < vd.inits_len { if !bce_pure_no_side_effects(g_ast_node_ids[(vd.inits_off + i) as i64]) { return false; } i += 1; }
        return true;
    }
    if k == NK_RETURN {
        var i: u32 = 0;
        while i < n.b { if !bce_pure_no_side_effects(g_ast_node_ids[(n.a + i) as i64]) { return false; } i += 1; }
        return true;
    }
    if k == NK_UNARY || k == NK_DOT || k == NK_ASCAST || k == NK_BREAK { return bce_pure_no_side_effects(n.a); }
    if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG1) != 0 { return bce_pure_no_side_effects(n.c); }
        if (n.flags & NF_FLAG0) != 0 { return bce_pure_no_side_effects(n.a) && bce_pure_no_side_effects(n.b); }
        var i: u32 = 0;
        while i < n.b { if !bce_pure_no_side_effects(g_ast_node_ids[(n.a + i) as i64]) { return false; } i += 1; }
        return true;
    }
    if k == NK_STRUCTLIT {
        let sl = g_ast_slits[n.b as i64];
        var i: u32 = 0;
        while i < sl.inits_len { if !bce_pure_no_side_effects(g_ast_inits[(sl.inits_off + i) as i64].val) { return false; } i += 1; }
        return bce_pure_no_side_effects(sl.spread);
    }
    return true;
}

var g_bce_ib_bvar:  u32[>..<] = [];
var g_bce_ib_bnode: u32[>..<] = [];

fn bce_pure_inline_return_expr(ib_nid: u32) -> u32 {
    if ib_nid == NO_ID { return NO_ID; }
    let ib = g_ast_nodes[ib_nid as i64];
    if ib.c == NO_ID { return NO_ID; }
    let bd = g_ast_nodes[ib.c as i64];
    var i: u32 = 0;
    while i < bd.b {
        if g_ast_nodes[g_ast_node_ids[(bd.a + i) as i64] as i64].kind == NK_DEFER { return NO_ID; }
        i += 1;
    }
    let last = if bd.c == NO_ID && bd.b > 0 { g_ast_node_ids[(bd.a + bd.b - 1) as i64] } else { NO_ID };
    let last_ret = last != NO_ID && g_ast_nodes[last as i64].kind == NK_RETURN;
    i = 0;
    while i < bd.b {
        let st = g_ast_node_ids[(bd.a + i) as i64];
        if last_ret && st == last { i += 1; continue; }
        if bce_returns_to(st, ib.a) { return NO_ID; }
        if !bce_inline_arg(st) { return NO_ID; }
        let vd = g_ast_vardecls[g_ast_nodes[st as i64].b as i64];
        if bce_vardecl_def_count(st) != 1 || vd.inits_len != 1 { return NO_ID; }
        let dv = bce_vardecl_def_at(st, 0);
        if dv == NO_ID { return NO_ID; }
        g_bce_ib_bvar.push(dv);
        g_bce_ib_bnode.push(g_ast_node_ids[vd.inits_off as i64]);
        i += 1;
    }
    if last_ret {
        let rn = g_ast_nodes[last as i64];
        if g_tc_naux[last as i64] == ib.a && rn.b == 1 {
            let rv = g_ast_node_ids[rn.a as i64];
            if bce_returns_to(rv, ib.a) { return NO_ID; }
            return rv;
        }
    }
    return if bce_returns_to(bd.c, ib.a) { NO_ID } else { bd.c };
}

fn bce_cond_match_side(side: u32, elem: u32, bind_base: i64) -> bool {
    let s = bce_strip_int_casts(side);
    if bce_same_pure_expr(s, elem) { return true; }
    if s != NO_ID && g_ast_nodes[s as i64].kind == NK_IDENT {
        let vid = g_tc_nsym[s as i64];
        if vid != NO_ID {
            var j = g_bce_ib_bvar.len;
            while j > bind_base {
                j -= 1;
                if g_bce_ib_bvar[j] == vid {
                    return bce_same_pure_expr(g_bce_ib_bnode[j], elem);
                }
            }
        }
    }
    return false;
}

recursive fn bce_collect_cond_elem_range(cond: u32, elem: u32, bind_base: i64,
                                         has_lo: bool&, lo: i64&, has_hi: bool&, hi: i64&) {
    if cond == NO_ID { return; }
    let n = g_ast_nodes[cond as i64];
    if n.kind == NK_INLINEBLOCK {
        let mark = g_bce_ib_bvar.len;
        let ret = bce_pure_inline_return_expr(cond);
        if ret != NO_ID {
            bce_collect_cond_elem_range(ret, elem, bind_base, has_lo, lo, has_hi, hi);
        }
        if g_bce_ib_bvar.len > mark {
            g_bce_ib_bvar.pop_n(g_bce_ib_bvar.len - mark);
            g_bce_ib_bnode.pop_n(g_bce_ib_bnode.len - mark);
        }
        return;
    }
    if n.kind != NK_BINARY { return; }
    let op = n.op;
    if op == TK_ANDAND {
        bce_collect_cond_elem_range(n.a, elem, bind_base, has_lo, lo, has_hi, hi);
        bce_collect_cond_elem_range(n.b, elem, bind_base, has_lo, lo, has_hi, hi);
        return;
    }
    if op != TK_LT && op != TK_LTEQ && op != TK_GT && op != TK_GTEQ { return; }
    let rs = bce_strip_int_casts(n.b);
    let ls = bce_strip_int_casts(n.a);
    let r_lit = rs != NO_ID && g_ast_nodes[rs as i64].kind == NK_INTLIT && (g_ast_nodes[rs as i64].flags & NF_FLAG0) == 0;
    let l_lit = ls != NO_ID && g_ast_nodes[ls as i64].kind == NK_INTLIT && (g_ast_nodes[ls as i64].flags & NF_FLAG0) == 0;
    if bce_cond_match_side(n.a, elem, bind_base) && r_lit {
        let rv = g_ast_i64s[g_ast_nodes[rs as i64].a as i64];
        if op == TK_GTEQ { has_lo = true; if rv > lo { lo = rv; } }
        else if op == TK_GT { has_lo = true; if rv + 1 > lo { lo = rv + 1; } }
        else if op == TK_LTEQ { has_hi = true; if rv < hi { hi = rv; } }
        else if op == TK_LT { has_hi = true; if rv - 1 < hi { hi = rv - 1; } }
    } else if bce_cond_match_side(n.b, elem, bind_base) && l_lit {
        let lv = g_ast_i64s[g_ast_nodes[ls as i64].a as i64];
        if op == TK_LTEQ { has_lo = true; if lv > lo { lo = lv; } }
        else if op == TK_LT { has_lo = true; if lv + 1 > lo { lo = lv + 1; } }
        else if op == TK_GTEQ { has_hi = true; if lv < hi { hi = lv; } }
        else if op == TK_GT { has_hi = true; if lv - 1 < hi { hi = lv - 1; } }
    }
}

// ============================================================================
// Static AST Scans: HasJumps, ProbeShape, DeclaredIn, Ref/Bound/FieldIndexed, Mark
// ============================================================================

recursive fn bce_has_jumps(nid: u32, breaks: bool, continues: bool) -> bool {
    if nid == NO_ID { return false; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if (breaks && k == NK_BREAK) || (continues && k == NK_CONTINUE) { return true; }
    if k == NK_WHILE || k == NK_LOOPEXPR || k == NK_FORLOOP { return false; }
    var brk = breaks;
    if k == NK_EARLYBLOCK { brk = false; }
    if !brk && !continues { return false; }
    if k == NK_BLOCK {
        var i: u32 = 0;
        while i < n.b { if bce_has_jumps(g_ast_node_ids[(n.a + i) as i64], brk, continues) { return true; } i += 1; }
        return bce_has_jumps(n.c, brk, continues);
    }
    if k == NK_INLINEBLOCK { return bce_has_jumps(n.c, brk, continues); }
    if k == NK_EARLYBLOCK || k == NK_DEFER {
        return bce_has_jumps(n.a, brk, continues);
    }
    if k == NK_IFEXPR || k == NK_SLICEEXPR {
        return bce_has_jumps(n.a, brk, continues) || bce_has_jumps(n.b, brk, continues) || bce_has_jumps(n.c, brk, continues);
    }
    if k == NK_BINARY || k == NK_ASSIGN || k == NK_INDEX || k == NK_RANGEEXPR {
        return bce_has_jumps(n.a, brk, continues) || bce_has_jumps(n.b, brk, continues);
    }
    if k == NK_MATCHEXPR {
        if bce_has_jumps(n.a, brk, continues) { return true; }
        var i: u32 = 0;
        while i < n.c { if bce_has_jumps(g_ast_arms[(n.b + i) as i64].body, brk, continues) { return true; } i += 1; }
        return false;
    }
    if k == NK_CALL {
        if bce_has_cinfo(nid) {
            let ci = g_tc_calls[g_tc_naux[nid as i64] as i64];
            if ci.val_args_len > 0 {
                if n.a != NO_ID && g_ast_nodes[n.a as i64].kind != NK_DOT {
                    if bce_has_jumps(n.a, brk, continues) { return true; }
                }
                var i: u32 = 0;
                while i < ci.val_args_len {
                    if bce_has_jumps(g_tc_call_args[(ci.val_args_off + i) as i64], brk, continues) { return true; }
                    i += 1;
                }
            } else {
                if bce_has_jumps(n.a, brk, continues) { return true; }
                let cd = g_ast_calls[n.b as i64];
                var i: u32 = 0;
                while i < cd.args_len {
                    if bce_has_jumps(g_ast_node_ids[(cd.args_off + i) as i64], brk, continues) { return true; }
                    i += 1;
                }
            }
            if bce_has_jumps(ci.fv_body, brk, continues) { return true; }
        } else {
            if bce_has_jumps(n.a, brk, continues) { return true; }
            let cd = g_ast_calls[n.b as i64];
            var i: u32 = 0;
            while i < cd.args_len {
                if bce_has_jumps(g_ast_node_ids[(cd.args_off + i) as i64], brk, continues) { return true; }
                i += 1;
            }
            if bce_has_jumps(bce_call_defaultinit(nid), brk, continues) { return true; }
        }
        return false;
    }
    if k == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        var i: u32 = 0;
        while i < vd.inits_len { if bce_has_jumps(g_ast_node_ids[(vd.inits_off + i) as i64], brk, continues) { return true; } i += 1; }
        return false;
    }
    if k == NK_RETURN {
        var i: u32 = 0;
        while i < n.b { if bce_has_jumps(g_ast_node_ids[(n.a + i) as i64], brk, continues) { return true; } i += 1; }
        return false;
    }
    if k == NK_UNARY || k == NK_DOT || k == NK_ASCAST || k == NK_INCDEC || k == NK_BREAK {
        return bce_has_jumps(n.a, brk, continues);
    }
    if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG1) != 0 { return bce_has_jumps(n.c, brk, continues); }
        if (n.flags & NF_FLAG0) != 0 { return bce_has_jumps(n.a, brk, continues) || bce_has_jumps(n.b, brk, continues); }
        var i: u32 = 0;
        while i < n.b { if bce_has_jumps(g_ast_node_ids[(n.a + i) as i64], brk, continues) { return true; } i += 1; }
        return false;
    }
    if k == NK_STRUCTLIT {
        let sl = g_ast_slits[n.b as i64];
        var i: u32 = 0;
        while i < sl.inits_len { if bce_has_jumps(g_ast_inits[(sl.inits_off + i) as i64].val, brk, continues) { return true; } i += 1; }
        return bce_has_jumps(sl.spread, brk, continues);
    }
    return false;
}

fn bce_plain_i64(vid: u32) -> bool {
    if vid == NO_ID || !bce_int_base_var(vid) { return false; }
    let vd = g_tc_vars[vid as i64];
    if (vd.flags & (VF_ISPARAM | VF_CAPTURED | VF_ISGLOBAL)) != 0 || bce_is_addrof(vid) { return false; }
    return vd.type_id != NO_ID && g_ast_types[vd.type_id as i64].storage == IS_I64;
}

fn bce_match_bounded_acc_loop(w_nid: u32) -> BceBoundedAcc {
    if g_bce_mode == BM_KILLS { return BceBoundedAcc {}; }
    let wn = g_ast_nodes[w_nid as i64];
    if wn.b == NO_ID || g_ast_nodes[wn.b as i64].kind != NK_BLOCK { return BceBoundedAcc {}; }
    let bd = g_ast_nodes[wn.b as i64];
    if bd.c != NO_ID || bd.b < 3 || bce_has_jumps(wn.b, false, true) { return BceBoundedAcc {}; }
    var stepv: u32 = NO_ID;
    var basev: u32 = NO_ID;
    var maxk:  i64 = 0;
    var gi:    u32 = 0;
    while gi < bd.b {
        let st = g_ast_node_ids[(bd.a + gi) as i64];
        let ie = g_ast_nodes[st as i64];
        if ie.kind == NK_IFEXPR && ie.c == NO_ID && bce_always_exits_node(ie.b) && ie.a != NO_ID {
            let cmp = g_ast_nodes[ie.a as i64];
            if cmp.kind == NK_BINARY && (cmp.op == TK_EQ || cmp.op == TK_GTEQ || cmp.op == TK_LTEQ) {
                var diffnode = NO_ID;
                var klit = NO_ID;
                let r_s = bce_strip_int_casts(cmp.b);
                let l_s = bce_strip_int_casts(cmp.a);
                if r_s != NO_ID && g_ast_nodes[r_s as i64].kind == NK_INTLIT &&
                   (g_ast_nodes[r_s as i64].flags & NF_FLAG0) == 0 && (cmp.op == TK_EQ || cmp.op == TK_GTEQ) {
                    diffnode = cmp.a;
                    klit = r_s;
                } else if l_s != NO_ID && g_ast_nodes[l_s as i64].kind == NK_INTLIT &&
                          (g_ast_nodes[l_s as i64].flags & NF_FLAG0) == 0 && (cmp.op == TK_EQ || cmp.op == TK_LTEQ) {
                    diffnode = cmp.b;
                    klit = l_s;
                }
                let sub_id = bce_strip_int_casts(diffnode);
                if sub_id != NO_ID && klit != NO_ID && g_ast_nodes[sub_id as i64].kind == NK_BINARY &&
                   g_ast_nodes[sub_id as i64].op == TK_MINUS {
                    let kv = g_ast_i64s[g_ast_nodes[klit as i64].a as i64];
                    if kv >= 1 && kv <= 18 {
                        let subn = g_ast_nodes[sub_id as i64];
                        let si = bce_strip_int_casts(subn.a);
                        let bi = bce_strip_int_casts(subn.b);
                        if si != NO_ID && bi != NO_ID && g_ast_nodes[si as i64].kind == NK_IDENT &&
                           g_ast_nodes[bi as i64].kind == NK_IDENT {
                            let sv = g_tc_nsym[si as i64];
                            let bv = g_tc_nsym[bi as i64];
                            if sv != NO_ID && bv != NO_ID && sv != bv {
                                stepv = sv;
                                basev = bv;
                                maxk = kv;
                                break;
                            }
                        }
                    }
                }
            }
        }
        gi += 1;
    }
    if stepv == NO_ID || gi >= bd.b { return BceBoundedAcc {}; }
    if !bce_plain_i64(stepv) || !bce_plain_i64(basev) { return BceBoundedAcc {}; }
    if bce_count_var_writes(wn.a, stepv) != 0 || bce_count_var_writes(wn.b, stepv) != 1 ||
       bce_count_var_writes(wn.a, basev) != 0 || bce_count_var_writes(wn.b, basev) != 0 {
        return BceBoundedAcc {};
    }
    let sb = bce_var_base(stepv);
    let bb = bce_var_base(basev);
    if !bce_query(sb, bb, 0) || !bce_query(bb, sb, 0) { return BceBoundedAcc {}; }
    var step_ok = false;
    var step_idx: u32 = bd.b;
    var k = gi + 1;
    while k < bd.b {
        let sn = g_ast_nodes[g_ast_node_ids[(bd.a + k) as i64] as i64];
        if sn.kind == NK_INCDEC && sn.op == TK_INC {
            if sn.a != NO_ID && g_ast_nodes[sn.a as i64].kind == NK_IDENT && g_tc_nsym[sn.a as i64] == stepv {
                step_ok = true;
                step_idx = k;
                break;
            }
        } else if sn.kind == NK_ASSIGN && sn.op == TK_PLUSEQ {
            if sn.a != NO_ID && g_ast_nodes[sn.a as i64].kind == NK_IDENT && g_tc_nsym[sn.a as i64] == stepv &&
               sn.b != NO_ID && g_ast_nodes[sn.b as i64].kind == NK_INTLIT &&
               (g_ast_nodes[sn.b as i64].flags & NF_FLAG0) == 0 && g_ast_i64s[g_ast_nodes[sn.b as i64].a as i64] == 1 {
                step_ok = true;
                step_idx = k;
                break;
            }
        }
        k += 1;
    }
    if !step_ok { return BceBoundedAcc {}; }
    k = 0;
    while k < gi {
        if !bce_pure_no_side_effects(g_ast_node_ids[(bd.a + k) as i64]) { return BceBoundedAcc {}; }
        k += 1;
    }
    var accv:    u32 = NO_ID;
    var radix:   i64 = 0;
    var addend:  u32 = NO_ID;
    var acc_idx: u32 = bd.b;
    var ai = gi + 1;
    while ai < step_idx {
        let st_id = g_ast_node_ids[(bd.a + ai) as i64];
        let as_n = g_ast_nodes[st_id as i64];
        if as_n.kind == NK_ASSIGN && as_n.op == TK_ASSIGN && as_n.a != NO_ID &&
           g_ast_nodes[as_n.a as i64].kind == NK_IDENT && as_n.b != NO_ID &&
           g_ast_nodes[as_n.b as i64].kind == NK_BINARY && g_ast_nodes[as_n.b as i64].op == TK_PLUS {
            let cand_acc = g_tc_nsym[as_n.a as i64];
            if cand_acc != NO_ID {
                let sum = g_ast_nodes[as_n.b as i64];
                var side: i32 = 0;
                while side < 2 {
                    let mnode = if side == 0 { sum.a } else { sum.b };
                    let anode = if side == 0 { sum.b } else { sum.a };
                    if mnode != NO_ID && g_ast_nodes[mnode as i64].kind == NK_BINARY &&
                       g_ast_nodes[mnode as i64].op == TK_MUL {
                        let mn = g_ast_nodes[mnode as i64];
                        let ml1 = bce_strip_int_casts(mn.a);
                        let mr1 = bce_strip_int_casts(mn.b);
                        if ml1 != NO_ID && mr1 != NO_ID && g_ast_nodes[ml1 as i64].kind == NK_IDENT &&
                           g_tc_nsym[ml1 as i64] == cand_acc && g_ast_nodes[mr1 as i64].kind == NK_INTLIT &&
                           (g_ast_nodes[mr1 as i64].flags & NF_FLAG0) == 0 {
                            let rv = g_ast_i64s[g_ast_nodes[mr1 as i64].a as i64];
                            if rv >= 2 && rv <= 16 { accv = cand_acc; radix = rv; addend = anode; break; }
                        }
                        if mr1 != NO_ID && ml1 != NO_ID && g_ast_nodes[mr1 as i64].kind == NK_IDENT &&
                           g_tc_nsym[mr1 as i64] == cand_acc && g_ast_nodes[ml1 as i64].kind == NK_INTLIT &&
                           (g_ast_nodes[ml1 as i64].flags & NF_FLAG0) == 0 {
                            let rv = g_ast_i64s[g_ast_nodes[ml1 as i64].a as i64];
                            if rv >= 2 && rv <= 16 { accv = cand_acc; radix = rv; addend = anode; break; }
                        }
                    }
                    side += 1;
                }
                if accv != NO_ID { acc_idx = ai; break; }
            }
        }
        if !bce_pure_no_side_effects(st_id) { return BceBoundedAcc {}; }
        ai += 1;
    }
    if accv == NO_ID { return BceBoundedAcc {}; }
    // Ensure no other statement after `gi` (besides `acc_idx` and `step_idx`) has side effects on buffer/vars.
    var ck = gi + 1;
    while ck < bd.b {
        if ck != acc_idx && ck != step_idx {
            if !bce_pure_no_side_effects(g_ast_node_ids[(bd.a + ck) as i64]) { return BceBoundedAcc {}; }
        }
        ck += 1;
    }
    if !bce_plain_i64(accv) || accv == stepv || accv == basev { return BceBoundedAcc {}; }
    if bce_count_var_writes(wn.a, accv) != 0 || bce_count_var_writes(wn.b, accv) != 1 { return BceBoundedAcc {}; }
    let ab = bce_var_base(accv);
    if !bce_query(bce_zero(), ab, 0) { return BceBoundedAcc {}; }
    let acc_hi0 = bce_dist(ab, bce_zero());
    if acc_hi0 == BCE_INF || acc_hi0 < 0 || acc_hi0 >= BCE_LENMAX { return BceBoundedAcc {}; }
    if !bce_pure_no_side_effects(addend) { return BceBoundedAcc {}; }
    let unwrapped = bce_strip_int_casts(addend);
    var elem = unwrapped;
    var bias: i64 = 0;
    if unwrapped != NO_ID && g_ast_nodes[unwrapped as i64].kind == NK_BINARY &&
       g_ast_nodes[unwrapped as i64].op == TK_MINUS {
        let subn = g_ast_nodes[unwrapped as i64];
        let bl = bce_strip_int_casts(subn.b);
        if bl == NO_ID || g_ast_nodes[bl as i64].kind != NK_INTLIT ||
           (g_ast_nodes[bl as i64].flags & NF_FLAG0) != 0 {
            return BceBoundedAcc {};
        }
        elem = bce_strip_int_casts(subn.a);
        bias = g_ast_i64s[g_ast_nodes[bl as i64].a as i64];
    }
    var has_lo = false;
    var has_hi = false;
    var elo = BCE_MIN_I64;
    var ehi = BCE_INF;
    let bbase = g_bce_ib_bvar.len;
    bce_collect_cond_elem_range(wn.a, elem, bbase, has_lo, elo, has_hi, ehi);
    if g_bce_ib_bvar.len > bbase {
        g_bce_ib_bvar.pop_n(g_bce_ib_bvar.len - bbase);
        g_bce_ib_bnode.pop_n(g_bce_ib_bnode.len - bbase);
    }
    if !has_lo || !has_hi || elo < bias { return BceBoundedAcc {}; }
    let maxd = ehi - bias;
    if maxd < 0 || maxd > 255 { return BceBoundedAcc {}; }
    var hi = acc_hi0;
    var t: i64 = 0;
    while t < maxk {
        if hi > (BCE_LENMAX - maxd) / radix { return BceBoundedAcc {}; }
        hi = hi * radix + maxd;
        t += 1;
    }
    return BceBoundedAcc { ok: true, acc: accv, hi: hi };
}

recursive fn bce_probe_shape(nid: u32, has_idx: bool&) -> bool {
    if nid == NO_ID { return true; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_INDEX { has_idx = true; }
    else if k != NK_BINARY && k != NK_UNARY && k != NK_IDENT && k != NK_DOT &&
            k != NK_ASCAST && k != NK_INTLIT && k != NK_FLTLIT && k != NK_BOOLLIT &&
            k != NK_NULLLIT {
        return false;
    }
    if k == NK_BINARY || k == NK_INDEX {
        return bce_probe_shape(n.a, has_idx) && bce_probe_shape(n.b, has_idx);
    }
    if k == NK_UNARY || k == NK_DOT || k == NK_ASCAST {
        return bce_probe_shape(n.a, has_idx);
    }
    return true;
}

recursive fn bce_declared_in(nid: u32, ep: u32) {
    if nid == NO_ID { return; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_VARDECL {
        let cnt = bce_vardecl_def_count(nid);
        var i: u32 = 0;
        while i < cnt {
            let d = bce_vardecl_def_at(nid, i);
            if d != NO_ID && d < g_bce_fresh_mark.len { g_bce_fresh_mark[d as i64] = ep; }
            i += 1;
        }
        let vd = g_ast_vardecls[n.b as i64];
        i = 0;
        while i < vd.inits_len { bce_declared_in(g_ast_node_ids[(vd.inits_off + i) as i64], ep); i += 1; }
        return;
    }
    if k == NK_FORLOOP {
        let vdef = g_tc_nsym[nid as i64];
        if vdef != NO_ID && vdef < g_bce_fresh_mark.len { g_bce_fresh_mark[vdef as i64] = ep; }
        let idxdef = if n.b < g_tc_for_idx.len { g_tc_for_idx[n.b as i64] } else { NO_ID };
        if idxdef != NO_ID && idxdef < g_bce_fresh_mark.len { g_bce_fresh_mark[idxdef as i64] = ep; }
        let fd = g_ast_fors[n.b as i64];
        bce_declared_in(fd.iter, ep);
        bce_declared_in(fd.body, ep);
        return;
    }
    if k == NK_MATCHEXPR {
        bce_declared_in(n.a, ep);
        var i: u32 = 0;
        while i < n.c {
            let aidx = (n.b + i) as i64;
            let bv = if aidx < g_tc_arm_binder.len { g_tc_arm_binder[aidx] } else { NO_ID };
            if bv != NO_ID && bv < g_bce_fresh_mark.len { g_bce_fresh_mark[bv as i64] = ep; }
            bce_declared_in(g_ast_arms[aidx].body, ep);
            i += 1;
        }
        return;
    }
    if k == NK_CALL {
        if bce_has_cinfo(nid) {
            let ci = g_tc_calls[g_tc_naux[nid as i64] as i64];
            var pi: u32 = 0;
            while pi < ci.fv_params_len {
                let pv = g_tc_var_ids[(ci.fv_params_off + pi) as i64];
                if pv != NO_ID && pv < g_bce_fresh_mark.len { g_bce_fresh_mark[pv as i64] = ep; }
                pi += 1;
            }
            if ci.val_args_len > 0 {
                if n.a != NO_ID && g_ast_nodes[n.a as i64].kind != NK_DOT { bce_declared_in(n.a, ep); }
                var ai: u32 = 0;
                while ai < ci.val_args_len { bce_declared_in(g_tc_call_args[(ci.val_args_off + ai) as i64], ep); ai += 1; }
            } else {
                bce_declared_in(n.a, ep);
                let cd = g_ast_calls[n.b as i64];
                var ai: u32 = 0;
                while ai < cd.args_len { bce_declared_in(g_ast_node_ids[(cd.args_off + ai) as i64], ep); ai += 1; }
            }
            bce_declared_in(ci.fv_body, ep);
        } else {
            bce_declared_in(n.a, ep);
            let cd = g_ast_calls[n.b as i64];
            var ai: u32 = 0;
            while ai < cd.args_len { bce_declared_in(g_ast_node_ids[(cd.args_off + ai) as i64], ep); ai += 1; }
            bce_declared_in(bce_call_defaultinit(nid), ep);
        }
        return;
    }
    if k == NK_BLOCK {
        var i: u32 = 0;
        while i < n.b { bce_declared_in(g_ast_node_ids[(n.a + i) as i64], ep); i += 1; }
        bce_declared_in(n.c, ep);
    } else if k == NK_IFEXPR || k == NK_SLICEEXPR {
        bce_declared_in(n.a, ep);
        bce_declared_in(n.b, ep);
        bce_declared_in(n.c, ep);
    } else if k == NK_WHILE || k == NK_BINARY || k == NK_ASSIGN || k == NK_INDEX || k == NK_RANGEEXPR {
        bce_declared_in(n.a, ep);
        bce_declared_in(n.b, ep);
    } else if k == NK_INLINEBLOCK {
        bce_declared_in(n.c, ep);
    } else if k == NK_LOOPEXPR || k == NK_EARLYBLOCK || k == NK_DEFER {
        bce_declared_in(n.a, ep);
    } else if k == NK_RETURN {
        var i: u32 = 0;
        while i < n.b { bce_declared_in(g_ast_node_ids[(n.a + i) as i64], ep); i += 1; }
    } else if k == NK_UNARY || k == NK_DOT || k == NK_ASCAST || k == NK_INCDEC || k == NK_BREAK {
        bce_declared_in(n.a, ep);
    } else if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG1) != 0 { bce_declared_in(n.c, ep); }
        else if (n.flags & NF_FLAG0) != 0 { bce_declared_in(n.a, ep); bce_declared_in(n.b, ep); }
        else {
            var i: u32 = 0;
            while i < n.b { bce_declared_in(g_ast_node_ids[(n.a + i) as i64], ep); i += 1; }
        }
    } else if k == NK_STRUCTLIT {
        let sl = g_ast_slits[n.b as i64];
        var i: u32 = 0;
        while i < sl.inits_len { bce_declared_in(g_ast_inits[(sl.inits_off + i) as i64].val, ep); i += 1; }
        bce_declared_in(sl.spread, ep);
    }
}

// ============================================================================
// Prescan (`BceMark`)
// ============================================================================

fn bce_mark_addr(nid: u32) {
    var cur = nid;
    while cur != NO_ID {
        let cn = g_ast_nodes[cur as i64];
        if cn.kind == NK_IDENT {
            let vid = g_tc_nsym[cur as i64];
            if vid == NO_ID { return; }
            bce_mark_addrof_var(vid);
            let k, u = bce_ult_of(vid, false);
            if k == UK_OWNED && u != NO_ID && u != vid { bce_mark_addrof_var(u); }
            return;
        }
        if cn.kind == NK_DOT || cn.kind == NK_INDEX || cn.kind == NK_UNARY {
            cur = cn.a;
            continue;
        }
        return;
    }
}

recursive fn bce_pivot_var(nid: u32) -> u32 {
    if nid == NO_ID { return NO_ID; }
    let n = g_ast_nodes[nid as i64];
    if n.kind == NK_IDENT { return g_tc_nsym[nid as i64]; }
    if n.kind == NK_BINARY && (n.op == TK_PLUS || n.op == TK_MINUS) {
        let lv = bce_pivot_var(n.a);
        if lv != NO_ID { return lv; }
        return bce_pivot_var(n.b);
    }
    return NO_ID;
}

fn bce_note_rel_vid(obj: u32, vid: u32) {
    if vid == NO_ID || vid >= g_bce_vf_ep.len { return; }
    let pid = bce_place_of(obj);
    if pid < 0 { return; }
    let vi = vid as i64;
    let has_rel = bce_vf_has(vid, BVF_REL);
    if has_rel {
        var cur = g_bce_rel_head[vi];
        while cur >= 0 {
            let nd = g_bce_rel_pool[cur as i64];
            if nd.val == pid { return; }
            cur = nd.next;
        }
    }
    let prev = if has_rel { g_bce_rel_head[vi] } else { -1 };
    let idx_p = g_bce_rel_pool.len as i32;
    g_bce_rel_pool.push(BceIntNode { val: pid, next: prev });
    g_bce_rel_head[vi] = idx_p;
    let _ = bce_vf_set(vid, BVF_REL);
}

fn bce_note_rel(obj: u32, idx: u32) {
    if idx == NO_ID { return; }
    bce_note_rel_vid(obj, bce_pivot_var(idx));
}

recursive fn bce_len_obj_of(nid: u32) -> u32 {
    if nid == NO_ID { return NO_ID; }
    let n = g_ast_nodes[nid as i64];
    if n.kind == NK_DOT && nid < g_tc_nbi.len && g_tc_nbi[nid as i64] == B_LEN {
        return n.a;
    }
    if n.kind == NK_BINARY && (n.op == TK_PLUS || n.op == TK_MINUS) {
        let a = bce_len_obj_of(n.a);
        if a != NO_ID { return a; }
        if n.op == TK_PLUS { return bce_len_obj_of(n.b); }
    }
    return NO_ID;
}

fn bce_mark_wkind(vid: u32, bit: u8) {
    let b: u32 = if bit == WK_INC { BVF_WK_INC }
                 else if bit == WK_DEC { BVF_WK_DEC }
                 else { BVF_WK_SETW };
    let _ = bce_vf_set(vid, b);
}

recursive fn bce_mark(nid: u32) {
    if nid == NO_ID { return; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_IDENT {
        bce_note_var(g_tc_nsym[nid as i64]);
        return;
    }
    if k == NK_UNARY {
        if n.op == TK_BITAND { bce_mark_addr(n.a); }
        bce_mark(n.a);
        return;
    }
    if k == NK_DOT {
        if nid < g_tc_nbi.len && g_tc_nbi[nid as i64] == B_LEN {
            let _ = bce_place_of(n.a);
        }
        bce_mark(n.a);
        return;
    }
    if k == NK_CALL {
        if bce_has_cinfo(nid) {
            let ci = g_tc_calls[g_tc_naux[nid as i64] as i64];
            var pi: u32 = 0;
            while pi < ci.fv_params_len {
                bce_note_own(g_tc_var_ids[(ci.fv_params_off + pi) as i64]);
                pi += 1;
            }
            if ci.val_args_len > 0 {
                if n.a != NO_ID && g_ast_nodes[n.a as i64].kind != NK_DOT { bce_mark(n.a); }
                var ai: u32 = 0;
                while ai < ci.val_args_len { bce_mark(g_tc_call_args[(ci.val_args_off + ai) as i64]); ai += 1; }
            } else {
                bce_mark(n.a);
                let cd = g_ast_calls[n.b as i64];
                var ai: u32 = 0;
                while ai < cd.args_len { bce_mark(g_ast_node_ids[(cd.args_off + ai) as i64]); ai += 1; }
            }
            bce_mark(ci.fv_body);
        } else {
            bce_mark(n.a);
            let cd = g_ast_calls[n.b as i64];
            var ai: u32 = 0;
            while ai < cd.args_len { bce_mark(g_ast_node_ids[(cd.args_off + ai) as i64]); ai += 1; }
            bce_mark(bce_call_defaultinit(nid));
        }
        return;
    }
    if k == NK_INDEX {
        let _ = bce_place_of(n.a);
        bce_note_rel(n.a, n.b);
        bce_mark(n.a);
        bce_mark(n.b);
        return;
    }
    if k == NK_SLICEEXPR {
        let _ = bce_place_of(n.a);
        bce_note_rel(n.a, n.b);
        bce_note_rel(n.a, n.c);
        bce_mark(n.a);
        bce_mark(n.b);
        bce_mark(n.c);
        return;
    }
    if k == NK_MATCHEXPR {
        var i: u32 = 0;
        while i < n.c {
            let aidx = (n.b + i) as i64;
            let arm = g_ast_arms[aidx];
            if arm.byref { bce_mark_addr(n.a); }
            let bv = if aidx < g_tc_arm_binder.len { g_tc_arm_binder[aidx] } else { NO_ID };
            bce_note_var(bv);
            bce_note_own(bv);
            i += 1;
        }
        bce_mark(n.a);
        i = 0;
        while i < n.c {
            bce_mark(g_ast_arms[(n.b + i) as i64].body);
            i += 1;
        }
        return;
    }
    if k == NK_FORLOOP {
        let ik = g_tc_naux[nid as i64] as u8;
        let vdef = g_tc_nsym[nid as i64];
        let idxdef = if n.b < g_tc_for_idx.len { g_tc_for_idx[n.b as i64] } else { NO_ID };
        let fd = g_ast_fors[n.b as i64];
        if (ik == IK_ARRAY || ik == IK_SLICE) && vdef != NO_ID && (g_tc_vars[vdef as i64].flags & VF_COPYBIND) == 0 {
            bce_mark_addr(fd.iter);
        }
        bce_note_var(vdef);
        bce_note_var(idxdef);
        bce_note_own(vdef);
        bce_note_own(idxdef);
        bce_mark(fd.iter);
        bce_mark(fd.body);
        return;
    }
    if k == NK_VARDECL {
        let cnt = bce_vardecl_def_count(nid);
        var i: u32 = 0;
        while i < cnt {
            let d = bce_vardecl_def_at(nid, i);
            bce_note_var(d);
            bce_note_own(d);
            i += 1;
        }
        let vd = g_ast_vardecls[n.b as i64];
        if cnt == 1 && vd.inits_len == 1 {
            let d0 = bce_vardecl_def_at(nid, 0);
            if bce_vf_set(d0, BVF_WDECL) {
                g_bce_wdecl_list.push(d0);
            }
            let len_obj = bce_len_obj_of(g_ast_node_ids[vd.inits_off as i64]);
            if len_obj != NO_ID { bce_note_rel_vid(len_obj, d0); }
        } else {
            i = 0;
            while i < cnt {
                let d = bce_vardecl_def_at(nid, i);
                let _ = bce_vf_set(d, BVF_WBAD);
                i += 1;
            }
        }
        i = 0;
        while i < vd.inits_len { bce_mark(g_ast_node_ids[(vd.inits_off + i) as i64]); i += 1; }
        return;
    }
    if k == NK_ASSIGN {
        if n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_IDENT &&
           (g_tc_nflags[nid as i64] & TCNF_ASSIGN_POINTEE) == 0 {
            let vid = g_tc_nsym[n.a as i64];
            if vid != NO_ID {
                let is_lit = n.b != NO_ID && g_ast_nodes[n.b as i64].kind == NK_INTLIT &&
                             (g_ast_nodes[n.b as i64].flags & NF_FLAG0) == 0;
                let lv = if is_lit { g_ast_i64s[g_ast_nodes[n.b as i64].a as i64] } else { 0 };
                if n.op == TK_ASSIGN {
                    bce_mark_wkind(vid, WK_SETW);
                } else if (n.op == TK_PLUSEQ || n.op == TK_MINUSEQ) && is_lit && bce_small_off(lv) {
                    let c = if n.op == TK_PLUSEQ { lv } else { -lv };
                    bce_mark_wkind(vid, if c >= 0 { WK_INC } else { WK_DEC });
                } else if bce_is_unit_step(nid, vid) {
                    bce_mark_wkind(vid, WK_INC);
                } else if (n.op == TK_PLUSEQ || n.op == TK_MINUSEQ) && !bce_writes_var(n.b, vid) {
                    bce_mark_wkind(vid, WK_SETW);
                } else {
                    let _ = bce_vf_set(vid, BVF_WBAD);
                }
            }
        }
        bce_mark(n.a);
        bce_mark(n.b);
        return;
    }
    if k == NK_INCDEC {
        if n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_IDENT {
            let vid = g_tc_nsym[n.a as i64];
            if vid != NO_ID {
                let vt = g_tc_vars[vid as i64].type_id;
                if vt == NO_ID || g_ast_types[vt as i64].kind != TY_REF {
                    bce_mark_wkind(vid, if n.op == TK_INC { WK_INC } else { WK_DEC });
                }
            }
        }
        bce_mark(n.a);
        return;
    }
    if k == NK_BLOCK {
        var i: u32 = 0;
        while i < n.b { bce_mark(g_ast_node_ids[(n.a + i) as i64]); i += 1; }
        bce_mark(n.c);
    } else if k == NK_IFEXPR {
        bce_mark(n.a);
        bce_mark(n.b);
        bce_mark(n.c);
    } else if k == NK_WHILE || k == NK_BINARY || k == NK_RANGEEXPR {
        bce_mark(n.a);
        bce_mark(n.b);
    } else if k == NK_INLINEBLOCK {
        bce_mark(n.c);
    } else if k == NK_LOOPEXPR || k == NK_EARLYBLOCK || k == NK_DEFER {
        bce_mark(n.a);
    } else if k == NK_RETURN {
        var i: u32 = 0;
        while i < n.b { bce_mark(g_ast_node_ids[(n.a + i) as i64]); i += 1; }
    } else if k == NK_ASCAST || k == NK_BREAK {
        bce_mark(n.a);
    } else if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG1) != 0 { bce_mark(n.c); }
        else if (n.flags & NF_FLAG0) != 0 { bce_mark(n.a); bce_mark(n.b); }
        else {
            var i: u32 = 0;
            while i < n.b { bce_mark(g_ast_node_ids[(n.a + i) as i64]); i += 1; }
        }
    } else if k == NK_STRUCTLIT {
        let sl = g_ast_slits[n.b as i64];
        var i: u32 = 0;
        while i < sl.inits_len { bce_mark(g_ast_inits[(sl.inits_off + i) as i64].val); i += 1; }
        bce_mark(sl.spread);
    } else if k == NK_FUNVAL {
        bce_mark(g_ast_funvals[n.b as i64].body);
    }
}
