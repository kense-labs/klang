// Pure-K self-hosted compiler — C11 codegen leaf value, view, literal,
// scalar arithmetic, equality, SIMD elementwise, stack-store, relative-ref,
// text-render leaf, and loop/speculation analysis helpers
// (`src/codegen_values.h`, `src/codegen_construct.h`, `src/codegen_render.h`,
// `src/codegen_stmts.h`).

import strutil;
import .token;
import .ast;
import .builtins;
import .program;
import .tc_state;
import .tc_types;
import .opt;
import .bce_domain;
import .bce;
import .cg_state;
import .cg_types;
import .cg_frames;

// ============================================================================
// Safe BCE Side-Table Accessors & AST Leaf Predicates
// ============================================================================

fn cg_node_nobc(nid: u32) -> bool {
    return nid != NO_ID && nid < g_bce_nobc.len && g_bce_nobc[nid as i64] != 0;
}

fn cg_node_nonneg(nid: u32) -> bool {
    return nid != NO_ID && nid < g_bce_nonneg.len && g_bce_nonneg[nid as i64] != 0;
}

fn cg_node_specidx(nid: u32) -> i8 {
    if nid == NO_ID || nid >= g_bce_specidx.len { return 0; }
    return g_bce_specidx[nid as i64];
}

fn cg_slice_boundchecks(nid: u32) -> u8 {
    if nid == NO_ID || nid >= g_bce_slice_bc.len { return SBC_ALL; }
    return g_bce_slice_bc[nid as i64];
}

fn cg_for_fixedlen(for_id: u32) -> bool {
    return for_id != NO_ID && for_id < g_bce_for_fixedlen.len && g_bce_for_fixedlen[for_id as i64] != 0;
}

fn cg_for_lenbound(for_id: u32) -> i64 {
    if for_id == NO_ID || for_id >= g_bce_for_lenbound.len { return -1; }
    return g_bce_for_lenbound[for_id as i64];
}

fn cg_for_lenexact(for_id: u32) -> bool {
    return for_id != NO_ID && for_id < g_bce_for_lenexact.len && g_bce_for_lenexact[for_id as i64] != 0;
}

fn cg_is_ctl(nid: u32) -> bool {
    if nid == NO_ID { return false; }
    let k = g_ast_nodes[nid as i64].kind;
    return k == NK_IFEXPR || k == NK_MATCHEXPR || k == NK_BLOCK ||
           k == NK_EARLYBLOCK || k == NK_LOOPEXPR || k == NK_INLINEBLOCK;
}

fn cg_flt_storage_name(fs: i8) -> const u8[:] {
    return if fs == FS_F32 { "f32" } else { "f64" };
}

fn cg_is_f32(tid: u32) -> bool {
    return tid != NO_ID && g_ast_types[tid as i64].kind == TY_FLT &&
           g_ast_types[tid as i64].storage == FS_F32;
}

fn cg_empty_layout(foff: u32, flen: u32) -> bool {
    var i: u32 = 0;
    while i < flen {
        if !g_ast_fields[(foff + i) as i64].is_pad { return false; }
        i += 1;
    }
    return true;
}

fn cg_operand_t(tid: u32) -> u32 {
    if tid != NO_ID && tc_is_plain_ref(tid) { return g_ast_types[tid as i64].sub; }
    return tid;
}

fn cg_needs_deref(have: u32, want: u32) -> bool {
    if have == NO_ID || want == NO_ID { return false; }
    if !tc_is_plain_ref(have) { return false; }
    let wk = g_ast_types[want as i64].kind;
    return wk != TY_REF && wk != TY_VOID;
}

fn cg_index_in_range_by_type(ix_nid: u32) -> bool {
    let n = g_ast_nodes[ix_nid as i64];
    var at = tc_get_node_ty(n.a);
    if at != NO_ID && tc_is_plain_ref(at) { at = g_ast_types[at as i64].sub; }
    if at == NO_ID || g_ast_types[at as i64].kind != TY_ARRAY ||
       g_ast_types[at as i64].akind != AK_FIXED {
        return false;
    }
    let sz = cg_arr_size(at);
    if sz <= 0 { return false; }
    let idx = n.b;
    if idx == NO_ID { return false; }
    let ixn = g_ast_nodes[idx as i64];
    if ixn.kind == NK_INTLIT {
        let uns = (ixn.flags & NF_FLAG0) != 0;
        let v = g_ast_i64s[ixn.a as i64];
        return !uns && v >= 0 && v < sz;
    }
    let it = tc_get_node_ty(idx);
    if !cg_is_int_t(it) { return false; }
    let lo, hi = bce_int_range(g_ast_types[it as i64].storage);
    return lo >= 0 && hi < sz;
}

fn cg_find_fill(nid: u32) -> i64 {
    if nid == NO_ID { return -1; }
    var i: i64 = g_cg_fills.len - 1;
    while i >= 0 {
        if g_cg_fills[i].nid == nid { return i; }
        i -= 1;
    }
    return -1;
}

fn cg_has_fill(nid: u32) -> bool {
    return cg_find_fill(nid) >= 0;
}

fn cg_get_fill(nid: u32) -> CgLoc {
    let idx = cg_find_fill(nid);
    if idx >= 0 { return g_cg_fills[idx].loc; }
    return CgLoc {};
}

fn cg_set_fill(nid: u32, lv: CgLoc) {
    let idx = cg_find_fill(nid);
    if idx >= 0 {
        g_cg_fills[idx].loc = lv;
    } else {
        g_cg_fills.push(CgFillEntry { nid: nid, loc: lv });
    }
}

fn cg_clear_fill(nid: u32) {
    let idx = cg_find_fill(nid);
    if idx >= 0 {
        let last = g_cg_fills.len - 1;
        if idx != last { g_cg_fills[idx] = g_cg_fills[last]; }
        g_cg_fills.pop();
    }
}

fn cg_find_subst(nid: u32) -> i64 {
    if nid == NO_ID { return -1; }
    var i: i64 = g_cg_substs.len - 1;
    while i >= 0 {
        if g_cg_substs[i].nid == nid { return i; }
        i -= 1;
    }
    return -1;
}

fn cg_has_subst(nid: u32) -> bool {
    return cg_find_subst(nid) >= 0;
}

fn cg_get_subst(nid: u32) -> CgStr {
    let idx = cg_find_subst(nid);
    if idx >= 0 { return g_cg_substs[idx].s; }
    return CgStr {};
}

fn cg_set_subst(nid: u32, s: CgStr) {
    let idx = cg_find_subst(nid);
    if idx >= 0 {
        g_cg_substs[idx].s = s;
    } else {
        g_cg_substs.push(CgSubstEntry { nid: nid, s: s });
    }
}

fn cg_clear_subst(nid: u32) {
    let idx = cg_find_subst(nid);
    if idx >= 0 {
        let last = g_cg_substs.len - 1;
        if idx != last { g_cg_substs[idx] = g_cg_substs[last]; }
        g_cg_substs.pop();
    }
}

fn cg_type_dump_str(tid: u32) -> CgStr {
    let mark = cg_nest_mark();
    tc_append_type_str(g_cg_nest, tid);
    return cg_nest_to_str(mark);
}

// ============================================================================
// Locations & Array Views (Leaf Helpers)
// ============================================================================

fn cg_fat_ref_loc(x: CgStr, sub: u32) -> CgLoc {
    var lv = CgLoc { t: sub, stk: cg_cat_sc(x, ".stk") };
    if cg_is_frame_obj(sub) {
        let ct = cg_ct(sub, true);
        let off = cg_str_begin();
        cg_str_push_s("(*(");
        cg_str_push_str(ct);
        cg_str_push_s(" *)");
        cg_str_push_str(x);
        cg_str_push_s(".hdr)");
        let s = cg_str_end(off);
        lv.val = true;
        lv.s = s;
        lv.hdr = s;
    } else {
        lv.s = cg_cat_sc(x, ".hdr->base");
        lv.lenlv = cg_cat_sc(x, ".hdr->len");
        lv.hdr = cg_cat_s_str_s("(*", x, ".hdr)");
    }
    return lv;
}

fn cg_bytes_loc(ptr: CgStr, tid: u32, from: CgLoc) -> CgLoc {
    var l = CgLoc {
        t:      tid,
        viaref: from.viaref || g_ast_types[tid as i64].kind == TY_REF,
        stk:    from.stk,
        lenlv:  from.lenlv,
        fl:     from.fl,
        flstk:  from.flstk,
    };
    if cg_is_fix(tid) {
        let ct = cg_ct(tid, true);
        let off = cg_str_begin();
        cg_str_push_s("(*(");
        cg_str_push_str(ct);
        cg_str_push_s(" *)(");
        cg_str_push_str(ptr);
        cg_str_push_s("))");
        l.val = true;
        l.s = cg_str_end(off);
    } else {
        l.val = false;
        l.s = ptr;
    }
    return l;
}

fn cg_rel_origin(rt: u32, faddr: CgStr) -> CgStr {
    let pool = cg_ref_pool(rt);
    if pool == NO_ID { return faddr; }
    return cg_cat_s_str_s("(", cg_pool_base(pool), " - 1)");
}

fn cg_pointee_lv(p: CgStr, tid: u32) -> CgStr {
    let _ = cg_ct(tid, true);
    return cg_cat_s_str_s("(*", p, ")");
}

fn cg_pin_loc(lv: CgLoc&) {
    if lv.val {
        let p = cg_t();
        let ct = cg_ct(lv.t, true);
        cg_b_ind();
        cg_b_str(ct);
        cg_b_s(" *");
        cg_b_str(p);
        cg_b_s(" = &(");
        cg_b_str(lv.s);
        cg_b_s(");\n");
        lv.s = cg_cat_s_str_s("(*", p, ")");
    } else if !cg_is_resz(lv.t) {
        let p = cg_t();
        cg_b_ind();
        cg_b_s("uint8_t *");
        cg_b_str(p);
        cg_b_s(" = ");
        cg_b_str(lv.s);
        cg_b_s(";\n");
        lv.s = p;
    } else {
        let h = cg_t();
        cg_b_ind();
        cg_b_s("k_rhdr *");
        cg_b_str(h);
        cg_b_s(" = &(");
        cg_b_str(lv.hdr);
        cg_b_s(");\n");
        lv.hdr = cg_cat_s_str_s("(*", h, ")");
        lv.s = cg_cat_sc(h, "->base");
        lv.lenlv = cg_cat_sc(h, "->len");
    }
    if lv.stk.len > 0 && !cg_cacheable_stk(lv.stk) {
        let s = cg_t();
        cg_b_ind();
        cg_b_s("k_stack *");
        cg_b_str(s);
        cg_b_s(" = ");
        cg_b_str(lv.stk);
        cg_b_s(";\n");
        lv.stk = s;
    }
    lv.viaref = false;
}

fn cg_field_ptr(base: CgStr, fields_off: u32, fields_len: u32, ftypes_off: u32, fieldidx: i32) -> CgStr {
    let _ = fields_len;
    var off: i64 = 0;
    var cur = CgStr {};
    var i: i32 = 0;
    while i < fieldidx {
        let f = g_ast_fields[(fields_off + (i as u32)) as i64];
        if f.is_pad {
            if f.pad_size > 0 { off += f.pad_size; }
            i += 1;
            continue;
        }
        let ft = g_tc_type_ids[(ftypes_off + (i as u32)) as i64];
        if cg_is_fix(ft) {
            off += cg_fixed_size(ft);
            i += 1;
            continue;
        }
        if cur.len == 0 {
            cur = cg_t();
            cg_b_ind();
            cg_b_s("uint8_t *");
            cg_b_str(cur);
            cg_b_s(" = ");
            cg_b_str(base);
            cg_b_s(" + ");
            cg_b_i64(off);
            cg_b_s(";\n");
        } else if off != 0 {
            cg_b_ind();
            cg_b_str(cur);
            cg_b_s(" += ");
            cg_b_i64(off);
            cg_b_s(";\n");
        }
        off = 0;
        let sx = cg_size_x(ft, cur);
        cg_b_ind();
        cg_b_str(cur);
        cg_b_s(" += ");
        cg_b_str(sx);
        cg_b_s(";\n");
        i += 1;
    }
    if cur.len == 0 {
        if off != 0 {
            let so = cg_str_begin();
            cg_str_push_c('(');
            cg_str_push_str(base);
            cg_str_push_s(" + ");
            cg_str_push_i64(off);
            cg_str_push_c(')');
            return cg_str_end(so);
        }
        return base;
    }
    if off != 0 {
        let so = cg_str_begin();
        cg_str_push_c('(');
        cg_str_push_str(cur);
        cg_str_push_s(" + ");
        cg_str_push_i64(off);
        cg_str_push_c(')');
        return cg_str_end(so);
    }
    return cur;
}

fn cg_raw_array_view(lv: CgLoc, reenter: bool = false) -> CgArrView {
    let tid = lv.t;
    let t = g_ast_types[tid as i64];
    var v = CgArrView {};
    if t.kind == TY_SLICE {
        v.elem = t.sub;
        v.elems = cg_cat_sc(lv.s, ".data");
        v.len = cg_cat_sc(lv.s, ".len");
        v.typedelems = !cg_is_bytes_t(t.sub);
        return v;
    }
    v.elem = t.sub;
    if t.akind == AK_FIXED {
        v.elems = cg_cat_sc(lv.s, ".e");
        v.len = cg_str_i64(cg_arr_size(tid));
        v.typedelems = true;
        return v;
    }
    if t.akind == AK_LIMITED {
        if lv.val {
            v.elems = cg_cat_sc(lv.s, ".e");
            v.len = cg_cat_s_str_s("(int64_t)", lv.s, ".len");
            v.lenlv = cg_cat_sc(lv.s, ".len");
            v.typedelems = true;
        } else {
            v.elems = cg_cat_s_str_s("((", lv.s, ") + 8)");
            v.len = cg_cat_s_str_s("(int64_t)*(k_u32 *)((", lv.s, ") + 4)");
            v.lenlv = cg_cat_s_str_s("(*(k_u32 *)((", lv.s, ") + 4))");
        }
        return v;
    }
    if t.akind == AK_VAR {
        let ls = cg_len_store(tid);
        if ls == IS_VARINT {
            let so = cg_str_begin();
            cg_str_push_c('(');
            cg_str_push_str(lv.s);
            cg_str_push_s(" + K_ULEB_SIZE(");
            cg_str_push_str(lv.s);
            cg_str_push_s("))");
            let elems = cg_str_end(so);
            if reenter {
                v.elems = elems;
            } else {
                let p = cg_t();
                cg_b_ind();
                cg_b_s("uint8_t *");
                cg_b_str(p);
                cg_b_s(" = ");
                cg_b_str(elems);
                cg_b_s(";\n");
                v.elems = p;
            }
            v.len = cg_cat_s_str_s("K_ULEB_READ(", lv.s, ")");
        } else {
            let eo = cg_str_begin();
            cg_str_push_s("((");
            cg_str_push_str(lv.s);
            cg_str_push_s(") + ");
            cg_str_push_i64(cg_int_size(ls));
            cg_str_push_c(')');
            v.elems = cg_str_end(eo);
            let lo = cg_str_begin();
            cg_str_push_s("(int64_t)*(");
            cg_str_push_s(cg_int_ct(ls, true));
            cg_str_push_s(" *)(");
            cg_str_push_str(lv.s);
            cg_str_push_c(')');
            v.len = cg_str_end(lo);
        }
        return v;
    }
    // Grow / grow-shrink: elements at base, length in header.
    v.elems = cg_cat_s_str_s("(", lv.s, ")");
    v.len = cg_cat_s_str_s("(", lv.lenlv, ")");
    v.lenlv = lv.lenlv;
    return v;
}

