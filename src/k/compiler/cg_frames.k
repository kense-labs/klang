// Pure-K self-hosted compiler — C11 codegen call interfaces, signatures,
// whole-program specialization/root/alias/copy-elision analyses, data-stack
// top caching, aggregate declaration hoisting, Tarjan stack accounting, and
// identical-specialization merging (`src/codegen_frames.h`,
// `src/codegen_stacks.h`, `src/codegen_merge.h`, `src/codegen_emit.h`).

import std;
import strutil;
import stacks_report;
import .token;
import .ast;
import .builtins;
import .program;
import .tc_state;
import .tc_types;
import .tc_safety;
import .opt;
import .bce_domain;
import .bce_terms;
import .bce;
import .cg_state;
import .cg_types;

// ============================================================================
// Common Type, Node & Call Predicates
// ============================================================================

const CG_ID_LUT: u8[256] = [
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 0, 0, 0, 0, 0, 0,
    0, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 0, 0, 0, 0, 1,
    0, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 0, 0, 0, 0, 0,
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
];

// Single-pass marker/lenslot/goto scan flags for cg_expand_top_markers1:
// 2='@' (64), 4='K' (75), 8='g' (103)
const CG_EXP_LUT: u8[256] = [
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
    2, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 4, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
    0, 0, 0, 0, 0, 0, 0, 8, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
];

fn cg_is_id_char(c: u8) -> bool {
    return CG_ID_LUT[c as i64] != 0;
}

fn cg_is_c_name(s: const u8[:]) -> bool {
    if s.len == 0 || sh_is_digit(s[0]) { return false; }
    var i: i64 = 0;
    while i < s.len {
        if !cg_is_id_char(s[i]) { return false; }
        i += 1;
    }
    return true;
}

fn cg_is_c_name_str(s: CgStr) -> bool {
    return cg_is_c_name(cg_str(s));
}

fn cg_is_int_t(tid: u32) -> bool {
    if tid == NO_ID { return false; }
    let t = g_ast_types[tid as i64];
    return t.kind == TY_INT && t.storage != IS_VARINT;
}

fn cg_is_varint_t(tid: u32) -> bool {
    if tid == NO_ID { return false; }
    let t = g_ast_types[tid as i64];
    return t.kind == TY_INT && t.storage == IS_VARINT;
}

// Internal references share one typedef. Keep the pointed-to byte
// qualifier in both public callback signatures and indirect calls.
fn cg_const_byte_ref(tid: u32) -> bool {
    let t = g_ast_types[tid as i64];
    return t.kind == TY_REF && (t.flags & TYF_CONST) != 0 && cg_is_u8(t.sub);
}

fn cg_is_u8(tid: u32) -> bool {
    if tid == NO_ID { return false; }
    let t = g_ast_types[tid as i64];
    return t.kind == TY_INT && t.storage == IS_U8 && (t.flags & TYF_HAS_IX) == 0;
}

fn cg_is_index_t(tid: u32) -> bool {
    if tid == NO_ID { return false; }
    let t = g_ast_types[tid as i64];
    return t.kind == TY_INT && (t.flags & TYF_HAS_IX) != 0;
}

fn cg_is_optional(tid: u32) -> bool {
    if tid == NO_ID { return false; }
    let t = g_ast_types[tid as i64];
    return t.kind == TY_REF && (t.flags & TYF_OPTIONAL) != 0;
}

fn cg_is_pool_param(sp: u32, i: u32) -> bool {
    let spec = g_tc_specs[sp as i64];
    if i >= spec.rootargs_len || i >= spec.argtypes_len { return false; }
    return g_tc_root_args[(spec.rootargs_off + i) as i64].ru_mode != RU_NONE &&
           tc_carries_pool(g_tc_type_ids[(spec.argtypes_off + i) as i64]);
}

fn cg_pref_var(vid: u32) -> bool {
    let vd = g_tc_vars[vid as i64];
    return vd.type_id != NO_ID && tc_carries_pool(vd.type_id) && vd.ref_prov.ru_mode != RU_NONE;
}

fn cg_lit_count(al_nid: u32) -> i64 {
    let n = g_ast_nodes[al_nid as i64];
    if (n.flags & NF_FLAG0) != 0 {
        let cn = g_ast_nodes[n.b as i64];
        if cn.kind == NK_INTLIT { return g_ast_i64s[cn.a as i64]; }
        if al_nid < g_tc_naux.len && g_tc_naux[al_nid as i64] < g_ast_i64s.len {
            return g_ast_i64s[g_tc_naux[al_nid as i64] as i64];
        }
        return 0;
    }
    return n.b;
}

fn cg_add_callable_target(mangle_s: CgStr, target_sp: u32) {
    let ok, head = cg_smap_get_str(g_cg_ctgt_tbl[..], mangle_s);
    var cur: u32 = if ok { head } else { NO_ID };
    while cur != NO_ID {
        if g_cg_ctgt_spec[cur as i64] == target_sp { return; }
        cur = g_cg_ctgt_next[cur as i64];
    }
    let idx = g_cg_ctgt_spec.len as u32;
    g_cg_ctgt_spec.push(target_sp);
    g_cg_ctgt_next.push(if ok { head } else { NO_ID });
    let _ = cg_smap_put(g_cg_ctgt_tbl, g_cg_ctgt_cnt, mangle_s, idx);
}

fn cg_adt_from(nid: u32) -> u32 {
    let et = tc_get_node_ty(nid);
    if et == NO_ID || g_ast_types[et as i64].kind != TY_ENUM { return NO_ID; }
    let n = g_ast_nodes[nid as i64];
    var src_ty = NO_ID;
    if n.kind == NK_CALL {
        let bi_a = g_tc_nbi[nid as i64];
        if bce_has_cinfo(nid) {
            let ci = g_tc_calls[g_tc_naux[nid as i64] as i64];
            if ci.fv_body != NO_ID { src_ty = tc_get_node_ty(ci.fv_body); }
            else if bi_a != B_COPY && ci.rettypes_len > 0 {
                src_ty = g_tc_type_ids[ci.rettypes_off as i64];
            }
        }
        if src_ty == NO_ID && (bi_a == B_POP || bi_a == B_PUSH || bi_a == B_ALLOC_REF) {
            let recv_n = if n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_DOT { g_ast_nodes[n.a as i64].a }
                         else if g_ast_calls[n.b as i64].args_len > 0 { g_ast_node_ids[g_ast_calls[n.b as i64].args_off as i64] }
                         else { NO_ID };
            if recv_n != NO_ID {
                let rnt = tc_get_node_ty(recv_n);
                let arr_t = if rnt != NO_ID && tc_is_plain_ref(rnt) { g_ast_types[rnt as i64].sub } else { rnt };
                if arr_t != NO_ID && g_ast_types[arr_t as i64].kind == TY_ARRAY {
                    src_ty = g_ast_types[arr_t as i64].sub;
                }
            }
        } else if src_ty == NO_ID && bi_a == B_NONE {
            let sp_a = g_tc_nsym[nid as i64];
            if sp_a != NO_ID && sp_a < g_tc_specs.len && g_tc_specs[sp_a as i64].rets_len > 0 {
                src_ty = g_tc_type_ids[g_tc_specs[sp_a as i64].rets_off as i64];
            }
        }
    } else if n.kind == NK_INLINEBLOCK {
        if n.b != NO_ID {
            let sp = g_tc_specs[n.b as i64];
            if sp.rets_len > 0 { src_ty = g_tc_type_ids[sp.rets_off as i64]; }
        }
    }
    if src_ty != NO_ID && tc_is_plain_ref(src_ty) { src_ty = g_ast_types[src_ty as i64].sub; }
    if src_ty == NO_ID { return NO_ID; }
    let fk = g_ast_types[src_ty as i64].kind;
    if (fk != TY_VARIANT && fk != TY_ENUM) || cg_teq(src_ty, et) { return NO_ID; }
    return src_ty;
}

fn cg_initial_has_erased_task(tid: u32) -> bool {
    if tid == NO_ID || g_ast_types[tid as i64].kind != TY_STRUCT { return false; }
    let inst = g_tc_sinsts[cg_si(tid) as i64];
    var i: u32 = 0;
    while i < inst.ftypes_len {
        let ft = g_tc_type_ids[(inst.ftypes_off + i) as i64];
        if ft != NO_ID && tc_is_erased_task_type(ft) { return true; }
        i += 1;
    }
    return false;
}

fn cg_task_box_of(nid: u32) -> u32, u32 {
    if nid == NO_ID || nid >= g_tc_nflags.len || (g_tc_nflags[nid as i64] & TCNF_TASK_BOX) == 0 {
        return NO_ID, NO_ID;
    }
    var i: i64 = g_tc_task_boxes.len - 1;
    while i >= 0 {
        if g_tc_task_boxes[i].nid == nid {
            return g_tc_task_boxes[i].child_sp, g_tc_task_boxes[i].erased_sp;
        }
        i -= 1;
    }
    return NO_ID, NO_ID;
}

fn cg_call_arg_nodes(call_nid: u32, nparams: u32, dst: u32[>..<]&) {
    let base = dst.len;
    bce_call_push_argnodes(call_nid, dst);
    let cur = (dst.len - base) as u32;
    if cur > nparams {
        dst.pop_n((cur - nparams) as i64);
    } else {
        var k = cur;
        while k < nparams { dst.push(NO_ID); k += 1; }
    }
}

fn cg_free_var_arg(call_nid: u32, fv: u32) -> u32 {
    if call_nid == NO_ID || !bce_has_cinfo(call_nid) { return fv; }
    let ci = g_tc_calls[g_tc_naux[call_nid as i64] as i64];
    var i: u32 = 0;
    while i < ci.fvremap_len {
        let rm = g_tc_fvremaps[(ci.fvremap_off + i) as i64];
        if rm.from_vid == fv { return rm.to_vid; }
        i += 1;
    }
    return fv;
}

fn cg_fmt_spec_for_range(call_nid: u32, rel_off: u32, rel_len: u32, tid: u32) -> u32 {
    if call_nid == NO_ID || !bce_has_cinfo(call_nid) { return NO_ID; }
    let ci = g_tc_calls[g_tc_naux[call_nid as i64] as i64];
    var i: u32 = 0;
    while i < rel_len {
        let ft = g_tc_fmt_tys[(ci.fmttys_off + rel_off + i) as i64];
        if cg_teq(ft, tid) { return g_tc_spec_ids[(ci.fmtspecs_off + rel_off + i) as i64]; }
        i += 1;
    }
    return NO_ID;
}

// Per-argument format context slice (rel_off, rel_len) inside call_nid's fmtspecs.
var g_cg_fmt_tmp_args: u32[>..<] = [];

fn cg_fmt_arg_range(call_nid: u32, arg_nid: u32) -> u32, u32 {
    if call_nid == NO_ID || !bce_has_cinfo(call_nid) { return 0, 0; }
    let ci = g_tc_calls[g_tc_naux[call_nid as i64] as i64];
    if ci.fmt_arg_len == 0 { return 0, ci.fmtspecs_len; }
    let base = g_cg_fmt_tmp_args.len;
    bce_call_push_argnodes(call_nid, g_cg_fmt_tmp_args);
    let bi = g_tc_nbi[call_nid as i64];
    let start: i64 = if bi == B_FORMAT { 1 } else { 0 };
    var res_off: u32 = 0;
    var res_len: u32 = ci.fmtspecs_len;
    var i = start;
    while i < g_cg_fmt_tmp_args.len - base {
        if g_cg_fmt_tmp_args[base + i] == arg_nid {
            let idx = (i - start) as u32;
            if idx < ci.fmt_arg_len {
                let fa = g_tc_fmt_args[(ci.fmt_arg_off + idx) as i64];
                res_off = fa.off;
                res_len = fa.len;
            }
            break;
        }
        i += 1;
    }
    g_cg_fmt_tmp_args.pop_n(g_cg_fmt_tmp_args.len - base);
    return res_off, res_len;
}

fn cg_simple_text(call_nid: u32, arg_nid: u32, tid: u32) -> bool {
    let roff, rlen = cg_fmt_arg_range(call_nid, arg_nid);
    if cg_fmt_spec_for_range(call_nid, roff, rlen, tid) != NO_ID { return false; }
    let t = g_ast_types[tid as i64];
    if t.kind == TY_INT || t.kind == TY_FLT || t.kind == TY_BOOL { return true; }
    if t.kind == TY_ARRAY || t.kind == TY_SLICE { return cg_is_u8(t.sub); }
    return false;
}

fn cg_field_chain_root(nid: u32, typed: bool) -> u32 {
    var cur = nid;
    while cur != NO_ID && g_ast_nodes[cur as i64].kind == NK_DOT {
        if !bce_dot_is_field(cur) { return NO_ID; }
        let obj = g_ast_nodes[cur as i64].a;
        if typed && tc_get_node_ty(obj) == NO_ID { return NO_ID; }
        cur = obj;
        let ot = tc_get_node_ty(cur);
        if cur != NO_ID && g_ast_nodes[cur as i64].kind != NK_IDENT &&
           ot != NO_ID && g_ast_types[ot as i64].kind == TY_REF {
            return NO_ID;
        }
    }
    return cur;
}

fn cg_handed_ref(nid: u32) -> bool {
    if nid == NO_ID { return false; }
    let n = g_ast_nodes[nid as i64];
    if n.kind != NK_UNARY || n.op != TK_BITAND { return false; }
    let r = cg_field_chain_root(n.a, false);
    return r != NO_ID && g_ast_nodes[r as i64].kind == NK_IDENT;
}

fn cg_root_var(nid: u32) -> u32 {
    var cur = nid;
    while cur != NO_ID {
        let n = g_ast_nodes[cur as i64];
        if n.kind == NK_IDENT { return g_tc_nsym[cur as i64]; }
        if n.kind == NK_DOT || n.kind == NK_INDEX { cur = n.a; }
        else { return NO_ID; }
    }
    return NO_ID;
}

fn cg_main_fn() -> u32 {
    var i: i64 = 0;
    while i < g_ast_fns.len {
        let f = g_ast_fns[i];
        if f.ns.len == 0 && ast_span_eq_str(f.name, "main") && (f.flags & FNF_NESTED) == 0 && f.fileidx == 0 {
            return i as u32;
        }
        i += 1;
    }
    return NO_ID;
}

// ============================================================================
// Variable Naming, Signatures & Parameter Splitting
// ============================================================================

fn cg_local_name(vid: u32) -> CgStr {
    cg_ensure_var_tables();
    if g_cg_vname_ep[vid as i64] == g_cg_fn_ep { return g_cg_vname[vid as i64]; }
    let vd = g_tc_vars[vid as i64];
    var base = CgStr {};
    if vd.comp_owner != NO_ID {
        let onm = cg_sanitize_ast(g_tc_vars[vd.comp_owner as i64].name);
        let off = cg_str_begin();
        cg_str_push_s("k_component_");
        cg_str_push_str(onm);
        cg_str_push_c('_');
        cg_str_push_i64(vd.comp_field);
        base = cg_str_end(off);
    } else {
        base = cg_sanitize_ast(vd.name);
    }
    let nm = cg_unique2(base);
    g_cg_vname_ep[vid as i64] = g_cg_fn_ep;
    g_cg_vname[vid as i64] = nm;
    return nm;
}

fn cg_vname(vid: u32) -> CgStr {
    if vid < g_cg_vname_ep.len && g_cg_vname_ep[vid as i64] == g_cg_fn_ep {
        return g_cg_vname[vid as i64];
    }
    return g_cg_gnames[vid as i64];
}

fn cg_hdr_lv(vid: u32) -> CgStr {
    let nm = cg_vname(vid);
    if vid < g_cg_fvptr_ep.len && g_cg_fvptr_ep[vid as i64] == g_cg_fn_ep {
        return cg_cat_s_str_s("(*", nm, ")");
    }
    return nm;
}

fn cg_var_ct(vid: u32) -> CgStr {
    if cg_pref_var(vid) {
        cg_emit_core_types();
        return cg_str_add("k_pref");
    }
    return cg_ct(g_tc_vars[vid as i64].type_id, true);
}

fn cg_vstk_of(vid: u32) -> CgStr {
    if vid < g_cg_vstk_ep.len && g_cg_vstk_ep[vid as i64] == g_cg_fn_ep {
        return g_cg_vstk[vid as i64];
    }
    if vid < g_cg_gstks.len { return g_cg_gstks[vid as i64]; }
    return CgStr {};
}

fn cg_pool_base(pool_vid: u32) -> CgStr {
    if g_cg_curspec == NO_ID { return cg_cat_sc(g_cg_gnames[pool_vid as i64], ".base"); }
    var i: i64 = 0;
    while i < g_cg_poolbases.len {
        if g_cg_poolbases[i].pool_vid == pool_vid { return g_cg_poolbases[i].cname; }
        i += 1;
    }
    let vd = g_tc_vars[pool_vid as i64];
    var stem = CgStr {};
    if vd.comp_owner != NO_ID {
        let onm = cg_sanitize_ast(g_tc_vars[vd.comp_owner as i64].name);
        stem = cg_cat_str_s_i(onm, "_", vd.comp_field);
    } else {
        stem = cg_sanitize_ast(vd.name);
    }
    let name = cg_unique2(cg_cat_ss("k_pb_", stem));
    g_cg_poolbases.push(CgPoolBase { pool_vid: pool_vid, cname: name });
    return name;
}

fn cg_pool_base_or(vid: u32, hdrbase: CgStr) -> CgStr {
    if vid < g_cg_poolglobals.len && g_cg_poolglobals[vid as i64] != 0 {
        return cg_pool_base(vid);
    }
    return hdrbase;
}

fn cg_named_root_desc(v: CgStr) -> CgStr {
    let s = cg_str(v);
    var b: i64 = 0;
    var e: i64 = s.len;
    if s.len > 3 && s[0] == '(' && s[1] == '&' && s[s.len - 1] == ')' {
        b = 2;
        e = s.len - 1;
    } else if s.len > 1 && s[0] == '&' {
        b = 1;
    } else {
        return CgStr {};
    }
    let inner = s[b..e];
    let check = if sh_starts_with(inner, "K_GL->") { inner[6..inner.len] } else { inner };
    if !cg_is_c_name(check) { return CgStr {}; }
    return CgStr { off: v.off + (b as u32), len: (e - b) as u32 };
}

fn cg_param_field_count(tid: u32, pool: bool) -> i32 {
    if pool { return 4; }
    if cg_is_fat_ref(tid) { return 2; }
    if g_ast_types[tid as i64].kind == TY_SLICE { return 2; }
    return 0;
}

fn cg_param_may_point(tid: u32) -> bool {
    if tid == NO_ID || tid >= g_ast_types.len { return false; }
    let k = g_ast_types[tid as i64].kind;
    return k == TY_REF || k == TY_SLICE || cg_is_resz(tid) || cg_is_bytes_t(tid) || cg_ptr_abi(tid);
}

recursive fn cg_contract_has_distinct(nid: u32, na: const u8[:], nb: const u8[:]) -> bool {
    if nid == NO_ID || nid >= g_ast_nodes.len { return false; }
    let n = g_ast_nodes[nid as i64];
    if n.kind == NK_BINARY && n.op == TK_ANDAND {
        return cg_contract_has_distinct(n.a, na, nb) || cg_contract_has_distinct(n.b, na, nb);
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
                if (sh_bytes_eq(s0, na) && sh_bytes_eq(s1, nb)) ||
                   (sh_bytes_eq(s0, nb) && sh_bytes_eq(s1, na)) {
                    return true;
                }
            }
        }
    }
    return false;
}

fn cg_contract_distinct_pair(sf: AstFn, pi: u32, pj: u32) -> bool {
    if sf.contracts_len == 0 || pi >= sf.params_len || pj >= sf.params_len { return false; }
    let na = ast_str(g_ast_params[(sf.params_off + pi) as i64].name);
    let nb = ast_str(g_ast_params[(sf.params_off + pj) as i64].name);
    var ci: u32 = 0;
    while ci < sf.contracts_len {
        let c = g_ast_contracts[(sf.contracts_off + ci) as i64];
        if !c.is_ensures && cg_contract_has_distinct(c.expr, na, nb) { return true; }
        ci += 1;
    }
    return false;
}

fn cg_param_distinct_exact(sp: u32, pi: u32) -> bool {
    if g_cg_opts.norestrict { return false; }
    let spec = g_tc_specs[sp as i64];
    let sf = g_ast_fns[spec.fn_id as i64];
    let si = g_cg_sinfo[sp as i64];
    if si.glb_len > 0 || si.fv_len > 0 { return false; }
    // Check explicit `requires distinct(a, b)` contract first (valid even on exported functions).
    if sf.contracts_len > 0 && pi < sf.params_len {
        var all_cd = true;
        var has_other = false;
        var pj0: u32 = 0;
        while pj0 < spec.params_len {
            if pj0 != pi && pj0 < spec.argtypes_len {
                let ptj0 = g_tc_type_ids[(spec.argtypes_off + pj0) as i64];
                if cg_param_may_point(ptj0) {
                    has_other = true;
                    if !cg_contract_distinct_pair(sf, pi, pj0) { all_cd = false; break; }
                }
            }
            pj0 += 1;
        }
        if has_other && all_cd { return true; }
    }
    if (sf.flags & FNF_EXPORT) != 0 { return false; }
    if pi >= spec.rootargs_len || pi >= spec.argtypes_len { return false; }
    let rai = g_tc_root_args[(spec.rootargs_off + pi) as i64];
    if rai.cls <= 0 || (rai.flags & RGF_EXACT) == 0 || (rai.flags & RGF_CONCRETE) == 0 || (rai.flags & RGF_UNKNOWN) != 0 { return false; }
    var pj: u32 = 0;
    while pj < spec.params_len {
        if pj != pi {
            let ptj = g_tc_type_ids[(spec.argtypes_off + pj) as i64];
            if cg_param_may_point(ptj) {
                if pj >= spec.rootargs_len { return false; }
                let raj = g_tc_root_args[(spec.rootargs_off + pj) as i64];
                if raj.cls <= 0 || (raj.flags & RGF_EXACT) == 0 || (raj.flags & RGF_CONCRETE) == 0 || (raj.flags & RGF_UNKNOWN) != 0 { return false; }
                if raj.cls == rai.cls { return false; }
            }
        }
        pj += 1;
    }
    return true;
}

fn cg_param_field_ty(tid: u32, pool: bool, idx: i64, restrict_ptr: bool = false) -> const u8[:] {
    if pool {
        if idx == 0 { return "k_rhdr *"; }
        if idx == 1 { return "k_stack *"; }
        if idx == 2 { return "k_rhdr *"; }
        return "k_stack *";
    }
    if cg_is_fat_ref(tid) {
        if idx == 0 { return if restrict_ptr { "k_rhdr *__restrict " } else { "k_rhdr *" }; }
        return "k_stack *";
    }
    if idx == 0 { return if restrict_ptr { "void *__restrict " } else { "void *" }; }
    return "int64_t ";
}

fn cg_param_field_mem(tid: u32, pool: bool, idx: i64) -> const u8[:] {
    if pool {
        if idx == 0 { return "hdr"; }
        if idx == 1 { return "stk"; }
        if idx == 2 { return "fl"; }
        return "flstk";
    }
    if cg_is_fat_ref(tid) {
        if idx == 0 { return "hdr"; }
        return "stk";
    }
    if idx == 0 { return "data"; }
    return "len";
}

fn cg_push_arg(args: CgStr[>..<]&, tid: u32, pool: bool, v: CgStr) {
    let nf = cg_param_field_count(tid, pool);
    if nf == 0 {
        args.push(v);
        return;
    }
    var x = v;
    if !cg_is_c_name_str(x) {
        x = cg_t();
        let ct = if pool { cg_str_add("k_pref") } else { cg_ct(tid, true) };
        cg_b_ind();
        cg_b_str(ct);
        cg_b_c(' ');
        cg_b_str(x);
        cg_b_s(" = ");
        cg_b_str(v);
        cg_b_s(";\n");
    }
    var fi = 0;
    while fi < nf {
        let mem = cg_param_field_mem(tid, pool, fi);
        let off = cg_str_begin();
        cg_str_push_str(x);
        cg_str_push_c('.');
        cg_str_push_s(mem);
        args.push(cg_str_end(off));
        fi += 1;
    }
}

fn cg_push_root_members(args: CgStr[>..<]&, tid: u32, v_in: CgStr) {
    var v = v_in;
    var desc = cg_named_root_desc(v);
    if desc.len == 0 {
        if !cg_is_c_name_str(v) {
            let x = cg_t();
            let ct = cg_ct(tid, true);
            cg_b_ind();
            cg_b_str(ct);
            cg_b_c(' ');
            cg_b_str(x);
            cg_b_s(" = ");
            cg_b_str(v);
            cg_b_s(";\n");
            v = x;
        }
        desc = cg_cat_s_str_s("(*", v, ")");
    }
    let t = g_ast_types[tid as i64];
    let inst = g_tc_sinsts[cg_si(t.sub) as i64];
    let st = g_ast_structs[inst.st_id as i64];
    var f: u32 = 0;
    while f < inst.ftypes_len {
        let ft = g_tc_type_ids[(inst.ftypes_off + f) as i64];
        if ft != NO_ID {
            let fnm = cg_sanitize_ast(g_ast_fields[(st.fields_off + f) as i64].name);
            let m = cg_cat_str_s_str(desc, ".", fnm);
            let rt = ast_new_type(AstType {
                kind:    TY_REF,
                storage: -1,
                fileidx: t.fileidx,
                line:    t.line,
                col:     t.col,
                sub:     ft,
            });
            cg_ensure_type_tables();
            let nf = cg_param_field_count(rt, false);
            if nf == 0 {
                args.push(m);
            } else {
                var k = 0;
                while k < nf {
                    let off = cg_str_begin();
                    cg_str_push_str(m);
                    cg_str_push_c('.');
                    cg_str_push_s(cg_param_field_mem(rt, false, k));
                    args.push(cg_str_end(off));
                    k += 1;
                }
            }
        }
        f += 1;
    }
}

fn cg_sig_ret(sp: u32) -> CgStr {
    let cret = g_cg_sinfo[sp as i64].cret;
    if cret >= 0 {
        return cg_ct(g_tc_type_ids[(g_tc_specs[sp as i64].rets_off + (cret as u32)) as i64], true);
    }
    return cg_str_add("void");
}

fn cg_sig_params(sp: u32, decls: bool, er: bool) -> CgStr {
    let spec = g_tc_specs[sp as i64];
    let si = g_cg_sinfo[sp as i64];
    if decls { g_cg_paramcopies.clear(); }
    let smark = cg_nest_mark();
    var first = true;

    // Declare params
    var i: u32 = 0;
    while i < spec.params_len {
        let vd = g_tc_var_ids[(spec.params_off + i) as i64];
        let pt = g_tc_type_ids[(spec.argtypes_off + i) as i64];
        let pn = if decls { cg_local_name(vd) } else { cg_cat_si("p", i) };
        if cg_is_pool_param(sp, i) {
            cg_emit_core_types();
            let nf = cg_param_field_count(pt, true);
            if decls {
                cg_out_s(g_cg_paramcopies, "    k_pref ");
                cg_out_str(g_cg_paramcopies, pn);
                cg_out_c(g_cg_paramcopies, ';');
            }
            var k = 0;
            while k < nf {
                let mem = cg_param_field_mem(pt, true, k);
                let mbase = cg_cat_str_s_str(pn, "_", cg_str_add(mem));
                let m = if decls { cg_unique2(mbase) } else { mbase };
                if !first { cg_nest_s(", "); }
                first = false;
                cg_nest_s(cg_param_field_ty(pt, true, k));
                cg_nest_str(m);
                if decls {
                    cg_out_c(g_cg_paramcopies, ' ');
                    cg_out_str(g_cg_paramcopies, pn);
                    cg_out_c(g_cg_paramcopies, '.');
                    cg_out_s(g_cg_paramcopies, mem);
                    cg_out_s(g_cg_paramcopies, " = ");
                    cg_out_str(g_cg_paramcopies, m);
                    cg_out_c(g_cg_paramcopies, ';');
                }
                k += 1;
            }
            if decls { cg_out_c(g_cg_paramcopies, '\n'); }
        } else if vd < g_cg_splitroot.len && g_cg_splitroot[vd as i64] != 0 {
            let sub = g_ast_types[pt as i64].sub;
            let ri = g_tc_sinsts[cg_si(sub) as i64];
            let st = g_ast_structs[ri.st_id as i64];
            let sub_ct = cg_ct(sub, true);
            if decls {
                cg_out_s(g_cg_paramcopies, "    ");
                cg_out_str(g_cg_paramcopies, sub_ct);
                cg_out_c(g_cg_paramcopies, ' ');
                cg_out_str(g_cg_paramcopies, pn);
                cg_out_c(g_cg_paramcopies, ';');
            }
            var f: u32 = 0;
            while f < ri.ftypes_len {
                let ft = g_tc_type_ids[(ri.ftypes_off + f) as i64];
                if ft != NO_ID {
                    let pt_t = g_ast_types[pt as i64];
                    let rt = tc_new_type(AstType {
                        kind:    TY_REF,
                        storage: -1,
                        fileidx: pt_t.fileidx,
                        line:    pt_t.line,
                        col:     pt_t.col,
                        sub:     ft,
                    });
                    cg_ensure_type_tables();
                    let fnm = cg_sanitize_ast(g_ast_fields[(st.fields_off + f) as i64].name);
                    let nf = cg_param_field_count(rt, false);
                    if nf == 0 {
                        let rct = cg_ct(rt, true);
                        let mbase = cg_cat_str_s_str(pn, "_", fnm);
                        let m = if decls { cg_unique2(mbase) } else { mbase };
                        if !first { cg_nest_s(", "); }
                        first = false;
                        cg_nest_str(rct);
                        cg_nest_c(' ');
                        cg_nest_str(m);
                        if decls {
                            cg_out_c(g_cg_paramcopies, ' ');
                            cg_out_str(g_cg_paramcopies, pn);
                            cg_out_c(g_cg_paramcopies, '.');
                            cg_out_str(g_cg_paramcopies, fnm);
                            cg_out_s(g_cg_paramcopies, " = ");
                            cg_out_str(g_cg_paramcopies, m);
                            cg_out_c(g_cg_paramcopies, ';');
                        }
                    } else {
                        var k = 0;
                        while k < nf {
                            let mem = cg_param_field_mem(rt, false, k);
                            let off = cg_str_begin();
                            cg_str_push_str(pn);
                            cg_str_push_c('_');
                            cg_str_push_str(fnm);
                            cg_str_push_c('_');
                            cg_str_push_s(mem);
                            let mbase = cg_str_end(off);
                            let m = if decls { cg_unique2(mbase) } else { mbase };
                            if !first { cg_nest_s(", "); }
                            first = false;
                            cg_nest_s(cg_param_field_ty(rt, false, k));
                            cg_nest_str(m);
                            if decls {
                                cg_out_c(g_cg_paramcopies, ' ');
                                cg_out_str(g_cg_paramcopies, pn);
                                cg_out_c(g_cg_paramcopies, '.');
                                cg_out_str(g_cg_paramcopies, fnm);
                                cg_out_c(g_cg_paramcopies, '.');
                                cg_out_s(g_cg_paramcopies, mem);
                                cg_out_s(g_cg_paramcopies, " = ");
                                cg_out_str(g_cg_paramcopies, m);
                                cg_out_c(g_cg_paramcopies, ';');
                            }
                            k += 1;
                        }
                    }
                }
                f += 1;
            }
            if decls { cg_out_c(g_cg_paramcopies, '\n'); }
        } else if cg_is_resz(pt) {
            cg_emit_core_types();
            let rct = cg_rz_ct(pt);
            if !first { cg_nest_s(", "); }
            first = false;
            cg_nest_str(rct);
            cg_nest_c(' ');
            cg_nest_str(pn);
            cg_nest_s(", k_stack *");
            cg_nest_str(pn);
            cg_nest_s("_stk");
            if decls {
                g_cg_vstk_ep[vd as i64] = g_cg_fn_ep;
                g_cg_vstk[vd as i64] = cg_cat_sc(pn, "_stk");
            }
        } else if cg_is_bytes_t(pt) {
            if !first { cg_nest_s(", "); }
            first = false;
            cg_nest_s("uint8_t *");
            cg_nest_str(pn);
        } else if cg_ptr_abi(pt) {
            let pct = cg_ct(pt, true);
            if !first { cg_nest_s(", "); }
            first = false;
            cg_nest_str(pct);
            cg_nest_s(" *__restrict ");
            cg_nest_str(pn);
            if decls { g_cg_fvptr_ep[vd as i64] = g_cg_fn_ep; }
        } else {
            let pct = cg_ct(pt, true);
            let nf = cg_param_field_count(pt, false);
            if nf == 0 {
                if !first { cg_nest_s(", "); }
                first = false;
                cg_nest_str(pct);
                cg_nest_c(' ');
                cg_nest_str(pn);
            } else {
                if decls {
                    cg_out_s(g_cg_paramcopies, "    ");
                    cg_out_str(g_cg_paramcopies, pct);
                    cg_out_c(g_cg_paramcopies, ' ');
                    cg_out_str(g_cg_paramcopies, pn);
                    cg_out_c(g_cg_paramcopies, ';');
                }
                let param_restrict = !er && cg_param_distinct_exact(sp, i);
                var k = 0;
                while k < nf {
                    let mem = cg_param_field_mem(pt, false, k);
                    let mbase = cg_cat_str_s_str(pn, "_", cg_str_add(mem));
                    let m = if decls { cg_unique2(mbase) } else { mbase };
                    if !first { cg_nest_s(", "); }
                    first = false;
                    cg_nest_s(cg_param_field_ty(pt, false, k, param_restrict && k == 0));
                    cg_nest_str(m);
                    if decls {
                        cg_out_c(g_cg_paramcopies, ' ');
                        cg_out_str(g_cg_paramcopies, pn);
                        cg_out_c(g_cg_paramcopies, '.');
                        cg_out_s(g_cg_paramcopies, mem);
                        cg_out_s(g_cg_paramcopies, " = ");
                        cg_out_str(g_cg_paramcopies, m);
                        cg_out_c(g_cg_paramcopies, ';');
                    }
                    k += 1;
                }
                if decls { cg_out_c(g_cg_paramcopies, '\n'); }
            }
        }
        i += 1;
    }

    // Free variables
    var fvn: u32 = 0;
    while fvn < si.fv_len {
        let fv = g_cg_sinfo_fvs[(si.fv_off + fvn) as i64];
        let fnm = if decls { cg_local_name(fv) } else { cg_cat_si("fv", fvn) };
        let fvd = g_tc_vars[fv as i64];
        let ft = fvd.type_id;
        if fvd.ru_mode != RU_NONE {
            cg_emit_core_types();
            let nf = cg_param_field_count(ft, true);
            if decls {
                cg_out_s(g_cg_paramcopies, "    k_pref ");
                cg_out_str(g_cg_paramcopies, fnm);
                cg_out_c(g_cg_paramcopies, ';');
            }
            var k = 0;
            while k < nf {
                let mem = cg_param_field_mem(ft, true, k);
                let mbase = cg_cat_str_s_str(fnm, "_", cg_str_add(mem));
                let m = if decls { cg_unique2(mbase) } else { mbase };
                if !first { cg_nest_s(", "); }
                first = false;
                cg_nest_s(cg_param_field_ty(ft, true, k));
                cg_nest_str(m);
                if decls {
                    cg_out_c(g_cg_paramcopies, ' ');
                    cg_out_str(g_cg_paramcopies, fnm);
                    cg_out_c(g_cg_paramcopies, '.');
                    cg_out_s(g_cg_paramcopies, mem);
                    cg_out_s(g_cg_paramcopies, " = ");
                    cg_out_str(g_cg_paramcopies, m);
                    cg_out_c(g_cg_paramcopies, ';');
                }
                k += 1;
            }
            if decls { cg_out_c(g_cg_paramcopies, '\n'); }
        } else if cg_is_resz(ft) {
            cg_emit_core_types();
            let rct = cg_rz_ct(ft);
            if !first { cg_nest_s(", "); }
            first = false;
            cg_nest_str(rct);
            cg_nest_s(" *");
            cg_nest_str(fnm);
            cg_nest_s(", k_stack *");
            cg_nest_str(fnm);
            cg_nest_s("_stk");
            if decls {
                g_cg_vstk_ep[fv as i64] = g_cg_fn_ep;
                g_cg_vstk[fv as i64] = cg_cat_sc(fnm, "_stk");
                g_cg_fvptr_ep[fv as i64] = g_cg_fn_ep;
            }
        } else if cg_is_bytes_t(ft) {
            if !first { cg_nest_s(", "); }
            first = false;
            cg_nest_s("uint8_t *");
            cg_nest_str(fnm);
        } else {
            let vct = cg_var_ct(fv);
            if !first { cg_nest_s(", "); }
            first = false;
            cg_nest_str(vct);
            cg_nest_s(" *");
            cg_nest_str(fnm);
            if decls { g_cg_fvptr_ep[fv as i64] = g_cg_fn_ep; }
        }
        fvn += 1;
    }

    // Returns (nonfixed destination stacks + out-pointers)
    var ri: u32 = 0;
    while ri < spec.rets_len {
        let rt = g_tc_type_ids[(spec.rets_off + ri) as i64];
        if cg_is_resz(rt) || (er && ri == 0) {
            if !first { cg_nest_s(", "); }
            first = false;
            cg_nest_s("k_stack *k_dst");
            cg_nest_i64(ri);
            cg_nest_s(", ");
            if cg_is_resz(rt) && cg_is_frame_obj(rt) {
                cg_nest_str(cg_ct(rt, true));
                cg_nest_s(" *k_rl");
            } else {
                cg_nest_s("k_i64 *k_rl");
            }
            cg_nest_i64(ri);
        } else if cg_is_bytes_t(rt) {
            if !first { cg_nest_s(", "); }
            first = false;
            cg_nest_s("k_stack *k_dst");
            cg_nest_i64(ri);
        } else if (ri as i32) != si.cret {
            let rct = cg_ct(rt, true);
            let fresh = cg_ptr_abi(rt) && !cg_needs_result_location(rt);
            if !first { cg_nest_s(", "); }
            first = false;
            cg_nest_str(rct);
            cg_nest_s(if fresh { " *__restrict k_r" } else { " *k_r" });
            cg_nest_i64(ri);
        }
        ri += 1;
    }

    if si.needssp {
        if !first { cg_nest_s(", "); }
        first = false;
        cg_nest_s("int64_t k_sp");
    }
    if si.located {
        if !first { cg_nest_s(", "); }
        first = false;
        cg_nest_s("const k_loc *k_at");
    }
    if first { cg_nest_s("void"); }
    return cg_nest_to_str(smark);
}