fn cg_array_view(lv: CgLoc, reenter: bool = false) -> CgArrView {
    var v = cg_raw_array_view(lv, reenter);
    if lv.hlen.len > 0 { v.len = lv.hlen; }
    return v;
}

fn cg_field_root(vid_in: u32) -> u32 {
    var vid = vid_in;
    var steps = 0;
    while steps < 16 {
        if vid == NO_ID || vid >= g_cg_refalias_ep.len { break; }
        if g_cg_refalias_ep[vid as i64] != g_cg_fn_ep { break; }
        if g_cg_aliaspath[vid as i64] != NO_ID { break; }
        vid = g_cg_refalias[vid as i64];
        steps += 1;
    }
    return vid;
}

var g_cg_fv_lookup_path: i32[>..<] = [];

fn cg_find_field_view(rootv: u32, path: const i32[:]) -> i64 {
    var i: i64 = 0;
    while i < g_cg_fieldviews.len {
        let fv = g_cg_fieldviews[i];
        if fv.active && fv.rootv == rootv && fv.path_len == path.len {
            var ok = true;
            var j: i64 = 0;
            while j < path.len {
                if g_cg_fv_paths[fv.path_off + j] != path[j] { ok = false; break; }
                j += 1;
            }
            if ok { return i; }
        }
        i += 1;
    }
    return -1;
}

fn cg_use_field_view(dot_nid: u32, lv: CgLoc&) {
    if lv.lenlv.len == 0 || lv.t == NO_ID || g_ast_types[lv.t as i64].kind != TY_ARRAY ||
       !cg_is_resz(lv.t) || cg_is_frame_obj(lv.t) {
        return;
    }
    g_cg_fv_lookup_path.clear();
    var cur = dot_nid;
    while cur != NO_ID && g_ast_nodes[cur as i64].kind == NK_DOT {
        if !bce_dot_is_field(cur) { return; }
        g_cg_fv_lookup_path.push(g_tc_naux[cur as i64] as i32);
        cur = g_ast_nodes[cur as i64].a;
    }
    if cur == NO_ID || g_ast_nodes[cur as i64].kind != NK_IDENT { return; }
    let vid = g_tc_nsym[cur as i64];
    if vid == NO_ID { return; }
    // Reverse path in-place
    var a: i64 = 0;
    var b = g_cg_fv_lookup_path.len - 1;
    while a < b {
        let tmp = g_cg_fv_lookup_path[a];
        g_cg_fv_lookup_path[a] = g_cg_fv_lookup_path[b];
        g_cg_fv_lookup_path[b] = tmp;
        a += 1;
        b -= 1;
    }
    let idx = cg_find_field_view(cg_field_root(vid), g_cg_fv_lookup_path[..]);
    if idx < 0 { return; }
    lv.s = g_cg_fieldviews[idx].hbase;
    lv.hlen = g_cg_fieldviews[idx].hlen;
}

fn cg_rz_temp_loc(tid: u32, h: CgStr, stk: CgStr) -> CgLoc {
    var l = CgLoc { t: tid, stk: stk, hdr: h };
    if cg_is_frame_obj(tid) {
        l.val = true;
        l.s = h;
    } else {
        l.s = cg_cat_sc(h, ".base");
        l.lenlv = cg_cat_sc(h, ".len");
    }
    return l;
}

fn cg_bytes_addr_of(lv: CgLoc) -> CgStr {
    if lv.val { return cg_cat_ss("(uint8_t *)&", lv.s); }
    return lv.s;
}

fn cg_opt_ptr(x: CgStr, tid: u32) -> CgStr {
    if tid != NO_ID && g_ast_types[tid as i64].kind == TY_REF && cg_is_resz(g_ast_types[tid as i64].sub) {
        return cg_cat_sc(x, ".hdr");
    }
    return x;
}

// ============================================================================
// Integer/Float Literal Formatting & Static String/Blob Data
// ============================================================================

fn cg_int_str(v: i64) -> CgStr {
    if v == (-9223372036854775807 - 1) { return cg_str_add("(-9223372036854775807LL - 1)"); }
    if v == -2147483648 { return cg_str_add("(-2147483647 - 1)"); }
    if v > 2147483647 || v < -2147483648 {
        let off = cg_str_begin();
        cg_str_push_i64(v);
        cg_str_push_s("LL");
        return cg_str_end(off);
    }
    return cg_str_i64(v);
}

fn cg_flt_str(v: f64, f32_mode: bool) -> CgStr {
    if v != v { return cg_str_add("NAN"); }
    let d = v - v;
    if d != 0.0 {
        return if v > 0.0 { cg_str_add("INFINITY") } else { cg_str_add("(-INFINITY)") };
    }
    // Halfway between FLT_MAX and 2^128: (2 - 2^-24) * 2^127 = 3.4028235677973366e38
    if f32_mode && (v >= 3.4028235677973366e38 || v <= -3.4028235677973366e38) {
        return if v > 0.0 { cg_str_add("INFINITY") } else { cg_str_add("(-INFINITY)") };
    }
    let off = g_cg_pool.len as u32;
    format(g_cg_pool, v);
    if f32_mode { g_cg_pool.push('f'); }
    return CgStr { off: off, len: (g_cg_pool.len as u32) - off };
}

fn cg_str_raw(v: const u8[:]) -> CgStr {
    let ok, idx = cg_smap_get(g_cg_strdata_tbl[..], v);
    if ok { return g_cg_str_vals[idx as i64]; }
    let key = cg_str_add(v);
    let name = cg_unique(cg_cat_si("k_str", g_cg_strdata_cnt));
    let lit = cg_cstr(v);
    cg_out_s(g_cg_pdata, "static const uint8_t ");
    cg_out_str(g_cg_pdata, name);
    cg_out_c(g_cg_pdata, '[');
    cg_out_i64(g_cg_pdata, if v.len > 0 { v.len } else { 1 });
    cg_out_s(g_cg_pdata, "] = ");
    cg_out_str(g_cg_pdata, lit);
    cg_out_s(g_cg_pdata, ";\n");
    let expr = cg_cat_s_str_s("((uint8_t *)", name, ")");
    let _ = cg_strmap_put(g_cg_strdata_tbl, g_cg_strdata_cnt, key, expr);
    return expr;
}

fn cg_blob_raw(v: const u8[:]) -> CgStr {
    let ok, idx = cg_smap_get(g_cg_blobdata_tbl[..], v);
    if ok { return g_cg_str_vals[idx as i64]; }
    let key = cg_str_add(v);
    let name = cg_unique(cg_cat_si("k_blob", g_cg_blobdata_cnt));
    cg_out_s(g_cg_pdata, "static const uint8_t ");
    cg_out_str(g_cg_pdata, name);
    cg_out_c(g_cg_pdata, '[');
    cg_out_i64(g_cg_pdata, if v.len > 0 { v.len } else { 1 });
    cg_out_s(g_cg_pdata, "] = {");
    var i: i64 = 0;
    while i < v.len {
        if (i % 24) == 0 { cg_out_s(g_cg_pdata, "\n   "); }
        cg_out_c(g_cg_pdata, ' ');
        cg_out_i64(g_cg_pdata, v[i]);
        cg_out_c(g_cg_pdata, ',');
        i += 1;
    }
    cg_out_s(g_cg_pdata, "\n};\n");
    let expr = cg_cat_s_str_s("((uint8_t *)", name, ")");
    let _ = cg_strmap_put(g_cg_blobdata_tbl, g_cg_blobdata_cnt, key, expr);
    return expr;
}

fn cg_gen_str_bytes(sl_nid: u32) -> CgStr {
    let et = tc_get_node_ty(sl_nid);
    let sval = ast_str(g_ast_nodes[sl_nid as i64].text);
    let m = cg_mangle(et);
    let koff = cg_str_begin();
    cg_str_push_str(m);
    cg_str_push_c('|');
    cg_str_push_s(sval);
    let key = cg_str_end(koff);
    let ok, existing = cg_strmap_get(g_cg_strval_tbl[..], key);
    if ok { return existing; }
    let ls = cg_len_store(et);
    let name = cg_unique(cg_cat_si("k_strv", g_cg_strval_cnt));
    if ls == IS_VARINT {
        g_cg_tmp2.clear();
        var rem = sval.len as u64;
        var more = true;
        while more {
            var b = (rem & 0x7F) as u8;
            rem = rem >> 7;
            if rem != 0 { b = b | 0x80; }
            else { more = false; }
            g_cg_tmp2.push(b);
        }
        g_cg_tmp2.append(sval);
        let lit = cg_cstr(g_cg_tmp2[..]);
        cg_out_s(g_cg_pdata, "static const uint8_t ");
        cg_out_str(g_cg_pdata, name);
        cg_out_c(g_cg_pdata, '[');
        cg_out_i64(g_cg_pdata, g_cg_tmp2.len);
        cg_out_s(g_cg_pdata, "] = ");
        cg_out_str(g_cg_pdata, lit);
        cg_out_s(g_cg_pdata, ";\n");
    } else {
        let lit = cg_cstr(sval);
        cg_out_s(g_cg_pdata, "static const struct { ");
        cg_out_s(g_cg_pdata, cg_int_ct(ls, true));
        cg_out_s(g_cg_pdata, " len; uint8_t s[");
        cg_out_i64(g_cg_pdata, if sval.len > 0 { sval.len } else { 1 });
        cg_out_s(g_cg_pdata, "]; } ");
        cg_out_str(g_cg_pdata, name);
        cg_out_s(g_cg_pdata, " = { ");
        cg_out_i64(g_cg_pdata, sval.len);
        cg_out_s(g_cg_pdata, ", ");
        cg_out_str(g_cg_pdata, lit);
        cg_out_s(g_cg_pdata, " };\n");
    }
    let expr = cg_cat_s_str_s("((uint8_t *)&", name, ")");
    let _ = cg_strmap_put(g_cg_strval_tbl, g_cg_strval_cnt, key, expr);
    return expr;
}

// ============================================================================
// Scalar Arithmetic, Division & Structural Equality
// ============================================================================

fn cg_div_pure(s: i8, x: CgStr) -> CgStr {
    var core_b: i64 = x.off;
    var core_e: i64 = x.off + x.len;
    while core_e - core_b > 2 && g_cg_pool[core_b] == '(' && g_cg_pool[core_e - 1] == ')' {
        var inner_paren = false;
        var k = core_b + 1;
        while k < core_e - 1 {
            let c = g_cg_pool[k];
            if c == '(' || c == ')' { inner_paren = true; break; }
            k += 1;
        }
        if inner_paren { break; }
        core_b += 1;
        core_e -= 1;
    }
    let clen = core_e - core_b;
    var is_name = clen > 0 && !sh_is_digit(g_cg_pool[core_b]);
    var is_num = clen > 0 && sh_is_digit(g_cg_pool[core_b]);
    var k = core_b;
    while k < core_e {
        let c = g_cg_pool[k];
        if !cg_is_id_char(c) { is_name = false; }
        if !sh_is_digit(c) && c != 'u' && c != 'U' && c != 'l' && c != 'L' { is_num = false; }
        k += 1;
    }
    if is_name || is_num {
        return CgStr { off: core_b as u32, len: clen as u32 };
    }
    let tv = cg_t();
    cg_b_ind();
    cg_b_s(cg_int_ct(s, false));
    cg_b_c(' ');
    cg_b_str(tv);
    cg_b_s(" = ");
    cg_b_str(x);
    cg_b_s(";\n");
    return tv;
}

fn cg_div_x(is_div: bool, s: i8, l: CgStr, r: CgStr, fileidx: i32, line: u32) -> CgStr {
    let a = cg_div_pure(s, l);
    let b = cg_div_pure(s, r);
    let loc = cg_loc_args(fileidx, line);
    if is_div {
        let off = cg_str_begin();
        cg_str_push_s("k_div_");
        cg_str_push_s(cg_int_sfx(s));
        cg_str_push_c('(');
        cg_str_push_str(a);
        cg_str_push_s(", ");
        cg_str_push_str(b);
        cg_str_push_s(", ");
        cg_str_push_str(loc);
        cg_str_push_c(')');
        return cg_str_end(off);
    }
    if ast_int_is_unsigned(s) {
        let off = cg_str_begin();
        cg_str_push_s("k_mod_");
        cg_str_push_s(cg_int_sfx(s));
        cg_str_push_c('(');
        cg_str_push_str(a);
        cg_str_push_s(", ");
        cg_str_push_str(b);
        cg_str_push_s(", ");
        cg_str_push_str(loc);
        cg_str_push_c(')');
        return cg_str_end(off);
    }
    let tv = cg_t();
    cg_b_ind();
    cg_b_s("int64_t ");
    cg_b_str(tv);
    cg_b_s(";\n");
    let off = cg_str_begin();
    cg_str_push_s("k_mod_");
    cg_str_push_s(cg_int_sfx(s));
    cg_str_push_c('(');
    cg_str_push_str(tv);
    cg_str_push_s(", ");
    cg_str_push_str(a);
    cg_str_push_s(", ");
    cg_str_push_str(b);
    cg_str_push_s(", ");
    cg_str_push_str(loc);
    cg_str_push_c(')');
    return cg_str_end(off);
}

fn cg_arith_x(op_in: u8, tid: u32, l: CgStr, r: CgStr, fileidx: i32, line: u32,
              nonneg: bool = false, lx_in: CgStr = CgStr {}, rx_in: CgStr = CgStr {}) -> CgStr {
    let op = match op_in {
        TK_PLUSEQ => TK_PLUS,
        TK_MINUSEQ => TK_MINUS,
        TK_MULEQ => TK_MUL,
        TK_DIVEQ => TK_DIV,
        TK_MODEQ => TK_MOD,
        TK_ANDEQ => TK_BITAND,
        TK_OREQ => TK_BITOR,
        TK_XOREQ => TK_XOR,
        TK_SHLEQ => TK_SHL,
        TK_SHREQ => TK_SHR,
        _ => op_in,
    };
    let ct = cg_ct(tid, true);
    var lx = lx_in;
    var rx = rx_in;
    if lx.len == 0 {
        let o = cg_str_begin();
        cg_str_push_c('(');
        cg_str_push_str(ct);
        cg_str_push_s(")(");
        cg_str_push_str(l);
        cg_str_push_c(')');
        lx = cg_str_end(o);
    }
    if rx.len == 0 {
        let o = cg_str_begin();
        cg_str_push_c('(');
        cg_str_push_str(ct);
        cg_str_push_s(")(");
        cg_str_push_str(r);
        cg_str_push_c(')');
        rx = cg_str_end(o);
    }
    let t = g_ast_types[tid as i64];
    if t.kind == TY_FLT {
        if op == TK_MOD {
            let o = cg_str_begin();
            cg_str_push_s(if t.storage == FS_F32 { "fmodf(" } else { "fmod(" });
            cg_str_push_str(lx);
            cg_str_push_s(", ");
            cg_str_push_str(rx);
            cg_str_push_c(')');
            return cg_str_end(o);
        }
        let os = if op == TK_PLUS { " + " }
                 else if op == TK_MINUS { " - " }
                 else if op == TK_MUL { " * " }
                 else { " / " };
        let o = cg_str_begin();
        cg_str_push_c('(');
        cg_str_push_str(lx);
        cg_str_push_s(os);
        cg_str_push_str(rx);
        cg_str_push_c(')');
        return cg_str_end(o);
    }
    let s = t.storage;
    let sfx = cg_int_sfx(s);
    if op == TK_PLUS || op == TK_MINUS || op == TK_MUL {
        let fn_pre = if op == TK_PLUS { "k_add_" } else if op == TK_MINUS { "k_sub_" } else { "k_mul_" };
        let ovf = cg_ovf_loc_args(s, fileidx, line);
        let o = cg_str_begin();
        cg_str_push_s(fn_pre);
        cg_str_push_s(sfx);
        cg_str_push_c('(');
        cg_str_push_str(l);
        cg_str_push_s(", ");
        cg_str_push_str(r);
        cg_str_push_str(ovf);
        cg_str_push_c(')');
        return cg_str_end(o);
    }
    if op == TK_DIV || op == TK_MOD {
        if !nonneg { return cg_div_x(op == TK_DIV, s, l, r, fileidx, line); }
        let o = cg_str_begin();
        cg_str_push_c('(');
        cg_str_push_str(ct);
        cg_str_push_s(")((uint64_t)(");
        cg_str_push_str(lx);
        cg_str_push_s(if op == TK_DIV { ") / " } else { ") % " });
        cg_str_push_s("(uint64_t)(");
        cg_str_push_str(rx);
        cg_str_push_s("))");
        return cg_str_end(o);
    }
    if op == TK_BITAND || op == TK_BITOR || op == TK_XOR {
        let bs = if op == TK_BITAND { " & " } else if op == TK_BITOR { " | " } else { " ^ " };
        let o = cg_str_begin();
        cg_str_push_c('(');
        cg_str_push_str(ct);
        cg_str_push_s(")(");
        cg_str_push_str(lx);
        cg_str_push_s(bs);
        cg_str_push_str(rx);
        cg_str_push_c(')');
        return cg_str_end(o);
    }
    if op == TK_SHL {
        let o = cg_str_begin();
        cg_str_push_s("k_shl_");
        cg_str_push_s(sfx);
        cg_str_push_c('(');
        cg_str_push_str(l);
        cg_str_push_s(", (int64_t)(");
        cg_str_push_str(r);
        cg_str_push_s("))");
        return cg_str_end(o);
    }
    if op == TK_SHR {
        if !nonneg {
            let o = cg_str_begin();
            cg_str_push_s("k_shr_");
            cg_str_push_s(sfx);
            cg_str_push_c('(');
            cg_str_push_str(l);
            cg_str_push_s(", (int64_t)(");
            cg_str_push_str(r);
            cg_str_push_s("))");
            return cg_str_end(o);
        }
        let o = cg_str_begin();
        cg_str_push_c('(');
        cg_str_push_str(ct);
        cg_str_push_s(")((uint64_t)(");
        cg_str_push_str(lx);
        cg_str_push_s(") >> ((int64_t)(");
        cg_str_push_str(r);
        cg_str_push_s(") & ");
        cg_str_push_i64(cg_int_bits(s) - 1);
        cg_str_push_s("))");
        return cg_str_end(o);
    }
    return l;
}

fn cg_gen_range_eq(elem: u32, ae: CgStr, an: CgStr, be: CgStr, bn: CgStr) -> CgStr {
    let tv = cg_t();
    cg_b_ind();
    cg_b_s("uint8_t ");
    cg_b_str(tv);
    cg_b_s(" = ");
    cg_b_str(an);
    cg_b_s(" == ");
    cg_b_str(bn);
    cg_b_s(";\n");
    cg_b_ind();
    cg_b_s("if (");
    cg_b_str(tv);
    cg_b_s(") {\n");
    g_cg_ind += 1;
    if cg_scalar_eq(elem) && cg_bitwise_eq(elem) {
        let esz = cg_fixed_size(elem);
        cg_b_ind();
        cg_b_str(tv);
        cg_b_s(" = k_memeq(");
        cg_b_str(ae);
        cg_b_s(", ");
        cg_b_str(be);
        cg_b_s(", (size_t)((");
        cg_b_str(an);
        cg_b_s(") * ");
        cg_b_i64(esz);
        cg_b_s("));\n");
    } else if cg_is_fix(elem) {
        let pa = cg_t();
        let pb = cg_t();
        let iv = cg_t();
        let ct = cg_ct(elem, true);
        cg_b_ind();
        cg_b_s("const ");
        cg_b_str(ct);
        cg_b_s(" *");
        cg_b_str(pa);
        cg_b_s(" = (const ");
        cg_b_str(ct);
        cg_b_s(" *)(");
        cg_b_str(ae);
        cg_b_s(");\n");
        cg_b_ind();
        cg_b_s("const ");
        cg_b_str(ct);
        cg_b_s(" *");
        cg_b_str(pb);
        cg_b_s(" = (const ");
        cg_b_str(ct);
        cg_b_s(" *)(");
        cg_b_str(be);
        cg_b_s(");\n");
        cg_b_ind();
        cg_b_s("for (int64_t ");
        cg_b_str(iv);
        cg_b_s(" = 0; ");
        cg_b_str(tv);
        cg_b_s(" && ");
        cg_b_str(iv);
        cg_b_s(" < (");
        cg_b_str(an);
        cg_b_s("); ");
        cg_b_str(iv);
        cg_b_s("++)\n");
        let a_el = cg_cat_str_s_str(pa, "[", cg_cat_sc(iv, "]"));
        let b_el = cg_cat_str_s_str(pb, "[", cg_cat_sc(iv, "]"));
        let eq = cg_eq_x(elem, a_el, b_el);
        cg_b_ind();
        cg_b_s("    ");
        cg_b_str(tv);
        cg_b_s(" = ");
        cg_b_str(eq);
        cg_b_s(";\n");
    } else {
        let pa = cg_t();
        let pb = cg_t();
        let iv = cg_t();
        cg_b_ind();
        cg_b_s("const uint8_t *");
        cg_b_str(pa);
        cg_b_s(" = (const uint8_t *)(");
        cg_b_str(ae);
        cg_b_s("), *");
        cg_b_str(pb);
        cg_b_s(" = (const uint8_t *)(");
        cg_b_str(be);
        cg_b_s(");\n");
        cg_b_ind();
        cg_b_s("for (int64_t ");
        cg_b_str(iv);
        cg_b_s(" = 0; ");
        cg_b_str(tv);
        cg_b_s(" && ");
        cg_b_str(iv);
        cg_b_s(" < (");
        cg_b_str(an);
        cg_b_s("); ");
        cg_b_str(iv);
        cg_b_s("++) {\n");
        g_cg_ind += 1;
        let eqfn = cg_eq_fn(elem);
        cg_b_ind();
        cg_b_str(tv);
        cg_b_s(" = ");
        cg_b_str(eqfn);
        cg_b_c('(');
        cg_b_str(pa);
        cg_b_s(", ");
        cg_b_str(pb);
        cg_b_s(");\n");
        let sa = cg_size_x(elem, pa);
        let sb = cg_size_x(elem, pb);
        cg_b_ind();
        cg_b_str(pa);
        cg_b_s(" += ");
        cg_b_str(sa);
        cg_b_s("; ");
        cg_b_str(pb);
        cg_b_s(" += ");
        cg_b_str(sb);
        cg_b_s(";\n");
        g_cg_ind -= 1;
        cg_l1("}");
    }
    g_cg_ind -= 1;
    cg_l1("}");
    return tv;
}

fn cg_gen_slice_eq(st: u32, l: CgStr, r: CgStr) -> CgStr {
    return cg_gen_range_eq(g_ast_types[st as i64].sub,
                           cg_cat_sc(l, ".data"), cg_cat_sc(l, ".len"),
                           cg_cat_sc(r, ".data"), cg_cat_sc(r, ".len"));
}

fn cg_gen_equality(lt: u32, l: CgStr, r: CgStr) -> CgStr {
    if g_ast_types[lt as i64].kind == TY_SLICE {
        return cg_gen_slice_eq(lt, l, r);
    }
    return cg_eq_x(lt, l, r);
}

// ============================================================================
// Elementwise Arithmetic & K_VEC SIMD (preserving 8-byte f32 pairs!)
// ============================================================================

recursive fn cg_vec_shape_walk(tid: u32, sto: i8&, n: i64&, ok: bool&) {
    if !ok { return; }
    let t = g_ast_types[tid as i64];
    if t.kind == TY_FLT {
        if sto < 0 { sto = t.storage; }
        else if sto != t.storage { ok = false; }
        n += 1;
        if n > 16 { ok = false; }
        return;
    }
    if t.kind == TY_STRUCT {
        let inst = g_tc_sinsts[cg_si(tid) as i64];
        let st = g_ast_structs[inst.st_id as i64];
        var i: u32 = 0;
        while i < st.fields_len {
            if !g_ast_fields[(st.fields_off + i) as i64].is_pad {
                cg_vec_shape_walk(g_tc_type_ids[(inst.ftypes_off + i) as i64], sto, n, ok);
            }
            i += 1;
        }
        return;
    }
    if t.kind == TY_ARRAY {
        let asz = cg_arr_size(tid);
        if t.akind != AK_FIXED || asz > 16 { ok = false; return; }
        var i: i64 = 0;
        while i < asz {
            cg_vec_shape_walk(t.sub, sto, n, ok);
            i += 1;
        }
        return;
    }
    ok = false;
}

fn cg_vec_shape(tid: u32) -> bool, i8, i64 {
    if cg_fixed_size(tid) > 64 { return false, FS_F64, 0; }
    var sto: i8  = -1;
    var n:   i64 = 0;
    var ok = true;
    cg_vec_shape_walk(tid, sto, n, ok);
    if !ok || sto < 0 || (n != 2 && n != 4 && n != 8 && n != 16) {
        return false, FS_F64, 0;
    }
    let bytes = n * (if sto == FS_F32 { 4 } else { 8 });
    // Preserves 8-byte f32 pairs (lowers to fadd.2s on aarch64) alongside 16/32/64.
    let fits = (bytes == 8 || bytes == 16 || bytes == 32 || bytes == 64) && cg_fixed_size(tid) == bytes;
    return fits, sto, n;
}

fn cg_vec_type(fs: i8, n: i64) -> CgStr {
    let o = cg_str_begin();
    cg_str_push_s("k_v");
    cg_str_push_s(cg_flt_storage_name(fs));
    cg_str_push_c('_');
    cg_str_push_i64(n);
    return cg_str_end(o);
}

fn cg_vec_operand(tid: u32, fs: i8, x: CgStr, scalar: bool) -> CgStr {
    let v = cg_t();
    if scalar {
        let ect = if fs == FS_F32 { "float" } else { "double" };
        cg_b_ind();
        cg_b_s(ect);
        cg_b_c(' ');
        cg_b_str(v);
        cg_b_s(" = (");
        cg_b_s(ect);
        cg_b_s(")(");
        cg_b_str(x);
        cg_b_s(");\n");
    } else {
        let ct = cg_ct(tid, true);
        cg_b_ind();
        cg_b_str(ct);
        cg_b_c(' ');
        cg_b_str(v);
        cg_b_s(" = ");
        cg_b_str(x);
        cg_b_s(";\n");
    }
    return v;
}

fn cg_vec_load(vt: CgStr, n: i64, v: CgStr, scalar: bool) -> CgStr {
    let o = cg_str_begin();
    if !scalar {
        cg_str_push_s("K_VLD(");
        cg_str_push_str(vt);
        cg_str_push_s(", &");
        cg_str_push_str(v);
        cg_str_push_c(')');
        return cg_str_end(o);
    }
    cg_str_push_s("((");
    cg_str_push_str(vt);
    cg_str_push_s("){ ");
    var i: i64 = 0;
    while i < n {
        if i > 0 { cg_str_push_s(", "); }
        cg_str_push_str(v);
        i += 1;
    }
    cg_str_push_s(" })");
    return cg_str_end(o);
}

recursive fn cg_elemwise_bin_leaves(tid: u32, path: CgStr, op: u8, fileidx: i32, line: u32,
                                    l: CgStr, r: CgStr, dst: CgStr, lscalar: bool, rscalar: bool) {
    let t = g_ast_types[tid as i64];
    if t.kind == TY_INT || t.kind == TY_FLT {
        let a = if lscalar { cg_cat_s_str_s("(", l, ")") } else { cg_cat_str_s_str(cg_cat_s_str_s("(", l, ")"), "", path) };
        let c = if rscalar { cg_cat_s_str_s("(", r, ")") } else { cg_cat_str_s_str(cg_cat_s_str_s("(", r, ")"), "", path) };
        let res = cg_arith_x(op, tid, a, c, fileidx, line, false, a, c);
        cg_b_ind();
        cg_b_str(dst);
        cg_b_str(path);
        cg_b_s(" = ");
        cg_b_str(res);
        cg_b_s(";\n");
        return;
    }
    if t.kind == TY_STRUCT {
        let inst = g_tc_sinsts[cg_si(tid) as i64];
        let st = g_ast_structs[inst.st_id as i64];
        var i: u32 = 0;
        while i < st.fields_len {
            let f = g_ast_fields[(st.fields_off + i) as i64];
            if !f.is_pad {
                let np = cg_cat_str_s_str(path, ".", cg_sanitize_ast(f.name));
                cg_elemwise_bin_leaves(g_tc_type_ids[(inst.ftypes_off + i) as i64], np, op, fileidx, line,
                                       l, r, dst, lscalar, rscalar);
            }
            i += 1;
        }
        return;
    }
    if t.kind == TY_ARRAY {
        let iv = cg_t();
        cg_b_ind();
        cg_b_s("for (int64_t ");
        cg_b_str(iv);
        cg_b_s(" = 0; ");
        cg_b_str(iv);
        cg_b_s(" < ");
        cg_b_i64(cg_arr_size(tid));
        cg_b_s("; ");
        cg_b_str(iv);
        cg_b_s("++) {\n");
        g_cg_ind += 1;
        let np = cg_cat_str_s_str(path, ".e[", cg_cat_sc(iv, "]"));
        cg_elemwise_bin_leaves(t.sub, np, op, fileidx, line, l, r, dst, lscalar, rscalar);
        g_cg_ind -= 1;
        cg_l1("}");
    }
}

recursive fn cg_elemwise_neg_leaves(tid: u32, path: CgStr, fileidx: i32, line: u32,
                                    x: CgStr, dst: CgStr) {
    let t = g_ast_types[tid as i64];
    if t.kind == TY_INT || t.kind == TY_FLT {
        let a = cg_cat2(cg_cat_s_str_s("(", x, ")"), path);
        cg_b_ind();
        cg_b_str(dst);
        cg_b_str(path);
        cg_b_s(" = ");
        if t.kind == TY_FLT {
            cg_b_s("(-");
            cg_b_str(a);
            cg_b_s(");\n");
        } else {
            let ovf = cg_ovf_loc_args(t.storage, fileidx, line);
            cg_b_s("k_neg_");
            cg_b_s(cg_int_sfx(t.storage));
            cg_b_c('(');
            cg_b_str(a);
            cg_b_str(ovf);
            cg_b_s(");\n");
        }
        return;
    }
    if t.kind == TY_STRUCT {
        let inst = g_tc_sinsts[cg_si(tid) as i64];
        let st = g_ast_structs[inst.st_id as i64];
        var i: u32 = 0;
        while i < st.fields_len {
            let f = g_ast_fields[(st.fields_off + i) as i64];
            if !f.is_pad {
                let np = cg_cat_str_s_str(path, ".", cg_sanitize_ast(f.name));
                cg_elemwise_neg_leaves(g_tc_type_ids[(inst.ftypes_off + i) as i64], np, fileidx, line, x, dst);
            }
            i += 1;
        }
        return;
    }
    if t.kind == TY_ARRAY {
        let iv = cg_t();
        cg_b_ind();
        cg_b_s("for (int64_t ");
        cg_b_str(iv);
        cg_b_s(" = 0; ");
        cg_b_str(iv);
        cg_b_s(" < ");
        cg_b_i64(cg_arr_size(tid));
        cg_b_s("; ");
        cg_b_str(iv);
        cg_b_s("++) {\n");
        g_cg_ind += 1;
        let np = cg_cat_str_s_str(path, ".e[", cg_cat_sc(iv, "]"));
        cg_elemwise_neg_leaves(t.sub, np, fileidx, line, x, dst);
        g_cg_ind -= 1;
        cg_l1("}");
    }
}