fn cg_ensure_er(sp: u32) -> CgStr {
    let cur = g_cg_ername[sp as i64];
    if cur.len > 0 { return cur; }
    if cur.off == 1 { return CgStr {}; } // ineligible sentinel
    let spec = g_tc_specs[sp as i64];
    let sf = g_ast_fns[spec.fn_id as i64];
    var ok = spec.rets_len == 1 && spec.body != NO_ID && (sf.flags2 & FNF2_TASK_JOIN) == 0 &&
             g_cg_fromid[sp as i64] == 0;
    if ok {
        let rt = g_tc_type_ids[spec.rets_off as i64];
        let t = g_ast_types[rt as i64];
        ok = t.kind == TY_ARRAY && t.akind == AK_VAR;
    }
    if !ok {
        g_cg_ername[sp as i64] = CgStr { off: 1, len: 0 };
        return CgStr {};
    }
    let name = cg_unique(cg_cat_sc(g_cg_sinfo[sp as i64].cname, "_er"));
    g_cg_ername[sp as i64] = name;
    let ret = cg_sig_ret(sp);
    let params = cg_sig_params(sp, false, true);
    cg_out_s(g_cg_protos, cg_vis_fn());
    cg_out_s(g_cg_protos, cg_fn_attrs(sp));
    cg_out_str(g_cg_protos, ret);
    cg_out_c(g_cg_protos, ' ');
    cg_out_str(g_cg_protos, name);
    cg_out_c(g_cg_protos, '(');
    cg_out_str(g_cg_protos, params);
    cg_out_s(g_cg_protos, ");\n");
    g_cg_erqueue.push(sp);
    return name;
}

// Complete a channel declaration. TinyCC uses the declaration's address
// as the key for a zero-initialized object of the same type on each thread.
fn cg_channel_name(prefix: const u8[:], tid: CgStr, index: i64) {
    let mark = cg_nest_mark();
    cg_nest_s(prefix);
    cg_nest_str(tid);
    cg_nest_c('_');
    cg_nest_i64(index);
    let name = cg_nest_to_str(mark);
    cg_nest_str(name);
    cg_nest_s(";\n#ifdef K_JIT_LOCAL\n#define ");
    cg_nest_str(name);
    cg_nest_s(" K_JIT_LOCAL(");
    cg_nest_str(name);
    cg_nest_s(")\n#endif\n");
}

fn cg_from_channels(t: u32, tid: CgStr) -> CgStr {
    let spec = g_tc_specs[t as i64];
    let mark = cg_nest_mark();
    let count = spec.rets_len as i64;
    var i: i64 = 0;
    while i < count
        invariant 0 <= i && i <= count
        decreases count - i
    {
        let rt = g_tc_type_ids[spec.rets_off + i];
        if cg_is_fix(rt) {
            let ct = cg_ct(rt, true);
            cg_nest_s(cg_vis_def());
            cg_nest_s("K_TLS ");
            cg_nest_str(ct);
            cg_nest_s(if cg_needs_result_location(rt) { " *" } else { " " });
            cg_channel_name("k_lret_", tid, i);
        } else {
            cg_nest_s(cg_vis_def());
            cg_nest_s("K_TLS k_stack *");
            cg_channel_name("k_fdst_", tid, i);
            cg_nest_s(cg_vis_def());
            cg_nest_s("K_TLS uint8_t *");
            cg_channel_name("k_fval_", tid, i);
            if cg_is_resz(rt) {
                let lct = if cg_is_frame_obj(rt) { cg_ct(rt, true) } else { cg_str_add("int64_t") };
                cg_nest_s(cg_vis_def());
                cg_nest_s("K_TLS ");
                cg_nest_str(lct);
                cg_nest_c(' ');
                cg_channel_name("k_lret_", tid, i);
            }
        }
        i += 1;
    }
    return cg_nest_to_str(mark);
}

fn cg_ensure_from_channels(t: u32) {
    if g_cg_from_emitted[t as i64] != 0 { return; }
    g_cg_from_emitted[t as i64] = 1;
    let decls = cg_from_channels(t, cg_str_i64(g_cg_fromid[t as i64]));
    cg_out_str(g_cg_data, decls);
}

// ============================================================================
// Data-Stack Top Caching & Markers (`Top`, `TopW`, `PlanTopCaches`, `ExpandTopMarkers`)
// ============================================================================

fn cg_cacheable_stk(stk: CgStr) -> bool {
    if !g_cg_cachetops { return false; }
    let s = cg_str(stk);
    if sh_starts_with(s, "K_STACK(") { return g_cg_topown; }
    if cg_sset_has_str(g_cg_gstk_tbl[..], stk) { return g_cg_topglob; }
    if g_cg_reftops && cg_sset_has_str(g_cg_refstk_tbl[..], stk) { return true; }
    if g_cg_topcap && cg_sset_has_str(g_cg_capstk_tbl[..], stk) { return true; }
    if g_cg_topdst && sh_starts_with(s, "k_dst") && s.len > 5 {
        var i: i64 = 5;
        while i < s.len {
            if !sh_is_digit(s[i]) { return false; }
            i += 1;
        }
        return true;
    }
    return false;
}

fn cg_top_idx(stk: CgStr) -> i32 {
    var i: i64 = 0;
    while i < g_cg_toporder.len {
        if cg_str_eq(g_cg_toporder[i], stk) { return i as i32; }
        i += 1;
    }
    let idx = g_cg_toporder.len as i32;
    g_cg_toporder.push(stk);
    return idx;
}

fn cg_in_cons_of(stk: CgStr) -> bool {
    var i: i64 = 0;
    while i < g_cg_loopstack.len {
        let id = g_cg_loopstack[i];
        if cg_str_eq(g_cg_loopcons[id as i64], stk) { return true; }
        i += 1;
    }
    return false;
}

fn cg_top(stk: CgStr) -> CgStr {
    if !g_cg_markers || (!cg_cacheable_stk(stk) && !cg_in_cons_of(stk)) {
        return cg_cat_sc(stk, "->top");
    }
    let idx = cg_top_idx(stk);
    let off = cg_str_begin();
    cg_str_push_s(CG_TOPMARK);
    cg_str_push_i64(idx);
    cg_str_push_s("@@");
    return cg_str_end(off);
}

fn cg_top_w(stk: CgStr) -> CgStr {
    if cg_cacheable_stk(stk) {
        var lp:  i32 = -1;
        var blk: i32 = -1;
        var i = g_cg_loopstack.len - 1;
        while i >= 0 && lp < 0 {
            let id = g_cg_loopstack[i];
            let cons = g_cg_loopcons[id as i64];
            if cons.len == 0 { lp = id; }
            else if blk < 0 && cg_str_eq_s(cons, CG_BLOCKREGION) { blk = id; }
            i -= 1;
        }
        let tidx = cg_top_idx(stk);
        g_cg_growth.push(CgTopRegion { stk: tidx, loop_id: if lp >= 0 { lp } else { blk } });
        if lp >= 0 {
            i = g_cg_loopstack.len - 1;
            while i >= 0 {
                let id = g_cg_loopstack[i];
                if cg_str_eq(g_cg_loopcons[id as i64], stk) {
                    g_cg_growth.push(CgTopRegion { stk: tidx, loop_id: id });
                    break;
                }
                i -= 1;
            }
        }
    } else if g_cg_markers {
        var i = g_cg_loopstack.len - 1;
        while i >= 0 {
            let id = g_cg_loopstack[i];
            if cg_str_eq(g_cg_loopcons[id as i64], stk) {
                g_cg_growth.push(CgTopRegion { stk: cg_top_idx(stk), loop_id: id });
                break;
            }
            i -= 1;
        }
    }
    return cg_top(stk);
}

fn cg_room(stk: CgStr, n: CgStr) {
    if !g_cg_opts.checked_data_stacks { return; }
    let t = cg_top(stk);
    cg_b_ind();
    cg_b_s("k_stack_check(");
    cg_b_str(t);
    cg_b_s(", (uint64_t)(");
    cg_b_str(n);
    cg_b_s("));\n");
}

fn cg_array_room(stk: CgStr, count: CgStr, width: i64, prefix: i32 = 0) {
    if !g_cg_opts.checked_data_stacks { return; }
    let t = cg_top(stk);
    cg_b_ind();
    cg_b_s("k_stack_check_array(");
    cg_b_str(t);
    cg_b_s(", (uint64_t)(");
    cg_b_str(count);
    cg_b_s("), ");
    cg_b_i64(width);
    cg_b_s(", ");
    cg_b_i64(prefix);
    cg_b_s(");\n");
}

fn cg_bump(stk: CgStr, n: CgStr) {
    let bytes = cg_t();
    cg_b_ind();
    cg_b_s("uint64_t ");
    cg_b_str(bytes);
    cg_b_s(" = (uint64_t)(");
    cg_b_str(n);
    cg_b_s(");\n");
    if g_cg_opts.checked_data_stacks {
        cg_room(stk, bytes);
    } else {
        let top = cg_top(stk);
        cg_b_ind();
        cg_b_s("if (K_UNLIKELY(");
        cg_b_str(bytes);
        cg_b_s(" >= K_STACK_GAP)) k_stack_check_large(");
        cg_b_str(top);
        cg_b_s(", ");
        cg_b_str(bytes);
        cg_b_s(");\n");
    }
    let tw = cg_top_w(stk);
    cg_b_ind();
    cg_b_str(tw);
    cg_b_s(" += ");
    cg_b_str(bytes);
    cg_b_s(";\n");
}

fn cg_mark_flush(rid: i32) {
    if !g_cg_markers { return; }
    cg_b_ind();
    cg_b_s(CG_FLUSHMARK);
    if rid < 0 { cg_b_c('*'); } else { cg_b_i64(rid); }
    cg_b_nl();
    var i: i64 = 0;
    while i < g_cg_loopstack.len {
        g_cg_loopflushes.push(CgLoopFlush { loop_id: g_cg_loopstack[i], rid: rid });
        i += 1;
    }
}

fn cg_mark_flush_all() {
    cg_mark_flush(-1);
}

fn cg_mark_reload(rid: i32) {
    if !g_cg_markers { return; }
    cg_b_ind();
    cg_b_s(CG_RELOADMARK);
    if rid < 0 { cg_b_c('*'); } else { cg_b_i64(rid); }
    cg_b_nl();
}

fn cg_mark_reload_all() {
    cg_mark_reload(-1);
}

fn cg_open_region(cons: CgStr) -> i32 {
    let id = g_cg_loopparent.len as i32;
    let par = if g_cg_loopstack.len == 0 { -1 } else { g_cg_loopstack[g_cg_loopstack.len - 1] };
    g_cg_loopparent.push(par);
    g_cg_loopcons.push(cons);
    g_cg_loopstack.push(id);
    cg_b_ind();
    cg_b_s(CG_LOOPMARK);
    cg_b_c('b');
    cg_b_i64(id);
    cg_b_nl();
    return id;
}

fn cg_mark_loop_begin() -> i32 {
    if !g_cg_markers { return -1; }
    return cg_open_region(CgStr {});
}

fn cg_mark_block_begin() -> i32 {
    if !g_cg_markers { return -1; }
    return cg_open_region(cg_str_add(CG_BLOCKREGION));
}

fn cg_mark_loop_end(id: i32) {
    if id < 0 { return; }
    g_cg_loopstack.pop();
    cg_b_ind();
    cg_b_s(CG_LOOPMARK);
    cg_b_c('e');
    cg_b_i64(id);
    cg_b_nl();
}

fn cg_mark_cons_begin(stk: CgStr) -> i32 {
    if !g_cg_markers || cg_in_cons_of(stk) ||
       (cg_cacheable_stk(stk) && !cg_sset_has_str(g_cg_refstk_tbl[..], stk)) {
        return -1;
    }
    return cg_open_region(stk);
}

fn cg_len_root(lenlv: CgStr) -> bool, CgStr {
    let s = cg_str(lenlv);
    let n = s.len;
    if n > 9 && sh_ends_with(s, ".hdr->len") && cg_is_c_name(s[0..(n - 9)]) {
        return true, CgStr { off: lenlv.off, len: (n - 5) as u32 };
    }
    if n > 10 && sh_starts_with(s, "K_GL->") && sh_ends_with(s, ".len") && cg_is_c_name(s[6..(n - 4)]) {
        return true, CgStr { off: lenlv.off, len: (n - 4) as u32 };
    }
    if n > 7 && s[0] == '(' && s[1] == '*' && sh_ends_with(s, ").len") && cg_is_c_name(s[2..(n - 5)]) {
        return true, CgStr { off: lenlv.off, len: (n - 4) as u32 };
    }
    return false, CgStr {};
}

fn cg_note_len(stk: CgStr, lenlv: CgStr, component: CgStr) {
    if !cg_cacheable_stk(stk) { return; }
    var root = component;
    if root.len == 0 {
        let ok, r = cg_len_root(lenlv);
        if !ok { return; }
        root = r;
    }
    let k = cg_top_idx(stk);
    var i: i64 = 0;
    while i < g_cg_lenslots.len {
        if g_cg_lenslots[i].stk == k && cg_str_eq(g_cg_lenslots[i].lenlv, lenlv) { return; }
        i += 1;
    }
    g_cg_lenslots.push(CgLenSlot { stk: k, lenlv: lenlv, root: root });
}

// Top-caching planner & marker expander scratch buffers
var g_cg_plan_regions:  CgTopRegion[>..<] = [];
var g_cg_plan_fnlocals: CgStr[>..<]       = [];
var g_cg_plan_fnlens:   u8[>..]           = [];
var g_cg_plan_fnwide:   u8[>..<]          = [];
var g_cg_exp_lenok:     u8[>..<]          = [];
var g_cg_exp_loopbeg:   i32[>..<]         = [];
var g_cg_exp_loopend:   i32[>..<]         = [];
var g_cg_exp_lbname:    CgStr[>..<]       = [];
var g_cg_exp_lbline:    i32[>..<]         = [];
var g_cg_exp_active:    CgStr[>..<]       = [];
var g_cg_exp_open:      i32[>..<]         = [];
var g_cg_exp_lenlocal:  CgStr[>..<]       = [];
var g_cg_exp_synced:    u8[>..<]          = [];
var g_cg_exp_line:      u8[>..]           = [];
var g_cg_exp_nl:        u8[>..]           = [];
var g_cg_exp_cacheable: u8[>..<]          = [];
var g_cg_exp_base_s:    CgStr[>..<]       = [];
var g_cg_exp_top_tbl:   CgStrSlot[>..]    = [];
var g_cg_exp_top_cnt:   i64               = 0;
var g_cg_exp_top_gbit:  i32[>..<]         = [];
var g_cg_exp_rmark:     u32[>..<]         = [];
var g_cg_exp_rmark_ep:  u32               = 0;
var g_cg_exp_cx_s:      i64[>..<]         = [];
var g_cg_exp_cx_e:      i64[>..<]         = [];
var g_cg_exp_gl_tbl:    CgStrSlot[>..]    = [];
var g_cg_exp_gl_cnt:    i64               = 0;
var g_cg_exp_is_gl:     u8[>..<]          = [];
var g_cg_exp_other_ls:  i32[>..<]         = [];
var g_cg_exp_lmark:     u32[>..<]         = [];
var g_cg_exp_lmark_ep:  u32               = 0;
var g_cg_exp_hit_js:    i32[>..<]         = [];

fn cg_plan_is_region(k: i32, id: i32) -> bool {
    var i: i64 = 0;
    while i < g_cg_plan_regions.len {
        let r = g_cg_plan_regions[i];
        if r.stk == k && r.loop_id == id { return true; }
        i += 1;
    }
    return false;
}

fn cg_plan_top_caches() {
    g_cg_plan_regions.clear();
    g_cg_plan_fnlocals.clear();
    g_cg_plan_fnlens.clear();
    g_cg_plan_fnwide.clear();
    var i: i64 = 0;
    while i < g_cg_toporder.len {
        g_cg_plan_fnlocals.push(CgStr {});
        g_cg_plan_fnwide.push(0);
        i += 1;
    }
    i = 0;
    while i < g_cg_growth.len {
        let g = g_cg_growth[i];
        if g.loop_id < 0 { g_cg_plan_fnwide[g.stk as i64] = 1; }
        else if !cg_plan_is_region(g.stk, g.loop_id) { g_cg_plan_regions.push(g); }
        i += 1;
    }
    var w: i64 = 0;
    i = 0;
    while i < g_cg_plan_regions.len {
        let r = g_cg_plan_regions[i];
        var drop = g_cg_plan_fnwide[r.stk as i64] != 0;
        if !drop && r.loop_id >= 0 && cg_sset_has_str(g_cg_refstk_tbl[..], g_cg_toporder[r.stk as i64]) {
            let tk = g_cg_toporder[r.stk as i64];
            let needle = cg_str(tk);
            let hit_g, gvid = cg_smap_get_str(g_cg_gstk_tbl[..], tk);
            var gbit: i32 = -1;
            if hit_g && gvid < g_cg_cs_glb_bit.len { gbit = g_cg_cs_glb_bit[gvid as i64]; }
            let gw: i64 = if gbit >= 0 { gbit >> 6 } else { 0 };
            let gm: u64 = if gbit >= 0 { (1 as u64) << ((gbit & 63) as u64) } else { 0 };
            let words = g_cg_cs_glb_words;
            var fi: i64 = 0;
            while fi < g_cg_loopflushes.len {
                let lf = g_cg_loopflushes[fi];
                if lf.loop_id == r.loop_id {
                    if lf.rid < 0 {
                        drop = true;
                        break;
                    }
                    let rec = g_cg_fn_reaches[lf.rid as i64];
                    if gbit >= 0 && words > 0 && rec.callees_len > 0 {
                        var ci_r: u32 = 0;
                        while ci_r < rec.callees_len {
                            let eli = g_cg_fn_reach_callees[(rec.callees_off + ci_r) as i64] as i64;
                            if (g_cg_cs_glb_bits[eli * words + gw] & gm) != 0 {
                                drop = true;
                                break;
                            }
                            ci_r += 1;
                        }
                        if drop { break; }
                    }
                    if rec.extra.len > 0 && sh_find_sub(cg_reach_str(rec.extra), 0, needle) >= 0 {
                        drop = true;
                        break;
                    }
                }
                fi += 1;
            }
        }
        if !drop {
            g_cg_plan_regions[w] = r;
            w += 1;
        }
        i += 1;
    }
    if g_cg_plan_regions.len > w { g_cg_plan_regions.pop_n(g_cg_plan_regions.len - w); }

    w = 0;
    i = 0;
    while i < g_cg_plan_regions.len {
        let r = g_cg_plan_regions[i];
        var drop = false;
        var p = g_cg_loopparent[r.loop_id as i64];
        while !drop && p >= 0 {
            if cg_plan_is_region(r.stk, p) { drop = true; }
            p = g_cg_loopparent[p as i64];
        }
        if !drop {
            g_cg_plan_regions[w] = r;
            w += 1;
        }
        i += 1;
    }
    if g_cg_plan_regions.len > w { g_cg_plan_regions.pop_n(g_cg_plan_regions.len - w); }

    i = 0;
    while i < g_cg_toporder.len {
        if g_cg_plan_fnwide[i] != 0 { g_cg_plan_fnlocals[i] = cg_t(); }
        i += 1;
    }
}

fn cg_parse_i32_dec(s: const u8[:]) -> i32 {
    var v: i64 = 0;
    var i: i64 = 0;
    while i < s.len && sh_is_digit(s[i]) {
        v = v * 10 + (s[i] - '0');
        i += 1;
    }
    return v as i32;
}

fn cg_occurs_at(s: const u8[:], at: i64, w: const u8[:]) -> bool {
    if at + w.len > s.len { return false; }
    var i: i64 = 0;
    while i < w.len {
        if s[at + i] != w[i] { return false; }
        i += 1;
    }
    if at > 0 && cg_is_id_char(w[0]) {
        let c = s[at - 1];
        if cg_is_id_char(c) || c == '.' || c == '>' { return false; }
    }
    let e = at + w.len;
    return e >= s.len || !cg_is_id_char(s[e]) || !cg_is_id_char(w[w.len - 1]);
}

fn cg_exp_emit_store(out: u8[>..]&, ind0: i64, k: i32) {
    sh_append_spaces(out, ind0);
    cg_out_str(out, g_cg_toporder[k as i64]);
    cg_out_s(out, "->top = ");
    cg_out_str(out, g_cg_exp_active[k as i64]);
    cg_out_s(out, ";\n");
    var j: i64 = 0;
    while j < g_cg_lenslots.len {
        if g_cg_lenslots[j].stk == k && g_cg_exp_lenlocal[j].len > 0 {
            sh_append_spaces(out, ind0);
            cg_out_str(out, g_cg_lenslots[j].lenlv);
            cg_out_s(out, " = ");
            cg_out_str(out, g_cg_exp_lenlocal[j]);
            cg_out_s(out, ";\n");
        }
        j += 1;
    }
}

fn cg_exp_emit_load(out: u8[>..]&, ind0: i64, k: i32) {
    sh_append_spaces(out, ind0);
    cg_out_str(out, g_cg_exp_active[k as i64]);
    cg_out_s(out, " = ");
    cg_out_str(out, g_cg_toporder[k as i64]);
    cg_out_s(out, "->top;\n");
    var j: i64 = 0;
    while j < g_cg_lenslots.len {
        if g_cg_lenslots[j].stk == k && g_cg_exp_lenlocal[j].len > 0 {
            sh_append_spaces(out, ind0);
            cg_out_str(out, g_cg_exp_lenlocal[j]);
            cg_out_s(out, " = ");
            cg_out_str(out, g_cg_lenslots[j].lenlv);
            cg_out_s(out, ";\n");
        }
        j += 1;
    }
}

fn cg_find_kgl(s: const u8[:], from: i64) -> i64 {
    var i = from;
    let limit = s.len - 6;
    while i <= limit {
        if s[i] == 'K' && s[i + 5] == '>' && s[i + 1] == '_' && s[i + 2] == 'G' &&
           s[i + 3] == 'L' && s[i + 4] == '-' {
            return i;
        }
        i += 1;
    }
    return -1;
}

fn cg_scan_spaces(b: const u8[:], start: i64) -> i64
    requires in_bounds: 0 <= start && start <= b.len
    ensures ordered: start <= result && result <= b.len
{
    var p: i64 = start;
    while p < b.len && b[p] == ' '
        invariant start <= p && p <= b.len
        decreases b.len - p
    {
        p += 1;
    }
    return p;
}

fn cg_scan_line_eol(b: const u8[:], start: i64, seen_out: u8&) -> i64
    requires in_bounds: 0 <= start && start <= b.len
    ensures ordered: start <= result && result <= b.len
{
    var q:    i64 = start;
    var seen: u8  = 0;
    while q < b.len
        invariant start <= q && q <= b.len
        decreases b.len - q
    {
        let ch = b[q];
        if ch == '\n' { break; }
        seen = seen | CG_EXP_LUT[ch as i64];
        q += 1;
    }
    seen_out = seen;
    return q;
}

fn cg_expand_top_markers1(b: const u8[:], out: u8[>..]&, simple_gstk_safe: bool) -> bool {
    out.clear();
    g_cg_exp_active.clear();
    g_cg_exp_open.clear();
    g_cg_exp_lenlocal.clear();
    g_cg_exp_synced.clear();
    var k: i64 = 0;
    while k < g_cg_toporder.len {
        g_cg_exp_active.push(g_cg_plan_fnlocals[k]);
        g_cg_exp_synced.push(0);
        k += 1;
    }
    var active_loop_regs: i64 = 0;
    var active_lenslots:  i64 = 0;
    var active_gl_ls:     i64 = 0;
    var active_other_ls:  i64 = 0;
    g_cg_plan_fnlens.clear();
    var j: i64 = 0;
    while j < g_cg_lenslots.len {
        let sl = g_cg_lenslots[j];
        if g_cg_exp_lenok[j] != 0 && g_cg_plan_fnlocals[sl.stk as i64].len > 0 {
            let lv = cg_t();
            g_cg_exp_lenlocal.push(lv);
            active_lenslots += 1;
            if g_cg_exp_is_gl[j] != 0 { active_gl_ls += 1; } else { active_other_ls += 1; }
            cg_out_s(g_cg_plan_fnlens, "    int64_t ");
            cg_out_str(g_cg_plan_fnlens, lv);
            cg_out_s(g_cg_plan_fnlens, " = ");
            cg_out_str(g_cg_plan_fnlens, sl.lenlv);
            cg_out_s(g_cg_plan_fnlens, ";\n");
        } else {
            g_cg_exp_lenlocal.push(CgStr {});
        }
        j += 1;
    }

    var clean = true;
    var pos:         i64 = 0;
    var chunk_start: i64 = 0;
    let blen = b.len;
    while pos < blen {
        let line_start = pos;
        let p = cg_scan_spaces(b, pos);
        var seen: u8 = 0;
        let eol = cg_scan_line_eol(b, p, seen);
        let ind0 = p - pos;
        let has_nl = eol < blen;
        pos = if has_nl { eol + 1 } else { blen };
        let rest = b[p..eol];

        if rest.len > 0 && rest[0] == '#' && sh_starts_with(rest, "#line ") {
            if ind0 > 0 || !has_nl {
                if line_start > chunk_start { out.append(b[chunk_start..line_start]); }
                out.append(rest);
                out.push('\n');
                chunk_start = pos;
            }
            continue;
        }
        if rest.len > 1 && rest[0] == '@' && rest[1] == '@' {
            if line_start > chunk_start { out.append(b[chunk_start..line_start]); }
            if sh_starts_with(rest, CG_LOOPMARK) {
                let t = rest[CG_LOOPMARK.len..rest.len];
                let beg = t.len > 0 && t[0] == 'b';
                let id = if t.len > 1 { cg_parse_i32_dec(t[1..t.len]) } else { 0 };
                if beg { g_cg_exp_open.push(id); } else if g_cg_exp_open.len > 0 { g_cg_exp_open.pop(); }
                k = 0;
                while k < g_cg_toporder.len {
                    if cg_plan_is_region(k as i32, id) {
                        if beg {
                            let tv = cg_t();
                            if g_cg_exp_active[k].len == 0 && g_cg_plan_fnlocals[k].len == 0 { active_loop_regs += 1; }
                            g_cg_exp_active[k] = tv;
                            sh_append_spaces(out, ind0);
                            cg_out_s(out, "uint8_t *");
                            cg_out_str(out, tv);
                            cg_out_s(out, " = ");
                            cg_out_str(out, g_cg_toporder[k]);
                            cg_out_s(out, "->top;\n");
                            let is_cons_reg = g_cg_loopcons[id as i64].len > 0 &&
                                              !cg_str_eq_s(g_cg_loopcons[id as i64], CG_BLOCKREGION);
                            j = 0;
                            while !is_cons_reg && j < g_cg_lenslots.len {
                                if g_cg_lenslots[j].stk == (k as i32) && g_cg_exp_lenok[j] != 0 {
                                    let lv = cg_t();
                                    if g_cg_exp_lenlocal[j].len == 0 {
                                        active_lenslots += 1;
                                        if g_cg_exp_is_gl[j] != 0 { active_gl_ls += 1; } else { active_other_ls += 1; }
                                    }
                                    g_cg_exp_lenlocal[j] = lv;
                                    sh_append_spaces(out, ind0);
                                    cg_out_s(out, "int64_t ");
                                    cg_out_str(out, lv);
                                    cg_out_s(out, " = ");
                                    cg_out_str(out, g_cg_lenslots[j].lenlv);
                                    cg_out_s(out, ";\n");
                                }
                                j += 1;
                            }
                            g_cg_exp_synced[k] = 0;
                        } else {
                            cg_exp_emit_store(out, ind0, k as i32);
                            if g_cg_exp_active[k].len > 0 && g_cg_plan_fnlocals[k].len == 0 { active_loop_regs -= 1; }
                            g_cg_exp_active[k] = CgStr {};
                            j = 0;
                            while j < g_cg_lenslots.len {
                                if g_cg_lenslots[j].stk == (k as i32) {
                                    if g_cg_exp_lenlocal[j].len > 0 {
                                        active_lenslots -= 1;
                                        if g_cg_exp_is_gl[j] != 0 { active_gl_ls -= 1; } else { active_other_ls -= 1; }
                                    }
                                    g_cg_exp_lenlocal[j] = CgStr {};
                                }
                                j += 1;
                            }
                        }
                    }
                    k += 1;
                }
                chunk_start = pos;
                continue;
            }
            let isflush = sh_starts_with(rest, CG_FLUSHMARK);
            if isflush || sh_starts_with(rest, CG_RELOADMARK) {
                let pfx_len = if isflush { CG_FLUSHMARK.len } else { CG_RELOADMARK.len };
                let rtok = rest[pfx_len..rest.len];
                let is_star = rtok.len == 1 && rtok[0] == '*';
                var rec = CgReachRec {};
                var extra_s: const u8[:] = "";
                g_cg_exp_cx_s.clear();
                g_cg_exp_cx_e.clear();
                var has_reach_toks = false;
                if !is_star && rtok.len > 0 {
                    let rid = cg_parse_i32_dec(rtok);
                    rec = g_cg_fn_reaches[rid as i64];
                    if rec.extra.len > 0 {
                        extra_s = cg_reach_str(rec.extra);
                        has_reach_toks = true;
                        g_cg_exp_rmark_ep += 1;
                        if g_cg_exp_rmark_ep == 0 {
                            var rz: i64 = 0;
                            while rz < g_cg_exp_rmark.len { g_cg_exp_rmark[rz] = 0; rz += 1; }
                            g_cg_exp_rmark_ep = 1;
                        }
                        var ts: i64 = 0;
                        while ts < extra_s.len {
                            var te = sh_find_byte(extra_s, ts, 1);
                            if te < 0 { te = extra_s.len; }
                            if te > ts {
                                let tok = extra_s[ts..te];
                                let hit, kid = cg_smap_get(g_cg_exp_top_tbl[..], tok);
                                if hit {
                                    g_cg_exp_rmark[kid as i64] = g_cg_exp_rmark_ep;
                                } else {
                                    var skip_cx = false;
                                    if simple_gstk_safe && tok.len > 16 && tok[tok.len - 1] == ')' &&
                                       sh_starts_with(tok, "(&K_GL->k_gstk_") {
                                        skip_cx = sh_find_byte(tok, 15, ',') < 0 && sh_find_byte(tok, 15, ' ') < 0;
                                    }
                                    if !skip_cx {
                                        g_cg_exp_cx_s.push(ts);
                                        g_cg_exp_cx_e.push(te);
                                    }
                                }
                            }
                            ts = te + 1;
                        }
                    }
                }
                let words = g_cg_cs_glb_words;
                k = 0;
                while k < g_cg_toporder.len {
                    if g_cg_exp_active[k].len > 0 {
                        let topk = g_cg_toporder[k];
                        let iscons = g_cg_exp_open.len > 0 &&
                                     cg_str_eq(g_cg_loopcons[g_cg_exp_open[g_cg_exp_open.len - 1] as i64], topk);
                        var touched = iscons || is_star || g_cg_exp_cacheable[k] == 0 ||
                                      (has_reach_toks && g_cg_exp_rmark[k] == g_cg_exp_rmark_ep);
                        if !touched && rec.callees_len > 0 && words > 0 {
                            let gb = g_cg_exp_top_gbit[k];
                            if gb >= 0 {
                                let gw = (gb >> 6) as i64;
                                let gm = (1 as u64) << ((gb & 63) as u64);
                                var ci_r: u32 = 0;
                                while ci_r < rec.callees_len {
                                    let eli = g_cg_fn_reach_callees[(rec.callees_off + ci_r) as i64] as i64;
                                    if (g_cg_cs_glb_bits[eli * words + gw] & gm) != 0 {
                                        touched = true;
                                        break;
                                    }
                                    ci_r += 1;
                                }
                            }
                        }
                        if !touched && g_cg_exp_cx_s.len > 0 {
                            let tks = cg_str(topk);
                            var ci: i64 = 0;
                            while ci < g_cg_exp_cx_s.len {
                                if sh_find_sub(extra_s[g_cg_exp_cx_s[ci]..g_cg_exp_cx_e[ci]], 0, tks) >= 0 {
                                    touched = true;
                                    break;
                                }
                                ci += 1;
                            }
                        }
                        if touched {
                            if isflush { cg_exp_emit_store(out, ind0, k as i32); }
                            else { cg_exp_emit_load(out, ind0, k as i32); }
                            g_cg_exp_synced[k] = if isflush { 1 } else { 0 };
                        }
                    }
                    k += 1;
                }
                chunk_start = pos;
                continue;
            }
            // Non-control line starting with @@ (e.g. @@gstop...): chunk already flushed up to line_start
            chunk_start = line_start;
        }

        // Single-pass zero-copy fast path: skip lines with no '@', active 'K_GL->', active 'goto ', or other_ls
        let active_mask: u8 = 2 | (if active_gl_ls > 0 { 4 } else { 0 }) | (if active_loop_regs > 0 { 8 } else { 0 });
        if active_other_ls == 0 && (seen & active_mask) == 0 {
            if !has_nl {
                if blen > chunk_start { out.append(b[chunk_start..blen]); }
                out.push('\n');
                chunk_start = blen;
            }
            continue;
        }

        var flushed = false;
        // Check goto target crossing region boundary (only when a loop-region local is active and line has 'g')
        if active_loop_regs > 0 && (seen & 8) != 0 {
            let gp = sh_find_sub(rest, 0, "goto ");
            if gp >= 0 {
                let semi = sh_find_byte(rest, gp + 5, ';');
                if semi > gp + 5 {
                    let tgt = rest[(gp + 5)..semi];
                    var at: i32 = -1;
                    j = 0;
                    while j < g_cg_exp_lbname.len {
                        if cg_str_eq_s(g_cg_exp_lbname[j], tgt) { at = g_cg_exp_lbline[j]; }
                        j += 1;
                    }
                    k = 0;
                    while k < g_cg_toporder.len {
                        if g_cg_exp_active[k].len > 0 && g_cg_plan_fnlocals[k].len == 0 {
                            var reg: i32 = -1;
                            var oi:  i64 = 0;
                            while oi < g_cg_exp_open.len {
                                let oid = g_cg_exp_open[oi];
                                if cg_plan_is_region(k as i32, oid) { reg = oid; }
                                oi += 1;
                            }
                            if !(reg >= 0 && at > g_cg_exp_loopbeg[reg as i64] && at < g_cg_exp_loopend[reg as i64]) {
                                if !flushed {
                                    if line_start > chunk_start { out.append(b[chunk_start..line_start]); }
                                    flushed = true;
                                }
                                cg_exp_emit_store(out, ind0, k as i32);
                            }
                        }
                        k += 1;
                    }
                }
            }
        }

        // Fast path: check '@' and lenslot hits directly on `rest` before copying to g_cg_exp_line
        let has_at = (seen & 2) != 0;
        if !has_at {
            if active_lenslots == 0 {
                if flushed || !has_nl {
                    if !flushed && line_start > chunk_start { out.append(b[chunk_start..line_start]); }
                    out.append(b[line_start..eol]);
                    out.push('\n');
                    chunk_start = pos;
                }
                continue;
            }
            g_cg_exp_hit_js.clear();
            if active_gl_ls > 0 && (seen & 4) != 0 {
                var gp = cg_find_kgl(rest, 0);
                if gp >= 0 {
                    g_cg_exp_lmark_ep += 1;
                    if g_cg_exp_lmark_ep == 0 {
                        var lz: i64 = 0;
                        while lz < g_cg_exp_lmark.len { g_cg_exp_lmark[lz] = 0; lz += 1; }
                        g_cg_exp_lmark_ep = 1;
                    }
                    while gp >= 0 {
                        let nb = gp + 6;
                        var ne = nb;
                        while ne < rest.len && CG_ID_LUT[rest[ne] as i64] != 0 { ne += 1; }
                        if ne > nb {
                            let hit, idx_u = cg_smap_get(g_cg_exp_gl_tbl[..], rest[nb..ne]);
                            if hit {
                                let ji = idx_u as i64;
                                if g_cg_exp_lenlocal[ji].len > 0 && g_cg_exp_lmark[ji] != g_cg_exp_lmark_ep {
                                    g_cg_exp_lmark[ji] = g_cg_exp_lmark_ep;
                                    g_cg_exp_hit_js.push(idx_u as i32);
                                }
                            }
                        }
                        gp = cg_find_kgl(rest, ne);
                    }
                }
            }
            if active_other_ls > 0 {
                var oi: i64 = 0;
                while oi < g_cg_exp_other_ls.len {
                    let ji = g_cg_exp_other_ls[oi] as i64;
                    if g_cg_exp_lenlocal[ji].len > 0 &&
                       sh_find_sub(rest, 0, cg_str(g_cg_lenslots[ji].root)) >= 0 {
                        g_cg_exp_hit_js.push(ji as i32);
                    }
                    oi += 1;
                }
            }
            if g_cg_exp_hit_js.len == 0 {
                if flushed || !has_nl {
                    if !flushed && line_start > chunk_start { out.append(b[chunk_start..line_start]); }
                    out.append(b[line_start..eol]);
                    out.push('\n');
                    chunk_start = pos;
                }
                continue;
            }
            g_cg_exp_line.clear();
            g_cg_exp_line.append(rest);
        } else {
            // Expand @@gstop<k>@@ placeholders
            g_cg_exp_line.clear();
            var rp: i64 = 0;
            while rp < rest.len {
                let mp = sh_find_sub(rest, rp, CG_TOPMARK);
                if mp < 0 {
                    g_cg_exp_line.append(rest[rp..rest.len]);
                    break;
                }
                g_cg_exp_line.append(rest[rp..mp]);
                let ds = mp + CG_TOPMARK.len;
                let ep = sh_find_sub(rest, ds, "@@");
                let kid = cg_parse_i32_dec(rest[ds..ep]);
                if g_cg_exp_active[kid as i64].len == 0 {
                    cg_out_str(g_cg_exp_line, g_cg_toporder[kid as i64]);
                    g_cg_exp_line.append("->top");
                } else {
                    cg_out_str(g_cg_exp_line, g_cg_exp_active[kid as i64]);
                }
                rp = ep + 2;
            }
            g_cg_exp_hit_js.clear();
            if active_lenslots > 0 {
                if active_gl_ls > 0 {
                    let ln_s = g_cg_exp_line[..];
                    var gp = cg_find_kgl(ln_s, 0);
                    if gp >= 0 {
                        g_cg_exp_lmark_ep += 1;
                        if g_cg_exp_lmark_ep == 0 {
                            var lz: i64 = 0;
                            while lz < g_cg_exp_lmark.len { g_cg_exp_lmark[lz] = 0; lz += 1; }
                            g_cg_exp_lmark_ep = 1;
                        }
                        while gp >= 0 {
                            let nb = gp + 6;
                            var ne = nb;
                            while ne < ln_s.len && CG_ID_LUT[ln_s[ne] as i64] != 0 { ne += 1; }
                            if ne > nb {
                                let hit, idx_u = cg_smap_get(g_cg_exp_gl_tbl[..], ln_s[nb..ne]);
                                if hit {
                                    let ji = idx_u as i64;
                                    if g_cg_exp_lenlocal[ji].len > 0 && g_cg_exp_lmark[ji] != g_cg_exp_lmark_ep {
                                        g_cg_exp_lmark[ji] = g_cg_exp_lmark_ep;
                                        g_cg_exp_hit_js.push(idx_u as i32);
                                    }
                                }
                            }
                            gp = cg_find_kgl(ln_s, ne);
                        }
                    }
                }
                if active_other_ls > 0 {
                    let ln_s = g_cg_exp_line[..];
                    var oi: i64 = 0;
                    while oi < g_cg_exp_other_ls.len {
                        let ji = g_cg_exp_other_ls[oi] as i64;
                        if g_cg_exp_lenlocal[ji].len > 0 &&
                           sh_find_sub(ln_s, 0, cg_str(g_cg_lenslots[ji].root)) >= 0 {
                            g_cg_exp_hit_js.push(ji as i32);
                        }
                        oi += 1;
                    }
                }
            }
        }

        // Substitute matched cached lengths & verify header safety
        if g_cg_exp_hit_js.len > 0 {
            var si: i64 = 1;
            while si < g_cg_exp_hit_js.len {
                let v = g_cg_exp_hit_js[si];
                var sj = si - 1;
                while sj >= 0 && g_cg_exp_hit_js[sj] > v {
                    g_cg_exp_hit_js[sj + 1] = g_cg_exp_hit_js[sj];
                    sj -= 1;
                }
                g_cg_exp_hit_js[sj + 1] = v;
                si += 1;
            }
            var hi: i64 = 0;
            while hi < g_cg_exp_hit_js.len {
                j = g_cg_exp_hit_js[hi];
                let sl = g_cg_lenslots[j];
                let root_s = cg_str(sl.root);
                let cur_line = g_cg_exp_line[..];
                var search = sh_find_sub(cur_line, 0, root_s);
                if search >= 0 {
                    let lenlv_s = cg_str(sl.lenlv);
                    let base_s = cg_str(g_cg_exp_base_s[j]);
                    g_cg_exp_nl.clear();
                    var emitted: i64 = 0;
                    while search >= 0 {
                        if !cg_occurs_at(cur_line, search, root_s) {
                            search = sh_find_sub(cur_line, search + 1, root_s);
                            continue;
                        }
                        if search > emitted { g_cg_exp_nl.append(cur_line[emitted..search]); }
                        let after = search + root_s.len;
                        if cg_occurs_at(cur_line, search, lenlv_s) {
                            cg_out_str(g_cg_exp_nl, g_cg_exp_lenlocal[j]);
                            emitted = search + lenlv_s.len;
                            search = sh_find_sub(cur_line, emitted, root_s);
                            continue;
                        }
                        var isbase = after + base_s.len <= cur_line.len &&
                                     cur_line[after..(after + base_s.len)] == base_s;
                        if isbase && after + base_s.len < cur_line.len &&
                           CG_ID_LUT[cur_line[after + base_s.len] as i64] != 0 {
                            isbase = false;
                        }
                        if !isbase && g_cg_exp_synced[sl.stk as i64] == 0 {
                            g_cg_exp_lenok[j] = 0;
                            clean = false;
                        }
                        g_cg_exp_nl.append(root_s);
                        emitted = after;
                        search = sh_find_sub(cur_line, emitted, root_s);
                    }
                    if emitted > 0 {
                        if emitted < cur_line.len { g_cg_exp_nl.append(cur_line[emitted..cur_line.len]); }
                        g_cg_exp_line.clear();
                        g_cg_exp_line.append(g_cg_exp_nl[..]);
                    }
                }
                hi += 1;
            }
        }
        if !flushed && line_start > chunk_start { out.append(b[chunk_start..line_start]); }
        sh_append_spaces(out, ind0);
        out.append(g_cg_exp_line[..]);
        out.push('\n');
        chunk_start = pos;
    }
    if blen > chunk_start { out.append(b[chunk_start..blen]); }
    return clean;
}