fn cg_gen_elemwise_into(tid: u32, op: u8, fileidx: i32, line: u32,
                        l: CgStr, r: CgStr, dst: CgStr, lscalar: bool, rscalar: bool) {
    let op_s = if op == TK_PLUS || op == TK_PLUSEQ { " + " }
               else if op == TK_MINUS || op == TK_MINUSEQ { " - " }
               else if op == TK_MUL || op == TK_MULEQ { " * " }
               else if op == TK_DIV || op == TK_DIVEQ { " / " }
               else { "" };
    var v_ok = false;
    var fs: i8  = FS_F64;
    var n:  i64 = 0;
    if op_s.len > 0 { v_ok, fs, n = cg_vec_shape(tid); }
    if v_ok {
        cg_l1("#if K_VEC");
        let a = cg_vec_operand(tid, fs, l, lscalar);
        let b = cg_vec_operand(tid, fs, r, rscalar);
        let vt = cg_vec_type(fs, n);
        let la = cg_vec_load(vt, n, a, lscalar);
        let lb = cg_vec_load(vt, n, b, rscalar);
        cg_b_ind();
        cg_b_s("K_VST(");
        cg_b_str(vt);
        cg_b_s(", &(");
        cg_b_str(dst);
        cg_b_s("), ");
        cg_b_str(la);
        cg_b_s(op_s);
        cg_b_str(lb);
        cg_b_s(");\n");
        cg_l1("#else");
    }
    cg_elemwise_bin_leaves(tid, CgStr {}, op, fileidx, line, l, r, dst, lscalar, rscalar);
    if v_ok { cg_l1("#endif"); }
}

fn cg_gen_elemwise_neg_into(tid: u32, fileidx: i32, line: u32, x: CgStr, dst: CgStr) {
    let v_ok, fs, n = cg_vec_shape(tid);
    if v_ok {
        cg_l1("#if K_VEC");
        let a = cg_vec_operand(tid, fs, x, false);
        let vt = cg_vec_type(fs, n);
        let la = cg_vec_load(vt, n, a, false);
        cg_b_ind();
        cg_b_s("K_VST(");
        cg_b_str(vt);
        cg_b_s(", &(");
        cg_b_str(dst);
        cg_b_s("), -");
        cg_b_str(la);
        cg_b_s(");\n");
        cg_l1("#else");
    }
    cg_elemwise_neg_leaves(tid, CgStr {}, fileidx, line, x, dst);
    if v_ok { cg_l1("#endif"); }
}

fn cg_gen_elemwise(bin_nid: u32, l: CgStr, r: CgStr) -> CgStr {
    let bn = g_ast_nodes[bin_nid as i64];
    let et = tc_get_node_ty(bin_nid);
    let tv = cg_fixed_local(et, cg_t());
    let lk = g_ast_types[cg_operand_t(tc_get_node_ty(bn.a)) as i64].kind;
    let rk = g_ast_types[cg_operand_t(tc_get_node_ty(bn.b)) as i64].kind;
    let ek = g_ast_types[et as i64].kind;
    cg_gen_elemwise_into(et, bn.op, bn.fileidx, bn.line, l, r, tv, lk != ek, rk != ek);
    return tv;
}

// ============================================================================
// Stack Construction, Whole-Store, Varint & Relative Reference Leaf Helpers
// ============================================================================

fn cg_whole_store(tid: u32) -> bool {
    let sz = cg_fixed_size(tid);
    let t = g_ast_types[tid as i64];
    let agg = t.kind == TY_STRUCT || t.kind == TY_VARIANT || t.kind == TY_ARRAY ||
              (t.kind == TY_ENUM && (t.flags & TYF_VARMODE) == 0);
    return agg && (sz == 2 || sz == 4 || sz == 8);
}

fn cg_store_whole(p: CgStr, tid: u32, x: CgStr) {
    let sz = cg_fixed_size(tid);
    if !cg_whole_store(tid) {
        let ct = cg_ct(tid, true);
        cg_b_ind();
        cg_b_s("*(");
        cg_b_str(ct);
        cg_b_s(" *)");
        cg_b_str(p);
        cg_b_s(" = ");
        cg_b_str(x);
        cg_b_s(";\n");
        return;
    }
    var v = x;
    if !cg_is_c_name_str(v) {
        v = cg_fixed_local(tid, cg_t(), x);
    }
    let w = cg_t();
    cg_b_ind();
    cg_b_s(if sz == 8 { "uint64_t " } else if sz == 4 { "uint32_t " } else { "uint16_t " });
    cg_b_str(w);
    cg_b_s(";\n");
    cg_b_ind();
    cg_b_s("K_MEMCPY(&");
    cg_b_str(w);
    cg_b_s(", &");
    cg_b_str(v);
    cg_b_s(", ");
    cg_b_i64(sz);
    cg_b_s(");\n");
    cg_b_ind();
    cg_b_s("K_MEMCPY(");
    cg_b_str(p);
    cg_b_s(", &");
    cg_b_str(w);
    cg_b_s(", ");
    cg_b_i64(sz);
    cg_b_s(");\n");
}

fn cg_emit_val_store(stk: CgStr, tid: u32, x: CgStr) {
    let sz = cg_fixed_size(tid);
    if sz == 0 {
        cg_b_ind();
        cg_b_s("(void)(");
        cg_b_str(x);
        cg_b_s(");\n");
        return;
    }
    let szs = cg_str_i64(sz);
    cg_room(stk, szs);
    cg_store_whole(cg_top(stk), tid, x);
    cg_bump(stk, szs);
}

fn cg_emit_len_check(ls: i8, n: CgStr) {
    if ls == IS_VARINT || cg_int_size(ls) == 8 { return; }
    let max_v: u64 = ((1 as u64) << ((cg_int_size(ls) * 8) as u64)) - 1;
    cg_b_ind();
    cg_b_s("if ((uint64_t)(");
    cg_b_str(n);
    cg_b_s(") > ");
    sh_append_u64(g_cg_body, max_v);
    cg_b_s("ull) k_panic(\"array length exceeds storage range\");\n");
}

fn cg_emit_len_store(stk: CgStr, ls: i8, n: CgStr) {
    cg_emit_len_check(ls, n);
    if ls == IS_VARINT {
        cg_room(stk, cg_str_add("10"));
        let top = cg_top(stk);
        let o = cg_str_begin();
        cg_str_push_s("k_uleb_write(");
        cg_str_push_str(top);
        cg_str_push_s(", (uint64_t)(");
        cg_str_push_str(n);
        cg_str_push_s("))");
        cg_bump(stk, cg_str_end(o));
    } else {
        let szs = cg_str_i64(cg_int_size(ls));
        cg_room(stk, szs);
        let top = cg_top(stk);
        let ict = cg_int_ct(ls, true);
        cg_b_ind();
        cg_b_s("*(");
        cg_b_s(ict);
        cg_b_s(" *)");
        cg_b_str(top);
        cg_b_s(" = (");
        cg_b_s(ict);
        cg_b_s(")(");
        cg_b_str(n);
        cg_b_s(");\n");
        cg_bump(stk, szs);
    }
}

fn cg_emit_array_count(stk: CgStr, at: u32, lenlv: CgStr, n: CgStr, check: bool = false) {
    let ak = g_ast_types[at as i64].akind;
    if ak == AK_VAR {
        if lenlv.len > 0 {
            cg_b_ind();
            cg_b_str(lenlv);
            cg_b_s(" = ");
            cg_b_str(n);
            cg_b_s(";\n");
        } else {
            cg_emit_len_store(stk, cg_len_store(at), n);
        }
        return;
    }
    if ak == AK_LIMITED {
        if check { cg_emit_len_check(IS_U32, n); }
        let x = if check { cg_cat_ss("(uint32_t)", n) } else { n };
        let eight = cg_str_add("8");
        cg_room(stk, eight);
        let top = cg_top(stk);
        cg_b_ind();
        cg_b_s("*(k_u32 *)");
        cg_b_str(top);
        cg_b_s(" = ");
        cg_b_str(x);
        cg_b_s(";\n");
        cg_b_ind();
        cg_b_s("*(k_u32 *)(");
        cg_b_str(top);
        cg_b_s(" + 4) = ");
        cg_b_str(x);
        cg_b_s(";\n");
        cg_bump(stk, eight);
        return;
    }
    cg_b_ind();
    cg_b_str(lenlv);
    cg_b_s(" = ");
    cg_b_str(n);
    cg_b_s(";\n");
}

// Select the second byte only for a continuation. For a single-byte
// value the indexed load repeats byte zero, even at the end of a page.
// Only a second continuation permits reading byte two. For a terminating
// third group, strip the continuation flags and account for the sign bit
// by shifting the upper payloads by 6 and 13. Longer values use the decoder.
fn cg_load_varint(address: CgStr) -> CgStr {
    if !g_cg_opts.noelide && !g_cg_opts.checked_data_stacks {
        let ptr = cg_t();
        let b = cg_t();
        let high = cg_t();
        let v = cg_t();
        cg_b_ind(); cg_b_s("const uint8_t *"); cg_b_str(ptr); cg_b_s(" = "); cg_b_str(address); cg_b_s(";\n");
        cg_b_ind(); cg_b_s("unsigned "); cg_b_str(b); cg_b_s(" = *"); cg_b_str(ptr); cg_b_s(";\n");
        cg_b_ind(); cg_b_s("unsigned "); cg_b_str(high); cg_b_s(" = "); cg_b_str(ptr);
        cg_b_c('['); cg_b_str(b); cg_b_s(" >> 7];\n");
        cg_b_ind(); cg_b_s("int64_t "); cg_b_str(v); cg_b_s(" = K_LIKELY("); cg_b_str(high);
        cg_b_s(" < 128) ? ((int64_t)(("); cg_b_str(b); cg_b_s(" & 127) >> 1 | (");
        cg_b_str(high); cg_b_s(" * ("); cg_b_str(b); cg_b_s(" >> 7) << 6)) ^ -(int64_t)(");
        cg_b_str(b); cg_b_s(" & 1)) : ("); cg_b_str(ptr); cg_b_s("[2] < 128 ? ((int64_t)((");
        cg_b_str(b); cg_b_s(" & 127) >> 1 | (("); cg_b_str(high); cg_b_s(" & 127) << 6) | ((unsigned)");
        cg_b_str(ptr); cg_b_s("[2] << 13)) ^ -(int64_t)("); cg_b_str(b);
        cg_b_s(" & 1)) : k_zig_read("); cg_b_str(ptr); cg_b_s("));\n");
        return v;
    }
    return cg_cat_s_str_s("k_zig_read(", address, ")");
}

// Store the high group first at offset zero or one. When the value fits
// one byte the low group replaces it at zero, leaving the next byte alone.
// The input expression is evaluated once, before either store.
fn cg_emit_varint_store(stk: CgStr, x: CgStr) {
    cg_room(stk, cg_str_add("10"));
    let top = cg_top(stk);
    if !g_cg_opts.noelide && !g_cg_opts.checked_data_stacks {
        let v = cg_t();
        let z = cg_t();
        let n = cg_t();
        let two = cg_t();
        cg_b_ind(); cg_b_s("int64_t "); cg_b_str(v); cg_b_s(" = "); cg_b_str(x); cg_b_s(";\n");
        cg_b_ind(); cg_b_s("uint64_t "); cg_b_str(z); cg_b_s(" = ((uint64_t)");
        cg_b_str(v); cg_b_s(" << 1) ^ (uint64_t)("); cg_b_str(v); cg_b_s(" >> 63);\n");
        cg_l3("int64_t ", n, ";");
        cg_l3("if (K_LIKELY(", z, " < 16384)) {");
        g_cg_ind += 1;
        cg_b_ind(); cg_b_s("int "); cg_b_str(two); cg_b_s(" = "); cg_b_str(z); cg_b_s(" >= 128;\n");
        cg_b_ind(); cg_b_c('('); cg_b_str(top); cg_b_s(")["); cg_b_str(two);
        cg_b_s("] = (uint8_t)("); cg_b_str(z); cg_b_s(" >> 7);\n");
        cg_b_ind(); cg_b_c('('); cg_b_str(top); cg_b_s(")[0] = (uint8_t)(");
        cg_b_str(z); cg_b_s(" | ("); cg_b_str(two); cg_b_s(" << 7));\n");
        cg_b_ind(); cg_b_str(n); cg_b_s(" = 1 + "); cg_b_str(two); cg_b_s(";\n");
        g_cg_ind -= 1;
        // Three groups carry 21 bits. Both low groups require continuation.
        cg_l3("} else if (", z, " < 2097152) {");
        g_cg_ind += 1;
        cg_b_ind(); cg_b_c('('); cg_b_str(top); cg_b_s(")[0] = (uint8_t)("); cg_b_str(z); cg_b_s(" | 128);\n");
        cg_b_ind(); cg_b_c('('); cg_b_str(top); cg_b_s(")[1] = (uint8_t)(("); cg_b_str(z); cg_b_s(" >> 7) | 128);\n");
        cg_b_ind(); cg_b_c('('); cg_b_str(top); cg_b_s(")[2] = (uint8_t)("); cg_b_str(z); cg_b_s(" >> 14);\n");
        cg_b_ind(); cg_b_str(n); cg_b_s(" = 3;\n");
        g_cg_ind -= 1;
        cg_l1("} else {");
        g_cg_ind += 1;
        cg_b_ind(); cg_b_str(n); cg_b_s(" = k_zig_write("); cg_b_str(top); cg_b_s(", "); cg_b_str(v); cg_b_s(");\n");
        g_cg_ind -= 1;
        cg_l1("}");
        cg_bump(stk, n);
        return;
    }
    let o = cg_str_begin();
    cg_str_push_s("k_zig_write(");
    cg_str_push_str(top);
    cg_str_push_s(", ");
    cg_str_push_str(x);
    cg_str_push_c(')');
    cg_bump(stk, cg_str_end(o));
}

fn cg_emit_rel_range_check(rt: u32, off: CgStr, fileidx: i32, line: u32, inroot: bool = true) {
    let t = g_ast_types[rt as i64];
    let bits = cg_int_size(t.storage) * 8;
    if bits >= 64 { return; }
    let loc = cg_loc_args(fileidx, line);
    if cg_ref_pool(rt) != NO_ID {
        let max_v: u64 = ((1 as u64) << (bits as u64)) - 1;
        cg_b_ind();
        cg_b_s("#if K_STACK_RESERVE >= (1ull << ");
        cg_b_i64(bits);
        cg_b_s(")\n");
        cg_b_ind();
        cg_b_s("if (K_UNLIKELY((uint64_t)");
        cg_b_str(off);
        cg_b_s(" > ");
        sh_append_u64(g_cg_body, max_v);
        cg_b_s("ull)) k_abort(K_E_RELOFF, ");
        cg_b_str(loc);
        cg_b_s(");\n");
        cg_l1("#endif");
        return;
    }
    let half: i64 = (1 as i64) << ((bits - 1) as u64);
    let guarded = inroot && g_cg_relrootmax <= half;
    if guarded {
        cg_b_ind();
        cg_b_s("#if K_STACK_RESERVE > (1ull << ");
        cg_b_i64(bits - 1);
        cg_b_s(")\n");
    }
    if bits <= 32 {
        cg_b_ind();
        cg_b_s("if (K_UNLIKELY((uint64_t)((");
        cg_b_str(off);
        cg_b_s(") + (1LL << ");
        cg_b_i64(bits - 1);
        cg_b_s(")) >= (1ULL << ");
        cg_b_i64(bits);
        cg_b_s("))) k_abort(K_E_RELOFF, ");
        cg_b_str(loc);
        cg_b_s(");\n");
    } else {
        cg_b_ind();
        cg_b_s("if (K_UNLIKELY(");
        cg_b_str(off);
        cg_b_s(" < -(1LL << ");
        cg_b_i64(bits - 1);
        cg_b_s(") || ");
        cg_b_str(off);
        cg_b_s(" >= (1LL << ");
        cg_b_i64(bits - 1);
        cg_b_s("))) k_abort(K_E_RELOFF, ");
        cg_b_str(loc);
        cg_b_s(");\n");
    }
    if guarded { cg_l1("#endif"); }
}

fn cg_type_is_nonnull_ref(tid: u32) -> bool {
    return tid != NO_ID && g_ast_types[tid as i64].kind == TY_REF &&
           (g_ast_types[tid as i64].flags & TYF_OPTIONAL) == 0;
}

recursive fn cg_non_null_ref_value(v: u32) -> bool {
    if v == NO_ID { return false; }
    if cg_type_is_nonnull_ref(tc_get_node_ty(v)) { return true; }
    let n = g_ast_nodes[v as i64];
    if n.kind == NK_CALL && bce_has_cinfo(v) {
        let ci = g_tc_calls[g_tc_naux[v as i64] as i64];
        return ci.rettypes_len > 0 && cg_type_is_nonnull_ref(g_tc_type_ids[ci.rettypes_off as i64]);
    }
    if n.kind == NK_BLOCK { return cg_non_null_ref_value(n.c); }
    if n.kind == NK_IFEXPR {
        return n.c != NO_ID && cg_non_null_ref_value(n.b) && cg_non_null_ref_value(n.c);
    }
    return false;
}

fn cg_rel_value(v: u32) -> CgRelFacts {
    return CgRelFacts { nonnull: cg_non_null_ref_value(v), apart: false };
}

fn cg_rel_slot_apart(rt: u32, holder: u32, off: i64) -> bool {
    return off > 0 && holder != NO_ID && g_ast_types[holder as i64].kind == TY_STRUCT &&
           cg_is_fix(holder) && g_ast_types[g_ast_types[rt as i64].sub as i64].kind != TY_REF;
}

fn cg_rel_offset(rt: u32, org: CgStr, rv: CgStr, fileidx: i32, line: u32, f: CgRelFacts) -> CgStr {
    let addr = cg_cat_s_str_s("(uint8_t *)(", rv, ")");
    let off = cg_t();
    let opt = (g_ast_types[rt as i64].flags & TYF_OPTIONAL) != 0;
    if opt && !f.nonnull {
        cg_b_ind();
        cg_b_s("int64_t ");
        cg_b_str(off);
        cg_b_s(" = ");
        cg_b_str(addr);
        cg_b_s(" ? (int64_t)(");
        cg_b_str(addr);
        cg_b_s(" - (");
        cg_b_str(org);
        cg_b_s(")) : 0;\n");
    } else {
        cg_b_ind();
        cg_b_s("int64_t ");
        cg_b_str(off);
        cg_b_s(" = (int64_t)(");
        cg_b_str(addr);
        cg_b_s(" - (");
        cg_b_str(org);
        cg_b_s("));\n");
    }
    if opt && cg_ref_pool(rt) == NO_ID && !f.apart {
        let loc = cg_loc_args(fileidx, line);
        cg_b_ind();
        cg_b_s("if (");
        if !f.nonnull {
            cg_b_str(addr);
            cg_b_s(" && ");
        }
        cg_b_c('!');
        cg_b_str(off);
        cg_b_s(") k_abort(K_E_RELNULL, ");
        cg_b_str(loc);
        cg_b_s(");\n");
    }
    return off;
}

fn cg_emit_rel_store_at(fa: CgStr, rt: u32, rv: CgStr, fileidx: i32, line: u32,
                        inroot: bool = true, f: CgRelFacts = CgRelFacts {}) {
    let off = cg_rel_offset(rt, cg_rel_origin(rt, fa), rv, fileidx, line, f);
    cg_emit_rel_range_check(rt, off, fileidx, line, inroot);
    let rct = cg_rel_ct_ty(rt);
    cg_b_ind();
    cg_b_s("*(");
    cg_b_s(rct);
    cg_b_s(" *)(");
    cg_b_str(fa);
    cg_b_s(") = (");
    cg_b_s(rct);
    cg_b_c(')');
    cg_b_str(off);
    cg_b_s(";\n");
}

fn cg_emit_rel_store(stk: CgStr, rt: u32, rv: CgStr, fileidx: i32, line: u32,
                     f: CgRelFacts = CgRelFacts {}) {
    let w = g_ast_types[rt as i64].storage;
    let fa = cg_t();
    let top = cg_top(stk);
    cg_b_ind();
    cg_b_s("uint8_t *");
    cg_b_str(fa);
    cg_b_s(" = ");
    cg_b_str(top);
    cg_b_s(";\n");
    if w == IS_VARINT {
        let off = cg_rel_offset(rt, cg_rel_origin(rt, fa), rv, fileidx, line, f);
        cg_room(stk, cg_str_add("10"));
        let bo = cg_str_begin();
        if cg_ref_pool(rt) != NO_ID {
            cg_str_push_s("k_uleb_write(");
            cg_str_push_str(fa);
            cg_str_push_s(", (uint64_t)");
            cg_str_push_str(off);
            cg_str_push_c(')');
        } else {
            cg_str_push_s("k_zig_write(");
            cg_str_push_str(fa);
            cg_str_push_s(", ");
            cg_str_push_str(off);
            cg_str_push_c(')');
        }
        cg_bump(stk, cg_str_end(bo));
    } else {
        let szs = cg_str_i64(cg_int_size(w));
        cg_room(stk, szs);
        cg_emit_rel_store_at(fa, rt, rv, fileidx, line, true, f);
        cg_bump(stk, szs);
    }
}

fn cg_emit_rel_self_at(fa: CgStr, rt: u32, fieldoff: i64, fileidx: i32, line: u32,
                       inroot: bool = true) {
    let w = g_ast_types[rt as i64].storage;
    let bits = cg_int_size(w) * 8;
    let pool = cg_ref_pool(rt);
    if pool != NO_ID {
        if !inroot {
            let mo = cg_str_begin();
            cg_str_push_s("self in a ");
            cg_str_push_s(ast_int_storage_name(w));
            cg_str_push_s(" in ");
            cg_str_push_ast(g_tc_vars[pool as i64].name);
            cg_str_push_s(" field needs the value's final address, which this literal is not being built at");
            let msg = cg_str_end(mo);
            cg_fail(fileidx, line, cg_str(msg));
            return;
        }
        let off = cg_t();
        let org = cg_rel_origin(rt, fa);
        cg_b_ind();
        cg_b_s("int64_t ");
        cg_b_str(off);
        cg_b_s(" = (int64_t)((");
        cg_b_str(fa);
        cg_b_s(") - ");
        cg_b_i64(fieldoff);
        cg_b_s(" - (");
        cg_b_str(org);
        cg_b_s("));\n");
        cg_emit_rel_range_check(rt, off, fileidx, line, true);
        let rct = cg_rel_ct_ty(rt);
        cg_b_ind();
        cg_b_s("*(");
        cg_b_s(rct);
        cg_b_s(" *)(");
        cg_b_str(fa);
        cg_b_s(") = (");
        cg_b_s(rct);
        cg_b_c(')');
        cg_b_str(off);
        cg_b_s(";\n");
        return;
    }
    let lim: i64 = (1 as i64) << ((bits - 1) as u64);
    if bits < 64 && fieldoff > lim {
        let mo = cg_str_begin();
        cg_str_push_s("self at byte offset ");
        cg_str_push_i64(fieldoff);
        cg_str_push_s(" does not fit a ");
        cg_str_push_s(ast_int_storage_name(w));
        cg_str_push_s("-width relative reference");
        let msg = cg_str_end(mo);
        cg_fail(fileidx, line, cg_str(msg));
        return;
    }
    let rct = cg_rel_ct_ty(rt);
    cg_b_ind();
    cg_b_s("*(");
    cg_b_s(rct);
    cg_b_s(" *)(");
    cg_b_str(fa);
    cg_b_s(") = (");
    cg_b_s(rct);
    cg_b_c(')');
    cg_b_i64(-fieldoff);
    cg_b_s(";\n");
}

fn cg_emit_rel_self_store(stk: CgStr, rt: u32, fieldoff: i64, fileidx: i32, line: u32) {
    let szs = cg_str_i64(cg_int_size(g_ast_types[rt as i64].storage));
    cg_room(stk, szs);
    cg_emit_rel_self_at(cg_top(stk), rt, fieldoff, fileidx, line, true);
    cg_bump(stk, szs);
}

recursive fn cg_has_uninit_slots(tid: u32) -> bool {
    let t = g_ast_types[tid as i64];
    if t.kind == TY_STRUCT {
        let inst = g_tc_sinsts[cg_si(tid) as i64];
        let st = g_ast_structs[inst.st_id as i64];
        var i: u32 = 0;
        while i < st.fields_len {
            if !g_ast_fields[(st.fields_off + i) as i64].is_pad &&
               cg_has_uninit_slots(g_tc_type_ids[(inst.ftypes_off + i) as i64]) {
                return true;
            }
            i += 1;
        }
        return false;
    }
    if t.kind == TY_VARIANT {
        let ei = cg_ei_var(tid);
        let run = g_tc_vruns[(g_tc_einsts[ei as i64].vft_off + t.variant_idx) as i64];
        var i: u32 = 0;
        while i < run.fields_len {
            if !g_ast_fields[(run.fields_off + i) as i64].is_pad &&
               cg_has_uninit_slots(g_tc_type_ids[(run.ftypes_off + i) as i64]) {
                return true;
            }
            i += 1;
        }
        return false;
    }
    if t.kind == TY_ENUM {
        if (t.flags & TYF_VARMODE) != 0 { return false; }
        let ei = cg_ei_of(tid);
        let einst = g_tc_einsts[ei as i64];
        let room = cg_fixed_size(tid) - cg_tag_size(einst.en_id);
        var vi: u32 = 0;
        while vi < einst.vft_len {
            let run = g_tc_vruns[(einst.vft_off + vi) as i64];
            var i: u32 = 0;
            while i < run.fields_len {
                if !g_ast_fields[(run.fields_off + i) as i64].is_pad &&
                   cg_has_uninit_slots(g_tc_type_ids[(run.ftypes_off + i) as i64]) {
                    return true;
                }
                i += 1;
            }
            if cg_fixed_size(cg_variant_type(tid, vi)) < room { return true; }
            vi += 1;
        }
        return false;
    }
    if t.kind == TY_ARRAY {
        if t.akind == AK_LIMITED { return true; }
        return t.akind == AK_FIXED && (cg_arr_size(tid) == 0 || cg_has_uninit_slots(t.sub));
    }
    return false;
}

fn cg_no_self_rel_copy(val_nid: u32) {
    if val_nid == NO_ID || g_ast_nodes[val_nid as i64].kind != NK_IDENT { return; }
    let vid = g_tc_nsym[val_nid as i64];
    if vid != NO_ID && g_tc_vars[vid as i64].type_id != NO_ID &&
       cg_has_self_rel_ref(g_tc_vars[vid as i64].type_id) {
        let mo = cg_str_begin();
        cg_str_push_s("internal error: ");
        cg_str_push_ast(g_tc_vars[vid as i64].name);
        cg_str_push_s(" holds self-relative references and is not built where it is returned");
        let msg = cg_str_end(mo);
        let n = g_ast_nodes[val_nid as i64];
        cg_fail(n.fileidx, n.line, cg_str(msg));
    }
}

fn cg_emit_copy_elems(stk: CgStr, elem: u32, src: CgStr, n: CgStr) {
    if cg_is_fix(elem) {
        let esz = cg_fixed_size(elem);
        cg_array_room(stk, n, esz, 0);
        let top = cg_top(stk);
        cg_b_ind();
        cg_b_s(cg_copy_fn());
        cg_b_c('(');
        cg_b_str(top);
        cg_b_s(", ");
        cg_b_str(src);
        cg_b_s(", (size_t)((");
        cg_b_str(n);
        cg_b_s(") * ");
        cg_b_i64(esz);
        cg_b_s("));\n");
        let bo = cg_str_begin();
        cg_str_push_c('(');
        cg_str_push_str(n);
        cg_str_push_s(") * ");
        cg_str_push_i64(esz);
        cg_bump(stk, cg_str_end(bo));
    } else {
        let p = cg_t();
        let iv = cg_t();
        cg_b_ind();
        cg_b_s("const uint8_t *");
        cg_b_str(p);
        cg_b_s(" = (const uint8_t *)(");
        cg_b_str(src);
        cg_b_s(");\n");
        cg_b_ind();
        cg_b_s("for (int64_t ");
        cg_b_str(iv);
        cg_b_s(" = 0; ");
        cg_b_str(iv);
        cg_b_s(" < (");
        cg_b_str(n);
        cg_b_s("); ");
        cg_b_str(iv);
        cg_b_s("++) {\n");
        g_cg_ind += 1;
        let sz = cg_t();
        let sx = cg_size_x(elem, p);
        cg_b_ind();
        cg_b_s("int64_t ");
        cg_b_str(sz);
        cg_b_s(" = ");
        cg_b_str(sx);
        cg_b_s(";\n");
        cg_room(stk, sz);
        let top = cg_top(stk);
        cg_b_ind();
        cg_b_s("K_MEMCPY(");
        cg_b_str(top);
        cg_b_s(", ");
        cg_b_str(p);
        cg_b_s(", (size_t)");
        cg_b_str(sz);
        cg_b_s(");\n");
        cg_bump(stk, sz);
        cg_b_ind();
        cg_b_str(p);
        cg_b_s(" += ");
        cg_b_str(sz);
        cg_b_s(";\n");
        g_cg_ind -= 1;
        cg_l1("}");
    }
}

fn cg_copy_into_limited(lv: CgLoc, et: u32, fileidx: i32, line: u32, dst: CgStr, overlap: bool) {
    let v = cg_array_view(lv);
    let nn = cg_t();
    let loc = cg_loc_args(fileidx, line);
    cg_b_ind();
    cg_b_s("int64_t ");
    cg_b_str(nn);
    cg_b_s(" = ");
    cg_b_str(v.len);
    cg_b_s(";\n");
    cg_b_ind();
    cg_b_s("if (");
    cg_b_str(nn);
    cg_b_s(" > ");
    cg_b_i64(cg_arr_size(et));
    cg_b_s(") k_abort(K_E_CAPACITY, ");
    cg_b_str(loc);
    cg_b_s(");\n");
    cg_b_ind();
    cg_b_s(if overlap { "k_memmove" } else { cg_copy_fn() });
    cg_b_c('(');
    cg_b_str(dst);
    cg_b_s(".e, ");
    cg_b_str(v.elems);
    cg_b_s(", (size_t)(");
    cg_b_str(nn);
    cg_b_s(" * ");
    cg_b_i64(cg_fixed_size(g_ast_types[et as i64].sub));
    cg_b_s("));\n");
    cg_b_ind();
    cg_b_str(dst);
    cg_b_s(".len = (");
    cg_b_s(cg_int_ct(cg_len_store(et), true));
    cg_b_c(')');
    cg_b_str(nn);
    cg_b_s(";\n");
}