fn cg_expand_top_markers(b: const u8[:], out: u8[>..]&) {
    if !g_cg_markers {
        out.clear();
        out.append(b);
        return;
    }
    // Precompute function-invariant tables ONCE (even if retry runs)
    g_cg_exp_loopbeg.clear();
    g_cg_exp_loopend.clear();
    g_cg_exp_lbname.clear();
    g_cg_exp_lbline.clear();
    if g_cg_plan_regions.len > 0 {
        var li: i64 = 0;
        while li < g_cg_loopparent.len {
            g_cg_exp_loopbeg.push(0);
            g_cg_exp_loopend.push(0);
            li += 1;
        }
        var pos: i64 = 0;
        var ln:  i32 = 0;
        while pos < b.len {
            var eol = sh_find_byte(b, pos, '\n');
            if eol < 0 { eol = b.len; }
            var p = pos;
            while p < eol && b[p] == ' ' { p += 1; }
            let rest = b[p..eol];
            pos = eol + 1;
            if !(rest.len > 0 && rest[0] == '#' && sh_starts_with(rest, "#line ")) {
                if rest.len > 1 && rest[0] == '@' && rest[1] == '@' && sh_starts_with(rest, CG_LOOPMARK) {
                    let t = rest[CG_LOOPMARK.len..rest.len];
                    if t.len > 1 {
                        let id = cg_parse_i32_dec(t[1..t.len]);
                        if t[0] == 'b' { g_cg_exp_loopbeg[id as i64] = ln; }
                        else { g_cg_exp_loopend[id as i64] = ln; }
                    }
                } else if rest.len >= 3 && rest[rest.len - 2] == ':' && rest[rest.len - 1] == ';' {
                    let lnm = rest[0..(rest.len - 2)];
                    var ok_lb = true;
                    var ci: i64 = 0;
                    while ci < lnm.len {
                        if !cg_is_id_char(lnm[ci]) { ok_lb = false; break; }
                        ci += 1;
                    }
                    if ok_lb {
                        g_cg_exp_lbname.push(cg_str_add(lnm));
                        g_cg_exp_lbline.push(ln);
                    }
                }
            }
            ln += 1;
        }
    }

    g_cg_exp_cacheable.clear();
    g_cg_exp_base_s.clear();
    g_cg_exp_top_tbl.clear(); g_cg_exp_top_cnt = 0;
    g_cg_exp_top_gbit.clear();
    g_cg_exp_gl_tbl.clear(); g_cg_exp_gl_cnt = 0;
    g_cg_exp_is_gl.clear();
    g_cg_exp_other_ls.clear();
    var simple_gstk_safe = true;
    var k: i64 = 0;
    while k < g_cg_toporder.len {
        let tk = g_cg_toporder[k];
        g_cg_exp_cacheable.push(if cg_cacheable_stk(tk) { 1 } else { 0 });
        let _ = cg_smap_put(g_cg_exp_top_tbl, g_cg_exp_top_cnt, tk, k as u32);
        let hit_g, gvid = cg_smap_get_str(g_cg_gstk_tbl[..], tk);
        var gbit: i32 = -1;
        if hit_g && gvid < g_cg_cs_glb_bit.len { gbit = g_cg_cs_glb_bit[gvid as i64]; }
        g_cg_exp_top_gbit.push(gbit);
        let tks = cg_str(tk);
        if tks.len > 0 && tks[0] != '(' && sh_find_sub(tks, 0, "k_gstk_") >= 0 {
            simple_gstk_safe = false;
        }
        k += 1;
    }
    while g_cg_exp_rmark.len < g_cg_toporder.len { g_cg_exp_rmark.push(0); }

    g_cg_exp_lenok.clear();
    var j: i64 = 0;
    while j < g_cg_lenslots.len {
        g_cg_exp_lenok.push(1);
        let sl = g_cg_lenslots[j];
        let root_s = cg_str(sl.root);
        let lenlv_s = cg_str(sl.lenlv);
        let mem_len = lenlv_s.len - root_s.len - 3; // "." or "->"
        g_cg_tmp2.clear();
        g_cg_tmp2.append(lenlv_s[root_s.len..(root_s.len + mem_len)]);
        g_cg_tmp2.append("base");
        g_cg_exp_base_s.push(cg_str_add(g_cg_tmp2[..]));
        var is_gl: u8 = 0;
        if root_s.len > 6 && sh_starts_with(root_s, "K_GL->") {
            var all_id = true;
            var gi: i64 = 6;
            while gi < root_s.len {
                if !cg_is_id_char(root_s[gi]) { all_id = false; break; }
                gi += 1;
            }
            if all_id {
                is_gl = 1;
                let gname = CgStr { off: sl.root.off + 6, len: sl.root.len - 6 };
                let _ = cg_smap_put(g_cg_exp_gl_tbl, g_cg_exp_gl_cnt, gname, j as u32);
            }
        }
        g_cg_exp_is_gl.push(is_gl);
        if is_gl == 0 { g_cg_exp_other_ls.push(j as i32); }
        j += 1;
    }
    while g_cg_exp_lmark.len < g_cg_lenslots.len { g_cg_exp_lmark.push(0); }

    loop {
        if cg_expand_top_markers1(b, out, simple_gstk_safe) { return; }
    }
}

// ============================================================================
// Aggregate Declaration Hoisting (`HoistAggregateDecls`, MSVC workaround)
// ============================================================================

fn cg_is_hoist_keep(ty: const u8[:]) -> bool {
    let n = ty.len;
    if n < 2 || n > 8 { return false; }
    if n == 2 { return ty == "if" || ty == "do"; }
    if n == 3 { return ty == "int" || ty == "for"; }
    if n == 4 {
        return ty == "char" || ty == "void" || ty == "goto" || ty == "else" ||
               ty == "case" || ty == "long" || ty == "enum";
    }
    if n == 5 {
        return ty == "float" || ty == "break" || ty == "const" || ty == "short" ||
               ty == "union" || ty == "while";
    }
    if n == 6 {
        return ty == "int8_t" || ty == "double" || ty == "size_t" || ty == "return" ||
               ty == "static" || ty == "extern" || ty == "signed" || ty == "struct" ||
               ty == "switch";
    }
    if n == 7 {
        return ty == "int16_t" || ty == "int32_t" || ty == "int64_t" || ty == "uint8_t" ||
               ty == "default" || ty == "typedef";
    }
    return ty == "uint16_t" || ty == "uint32_t" || ty == "uint64_t" || ty == "continue" ||
           ty == "volatile" || ty == "register" || ty == "unsigned";
}

fn cg_brace_fields_kind(ct: const u8[:]) -> u8 {
    if sh_bytes_eq(ct, "k_rref") { return 1; }
    if sh_bytes_eq(ct, "k_rhdr") { return 2; }
    if cg_sset_has(g_cg_slicects_tbl[..], ct) { return 3; }
    return 0;
}

var g_cg_hoist_out: u8[>..]   = [];
var g_cg_brace_b:   i64[>..<] = [];
var g_cg_brace_e:   i64[>..<] = [];

fn cg_split_brace_init(init: const u8[:]) -> bool {
    g_cg_brace_b.clear();
    g_cg_brace_e.clear();
    if init.len < 2 || init[0] != '{' || init[init.len - 1] != '}' { return false; }
    let inner_end = init.len - 1;
    var depth: i32 = 0;
    var start: i64 = 1;
    var i:     i64 = 1;
    while i < inner_end {
        let c = init[i];
        if c == '"' || c == '\'' {
            i += 1;
            while i < inner_end && init[i] != c {
                if init[i] == '\\' { i += 1; }
                i += 1;
            }
        } else if c == '(' || c == '[' || c == '{' {
            depth += 1;
        } else if c == ')' || c == ']' || c == '}' {
            depth -= 1;
        } else if c == ',' && depth == 0 {
            var pb = start;
            var pe = i;
            while pb < pe && init[pb] == ' ' { pb += 1; }
            while pe > pb && init[pe - 1] == ' ' { pe -= 1; }
            if pb >= pe { return false; }
            g_cg_brace_b.push(pb);
            g_cg_brace_e.push(pe);
            start = i + 1;
        }
        i += 1;
    }
    var pb = start;
    var pe = inner_end;
    while pb < pe && init[pb] == ' ' { pb += 1; }
    while pe > pb && init[pe - 1] == ' ' { pe -= 1; }
    if pb >= pe { return false; }
    g_cg_brace_b.push(pb);
    g_cg_brace_e.push(pe);
    return true;
}

fn cg_hoist_aggregate_decls(b: u8[>..]&, decls: u8[>..]&) {
    decls.clear();
    let src = b[..];
    let slen = src.len;
    var pos:         i64  = 0;
    var chunk_start: i64  = 0;
    var any_hoisted: bool = false;
    while pos < slen {
        let line_start = pos;
        var nl = sh_find_byte(src, pos, '\n');
        let has_nl = nl >= 0;
        if nl < 0 { nl = slen; }
        pos = if has_nl { nl + 1 } else { slen };
        // Hoistable C decl lines MUST end with ';' (rejects braces, labels, blank lines, comments in O(1))
        if nl <= line_start || src[nl - 1] != ';' { continue; }
        let line = src[line_start..nl];
        var i: i64 = 0;
        while i < line.len && line[i] == ' ' { i += 1; }
        let indent = i;
        let ts = i;
        if i >= line.len || CG_ID_LUT[line[i] as i64] == 0 || sh_is_digit(line[i]) { continue; }
        while i < line.len && CG_ID_LUT[line[i] as i64] != 0 { i += 1; }
        if i >= line.len || line[i] != ' ' { continue; }
        let ty = line[ts..i];
        i += 1;
        let nm_b = i;
        if i >= line.len || CG_ID_LUT[line[i] as i64] == 0 || sh_is_digit(line[i]) { continue; }
        while i < line.len && CG_ID_LUT[line[i] as i64] != 0 { i += 1; }
        let nm_e = i;
        var hoist = false;
        var ini_b: i64 = 0;
        var ini_e: i64 = 0;
        let rest = line[i..line.len];
        if rest.len == 1 {
            if !cg_is_hoist_keep(ty) { hoist = true; }
        } else if rest.len > 4 && rest[0] == ' ' && rest[1] == '=' && rest[2] == ' ' {
            if !cg_is_hoist_keep(ty) {
                ini_b = i + 3;
                ini_e = line.len - 1;
                hoist = true;
            }
        }
        if !hoist { continue; }
        if !any_hoisted {
            g_cg_hoist_out.clear();
            any_hoisted = true;
        }
        if line_start > chunk_start { g_cg_hoist_out.append(src[chunk_start..line_start]); }
        let nm = line[nm_b..nm_e];
        decls.append("    ");
        // The scan accepted exactly one space between the two identifiers.
        decls.append(line[ts..nm_e]);
        decls.append(";\n");
        if ini_e > ini_b {
            let init = line[ini_b..ini_e];
            sh_append_spaces(g_cg_hoist_out, indent);
            if init[0] != '{' {
                g_cg_hoist_out.append(nm);
                g_cg_hoist_out.append(" = ");
                g_cg_hoist_out.append(init);
                g_cg_hoist_out.append(";\n");
            } else {
                let bk = cg_brace_fields_kind(ty);
                if bk != 0 && cg_split_brace_init(init) && g_cg_brace_b.len == 2 {
                    let f0 = if bk == 1 { "hdr" } else if bk == 2 { "base" } else { "data" };
                    let f1 = if bk == 1 { "stk" } else { "len" };
                    g_cg_hoist_out.append(nm);
                    g_cg_hoist_out.push('.');
                    g_cg_hoist_out.append(f0);
                    g_cg_hoist_out.append(" = ");
                    g_cg_hoist_out.append(init[g_cg_brace_b[0]..g_cg_brace_e[0]]);
                    g_cg_hoist_out.append("; ");
                    g_cg_hoist_out.append(nm);
                    g_cg_hoist_out.push('.');
                    g_cg_hoist_out.append(f1);
                    g_cg_hoist_out.append(" = ");
                    g_cg_hoist_out.append(init[g_cg_brace_b[1]..g_cg_brace_e[1]]);
                    g_cg_hoist_out.append(";\n");
                } else {
                    g_cg_hoist_out.append(nm);
                    g_cg_hoist_out.append(" = (");
                    g_cg_hoist_out.append(ty);
                    g_cg_hoist_out.push(')');
                    g_cg_hoist_out.append(init);
                    g_cg_hoist_out.append(";\n");
                }
            }
        }
        chunk_start = pos;
    }
    if !any_hoisted { return; }
    if slen > chunk_start { g_cg_hoist_out.append(src[chunk_start..slen]); }
    b.clear();
    b.append(g_cg_hoist_out[..]);
}

// ============================================================================
// Per-Function Reset, Scope Stack & Temp Stack Allocation
// ============================================================================

fn cg_reset_fn_state() {
    g_cg_toporder.clear();
    g_cg_lenslots.clear();
    g_cg_growth.clear();
    g_cg_loopparent.clear();
    g_cg_loopcons.clear();
    g_cg_loopstack.clear();
    g_cg_loopflushes.clear();
    g_cg_fn_reaches.clear();
    g_cg_fn_reach_callees.clear();
    g_cg_reach_pool.clear();
    g_cg_markers = false;
    g_cg_refstk_tbl.clear(); g_cg_refstk_cnt = 0;
    g_cg_capstk_tbl.clear(); g_cg_capstk_cnt = 0;
    g_cg_cachetops = false;
    g_cg_reftops = false;
    g_cg_topown = false;
    g_cg_topglob = false;
    g_cg_topcap = false;
    g_cg_topdst = false;
    g_cg_fnused_tbl.clear(); g_cg_fnused_cnt = 0;
    g_cg_fnsfx_tbl.clear(); g_cg_fnsfx_cnt = 0;
    g_cg_openat_tbl.clear(); g_cg_openat_cnt = 0;
    g_cg_divmagic_tbl.clear(); g_cg_divmagic_cnt = 0;
    g_cg_divmagic_vals.clear();
    g_cg_fieldviews.clear();
    g_cg_fv_paths.clear();
    g_cg_poolbases.clear();
    g_cg_fdstsaves.clear();
    g_cg_dsttop0.clear();
    g_cg_cscopes.clear();
    g_cg_scope_saves.clear();
    g_cg_scope_defers.clear();
    g_cg_body.clear();
    g_cg_lastlinefile = -1;
    g_cg_lastlineno = 0;
    g_cg_lastlinepos = -1;
    g_cg_tmpn = 0;
    g_cg_stknext = 0;
    g_cg_stkmax = 0;
    g_cg_ind = 1;
    g_cg_termjump = false;
    g_cg_substs.clear();
    g_cg_fills.clear();
    g_cg_fn_ep += 1;
    if g_cg_fn_ep == 0 {
        var i: i64 = 0;
        while i < g_cg_vname_ep.len {
            g_cg_vname_ep[i] = 0;
            g_cg_vstk_ep[i] = 0;
            g_cg_vpool_ep[i] = 0;
            g_cg_fvptr_ep[i] = 0;
            g_cg_nrvo[i].ep = 0;
            g_cg_refalias_ep[i] = 0;
            g_cg_aliasbound_ep[i] = 0;
            g_cg_ibfixed_ep[i] = 0;
            g_cg_view_ep[i] = 0;
            i += 1;
        }
        g_cg_fn_ep = 1;
    }
}

fn cg_push_sc(kind: u8) {
    g_cg_cscopes.push(CgScope {
        kind:        kind,
        stkbase:     g_cg_stknext,
        saves_base:  g_cg_scope_saves.len as u32,
        defers_base: g_cg_scope_defers.len as u32,
    });
}

fn cg_scope_saves_end(si: i64) -> u32 {
    if si + 1 < g_cg_cscopes.len { return g_cg_cscopes[si + 1].saves_base; }
    return g_cg_scope_saves.len as u32;
}

fn cg_scope_defers_end(si: i64) -> u32 {
    if si + 1 < g_cg_cscopes.len { return g_cg_cscopes[si + 1].defers_base; }
    return g_cg_scope_defers.len as u32;
}

fn cg_restore_stack(save: CgStackSave) {
    if save.task_owned {
        cg_b_ind();
        cg_b_s("k_task_stack_close(&");
        cg_b_str(save.stack);
        cg_b_s(");\n");
    } else {
        let t = cg_top(save.stack);
        cg_b_ind();
        cg_b_str(t);
        cg_b_s(" = ");
        cg_b_str(save.base);
        cg_b_s(";\n");
    }
}

fn cg_has_exit_restores(to: i32, on_error: bool) -> bool {
    var i = g_cg_cscopes.len - 1;
    while i >= to {
        let sc = g_cg_cscopes[i];
        if sc.task_controller != NO_ID { return true; }
        if cg_scope_saves_end(i) > sc.saves_base { return true; }
        let dend = cg_scope_defers_end(i);
        var di = sc.defers_base;
        while di < dend {
            let dnid = g_cg_scope_defers[di as i64].defer_nid;
            let erronly = (g_ast_nodes[dnid as i64].flags & NF_FLAG0) != 0;
            if !erronly || on_error { return true; }
            di += 1;
        }
        i -= 1;
    }
    return false;
}

fn cg_alloc_stk(forlocal: bool) -> CgStr {
    let k = g_cg_stknext;
    g_cg_stknext += 1;
    if g_cg_stknext > g_cg_stkmax { g_cg_stkmax = g_cg_stknext; }
    if forlocal {
        var i = g_cg_cscopes.len - 1;
        while i >= 0 && g_cg_cscopes[i].kind == CG_SC_STMT {
            if g_cg_stknext > g_cg_cscopes[i].stkbase {
                g_cg_cscopes[i].stkbase = g_cg_stknext;
            }
            i -= 1;
        }
    }
    return cg_sp_idx(k);
}

// Insert a stack save into target scope `si` (maintaining flat saves_base invariant).
fn cg_scope_insert_save(si: i64, sv: CgStackSave) {
    let ins = cg_scope_saves_end(si) as i64;
    g_cg_scope_saves.push(sv);
    var p = g_cg_scope_saves.len - 1;
    while p > ins {
        g_cg_scope_saves[p] = g_cg_scope_saves[p - 1];
        p -= 1;
    }
    g_cg_scope_saves[ins] = sv;
    var k = si + 1;
    while k < g_cg_cscopes.len {
        g_cg_cscopes[k].saves_base += 1;
        k += 1;
    }
}

fn cg_scope_insert_defer(si: i64, de: CgDeferEntry) {
    let ins = cg_scope_defers_end(si) as i64;
    g_cg_scope_defers.push(de);
    var p = g_cg_scope_defers.len - 1;
    while p > ins {
        g_cg_scope_defers[p] = g_cg_scope_defers[p - 1];
        p -= 1;
    }
    g_cg_scope_defers[ins] = de;
    var k = si + 1;
    while k < g_cg_cscopes.len {
        g_cg_cscopes[k].defers_base += 1;
        k += 1;
    }
}

var g_cg_task_flow_active: bool = false;

fn cg_save_base(forlocal: bool, stk: CgStr, basevar: CgStr, owner: u32 = NO_ID, task_owned: bool = false) {
    var i = g_cg_cscopes.len - 1;
    while i >= 0 {
        if forlocal && g_cg_cscopes[i].kind == CG_SC_STMT { i -= 1; continue; }
        var base = basevar;
        var init_base = CgStr {};
        if g_cg_task_flow_active && owner != NO_ID && !task_owned {
            init_base = basevar;
            base = cg_t();
            cg_b_ind();
            cg_b_s("uint8_t *");
            cg_b_str(base);
            cg_b_s(" = ");
            cg_b_str(basevar);
            cg_b_s(";\n");
        }
        cg_scope_insert_save(i, CgStackSave {
            stack:        stk,
            base:         base,
            owner:        owner,
            task_owned:   task_owned,
            init_base:    init_base,
            initializing: false,
        });
        return;
    }
}

fn cg_register_defer(defer_nid: u32) {
    var i = g_cg_cscopes.len - 1;
    while i >= 0 {
        if g_cg_cscopes[i].kind == CG_SC_STMT { i -= 1; continue; }
        let save_cnt = cg_scope_saves_end(i) - g_cg_cscopes[i].saves_base;
        cg_scope_insert_defer(i, CgDeferEntry { save_idx: save_cnt, defer_nid: defer_nid });
        return;
    }
}

fn cg_fixed_local(tid: u32, name_in: CgStr, init: CgStr = CgStr {},
                  forlocal: bool = false, owner: u32 = NO_ID) -> CgStr {
    let ct = cg_ct(tid, true);
    if !cg_large_fixed_on_stack(tid) {
        cg_b_ind();
        cg_b_str(ct);
        cg_b_c(' ');
        cg_b_str(name_in);
        if init.len == 0 {
            cg_b_s(";\n");
        } else {
            cg_b_s(" = ");
            cg_b_str(init);
            cg_b_s(";\n");
        }
        return name_in;
    }
    let stk = cg_alloc_stk(forlocal);
    let top = cg_top(stk);
    cg_b_ind();
    cg_b_str(ct);
    cg_b_s(" *");
    cg_b_str(name_in);
    cg_b_s(" = (");
    cg_b_str(ct);
    cg_b_s(" *)");
    cg_b_str(top);
    cg_b_s(";\n");
    cg_save_base(forlocal, stk, cg_cat_ss("(uint8_t *)", name_in), owner, false);
    cg_bump(stk, cg_cat_s_str_s("sizeof(", ct, ")"));
    let lv = cg_cat_s_str_s("(*", name_in, ")");
    if cg_str_eq_s(init, "{0}") {
        cg_b_ind();
        cg_b_s("K_MEMZERO(&");
        cg_b_str(lv);
        cg_b_s(", sizeof(");
        cg_b_str(lv);
        cg_b_s("));\n");
    } else if init.len > 0 {
        cg_b_ind();
        cg_b_str(lv);
        cg_b_s(" = ");
        cg_b_str(init);
        cg_b_s(";\n");
    }
    return lv;
}

fn cg_snapshot(tid: u32, x: CgStr) -> CgStr {
    return cg_fixed_local(tid, cg_t(), x, false, NO_ID);
}

fn cg_bytes_temp() -> CgStr, CgStr {
    let stk = cg_alloc_stk(false);
    let base = cg_t();
    let top = cg_top(stk);
    cg_b_ind();
    cg_b_s("uint8_t *");
    cg_b_str(base);
    cg_b_s(" = ");
    cg_b_str(top);
    cg_b_s(";\n");
    cg_save_base(false, stk, base, NO_ID, false);
    return base, stk;
}

fn cg_rz_temp(tid: u32) -> CgStr, CgStr {
    cg_emit_core_types();
    let stk = cg_alloc_stk(false);
    let h = cg_t();
    if cg_is_frame_obj(tid) {
        let base = cg_cat_sc(cg_fo_tail_hdr(tid, h), ".base");
        let ct = cg_ct(tid, true);
        let top = cg_top(stk);
        cg_b_ind();
        cg_b_str(ct);
        cg_b_c(' ');
        cg_b_str(h);
        cg_b_s(";\n");
        cg_b_ind();
        cg_b_str(base);
        cg_b_s(" = ");
        cg_b_str(top);
        cg_b_s(";\n");
        cg_save_base(false, stk, base, NO_ID, false);
    } else {
        let top = cg_top(stk);
        cg_b_ind();
        cg_b_s("k_rhdr ");
        cg_b_str(h);
        cg_b_s(" = { ");
        cg_b_str(top);
        cg_b_s(", 0 };\n");
        cg_save_base(false, stk, cg_cat_sc(h, ".base"), NO_ID, false);
    }
    return h, stk;
}

// ============================================================================
// Whole-Program Analyses (`ComputeRelRootMax`, `CollectSpecs`,
// `FindKnownRootParams`, `FindSplitRootParams`)
// ============================================================================

fn cg_compute_rel_root_max() {
    var i: i64 = 0;
    while i < g_tc_vars.len {
        let tid = g_tc_vars[i].type_id;
        if tid != NO_ID && cg_is_fix(tid) && cg_has_rel_ref(tid) {
            let sz = cg_fixed_size(tid);
            if sz > g_cg_relrootmax { g_cg_relrootmax = sz; }
        }
        i += 1;
    }
}

// Scratch for CollectSpecs / AST walks
var g_cg_ty_seen_ep:   u32            = 0;
var g_cg_ty_seen:      u32[>..<]      = [];
var g_cg_cs_fv_mark:   u32[>..<]      = [];
var g_cg_cs_glb_mark:  u32[>..<]      = [];
var g_cg_cs_ep:        u32            = 0;
var g_cg_cs_tmp_fvs:   u32[>..<]      = [];
var g_cg_cs_tmp_glbs:  u32[>..<]      = [];
var g_cg_cs_tmp_args:  u32[>..<]      = [];
var g_cg_cs_ce_head:   u32[>..<]      = [];
var g_cg_cs_ce_to:     u32[>..<]      = [];
var g_cg_cs_ce_via:    u32[>..<]      = [];
var g_cg_cs_ce_next:   u32[>..<]      = [];
var g_cg_cs_sp_fvs:    u32[>..<]      = [];
var g_cg_cs_sp_fv_n:   u32[>..<]      = [];
var g_cg_cs_fvh:       u32[>..<]      = [];
var g_cg_cs_fvt:       u32[>..<]      = [];
var g_cg_cs_sp_lidx:   i32[>..<]      = [];
var g_cg_cs_glb_bit:   i32[>..<]      = [];
var g_cg_cs_glb_vids:  u32[>..<]      = [];
var g_cg_cs_glb_words: i64            = 0;
var g_cg_cs_glb_bits:  u64[>..<]      = [];
var g_cg_cs_init_sp:   i32[>..<]      = [];
var g_cg_cs_init_bit:  i32[>..<]      = [];
var g_cg_cs_rev_head:  i32[>..<]      = [];
var g_cg_cs_rev_from:  i32[>..<]      = [];
var g_cg_cs_rev_next:  i32[>..<]      = [];
var g_cg_cs_wq:        i32[>..<]      = [];
var g_cg_cs_in_wq:     u8[>..<]       = [];
var g_cg_cs_qcnt_tbl:  CgStrSlot[>..] = [];
var g_cg_cs_qcnt_cnt:  i64            = 0;

fn cg_cs_glb_bit_of(vid: u32) -> i32 {
    let cur = g_cg_cs_glb_bit[vid as i64];
    if cur >= 0 { return cur; }
    let idx = g_cg_cs_glb_vids.len as i32;
    g_cg_cs_glb_vids.push(vid);
    g_cg_cs_glb_bit[vid as i64] = idx;
    return idx;
}

fn cg_cs_materialize_glbs() {
    g_cg_sinfo_glbs.clear();
    let words = g_cg_cs_glb_words;
    var li: i64 = 0;
    while li < g_cg_livespecs.len {
        let sp_id = g_cg_livespecs[li];
        let glb_off = g_cg_sinfo_glbs.len as u32;
        var has_fat = false;
        if words > 0 {
            let row = li * words;
            var w: i64 = 0;
            while w < words {
                var bits = g_cg_cs_glb_bits[row + w];
                let base = w * 64;
                while bits != 0 {
                    let tz = ctz(bits);
                    let d = g_cg_cs_glb_vids[base + tz];
                    g_cg_sinfo_glbs.push(d);
                    if !has_fat && cg_holds_fat_ref(g_tc_vars[d as i64].type_id) {
                        has_fat = true;
                    }
                    bits = bits & (bits - 1);
                }
                w += 1;
            }
        }
        g_cg_sinfo[sp_id as i64].glb_off = glb_off;
        g_cg_sinfo[sp_id as i64].glb_len = (g_cg_sinfo_glbs.len as u32) - glb_off;
        g_cg_sinfo[sp_id as i64].glb_has_fat = has_fat;
        li += 1;
    }
}