fn cg_adapt_to_fixed(lv: CgLoc, et: u32, fileidx: i32, line: u32) -> CgStr {
    let ek = g_ast_types[et as i64].kind;
    if ek == TY_ENUM && g_ast_types[lv.t as i64].kind == TY_VARIANT {
        let ei = cg_ei_of(et);
        let en = g_ast_enums[g_tc_einsts[ei as i64].en_id as i64];
        let vi = g_ast_types[lv.t as i64].variant_idx;
        let tv = cg_fixed_local(et, cg_t(), if cg_has_uninit_slots(et) { cg_str_add("{0}") } else { CgStr {} });
        let tc = cg_tag_const(ei, vi);
        cg_b_ind();
        cg_b_str(tv);
        cg_b_s(".tag = ");
        cg_b_str(tc);
        cg_b_s(";\n");
        let vr = g_ast_variants[(en.vars_off + vi) as i64];
        if !cg_empty_layout(vr.fields_off, vr.fields_len) {
            let vn = cg_sanitize_ast(vr.name);
            cg_b_ind();
            cg_b_str(tv);
            cg_b_s(".u.v_");
            cg_b_str(vn);
            cg_b_s(" = ");
            cg_b_str(lv.s);
            cg_b_s(";\n");
        }
        return tv;
    }
    if ek == TY_ENUM {
        let ei = cg_ei_of(et);
        let en_id = g_tc_einsts[ei as i64].en_id;
        let en = g_ast_enums[en_id as i64];
        let ts = cg_tag_size(en_id);
        let tv = cg_fixed_local(et, cg_t());
        cg_b_ind();
        cg_b_str(tv);
        cg_b_s(".tag = *(");
        cg_b_s(cg_int_ct(cg_tag_store(en_id), true));
        cg_b_s(" *)(");
        cg_b_str(lv.s);
        cg_b_s(");\n");
        cg_b_ind();
        cg_b_s("switch (");
        cg_b_str(tv);
        cg_b_s(".tag) {\n");
        var vi: u32 = 0;
        while vi < en.vars_len {
            let psz = cg_variant_layout(ei, vi).size;
            let tc = cg_tag_const(ei, vi);
            cg_b_ind();
            cg_b_s("case ");
            cg_b_str(tc);
            cg_b_s(":\n");
            g_cg_ind += 1;
            if psz > 0 {
                let vn = cg_sanitize_ast(g_ast_variants[(en.vars_off + vi) as i64].name);
                cg_b_ind();
                cg_b_s("K_MEMCPY(&");
                cg_b_str(tv);
                cg_b_s(".u.v_");
                cg_b_str(vn);
                cg_b_s(", ");
                cg_b_str(lv.s);
                cg_b_s(" + ");
                cg_b_i64(ts);
                cg_b_s(", ");
                cg_b_i64(psz);
                cg_b_s(");\n");
            }
            cg_l1("break;");
            g_cg_ind -= 1;
            vi += 1;
        }
        cg_l1("}");
        return tv;
    }
    let tv = cg_fixed_local(et, cg_t());
    cg_copy_into_limited(lv, et, fileidx, line, tv, false);
    return tv;
}

fn cg_adapts_to_limited(nid: u32, want: u32) -> bool {
    let nt = tc_get_node_ty(nid);
    if want == NO_ID || nt == NO_ID || !cg_is_static_limited(want) || cg_has_fill(nid) {
        return false;
    }
    let st = if tc_is_plain_ref(nt) { g_ast_types[nt as i64].sub } else { nt };
    let sk = g_ast_types[st as i64].kind;
    return (sk == TY_ARRAY || sk == TY_SLICE) && !cg_teq(st, want);
}

// ============================================================================
// Text Rendering Leaf Helpers (`codegen_render.h`)
// ============================================================================

fn cg_grow_u8() -> u32 {
    if g_cg_growu8 != NO_ID { return g_cg_growu8; }
    g_cg_growu8 = tc_array_of(g_tc_prim_ints[IS_U8 as i64], AK_GROW, -1, 0, 0, 0);
    return g_cg_growu8;
}

fn cg_temp_builder() -> CgLoc {
    let gu8 = cg_grow_u8();
    let h, stk = cg_rz_temp(gu8);
    return cg_rz_temp_loc(gu8, h, stk);
}

fn cg_render_lit(out: CgLoc, text: const u8[:]) {
    let szs = cg_str_i64(text.len);
    cg_room(out.stk, szs);
    let top = cg_top(out.stk);
    let raw = cg_str_raw(text);
    cg_b_ind();
    cg_b_s("K_MEMCPY(");
    cg_b_str(top);
    cg_b_s(", ");
    cg_b_str(raw);
    cg_b_s(", ");
    cg_b_i64(text.len);
    cg_b_s(");\n");
    cg_bump(out.stk, szs);
    cg_b_ind();
    cg_b_str(out.lenlv);
    cg_b_s(" += ");
    cg_b_i64(text.len);
    cg_b_s(";\n");
}

fn cg_render_n(out: CgLoc, nexpr: CgStr) {
    let nv = cg_t();
    if !sh_starts_with(cg_str(nexpr), "k_fmt_quoted(") {
        cg_room(out.stk, cg_str_add("K_FMT_MAX"));
    }
    cg_b_ind();
    cg_b_s("int64_t ");
    cg_b_str(nv);
    cg_b_s(" = ");
    cg_b_str(nexpr);
    cg_b_s(";\n");
    cg_bump(out.stk, nv);
    cg_b_ind();
    cg_b_str(out.lenlv);
    cg_b_s(" += ");
    cg_b_str(nv);
    cg_b_s(";\n");
}

// ============================================================================
// AST Predicates, Loop Properties, Speculation & Division Hoisting Helpers
// ============================================================================

// Push all AST children of node `nid` into `dst` (matching `Node::Children`).
fn cg_push_node_children(nid: u32, dst: u32[>..<]&) {
    if nid == NO_ID { return; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_BLOCK {
        var i: u32 = 0;
        while i < n.b { dst.push(g_ast_node_ids[(n.a + i) as i64]); i += 1; }
        if n.c != NO_ID { dst.push(n.c); }
        return;
    }
    if k == NK_IFEXPR {
        if n.a != NO_ID { dst.push(n.a); }
        if n.b != NO_ID { dst.push(n.b); }
        if n.c != NO_ID { dst.push(n.c); }
        return;
    }
    if k == NK_MATCHEXPR {
        if n.a != NO_ID { dst.push(n.a); }
        var i: u32 = 0;
        while i < n.c {
            let arm = g_ast_arms[(n.b + i) as i64];
            var j: u32 = 0;
            while j < arm.items_len {
                let it = g_ast_patitems[(arm.items_off + j) as i64];
                if it.lo != NO_ID { dst.push(it.lo); }
                if it.hi != NO_ID { dst.push(it.hi); }
                j += 1;
            }
            if arm.body != NO_ID { dst.push(arm.body); }
            i += 1;
        }
        return;
    }
    if k == NK_CALL {
        let cd = g_ast_calls[n.b as i64];
        if n.a != NO_ID { dst.push(n.a); }
        var i: u32 = 0;
        while i < cd.args_len { dst.push(g_ast_node_ids[(cd.args_off + i) as i64]); i += 1; }
        if cd.trailing != NO_ID { dst.push(cd.trailing); }
        return;
    }
    if k == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        var i: u32 = 0;
        while i < vd.inits_len { dst.push(g_ast_node_ids[(vd.inits_off + i) as i64]); i += 1; }
        return;
    }
    if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG1) != 0 {
            if n.c != NO_ID { dst.push(n.c); }
        } else if (n.flags & NF_FLAG0) != 0 {
            if n.a != NO_ID { dst.push(n.a); }
            if n.b != NO_ID { dst.push(n.b); }
        } else {
            var i: u32 = 0;
            while i < n.b { dst.push(g_ast_node_ids[(n.a + i) as i64]); i += 1; }
        }
        return;
    }
    if k == NK_STRUCTLIT {
        let sl = g_ast_slits[n.b as i64];
        if sl.spread != NO_ID { dst.push(sl.spread); }
        var i: u32 = 0;
        while i < sl.inits_len { dst.push(g_ast_inits[(sl.inits_off + i) as i64].val); i += 1; }
        return;
    }
    if k == NK_SLICEEXPR {
        if n.a != NO_ID { dst.push(n.a); }
        if n.b != NO_ID { dst.push(n.b); }
        if n.c != NO_ID { dst.push(n.c); }
        return;
    }
    if k == NK_WHILE || k == NK_BINARY || k == NK_ASSIGN || k == NK_INDEX || k == NK_RANGEEXPR {
        if n.a != NO_ID { dst.push(n.a); }
        if n.b != NO_ID { dst.push(n.b); }
        return;
    }
    if k == NK_LOOPEXPR || k == NK_EARLYBLOCK || k == NK_DEFER || k == NK_UNARY ||
       k == NK_ASCAST || k == NK_DOT || k == NK_INCDEC || k == NK_BREAK {
        if n.a != NO_ID { dst.push(n.a); }
        return;
    }
    if k == NK_INLINEBLOCK {
        if n.c != NO_ID { dst.push(n.c); }
        return;
    }
    if k == NK_FORLOOP {
        let fd = g_ast_fors[n.b as i64];
        if fd.iter != NO_ID { dst.push(fd.iter); }
        if fd.body != NO_ID { dst.push(fd.body); }
        return;
    }
    if k == NK_RETURN {
        var i: u32 = 0;
        while i < n.b { dst.push(g_ast_node_ids[(n.a + i) as i64]); i += 1; }
        return;
    }
    if k == NK_FUNVAL {
        let fv = g_ast_funvals[n.b as i64];
        if fv.body != NO_ID { dst.push(fv.body); }
    }
}

// Push runtime-executed children (matching `RunChildren`: skips FunVal/FnDecl bodies,
// visits Call.fv_body if present, and visits Dot.obj for NK_ASCAST/etc.).
fn cg_push_run_children(nid: u32, dst: u32[>..<]&) {
    if nid == NO_ID { return; }
    let n = g_ast_nodes[nid as i64];
    if n.kind == NK_FUNVAL || n.kind == NK_FNDECL { return; }
    if n.kind == NK_CALL {
        let cd = g_ast_calls[n.b as i64];
        var i: u32 = 0;
        while i < cd.args_len { dst.push(g_ast_node_ids[(cd.args_off + i) as i64]); i += 1; }
        if bce_has_cinfo(nid) {
            let fvb = g_tc_calls[g_tc_naux[nid as i64] as i64].fv_body;
            if fvb != NO_ID { dst.push(fvb); }
        }
        return;
    }
    cg_push_node_children(nid, dst);
}

var g_cg_walk_stk: u32[>..<] = [];

fn cg_emits_stmts(nid: u32) -> bool {
    if nid == NO_ID { return false; }
    let base = g_cg_walk_stk.len;
    g_cg_walk_stk.push(nid);
    var found = false;
    while g_cg_walk_stk.len > base {
        let cur = g_cg_walk_stk[g_cg_walk_stk.len - 1];
        g_cg_walk_stk.pop();
        if cur == NO_ID { continue; }
        let k = g_ast_nodes[cur as i64].kind;
        if k == NK_CALL || cg_is_ctl(cur) || k == NK_STRLIT {
            found = true;
            break;
        }
        cg_push_node_children(cur, g_cg_walk_stk);
    }
    g_cg_walk_stk.pop_n(g_cg_walk_stk.len - base);
    return found;
}

recursive fn cg_nests_deep(nid: u32, levels: i32 = CG_SPILLDEPTH) -> bool {
    if nid == NO_ID { return false; }
    if levels <= 1 { return true; }
    if cg_is_ctl(nid) { return false; }
    let base = g_cg_walk_stk.len;
    cg_push_node_children(nid, g_cg_walk_stk);
    var deep = false;
    var i = base;
    while i < g_cg_walk_stk.len {
        if cg_nests_deep(g_cg_walk_stk[i], levels - 1) { deep = true; break; }
        i += 1;
    }
    g_cg_walk_stk.pop_n(g_cg_walk_stk.len - base);
    return deep;
}

fn cg_has_stmts(nid: u32) -> bool {
    return nid != NO_ID && (cg_nests_deep(nid, CG_SPILLDEPTH) || cg_emits_stmts(nid));
}

fn cg_spills(nid: u32) -> bool {
    let t = tc_get_node_ty(nid);
    if t == NO_ID { return false; }
    let k = g_ast_types[t as i64].kind;
    return (k == TY_FLT || k == TY_BOOL || (k == TY_INT && !cg_is_varint_t(t))) &&
           cg_nests_deep(nid, CG_SPILLDEPTH);
}

fn cg_in_straight_loop() -> bool {
    var i = g_cg_cscopes.len - 1;
    while i >= 0 {
        let sc = g_cg_cscopes[i];
        if sc.kind == CG_SC_LOOP { return sc.straight; }
        if sc.kind == CG_SC_FN { return false; }
        i -= 1;
    }
    return false;
}

fn cg_straight_code(nid: u32) -> bool {
    if nid == NO_ID { return true; }
    let base = g_cg_walk_stk.len;
    g_cg_walk_stk.push(nid);
    var ok = true;
    while g_cg_walk_stk.len > base {
        let cur = g_cg_walk_stk[g_cg_walk_stk.len - 1];
        g_cg_walk_stk.pop();
        if cur == NO_ID { continue; }
        let k = g_ast_nodes[cur as i64].kind;
        if k == NK_WHILE || k == NK_FORLOOP || k == NK_LOOPEXPR || k == NK_CALL ||
           k == NK_BREAK || k == NK_CONTINUE || k == NK_RETURN {
            ok = false;
            break;
        }
        cg_push_node_children(cur, g_cg_walk_stk);
    }
    g_cg_walk_stk.pop_n(g_cg_walk_stk.len - base);
    return ok;
}

// Pre-existing optimization (`src/codegen_stmts.h`): a float compared with 0.0
// inside a loop triggers `#pragma clang loop vectorize(disable)`.
fn cg_float_zero_cmp(nid: u32) -> bool {
    if nid == NO_ID { return false; }
    let base = g_cg_walk_stk.len;
    g_cg_walk_stk.push(nid);
    var found = false;
    while g_cg_walk_stk.len > base {
        let cur = g_cg_walk_stk[g_cg_walk_stk.len - 1];
        g_cg_walk_stk.pop();
        if cur == NO_ID { continue; }
        let n = g_ast_nodes[cur as i64];
        if n.kind == NK_BINARY {
            let rel = n.op == TK_LT || n.op == TK_LTEQ || n.op == TK_GT || n.op == TK_GTEQ;
            let lt = tc_get_node_ty(n.a);
            let flt = lt != NO_ID && g_ast_types[lt as i64].kind == TY_FLT;
            if rel && flt {
                if n.b != NO_ID && g_ast_nodes[n.b as i64].kind == NK_FLTLIT &&
                   g_ast_f64s[g_ast_nodes[n.b as i64].a as i64] == 0.0 {
                    found = true;
                    break;
                }
                if n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_FLTLIT &&
                   g_ast_f64s[g_ast_nodes[n.a as i64].a as i64] == 0.0 {
                    found = true;
                    break;
                }
            }
        }
        cg_push_node_children(cur, g_cg_walk_stk);
    }
    g_cg_walk_stk.pop_n(g_cg_walk_stk.len - base);
    return found;
}

fn cg_calls_recursive(nid: u32) -> bool {
    if nid == NO_ID { return false; }
    let base = g_cg_walk_stk.len;
    g_cg_walk_stk.push(nid);
    var found = false;
    while g_cg_walk_stk.len > base {
        let cur = g_cg_walk_stk[g_cg_walk_stk.len - 1];
        g_cg_walk_stk.pop();
        if cur == NO_ID { continue; }
        let n = g_ast_nodes[cur as i64];
        if n.kind == NK_CALL && bce_has_cinfo(cur) {
            let ci = g_tc_calls[g_tc_naux[cur as i64] as i64];
            if ci.spec_id != NO_ID &&
               (g_ast_fns[g_tc_specs[ci.spec_id as i64].fn_id as i64].flags & FNF_REC) != 0 {
                found = true;
                break;
            }
            var di: u32 = 0;
            while di < ci.dispatch_len {
                let dsp = g_tc_spec_ids[(ci.dispatch_off + di) as i64];
                if dsp != NO_ID &&
                   (g_ast_fns[g_tc_specs[dsp as i64].fn_id as i64].flags & FNF_REC) != 0 {
                    found = true;
                    break;
                }
                di += 1;
            }
            if found { break; }
        }
        cg_push_run_children(cur, g_cg_walk_stk);
    }
    g_cg_walk_stk.pop_n(g_cg_walk_stk.len - base);
    return found;
}