recursive fn cg_named_arrays_in(tid: u32, ep: u32, lengths_only: bool, out: u32[>..<]&) {
    if tid == NO_ID || tid >= g_ast_types.len { return; }
    while g_cg_ty_seen.len < g_ast_types.len { g_cg_ty_seen.push(0); }
    if g_cg_ty_seen[tid as i64] == ep { return; }
    g_cg_ty_seen[tid as i64] = ep;
    let t = g_ast_types[tid as i64];
    let k = t.kind;
    if k == TY_INT {
        if (t.flags & TYF_HAS_IX) != 0 {
            let arr = cg_ref_pool(tid);
            if arr != NO_ID { out.push(arr); }
        }
    } else if k == TY_REF {
        if !lengths_only {
            let p = cg_ref_pool(tid);
            if p != NO_ID { out.push(p); }
        }
        cg_named_arrays_in(t.sub, ep, lengths_only, out);
    } else if k == TY_SLICE || k == TY_ARRAY || k == TY_VARIANT {
        cg_named_arrays_in(t.sub, ep, lengths_only, out);
    } else if k == TY_STRUCT {
        let si_n = cg_si(tid);
        if si_n != NO_ID && si_n < g_tc_sinsts.len {
            let inst = g_tc_sinsts[si_n as i64];
            var i: u32 = 0;
            while i < inst.ftypes_len {
                cg_named_arrays_in(g_tc_type_ids[(inst.ftypes_off + i) as i64], ep, lengths_only, out);
                i += 1;
            }
        }
    } else if k == TY_ENUM {
        let ei_n = cg_ei_of(tid);
        if ei_n != NO_ID && ei_n < g_tc_einsts.len {
            let einst = g_tc_einsts[ei_n as i64];
            var vi: u32 = 0;
            while vi < einst.vft_len {
                let run = g_tc_vruns[(einst.vft_off + vi) as i64];
                var i: u32 = 0;
                while i < run.fields_len {
                    cg_named_arrays_in(g_tc_type_ids[(run.ftypes_off + i) as i64], ep, lengths_only, out);
                    i += 1;
                }
                vi += 1;
            }
        }
    }
}

fn cg_val_args_cover_callee(nid: u32, ci: TcCallInfo) -> bool {
    if ci.val_args_len == 0 { return false; }
    let n = g_ast_nodes[nid as i64];
    if n.a == NO_ID { return false; }
    let a0 = g_tc_call_args[ci.val_args_off as i64];
    if a0 == n.a { return true; }
    return g_ast_nodes[n.a as i64].kind == NK_DOT && a0 == g_ast_nodes[n.a as i64].a;
}

fn cg_cs_add_edge(sp: u32, callee: u32, via: u32) {
    if callee == NO_ID || callee == sp || callee >= g_cg_sinfo.len || !g_cg_sinfo[callee as i64].live { return; }
    var cur = g_cg_cs_ce_head[sp as i64];
    while cur != NO_ID {
        if g_cg_cs_ce_to[cur as i64] == callee && g_cg_cs_ce_via[cur as i64] == via { return; }
        cur = g_cg_cs_ce_next[cur as i64];
    }
    let idx = g_cg_cs_ce_to.len as u32;
    g_cg_cs_ce_to.push(callee);
    g_cg_cs_ce_via.push(via);
    g_cg_cs_ce_next.push(g_cg_cs_ce_head[sp as i64]);
    g_cg_cs_ce_head[sp as i64] = idx;
}

fn cg_cs_add_fv(sp: u32, vid: u32) {
    if vid == NO_ID || vid >= g_tc_vars.len { return; }
    let vd = g_tc_vars[vid as i64];
    if vd.owner_spec == sp || (vd.flags & VF_ISGLOBAL) != 0 { return; }
    if g_cg_cs_fv_mark[vid as i64] == g_cg_cs_ep { return; }
    g_cg_cs_fv_mark[vid as i64] = g_cg_cs_ep;
    g_cg_cs_tmp_fvs.push(vid);
}

fn cg_cs_add_glb(vid: u32) {
    if vid == NO_ID || vid >= g_tc_vars.len { return; }
    if g_cg_cs_glb_mark[vid as i64] == g_cg_cs_ep { return; }
    g_cg_cs_glb_mark[vid as i64] = g_cg_cs_ep;
    g_cg_cs_tmp_glbs.push(vid);
}

recursive fn cg_cs_walk_node(sp: u32, nid: u32, ty_ep: u32) {
    if nid == NO_ID || nid >= g_ast_nodes.len { return; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    let nt = tc_get_node_ty(nid);
    if nt != NO_ID {
        let gbase = g_cg_cs_tmp_args.len;
        cg_named_arrays_in(nt, ty_ep, true, g_cg_cs_tmp_args);
        var gi = gbase;
        while gi < g_cg_cs_tmp_args.len { cg_cs_add_glb(g_cg_cs_tmp_args[gi]); gi += 1; }
        g_cg_cs_tmp_args.pop_n(g_cg_cs_tmp_args.len - gbase);

        let ntk = g_ast_types[nt as i64].kind;
        if k != NK_IDENT && k != NK_DOT && k != NK_INDEX && k != NK_SLICEEXPR &&
           ntk != TY_VOID && ntk != TY_FN && ntk != TY_GENERIC && cg_needs_stack(nt) {
            g_cg_sinfo[sp as i64].needssp = true;
        }
    }

    let cbox, ebox = cg_task_box_of(nid);
    if cbox != NO_ID && ebox != NO_ID {
        var found_b = false;
        var bi: i64 = 0;
        while bi < g_cg_task_boxes.len {
            if g_cg_task_boxes[bi].child_sp == cbox && g_cg_task_boxes[bi].erased_sp == ebox {
                found_b = true;
                break;
            }
            bi += 1;
        }
        if !found_b {
            g_cg_task_boxes.push(CgTaskBox {
                child_sp:  cbox,
                erased_sp: ebox,
                cname:     cg_unique_s("k_task_box_new"),
            });
        }
    }

    let from_adt = cg_adt_from(nid);
    if from_adt != NO_ID && cg_needs_stack(from_adt) {
        g_cg_sinfo[sp as i64].needssp = true;
    }

    if k == NK_IDENT {
        let vid = g_tc_nsym[nid as i64];
        if vid != NO_ID && vid < g_tc_vars.len {
            let vd = g_tc_vars[vid as i64];
            if vd.type_id != NO_ID {
                let gb = g_cg_cs_tmp_args.len;
                cg_named_arrays_in(vd.type_id, ty_ep, true, g_cg_cs_tmp_args);
                var gi = gb;
                while gi < g_cg_cs_tmp_args.len { cg_cs_add_glb(g_cg_cs_tmp_args[gi]); gi += 1; }
                g_cg_cs_tmp_args.pop_n(g_cg_cs_tmp_args.len - gb);
            }
            cg_cs_add_fv(sp, vid);
            if (vd.flags & VF_ISGLOBAL) != 0 && vd.type_id != NO_ID &&
               (cg_is_bytes_t(vd.type_id) || cg_holds_fat_ref(vd.type_id)) {
                cg_cs_add_glb(vid);
            }
        }
        return;
    }
    if k == NK_ASCAST {
        let tt = bce_cast_totype(nid);
        if tt != NO_ID {
            let gb = g_cg_cs_tmp_args.len;
            cg_named_arrays_in(tt, ty_ep, true, g_cg_cs_tmp_args);
            var gi = gb;
            while gi < g_cg_cs_tmp_args.len { cg_cs_add_glb(g_cg_cs_tmp_args[gi]); gi += 1; }
            g_cg_cs_tmp_args.pop_n(g_cg_cs_tmp_args.len - gb);
        }
        cg_cs_walk_node(sp, n.a, ty_ep);
        return;
    }
    if k == NK_VARDECL {
        if (n.flags & NF_FLAG6) != 0 { return; }
        let dc = bce_vardecl_def_count(nid);
        var di: u32 = 0;
        while di < dc {
            let dv = bce_vardecl_def_at(nid, di);
            if dv != NO_ID && dv < g_tc_vars.len {
                let dty = g_tc_vars[dv as i64].type_id;
                if dty != NO_ID {
                    let gb = g_cg_cs_tmp_args.len;
                    cg_named_arrays_in(dty, ty_ep, true, g_cg_cs_tmp_args);
                    var gi = gb;
                    while gi < g_cg_cs_tmp_args.len { cg_cs_add_glb(g_cg_cs_tmp_args[gi]); gi += 1; }
                    g_cg_cs_tmp_args.pop_n(g_cg_cs_tmp_args.len - gb);
                    let dk = g_ast_types[dty as i64].kind;
                    if dk != TY_VOID && dk != TY_FN && dk != TY_GENERIC && cg_needs_stack(dty) {
                        g_cg_sinfo[sp as i64].needssp = true;
                    }
                }
            }
            di += 1;
        }
        let vd = g_ast_vardecls[n.b as i64];
        var ii: u32 = 0;
        while ii < vd.inits_len {
            cg_cs_walk_node(sp, g_ast_node_ids[(vd.inits_off + ii) as i64], ty_ep);
            ii += 1;
        }
        return;
    }
    if k == NK_ARRAYLIT {
        if nt != NO_ID && g_ast_types[nt as i64].kind == TY_SLICE {
            let sub = g_ast_types[nt as i64].sub;
            if cg_is_fix(sub) {
                let cnt = cg_lit_count(nid);
                let esz = cg_fixed_size(sub);
                if cnt > CG_NATIVE_VALUE_LIMIT / (if esz > 1 { esz } else { 1 }) {
                    g_cg_sinfo[sp as i64].needssp = true;
                }
            } else if cg_needs_stack(sub) {
                g_cg_sinfo[sp as i64].needssp = true;
            }
        }
        if (n.flags & NF_FLAG1) != 0 {
            cg_cs_walk_node(sp, n.c, ty_ep);
        } else if (n.flags & NF_FLAG0) != 0 {
            cg_cs_walk_node(sp, n.a, ty_ep);
            cg_cs_walk_node(sp, n.b, ty_ep);
        } else {
            var i: u32 = 0;
            while i < n.b { cg_cs_walk_node(sp, g_ast_node_ids[(n.a + i) as i64], ty_ep); i += 1; }
        }
        return;
    }
    if k == NK_MATCHEXPR {
        cg_cs_walk_node(sp, n.a, ty_ep);
        var i: u32 = 0;
        while i < n.c {
            let aidx = (n.b + i) as i64;
            let bv = if aidx < g_tc_arm_binder.len { g_tc_arm_binder[aidx] } else { NO_ID };
            if bv != NO_ID && bv < g_tc_vars.len && g_tc_vars[bv as i64].type_id != NO_ID {
                let bty = g_tc_vars[bv as i64].type_id;
                let gb = g_cg_cs_tmp_args.len;
                cg_named_arrays_in(bty, ty_ep, true, g_cg_cs_tmp_args);
                var gi = gb;
                while gi < g_cg_cs_tmp_args.len { cg_cs_add_glb(g_cg_cs_tmp_args[gi]); gi += 1; }
                g_cg_cs_tmp_args.pop_n(g_cg_cs_tmp_args.len - gb);
                if cg_needs_stack(bty) { g_cg_sinfo[sp as i64].needssp = true; }
            }
            cg_cs_walk_node(sp, g_ast_arms[aidx].body, ty_ep);
            i += 1;
        }
        return;
    }
    if k == NK_CALL {
        let bi = g_tc_nbi[nid as i64];
        let has_ci = bce_has_cinfo(nid);
        let csym = if has_ci { g_tc_calls[g_tc_naux[nid as i64] as i64].spec_id } else { g_tc_nsym[nid as i64] };
        if has_ci {
            let ci = g_tc_calls[g_tc_naux[nid as i64] as i64];
            let via = if ci.fvremap_len > 0 { nid } else { NO_ID };
            if (ci.flags & (CF_TASK_CANCEL | CF_CALLABLE_CALL)) != 0 {
                g_cg_sinfo[sp as i64].needssp = true;
                g_cg_sinfo[sp as i64].readsalltops = true;
            }
            if (ci.flags & CF_CALLABLE_CONV) != 0 && ci.callable_target != NO_ID && ci.rettypes_len > 0 {
                cg_add_callable_target(cg_mangle(g_tc_type_ids[ci.rettypes_off as i64]), ci.callable_target);
            }
            var ri: u32 = 0;
            while ri < ci.rettypes_len {
                let rt = g_tc_type_ids[(ci.rettypes_off + ri) as i64];
                if rt != NO_ID {
                    let gb = g_cg_cs_tmp_args.len;
                    cg_named_arrays_in(rt, ty_ep, true, g_cg_cs_tmp_args);
                    var gi = gb;
                    while gi < g_cg_cs_tmp_args.len { cg_cs_add_glb(g_cg_cs_tmp_args[gi]); gi += 1; }
                    g_cg_cs_tmp_args.pop_n(g_cg_cs_tmp_args.len - gb);
                    if cg_needs_stack(rt) { g_cg_sinfo[sp as i64].needssp = true; }
                }
                ri += 1;
            }
            var pi: u32 = 0;
            while pi < ci.fv_params_len {
                let pv = g_tc_var_ids[(ci.fv_params_off + pi) as i64];
                if pv != NO_ID && g_tc_vars[pv as i64].type_id != NO_ID {
                    let gb = g_cg_cs_tmp_args.len;
                    cg_named_arrays_in(g_tc_vars[pv as i64].type_id, ty_ep, true, g_cg_cs_tmp_args);
                    var gi = gb;
                    while gi < g_cg_cs_tmp_args.len { cg_cs_add_glb(g_cg_cs_tmp_args[gi]); gi += 1; }
                    g_cg_cs_tmp_args.pop_n(g_cg_cs_tmp_args.len - gb);
                    if cg_needs_stack(g_tc_vars[pv as i64].type_id) { g_cg_sinfo[sp as i64].needssp = true; }
                }
                pi += 1;
            }
            if bi == B_NONE && csym != NO_ID { cg_cs_add_edge(sp, csym, via); }
            var di: u32 = 0;
            while di < ci.dispatch_len {
                cg_cs_add_edge(sp, g_tc_spec_ids[(ci.dispatch_off + di) as i64], via);
                di += 1;
            }
            var ti: u32 = 0;
            while ti < ci.scope_tasks_len {
                cg_cs_add_edge(sp, g_tc_spec_ids[(ci.scope_tasks_off + ti) as i64], via);
                ti += 1;
            }
            var fi: u32 = 0;
            while fi < ci.fmtspecs_len {
                cg_cs_add_edge(sp, g_tc_spec_ids[(ci.fmtspecs_off + fi) as i64], via);
                fi += 1;
            }
            if ci.dispatch_len > 0 && ci.dispatch_arg >= 0 {
                let d0 = g_tc_spec_ids[ci.dispatch_off as i64];
                let pos = ci.dispatch_arg as u32;
                let ab = g_cg_cs_tmp_args.len;
                cg_call_arg_nodes(nid, g_tc_specs[d0 as i64].params_len, g_cg_cs_tmp_args);
                if pos < g_cg_cs_tmp_args.len - ab {
                    let an_p = g_cg_cs_tmp_args[ab + pos];
                    var sty = tc_get_node_ty(an_p);
                    if sty != NO_ID && g_ast_types[sty as i64].kind == TY_REF { sty = g_ast_types[sty as i64].sub; }
                    if sty != NO_ID && g_ast_types[sty as i64].kind == TY_ENUM &&
                       (g_ast_types[sty as i64].flags & TYF_VARMODE) != 0 {
                        var dj: u32 = 0;
                        while dj < ci.dispatch_len {
                            let dsp = g_tc_specs[g_tc_spec_ids[(ci.dispatch_off + dj) as i64] as i64];
                            if pos < dsp.argtypes_len &&
                               g_ast_types[g_tc_type_ids[(dsp.argtypes_off + pos) as i64] as i64].kind != TY_REF {
                                g_cg_sinfo[sp as i64].needssp = true;
                            }
                            dj += 1;
                        }
                    }
                }
                g_cg_cs_tmp_args.pop_n(g_cg_cs_tmp_args.len - ab);
            }
        } else if bi == B_NONE && csym != NO_ID {
            cg_cs_add_edge(sp, csym, NO_ID);
        }
        if csym != NO_ID && csym < g_tc_specs.len {
            let csf = g_ast_fns[g_tc_specs[csym as i64].fn_id as i64];
            if (csf.flags & FNF_EXTERN) != 0 && (csf.flags2 & FNF2_READS_ALL_TOPS) != 0 {
                g_cg_sinfo[sp as i64].readsalltops = true;
            }
        }
        if bi == B_PRINT || bi == B_STR || bi == B_THREAD_SPAWN || bi == B_THREAD_SPAWN_CONTAINED {
            g_cg_sinfo[sp as i64].needssp = true;
        }
        if bi == B_TO_BYTES {
            let has_r_tb = n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_DOT && g_ast_nodes[n.a as i64].a != NO_ID;
            if g_ast_calls[n.b as i64].args_len + (if has_r_tb { 1 } else { 0 }) == 1 {
                g_cg_sinfo[sp as i64].needssp = true;
            }
        }
        if bi == B_FORMAT {
            let ab = g_cg_cs_tmp_args.len;
            bce_call_push_argnodes(nid, g_cg_cs_tmp_args);
            let cnt = g_cg_cs_tmp_args.len - ab;
            if cnt > 0 {
                var rty = tc_get_node_ty(g_cg_cs_tmp_args[ab]);
                if rty != NO_ID && g_ast_types[rty as i64].kind == TY_REF { rty = g_ast_types[rty as i64].sub; }
                if rty != NO_ID && g_ast_types[rty as i64].kind == TY_ARRAY &&
                   g_ast_types[rty as i64].akind == AK_LIMITED {
                    var ai: i64 = 1;
                    while ai < cnt {
                        let an = g_cg_cs_tmp_args[ab + ai];
                        if !cg_simple_text(nid, an, tc_get_node_ty(an)) {
                            g_cg_sinfo[sp as i64].needssp = true;
                        }
                        ai += 1;
                    }
                }
            }
            g_cg_cs_tmp_args.pop_n(cnt);
        }
        // Walk children
        let cd = g_ast_calls[n.b as i64];
        if has_ci {
            let ci = g_tc_calls[g_tc_naux[nid as i64] as i64];
            if !cg_val_args_cover_callee(nid, ci) {
                if n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_DOT {
                    cg_cs_walk_node(sp, g_ast_nodes[n.a as i64].a, ty_ep);
                } else {
                    cg_cs_walk_node(sp, n.a, ty_ep);
                }
            }
            if ci.val_args_len > 0 {
                var vi: u32 = 0;
                while vi < ci.val_args_len {
                    cg_cs_walk_node(sp, g_tc_call_args[(ci.val_args_off + vi) as i64], ty_ep);
                    vi += 1;
                }
            } else {
                var ai: u32 = 0;
                while ai < cd.args_len {
                    cg_cs_walk_node(sp, g_ast_node_ids[(cd.args_off + ai) as i64], ty_ep);
                    ai += 1;
                }
            }
            if ci.fv_body != NO_ID { cg_cs_walk_node(sp, ci.fv_body, ty_ep); }
            let di_node_ci = bce_call_defaultinit(nid);
            if di_node_ci != NO_ID { cg_cs_walk_node(sp, di_node_ci, ty_ep); }
        } else {
            if n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_DOT {
                cg_cs_walk_node(sp, g_ast_nodes[n.a as i64].a, ty_ep);
            } else {
                cg_cs_walk_node(sp, n.a, ty_ep);
            }
            var ai: u32 = 0;
            while ai < cd.args_len {
                cg_cs_walk_node(sp, g_ast_node_ids[(cd.args_off + ai) as i64], ty_ep);
                ai += 1;
            }
            let di_node = bce_call_defaultinit(nid);
            if di_node != NO_ID { cg_cs_walk_node(sp, di_node, ty_ep); }
        }
        return;
    }
    if k == NK_BLOCK {
        var i: u32 = 0;
        while i < n.b { cg_cs_walk_node(sp, g_ast_node_ids[(n.a + i) as i64], ty_ep); i += 1; }
        cg_cs_walk_node(sp, n.c, ty_ep);
        return;
    }
    if k == NK_IFEXPR || k == NK_SLICEEXPR {
        cg_cs_walk_node(sp, n.a, ty_ep);
        cg_cs_walk_node(sp, n.b, ty_ep);
        cg_cs_walk_node(sp, n.c, ty_ep);
        return;
    }
    if k == NK_ASSIGN {
        let lt = tc_get_node_ty(n.a);
        let rt = tc_get_node_ty(n.b);
        if (lt != NO_ID && cg_needs_stack(lt)) || (rt != NO_ID && cg_needs_stack(rt)) {
            g_cg_sinfo[sp as i64].needssp = true;
        }
        cg_cs_walk_node(sp, n.a, ty_ep);
        cg_cs_walk_node(sp, n.b, ty_ep);
        return;
    }
    if k == NK_WHILE || k == NK_BINARY || k == NK_INDEX || k == NK_RANGEEXPR {
        cg_cs_walk_node(sp, n.a, ty_ep);
        cg_cs_walk_node(sp, n.b, ty_ep);
        return;
    }
    if k == NK_LOOPEXPR || k == NK_EARLYBLOCK || k == NK_DEFER || k == NK_UNARY || k == NK_DOT ||
       k == NK_INCDEC || k == NK_BREAK {
        cg_cs_walk_node(sp, n.a, ty_ep);
        return;
    }
    if k == NK_INLINEBLOCK {
        cg_cs_walk_node(sp, n.c, ty_ep);
        return;
    }
    if k == NK_FORLOOP {
        let fd = g_ast_fors[n.b as i64];
        let vdef = g_tc_nsym[nid as i64];
        if vdef != NO_ID && g_tc_vars[vdef as i64].type_id != NO_ID {
            if (n.flags & NF_FLAG0) == 0 && cg_needs_stack(g_tc_vars[vdef as i64].type_id) {
                g_cg_sinfo[sp as i64].needssp = true;
            }
            let gb = g_cg_cs_tmp_args.len;
            cg_named_arrays_in(g_tc_vars[vdef as i64].type_id, ty_ep, true, g_cg_cs_tmp_args);
            var gi = gb;
            while gi < g_cg_cs_tmp_args.len { cg_cs_add_glb(g_cg_cs_tmp_args[gi]); gi += 1; }
            g_cg_cs_tmp_args.pop_n(g_cg_cs_tmp_args.len - gb);
        }
        let idef = if n.b < g_tc_for_idx.len { g_tc_for_idx[n.b as i64] } else { NO_ID };
        if idef != NO_ID && g_tc_vars[idef as i64].type_id != NO_ID {
            let gb = g_cg_cs_tmp_args.len;
            cg_named_arrays_in(g_tc_vars[idef as i64].type_id, ty_ep, true, g_cg_cs_tmp_args);
            var gi = gb;
            while gi < g_cg_cs_tmp_args.len { cg_cs_add_glb(g_cg_cs_tmp_args[gi]); gi += 1; }
            g_cg_cs_tmp_args.pop_n(g_cg_cs_tmp_args.len - gb);
        }
        cg_cs_walk_node(sp, fd.iter, ty_ep);
        cg_cs_walk_node(sp, fd.body, ty_ep);
        return;
    }
    if k == NK_RETURN {
        var i: u32 = 0;
        while i < n.b { cg_cs_walk_node(sp, g_ast_node_ids[(n.a + i) as i64], ty_ep); i += 1; }
        return;
    }
    if k == NK_STRUCTLIT {
        let sl = g_ast_slits[n.b as i64];
        cg_cs_walk_node(sp, sl.spread, ty_ep);
        var i: u32 = 0;
        while i < sl.inits_len { cg_cs_walk_node(sp, g_ast_inits[(sl.inits_off + i) as i64].val, ty_ep); i += 1; }
    }
}

fn cg_collect_specs() {
    cg_ensure_spec_tables();
    cg_ensure_var_tables();
    g_cg_livespecs.clear();
    g_cg_cs_qcnt_tbl.clear();
    g_cg_cs_qcnt_cnt = 0;

    g_cg_cs_sp_lidx.clear();
    var si: i64 = 0;
    while si < g_tc_specs.len {
        let sp = g_tc_specs[si];
        if (sp.flags & SPF_LIVE) != 0 && sp.body != NO_ID && (g_ast_fns[sp.fn_id as i64].flags & FNF_SPEC) == 0 {
            g_cg_cs_sp_lidx.push(g_cg_livespecs.len as i32);
            g_cg_livespecs.push(si as u32);
            g_cg_sinfo[si].live = true;
            let qn = cg_str_from_ast(g_ast_fns[sp.fn_id as i64].qname);
            let ok, cur = cg_smap_get_str(g_cg_cs_qcnt_tbl[..], qn);
            let _ = cg_smap_put(g_cg_cs_qcnt_tbl, g_cg_cs_qcnt_cnt, qn, if ok { cur + 1 } else { 1 });
        } else {
            g_cg_cs_sp_lidx.push(-1);
        }
        si += 1;
    }

    let main_fn = cg_main_fn();
    var li: i64 = 0;
    while li < g_cg_livespecs.len {
        let sp_id = g_cg_livespecs[li];
        let sp = g_tc_specs[sp_id as i64];
        let sf = g_ast_fns[sp.fn_id as i64];
        var base = cg_sanitize_ns_ast(sf.ns, sf.name);
        let ok_q, qcnt = cg_smap_get(g_cg_cs_qcnt_tbl[..], ast_str(sf.qname));
        if ok_q && qcnt > 1 { base = cg_cat_str_s_i(base, "_", sp.id); }
        g_cg_sinfo[sp_id as i64].cname = cg_unique(base);

        // Long-distance return targets (`sp->needs`)
        var has_rf = false;
        var ni: i64 = 0;
        while ni < g_tc_needs.len {
            let nd = g_tc_needs[ni];
            if nd.spec_id == sp_id {
                has_rf = true;
                if g_cg_fromid[nd.target_spec as i64] == 0 {
                    g_cg_from_next += 1;
                    g_cg_fromid[nd.target_spec as i64] = g_cg_from_next;
                }
            }
            ni += 1;
        }
        g_cg_sinfo[sp_id as i64].hasrf = has_rf;
        g_cg_sinfo[sp_id as i64].located = cg_is_stdlib_file(sf.fileidx) &&
                                           (sf.flags & FNF_EXPORT) == 0 && sp.fn_id != main_fn;
        var cret: i32 = -1;
        var ri:   u32 = 0;
        while ri < sp.rets_len {
            let rt = g_tc_type_ids[(sp.rets_off + ri) as i64];
            if cret < 0 && cg_is_fix(rt) && !cg_ptr_abi(rt) && !cg_needs_result_location(rt) {
                cret = ri as i32;
            }
            ri += 1;
        }
        g_cg_sinfo[sp_id as i64].cret = cret;
        li += 1;
    }

    // Prepare call edges, freevar lists, and dense global bitset tables
    g_cg_cs_ce_head.clear();
    g_cg_cs_ce_to.clear();
    g_cg_cs_ce_via.clear();
    g_cg_cs_ce_next.clear();
    g_cg_cs_fvh.clear();
    g_cg_cs_fvt.clear();
    g_cg_cs_sp_fvs.clear();
    g_cg_cs_sp_fv_n.clear();
    g_cg_cs_glb_bit.clear();
    g_cg_cs_glb_vids.clear();
    g_cg_cs_init_sp.clear();
    g_cg_cs_init_bit.clear();
    si = 0;
    while si < g_tc_specs.len {
        g_cg_cs_ce_head.push(NO_ID);
        g_cg_cs_fvh.push(NO_ID);
        g_cg_cs_fvt.push(NO_ID);
        si += 1;
    }
    var vi: i64 = 0;
    while vi < g_tc_vars.len { g_cg_cs_glb_bit.push(-1); vi += 1; }
    while g_cg_cs_fv_mark.len < g_tc_vars.len { g_cg_cs_fv_mark.push(0); }
    while g_cg_cs_glb_mark.len < g_tc_vars.len { g_cg_cs_glb_mark.push(0); }

    var any_fv = false;
    li = 0;
    while li < g_cg_livespecs.len {
        let sp_id = g_cg_livespecs[li];
        let sp = g_tc_specs[sp_id as i64];
        let sf = g_ast_fns[sp.fn_id as i64];
        if sp.task_cleanup != NO_ID { cg_cs_add_edge(sp_id, sp.task_cleanup, NO_ID); }
        if (sf.flags2 & FNF2_TASK_ERASED) != 0 {
            g_cg_sinfo[sp_id as i64].needssp = true;
            g_cg_sinfo[sp_id as i64].located = true;
            g_cg_sinfo[sp_id as i64].readsalltops = true;
        }
        if sf.task_comb != 0 && sp.fn_id < g_tc_fn_comb_len.len {
            let coff = g_tc_fn_comb_off[sp.fn_id as i64];
            let clen = g_tc_fn_comb_len[sp.fn_id as i64];
            var ci: u32 = 0;
            while ci < clen { cg_cs_add_edge(sp_id, g_tc_comb_kids[(coff + ci) as i64], NO_ID); ci += 1; }
        }
        if (sf.flags2 & FNF2_TASK_JOIN) != 0 && sp.argtypes_len > 0 &&
           cg_initial_has_erased_task(g_tc_type_ids[sp.argtypes_off as i64]) {
            g_cg_sinfo[sp_id as i64].needssp = true;
            g_cg_sinfo[sp_id as i64].located = true;
        }
        var pi: u32 = 0;
        while pi < sp.argtypes_len {
            if cg_needs_stack(g_tc_type_ids[(sp.argtypes_off + pi) as i64]) {
                g_cg_sinfo[sp_id as i64].needssp = true;
            }
            pi += 1;
        }
        var ri: u32 = 0;
        while ri < sp.rets_len {
            if cg_needs_stack(g_tc_type_ids[(sp.rets_off + ri) as i64]) {
                g_cg_sinfo[sp_id as i64].needssp = true;
            }
            ri += 1;
        }

        g_cg_cs_ep += 1;
        g_cg_ty_seen_ep += 1;
        g_cg_cs_tmp_fvs.clear();
        g_cg_cs_tmp_glbs.clear();
        cg_cs_walk_node(sp_id, sp.body, g_cg_ty_seen_ep);

        // Append freevars in discovery order, tracking tail for O(1) append during propagation
        var k: i64 = 0;
        while k < g_cg_cs_tmp_fvs.len {
            let idx = g_cg_cs_sp_fvs.len as u32;
            g_cg_cs_sp_fvs.push(g_cg_cs_tmp_fvs[k]);
            g_cg_cs_sp_fv_n.push(NO_ID);
            if g_cg_cs_fvh[sp_id as i64] == NO_ID { g_cg_cs_fvh[sp_id as i64] = idx; }
            else { g_cg_cs_sp_fv_n[g_cg_cs_fvt[sp_id as i64] as i64] = idx; }
            g_cg_cs_fvt[sp_id as i64] = idx;
            any_fv = true;
            k += 1;
        }
        k = 0;
        while k < g_cg_cs_tmp_glbs.len {
            let b = cg_cs_glb_bit_of(g_cg_cs_tmp_glbs[k]);
            g_cg_cs_init_sp.push(li as i32);
            g_cg_cs_init_bit.push(b);
            k += 1;
        }
        li += 1;
    }

    // Pre-register every global root var so cg_find_known_root_params can reuse the same bitset width
    vi = 0;
    while vi < g_tc_vars.len {
        let vd = g_tc_vars[vi];
        if (vd.flags & VF_ISGLOBAL) != 0 && vd.type_id != NO_ID && cg_is_root(vd.type_id) {
            let _ = cg_cs_glb_bit_of(vi as u32);
        }
        vi += 1;
    }

    let nlive = g_cg_livespecs.len;
    let words = (g_cg_cs_glb_vids.len + 63) / 64;
    g_cg_cs_glb_words = words;
    g_cg_cs_glb_bits.clear();
    if words > 0 {
        let total_words = nlive * words;
        var wi: i64 = 0;
        while wi < total_words { g_cg_cs_glb_bits.push(0); wi += 1; }
        var ii: i64 = 0;
        while ii < g_cg_cs_init_sp.len {
            let lidx = g_cg_cs_init_sp[ii] as i64;
            let b = g_cg_cs_init_bit[ii] as i64;
            let slot = lidx * words + (b >> 6);
            g_cg_cs_glb_bits[slot] = g_cg_cs_glb_bits[slot] | ((1 as u64) << ((b & 63) as u64));
            ii += 1;
        }
    }

    // Build reverse call edges (callee_li -> caller_li) and run worklist fixed point for globals + flags
    g_cg_cs_rev_head.clear();
    g_cg_cs_rev_from.clear();
    g_cg_cs_rev_next.clear();
    g_cg_cs_wq.clear();
    g_cg_cs_in_wq.clear();
    li = 0;
    while li < nlive {
        g_cg_cs_rev_head.push(-1);
        g_cg_cs_in_wq.push(1);
        g_cg_cs_wq.push(li as i32);
        li += 1;
    }
    li = 0;
    while li < nlive {
        let sp_id = g_cg_livespecs[li];
        var edge = g_cg_cs_ce_head[sp_id as i64];
        while edge != NO_ID {
            let callee = g_cg_cs_ce_to[edge as i64];
            let eli = g_cg_cs_sp_lidx[callee as i64];
            if eli >= 0 {
                let ridx = g_cg_cs_rev_from.len as i32;
                g_cg_cs_rev_from.push(li as i32);
                g_cg_cs_rev_next.push(g_cg_cs_rev_head[eli as i64]);
                g_cg_cs_rev_head[eli as i64] = ridx;
            }
            edge = g_cg_cs_ce_next[edge as i64];
        }
        li += 1;
    }

    var wq_head: i64 = 0;
    while wq_head < g_cg_cs_wq.len {
        let eli = g_cg_cs_wq[wq_head] as i64;
        wq_head += 1;
        g_cg_cs_in_wq[eli] = 0;
        let esp = g_cg_livespecs[eli];
        let e_needssp = g_cg_sinfo[esp as i64].needssp;
        let e_readsall = g_cg_sinfo[esp as i64].readsalltops;
        let e_row = eli * words;
        var re = g_cg_cs_rev_head[eli];
        while re >= 0 {
            let cli = g_cg_cs_rev_from[re as i64] as i64;
            let csp = g_cg_livespecs[cli];
            var c_chg = false;
            if words > 0 {
                let c_row = cli * words;
                var w: i64 = 0;
                while w < words {
                    let old_w = g_cg_cs_glb_bits[c_row + w];
                    let new_w = old_w | g_cg_cs_glb_bits[e_row + w];
                    if new_w != old_w {
                        g_cg_cs_glb_bits[c_row + w] = new_w;
                        c_chg = true;
                    }
                    w += 1;
                }
            }
            if e_needssp && !g_cg_sinfo[csp as i64].needssp {
                g_cg_sinfo[csp as i64].needssp = true;
                c_chg = true;
            }
            if e_readsall && !g_cg_sinfo[csp as i64].readsalltops {
                g_cg_sinfo[csp as i64].readsalltops = true;
                c_chg = true;
            }
            if c_chg && g_cg_cs_in_wq[cli] == 0 {
                g_cg_cs_in_wq[cli] = 1;
                g_cg_cs_wq.push(cli as i32);
            }
            re = g_cg_cs_rev_next[re as i64];
        }
    }

    // Propagate freevars in original deterministic insertion order (only if any closure captures exist)
    if any_fv {
        var changed = true;
        while changed {
            changed = false;
            li = 0;
            while li < nlive {
                let sp_id = g_cg_livespecs[li];
                var edge = g_cg_cs_ce_head[sp_id as i64];
                while edge != NO_ID {
                    let callee = g_cg_cs_ce_to[edge as i64];
                    var fn_cur = g_cg_cs_fvh[callee as i64];
                    if fn_cur != NO_ID {
                        let via = g_cg_cs_ce_via[edge as i64];
                        while fn_cur != NO_ID {
                            let fv0 = g_cg_cs_sp_fvs[fn_cur as i64];
                            let fv = if via != NO_ID { cg_free_var_arg(via, fv0) } else { fv0 };
                            if fv != NO_ID && g_tc_vars[fv as i64].owner_spec != sp_id {
                                var dup = false;
                                var chk = g_cg_cs_fvh[sp_id as i64];
                                while chk != NO_ID {
                                    if g_cg_cs_sp_fvs[chk as i64] == fv { dup = true; break; }
                                    chk = g_cg_cs_sp_fv_n[chk as i64];
                                }
                                if !dup {
                                    let idx = g_cg_cs_sp_fvs.len as u32;
                                    g_cg_cs_sp_fvs.push(fv);
                                    g_cg_cs_sp_fv_n.push(NO_ID);
                                    if g_cg_cs_fvh[sp_id as i64] == NO_ID { g_cg_cs_fvh[sp_id as i64] = idx; }
                                    else { g_cg_cs_sp_fv_n[g_cg_cs_fvt[sp_id as i64] as i64] = idx; }
                                    g_cg_cs_fvt[sp_id as i64] = idx;
                                    changed = true;
                                }
                            }
                            fn_cur = g_cg_cs_sp_fv_n[fn_cur as i64];
                        }
                    }
                    edge = g_cg_cs_ce_next[edge as i64];
                }
                li += 1;
            }
        }
    }

    // Materialize contiguous slices in g_cg_sinfo_fvs and g_cg_sinfo_glbs
    g_cg_sinfo_fvs.clear();
    li = 0;
    while li < nlive {
        let sp_id = g_cg_livespecs[li];
        let fv_off = g_cg_sinfo_fvs.len as u32;
        var cur = g_cg_cs_fvh[sp_id as i64];
        while cur != NO_ID {
            let fv = g_cg_cs_sp_fvs[cur as i64];
            g_cg_sinfo_fvs.push(fv);
            g_cg_captured[fv as i64] = 1;
            cur = g_cg_cs_sp_fv_n[cur as i64];
        }
        g_cg_sinfo[sp_id as i64].fv_off = fv_off;
        g_cg_sinfo[sp_id as i64].fv_len = (g_cg_sinfo_fvs.len as u32) - fv_off;
        li += 1;
    }
    cg_cs_materialize_glbs();
}

// ============================================================================
// Known & Split Root Parameters (`FindKnownRootParams`, `FindSplitRootParams`)
// ============================================================================

var g_cg_kr_owner: u32[>..<] = [];
var g_cg_kr_unk:   u8[>..<]  = [];
var g_cg_kr_admit: u8[>..<]  = [];
var g_cg_kr_bv:    u32[>..<] = [];
var g_cg_kr_ba:    u32[>..<] = [];
var g_cg_kr_ef:    u32[>..<] = [];
var g_cg_kr_et:    u32[>..<] = [];
var g_cg_kr_args:  u32[>..<] = [];

fn cg_is_nonopt_root_ref(vid: u32) -> bool {
    if vid == NO_ID || vid >= g_tc_vars.len { return false; }
    let tid = g_tc_vars[vid as i64].type_id;
    if tid == NO_ID { return false; }
    let t = g_ast_types[tid as i64];
    return t.kind == TY_REF && (t.flags & TYF_OPTIONAL) == 0 && cg_is_root(t.sub);
}

fn cg_kr_admit(vid: u32) -> bool {
    if !cg_is_nonopt_root_ref(vid) { return false; }
    g_cg_kr_admit[vid as i64] = 1;
    let vd = g_tc_vars[vid as i64];
    if (vd.flags & (VF_ISVAR | VF_ISGLOBAL | VF_CAPTURED)) != 0 || g_cg_captured[vid as i64] != 0 {
        g_cg_kr_unk[vid as i64] = 1;
    }
    return true;
}

fn cg_kr_opaque(sp: u32) {
    if sp == NO_ID || sp >= g_tc_specs.len { return; }
    let spec = g_tc_specs[sp as i64];
    var i: u32 = 0;
    while i < spec.params_len {
        let p = g_tc_var_ids[(spec.params_off + i) as i64];
        if cg_kr_admit(p) { g_cg_kr_unk[p as i64] = 1; }
        i += 1;
    }
}

recursive fn cg_kr_walk(nid: u32, caller: u32) {
    if nid == NO_ID || nid >= g_ast_nodes.len { return; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if (k == NK_VARDECL || k == NK_BLOCK) && (n.flags & NF_FLAG6) != 0 { return; }
    if k == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        let dc = bce_vardecl_def_count(nid);
        var i: u32 = 0;
        while i < dc {
            let dv = bce_vardecl_def_at(nid, i);
            let ini = if dc == vd.inits_len { g_ast_node_ids[(vd.inits_off + i) as i64] } else { NO_ID };
            if cg_kr_admit(dv) { g_cg_kr_bv.push(dv); g_cg_kr_ba.push(ini); }
            i += 1;
        }
        i = 0;
        while i < vd.inits_len { cg_kr_walk(g_ast_node_ids[(vd.inits_off + i) as i64], caller); i += 1; }
        return;
    }
    if k == NK_CALL {
        let bi = g_tc_nbi[nid as i64];
        let csym = g_tc_nsym[nid as i64];
        let has_ci = bce_has_cinfo(nid);
        let dlen = if has_ci { g_tc_calls[g_tc_naux[nid as i64] as i64].dispatch_len } else { 0 };
        if csym != NO_ID && csym < g_tc_specs.len {
            if caller != NO_ID && csym != caller && g_cg_sinfo[csym as i64].live {
                g_cg_kr_ef.push(caller);
                g_cg_kr_et.push(csym);
            }
            if bi == B_NONE && dlen == 0 {
                let cspec = g_tc_specs[csym as i64];
                let ab = g_cg_kr_args.len;
                cg_call_arg_nodes(nid, cspec.params_len, g_cg_kr_args);
                var i: u32 = 0;
                while i < cspec.params_len {
                    let p = g_tc_var_ids[(cspec.params_off + i) as i64];
                    let a = g_cg_kr_args[ab + i];
                    if cg_kr_admit(p) { g_cg_kr_bv.push(p); g_cg_kr_ba.push(a); }
                    i += 1;
                }
                g_cg_kr_args.pop_n(g_cg_kr_args.len - ab);
            } else {
                cg_kr_opaque(csym);
            }
        }
        let cd = g_ast_calls[n.b as i64];
        if has_ci {
            let ci = g_tc_calls[g_tc_naux[nid as i64] as i64];
            var i: u32 = 0;
            while i < ci.dispatch_len {
                let d = g_tc_spec_ids[(ci.dispatch_off + i) as i64];
                if d != NO_ID && d < g_cg_sinfo.len {
                    if caller != NO_ID && d != caller && g_cg_sinfo[d as i64].live { g_cg_kr_ef.push(caller); g_cg_kr_et.push(d); }
                    cg_kr_opaque(d);
                }
                i += 1;
            }
            i = 0;
            while i < ci.scope_tasks_len {
                let ts = g_tc_spec_ids[(ci.scope_tasks_off + i) as i64];
                if ts != NO_ID && ts < g_cg_sinfo.len {
                    if caller != NO_ID && ts != caller && g_cg_sinfo[ts as i64].live { g_cg_kr_ef.push(caller); g_cg_kr_et.push(ts); }
                    cg_kr_opaque(ts);
                }
                i += 1;
            }
            i = 0;
            while i < ci.fmtspecs_len {
                let fs = g_tc_spec_ids[(ci.fmtspecs_off + i) as i64];
                if fs != NO_ID && fs < g_cg_sinfo.len {
                    if caller != NO_ID && fs != caller && g_cg_sinfo[fs as i64].live { g_cg_kr_ef.push(caller); g_cg_kr_et.push(fs); }
                    cg_kr_opaque(fs);
                }
                i += 1;
            }
            i = 0;
            while i < ci.fv_params_len {
                let pv = g_tc_var_ids[(ci.fv_params_off + i) as i64];
                let a = if i < cd.args_len { g_ast_node_ids[(cd.args_off + i) as i64] } else { NO_ID };
                if cg_kr_admit(pv) { g_cg_kr_bv.push(pv); g_cg_kr_ba.push(a); }
                i += 1;
            }
            if ci.val_args_len > 0 {
                i = 0;
                while i < ci.val_args_len { cg_kr_walk(g_tc_call_args[(ci.val_args_off + i) as i64], caller); i += 1; }
            } else {
                i = 0;
                while i < cd.args_len { cg_kr_walk(g_ast_node_ids[(cd.args_off + i) as i64], caller); i += 1; }
            }
            if ci.fv_body != NO_ID { cg_kr_walk(ci.fv_body, caller); }
            if !cg_val_args_cover_callee(nid, ci) {
                if n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_DOT {
                    cg_kr_walk(g_ast_nodes[n.a as i64].a, caller);
                } else {
                    cg_kr_walk(n.a, caller);
                }
            }
        } else {
            var i: u32 = 0;
            while i < cd.args_len { cg_kr_walk(g_ast_node_ids[(cd.args_off + i) as i64], caller); i += 1; }
            let din = bce_call_defaultinit(nid);
            if din != NO_ID { cg_kr_walk(din, caller); }
            if n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_DOT {
                cg_kr_walk(g_ast_nodes[n.a as i64].a, caller);
            } else {
                cg_kr_walk(n.a, caller);
            }
        }
        return;
    }
    if k == NK_BLOCK {
        var i: u32 = 0;
        while i < n.b { cg_kr_walk(g_ast_node_ids[(n.a + i) as i64], caller); i += 1; }
        cg_kr_walk(n.c, caller);
        return;
    }
    if k == NK_IFEXPR || k == NK_SLICEEXPR { cg_kr_walk(n.a, caller); cg_kr_walk(n.b, caller); cg_kr_walk(n.c, caller); return; }
    if k == NK_WHILE || k == NK_BINARY || k == NK_ASSIGN || k == NK_INDEX || k == NK_RANGEEXPR {
        cg_kr_walk(n.a, caller); cg_kr_walk(n.b, caller); return;
    }
    if k == NK_LOOPEXPR || k == NK_EARLYBLOCK || k == NK_DEFER || k == NK_UNARY || k == NK_ASCAST ||
       k == NK_DOT || k == NK_INCDEC || k == NK_BREAK {
        cg_kr_walk(n.a, caller); return;
    }
    if k == NK_INLINEBLOCK { cg_kr_walk(n.c, caller); return; }
    if k == NK_FORLOOP { let fd = g_ast_fors[n.b as i64]; cg_kr_walk(fd.iter, caller); cg_kr_walk(fd.body, caller); return; }
    if k == NK_MATCHEXPR {
        cg_kr_walk(n.a, caller);
        var i: u32 = 0;
        while i < n.c { cg_kr_walk(g_ast_arms[(n.b + i) as i64].body, caller); i += 1; }
        return;
    }
    if k == NK_RETURN {
        var i: u32 = 0;
        while i < n.b { cg_kr_walk(g_ast_node_ids[(n.a + i) as i64], caller); i += 1; }
        return;
    }
    if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG1) != 0 { cg_kr_walk(n.c, caller); }
        else if (n.flags & NF_FLAG0) != 0 { cg_kr_walk(n.a, caller); cg_kr_walk(n.b, caller); }
        else { var i: u32 = 0; while i < n.b { cg_kr_walk(g_ast_node_ids[(n.a + i) as i64], caller); i += 1; } }
        return;
    }
    if k == NK_STRUCTLIT {
        let sl = g_ast_slits[n.b as i64];
        cg_kr_walk(sl.spread, caller);
        var i: u32 = 0;
        while i < sl.inits_len { cg_kr_walk(g_ast_inits[(sl.inits_off + i) as i64].val, caller); i += 1; }
    }
}