recursive fn cg_check_free_path(nid: u32) -> bool {
    if nid == NO_ID { return false; }
    let n = g_ast_nodes[nid as i64];
    if n.kind == NK_IDENT { return g_tc_nsym[nid as i64] != NO_ID; }
    if n.kind == NK_DOT { return bce_dot_is_field(nid) && cg_check_free_path(n.a); }
    return false;
}

recursive fn cg_same_path(a: u32, b: u32) -> bool {
    if a == NO_ID || b == NO_ID { return false; }
    let na = g_ast_nodes[a as i64];
    let nb = g_ast_nodes[b as i64];
    if na.kind == NK_IDENT {
        return nb.kind == NK_IDENT && g_tc_nsym[a as i64] != NO_ID && g_tc_nsym[a as i64] == g_tc_nsym[b as i64];
    }
    if na.kind == NK_INTLIT {
        return nb.kind == NK_INTLIT && g_ast_i64s[na.a as i64] == g_ast_i64s[nb.a as i64];
    }
    return na.kind == NK_DOT && nb.kind == NK_DOT &&
           bce_dot_is_field(a) && bce_dot_is_field(b) &&
           g_tc_naux[a as i64] == g_tc_naux[b as i64] &&
           cg_teq(tc_get_node_ty(na.a), tc_get_node_ty(nb.a)) &&
           cg_same_path(na.a, nb.a);
}

fn cg_leading_check(arm_nid: u32) -> u32 {
    if arm_nid == NO_ID || g_ast_nodes[arm_nid as i64].kind != NK_BLOCK { return NO_ID; }
    let bn = g_ast_nodes[arm_nid as i64];
    if bn.b == 0 { return NO_ID; }
    let s0 = g_ast_node_ids[bn.a as i64];
    if g_ast_nodes[s0 as i64].kind != NK_ASSIGN { return NO_ID; }
    var p = g_ast_nodes[s0 as i64].a;
    while p != NO_ID && g_ast_nodes[p as i64].kind == NK_DOT {
        if !bce_dot_is_field(p) { return NO_ID; }
        p = g_ast_nodes[p as i64].a;
    }
    if p == NO_ID || g_ast_nodes[p as i64].kind != NK_INDEX { return NO_ID; }
    let ix = g_ast_nodes[p as i64];
    if cg_node_nobc(p) || cg_has_fill(p) || !cg_check_free_path(ix.a) { return NO_ID; }
    if ix.b == NO_ID { return NO_ID; }
    let ixk = g_ast_nodes[ix.b as i64].kind;
    if ixk == NK_IDENT { return if g_tc_nsym[ix.b as i64] != NO_ID { p } else { NO_ID }; }
    var at = tc_get_node_ty(ix.a);
    if at != NO_ID && g_ast_types[at as i64].kind == TY_REF { at = g_ast_types[at as i64].sub; }
    if ixk != NK_INTLIT || at == NO_ID ||
       (g_ast_types[at as i64].kind == TY_ARRAY && g_ast_types[at as i64].akind == AK_FIXED) {
        return NO_ID;
    }
    return p;
}

fn cg_same_check(a: u32, b: u32) -> bool {
    let na = g_ast_nodes[a as i64];
    let nb = g_ast_nodes[b as i64];
    return cg_same_path(na.a, nb.a) && cg_same_path(na.b, nb.b) &&
           cg_teq(tc_get_node_ty(na.a), tc_get_node_ty(nb.a));
}

fn cg_spec_scalar(tid: u32) -> bool {
    if tid == NO_ID { return false; }
    let k = g_ast_types[tid as i64].kind;
    return cg_is_int_t(tid) || k == TY_FLT || k == TY_BOOL;
}

fn cg_spec_wraps(tid: u32) -> bool {
    if !cg_is_int_t(tid) { return false; }
    let lo, _ = bce_int_range(g_ast_types[tid as i64].storage);
    return lo == 0;
}

recursive fn cg_speculatable_place(nid: u32, idxok: bool, budget: i32&) -> bool {
    budget -= 1;
    if budget < 0 || nid == NO_ID { return false; }
    let n = g_ast_nodes[nid as i64];
    if n.kind == NK_IDENT {
        let vid = g_tc_nsym[nid as i64];
        if vid == NO_ID { return false; }
        let vt = g_tc_vars[vid as i64].type_id;
        return vt != NO_ID && (g_ast_types[vt as i64].kind != TY_REF || (tc_is_plain_ref(vt) && !cg_is_optional(vt)));
    }
    if n.kind == NK_DOT {
        if !bce_dot_is_field(nid) || n.a == NO_ID { return false; }
        let ot = cg_operand_t(tc_get_node_ty(n.a));
        if ot == NO_ID || g_ast_types[ot as i64].kind != TY_STRUCT || !cg_is_fix(ot) { return false; }
        let inst = g_tc_sinsts[cg_si(ot) as i64];
        let ft = g_tc_type_ids[(inst.ftypes_off + g_tc_naux[nid as i64]) as i64];
        if g_ast_types[ft as i64].kind == TY_REF { return false; }
        return cg_speculatable_place(n.a, idxok, budget);
    }
    if n.kind == NK_INDEX {
        if !(cg_index_in_range_by_type(nid) || (idxok && cg_node_nobc(nid))) { return false; }
        let et = tc_get_node_ty(nid);
        if et == NO_ID || g_ast_types[et as i64].kind == TY_REF { return false; }
        return cg_speculatable_place(n.a, idxok, budget) &&
               cg_speculatable(n.b, idxok, false, budget);
    }
    return false;
}