fn cg_find_known_root_params() {
    g_cg_kr_owner.clear();
    g_cg_kr_unk.clear();
    g_cg_kr_admit.clear();
    g_cg_kr_bv.clear();
    g_cg_kr_ba.clear();
    g_cg_kr_ef.clear();
    g_cg_kr_et.clear();
    var vi: i64 = 0;
    while vi < g_tc_vars.len {
        g_cg_kr_owner.push(NO_ID);
        g_cg_kr_unk.push(0);
        g_cg_kr_admit.push(0);
        vi += 1;
    }
    var li: i64 = 0;
    while li < g_cg_livespecs.len {
        let sp_id = g_cg_livespecs[li];
        let sp = g_tc_specs[sp_id as i64];
        var pi: u32 = 0;
        while pi < sp.params_len { let _ = cg_kr_admit(g_tc_var_ids[(sp.params_off + pi) as i64]); pi += 1; }
        let sf = g_ast_fns[sp.fn_id as i64];
        if (sf.flags & (FNF_EXPORT | FNF_THREAD)) != 0 { cg_kr_opaque(sp_id); }
        li += 1;
    }
    li = 0;
    while li < g_cg_livespecs.len {
        let sp_id = g_cg_livespecs[li];
        cg_kr_walk(g_tc_specs[sp_id as i64].body, sp_id);
        li += 1;
    }
    var gi: i64 = 0;
    while gi < g_prog_globals.len {
        cg_kr_walk(g_prog_globals[gi], NO_ID);
        gi += 1;
    }
    var changed = true;
    while changed {
        changed = false;
        var bi: i64 = 0;
        while bi < g_cg_kr_bv.len {
            let v = g_cg_kr_bv[bi];
            if g_cg_kr_unk[v as i64] == 0 {
                var arg = g_cg_kr_ba[bi];
                if arg != NO_ID && g_ast_nodes[arg as i64].kind == NK_UNARY && g_ast_nodes[arg as i64].op == TK_BITAND {
                    arg = g_ast_nodes[arg as i64].a;
                }
                var from_own = NO_ID;
                var from_unk = true;
                if arg != NO_ID && g_ast_nodes[arg as i64].kind == NK_IDENT {
                    let av = g_tc_nsym[arg as i64];
                    if av != NO_ID && av < g_tc_vars.len {
                        let avd = g_tc_vars[av as i64];
                        if (avd.flags & VF_ISGLOBAL) != 0 && avd.type_id != NO_ID && cg_is_root(avd.type_id) {
                            from_own = av;
                            from_unk = false;
                        } else if g_cg_kr_admit[av as i64] != 0 {
                            from_own = g_cg_kr_owner[av as i64];
                            from_unk = g_cg_kr_unk[av as i64] != 0;
                        }
                    }
                }
                let to_own = g_cg_kr_owner[v as i64];
                if from_unk || (from_own != NO_ID && to_own != NO_ID && from_own != to_own) {
                    g_cg_kr_unk[v as i64] = 1;
                    changed = true;
                } else if from_own != NO_ID && to_own == NO_ID {
                    g_cg_kr_owner[v as i64] = from_own;
                    changed = true;
                }
            }
            bi += 1;
        }
    }

    var any_new_glb = false;
    let words = g_cg_cs_glb_words;
    g_cg_cs_wq.clear();
    li = 0;
    while li < g_cg_livespecs.len {
        let sp_id = g_cg_livespecs[li];
        let sp = g_tc_specs[sp_id as i64];
        var pi: u32 = 0;
        while pi < sp.params_len {
            let p = g_tc_var_ids[(sp.params_off + pi) as i64];
            if g_cg_kr_admit[p as i64] != 0 && g_cg_kr_unk[p as i64] == 0 && g_cg_kr_owner[p as i64] != NO_ID {
                let own = g_cg_kr_owner[p as i64];
                g_cg_knownroot[p as i64] = own;
                if words > 0 {
                    let b = g_cg_cs_glb_bit[own as i64];
                    if b >= 0 {
                        let slot = li * words + ((b as i64) >> 6);
                        let mask: u64 = (1 as u64) << ((b & 63) as u64);
                        if (g_cg_cs_glb_bits[slot] & mask) == 0 {
                            g_cg_cs_glb_bits[slot] = g_cg_cs_glb_bits[slot] | mask;
                            any_new_glb = true;
                            if g_cg_cs_in_wq[li] == 0 {
                                g_cg_cs_in_wq[li] = 1;
                                g_cg_cs_wq.push(li as i32);
                            }
                        }
                    }
                }
            }
            pi += 1;
        }
        li += 1;
    }
    if any_new_glb && words > 0 {
        // Build reverse edges from g_cg_kr_ef / g_cg_kr_et
        g_cg_cs_rev_head.clear();
        g_cg_cs_rev_from.clear();
        g_cg_cs_rev_next.clear();
        li = 0;
        while li < g_cg_livespecs.len { g_cg_cs_rev_head.push(-1); li += 1; }
        var ei: i64 = 0;
        while ei < g_cg_kr_ef.len {
            let caller = g_cg_kr_ef[ei];
            let callee = g_cg_kr_et[ei];
            let cli = if caller != NO_ID && caller < g_cg_cs_sp_lidx.len { g_cg_cs_sp_lidx[caller as i64] } else { -1 };
            let eli = if callee != NO_ID && callee < g_cg_cs_sp_lidx.len { g_cg_cs_sp_lidx[callee as i64] } else { -1 };
            if cli >= 0 && eli >= 0 && cli != eli {
                let ridx = g_cg_cs_rev_from.len as i32;
                g_cg_cs_rev_from.push(cli);
                g_cg_cs_rev_next.push(g_cg_cs_rev_head[eli as i64]);
                g_cg_cs_rev_head[eli as i64] = ridx;
            }
            ei += 1;
        }
        var wq_head: i64 = 0;
        while wq_head < g_cg_cs_wq.len {
            let eli = g_cg_cs_wq[wq_head] as i64;
            wq_head += 1;
            g_cg_cs_in_wq[eli] = 0;
            let e_row = eli * words;
            var re = g_cg_cs_rev_head[eli];
            while re >= 0 {
                let cli = g_cg_cs_rev_from[re as i64] as i64;
                let c_row = cli * words;
                var c_chg = false;
                var w: i64 = 0;
                while w < words {
                    let old_w = g_cg_cs_glb_bits[c_row + w];
                    let new_w = old_w | g_cg_cs_glb_bits[e_row + w];
                    if new_w != old_w {
                        g_cg_cs_glb_bits[c_row + w] = new_w;
                        c_chg = true;
                    }
                    w += 1;
                }
                if c_chg && g_cg_cs_in_wq[cli] == 0 {
                    g_cg_cs_in_wq[cli] = 1;
                    g_cg_cs_wq.push(cli as i32);
                }
                re = g_cg_cs_rev_next[re as i64];
            }
        }
        cg_cs_materialize_glbs();
    }
    // Keep g_cg_cs_glb_bits alive through spec emission for O(1) bitset flush/reload checks
    g_cg_cs_ce_head.clear();
    g_cg_cs_ce_to.clear();
    g_cg_cs_ce_via.clear();
    g_cg_cs_ce_next.clear();
    g_cg_cs_rev_head.clear();
    g_cg_cs_rev_from.clear();
    g_cg_cs_rev_next.clear();
    g_cg_cs_wq.clear();
    g_cg_cs_in_wq.clear();
    g_cg_cs_init_sp.clear();
    g_cg_cs_init_bit.clear();
}

// Split root params (`FindSplitRootParams`)
var g_cg_sr_sf:      u32[>..<] = [];
var g_cg_sr_fixed:   u8[>..<]  = [];
var g_cg_sr_handled: u32[>..<] = [];
var g_cg_sr_ep:      u32       = 0;
var g_cg_sr_fw_from: u32[>..<] = [];
var g_cg_sr_fw_to:   u32[>..<] = [];

fn cg_sr_rootref(vid: u32) -> bool {
    if !cg_is_nonopt_root_ref(vid) { return false; }
    let vd = g_tc_vars[vid as i64];
    return (vd.flags & (VF_ISVAR | VF_ISGLOBAL | VF_CAPTURED)) == 0 && g_cg_captured[vid as i64] == 0;
}

fn cg_sr_opaque(sp: u32) {
    if sp == NO_ID || sp >= g_tc_specs.len { return; }
    let spec = g_tc_specs[sp as i64];
    var i: u32 = 0;
    while i < spec.params_len {
        g_cg_sr_fixed[g_tc_var_ids[(spec.params_off + i) as i64] as i64] = 1;
        i += 1;
    }
}

fn cg_sr_group(nid: u32) -> u32 {
    if nid == NO_ID || g_ast_nodes[nid as i64].kind != NK_IDENT { return NO_ID; }
    let v = g_tc_nsym[nid as i64];
    if v == NO_ID || v >= g_cg_sr_sf.len { return NO_ID; }
    return g_cg_sr_sf[v as i64];
}

fn cg_sr_bind(d: u32, init: u32) {
    let p = cg_sr_group(init);
    if p == NO_ID || !cg_sr_rootref(d) { return; }
    let it = tc_get_node_ty(init);
    if it == NO_ID || !cg_teq(g_tc_vars[d as i64].type_id, it) { return; }
    g_cg_sr_sf[d as i64] = p;
    g_cg_sr_handled[init as i64] = g_cg_sr_ep;
}

recursive fn cg_sr_walk(nid: u32) {
    if nid == NO_ID || nid >= g_ast_nodes.len { return; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if (k == NK_VARDECL || k == NK_BLOCK) && (n.flags & NF_FLAG6) != 0 { return; }
    if k == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        let dc = bce_vardecl_def_count(nid);
        if dc == vd.inits_len {
            var i: u32 = 0;
            while i < dc {
                cg_sr_bind(bce_vardecl_def_at(nid, i), g_ast_node_ids[(vd.inits_off + i) as i64]);
                i += 1;
            }
        }
    } else if k == NK_CALL {
        let bi = g_tc_nbi[nid as i64];
        let csym = g_tc_nsym[nid as i64];
        let has_ci = bce_has_cinfo(nid);
        let cd = g_ast_calls[n.b as i64];
        let dlen = if has_ci { g_tc_calls[g_tc_naux[nid as i64] as i64].dispatch_len } else { 0 };
        if has_ci {
            let ci = g_tc_calls[g_tc_naux[nid as i64] as i64];
            if ci.fv_body != NO_ID {
                var i: u32 = 0;
                while i < ci.fv_params_len && i < cd.args_len {
                    cg_sr_bind(g_tc_var_ids[(ci.fv_params_off + i) as i64], g_ast_node_ids[(cd.args_off + i) as i64]);
                    i += 1;
                }
            }
            var i: u32 = 0;
            while i < ci.dispatch_len { cg_sr_opaque(g_tc_spec_ids[(ci.dispatch_off + i) as i64]); i += 1; }
            i = 0;
            while i < ci.scope_tasks_len { cg_sr_opaque(g_tc_spec_ids[(ci.scope_tasks_off + i) as i64]); i += 1; }
            i = 0;
            while i < ci.fmtspecs_len { cg_sr_opaque(g_tc_spec_ids[(ci.fmtspecs_off + i) as i64]); i += 1; }
            i = 0;
            while i < ci.fvremap_len {
                let to_v = g_tc_fvremaps[(ci.fvremap_off + i) as i64].to_vid;
                if to_v != NO_ID && g_cg_sr_sf[to_v as i64] != NO_ID {
                    g_cg_sr_fixed[g_cg_sr_sf[to_v as i64] as i64] = 1;
                }
                i += 1;
            }
        }
        if csym != NO_ID && csym < g_tc_specs.len && bi == B_NONE && dlen == 0 {
            let cspec = g_tc_specs[csym as i64];
            let ab = g_cg_kr_args.len;
            cg_call_arg_nodes(nid, cspec.params_len, g_cg_kr_args);
            var i: u32 = 0;
            while i < cspec.params_len {
                let an = g_cg_kr_args[ab + i];
                let p = cg_sr_group(an);
                if p != NO_ID && g_cg_sr_handled[an as i64] != g_cg_sr_ep {
                    g_cg_sr_handled[an as i64] = g_cg_sr_ep;
                    g_cg_sr_fw_from.push(p);
                    g_cg_sr_fw_to.push(g_tc_var_ids[(cspec.params_off + i) as i64]);
                }
                i += 1;
            }
            g_cg_kr_args.pop_n(g_cg_kr_args.len - ab);
        } else {
            cg_sr_opaque(csym);
        }
    } else if k == NK_DOT {
        if bce_dot_is_field(nid) && (g_tc_naux[nid as i64] as i32) >= 0 && cg_sr_group(n.a) != NO_ID {
            g_cg_sr_handled[n.a as i64] = g_cg_sr_ep;
        }
    }
    let grp = cg_sr_group(nid);
    if grp != NO_ID && g_cg_sr_handled[nid as i64] != g_cg_sr_ep {
        g_cg_sr_fixed[grp as i64] = 1;
    }

    // Recurse into children
    if k == NK_BLOCK {
        var i: u32 = 0;
        while i < n.b { cg_sr_walk(g_ast_node_ids[(n.a + i) as i64]); i += 1; }
        cg_sr_walk(n.c);
    } else if k == NK_IFEXPR || k == NK_SLICEEXPR {
        cg_sr_walk(n.a); cg_sr_walk(n.b); cg_sr_walk(n.c);
    } else if k == NK_WHILE || k == NK_BINARY || k == NK_ASSIGN || k == NK_INDEX || k == NK_RANGEEXPR {
        cg_sr_walk(n.a); cg_sr_walk(n.b);
    } else if k == NK_LOOPEXPR || k == NK_EARLYBLOCK || k == NK_DEFER || k == NK_UNARY || k == NK_ASCAST ||
              k == NK_DOT || k == NK_INCDEC || k == NK_BREAK {
        cg_sr_walk(n.a);
    } else if k == NK_INLINEBLOCK {
        cg_sr_walk(n.c);
    } else if k == NK_FORLOOP {
        let fd = g_ast_fors[n.b as i64]; cg_sr_walk(fd.iter); cg_sr_walk(fd.body);
    } else if k == NK_MATCHEXPR {
        cg_sr_walk(n.a);
        var i: u32 = 0;
        while i < n.c { cg_sr_walk(g_ast_arms[(n.b + i) as i64].body); i += 1; }
    } else if k == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        var i: u32 = 0;
        while i < vd.inits_len { cg_sr_walk(g_ast_node_ids[(vd.inits_off + i) as i64]); i += 1; }
    } else if k == NK_RETURN {
        var i: u32 = 0;
        while i < n.b { cg_sr_walk(g_ast_node_ids[(n.a + i) as i64]); i += 1; }
    } else if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG1) != 0 { cg_sr_walk(n.c); }
        else if (n.flags & NF_FLAG0) != 0 { cg_sr_walk(n.a); cg_sr_walk(n.b); }
        else { var i: u32 = 0; while i < n.b { cg_sr_walk(g_ast_node_ids[(n.a + i) as i64]); i += 1; } }
    } else if k == NK_STRUCTLIT {
        let sl = g_ast_slits[n.b as i64];
        cg_sr_walk(sl.spread);
        var i: u32 = 0;
        while i < sl.inits_len { cg_sr_walk(g_ast_inits[(sl.inits_off + i) as i64].val); i += 1; }
    } else if k == NK_CALL {
        let cd = g_ast_calls[n.b as i64];
        if bce_has_cinfo(nid) {
            let ci = g_tc_calls[g_tc_naux[nid as i64] as i64];
            if !cg_val_args_cover_callee(nid, ci) {
                if n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_DOT { cg_sr_walk(g_ast_nodes[n.a as i64].a); }
                else { cg_sr_walk(n.a); }
            }
            if ci.val_args_len > 0 {
                var i: u32 = 0;
                while i < ci.val_args_len { cg_sr_walk(g_tc_call_args[(ci.val_args_off + i) as i64]); i += 1; }
            } else {
                var i: u32 = 0;
                while i < cd.args_len { cg_sr_walk(g_ast_node_ids[(cd.args_off + i) as i64]); i += 1; }
            }
            if ci.fv_body != NO_ID { cg_sr_walk(ci.fv_body); }
        } else {
            if n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_DOT { cg_sr_walk(g_ast_nodes[n.a as i64].a); }
            else { cg_sr_walk(n.a); }
            var i: u32 = 0;
            while i < cd.args_len { cg_sr_walk(g_ast_node_ids[(cd.args_off + i) as i64]); i += 1; }
            let din = bce_call_defaultinit(nid);
            if din != NO_ID { cg_sr_walk(din); }
        }
    }
}

fn cg_find_split_root_params() {
    g_cg_sr_sf.clear();
    g_cg_sr_fixed.clear();
    g_cg_sr_fw_from.clear();
    g_cg_sr_fw_to.clear();
    var vi: i64 = 0;
    while vi < g_tc_vars.len { g_cg_sr_sf.push(NO_ID); g_cg_sr_fixed.push(0); vi += 1; }
    while g_cg_sr_handled.len < g_ast_nodes.len { g_cg_sr_handled.push(0); }

    var li: i64 = 0;
    while li < g_cg_livespecs.len {
        let sp_id = g_cg_livespecs[li];
        let sp = g_tc_specs[sp_id as i64];
        var pi: u32 = 0;
        while pi < sp.params_len {
            let p = g_tc_var_ids[(sp.params_off + pi) as i64];
            if cg_sr_rootref(p) && g_cg_knownroot[p as i64] == NO_ID { g_cg_sr_sf[p as i64] = p; }
            pi += 1;
        }
        let sf = g_ast_fns[sp.fn_id as i64];
        if (sf.flags & (FNF_EXPORT | FNF_THREAD)) != 0 { cg_sr_opaque(sp_id); }
        li += 1;
    }

    li = 0;
    while li < g_cg_livespecs.len {
        g_cg_sr_ep += 1;
        cg_sr_walk(g_tc_specs[g_cg_livespecs[li] as i64].body);
        li += 1;
    }
    var gi: i64 = 0;
    while gi < g_prog_globals.len {
        g_cg_sr_ep += 1;
        cg_sr_walk(g_prog_globals[gi]);
        gi += 1;
    }

    var changed = true;
    while changed {
        changed = false;
        var fi: i64 = 0;
        while fi < g_cg_sr_fw_from.len {
            let p = g_cg_sr_fw_from[fi];
            let k = g_cg_sr_fw_to[fi];
            if g_cg_sr_fixed[p as i64] == 0 {
                if g_cg_sr_sf[k as i64] != k || g_cg_sr_fixed[k as i64] != 0 {
                    g_cg_sr_fixed[p as i64] = 1;
                    changed = true;
                }
            }
            fi += 1;
        }
    }

    vi = 0;
    while vi < g_tc_vars.len {
        if g_cg_sr_sf[vi] == (vi as u32) && g_cg_sr_fixed[vi] == 0 {
            g_cg_splitroot[vi] = 1;
        }
        vi += 1;
    }
    g_cg_sr_handled.clear();
    g_cg_sr_sf.clear();
    g_cg_sr_fixed.clear();
    g_cg_sr_fw_from.clear();
    g_cg_sr_fw_to.clear();
}

// ============================================================================
// Per-Function Analyses: Ref Aliases, Top Classes, NRVO & Copy Elision
// ============================================================================

fn cg_is_cache_ref(tid: u32) -> bool {
    if tid == NO_ID { return false; }
    let t = g_ast_types[tid as i64];
    return cg_is_fat_ref(tid) || (t.kind == TY_REF && cg_is_root(t.sub));
}

fn cg_fixed_ref_target(t: u32) -> u32 {
    if t == NO_ID || t >= g_tc_vars.len { return NO_ID; }
    let vd = g_tc_vars[t as i64];
    if vd.type_id == NO_ID || !cg_is_cache_ref(vd.type_id) { return NO_ID; }
    if g_cg_refalias_ep[t as i64] == g_cg_fn_ep { return t; }
    if (vd.flags & (VF_ISVAR | VF_ISGLOBAL)) != 0 || vd.ru_mode != RU_NONE || cg_pref_var(t) { return NO_ID; }
    let sp = g_tc_specs[g_cg_curspec as i64];
    var i: u32 = 0;
    while i < sp.params_len { if g_tc_var_ids[(sp.params_off + i) as i64] == t { return t; } i += 1; }
    let si = g_cg_sinfo[g_cg_curspec as i64];
    i = 0;
    while i < si.fv_len { if g_cg_sinfo_fvs[(si.fv_off + i) as i64] == t { return t; } i += 1; }
    return NO_ID;
}

fn cg_alias_target(d: u32, init: u32) -> u32, u32 {
    if d == NO_ID || init == NO_ID || g_cg_curspec == NO_ID { return NO_ID, NO_ID; }
    let vd = g_tc_vars[d as i64];
    if (vd.flags & (VF_ISVAR | VF_ISGLOBAL | VF_CAPTURED | VF_TASK_SAVED_REF)) != 0 ||
       vd.ru_mode != RU_NONE || vd.type_id == NO_ID || !cg_is_cache_ref(vd.type_id) ||
       cg_is_optional(vd.type_id) || cg_pref_var(d) || g_cg_captured[d as i64] != 0 {
        return NO_ID, NO_ID;
    }
    let dt = g_ast_types[vd.type_id as i64];
    let in_n = g_ast_nodes[init as i64];
    if in_n.kind == NK_UNARY && in_n.op == TK_BITAND {
        let ch = in_n.a;
        let cht = tc_get_node_ty(ch);
        if cht == NO_ID || !cg_teq(dt.sub, cht) { return NO_ID, NO_ID; }
        if g_ast_nodes[ch as i64].kind == NK_IDENT {
            let tg = g_tc_nsym[ch as i64];
            if tg == NO_ID || tg >= g_tc_vars.len { return NO_ID, NO_ID; }
            let tvd = g_tc_vars[tg as i64];
            if tvd.type_id == NO_ID || tvd.ru_mode != RU_NONE ||
               (!cg_is_resz(tvd.type_id) && !cg_is_root(tvd.type_id)) {
                return NO_ID, NO_ID;
            }
            return tg, NO_ID;
        }
        var cur = ch;
        var comp_dot = NO_ID;
        while cur != NO_ID && g_ast_nodes[cur as i64].kind == NK_DOT {
            if !bce_dot_is_field(cur) { return NO_ID, NO_ID; }
            let obj = g_ast_nodes[cur as i64].a;
            if tc_get_node_ty(obj) == NO_ID { return NO_ID, NO_ID; }
            comp_dot = cur;
            cur = obj;
            let ot = tc_get_node_ty(cur);
            if g_ast_nodes[cur as i64].kind != NK_IDENT && g_ast_types[ot as i64].kind == TY_REF {
                return NO_ID, NO_ID;
            }
        }
        if cur == ch || cur == NO_ID || g_ast_nodes[cur as i64].kind != NK_IDENT { return NO_ID, NO_ID; }
        var tg = g_tc_nsym[cur as i64];
        if tg == NO_ID || tg >= g_tc_vars.len || g_tc_vars[tg as i64].type_id == NO_ID { return NO_ID, NO_ID; }
        if comp_dot != NO_ID && cg_is_root(g_tc_vars[tg as i64].type_id) {
            let fi = g_tc_naux[comp_dot as i64];
            tg = g_tc_var_ids[(g_tc_vars[tg as i64].comps_off + fi) as i64];
        }
        let tvd = g_tc_vars[tg as i64];
        if cg_is_resz(tvd.type_id) {
            if tvd.ru_mode != RU_NONE { return NO_ID, NO_ID; }
        } else if cg_fixed_ref_target(tg) == NO_ID {
            return NO_ID, NO_ID;
        }
        return tg, ch;
    }
    if in_n.kind != NK_IDENT { return NO_ID, NO_ID; }
    let tg = g_tc_nsym[init as i64];
    let inty = tc_get_node_ty(init);
    if tg == NO_ID || tg >= g_tc_vars.len || inty == NO_ID || !cg_teq(inty, vd.type_id) {
        return NO_ID, NO_ID;
    }
    let tvd = g_tc_vars[tg as i64];
    if tvd.type_id == NO_ID { return NO_ID, NO_ID; }
    if (cg_is_resz(tvd.type_id) || cg_is_root(tvd.type_id)) && tvd.ru_mode == RU_NONE &&
       cg_teq(dt.sub, tvd.type_id) {
        return tg, NO_ID;
    }
    if !cg_teq(tvd.type_id, vd.type_id) { return NO_ID, NO_ID; }
    if g_cg_refalias_ep[tg as i64] == g_cg_fn_ep {
        return g_cg_refalias[tg as i64], g_cg_aliaspath[tg as i64];
    }
    return cg_fixed_ref_target(tg), NO_ID;
}

recursive fn cg_find_ref_aliases_walk(nid: u32) {
    if nid == NO_ID || nid >= g_ast_nodes.len { return; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        let dc = bce_vardecl_def_count(nid);
        if dc == vd.inits_len {
            var i: u32 = 0;
            while i < dc {
                let d = bce_vardecl_def_at(nid, i);
                let tg, pth = cg_alias_target(d, g_ast_node_ids[(vd.inits_off + i) as i64]);
                if tg != NO_ID {
                    g_cg_refalias_ep[d as i64] = g_cg_fn_ep;
                    g_cg_refalias[d as i64] = tg;
                    g_cg_aliaspath[d as i64] = pth;
                }
                i += 1;
            }
        }
        var i: u32 = 0;
        while i < vd.inits_len { cg_find_ref_aliases_walk(g_ast_node_ids[(vd.inits_off + i) as i64]); i += 1; }
        return;
    }
    if k == NK_CALL {
        let cd = g_ast_calls[n.b as i64];
        if bce_has_cinfo(nid) {
            let ci = g_tc_calls[g_tc_naux[nid as i64] as i64];
            if ci.fv_body != NO_ID {
                var i: u32 = 0;
                while i < ci.fv_params_len && i < cd.args_len {
                    let d = g_tc_var_ids[(ci.fv_params_off + i) as i64];
                    let tg, pth = cg_alias_target(d, g_ast_node_ids[(cd.args_off + i) as i64]);
                    if tg != NO_ID {
                        g_cg_refalias_ep[d as i64] = g_cg_fn_ep;
                        g_cg_refalias[d as i64] = tg;
                        g_cg_aliaspath[d as i64] = pth;
                    }
                    i += 1;
                }
                cg_find_ref_aliases_walk(ci.fv_body);
            }
            if ci.val_args_len > 0 {
                var i: u32 = 0;
                while i < ci.val_args_len { cg_find_ref_aliases_walk(g_tc_call_args[(ci.val_args_off + i) as i64]); i += 1; }
            } else {
                var i: u32 = 0;
                while i < cd.args_len { cg_find_ref_aliases_walk(g_ast_node_ids[(cd.args_off + i) as i64]); i += 1; }
            }
            if !cg_val_args_cover_callee(nid, ci) {
                if n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_DOT { cg_find_ref_aliases_walk(g_ast_nodes[n.a as i64].a); }
                else { cg_find_ref_aliases_walk(n.a); }
            }
        } else {
            var i: u32 = 0;
            while i < cd.args_len { cg_find_ref_aliases_walk(g_ast_node_ids[(cd.args_off + i) as i64]); i += 1; }
            let din = bce_call_defaultinit(nid);
            if din != NO_ID { cg_find_ref_aliases_walk(din); }
            if n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_DOT { cg_find_ref_aliases_walk(g_ast_nodes[n.a as i64].a); }
            else { cg_find_ref_aliases_walk(n.a); }
        }
        return;
    }
    if k == NK_BLOCK {
        var i: u32 = 0;
        while i < n.b { cg_find_ref_aliases_walk(g_ast_node_ids[(n.a + i) as i64]); i += 1; }
        cg_find_ref_aliases_walk(n.c);
    } else if k == NK_IFEXPR || k == NK_SLICEEXPR {
        cg_find_ref_aliases_walk(n.a); cg_find_ref_aliases_walk(n.b); cg_find_ref_aliases_walk(n.c);
    } else if k == NK_WHILE || k == NK_BINARY || k == NK_ASSIGN || k == NK_INDEX || k == NK_RANGEEXPR {
        cg_find_ref_aliases_walk(n.a); cg_find_ref_aliases_walk(n.b);
    } else if k == NK_LOOPEXPR || k == NK_EARLYBLOCK || k == NK_DEFER || k == NK_UNARY || k == NK_ASCAST ||
              k == NK_DOT || k == NK_INCDEC || k == NK_BREAK {
        cg_find_ref_aliases_walk(n.a);
    } else if k == NK_INLINEBLOCK {
        cg_find_ref_aliases_walk(n.c);
    } else if k == NK_FORLOOP {
        let fd = g_ast_fors[n.b as i64]; cg_find_ref_aliases_walk(fd.iter); cg_find_ref_aliases_walk(fd.body);
    } else if k == NK_MATCHEXPR {
        cg_find_ref_aliases_walk(n.a);
        var i: u32 = 0;
        while i < n.c { cg_find_ref_aliases_walk(g_ast_arms[(n.b + i) as i64].body); i += 1; }
    } else if k == NK_RETURN {
        var i: u32 = 0;
        while i < n.b { cg_find_ref_aliases_walk(g_ast_node_ids[(n.a + i) as i64]); i += 1; }
    } else if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG1) != 0 { cg_find_ref_aliases_walk(n.c); }
        else if (n.flags & NF_FLAG0) != 0 { cg_find_ref_aliases_walk(n.a); cg_find_ref_aliases_walk(n.b); }
        else { var i: u32 = 0; while i < n.b { cg_find_ref_aliases_walk(g_ast_node_ids[(n.a + i) as i64]); i += 1; } }
    } else if k == NK_STRUCTLIT {
        let sl = g_ast_slits[n.b as i64];
        cg_find_ref_aliases_walk(sl.spread);
        var i: u32 = 0;
        while i < sl.inits_len { cg_find_ref_aliases_walk(g_ast_inits[(sl.inits_off + i) as i64].val); i += 1; }
    }
}

fn cg_find_ref_aliases(sp: u32) {
    let spec = g_tc_specs[sp as i64];
    var i: u32 = 0;
    while i < spec.params_len {
        let p = g_tc_var_ids[(spec.params_off + i) as i64];
        if g_cg_knownroot[p as i64] != NO_ID {
            g_cg_refalias_ep[p as i64] = g_cg_fn_ep;
            g_cg_refalias[p as i64] = g_cg_knownroot[p as i64];
            g_cg_aliaspath[p as i64] = NO_ID;
        }
        i += 1;
    }
    cg_find_ref_aliases_walk(spec.body);
}

// PlanTopClasses & RefTopsOk
var g_cg_pt_exits:    u32[>..<] = [];
var g_cg_pt_fatp:     u32[>..<] = [];
var g_cg_pt_cls:      u32[>..<] = [];
var g_cg_pt_pointees: u32[>..<] = [];
var g_cg_pt_farret:   bool      = false;
var g_cg_pt_globals:  bool      = false;
var g_cg_pt_unknown:  bool      = false;
var g_cg_pt_ok:       bool      = true;

fn cg_pt_carries_var(vid: u32) -> bool {
    if vid == NO_ID || vid >= g_tc_vars.len { return false; }
    if cg_pref_var(vid) { return true; }
    let tid = g_tc_vars[vid as i64].type_id;
    return tid != NO_ID && cg_is_cache_ref(tid);
}

fn cg_pt_is_rootref_t(tid: u32) -> bool {
    return tid != NO_ID && g_ast_types[tid as i64].kind == TY_REF && cg_is_root(g_ast_types[tid as i64].sub);
}

recursive fn cg_pt_collect_ibs(nid: u32) {
    if nid == NO_ID || nid >= g_ast_nodes.len { return; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_INLINEBLOCK { g_cg_pt_exits.push(n.a); cg_pt_collect_ibs(n.c); return; }
    if k == NK_BLOCK {
        var i: u32 = 0;
        while i < n.b { cg_pt_collect_ibs(g_ast_node_ids[(n.a + i) as i64]); i += 1; }
        cg_pt_collect_ibs(n.c);
    } else if k == NK_IFEXPR || k == NK_SLICEEXPR {
        cg_pt_collect_ibs(n.a); cg_pt_collect_ibs(n.b); cg_pt_collect_ibs(n.c);
    } else if k == NK_WHILE || k == NK_BINARY || k == NK_ASSIGN || k == NK_INDEX || k == NK_RANGEEXPR {
        cg_pt_collect_ibs(n.a); cg_pt_collect_ibs(n.b);
    } else if k == NK_LOOPEXPR || k == NK_EARLYBLOCK || k == NK_DEFER || k == NK_UNARY || k == NK_ASCAST ||
              k == NK_DOT || k == NK_INCDEC || k == NK_BREAK {
        cg_pt_collect_ibs(n.a);
    } else if k == NK_FORLOOP {
        let fd = g_ast_fors[n.b as i64]; cg_pt_collect_ibs(fd.iter); cg_pt_collect_ibs(fd.body);
    } else if k == NK_MATCHEXPR {
        cg_pt_collect_ibs(n.a);
        var i: u32 = 0;
        while i < n.c { cg_pt_collect_ibs(g_ast_arms[(n.b + i) as i64].body); i += 1; }
    } else if k == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        var i: u32 = 0;
        while i < vd.inits_len { cg_pt_collect_ibs(g_ast_node_ids[(vd.inits_off + i) as i64]); i += 1; }
    } else if k == NK_RETURN {
        var i: u32 = 0;
        while i < n.b { cg_pt_collect_ibs(g_ast_node_ids[(n.a + i) as i64]); i += 1; }
    } else if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG1) != 0 { cg_pt_collect_ibs(n.c); }
        else if (n.flags & NF_FLAG0) != 0 { cg_pt_collect_ibs(n.a); cg_pt_collect_ibs(n.b); }
        else { var i: u32 = 0; while i < n.b { cg_pt_collect_ibs(g_ast_node_ids[(n.a + i) as i64]); i += 1; } }
    } else if k == NK_STRUCTLIT {
        let sl = g_ast_slits[n.b as i64];
        cg_pt_collect_ibs(sl.spread);
        var i: u32 = 0;
        while i < sl.inits_len { cg_pt_collect_ibs(g_ast_inits[(sl.inits_off + i) as i64].val); i += 1; }
    } else if k == NK_CALL {
        let cd = g_ast_calls[n.b as i64];
        if bce_has_cinfo(nid) {
            let ci = g_tc_calls[g_tc_naux[nid as i64] as i64];
            if !cg_val_args_cover_callee(nid, ci) {
                if n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_DOT { cg_pt_collect_ibs(g_ast_nodes[n.a as i64].a); }
                else { cg_pt_collect_ibs(n.a); }
            }
            if ci.val_args_len > 0 {
                var i: u32 = 0;
                while i < ci.val_args_len { cg_pt_collect_ibs(g_tc_call_args[(ci.val_args_off + i) as i64]); i += 1; }
            } else {
                var i: u32 = 0;
                while i < cd.args_len { cg_pt_collect_ibs(g_ast_node_ids[(cd.args_off + i) as i64]); i += 1; }
            }
            if ci.fv_body != NO_ID { cg_pt_collect_ibs(ci.fv_body); }
        } else {
            if n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_DOT { cg_pt_collect_ibs(g_ast_nodes[n.a as i64].a); }
            else { cg_pt_collect_ibs(n.a); }
            var i: u32 = 0;
            while i < cd.args_len { cg_pt_collect_ibs(g_ast_node_ids[(cd.args_off + i) as i64]); i += 1; }
            let din = bce_call_defaultinit(nid);
            if din != NO_ID { cg_pt_collect_ibs(din); }
        }
    }
}

fn cg_pt_check_var(sp: u32, vid: u32) {
    if vid == NO_ID || vid >= g_tc_vars.len { return; }
    let vd = g_tc_vars[vid as i64];
    if cg_pt_carries_var(vid) && g_cg_refalias_ep[vid as i64] != g_cg_fn_ep {
        let spec = g_tc_specs[sp as i64];
        let si = g_cg_sinfo[sp as i64];
        var ok = false;
        var i: u32 = 0;
        while i < spec.params_len { if g_tc_var_ids[(spec.params_off + i) as i64] == vid { ok = true; break; } i += 1; }
        if !ok {
            i = 0;
            while i < si.fv_len { if g_cg_sinfo_fvs[(si.fv_off + i) as i64] == vid { ok = true; break; } i += 1; }
        }
        if !ok { g_cg_pt_unknown = true; }
    }
    if (vd.flags & VF_ISGLOBAL) != 0 && vd.type_id != NO_ID &&
       (cg_is_bytes_t(vd.type_id) || cg_holds_fat_ref(vd.type_id)) {
        g_cg_pt_globals = true;
    }
}

recursive fn cg_pt_walk(sp: u32, nid: u32) {
    if nid == NO_ID || nid >= g_ast_nodes.len { return; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    let nt = tc_get_node_ty(nid);
    if nt != NO_ID && cg_is_cache_ref(nt) && k != NK_IDENT && !cg_handed_ref(nid) {
        g_cg_pt_unknown = true;
    }
    if k == NK_DOT && n.a != NO_ID && cg_pt_is_rootref_t(tc_get_node_ty(n.a)) &&
       g_ast_nodes[n.a as i64].kind != NK_IDENT {
        g_cg_pt_unknown = true;
    }
    if k == NK_RETURN {
        let rfn = g_tc_naux[nid as i64];
        var is_loc = false;
        var i: i64 = 0;
        while i < g_cg_pt_exits.len { if g_cg_pt_exits[i] == rfn { is_loc = true; break; } i += 1; }
        if !is_loc { g_cg_pt_farret = true; }
    }
    if k == NK_IDENT { cg_pt_check_var(sp, g_tc_nsym[nid as i64]); return; }
    if k == NK_VARDECL {
        let dc = bce_vardecl_def_count(nid);
        var i: u32 = 0;
        while i < dc { cg_pt_check_var(sp, bce_vardecl_def_at(nid, i)); i += 1; }
        let vd = g_ast_vardecls[n.b as i64];
        i = 0;
        while i < vd.inits_len { cg_pt_walk(sp, g_ast_node_ids[(vd.inits_off + i) as i64]); i += 1; }
        return;
    }
    if k == NK_FORLOOP {
        cg_pt_check_var(sp, g_tc_nsym[nid as i64]);
        if n.b < g_tc_for_idx.len { cg_pt_check_var(sp, g_tc_for_idx[n.b as i64]); }
        let fd = g_ast_fors[n.b as i64];
        cg_pt_walk(sp, fd.iter); cg_pt_walk(sp, fd.body);
        return;
    }
    if k == NK_MATCHEXPR {
        cg_pt_walk(sp, n.a);
        var i: u32 = 0;
        while i < n.c {
            let aidx = (n.b + i) as i64;
            if aidx < g_tc_arm_binder.len { cg_pt_check_var(sp, g_tc_arm_binder[aidx]); }
            cg_pt_walk(sp, g_ast_arms[aidx].body);
            i += 1;
        }
        return;
    }
    if k == NK_CALL {
        let cd = g_ast_calls[n.b as i64];
        if bce_has_cinfo(nid) {
            let ci = g_tc_calls[g_tc_naux[nid as i64] as i64];
            if !cg_val_args_cover_callee(nid, ci) {
                if n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_DOT { cg_pt_walk(sp, g_ast_nodes[n.a as i64].a); }
                else { cg_pt_walk(sp, n.a); }
            }
            var i: u32 = 0;
            while i < ci.fv_params_len { cg_pt_check_var(sp, g_tc_var_ids[(ci.fv_params_off + i) as i64]); i += 1; }
            if ci.val_args_len > 0 {
                i = 0;
                while i < ci.val_args_len { cg_pt_walk(sp, g_tc_call_args[(ci.val_args_off + i) as i64]); i += 1; }
            } else {
                i = 0;
                while i < cd.args_len { cg_pt_walk(sp, g_ast_node_ids[(cd.args_off + i) as i64]); i += 1; }
            }
            if ci.fv_body != NO_ID { cg_pt_walk(sp, ci.fv_body); }
        } else {
            if n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_DOT { cg_pt_walk(sp, g_ast_nodes[n.a as i64].a); }
            else { cg_pt_walk(sp, n.a); }
            var i: u32 = 0;
            while i < cd.args_len { cg_pt_walk(sp, g_ast_node_ids[(cd.args_off + i) as i64]); i += 1; }
            let din = bce_call_defaultinit(nid);
            if din != NO_ID { cg_pt_walk(sp, din); }
        }
        return;
    }
    if k == NK_BLOCK {
        var i: u32 = 0;
        while i < n.b { cg_pt_walk(sp, g_ast_node_ids[(n.a + i) as i64]); i += 1; }
        cg_pt_walk(sp, n.c);
    } else if k == NK_IFEXPR || k == NK_SLICEEXPR {
        cg_pt_walk(sp, n.a); cg_pt_walk(sp, n.b); cg_pt_walk(sp, n.c);
    } else if k == NK_WHILE || k == NK_BINARY || k == NK_ASSIGN || k == NK_INDEX || k == NK_RANGEEXPR {
        cg_pt_walk(sp, n.a); cg_pt_walk(sp, n.b);
    } else if k == NK_LOOPEXPR || k == NK_EARLYBLOCK || k == NK_DEFER || k == NK_UNARY || k == NK_ASCAST ||
              k == NK_DOT || k == NK_INCDEC || k == NK_BREAK {
        cg_pt_walk(sp, n.a);
    } else if k == NK_INLINEBLOCK {
        cg_pt_walk(sp, n.c);
    } else if k == NK_RETURN {
        var i: u32 = 0;
        while i < n.b { cg_pt_walk(sp, g_ast_node_ids[(n.a + i) as i64]); i += 1; }
    } else if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG1) != 0 { cg_pt_walk(sp, n.c); }
        else if (n.flags & NF_FLAG0) != 0 { cg_pt_walk(sp, n.a); cg_pt_walk(sp, n.b); }
        else { var i: u32 = 0; while i < n.b { cg_pt_walk(sp, g_ast_node_ids[(n.a + i) as i64]); i += 1; } }
    } else if k == NK_STRUCTLIT {
        let sl = g_ast_slits[n.b as i64];
        cg_pt_walk(sp, sl.spread);
        var i: u32 = 0;
        while i < sl.inits_len { cg_pt_walk(sp, g_ast_inits[(sl.inits_off + i) as i64].val); i += 1; }
    }
}

fn cg_rt_in_fatparams(vid: u32) -> bool {
    var i: i64 = 0;
    while i < g_cg_pt_fatp.len { if g_cg_pt_fatp[i] == vid { return true; } i += 1; }
    return false;
}

fn cg_rt_may_be_param(gt_in: u32) -> bool {
    var gt = gt_in;
    loop {
        var i: i64 = 0;
        while i < g_cg_pt_pointees.len {
            if cg_teq(g_cg_pt_pointees[i], gt) { return true; }
            i += 1;
        }
        if !cg_is_frame_obj(gt) { return false; }
        let inst = g_tc_sinsts[cg_si(gt) as i64];
        let st = g_ast_structs[inst.st_id as i64];
        let ti = tc_last_real_field(st.fields_off, st.fields_len) as u32;
        gt = g_tc_type_ids[(inst.ftypes_off + ti) as i64];
    }
}

fn cg_rt_check_var(vid: u32) {
    if !g_cg_pt_ok || vid == NO_ID || vid >= g_tc_vars.len { return; }
    let vd = g_tc_vars[vid as i64];
    if vd.type_id == NO_ID { return; }
    if cg_is_cache_ref(vd.type_id) && !cg_rt_in_fatparams(vid) && g_cg_refalias_ep[vid as i64] != g_cg_fn_ep {
        g_cg_pt_ok = false;
        return;
    }
    if (vd.flags & VF_ISGLOBAL) != 0 && cg_is_bytes_t(vd.type_id) && cg_rt_may_be_param(vd.type_id) {
        g_cg_pt_ok = false;
        return;
    }
    if (vd.flags & VF_ISGLOBAL) != 0 && cg_is_root(vd.type_id) {
        var i: u32 = 0;
        while i < vd.comps_len {
            let cv = g_tc_var_ids[(vd.comps_off + i) as i64];
            if cv != NO_ID && g_tc_vars[cv as i64].type_id != NO_ID &&
               cg_is_bytes_t(g_tc_vars[cv as i64].type_id) && cg_rt_may_be_param(g_tc_vars[cv as i64].type_id) {
                g_cg_pt_ok = false;
                return;
            }
            i += 1;
        }
    }
}

recursive fn cg_rt_walk(nid: u32) {
    if !g_cg_pt_ok || nid == NO_ID || nid >= g_ast_nodes.len { return; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_DOT && n.a != NO_ID && cg_pt_is_rootref_t(tc_get_node_ty(n.a)) &&
       g_ast_nodes[n.a as i64].kind != NK_IDENT {
        g_cg_pt_ok = false;
        return;
    }
    let nt = tc_get_node_ty(nid);
    if nt != NO_ID && cg_is_cache_ref(nt) {
        let is_ok_id = k == NK_IDENT && g_tc_nsym[nid as i64] != NO_ID &&
                       (cg_rt_in_fatparams(g_tc_nsym[nid as i64]) || g_cg_refalias_ep[g_tc_nsym[nid as i64] as i64] == g_cg_fn_ep);
        if !cg_handed_ref(nid) && !is_ok_id {
            g_cg_pt_ok = false;
            return;
        }
    }
    if k == NK_IDENT { cg_rt_check_var(g_tc_nsym[nid as i64]); return; }
    if k == NK_ASCAST {
        let tt = bce_cast_totype(nid);
        if cg_is_index_t(tt) { cg_rt_check_var(cg_ref_pool(tt)); }
        cg_rt_walk(n.a);
        return;
    }
    if k == NK_VARDECL {
        let dc = bce_vardecl_def_count(nid);
        var i: u32 = 0;
        while i < dc { cg_rt_check_var(bce_vardecl_def_at(nid, i)); i += 1; }
        let vd = g_ast_vardecls[n.b as i64];
        i = 0;
        while i < vd.inits_len { cg_rt_walk(g_ast_node_ids[(vd.inits_off + i) as i64]); i += 1; }
        return;
    }
    if k == NK_FORLOOP {
        cg_rt_check_var(g_tc_nsym[nid as i64]);
        if n.b < g_tc_for_idx.len { cg_rt_check_var(g_tc_for_idx[n.b as i64]); }
        let fd = g_ast_fors[n.b as i64];
        cg_rt_walk(fd.iter); cg_rt_walk(fd.body);
        return;
    }
    if k == NK_MATCHEXPR {
        cg_rt_walk(n.a);
        var i: u32 = 0;
        while i < n.c {
            let aidx = (n.b + i) as i64;
            if aidx < g_tc_arm_binder.len { cg_rt_check_var(g_tc_arm_binder[aidx]); }
            cg_rt_walk(g_ast_arms[aidx].body);
            i += 1;
        }
        return;
    }
    if k == NK_CALL {
        let cd = g_ast_calls[n.b as i64];
        if bce_has_cinfo(nid) {
            let ci = g_tc_calls[g_tc_naux[nid as i64] as i64];
            if !cg_val_args_cover_callee(nid, ci) {
                if n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_DOT { cg_rt_walk(g_ast_nodes[n.a as i64].a); }
                else { cg_rt_walk(n.a); }
            }
            var i: u32 = 0;
            while i < ci.fv_params_len { cg_rt_check_var(g_tc_var_ids[(ci.fv_params_off + i) as i64]); i += 1; }
            if ci.val_args_len > 0 {
                i = 0;
                while i < ci.val_args_len { cg_rt_walk(g_tc_call_args[(ci.val_args_off + i) as i64]); i += 1; }
            } else {
                i = 0;
                while i < cd.args_len { cg_rt_walk(g_ast_node_ids[(cd.args_off + i) as i64]); i += 1; }
            }
            if ci.fv_body != NO_ID { cg_rt_walk(ci.fv_body); }
        } else {
            if n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_DOT { cg_rt_walk(g_ast_nodes[n.a as i64].a); }
            else { cg_rt_walk(n.a); }
            var i: u32 = 0;
            while i < cd.args_len { cg_rt_walk(g_ast_node_ids[(cd.args_off + i) as i64]); i += 1; }
            let din = bce_call_defaultinit(nid);
            if din != NO_ID { cg_rt_walk(din); }
        }
        return;
    }
    if k == NK_BLOCK {
        var i: u32 = 0;
        while i < n.b { cg_rt_walk(g_ast_node_ids[(n.a + i) as i64]); i += 1; }
        cg_rt_walk(n.c);
    } else if k == NK_IFEXPR || k == NK_SLICEEXPR {
        cg_rt_walk(n.a); cg_rt_walk(n.b); cg_rt_walk(n.c);
    } else if k == NK_WHILE || k == NK_BINARY || k == NK_ASSIGN || k == NK_INDEX || k == NK_RANGEEXPR {
        cg_rt_walk(n.a); cg_rt_walk(n.b);
    } else if k == NK_LOOPEXPR || k == NK_EARLYBLOCK || k == NK_DEFER || k == NK_UNARY ||
              k == NK_DOT || k == NK_INCDEC || k == NK_BREAK {
        cg_rt_walk(n.a);
    } else if k == NK_INLINEBLOCK {
        cg_rt_walk(n.c);
    } else if k == NK_RETURN {
        var i: u32 = 0;
        while i < n.b { cg_rt_walk(g_ast_node_ids[(n.a + i) as i64]); i += 1; }
    } else if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG1) != 0 { cg_rt_walk(n.c); }
        else if (n.flags & NF_FLAG0) != 0 { cg_rt_walk(n.a); cg_rt_walk(n.b); }
        else { var i: u32 = 0; while i < n.b { cg_rt_walk(g_ast_node_ids[(n.a + i) as i64]); i += 1; } }
    } else if k == NK_STRUCTLIT {
        let sl = g_ast_slits[n.b as i64];
        cg_rt_walk(sl.spread);
        var i: u32 = 0;
        while i < sl.inits_len { cg_rt_walk(g_ast_inits[(sl.inits_off + i) as i64].val); i += 1; }
    }
}

fn cg_ref_tops_ok(sp: u32, farreturn: bool) -> bool {
    let spec = g_tc_specs[sp as i64];
    let si = g_cg_sinfo[sp as i64];
    var hasroots = false;
    var hasfat = false;
    var i: u32 = 0;
    while i < spec.argtypes_len {
        let pt = g_tc_type_ids[(spec.argtypes_off + i) as i64];
        if cg_pt_is_rootref_t(pt) { hasroots = true; }
        if cg_is_fat_ref(pt) { hasfat = true; }
        i += 1;
    }
    if hasroots && hasfat { return false; }
    i = 0;
    while i < si.fv_len {
        let fv = g_cg_sinfo_fvs[(si.fv_off + i) as i64];
        let ft = g_tc_vars[fv as i64].type_id;
        if ft != NO_ID && (cg_is_root(ft) || cg_pt_is_rootref_t(ft)) { return false; }
        i += 1;
    }
    g_cg_pt_fatp.clear();
    g_cg_pt_cls.clear();
    g_cg_pt_pointees.clear();
    var concrete = true;
    i = 0;
    while i < spec.params_len {
        let vid = g_tc_var_ids[(spec.params_off + i) as i64];
        let pt = g_tc_type_ids[(spec.argtypes_off + i) as i64];
        if !cg_is_fat_ref(pt) && !cg_pt_is_rootref_t(pt) { i += 1; continue; }
        let vd = g_tc_vars[vid as i64];
        if cg_pt_is_rootref_t(pt) && (vd.flags & VF_ISVAR) != 0 { return false; }
        if (vd.flags & VF_REFROOTKNOWN) == 0 || vd.ref_prov.roots.unknown || vd.ref_prov.roots.len != 1 {
            return false;
        }
        let alt0 = tc_roots_get(vd.ref_prov.roots, 0);
        if alt0.root == ROOT_STATIC || alt0.root == NO_ID || (alt0.flags & RAF_EXACT) == 0 {
            return false;
        }
        var ci: i64 = 0;
        while ci < g_cg_pt_cls.len {
            if g_cg_pt_cls[ci] == alt0.root { return false; }
            ci += 1;
        }
        g_cg_pt_cls.push(alt0.root);
        g_cg_pt_fatp.push(vid);
        if cg_pt_is_rootref_t(pt) {
            let inst = g_tc_sinsts[cg_si(g_ast_types[pt as i64].sub) as i64];
            var fi: u32 = 0;
            while fi < inst.ftypes_len {
                let ft = g_tc_type_ids[(inst.ftypes_off + fi) as i64];
                if ft != NO_ID && cg_is_resz(ft) { g_cg_pt_pointees.push(ft); }
                fi += 1;
            }
        } else {
            g_cg_pt_pointees.push(g_ast_types[pt as i64].sub);
        }
        if i >= spec.rootargs_len || (g_tc_root_args[(spec.rootargs_off + i) as i64].flags & RGF_CONCRETE) == 0 {
            concrete = false;
        }
        i += 1;
    }
    if g_cg_pt_fatp.len == 0 || (g_cg_pt_fatp.len > 1 && !concrete) { return false; }
    i = 0;
    while i < spec.argtypes_len { if cg_is_resz(g_tc_type_ids[(spec.argtypes_off + i) as i64]) { return false; } i += 1; }
    i = 0;
    while i < spec.rets_len { if cg_is_bytes_t(g_tc_type_ids[(spec.rets_off + i) as i64]) { return false; } i += 1; }
    if g_cg_fromid[sp as i64] != 0 || farreturn { return false; }
    i = 0;
    while i < si.fv_len {
        let fvd = g_tc_vars[g_cg_sinfo_fvs[(si.fv_off + i) as i64] as i64];
        if fvd.ru_mode != RU_NONE || (fvd.type_id != NO_ID && (cg_is_resz(fvd.type_id) || cg_is_fat_ref(fvd.type_id))) {
            return false;
        }
        i += 1;
    }
    g_cg_pt_ok = true;
    cg_rt_walk(spec.body);
    return g_cg_pt_ok;
}

fn cg_plan_top_classes(sp: u32) {
    g_cg_topown = false;
    g_cg_topglob = false;
    g_cg_topcap = false;
    g_cg_topdst = false;
    g_cg_reftops = false;
    let spec = g_tc_specs[sp as i64];
    let si = g_cg_sinfo[sp as i64];
    var fatparam = false;
    var fatfv = false;
    var capresz = false;
    g_cg_pt_globals = false;
    g_cg_pt_unknown = false;
    g_cg_pt_farret = false;

    var i: u32 = 0;
    while i < spec.params_len {
        let p = g_tc_var_ids[(spec.params_off + i) as i64];
        if g_cg_knownroot[p as i64] != NO_ID { g_cg_pt_globals = true; }
        else if cg_pt_carries_var(p) || cg_is_pool_param(sp, i) { fatparam = true; }
        i += 1;
    }
    i = 0;
    while i < si.fv_len {
        let fv = g_cg_sinfo_fvs[(si.fv_off + i) as i64];
        let fvd = g_tc_vars[fv as i64];
        if fvd.ru_mode != RU_NONE || cg_pt_carries_var(fv) { fatfv = true; }
        else if fvd.type_id != NO_ID && (cg_is_resz(fvd.type_id) || cg_is_root(fvd.type_id)) { capresz = true; }
        i += 1;
    }

    g_cg_pt_exits.clear();
    g_cg_pt_exits.push(spec.fn_id);
    cg_pt_collect_ibs(spec.body);
    cg_pt_walk(sp, spec.body);

    var nonfixedret = false;
    i = 0;
    while i < spec.rets_len {
        if cg_is_bytes_t(g_tc_type_ids[(spec.rets_off + i) as i64]) { nonfixedret = true; }
        i += 1;
    }
    g_cg_topown = !g_cg_pt_unknown;
    g_cg_topglob = g_cg_topown && !fatparam && !fatfv;
    g_cg_topcap = g_cg_topglob && capresz && !g_cg_pt_farret;
    g_cg_topdst = g_cg_topglob && !capresz && !g_cg_pt_globals && nonfixedret && !g_cg_pt_farret &&
                  g_cg_fromid[sp as i64] == 0;
    g_cg_reftops = !g_cg_topglob && cg_ref_tops_ok(sp, g_cg_pt_farret);
    g_cg_cachetops = g_cg_topown || g_cg_reftops;
}

// ============================================================================
// Named Result (NRVO) & Inlined Fixed-Result Binding
// ============================================================================

var g_cg_nr_top:    u32[>..<] = [];
var g_cg_nr_others: u32[>..<] = [];
var g_cg_nr_cand:   u32       = NO_ID;
var g_cg_nr_ok:     bool      = true;

fn cg_nr_consider(val: u32, top_base: i64) {
    if val != NO_ID && g_ast_nodes[val as i64].kind == NK_IDENT {
        let vid = g_tc_nsym[val as i64];
        var in_top = false;
        var i = top_base;
        while i < g_cg_nr_top.len { if g_cg_nr_top[i] == vid { in_top = true; break; } i += 1; }
        if in_top {
            if g_cg_nr_cand != NO_ID && g_cg_nr_cand != vid { g_cg_nr_ok = false; }
            if g_cg_nr_cand == NO_ID { g_cg_nr_cand = vid; }
            return;
        }
    }
    g_cg_nr_others.push(val);
}

recursive fn cg_nr_walk(nid: u32, target_fn: u32, nrets: u32, ridx: u32, top_base: i64) {
    if nid == NO_ID || nid >= g_ast_nodes.len { return; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_RETURN && g_tc_naux[nid as i64] == target_fn {
        if n.b != nrets { g_cg_nr_ok = false; }
        else { cg_nr_consider(g_ast_node_ids[(n.a + ridx) as i64], top_base); }
    }
    if k == NK_BLOCK {
        var i: u32 = 0;
        while i < n.b { cg_nr_walk(g_ast_node_ids[(n.a + i) as i64], target_fn, nrets, ridx, top_base); i += 1; }
        cg_nr_walk(n.c, target_fn, nrets, ridx, top_base);
    } else if k == NK_IFEXPR || k == NK_SLICEEXPR {
        cg_nr_walk(n.a, target_fn, nrets, ridx, top_base);
        cg_nr_walk(n.b, target_fn, nrets, ridx, top_base);
        cg_nr_walk(n.c, target_fn, nrets, ridx, top_base);
    } else if k == NK_WHILE || k == NK_BINARY || k == NK_ASSIGN || k == NK_INDEX || k == NK_RANGEEXPR {
        cg_nr_walk(n.a, target_fn, nrets, ridx, top_base);
        cg_nr_walk(n.b, target_fn, nrets, ridx, top_base);
    } else if k == NK_LOOPEXPR || k == NK_EARLYBLOCK || k == NK_DEFER || k == NK_UNARY || k == NK_ASCAST ||
              k == NK_DOT || k == NK_INCDEC || k == NK_BREAK {
        cg_nr_walk(n.a, target_fn, nrets, ridx, top_base);
    } else if k == NK_INLINEBLOCK {
        cg_nr_walk(n.c, target_fn, nrets, ridx, top_base);
    } else if k == NK_FORLOOP {
        let fd = g_ast_fors[n.b as i64];
        cg_nr_walk(fd.iter, target_fn, nrets, ridx, top_base);
        cg_nr_walk(fd.body, target_fn, nrets, ridx, top_base);
    } else if k == NK_MATCHEXPR {
        cg_nr_walk(n.a, target_fn, nrets, ridx, top_base);
        var i: u32 = 0;
        while i < n.c { cg_nr_walk(g_ast_arms[(n.b + i) as i64].body, target_fn, nrets, ridx, top_base); i += 1; }
    } else if k == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        var i: u32 = 0;
        while i < vd.inits_len { cg_nr_walk(g_ast_node_ids[(vd.inits_off + i) as i64], target_fn, nrets, ridx, top_base); i += 1; }
    } else if k == NK_RETURN {
        var i: u32 = 0;
        while i < n.b { cg_nr_walk(g_ast_node_ids[(n.a + i) as i64], target_fn, nrets, ridx, top_base); i += 1; }
    } else if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG1) != 0 { cg_nr_walk(n.c, target_fn, nrets, ridx, top_base); }
        else if (n.flags & NF_FLAG0) != 0 {
            cg_nr_walk(n.a, target_fn, nrets, ridx, top_base);
            cg_nr_walk(n.b, target_fn, nrets, ridx, top_base);
        } else {
            var i: u32 = 0;
            while i < n.b { cg_nr_walk(g_ast_node_ids[(n.a + i) as i64], target_fn, nrets, ridx, top_base); i += 1; }
        }
    } else if k == NK_STRUCTLIT {
        let sl = g_ast_slits[n.b as i64];
        cg_nr_walk(sl.spread, target_fn, nrets, ridx, top_base);
        var i: u32 = 0;
        while i < sl.inits_len { cg_nr_walk(g_ast_inits[(sl.inits_off + i) as i64].val, target_fn, nrets, ridx, top_base); i += 1; }
    } else if k == NK_CALL {
        let cd = g_ast_calls[n.b as i64];
        if bce_has_cinfo(nid) {
            let ci = g_tc_calls[g_tc_naux[nid as i64] as i64];
            if !cg_val_args_cover_callee(nid, ci) {
                if n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_DOT {
                    cg_nr_walk(g_ast_nodes[n.a as i64].a, target_fn, nrets, ridx, top_base);
                } else {
                    cg_nr_walk(n.a, target_fn, nrets, ridx, top_base);
                }
            }
            if ci.val_args_len > 0 {
                var i: u32 = 0;
                while i < ci.val_args_len { cg_nr_walk(g_tc_call_args[(ci.val_args_off + i) as i64], target_fn, nrets, ridx, top_base); i += 1; }
            } else {
                var i: u32 = 0;
                while i < cd.args_len { cg_nr_walk(g_ast_node_ids[(cd.args_off + i) as i64], target_fn, nrets, ridx, top_base); i += 1; }
            }
            if ci.fv_body != NO_ID { cg_nr_walk(ci.fv_body, target_fn, nrets, ridx, top_base); }
        } else {
            if n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_DOT {
                cg_nr_walk(g_ast_nodes[n.a as i64].a, target_fn, nrets, ridx, top_base);
            } else {
                cg_nr_walk(n.a, target_fn, nrets, ridx, top_base);
            }
            var i: u32 = 0;
            while i < cd.args_len { cg_nr_walk(g_ast_node_ids[(cd.args_off + i) as i64], target_fn, nrets, ridx, top_base); i += 1; }
            let din = bce_call_defaultinit(nid);
            if din != NO_ID { cg_nr_walk(din, target_fn, nrets, ridx, top_base); }
        }
    }
}