recursive fn cg_speculatable(nid: u32, idxok: bool, truth: bool, budget: i32&) -> bool {
    budget -= 1;
    if budget < 0 || nid == NO_ID { return false; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    let t = tc_get_node_ty(nid);
    if k == NK_INTLIT || k == NK_FLTLIT || k == NK_BOOLLIT { return true; }
    if k == NK_IDENT {
        let vid = g_tc_nsym[nid as i64];
        if vid == NO_ID { return false; }
        let vt = g_tc_vars[vid as i64].type_id;
        if vt == NO_ID { return false; }
        if truth && cg_is_optional(vt) && cg_is_optional(t) { return true; }
        let ot = if t != NO_ID { cg_operand_t(t) } else { NO_ID };
        return cg_spec_scalar(ot) &&
               (cg_spec_scalar(vt) || (tc_is_plain_ref(vt) && !cg_is_optional(vt) && cg_spec_scalar(g_ast_types[vt as i64].sub)));
    }
    if k == NK_UNARY {
        if n.op == TK_NOT { return cg_speculatable(n.a, idxok, true, budget); }
        if n.op == TK_BITNOT { return cg_is_int_t(t) && cg_speculatable(n.a, idxok, false, budget); }
        if n.op == TK_MINUS {
            return t != NO_ID && g_ast_types[t as i64].kind == TY_FLT &&
                   cg_speculatable(n.a, idxok, false, budget);
        }
        return false;
    }
    if k == NK_BINARY {
        let lt = cg_operand_t(tc_get_node_ty(n.a));
        let rt = cg_operand_t(tc_get_node_ty(n.b));
        let op = n.op;
        if op == TK_QQUESTION { return false; }
        if op == TK_ANDAND || op == TK_OROR {
            return cg_speculatable(n.a, idxok, true, budget) &&
                   cg_speculatable(n.b, idxok, true, budget);
        }
        if op == TK_EQ || op == TK_NEQ {
            let lnull = n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_NULLLIT;
            let rnull = n.b != NO_ID && g_ast_nodes[n.b as i64].kind == NK_NULLLIT;
            if lnull || rnull {
                let other = if lnull { n.b } else { n.a };
                if other != NO_ID && g_ast_nodes[other as i64].kind == NK_NULLLIT { return true; }
                if other == NO_ID || g_ast_nodes[other as i64].kind != NK_IDENT { return false; }
                let vid = g_tc_nsym[other as i64];
                return vid != NO_ID && cg_is_optional(g_tc_vars[vid as i64].type_id);
            }
            return cg_spec_scalar(lt) && cg_spec_scalar(rt) &&
                   cg_speculatable(n.a, idxok, false, budget) &&
                   cg_speculatable(n.b, idxok, false, budget);
        }
        if op == TK_LT || op == TK_GT || op == TK_LTEQ || op == TK_GTEQ {
            return cg_spec_scalar(lt) && cg_spec_scalar(rt) &&
                   cg_speculatable(n.a, idxok, false, budget) &&
                   cg_speculatable(n.b, idxok, false, budget);
        }
        if op == TK_BITAND || op == TK_BITOR || op == TK_XOR || op == TK_SHL || op == TK_SHR {
            return cg_is_int_t(lt) && cg_is_int_t(t) &&
                   cg_speculatable(n.a, idxok, false, budget) &&
                   cg_speculatable(n.b, idxok, false, budget);
        }
        if op == TK_PLUS || op == TK_MINUS || op == TK_MUL {
            return (cg_spec_wraps(lt) || (lt != NO_ID && g_ast_types[lt as i64].kind == TY_FLT)) &&
                   cg_spec_scalar(t) &&
                   cg_speculatable(n.a, idxok, false, budget) &&
                   cg_speculatable(n.b, idxok, false, budget);
        }
        if op == TK_DIV {
            return lt != NO_ID && g_ast_types[lt as i64].kind == TY_FLT && cg_spec_scalar(t) &&
                   cg_speculatable(n.a, idxok, false, budget) &&
                   cg_speculatable(n.b, idxok, false, budget);
        }
        return false;
    }
    if k == NK_DOT {
        if (n.flags & NF_FLAG0) != 0 { return false; } // optchain
        let mem = g_tc_nbi[nid as i64];
        if mem == B_LEN || mem == B_CAP { return cg_speculatable_place(n.a, idxok, budget); }
        if !bce_dot_is_field(nid) || n.a == NO_ID || !cg_spec_scalar(cg_operand_t(t)) { return false; }
        let ot = cg_operand_t(tc_get_node_ty(n.a));
        if ot == NO_ID || g_ast_types[ot as i64].kind != TY_STRUCT || !cg_is_fix(ot) { return false; }
        let inst = g_tc_sinsts[cg_si(ot) as i64];
        if !cg_spec_scalar(g_tc_type_ids[(inst.ftypes_off + g_tc_naux[nid as i64]) as i64]) { return false; }
        return cg_speculatable_place(n.a, idxok, budget);
    }
    if k == NK_INDEX {
        if !cg_spec_scalar(cg_operand_t(t)) ||
           !(cg_index_in_range_by_type(nid) || (idxok && cg_node_nobc(nid))) {
            return false;
        }
        return cg_speculatable_place(n.a, idxok, budget) &&
               cg_speculatable(n.b, idxok, false, budget);
    }
    if k == NK_ASCAST {
        let st = tc_get_node_ty(n.a);
        let tt = bce_cast_totype(nid);
        if st == NO_ID || tt == NO_ID { return false; }
        if !(cg_is_int_t(st) || g_ast_types[st as i64].kind == TY_FLT) { return false; }
        if cg_is_index_t(tt) && !cg_node_nobc(nid) { return false; }
        let ttk = g_ast_types[tt as i64].kind;
        if ttk == TY_INT {
            if !cg_is_int_t(st) || !cg_is_int_t(tt) { return false; }
            let ss = g_ast_types[st as i64].storage;
            let ts = g_ast_types[tt as i64].storage;
            let slo, shi = bce_int_range(ss);
            let lo, hi = bce_int_range(ts);
            let exact = if ss == IS_U64 { ts == IS_U64 } else { slo >= lo && shi <= hi };
            let unchk = (n.flags & NF_FLAG0) != 0;
            if !unchk && !cg_teq(st, tt) && !exact { return false; }
        } else if ttk != TY_FLT {
            return false;
        }
        return cg_speculatable(n.a, idxok, false, budget);
    }
    var blk = NO_ID;
    if k == NK_INLINEBLOCK { blk = n.c; }
    else if k == NK_BLOCK { blk = nid; }
    if blk == NO_ID { return false; }
    let bn = g_ast_nodes[blk as i64];
    if bn.c == NO_ID { return false; }
    var si: u32 = 0;
    while si < bn.b {
        let st = g_ast_node_ids[(bn.a + si) as i64];
        let sn = g_ast_nodes[st as i64];
        if sn.kind != NK_VARDECL { return false; }
        if (sn.flags & NF_FLAG3) != 0 || (sn.flags & NF_FLAG0) != 0 { return false; } // isglobal || byref
        let vd = g_ast_vardecls[sn.b as i64];
        if vd.inits_len != 1 || bce_vardecl_def_count(st) != 1 { return false; }
        let def0 = bce_vardecl_def_at(st, 0);
        if def0 == NO_ID || !cg_spec_scalar(g_tc_vars[def0 as i64].type_id) ||
           !cg_speculatable(g_ast_node_ids[vd.inits_off as i64], idxok, false, budget) {
            return false;
        }
        si += 1;
    }
    return cg_speculatable(bn.c, idxok, truth, budget);
}

fn cg_quiet_value(nid: u32) -> bool {
    if nid == NO_ID { return false; }
    let n = g_ast_nodes[nid as i64];
    if n.kind == NK_IDENT {
        let et = tc_get_node_ty(nid);
        return g_tc_nsym[nid as i64] != NO_ID && et != NO_ID && cg_is_fix(et);
    }
    if n.kind == NK_INTLIT || n.kind == NK_FLTLIT || n.kind == NK_BOOLLIT || n.kind == NK_NULLLIT {
        return true;
    }
    var budget: i32 = 16;
    return cg_speculatable(nid, false, false, budget);
}

fn cg_stable_fixed_ty(tid: u32) -> u32 {
    var t = tid;
    if t != NO_ID && g_ast_types[t as i64].kind == TY_REF {
        if g_ast_types[t as i64].storage >= 0 { return NO_ID; }
        t = g_ast_types[t as i64].sub;
    }
    if t != NO_ID && cg_is_fix(t) { return t; }
    return NO_ID;
}

fn cg_stable_dest(nid_in: u32) -> bool {
    var cur = nid_in;
    while cur != NO_ID {
        let n = g_ast_nodes[cur as i64];
        if n.kind == NK_DOT {
            if !bce_dot_is_field(cur) || n.a == NO_ID || cg_stable_fixed_ty(tc_get_node_ty(n.a)) == NO_ID {
                return false;
            }
            cur = n.a;
        } else if n.kind == NK_INDEX {
            let at = cg_stable_fixed_ty(tc_get_node_ty(n.a));
            if at == NO_ID || g_ast_types[at as i64].kind != TY_ARRAY ||
               g_ast_types[at as i64].akind != AK_FIXED || cg_has_fill(cur) {
                return false;
            }
            let il_ok = n.b != NO_ID && g_ast_nodes[n.b as i64].kind == NK_INTLIT &&
                        g_ast_i64s[g_ast_nodes[n.b as i64].a as i64] >= 0 &&
                        g_ast_i64s[g_ast_nodes[n.b as i64].a as i64] < cg_arr_size(at);
            if !cg_node_nobc(cur) && !il_ok { return false; }
            cur = n.a;
        } else {
            return n.kind == NK_IDENT;
        }
    }
    return false;
}

fn cg_speculative_form(bin_nid: u32) -> bool {
    if !cg_in_straight_loop() { return false; }
    var budget: i32 = 24;
    let bn = g_ast_nodes[bin_nid as i64];
    return cg_speculatable(bn.b, cg_node_specidx(bin_nid) > 0, true, budget);
}

fn cg_chain_op(nid: u32) -> u32 {
    if nid == NO_ID || g_ast_nodes[nid as i64].kind != NK_BINARY { return NO_ID; }
    let op = g_ast_nodes[nid as i64].op;
    if (op == TK_ANDAND || op == TK_OROR) && !cg_speculative_form(nid) { return nid; }
    return NO_ID;
}

fn cg_branch_call(nid: u32) -> u32 {
    if nid == NO_ID || g_ast_nodes[nid as i64].kind != NK_INLINEBLOCK { return NO_ID; }
    let et = tc_get_node_ty(nid);
    if et != NO_ID && g_ast_types[et as i64].kind == TY_BOOL && cg_adt_from(nid) == NO_ID {
        return nid;
    }
    return NO_ID;
}

fn cg_branch_chain(nid_in: u32) -> bool {
    var cur = nid_in;
    while cur != NO_ID && g_ast_nodes[cur as i64].kind == NK_UNARY && g_ast_nodes[cur as i64].op == TK_NOT {
        cur = g_ast_nodes[cur as i64].a;
    }
    return cg_chain_op(cur) != NO_ID || cg_branch_call(cur) != NO_ID;
}

fn cg_rt_cmp(nid: u32, op: u8, flipped: u8) -> bool, u32, u32 {
    if nid == NO_ID || g_ast_nodes[nid as i64].kind != NK_BINARY { return false, NO_ID, NO_ID; }
    let c = g_ast_nodes[nid as i64];
    if c.op != op && c.op != flipped { return false, NO_ID, NO_ID; }
    let t = cg_operand_t(tc_get_node_ty(c.a));
    if t == NO_ID || g_ast_types[t as i64].kind != TY_INT || g_ast_types[t as i64].storage == IS_VARINT {
        return false, NO_ID, NO_ID;
    }
    let lo, _ = bce_int_range(g_ast_types[t as i64].storage);
    if lo >= 0 { return false, NO_ID, NO_ID; }
    if c.op == op { return true, c.a, c.b; }
    return true, c.b, c.a;
}

fn cg_range_test(bin_nid: u32) -> bool, u32, u32 {
    let b = g_ast_nodes[bin_nid as i64];
    let ors = b.op == TK_OROR;
    let ok0, x0, z = cg_rt_cmp(b.a, if ors { TK_LT } else { TK_GTEQ }, if ors { TK_GT } else { TK_LTEQ });
    if !ok0 { return false, NO_ID, NO_ID; }
    let ok1, x1, nn = cg_rt_cmp(b.b, if ors { TK_GTEQ } else { TK_LT }, if ors { TK_LTEQ } else { TK_GT });
    if !ok1 { return false, NO_ID, NO_ID; }
    if z == NO_ID || g_ast_nodes[z as i64].kind != NK_INTLIT || g_ast_i64s[g_ast_nodes[z as i64].a as i64] != 0 {
        return false, NO_ID, NO_ID;
    }
    if x0 == NO_ID || g_ast_nodes[x0 as i64].kind != NK_IDENT || g_tc_nsym[x0 as i64] == NO_ID || !cg_same_path(x0, x1) {
        return false, NO_ID, NO_ID;
    }
    if nn != NO_ID && g_ast_nodes[nn as i64].kind == NK_INTLIT {
        let kn = g_ast_nodes[nn as i64];
        if (kn.flags & NF_FLAG0) == 0 && g_ast_i64s[kn.a as i64] >= 0 {
            return true, x0, nn;
        }
    }
    if nn != NO_ID && g_ast_nodes[nn as i64].kind == NK_DOT {
        let mem = g_tc_nbi[nn as i64];
        if (mem == B_LEN || mem == B_CAP) && cg_check_free_path(g_ast_nodes[nn as i64].a) {
            return true, x0, nn;
        }
    }
    return false, NO_ID, NO_ID;
}

// ============================================================================
// Division Hoisting Leaf Helpers (`codegen_stmts.h`)
// ============================================================================

fn cg_as_division(nid: u32) -> bool, CgDivision {
    if nid == NO_ID { return false, CgDivision {}; }
    let n = g_ast_nodes[nid as i64];
    if n.kind == NK_BINARY && (n.op == TK_DIV || n.op == TK_MOD) {
        return true, CgDivision {
            op:      n.op,
            t:       tc_get_node_ty(n.a),
            divisor: n.b,
            nonneg:  cg_node_nonneg(nid),
        };
    }
    if n.kind == NK_ASSIGN && (n.op == TK_DIVEQ || n.op == TK_MODEQ) {
        var t = tc_get_node_ty(n.a);
        if (g_tc_nflags[nid as i64] & TCNF_ASSIGN_POINTEE) != 0 && t != NO_ID &&
           g_ast_types[t as i64].kind == TY_REF {
            t = g_ast_types[t as i64].sub;
        }
        return true, CgDivision {
            op:      if n.op == TK_DIVEQ { TK_DIV } else { TK_MOD },
            t:       t,
            divisor: n.b,
            nonneg:  false,
        };
    }
    return false, CgDivision {};
}

recursive fn cg_divisor_key_full(nid: u32) -> CgStr, u32, bool {
    if nid == NO_ID || cg_has_fill(nid) { return CgStr {}, NO_ID, false; }
    let n = g_ast_nodes[nid as i64];
    if n.kind == NK_IDENT {
        let vid = g_tc_nsym[nid as i64];
        if vid == NO_ID { return CgStr {}, NO_ID, false; }
        let vt = g_tc_vars[vid as i64].type_id;
        if vt == NO_ID { return CgStr {}, NO_ID, false; }
        if !cg_is_int_t(vt) && (g_ast_types[vt as i64].kind != TY_STRUCT || !cg_is_fix(vt)) {
            return CgStr {}, NO_ID, false;
        }
        return cg_cat_si("v", vid), vid, false;
    }
    if n.kind == NK_DOT {
        let ot = tc_get_node_ty(n.a);
        if !bce_dot_is_field(nid) || ot == NO_ID || g_ast_types[ot as i64].kind != TY_STRUCT || !cg_is_fix(ot) {
            return CgStr {}, NO_ID, false;
        }
        let k, root, _ = cg_divisor_key_full(n.a);
        if k.len == 0 { return CgStr {}, NO_ID, false; }
        return cg_cat_str_s_i(k, ".", g_tc_naux[nid as i64]), root, true;
    }
    if n.kind == NK_ASCAST {
        let tt = bce_cast_totype(nid);
        let st = tc_get_node_ty(n.a);
        if !cg_is_int_t(tt) || !cg_is_int_t(st) || cg_is_index_t(tt) {
            return CgStr {}, NO_ID, false;
        }
        let k, root, path = cg_divisor_key_full(n.a);
        if k.len == 0 { return CgStr {}, NO_ID, false; }
        let o = cg_str_begin();
        cg_str_push_c('(');
        cg_str_push_str(k);
        cg_str_push_s(if (n.flags & NF_FLAG0) != 0 { " as! " } else { " as " });
        cg_str_push_s(ast_int_storage_name(g_ast_types[tt as i64].storage));
        cg_str_push_c(')');
        return cg_str_end(o), root, path;
    }
    return CgStr {}, NO_ID, false;
}

fn cg_loop_divisible(dv: CgDivision) -> bool {
    if !cg_is_int_t(dv.t) { return false; }
    if !ast_int_is_unsigned(g_ast_types[dv.t as i64].storage) && !dv.nonneg { return false; }
    let rt = tc_get_node_ty(dv.divisor);
    if rt == NO_ID || g_ast_types[rt as i64].kind != TY_INT { return false; }
    let k, _, _ = cg_divisor_key_full(dv.divisor);
    return k.len > 0;
}

fn cg_narrow_division(dv: CgDivision) -> bool {
    return cg_int_bits(g_ast_types[dv.t as i64].storage) <= 32;
}

fn cg_division_key(dv: CgDivision) -> CgStr, u32, bool {
    let k, root, path = cg_divisor_key_full(dv.divisor);
    if k.len == 0 { return CgStr {}, root, path; }
    if cg_narrow_division(dv) { return cg_cat_sc(k, " u32"), root, path; }
    return k, root, path;
}

fn cg_divmagic_lookup(dv: CgDivision) -> bool, i64 {
    if !cg_loop_divisible(dv) { return false, -1; }
    let key, _, _ = cg_division_key(dv);
    if key.len == 0 { return false, -1; }
    let ok, idx = cg_smap_get_str(g_cg_divmagic_tbl[..], key);
    if !ok || idx == NO_ID { return false, -1; }
    return true, idx;
}

fn cg_fixed_div_emit(dv: CgDivision, mg_idx: i64, l: CgStr, plain_expr: CgStr,
                     fileidx: i32, line: u32) -> CgStr {
    let mg = g_cg_divmagic_vals[mg_idx];
    let ct = cg_ct(dv.t, true);
    let lco = cg_str_begin();
    cg_str_push_c('(');
    cg_str_push_str(ct);
    cg_str_push_s(")(");
    cg_str_push_str(l);
    cg_str_push_c(')');
    let lc = cg_str_end(lco);
    let w = if mg.narrow { "uint32_t" } else { "uint64_t" };
    let qo = cg_str_begin();
    cg_str_push_s(if mg.narrow { "k_divu32_q(" } else { "k_divu_q(" });
    cg_str_push_c('(');
    cg_str_push_s(w);
    cg_str_push_s(")(");
    cg_str_push_str(lc);
    cg_str_push_s("), ");
    cg_str_push_str(mg.magic);
    cg_str_push_s(", ");
    cg_str_push_str(mg.more);
    cg_str_push_c(')');
    let q = cg_str_end(qo);
    var fast = q;
    if dv.op != TK_DIV {
        let fo = cg_str_begin();
        cg_str_push_c('(');
        cg_str_push_s(w);
        cg_str_push_s(")(");
        cg_str_push_str(lc);
        cg_str_push_s(") - ");
        cg_str_push_str(q);
        cg_str_push_s(" * ");
        cg_str_push_str(mg.val);
        fast = cg_str_end(fo);
    }
    let slow = if mg.zeronone {
        cg_cat_s_str_s("(k_divfail(", cg_loc_args(fileidx, line), "), 0)")
    } else {
        plain_expr
    };
    let ro = cg_str_begin();
    cg_str_push_c('(');
    cg_str_push_str(ct);
    cg_str_push_s(")(");
    cg_str_push_str(mg.more);
    cg_str_push_s(" != K_DIVU_NONE ? ");
    cg_str_push_str(fast);
    cg_str_push_s(" : ");
    cg_str_push_str(slow);
    cg_str_push_c(')');
    return cg_str_end(ro);
}

// ============================================================================
// RefdLocals (per-specialization epoch-stamped set for HoistDivisors)
// ============================================================================

recursive fn cg_refd_mark_all(nid: u32) {
    if nid == NO_ID { return; }
    let base = g_cg_walk_stk.len;
    g_cg_walk_stk.push(nid);
    while g_cg_walk_stk.len > base {
        let cur = g_cg_walk_stk[g_cg_walk_stk.len - 1];
        g_cg_walk_stk.pop();
        if cur == NO_ID { continue; }
        if g_ast_nodes[cur as i64].kind == NK_IDENT {
            let vid = g_tc_nsym[cur as i64];
            if vid != NO_ID { g_cg_refd_mark[vid as i64] = g_cg_refd_ep; }
        }
        cg_push_run_children(cur, g_cg_walk_stk);
    }
    g_cg_walk_stk.pop_n(g_cg_walk_stk.len - base);
}

fn cg_refd_mark_path(nid_in: u32) {
    var cur = nid_in;
    while cur != NO_ID {
        let n = g_ast_nodes[cur as i64];
        if n.kind == NK_IDENT {
            let vid = g_tc_nsym[cur as i64];
            if vid != NO_ID { g_cg_refd_mark[vid as i64] = g_cg_refd_ep; }
            return;
        }
        if n.kind == NK_DOT || n.kind == NK_INDEX || n.kind == NK_SLICEEXPR || n.kind == NK_UNARY {
            cur = n.a;
        } else {
            cg_refd_mark_all(cur);
            return;
        }
    }
}

fn cg_ensure_refd_locals() {
    if g_cg_curspec == NO_ID || g_cg_refd_spec == g_cg_curspec { return; }
    g_cg_refd_spec = g_cg_curspec;
    g_cg_refd_ep += 1;
    while g_cg_refd_mark.len < g_tc_vars.len { g_cg_refd_mark.push(0); }
    let body = g_tc_specs[g_cg_curspec as i64].body;
    if body == NO_ID { return; }
    let base = g_cg_walk_stk.len;
    g_cg_walk_stk.push(body);
    while g_cg_walk_stk.len > base {
        let cur = g_cg_walk_stk[g_cg_walk_stk.len - 1];
        g_cg_walk_stk.pop();
        if cur == NO_ID { continue; }
        let n = g_ast_nodes[cur as i64];
        let k = n.kind;
        if k == NK_UNARY && n.op == TK_BITAND {
            cg_refd_mark_path(n.a);
        } else if k == NK_VARDECL && (n.flags & NF_FLAG0) != 0 {
            let vd = g_ast_vardecls[n.b as i64];
            var i: u32 = 0;
            while i < vd.inits_len { cg_refd_mark_path(g_ast_node_ids[(vd.inits_off + i) as i64]); i += 1; }
        } else if k == NK_ASSIGN && n.op == TK_DOTASSIGN {
            cg_refd_mark_path(n.b);
        } else if k == NK_FORLOOP {
            let fd = g_ast_fors[n.b as i64];
            let ik = g_tc_naux[cur as i64] as u8;
            let vdef = g_tc_nsym[cur as i64];
            let copyb = vdef != NO_ID && (g_tc_vars[vdef as i64].flags & VF_COPYBIND) != 0;
            if (ik == IK_ARRAY || ik == IK_SLICE) && !copyb { cg_refd_mark_path(fd.iter); }
        } else if k == NK_MATCHEXPR {
            var i: u32 = 0;
            while i < n.c {
                if g_ast_arms[(n.b + i) as i64].byref { cg_refd_mark_path(n.a); }
                i += 1;
            }
        } else if k == NK_CALL {
            let cd = g_ast_calls[n.b as i64];
            if bce_has_cinfo(cur) {
                let ci = g_tc_calls[g_tc_naux[cur as i64] as i64];
                if ci.fmtspecs_len > 0 {
                    var i: u32 = 0;
                    while i < cd.args_len { cg_refd_mark_all(g_ast_node_ids[(cd.args_off + i) as i64]); i += 1; }
                }
                var i: u32 = 0;
                while i < ci.fv_params_len && i < cd.args_len {
                    let pt = g_tc_vars[g_tc_var_ids[(ci.fv_params_off + i) as i64] as i64].type_id;
                    if pt != NO_ID && (g_ast_types[pt as i64].kind == TY_REF || g_ast_types[pt as i64].kind == TY_SLICE) {
                        cg_refd_mark_path(g_ast_node_ids[(cd.args_off + i) as i64]);
                    }
                    i += 1;
                }
            }
        }
        cg_push_run_children(cur, g_cg_walk_stk);
    }
    g_cg_walk_stk.pop_n(g_cg_walk_stk.len - base);
}

fn cg_is_refd_local(vid: u32) -> bool {
    cg_ensure_refd_locals();
    return vid != NO_ID && vid < g_cg_refd_mark.len && g_cg_refd_mark[vid as i64] == g_cg_refd_ep;
}