fn cg_named_result(fnbody: u32, target_fn: u32, nrets: u32, ridx: u32) -> u32 {
    if fnbody == NO_ID { return NO_ID; }
    let top_base = g_cg_nr_top.len;
    let oth_base = g_cg_nr_others.len;
    let bn = g_ast_nodes[fnbody as i64];
    var i: u32 = 0;
    while i < bn.b {
        let st = g_ast_node_ids[(bn.a + i) as i64];
        if g_ast_nodes[st as i64].kind == NK_VARDECL && bce_vardecl_def_count(st) == 1 {
            let dv = bce_vardecl_def_at(st, 0);
            if dv != NO_ID { g_cg_nr_top.push(dv); }
        }
        i += 1;
    }
    g_cg_nr_cand = NO_ID;
    g_cg_nr_ok = true;
    cg_nr_walk(fnbody, target_fn, nrets, ridx, top_base);
    if bn.c != NO_ID && nrets == 1 {
        let tt = tc_get_node_ty(bn.c);
        if tt != NO_ID && g_ast_types[tt as i64].kind != TY_VOID { cg_nr_consider(bn.c, top_base); }
    }
    var res = NO_ID;
    if g_cg_nr_ok && g_cg_nr_cand != NO_ID {
        var reach = false;
        var oi = oth_base;
        while oi < g_cg_nr_others.len {
            if tc_may_reach_local(g_cg_nr_others[oi], g_cg_nr_cand) { reach = true; break; }
            oi += 1;
        }
        if !reach { res = g_cg_nr_cand; }
    }
    if g_cg_nr_top.len > top_base { g_cg_nr_top.pop_n(g_cg_nr_top.len - top_base); }
    if g_cg_nr_others.len > oth_base { g_cg_nr_others.pop_n(g_cg_nr_others.len - oth_base); }
    return res;
}

fn cg_detect_nrvo(sp: u32) {
    let spec = g_tc_specs[sp as i64];
    var j: u32 = 0;
    while j < spec.rets_len {
        let rt = g_tc_type_ids[(spec.rets_off + j) as i64];
        if !cg_is_bytes_t(rt) { j += 1; continue; }
        let cand = cg_named_result(spec.body, spec.fn_id, spec.rets_len, j);
        if cand != NO_ID && g_cg_nrvo[cand as i64].ep != g_cg_fn_ep {
            let ct = g_tc_vars[cand as i64].type_id;
            let same = cg_teq(ct, rt);
            let rzarr = cg_is_resz(ct) && g_ast_types[ct as i64].kind == TY_ARRAY &&
                        g_ast_types[rt as i64].kind == TY_ARRAY && g_ast_types[rt as i64].akind == AK_VAR &&
                        cg_teq(g_ast_types[ct as i64].sub, g_ast_types[rt as i64].sub);
            if same || rzarr {
                var nd = CgNrvoDest { ep: g_cg_fn_ep, stk: cg_cat_si("k_dst", j) };
                if rzarr {
                    nd.prefix = true;
                    nd.ls = cg_len_store(rt);
                } else {
                    nd.lenlv = cg_cat_s_str_s("(*k_rl", cg_str_i64(j), ")");
                    nd.fo = cg_is_frame_obj(ct);
                }
                g_cg_nrvo[cand as i64] = nd;
            }
        }
        j += 1;
    }
}

fn cg_open_ib_nrvo(ib_nid: u32, d: CgDst) -> u32 {
    if d.k != DK_STACK { return NO_ID; }
    let ib = g_ast_nodes[ib_nid as i64];
    if ib.b == NO_ID || g_tc_specs[ib.b as i64].rets_len != 1 { return NO_ID; }
    let vd = cg_named_result(ib.c, ib.a, 1, 0);
    if vd == NO_ID || g_cg_nrvo[vd as i64].ep == g_cg_fn_ep { return NO_ID; }
    let ct = g_tc_vars[vd as i64].type_id;
    if !cg_is_bytes_t(ct) { return NO_ID; }
    var nd = CgNrvoDest { ep: g_cg_fn_ep, stk: d.s, inlined: true };
    if !cg_is_resz(ct) {
        if d.lenlv.len > 0 || d.t == NO_ID || !cg_teq(ct, d.t) { return NO_ID; }
        g_cg_nrvo[vd as i64] = nd;
        return vd;
    }
    if d.lenlv.len > 0 {
        if d.t == NO_ID { return NO_ID; }
        let elems = g_ast_types[ct as i64].kind == TY_ARRAY && g_ast_types[d.t as i64].kind == TY_ARRAY &&
                    (cg_is_resz(d.t) || g_ast_types[d.t as i64].akind == AK_VAR) &&
                    cg_teq(g_ast_types[ct as i64].sub, g_ast_types[d.t as i64].sub);
        if !cg_teq(ct, d.t) && !elems { return NO_ID; }
        nd.lenlv = d.lenlv;
        nd.fo = cg_is_frame_obj(ct);
    } else {
        var at = g_tc_type_ids[g_tc_specs[ib.b as i64].rets_off as i64];
        if at == NO_ID || g_ast_types[at as i64].kind != TY_ARRAY || g_ast_types[at as i64].akind != AK_VAR {
            return NO_ID;
        }
        if d.t != NO_ID {
            if g_ast_types[d.t as i64].kind != TY_ARRAY || g_ast_types[d.t as i64].akind != AK_VAR ||
               !cg_teq(g_ast_types[d.t as i64].sub, g_ast_types[at as i64].sub) {
                return NO_ID;
            }
            at = d.t;
        }
        if g_ast_types[ct as i64].kind != TY_ARRAY || !cg_teq(g_ast_types[ct as i64].sub, g_ast_types[at as i64].sub) {
            return NO_ID;
        }
        nd.prefix = true;
        nd.ls = cg_len_store(at);
    }
    g_cg_nrvo[vd as i64] = nd;
    return vd;
}

var g_cg_ibf_inner:  u32[>..<] = [];
var g_cg_ibf_unsafe: bool      = false;

recursive fn cg_ibf_walk(nid: u32, base: i64) {
    if g_cg_ibf_unsafe || nid == NO_ID || nid >= g_ast_nodes.len { return; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_DEFER { g_cg_ibf_unsafe = true; return; }
    if k == NK_RETURN {
        let rfn = g_tc_naux[nid as i64];
        var found = false;
        var i = base;
        while i < g_cg_ibf_inner.len { if g_cg_ibf_inner[i] == rfn { found = true; break; } i += 1; }
        if !found { g_cg_ibf_unsafe = true; return; }
    }
    if k == NK_INLINEBLOCK {
        g_cg_ibf_inner.push(n.a);
        cg_ibf_walk(n.c, base);
        g_cg_ibf_inner.pop();
        return;
    }
    if k == NK_BLOCK {
        var i: u32 = 0;
        while i < n.b { cg_ibf_walk(g_ast_node_ids[(n.a + i) as i64], base); i += 1; }
        cg_ibf_walk(n.c, base);
    } else if k == NK_IFEXPR || k == NK_SLICEEXPR {
        cg_ibf_walk(n.a, base); cg_ibf_walk(n.b, base); cg_ibf_walk(n.c, base);
    } else if k == NK_WHILE || k == NK_BINARY || k == NK_ASSIGN || k == NK_INDEX || k == NK_RANGEEXPR {
        cg_ibf_walk(n.a, base); cg_ibf_walk(n.b, base);
    } else if k == NK_LOOPEXPR || k == NK_EARLYBLOCK || k == NK_UNARY || k == NK_ASCAST ||
              k == NK_DOT || k == NK_INCDEC || k == NK_BREAK {
        cg_ibf_walk(n.a, base);
    } else if k == NK_FORLOOP {
        let fd = g_ast_fors[n.b as i64]; cg_ibf_walk(fd.iter, base); cg_ibf_walk(fd.body, base);
    } else if k == NK_MATCHEXPR {
        cg_ibf_walk(n.a, base);
        var i: u32 = 0;
        while i < n.c { cg_ibf_walk(g_ast_arms[(n.b + i) as i64].body, base); i += 1; }
    } else if k == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        var i: u32 = 0;
        while i < vd.inits_len { cg_ibf_walk(g_ast_node_ids[(vd.inits_off + i) as i64], base); i += 1; }
    } else if k == NK_RETURN {
        var i: u32 = 0;
        while i < n.b { cg_ibf_walk(g_ast_node_ids[(n.a + i) as i64], base); i += 1; }
    } else if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG1) != 0 { cg_ibf_walk(n.c, base); }
        else if (n.flags & NF_FLAG0) != 0 { cg_ibf_walk(n.a, base); cg_ibf_walk(n.b, base); }
        else { var i: u32 = 0; while i < n.b { cg_ibf_walk(g_ast_node_ids[(n.a + i) as i64], base); i += 1; } }
    } else if k == NK_STRUCTLIT {
        let sl = g_ast_slits[n.b as i64];
        cg_ibf_walk(sl.spread, base);
        var i: u32 = 0;
        while i < sl.inits_len { cg_ibf_walk(g_ast_inits[(sl.inits_off + i) as i64].val, base); i += 1; }
    } else if k == NK_CALL {
        let cd = g_ast_calls[n.b as i64];
        if bce_has_cinfo(nid) {
            let ci = g_tc_calls[g_tc_naux[nid as i64] as i64];
            if !cg_val_args_cover_callee(nid, ci) {
                if n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_DOT { cg_ibf_walk(g_ast_nodes[n.a as i64].a, base); }
                else { cg_ibf_walk(n.a, base); }
            }
            if ci.val_args_len > 0 {
                var i: u32 = 0;
                while i < ci.val_args_len { cg_ibf_walk(g_tc_call_args[(ci.val_args_off + i) as i64], base); i += 1; }
            } else {
                var i: u32 = 0;
                while i < cd.args_len { cg_ibf_walk(g_ast_node_ids[(cd.args_off + i) as i64], base); i += 1; }
            }
            if ci.fv_body != NO_ID { cg_ibf_walk(ci.fv_body, base); }
        } else {
            if n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_DOT { cg_ibf_walk(g_ast_nodes[n.a as i64].a, base); }
            else { cg_ibf_walk(n.a, base); }
            var i: u32 = 0;
            while i < cd.args_len { cg_ibf_walk(g_ast_node_ids[(cd.args_off + i) as i64], base); i += 1; }
            let din = bce_call_defaultinit(nid);
            if din != NO_ID { cg_ibf_walk(din, base); }
        }
    }
}

fn cg_open_ib_fixed(ib_nid: u32, d: CgDst) -> u32 {
    if d.k != DK_LVALUE || !d.fresh || d.pool || d.t == NO_ID ||
       !cg_ptr_abi(d.t) || cg_needs_result_location(d.t) {
        return NO_ID;
    }
    let ib = g_ast_nodes[ib_nid as i64];
    if ib.b == NO_ID { return NO_ID; }
    let sp = g_tc_specs[ib.b as i64];
    if sp.rets_len != 1 || !cg_teq(g_tc_type_ids[sp.rets_off as i64], d.t) { return NO_ID; }
    let vid = cg_named_result(ib.c, ib.a, 1, 0);
    if vid == NO_ID { return NO_ID; }
    let vd = g_tc_vars[vid as i64];
    if vd.type_id == NO_ID || !cg_teq(vd.type_id, d.t) ||
       g_cg_ibfixed_ep[vid as i64] == g_cg_fn_ep ||
       g_cg_refalias_ep[vid as i64] == g_cg_fn_ep || vd.ru_mode != RU_NONE {
        return NO_ID;
    }
    let base = g_cg_ibf_inner.len;
    g_cg_ibf_inner.push(ib.a);
    g_cg_ibf_unsafe = false;
    cg_ibf_walk(ib.c, base);
    g_cg_ibf_inner.pop_n(g_cg_ibf_inner.len - base);
    if g_cg_ibf_unsafe { return NO_ID; }
    g_cg_ibfixed_ep[vid as i64] = g_cg_fn_ep;
    g_cg_ibfixed[vid as i64] = d.s;
    return vid;
}

// ============================================================================
// Copy Elision Analyses (`SingleUses`, `ParamUnwritten`, `ConsumedParam`,
// `MovableArg`, `DiesAtCall`, `StableArg`)
// ============================================================================

struct CgSuEntry {
    ep:       u32 = 0,
    n:        i32 = 0,
    id_nid:   u32 = NO_ID,
    useloop:  i32 = 0,
    declloop: i32 = 0,
}

var g_cg_su_done:    u8[>..<]        = [];
var g_cg_su_off:     u32[>..<]       = [];
var g_cg_su_len:     u32[>..<]       = [];
var g_cg_su_ids:     u32[>..<]       = [];
var g_cg_su_ep:      u32             = 0;
var g_cg_su_vars:    CgSuEntry[>..<] = [];
var g_cg_su_touched: u32[>..<]       = [];
var g_cg_su_loops:   i32             = 0;

var g_cg_unw_done: u8[>..<]  = [];
var g_cg_unw_off:  u32[>..<] = [];
var g_cg_unw_len:  u32[>..<] = [];
var g_cg_unw_bits: u8[>..<]  = [];

var g_cg_cons_state: u8[>..<]  = []; // 0=unvisited, 1=in-progress, 2=done
var g_cg_cons_off:   u32[>..<] = [];
var g_cg_cons_len:   u32[>..<] = [];
var g_cg_cons_vars:  u32[>..<] = [];
var g_cg_cons_tmp:   u32[>..<] = [];
var g_cg_cons_args:  u32[>..<] = [];

fn cg_su_touch(vid: u32) {
    if vid == NO_ID || vid >= g_cg_su_vars.len { return; }
    if g_cg_su_vars[vid as i64].ep != g_cg_su_ep {
        g_cg_su_vars[vid as i64] = CgSuEntry { ep: g_cg_su_ep };
        g_cg_su_touched.push(vid);
    }
}

recursive fn cg_su_walk(nid: u32, lp: i32, hidden: bool) {
    if nid == NO_ID || nid >= g_ast_nodes.len { return; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_IDENT {
        let vid = g_tc_nsym[nid as i64];
        if vid != NO_ID && vid < g_cg_su_vars.len {
            cg_su_touch(vid);
            g_cg_su_vars[vid as i64].n += if hidden { 2 } else { 1 };
            g_cg_su_vars[vid as i64].id_nid = nid;
            g_cg_su_vars[vid as i64].useloop = lp;
        }
        return;
    }
    if k == NK_VARDECL {
        let dc = bce_vardecl_def_count(nid);
        var i: u32 = 0;
        while i < dc {
            let dv = bce_vardecl_def_at(nid, i);
            if dv != NO_ID && dv < g_cg_su_vars.len {
                cg_su_touch(dv);
                g_cg_su_vars[dv as i64].declloop = lp;
            }
            i += 1;
        }
        let vd = g_ast_vardecls[n.b as i64];
        i = 0;
        while i < vd.inits_len { cg_su_walk(g_ast_node_ids[(vd.inits_off + i) as i64], lp, hidden); i += 1; }
        return;
    }
    if k == NK_MATCHEXPR {
        cg_su_walk(n.a, lp, hidden);
        var i: u32 = 0;
        while i < n.c {
            let aidx = (n.b + i) as i64;
            if aidx < g_tc_arm_binder.len && g_tc_arm_binder[aidx] != NO_ID {
                let bv = g_tc_arm_binder[aidx];
                cg_su_touch(bv);
                g_cg_su_vars[bv as i64].declloop = lp;
            }
            cg_su_walk(g_ast_arms[aidx].body, lp, hidden);
            i += 1;
        }
        return;
    }
    if k == NK_WHILE {
        g_cg_su_loops += 1;
        let inner = g_cg_su_loops;
        cg_su_walk(n.a, inner, hidden);
        cg_su_walk(n.b, inner, hidden);
        return;
    }
    if k == NK_LOOPEXPR {
        g_cg_su_loops += 1;
        let inner = g_cg_su_loops;
        cg_su_walk(n.a, inner, hidden);
        return;
    }
    if k == NK_FORLOOP {
        g_cg_su_loops += 1;
        let inner = g_cg_su_loops;
        let vd = g_tc_nsym[nid as i64];
        if vd != NO_ID && vd < g_cg_su_vars.len { cg_su_touch(vd); g_cg_su_vars[vd as i64].declloop = inner; }
        if n.b < g_tc_for_idx.len && g_tc_for_idx[n.b as i64] != NO_ID {
            let iv = g_tc_for_idx[n.b as i64];
            cg_su_touch(iv);
            g_cg_su_vars[iv as i64].declloop = inner;
        }
        let fd = g_ast_fors[n.b as i64];
        cg_su_walk(fd.iter, inner, hidden);
        cg_su_walk(fd.body, inner, hidden);
        return;
    }
    if k == NK_DEFER { cg_su_walk(n.a, lp, true); return; }
    if k == NK_FUNVAL || k == NK_FNDECL { return; }
    if k == NK_BLOCK {
        var i: u32 = 0;
        while i < n.b { cg_su_walk(g_ast_node_ids[(n.a + i) as i64], lp, hidden); i += 1; }
        cg_su_walk(n.c, lp, hidden);
    } else if k == NK_IFEXPR || k == NK_SLICEEXPR {
        cg_su_walk(n.a, lp, hidden); cg_su_walk(n.b, lp, hidden); cg_su_walk(n.c, lp, hidden);
    } else if k == NK_BINARY || k == NK_ASSIGN || k == NK_INDEX || k == NK_RANGEEXPR {
        cg_su_walk(n.a, lp, hidden); cg_su_walk(n.b, lp, hidden);
    } else if k == NK_EARLYBLOCK || k == NK_UNARY || k == NK_ASCAST || k == NK_DOT || k == NK_INCDEC || k == NK_BREAK {
        cg_su_walk(n.a, lp, hidden);
    } else if k == NK_INLINEBLOCK {
        cg_su_walk(n.c, lp, hidden);
    } else if k == NK_RETURN {
        var i: u32 = 0;
        while i < n.b { cg_su_walk(g_ast_node_ids[(n.a + i) as i64], lp, hidden); i += 1; }
    } else if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG1) != 0 { cg_su_walk(n.c, lp, hidden); }
        else if (n.flags & NF_FLAG0) != 0 { cg_su_walk(n.a, lp, hidden); cg_su_walk(n.b, lp, hidden); }
        else { var i: u32 = 0; while i < n.b { cg_su_walk(g_ast_node_ids[(n.a + i) as i64], lp, hidden); i += 1; } }
    } else if k == NK_STRUCTLIT {
        let sl = g_ast_slits[n.b as i64];
        cg_su_walk(sl.spread, lp, hidden);
        var i: u32 = 0;
        while i < sl.inits_len { cg_su_walk(g_ast_inits[(sl.inits_off + i) as i64].val, lp, hidden); i += 1; }
    } else if k == NK_CALL {
        let cd = g_ast_calls[n.b as i64];
        if bce_has_cinfo(nid) {
            let ci = g_tc_calls[g_tc_naux[nid as i64] as i64];
            if !cg_val_args_cover_callee(nid, ci) {
                if n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_DOT { cg_su_walk(g_ast_nodes[n.a as i64].a, lp, hidden); }
                else { cg_su_walk(n.a, lp, hidden); }
            }
            if ci.val_args_len > 0 {
                var i: u32 = 0;
                while i < ci.val_args_len { cg_su_walk(g_tc_call_args[(ci.val_args_off + i) as i64], lp, hidden); i += 1; }
            } else {
                var i: u32 = 0;
                while i < cd.args_len { cg_su_walk(g_ast_node_ids[(cd.args_off + i) as i64], lp, hidden); i += 1; }
            }
            if ci.fv_body != NO_ID { cg_su_walk(ci.fv_body, lp, hidden); }
        } else {
            if n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_DOT { cg_su_walk(g_ast_nodes[n.a as i64].a, lp, hidden); }
            else { cg_su_walk(n.a, lp, hidden); }
            var i: u32 = 0;
            while i < cd.args_len { cg_su_walk(g_ast_node_ids[(cd.args_off + i) as i64], lp, hidden); i += 1; }
            let din = bce_call_defaultinit(nid);
            if din != NO_ID { cg_su_walk(din, lp, hidden); }
        }
    }
}

fn cg_single_uses_ensure(sp: u32) {
    while g_cg_su_done.len < g_tc_specs.len {
        g_cg_su_done.push(0);
        g_cg_su_off.push(0);
        g_cg_su_len.push(0);
    }
    if g_cg_su_done[sp as i64] != 0 { return; }
    g_cg_su_done[sp as i64] = 1;
    while g_cg_su_vars.len < g_tc_vars.len { g_cg_su_vars.push(CgSuEntry {}); }
    g_cg_su_ep += 1;
    g_cg_su_touched.clear();
    g_cg_su_loops = 0;
    let body = g_tc_specs[sp as i64].body;
    if body != NO_ID { cg_su_walk(body, 0, false); }
    let off = g_cg_su_ids.len as u32;
    var i: i64 = 0;
    while i < g_cg_su_touched.len {
        let e = g_cg_su_vars[g_cg_su_touched[i] as i64];
        if e.n == 1 && e.useloop == e.declloop && e.id_nid != NO_ID {
            g_cg_su_ids.push(e.id_nid);
        }
        i += 1;
    }
    g_cg_su_off[sp as i64] = off;
    g_cg_su_len[sp as i64] = (g_cg_su_ids.len as u32) - off;
}

fn cg_is_single_use(sp: u32, ident_nid: u32) -> bool {
    cg_single_uses_ensure(sp);
    let off = g_cg_su_off[sp as i64];
    let len = g_cg_su_len[sp as i64];
    var i: u32 = 0;
    while i < len {
        if g_cg_su_ids[(off + i) as i64] == ident_nid { return true; }
        i += 1;
    }
    return false;
}

fn cg_builds_at_location(sp: u32) -> bool {
    let spec = g_tc_specs[sp as i64];
    var i: u32 = 0;
    while i < spec.rets_len {
        if cg_needs_result_location(g_tc_type_ids[(spec.rets_off + i) as i64]) { return true; }
        i += 1;
    }
    return false;
}

recursive fn cg_cons_walk(sp: u32, nid: u32, fbase: i64) {
    if nid == NO_ID || nid >= g_ast_nodes.len { return; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_FUNVAL || k == NK_FNDECL || k == NK_DEFER { return; }
    if k == NK_CALL {
        let bi = g_tc_nbi[nid as i64];
        let csym = g_tc_nsym[nid as i64];
        if csym != NO_ID && csym < g_tc_specs.len && bi == B_NONE &&
           (g_ast_fns[g_tc_specs[csym as i64].fn_id as i64].flags & FNF_EXTERN) == 0 {
            let cspec = g_tc_specs[csym as i64];
            let ab = g_cg_cons_args.len;
            cg_call_arg_nodes(nid, cspec.params_len, g_cg_cons_args);
            var i: u32 = 0;
            while i < cspec.params_len {
                let an = g_cg_cons_args[ab + i];
                if an != NO_ID && g_ast_nodes[an as i64].kind == NK_IDENT {
                    let av = g_tc_nsym[an as i64];
                    let p = g_tc_var_ids[(cspec.params_off + i) as i64];
                    if av != NO_ID && p != NO_ID && (g_tc_vars[av as i64].flags & VF_ISPARAM) != 0 &&
                       (g_tc_vars[av as i64].flags & VF_ISVAR) == 0 &&
                       cg_ptr_abi(g_tc_type_ids[(cspec.argtypes_off + i) as i64]) &&
                       cg_is_single_use(sp, an) {
                        let sp_rec = g_tc_specs[sp as i64];
                        var is_ours = false;
                        var pi: u32 = 0;
                        while pi < sp_rec.params_len {
                            if g_tc_var_ids[(sp_rec.params_off + pi) as i64] == av { is_ours = true; break; }
                            pi += 1;
                        }
                        if is_ours && ((g_tc_vars[p as i64].flags & VF_ISVAR) != 0 || cg_consumed_param(csym, p)) {
                            var dup = false;
                            var fi = fbase;
                            while fi < g_cg_cons_tmp.len { if g_cg_cons_tmp[fi] == av { dup = true; break; } fi += 1; }
                            if !dup { g_cg_cons_tmp.push(av); }
                        }
                    }
                }
                i += 1;
            }
            g_cg_cons_args.pop_n(g_cg_cons_args.len - ab);
        }
        let cd = g_ast_calls[n.b as i64];
        if bce_has_cinfo(nid) {
            let ci = g_tc_calls[g_tc_naux[nid as i64] as i64];
            if !cg_val_args_cover_callee(nid, ci) {
                if n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_DOT { cg_cons_walk(sp, g_ast_nodes[n.a as i64].a, fbase); }
                else { cg_cons_walk(sp, n.a, fbase); }
            }
            if ci.val_args_len > 0 {
                var i: u32 = 0;
                while i < ci.val_args_len { cg_cons_walk(sp, g_tc_call_args[(ci.val_args_off + i) as i64], fbase); i += 1; }
            } else {
                var i: u32 = 0;
                while i < cd.args_len { cg_cons_walk(sp, g_ast_node_ids[(cd.args_off + i) as i64], fbase); i += 1; }
            }
            if ci.fv_body != NO_ID { cg_cons_walk(sp, ci.fv_body, fbase); }
        } else {
            if n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_DOT { cg_cons_walk(sp, g_ast_nodes[n.a as i64].a, fbase); }
            else { cg_cons_walk(sp, n.a, fbase); }
            var i: u32 = 0;
            while i < cd.args_len { cg_cons_walk(sp, g_ast_node_ids[(cd.args_off + i) as i64], fbase); i += 1; }
            let din = bce_call_defaultinit(nid);
            if din != NO_ID { cg_cons_walk(sp, din, fbase); }
        }
        return;
    }
    if k == NK_BLOCK {
        var i: u32 = 0;
        while i < n.b { cg_cons_walk(sp, g_ast_node_ids[(n.a + i) as i64], fbase); i += 1; }
        cg_cons_walk(sp, n.c, fbase);
    } else if k == NK_IFEXPR || k == NK_SLICEEXPR {
        cg_cons_walk(sp, n.a, fbase); cg_cons_walk(sp, n.b, fbase); cg_cons_walk(sp, n.c, fbase);
    } else if k == NK_WHILE || k == NK_BINARY || k == NK_ASSIGN || k == NK_INDEX || k == NK_RANGEEXPR {
        cg_cons_walk(sp, n.a, fbase); cg_cons_walk(sp, n.b, fbase);
    } else if k == NK_LOOPEXPR || k == NK_EARLYBLOCK || k == NK_UNARY || k == NK_ASCAST ||
              k == NK_DOT || k == NK_INCDEC || k == NK_BREAK {
        cg_cons_walk(sp, n.a, fbase);
    } else if k == NK_INLINEBLOCK {
        cg_cons_walk(sp, n.c, fbase);
    } else if k == NK_FORLOOP {
        let fd = g_ast_fors[n.b as i64]; cg_cons_walk(sp, fd.iter, fbase); cg_cons_walk(sp, fd.body, fbase);
    } else if k == NK_MATCHEXPR {
        cg_cons_walk(sp, n.a, fbase);
        var i: u32 = 0;
        while i < n.c { cg_cons_walk(sp, g_ast_arms[(n.b + i) as i64].body, fbase); i += 1; }
    } else if k == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        var i: u32 = 0;
        while i < vd.inits_len { cg_cons_walk(sp, g_ast_node_ids[(vd.inits_off + i) as i64], fbase); i += 1; }
    } else if k == NK_RETURN {
        var i: u32 = 0;
        while i < n.b { cg_cons_walk(sp, g_ast_node_ids[(n.a + i) as i64], fbase); i += 1; }
    } else if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG1) != 0 { cg_cons_walk(sp, n.c, fbase); }
        else if (n.flags & NF_FLAG0) != 0 { cg_cons_walk(sp, n.a, fbase); cg_cons_walk(sp, n.b, fbase); }
        else { var i: u32 = 0; while i < n.b { cg_cons_walk(sp, g_ast_node_ids[(n.a + i) as i64], fbase); i += 1; } }
    } else if k == NK_STRUCTLIT {
        let sl = g_ast_slits[n.b as i64];
        cg_cons_walk(sp, sl.spread, fbase);
        var i: u32 = 0;
        while i < sl.inits_len { cg_cons_walk(sp, g_ast_inits[(sl.inits_off + i) as i64].val, fbase); i += 1; }
    }
}

recursive fn cg_consumed_param(sp: u32, vid: u32) -> bool {
    if sp == NO_ID || vid == NO_ID { return false; }
    let spec = g_tc_specs[sp as i64];
    let vd = g_tc_vars[vid as i64];
    if spec.body == NO_ID || (vd.flags & VF_ISVAR) != 0 || (vd.flags & VF_ISPARAM) == 0 { return false; }
    while g_cg_cons_state.len < g_tc_specs.len {
        g_cg_cons_state.push(0);
        g_cg_cons_off.push(0);
        g_cg_cons_len.push(0);
    }
    let st = g_cg_cons_state[sp as i64];
    if st == 1 { return false; }
    if st == 0 {
        g_cg_cons_state[sp as i64] = 1;
        cg_single_uses_ensure(sp);
        let fbase = g_cg_cons_tmp.len;
        cg_cons_walk(sp, spec.body, fbase);
        let off = g_cg_cons_vars.len as u32;
        var i = fbase;
        while i < g_cg_cons_tmp.len { g_cg_cons_vars.push(g_cg_cons_tmp[i]); i += 1; }
        g_cg_cons_tmp.pop_n(g_cg_cons_tmp.len - fbase);
        g_cg_cons_off[sp as i64] = off;
        g_cg_cons_len[sp as i64] = (g_cg_cons_vars.len as u32) - off;
        g_cg_cons_state[sp as i64] = 2;
    }
    let off = g_cg_cons_off[sp as i64];
    let len = g_cg_cons_len[sp as i64];
    var i: u32 = 0;
    while i < len {
        if g_cg_cons_vars[(off + i) as i64] == vid { return true; }
        i += 1;
    }
    return false;
}

recursive fn cg_unw_walk(sp: u32, nid: u32, boff: u32) {
    if nid == NO_ID || nid >= g_ast_nodes.len { return; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_ASSIGN || k == NK_INCDEC || (k == NK_UNARY && n.op == TK_BITAND) {
        let rv = cg_root_var(n.a);
        if rv != NO_ID {
            let spec = g_tc_specs[sp as i64];
            var p: u32 = 0;
            while p < spec.params_len {
                if g_tc_var_ids[(spec.params_off + p) as i64] == rv {
                    g_cg_unw_bits[(boff + p) as i64] = 0;
                }
                p += 1;
            }
        }
    }
    if k == NK_BLOCK {
        var i: u32 = 0;
        while i < n.b { cg_unw_walk(sp, g_ast_node_ids[(n.a + i) as i64], boff); i += 1; }
        cg_unw_walk(sp, n.c, boff);
    } else if k == NK_IFEXPR || k == NK_SLICEEXPR {
        cg_unw_walk(sp, n.a, boff); cg_unw_walk(sp, n.b, boff); cg_unw_walk(sp, n.c, boff);
    } else if k == NK_WHILE || k == NK_BINARY || k == NK_ASSIGN || k == NK_INDEX || k == NK_RANGEEXPR {
        cg_unw_walk(sp, n.a, boff); cg_unw_walk(sp, n.b, boff);
    } else if k == NK_LOOPEXPR || k == NK_EARLYBLOCK || k == NK_DEFER || k == NK_UNARY || k == NK_ASCAST ||
              k == NK_DOT || k == NK_INCDEC || k == NK_BREAK {
        cg_unw_walk(sp, n.a, boff);
    } else if k == NK_INLINEBLOCK {
        cg_unw_walk(sp, n.c, boff);
    } else if k == NK_FORLOOP {
        let fd = g_ast_fors[n.b as i64]; cg_unw_walk(sp, fd.iter, boff); cg_unw_walk(sp, fd.body, boff);
    } else if k == NK_MATCHEXPR {
        cg_unw_walk(sp, n.a, boff);
        var i: u32 = 0;
        while i < n.c { cg_unw_walk(sp, g_ast_arms[(n.b + i) as i64].body, boff); i += 1; }
    } else if k == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        var i: u32 = 0;
        while i < vd.inits_len { cg_unw_walk(sp, g_ast_node_ids[(vd.inits_off + i) as i64], boff); i += 1; }
    } else if k == NK_RETURN {
        var i: u32 = 0;
        while i < n.b { cg_unw_walk(sp, g_ast_node_ids[(n.a + i) as i64], boff); i += 1; }
    } else if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG1) != 0 { cg_unw_walk(sp, n.c, boff); }
        else if (n.flags & NF_FLAG0) != 0 { cg_unw_walk(sp, n.a, boff); cg_unw_walk(sp, n.b, boff); }
        else { var i: u32 = 0; while i < n.b { cg_unw_walk(sp, g_ast_node_ids[(n.a + i) as i64], boff); i += 1; } }
    } else if k == NK_STRUCTLIT {
        let sl = g_ast_slits[n.b as i64];
        cg_unw_walk(sp, sl.spread, boff);
        var i: u32 = 0;
        while i < sl.inits_len { cg_unw_walk(sp, g_ast_inits[(sl.inits_off + i) as i64].val, boff); i += 1; }
    } else if k == NK_CALL {
        let cd = g_ast_calls[n.b as i64];
        if bce_has_cinfo(nid) {
            let ci = g_tc_calls[g_tc_naux[nid as i64] as i64];
            if !cg_val_args_cover_callee(nid, ci) {
                if n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_DOT { cg_unw_walk(sp, g_ast_nodes[n.a as i64].a, boff); }
                else { cg_unw_walk(sp, n.a, boff); }
            }
            if ci.val_args_len > 0 {
                var i: u32 = 0;
                while i < ci.val_args_len { cg_unw_walk(sp, g_tc_call_args[(ci.val_args_off + i) as i64], boff); i += 1; }
            } else {
                var i: u32 = 0;
                while i < cd.args_len { cg_unw_walk(sp, g_ast_node_ids[(cd.args_off + i) as i64], boff); i += 1; }
            }
            if ci.fv_body != NO_ID { cg_unw_walk(sp, ci.fv_body, boff); }
        } else {
            if n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_DOT { cg_unw_walk(sp, g_ast_nodes[n.a as i64].a, boff); }
            else { cg_unw_walk(sp, n.a, boff); }
            var i: u32 = 0;
            while i < cd.args_len { cg_unw_walk(sp, g_ast_node_ids[(cd.args_off + i) as i64], boff); i += 1; }
            let din = bce_call_defaultinit(nid);
            if din != NO_ID { cg_unw_walk(sp, din, boff); }
        }
    }
}

fn cg_param_unwritten(sp: u32, i: u32) -> bool {
    while g_cg_unw_done.len < g_tc_specs.len {
        g_cg_unw_done.push(0);
        g_cg_unw_off.push(0);
        g_cg_unw_len.push(0);
    }
    if g_cg_unw_done[sp as i64] == 0 {
        g_cg_unw_done[sp as i64] = 1;
        let spec = g_tc_specs[sp as i64];
        let sf = g_ast_fns[spec.fn_id as i64];
        let boff = g_cg_unw_bits.len as u32;
        var p: u32 = 0;
        while p < spec.params_len {
            let v = g_tc_var_ids[(spec.params_off + p) as i64];
            let vd = g_tc_vars[v as i64];
            let ok = spec.body != NO_ID && (sf.flags & FNF_EXTERN) == 0 &&
                     (vd.flags & (VF_ISVAR | VF_CAPTURED)) == 0 && vd.ref_write == NO_ID &&
                     vd.ru_mode == RU_NONE && cg_ptr_abi(g_tc_type_ids[(spec.argtypes_off + p) as i64]) &&
                     !cg_is_pool_param(sp, p) && !cg_consumed_param(sp, v);
            g_cg_unw_bits.push(if ok { 1 } else { 0 });
            p += 1;
        }
        g_cg_unw_off[sp as i64] = boff;
        g_cg_unw_len[sp as i64] = spec.params_len;
        if spec.body != NO_ID { cg_unw_walk(sp, spec.body, boff); }
    }
    if i >= g_cg_unw_len[sp as i64] { return false; }
    return g_cg_unw_bits[(g_cg_unw_off[sp as i64] + i) as i64] != 0;
}

fn cg_movable_arg(sp: u32, nid: u32, pt: u32) -> bool {
    if g_cg_opts.noelide || nid == NO_ID || g_ast_nodes[nid as i64].kind != NK_IDENT || g_cg_curspec == NO_ID {
        return false;
    }
    if cg_builds_at_location(sp) { return false; }
    let v = g_tc_nsym[nid as i64];
    if v == NO_ID || v >= g_tc_vars.len { return false; }
    let vd = g_tc_vars[v as i64];
    if (vd.flags & (VF_ISGLOBAL | VF_CAPTURED)) != 0 || vd.owner_spec != g_cg_curspec ||
       vd.ref_write != NO_ID || vd.ru_mode != RU_NONE || vd.type_id == NO_ID ||
       !cg_teq(vd.type_id, pt) || g_cg_splitroot[v as i64] != 0 || g_cg_refalias_ep[v as i64] == g_cg_fn_ep {
        return false;
    }
    let is_param = (vd.flags & VF_ISPARAM) != 0;
    let is_fvptr = g_cg_fvptr_ep[v as i64] == g_cg_fn_ep;
    if is_param != is_fvptr { return false; }
    if is_param {
        let csp = g_tc_specs[g_cg_curspec as i64];
        var found_p: i32 = -1;
        var pi:      u32 = 0;
        while pi < csp.params_len {
            if g_tc_var_ids[(csp.params_off + pi) as i64] == v { found_p = pi as i32; break; }
            pi += 1;
        }
        if found_p < 0 || cg_param_unwritten(g_cg_curspec, found_p as u32) { return false; }
    }
    return cg_is_single_use(g_cg_curspec, nid);
}

fn cg_dies_at_call(nid: u32, pt: u32) -> bool {
    if g_cg_opts.noelide || nid == NO_ID || !cg_ptr_abi(pt) || cg_needs_result_location(pt) {
        return false;
    }
    let k = g_ast_nodes[nid as i64].kind;
    let nt = tc_get_node_ty(nid);
    if (k == NK_INLINEBLOCK || k == NK_STRUCTLIT) && cg_adt_from(nid) == NO_ID {
        return nt != NO_ID && cg_teq(nt, pt);
    }
    if k != NK_CALL || g_tc_nbi[nid as i64] != B_NONE || cg_adt_from(nid) != NO_ID { return false; }
    if !bce_has_cinfo(nid) { return false; }
    let ci = g_tc_calls[g_tc_naux[nid as i64] as i64];
    if ci.fv_body != NO_ID { return false; }
    let csym = g_tc_nsym[nid as i64];
    if ci.dispatch_len == 0 && (csym == NO_ID || (g_ast_fns[g_tc_specs[csym as i64].fn_id as i64].flags & FNF_EXTERN) != 0) {
        return false;
    }
    return ci.rettypes_len == 1 && cg_teq(g_tc_type_ids[ci.rettypes_off as i64], pt) && nt != NO_ID && cg_teq(nt, pt);
}

fn cg_stable_arg(nid: u32, pt: u32) -> bool {
    if g_cg_opts.noelide || nid == NO_ID || g_ast_nodes[nid as i64].kind != NK_IDENT || g_cg_curspec == NO_ID {
        return false;
    }
    let v = g_tc_nsym[nid as i64];
    if v == NO_ID || v >= g_tc_vars.len { return false; }
    let vd = g_tc_vars[v as i64];
    if (vd.flags & (VF_ISGLOBAL | VF_CAPTURED | VF_ISTEMP | VF_RESULT_TEMP)) != 0 ||
       vd.owner_spec != g_cg_curspec || vd.ref_write != NO_ID || vd.ru_mode != RU_NONE ||
       vd.type_id == NO_ID || !cg_teq(vd.type_id, pt) {
        return false;
    }
    return (vd.flags & VF_ISPARAM) != 0 || g_cg_fvptr_ep[v as i64] != g_cg_fn_ep;
}

// ============================================================================
// Data Stack Accounting (`codegen_stacks.h`)
// ============================================================================

fn cg_stk_slot(sp: u32) -> i64 {
    if sp == NO_ID { return g_tc_specs.len; }
    return sp;
}

fn cg_note_stack_call(callee: u32, fileidx: i32, line: u32) {
    cg_ensure_spec_tables();
    let slot = cg_stk_slot(g_cg_curspec);
    let idx = g_cg_stk_calls.len as u32;
    g_cg_stk_calls.push(CgStackCall {
        callee:  callee,
        offset:  g_cg_stknext,
        fileidx: fileidx,
        line:    line,
        next:    g_cg_stk_call_head[slot],
    });
    g_cg_stk_call_head[slot] = idx;
}

fn cg_no_stack_across_cycle_call(callee: u32, fileidx: i32, line: u32) {
    if g_cg_curspec == NO_ID || callee == NO_ID || g_cg_stknext == 0 { return; }
    if (g_tc_specs[g_cg_curspec as i64].flags & SPF_INCYCLE) == 0 ||
       (g_tc_specs[callee as i64].flags & SPF_INCYCLE) == 0 {
        return;
    }
    var a = callee;
    while g_tc_specs[a as i64].cycle_link != NO_ID { a = g_tc_specs[a as i64].cycle_link; }
    var b = g_cg_curspec;
    while g_tc_specs[b as i64].cycle_link != NO_ID { b = g_tc_specs[b as i64].cycle_link; }
    if a != b { return; }
    let off = cg_str_begin();
    cg_str_push_s("internal: ");
    cg_str_push_ast(g_ast_fns[g_tc_specs[g_cg_curspec as i64].fn_id as i64].name);
    cg_str_push_s(" holds ");
    cg_str_push_i64(g_cg_stknext);
    cg_str_push_s(" data stack(s) across its call into the recursive cycle through ");
    cg_str_push_ast(g_ast_fns[g_tc_specs[callee as i64].fn_id as i64].name);
    cg_str_push_s(" (§7.8)");
    cg_fail(fileidx, line, cg_str(cg_str_end(off)));
}

var g_cg_tj_idx:    i32[>..<] = [];
var g_cg_tj_low:    i32[>..<] = [];
var g_cg_tj_onstk:  u8[>..<]  = [];
var g_cg_tj_stk:    i64[>..<] = [];
var g_cg_tj_scc:    i64[>..<] = [];
var g_cg_tj_in_scc: u32[>..<] = [];
var g_cg_tj_scc_ep: u32       = 0;
var g_cg_tj_next:   i32       = 0;

recursive fn cg_tj_visit(v: i64) {
    g_cg_tj_idx[v] = g_cg_tj_next;
    g_cg_tj_low[v] = g_cg_tj_next;
    g_cg_tj_next += 1;
    g_cg_tj_stk.push(v);
    g_cg_tj_onstk[v] = 1;
    var cur = g_cg_stk_call_head[v];
    while cur != NO_ID {
        let c = g_cg_stk_calls[cur as i64];
        let w = cg_stk_slot(c.callee);
        if g_cg_tj_idx[w] < 0 {
            cg_tj_visit(w);
            if g_cg_tj_low[w] < g_cg_tj_low[v] { g_cg_tj_low[v] = g_cg_tj_low[w]; }
        } else if g_cg_tj_onstk[w] != 0 {
            if g_cg_tj_idx[w] < g_cg_tj_low[v] { g_cg_tj_low[v] = g_cg_tj_idx[w]; }
        }
        cur = c.next;
    }
    if g_cg_tj_low[v] != g_cg_tj_idx[v] { return; }
    let sbase = g_cg_tj_scc.len;
    g_cg_tj_scc_ep += 1;
    let sep = g_cg_tj_scc_ep;
    loop {
        let w = g_cg_tj_stk[g_cg_tj_stk.len - 1];
        g_cg_tj_stk.pop();
        g_cg_tj_onstk[w] = 0;
        g_cg_tj_scc.push(w);
        g_cg_tj_in_scc[w] = sep;
        if w == v { break; }
    }
    var need: i64 = 0;
    var si = sbase;
    while si < g_cg_tj_scc.len {
        let m = g_cg_tj_scc[si];
        let own = g_cg_stk_own[m] as i64;
        if own > need { need = own; }
        var ce = g_cg_stk_call_head[m];
        while ce != NO_ID {
            let c = g_cg_stk_calls[ce as i64];
            let cw = cg_stk_slot(c.callee);
            if g_cg_tj_in_scc[cw] == sep {
                if c.offset != 0 {
                    let off = cg_str_begin();
                    cg_str_push_s("internal: ");
                    if m < g_tc_specs.len { cg_str_push_ast(g_ast_fns[g_tc_specs[m].fn_id as i64].name); }
                    cg_str_push_s(" holds ");
                    cg_str_push_i64(c.offset);
                    cg_str_push_s(" data stack(s) across its call into the recursive cycle through ");
                    if c.callee != NO_ID { cg_str_push_ast(g_ast_fns[g_tc_specs[c.callee as i64].fn_id as i64].name); }
                    cg_str_push_s(" (§7.8)");
                    cg_fail(c.fileidx, c.line, cg_str(cg_str_end(off)));
                }
            } else {
                let cand = c.offset + g_cg_stk_need[cw];
                if cand > need { need = cand; }
            }
            ce = c.next;
        }
        si += 1;
    }
    si = sbase;
    while si < g_cg_tj_scc.len {
        g_cg_stk_need[g_cg_tj_scc[si]] = need;
        si += 1;
    }
    g_cg_tj_scc.pop_n(g_cg_tj_scc.len - sbase);
}

fn cg_bound_stacks() {
    cg_ensure_spec_tables();
    let n1 = g_tc_specs.len + 1;
    g_cg_tj_idx.clear();
    g_cg_tj_low.clear();
    g_cg_tj_onstk.clear();
    g_cg_tj_stk.clear();
    g_cg_tj_scc.clear();
    g_cg_tj_in_scc.clear();
    g_cg_tj_next = 0;
    var i: i64 = 0;
    while i < n1 {
        g_cg_tj_idx.push(-1);
        g_cg_tj_low.push(0);
        g_cg_tj_onstk.push(0);
        g_cg_tj_in_scc.push(0);
        i += 1;
    }
    i = 0;
    while i < g_cg_livespecs.len {
        let slot = g_cg_livespecs[i] as i64;
        if g_cg_tj_idx[slot] < 0 { cg_tj_visit(slot); }
        i += 1;
    }
    let init_slot = g_tc_specs.len;
    if g_cg_tj_idx[init_slot] < 0 { cg_tj_visit(init_slot); }
}

fn cg_program_stacks(roots: const u32[:]) -> i64 {
    var n = g_cg_stk_need[g_tc_specs.len];
    var i: i64 = 0;
    while i < roots.len {
        let r = g_cg_stk_need[roots[i] as i64];
        if r > n { n = r; }
        i += 1;
    }
    return n;
}

fn cg_main_roots(out: u32[>..<]&) {
    out.clear();
    let mfn = cg_main_fn();
    if mfn != NO_ID && mfn < g_tc_fn_specs.len {
        var sp = g_tc_fn_specs[mfn as i64];
        while sp != NO_ID {
            let nxt = g_tc_specs[sp as i64].next_spec;
            if nxt == NO_ID {
                if g_cg_sinfo[sp as i64].live { out.push(sp); }
            }
            sp = nxt;
        }
    }
    var fi: i64 = 0;
    while fi < g_ast_fns.len {
        if (g_ast_fns[fi].flags & FNF_EXPORT) != 0 && fi < g_tc_fn_specs.len {
            let sp = g_tc_fn_specs[fi];
            if sp != NO_ID && g_tc_specs[sp as i64].next_spec == NO_ID && g_cg_sinfo[sp as i64].live {
                out.push(sp);
            }
        }
        fi += 1;
    }
}

fn cg_check_stack_limit(what: const u8[:], stacks: i64, fileidx: i32, line: u32) {
    if g_cg_opts.maxstacks > 0 && stacks > g_cg_opts.maxstacks {
        let off = cg_str_begin();
        cg_str_push_s(what);
        cg_str_push_s(" needs ");
        cg_str_push_i64(stacks);
        cg_str_push_s(" data stacks at once, more than K_MAX_STACKS (");
        cg_str_push_i64(g_cg_opts.maxstacks);
        cg_str_push_s(") allows; `k --stacks` shows each function's share");
        cg_fail(fileidx, line, cg_str(cg_str_end(off)));
    }
}

fn cg_worker_entries(out: u32[>..<]&) {
    out.clear();
    var i: i64 = 0;
    while i < g_cg_thunk.len {
        if g_cg_thunk[i].len > 0 { out.push(i as u32); }
        i += 1;
    }
    // Insertion sort lexicographically by qname (typically a handful of worker fns)
    var a: i64 = 1;
    while a < out.len {
        let key = out[a];
        let kn = ast_str(g_ast_fns[g_tc_specs[key as i64].fn_id as i64].qname);
        var b = a - 1;
        while b >= 0 {
            let bn = ast_str(g_ast_fns[g_tc_specs[out[b] as i64].fn_id as i64].qname);
            var lt = false;
            let mn = if kn.len < bn.len { kn.len } else { bn.len };
            var ci: i64 = 0;
            while ci < mn {
                if kn[ci] != bn[ci] { lt = kn[ci] < bn[ci]; break; }
                ci += 1;
            }
            if ci == mn { lt = kn.len < bn.len; }
            if !lt { break; }
            out[b + 1] = out[b];
            b -= 1;
        }
        out[b + 1] = key;
        a += 1;
    }
}

fn cg_pack_str(out: u8[>..]&, s: const u8[:]) {
    out.append(s);
    out.push(0);
}

fn cg_pack_u64(out: u8[>..]&, v: u64) {
    sh_append_u64(out, v);
    out.push(0);
}

fn cg_pack_i64(out: u8[>..]&, v: i64) {
    sh_append_i64(out, v);
    out.push(0);
}

fn cg_stack_report(cfg: CgStackConfig, out: u8[>..]&) {
    var packed: u8[>..] = [];
    cg_pack_u64(packed, cfg.reserve);
    cg_pack_u64(packed, cfg.gap);
    cg_pack_u64(packed, cfg.budget);
    cg_pack_i64(packed, cfg.maxstacks);
    cg_pack_i64(packed, if g_cg_opts.checked_data_stacks { 1 } else { 0 });
    var roots: u32[>..<] = [];
    cg_main_roots(roots);
    cg_pack_i64(packed, cg_program_stacks(roots[..]));
    cg_pack_i64(packed, g_cg_global_regions);
    var workers: u32[>..<] = [];
    cg_worker_entries(workers);
    cg_pack_i64(packed, workers.len);
    var wi: i64 = 0;
    while wi < workers.len {
        let wsp = workers[wi];
        cg_pack_str(packed, ast_str(g_ast_fns[g_tc_specs[wsp as i64].fn_id as i64].qname));
        var wroot: u32[1] = [wsp];
        cg_pack_i64(packed, cg_program_stacks(wroot[..]));
        cg_pack_i64(packed, g_cg_thunk_regions[wsp as i64]);
        wi += 1;
    }
    var fncnt: i64 = 0;
    var li:    i64 = 0;
    while li < g_cg_livespecs.len {
        if g_cg_stk_need[g_cg_livespecs[li] as i64] != 0 { fncnt += 1; }
        li += 1;
    }
    cg_pack_i64(packed, fncnt);
    li = 0;
    while li < g_cg_livespecs.len {
        let sp = g_cg_livespecs[li];
        if g_cg_stk_need[sp as i64] != 0 {
            cg_pack_str(packed, ast_str(g_ast_fns[g_tc_specs[sp as i64].fn_id as i64].qname));
            cg_pack_i64(packed, g_cg_stk_own[sp as i64]);
            cg_pack_i64(packed, g_cg_stk_need[sp as i64]);
        }
        li += 1;
    }
    let init_slot = g_tc_specs.len;
    cg_pack_i64(packed, g_cg_stk_own[init_slot]);
    cg_pack_i64(packed, g_cg_stk_need[init_slot]);
    sh_stacks_report(packed[..], out);
}

// ============================================================================
// Identical Specialization Merging (`codegen_merge.h`)
// ============================================================================

struct CgMergeRef {
    at:   i64  = 0,
    len:  i64  = 0,
    unit: i32  = 0,
    k:    i32  = 0,
    num:  bool = false,
}

var g_cg_mg_names_tbl: CgStrSlot[>..]   = [];
var g_cg_mg_names_cnt: i64              = 0;
var g_cg_mg_name_u:    i32[>..<]        = [];
var g_cg_mg_name_k:    i32[>..<]        = [];
var g_cg_mg_rfunits:   i32[>..<]        = [];
var g_cg_mg_refs_buf:  CgMergeRef[>..<] = [];
var g_cg_mg_minlen:    i64              = 0;
var g_cg_mg_maxlen:    i64              = 0;
var g_cg_mg_has_rf:    bool             = false;
var g_cg_mg_first:     u8[256]          = [0; 256];
var g_cg_mg_second:    u8[256]          = [0; 256];
var g_cg_mg_last:      u8[256]          = [0; 256];
var g_cg_mg_lenbits:   u64              = 0;
var g_cg_mg_cc:        u8[256]          = [0; 256]; // 0=skip, 1=other_id, 2=cand_id_start, 3=digit, 4=quote/slash

fn cg_mg_rebuild_cc() {
    var b: i64 = 0;
    while b < 256 {
        if b == '"' || b == '\'' || b == '/' {
            g_cg_mg_cc[b] = 4;
        } else if b >= '0' && b <= '9' {
            g_cg_mg_cc[b] = 3;
        } else if CG_ID_LUT[b] != 0 {
            g_cg_mg_cc[b] = if g_cg_mg_first[b] != 0 || (g_cg_mg_has_rf && b == 'k') { 2 } else { 1 };
        } else {
            g_cg_mg_cc[b] = 0;
        }
        b += 1;
    }
}

fn cg_mg_digits(s: const u8[:], i: i64) -> i64
    requires in_bounds: 0 <= i && i <= s.len
    ensures valid_len: 0 <= result && result <= s.len - i
{
    var j: i64 = i;
    while j < s.len && sh_is_digit(s[j])
        invariant i <= j && j <= s.len
        decreases s.len - j
    {
        j += 1;
    }
    return j - i;
}

fn cg_mg_skip_cc0(s: const u8[:], start: i64) -> i64
    requires in_bounds: 0 <= start && start <= s.len
    ensures ordered: start <= result && result <= s.len
{
    var i: i64 = start;
    while i < s.len && g_cg_mg_cc[s[i] as i64] == 0
        invariant start <= i && i <= s.len
        decreases s.len - i
    {
        i += 1;
    }
    return i;
}

fn cg_mg_skip_id(s: const u8[:], start: i64) -> i64
    requires in_bounds: 0 <= start && start <= s.len
    ensures ordered: start <= result && result <= s.len
{
    var i: i64 = start;
    while i < s.len && CG_ID_LUT[s[i] as i64] != 0
        invariant start <= i && i <= s.len
        decreases s.len - i
    {
        i += 1;
    }
    return i;
}

fn cg_mg_scan(s: const u8[:]) {
    g_cg_mg_refs_buf.clear();
    let slen = s.len;
    var i: i64 = 0;
    while i < slen {
        i = cg_mg_skip_cc0(s, i);
        if i >= slen { break; }
        let c = s[i];
        let cc = g_cg_mg_cc[c as i64];
        if cc == 1 {
            i = cg_mg_skip_id(s, i + 1);
            continue;
        }
        if cc == 3 {
            i += 1;
            while i < slen && (CG_ID_LUT[s[i] as i64] != 0 || s[i] == '.') { i += 1; }
            continue;
        }
        if cc == 4 {
            if c == '"' || c == '\'' {
                i += 1;
                while i < slen && s[i] != c {
                    if s[i] == '\\' {
                        i += 1;
                        if i >= slen { break; }
                    }
                    i += 1;
                }
                if i < slen { i += 1; }
            } else if i + 1 < slen && s[i + 1] == '*' {
                let e = sh_find_sub(s, i + 2, "*/");
                if e < 0 || e + 2 > slen { i = slen; } else { i = e + 2; }
            } else {
                i += 1;
            }
            continue;
        }
        // cc == 2: candidate identifier start (or 'k' when has_rf)
        let b = i;
        i = cg_mg_skip_id(s, i + 1);
        if b > 0 && (s[b - 1] == '.' || (s[b - 1] == '>' && b > 1 && s[b - 2] == '-')) { continue; }
        let idlen = i - b;
        var hit = false;
        var nidx: u32 = 0;
        if idlen >= g_cg_mg_minlen && idlen <= g_cg_mg_maxlen && g_cg_mg_first[c as i64] != 0 &&
           g_cg_mg_last[s[i - 1] as i64] != 0 && (idlen < 2 || g_cg_mg_second[s[b + 1] as i64] != 0) &&
           (idlen >= 64 || (g_cg_mg_lenbits & ((1 as u64) << (idlen as u64))) != 0) {
            hit, nidx = cg_smap_get(g_cg_mg_names_tbl[..], s[b..i]);
        }
        if hit {
            g_cg_mg_refs_buf.push(CgMergeRef {
                at:   b,
                len:  idlen,
                unit: g_cg_mg_name_u[nidx as i64],
                k:    g_cg_mg_name_k[nidx as i64],
                num:  false,
            });
        } else if g_cg_mg_has_rf && idlen >= 4 && c == 'k' && s[b + 1] == '_' {
            let id = s[b..i];
            if sh_starts_with(id, "k_lret_") || sh_starts_with(id, "k_fdst_") || sh_starts_with(id, "k_fval_") {
                let start: i64 = 7;
                let kd = cg_mg_digits(id, start);
                let next = start + kd + 1;
                if kd > 0 && next < id.len && id[next - 1] == '_' && cg_mg_digits(id, next) == id.len - next {
                    let tid = cg_parse_i32_dec(id[start..(start + kd)]);
                    if tid > 0 && tid < g_cg_mg_rfunits.len && g_cg_mg_rfunits[tid] >= 0 {
                        g_cg_mg_refs_buf.push(CgMergeRef {
                            at:   b + start,
                            len:  kd,
                            unit: g_cg_mg_rfunits[tid],
                            k:    0,
                            num:  true,
                        });
                    }
                }
            } else if id == "k_rf" {
                var j = i;
                while j < slen && s[j] == ' ' { j += 1; }
                let op = j;
                while j < slen && (s[j] == '=' || s[j] == '!' || s[j] == '<' || s[j] == '>') { j += 1; }
                if j == op { continue; }
                while j < slen && s[j] == ' ' { j += 1; }
                let kd = cg_mg_digits(s, j);
                if kd > 0 {
                    let tid = cg_parse_i32_dec(s[j..(j + kd)]);
                    if tid > 0 && tid < g_cg_mg_rfunits.len && g_cg_mg_rfunits[tid] >= 0 {
                        g_cg_mg_refs_buf.push(CgMergeRef {
                            at:   j,
                            len:  kd,
                            unit: g_cg_mg_rfunits[tid],
                            k:    0,
                            num:  true,
                        });
                    }
                    i = j + kd;
                }
            }
        }
    }
}

fn cg_mg_rewrite(s: const u8[:], group: const i32[:], kept: const i32[:], out: u8[>..]&) {
    cg_mg_scan(s);
    var p:  i64 = 0;
    var ri: i64 = 0;
    while ri < g_cg_mg_refs_buf.len {
        let rf = g_cg_mg_refs_buf[ri];
        out.append(s[p..rf.at]);
        let kv = g_cg_spectexts[kept[group[rf.unit as i64] as i64] as i64];
        if rf.num {
            sh_append_i64(out, g_cg_fromid[kv.sp as i64]);
        } else {
            cg_out_str(out, g_cg_spectext_names[(kv.names_off + (rf.k as u32)) as i64]);
        }
        p = rf.at + rf.len;
        ri += 1;
    }
    out.append(s[p..s.len]);
}

fn cg_mg_droplines(buf: u8[>..]&, group: const i32[:], kept: const i32[:]) {
    var out: u8[>..] = [];
    let s = buf[..];
    var b: i64 = 0;
    while b < s.len {
        let nl = sh_find_byte(s, b, '\n');
        let e = if nl < 0 { s.len } else { nl + 1 };
        let line = s[b..e];
        cg_mg_scan(line);
        var drop = false;
        var ri: i64 = 0;
        while ri < g_cg_mg_refs_buf.len {
            let v = g_cg_mg_refs_buf[ri].unit as i64;
            if group[v] >= 0 && kept[group[v] as i64] != (v as i32) { drop = true; break; }
            ri += 1;
        }
        if !drop { out.append(line); }
        b = e;
    }
    buf.clear();
    buf.append(out[..]);
}

fn cg_merge_specs() {
    let n = g_cg_spectexts.len;
    if n < 2 { return; }
    // Group by (fn_id, er) in O(N) via direct fn_id table
    var key_by_fn: i32[>..<] = [];
    var fki:       i64       = 0;
    while fki < g_ast_fns.len * 2 { key_by_fn.push(-1); fki += 1; }
    var copies:  i32[>..<] = [];
    var unit_fn: i32[>..<] = [];
    var cands:   i32[>..<] = [];
    var u:       i64       = 0;
    while u < n {
        let st = g_cg_spectexts[u];
        let fid = g_tc_specs[st.sp as i64].fn_id as i64;
        let kslot = fid * 2 + (if st.er { 1 } else { 0 });
        var id = key_by_fn[kslot];
        if id < 0 {
            id = copies.len as i32;
            key_by_fn[kslot] = id;
            copies.push(0);
        }
        unit_fn.push(id);
        copies[id as i64] += 1;
        u += 1;
    }
    u = 0;
    while u < n {
        if copies[unit_fn[u] as i64] > 1 { cands.push(u as i32); }
        u += 1;
    }
    if cands.len == 0 { return; }

    g_cg_mg_names_tbl.clear(); g_cg_mg_names_cnt = 0;
    g_cg_mg_name_u.clear();
    g_cg_mg_name_k.clear();
    g_cg_mg_rfunits.clear();
    g_cg_mg_minlen = 0x7FFFFFFF;
    g_cg_mg_maxlen = 0;
    g_cg_mg_has_rf = false;
    g_cg_mg_lenbits = 0;
    var fb: i64 = 0;
    while fb < 256 {
        g_cg_mg_first[fb] = 0;
        g_cg_mg_second[fb] = 0;
        g_cg_mg_last[fb] = 0;
        fb += 1;
    }
    var rfi: i32 = 0;
    while rfi <= g_cg_from_next { g_cg_mg_rfunits.push(-1); rfi += 1; }
    var ci: i64 = 0;
    while ci < cands.len {
        let cu = cands[ci];
        let st = g_cg_spectexts[cu as i64];
        var k: u32 = 0;
        while k < st.names_len {
            let nm = g_cg_spectext_names[(st.names_off + k) as i64];
            let nms = cg_str(nm);
            if nms.len > 0 {
                if nms.len < g_cg_mg_minlen { g_cg_mg_minlen = nms.len; }
                if nms.len > g_cg_mg_maxlen { g_cg_mg_maxlen = nms.len; }
                g_cg_mg_first[nms[0] as i64] = 1;
                if nms.len >= 2 { g_cg_mg_second[nms[1] as i64] = 1; }
                g_cg_mg_last[nms[nms.len - 1] as i64] = 1;
                if nms.len < 64 { g_cg_mg_lenbits = g_cg_mg_lenbits | ((1 as u64) << (nms.len as u64)); }
            }
            let nidx = g_cg_mg_name_u.len as u32;
            g_cg_mg_name_u.push(cu);
            g_cg_mg_name_k.push(k as i32);
            let _ = cg_smap_put(g_cg_mg_names_tbl, g_cg_mg_names_cnt, nm, nidx);
            k += 1;
        }
        let fid_num = g_cg_fromid[st.sp as i64];
        if fid_num > 0 && !st.er {
            g_cg_mg_rfunits[fid_num as i64] = cu;
            g_cg_mg_has_rf = true;
        }
        ci += 1;
    }
    cg_mg_rebuild_cc();

    // Blanked texts + per-candidate ref lists
    var bl_off:   i64[>..<] = [];
    var bl_len:   i64[>..<] = [];
    var bl_bytes: u8[>..]   = [];
    var ref_off:  u32[>..<] = [];
    var ref_len:  u32[>..<] = [];
    var ref_vals: i32[>..<] = [];
    var group:    i32[>..<] = [];
    u = 0;
    while u < n {
        bl_off.push(0); bl_len.push(0);
        ref_off.push(0); ref_len.push(0);
        group.push(-1);
        u += 1;
    }

    var first_tbl: CgStrSlot[>..] = [];
    var first_cnt: i64            = 0;
    var ngroups:   i32            = 0;
    let pool_mark_bl = g_cg_pool.len;
    ci = 0;
    while ci < cands.len {
        let cu = cands[ci] as i64;
        let st = g_cg_spectexts[cu];
        let s = g_cg_code[st.begin..st.end];
        cg_mg_scan(s);
        let bo = bl_bytes.len;
        sh_append_i64(bl_bytes, unit_fn[cu]);
        bl_bytes.push(if !st.er && g_cg_fromid[st.sp as i64] > 0 { 'T' } else { 'F' });
        let ro = ref_vals.len as u32;
        var p:  i64 = 0;
        var ri: i64 = 0;
        while ri < g_cg_mg_refs_buf.len {
            let rf = g_cg_mg_refs_buf[ri];
            bl_bytes.append(s[p..rf.at]);
            bl_bytes.push(if rf.num { 2 } else { 1 });
            bl_bytes.push(('0' + (rf.k as u8)));
            ref_vals.push(rf.unit);
            p = rf.at + rf.len;
            ri += 1;
        }
        bl_bytes.append(s[p..s.len]);
        bl_off[cu] = bo;
        bl_len[cu] = bl_bytes.len - bo;
        ref_off[cu] = ro;
        ref_len[cu] = (ref_vals.len as u32) - ro;
        let bstr = cg_str_add(bl_bytes[bo..bl_bytes.len]);
        let found, gid = cg_smap_get_str(first_tbl[..], bstr);
        if found {
            group[cu] = gid as i32;
        } else {
            group[cu] = ngroups;
            let _ = cg_smap_put(first_tbl, first_cnt, bstr, ngroups as u32);
            ngroups += 1;
        }
        ci += 1;
    }
    first_tbl.clear();
    bl_bytes.clear();
    if g_cg_pool.len > pool_mark_bl { g_cg_pool.pop_n(g_cg_pool.len - pool_mark_bl); }

    // Partition refinement (DFA minimization)
    var next_grp: i32[>..<] = [];
    u = 0;
    while u < n { next_grp.push(-1); u += 1; }
    var sig_tbl: CgStrSlot[>..] = [];
    var sig_cnt: i64            = 0;
    let pool_mark_sig = g_cg_pool.len;
    loop {
        sig_tbl.clear(); sig_cnt = 0;
        if g_cg_pool.len > pool_mark_sig { g_cg_pool.pop_n(g_cg_pool.len - pool_mark_sig); }
        var new_ng: i32 = 0;
        ci = 0;
        while ci < cands.len {
            let cu = cands[ci] as i64;
            let soff = cg_str_begin();
            cg_str_push_i64(group[cu]);
            let ro = ref_off[cu];
            let rl = ref_len[cu];
            var ri: u32 = 0;
            while ri < rl {
                cg_str_push_c(',');
                cg_str_push_i64(group[ref_vals[(ro + ri) as i64] as i64]);
                ri += 1;
            }
            let sig = cg_str_end(soff);
            let hit, nid = cg_smap_get_str(sig_tbl[..], sig);
            if hit {
                next_grp[cu] = nid as i32;
            } else {
                next_grp[cu] = new_ng;
                let _ = cg_smap_put(sig_tbl, sig_cnt, sig, new_ng as u32);
                new_ng += 1;
            }
            ci += 1;
        }
        if new_ng == ngroups { break; }
        ci = 0;
        while ci < cands.len {
            let cu = cands[ci] as i64;
            group[cu] = next_grp[cu];
            ci += 1;
        }
        ngroups = new_ng;
    }
    sig_tbl.clear();
    if g_cg_pool.len > pool_mark_sig { g_cg_pool.pop_n(g_cg_pool.len - pool_mark_sig); }

    if ngroups == cands.len { return; }
    var kept: i32[>..<] = [];
    var gi:   i32       = 0;
    while gi < ngroups { kept.push(-1); gi += 1; }
    ci = 0;
    while ci < cands.len {
        let cu = cands[ci];
        let g = group[cu as i64];
        if kept[g as i64] < 0 { kept[g as i64] = cu; }
        ci += 1;
    }

    // Narrow scanner tables to ONLY dropped/renamed specs before rewriting the full C output!
    g_cg_mg_names_tbl.clear(); g_cg_mg_names_cnt = 0;
    g_cg_mg_name_u.clear();
    g_cg_mg_name_k.clear();
    g_cg_mg_minlen = 0x7FFFFFFF;
    g_cg_mg_maxlen = 0;
    g_cg_mg_has_rf = false;
    g_cg_mg_lenbits = 0;
    fb = 0;
    while fb < 256 {
        g_cg_mg_first[fb] = 0;
        g_cg_mg_second[fb] = 0;
        g_cg_mg_last[fb] = 0;
        fb += 1;
    }
    rfi = 0;
    while rfi < g_cg_mg_rfunits.len { g_cg_mg_rfunits[rfi as i64] = -1; rfi += 1; }
    ci = 0;
    while ci < cands.len {
        let cu = cands[ci];
        let g = group[cu as i64];
        if g >= 0 && kept[g as i64] != cu {
            let st = g_cg_spectexts[cu as i64];
            var k: u32 = 0;
            while k < st.names_len {
                let nm = g_cg_spectext_names[(st.names_off + k) as i64];
                let nms = cg_str(nm);
                if nms.len > 0 {
                    if nms.len < g_cg_mg_minlen { g_cg_mg_minlen = nms.len; }
                    if nms.len > g_cg_mg_maxlen { g_cg_mg_maxlen = nms.len; }
                    g_cg_mg_first[nms[0] as i64] = 1;
                    if nms.len >= 2 { g_cg_mg_second[nms[1] as i64] = 1; }
                    g_cg_mg_last[nms[nms.len - 1] as i64] = 1;
                    if nms.len < 64 { g_cg_mg_lenbits = g_cg_mg_lenbits | ((1 as u64) << (nms.len as u64)); }
                }
                let nidx = g_cg_mg_name_u.len as u32;
                g_cg_mg_name_u.push(cu);
                g_cg_mg_name_k.push(k as i32);
                let _ = cg_smap_put(g_cg_mg_names_tbl, g_cg_mg_names_cnt, nm, nidx);
                k += 1;
            }
            let fid_num = g_cg_fromid[st.sp as i64];
            if fid_num > 0 && !st.er {
                g_cg_mg_rfunits[fid_num as i64] = cu;
                g_cg_mg_has_rf = true;
            }
        }
        ci += 1;
    }
    cg_mg_rebuild_cc();

    // Rewrite g_cg_code, g_cg_callable_code, g_cg_dispcode, g_cg_protos, g_cg_data
    g_cg_unit_ends.clear();
    var merged: u8[>..] = [];
    var p:      i64     = 0;
    u = 0;
    while u < n {
        let st = g_cg_spectexts[u];
        cg_mg_rewrite(g_cg_code[p..st.begin], group[..], kept[..], merged);
        if group[u] < 0 || kept[group[u] as i64] == (u as i32) {
            cg_mg_rewrite(g_cg_code[st.begin..st.end], group[..], kept[..], merged);
        }
        if g_cg_unit_ends.len == 0 || merged.len > g_cg_unit_ends[g_cg_unit_ends.len - 1] {
            g_cg_unit_ends.push(merged.len);
        }
        p = st.end;
        u += 1;
    }
    cg_mg_rewrite(g_cg_code[p..g_cg_code.len], group[..], kept[..], merged);
    g_cg_code.clear();
    g_cg_code.append(merged[..]);

    if g_cg_callable_code.len > 0 {
        var tmpc: u8[>..] = [];
        cg_mg_rewrite(g_cg_callable_code[..], group[..], kept[..], tmpc);
        g_cg_callable_code.clear();
        g_cg_callable_code.append(tmpc[..]);
    }
    if g_cg_dispcode.len > 0 {
        var tmpd: u8[>..] = [];
        cg_mg_rewrite(g_cg_dispcode[..], group[..], kept[..], tmpd);
        g_cg_dispcode.clear();
        g_cg_dispcode.append(tmpd[..]);
    }
    if g_cg_inline_code.len > 0 {
        var tmpi: u8[>..] = [];
        cg_mg_rewrite(g_cg_inline_code[..], group[..], kept[..], tmpi);
        g_cg_inline_code.clear();
        g_cg_inline_code.append(tmpi[..]);
    }
    cg_mg_droplines(g_cg_protos, group[..], kept[..]);
    cg_mg_droplines(g_cg_data, group[..], kept[..]);
}
