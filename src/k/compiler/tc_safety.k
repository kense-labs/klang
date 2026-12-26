// Pure-K self-hosted compiler — memory safety core (Wave 4):
// Writability (§9.5), holder contents & read-back, store & return outlives (§9.2),
// parameter root equivalence classes (`TcRootArg`), and callee effect replay.
//
// Performance & §7.8 safety design:
// - All root/store/return summaries reside in flat global arenas (`g_tc_root_args`,
//   `g_tc_ret_roots`, `g_tc_stores`, `g_tc_cls_stores`).
// - Inline-small `TcRoots` (2 inline slots, overflow to `g_tc_root_pool`) handles
//   >98% of expressions with zero secondary array allocations.

import strutil;
import .token;
import .ast;
import .builtins;
import .tc_state;
import .tc_types;
import .tc_scope;

// ============================================================================
// Root Depth, Temporary Roots, Bounds & Holder Contents
// ============================================================================

fn tc_is_temp(vid: u32) -> bool {
    return vid != ROOT_STATIC && vid != NO_ID && vid < g_tc_vars.len &&
           (g_tc_vars[vid as i64].flags & VF_ISTEMP) != 0;
}

fn tc_resolve_pool_var(tid: u32) -> u32 {
    if tid == NO_ID { return NO_ID; }
    let dt = g_ast_types[tid as i64];
    if dt.name.len == 0 || dt.detail_id >= g_tc_ty_pool.len { return NO_ID; }
    let pvid = g_tc_ty_pool[dt.detail_id as i64];
    if pvid == NO_ID || pvid >= g_tc_vars.len { return pvid; }
    let nm = ast_str(dt.name);
    let dot = sh_find_byte(nm, 0, '.');
    if dot >= 0 && g_tc_vars[pvid as i64].comp_owner == NO_ID {
        if g_tc_vars[pvid as i64].comps_len == 0 {
            tc_alloc_root_components(pvid);
        }
        let fpart = nm[dot + 1..nm.len];
        let pvd = g_tc_vars[pvid as i64];
        var ci: u32 = 0;
        while ci < pvd.comps_len {
            let cv = g_tc_var_ids[(pvd.comps_off + ci) as i64];
            if cv < g_tc_vars.len {
                let cn_s = ast_str(g_tc_vars[cv as i64].name);
                let cdot = sh_find_byte(cn_s, 0, '.');
                let cpart = if cdot >= 0 { cn_s[cdot + 1..cn_s.len] } else { cn_s };
                if sh_bytes_eq(cpart, fpart) {
                    g_tc_ty_pool[dt.detail_id as i64] = cv;
                    g_tc_vars[pvid as i64].flags = g_tc_vars[pvid as i64].flags | VF_POOLGLOBAL;
                    g_tc_vars[cv as i64].flags = g_tc_vars[cv as i64].flags | VF_POOLGLOBAL;
                    return cv;
                }
            }
            ci += 1;
        }
    }
    return pvid;
}

fn tc_is_class_root(vid: u32) -> bool {
    return vid != ROOT_STATIC && vid != NO_ID && vid < g_tc_vars.len &&
           (g_tc_vars[vid as i64].flags & VF_POOLCLASS) != 0;
}

fn tc_temp_root() -> u32 {
    let vid = g_tc_vars.len as u32;
    g_tc_vars.push(TcVar {
        name:       ast_text_add("<temporary>"),
        flags:      VF_ISTEMP,
        depth:      tc_cur_depth() + 1,
        owner_spec: NO_ID,
    });
    return vid;
}

fn tc_roots_clone_weak(at: TcRoots, clear_from: bool) -> TcRoots {
    let n = at.len as i64;
    if n == 0 { return TcRoots { unknown: at.unknown }; }
    let base = g_tc_roots_tmp_buf.len;
    var i: i64 = 0;
    while i < n {
        var a = tc_roots_get(at, i);
        a.flags = a.flags & RAF_SLOTREAD;
        if clear_from { a.from = NO_ID; }
        g_tc_roots_tmp_buf.push(a);
        i += 1;
    }
    let out = tc_roots_from_buf(g_tc_roots_tmp_buf[base..g_tc_roots_tmp_buf.len], at.unknown);
    if g_tc_roots_tmp_buf.len > base { g_tc_roots_tmp_buf.pop_n(g_tc_roots_tmp_buf.len - base); }
    return out;
}

fn tc_bounds(at: TcRoots) -> TcRoots {
    return tc_roots_clone_weak(at, true);
}

fn tc_holder_source(at: TcRoots) -> u32 {
    if !tc_roots_exact(at) { return NO_ID; }
    let r = at.alt0.root;
    if r == ROOT_STATIC || r == NO_ID || r >= g_tc_vars.len || tc_is_temp(r) { return NO_ID; }
    return r;
}

fn tc_held_at(at: TcRoots, keep_from: bool) -> TcRoots {
    let src = tc_holder_source(at);
    if src != NO_ID {
        let svd = g_tc_vars[src as i64];
        if svd.held_holder != NO_ID && svd.held_holder < g_tc_vars.len {
            return g_tc_vars[svd.held_holder as i64].contents;
        }
        if svd.type_id != NO_ID && (svd.flags & VF_ISGLOBAL) == 0 && !tc_is_ref_or_slice(svd.type_id) {
            return svd.contents;
        }
    }
    return tc_roots_clone_weak(at, !keep_from);
}

fn tc_contents_of(v: TcVal) -> TcRoots {
    if (v.flags & VALF_HOLDER_SET) != 0 { return v.holder_roots; }
    if v.type_id != NO_ID && !tc_is_ref_or_slice(v.type_id) && !tc_holds_plain_ref(v.type_id) {
        return TcRoots {};
    }
    if v.type_id == NO_ID || tc_is_ref_or_slice(v.type_id) { return v.prov.roots; }
    return tc_bounds(v.prov.roots);
}

fn tc_mark_class_copy(v: TcVal&) {
    if !tc_is_class_root(v.holder_from) { return; }
    let n = v.holder_roots.len as i64;
    if n == 0 { return; }
    let base = g_tc_roots_tmp_buf.len;
    var i: i64 = 0;
    while i < n {
        var a = tc_roots_get(v.holder_roots, i);
        if a.root == v.holder_from { a.flags = a.flags | RAF_CLASSREAD; }
        g_tc_roots_tmp_buf.push(a);
        i += 1;
    }
    v.holder_roots = tc_roots_from_buf(g_tc_roots_tmp_buf[base..g_tc_roots_tmp_buf.len], v.holder_roots.unknown);
    if g_tc_roots_tmp_buf.len > base { g_tc_roots_tmp_buf.pop_n(g_tc_roots_tmp_buf.len - base); }
}

// Whether a reference or slice loaded out of a field/element slot is writable (§9.5).
// Const is shallow on slots, except self-relative links inherit the container path's writability.
fn tc_slot_load_writable(slot_ty: u32, path_writable: bool) -> bool {
    if slot_ty == NO_ID { return false; }
    let t = g_ast_types[slot_ty as i64];
    if (t.flags & TYF_CONST) != 0 { return false; }
    let selfrel = t.kind == TY_REF && t.storage >= 0 && t.name.len == 0;
    return path_writable || !selfrel;
}

fn tc_slot_readable(tid: u32) -> bool {
    if tid == NO_ID { return false; }
    let t = g_ast_types[tid as i64];
    return t.kind == TY_SLICE || (t.kind == TY_REF && !tc_is_rel_ref(tid));
}

fn tc_roots_all_slotread(r: TcRoots) -> bool {
    let n = r.len as i64;
    if n == 0 { return false; }
    var i: i64 = 0;
    while i < n {
        if (tc_roots_get(r, i).flags & RAF_SLOTREAD) == 0 { return false; }
        i += 1;
    }
    return true;
}

fn tc_roots_mark_slotread(r: TcRoots&) {
    let n = r.len as i64;
    var i: i64 = 0;
    while i < n {
        var a = tc_roots_get(r, i);
        a.flags = a.flags | RAF_SLOTREAD;
        tc_roots_set_at(r, i, a);
        i += 1;
    }
}

// ============================================================================
// Grow-Shrink & Reachability Helpers + RootCandidates (`src/typecheck_types.h`)
// ============================================================================

fn tc_is_outer_local(vid: u32) -> bool {
    if vid == ROOT_STATIC || vid == NO_ID || vid >= g_tc_vars.len { return false; }
    let osp = g_tc_vars[vid as i64].owner_spec;
    if osp == NO_ID { return false; }
    var fi: i32 = (g_tc_frames.len - 1) as i32;
    while fi >= 0 {
        let fr = g_tc_frames[fi as i64];
        if !fr.isfunval && fr.spec_id == osp { return true; }
        fi = if fr.isdefault { fi - 1 } else { fr.lex_frame };
    }
    return false;
}

recursive fn tc_grow_shrink_contains_walk(tid: u32, of_ty: u32, vis_base: i64) -> bool {
    if tid == NO_ID || tc_stopped() { return false; }
    let t = g_ast_types[tid as i64];
    let tk = t.kind;
    if tk != TY_ARRAY && tk != TY_STRUCT && tk != TY_ENUM && tk != TY_VARIANT { return false; }
    let is_top = vis_base == g_tc_tmp_vis.len;
    var cache_key: u64 = 0;
    if is_top {
        let ct = tc_canon_type(tid);
        cache_key = if of_ty == NO_ID { tc_pair_key(4, ct, 0) } else { tc_pair_key(3, ct, tc_canon_type(of_ty)) };
        let hit = tc_pair_get(cache_key);
        if hit >= 0 { return hit != 0; }
    }
    var vi = vis_base;
    while vi < g_tc_tmp_vis.len {
        if g_tc_tmp_vis[vi] == tid { return false; }
        vi += 1;
    }
    g_tc_tmp_vis.push(tid);
    var res = false;
    if tk == TY_ARRAY {
        if t.akind == AK_GROWSHRINK && (of_ty == NO_ID || tc_can_contain(t.sub, of_ty)) {
            res = true;
        } else {
            res = tc_grow_shrink_contains_walk(t.sub, of_ty, vis_base);
        }
    } else if tk == TY_STRUCT {
        if !g_ast_structs[t.sub as i64].is_root {
            let si = tc_get_struct_inst(tid);
            if si != NO_ID && !tc_stopped() {
                let inst = g_tc_sinsts[si as i64];
                var i: u32 = 0;
                while i < inst.ftypes_len {
                    let ft = g_tc_type_ids[(inst.ftypes_off + i) as i64];
                    if ft != NO_ID && tc_grow_shrink_contains_walk(ft, of_ty, vis_base) {
                        res = true;
                        break;
                    }
                    i += 1;
                }
            }
        }
    } else if tk == TY_ENUM {
        let ei = tc_get_enum_inst(tid);
        if ei != NO_ID && !tc_stopped() {
            let inst = g_tc_einsts[ei as i64];
            var evi: u32 = 0;
            while evi < inst.vft_len && !res {
                let run = g_tc_vruns[(inst.vft_off + evi) as i64];
                var fi: u32 = 0;
                while fi < run.fields_len {
                    let ft = g_tc_type_ids[(run.ftypes_off + fi) as i64];
                    if ft != NO_ID && tc_grow_shrink_contains_walk(ft, of_ty, vis_base) {
                        res = true;
                        break;
                    }
                    fi += 1;
                }
                evi += 1;
            }
        }
    } else if tk == TY_VARIANT {
        let ei = tc_get_enum_inst(t.sub);
        if ei != NO_ID && !tc_stopped() {
            let run = g_tc_vruns[(g_tc_einsts[ei as i64].vft_off + t.variant_idx) as i64];
            var fi: u32 = 0;
            while fi < run.fields_len {
                let ft = g_tc_type_ids[(run.ftypes_off + fi) as i64];
                if ft != NO_ID && tc_grow_shrink_contains_walk(ft, of_ty, vis_base) {
                    res = true;
                    break;
                }
                fi += 1;
            }
        }
    }
    g_tc_tmp_vis.pop();
    if is_top && g_tc_typesbuild == 0 && !tc_stopped() && tc_stable_ready(tid) &&
       (of_ty == NO_ID || tc_stable_ready(of_ty)) {
        tc_pair_put(cache_key, res);
    }
    return res;
}

recursive fn tc_resizable_array_in(tid: u32) -> u32 {
    if tid == NO_ID || tc_stopped() { return NO_ID; }
    if tc_class_of(tid) != SC_RESIZABLE { return NO_ID; }
    let t = g_ast_types[tid as i64];
    if t.kind == TY_ARRAY { return tid; }
    if t.kind == TY_STRUCT {
        let si = tc_get_struct_inst(tid);
        if si == NO_ID || tc_stopped() { return NO_ID; }
        let inst = g_tc_sinsts[si as i64];
        var i: u32 = 0;
        while i < inst.ftypes_len {
            let ft = g_tc_type_ids[(inst.ftypes_off + i) as i64];
            if ft != NO_ID {
                let arr = tc_resizable_array_in(ft);
                if arr != NO_ID { return arr; }
            }
            i += 1;
        }
    } else if t.kind == TY_ENUM {
        let ei = tc_get_enum_inst(tid);
        if ei == NO_ID || tc_stopped() { return NO_ID; }
        let inst = g_tc_einsts[ei as i64];
        var vi: u32 = 0;
        while vi < inst.vft_len {
            let run = g_tc_vruns[(inst.vft_off + vi) as i64];
            var fi: u32 = 0;
            while fi < run.fields_len {
                let ft = g_tc_type_ids[(run.ftypes_off + fi) as i64];
                if ft != NO_ID {
                    let arr = tc_resizable_array_in(ft);
                    if arr != NO_ID { return arr; }
                }
                fi += 1;
            }
            vi += 1;
        }
    } else if t.kind == TY_VARIANT {
        let ei = tc_get_enum_inst(t.sub);
        if ei == NO_ID || tc_stopped() { return NO_ID; }
        let run = g_tc_vruns[(g_tc_einsts[ei as i64].vft_off + t.variant_idx) as i64];
        var fi: u32 = 0;
        while fi < run.fields_len {
            let ft = g_tc_type_ids[(run.ftypes_off + fi) as i64];
            if ft != NO_ID {
                let arr = tc_resizable_array_in(ft);
                if arr != NO_ID { return arr; }
            }
            fi += 1;
        }
    }
    return NO_ID;
}

fn tc_contains_grow_shrink(tid: u32) -> bool {
    if tid == NO_ID || tc_stopped() { return false; }
    let vbase = g_tc_tmp_vis.len;
    let ok = tc_grow_shrink_contains_walk(tid, NO_ID, vbase);
    if g_tc_tmp_vis.len > vbase { g_tc_tmp_vis.pop_n(g_tc_tmp_vis.len - vbase); }
    return ok;
}

fn tc_is_grow_shrink_root(r: u32) -> bool {
    if r == ROOT_STATIC || r == NO_ID || r >= g_tc_vars.len { return false; }
    let vd = g_tc_vars[r as i64];
    if (vd.flags & VF_GROWSHRINK) != 0 { return true; }
    return vd.type_id != NO_ID && tc_contains_grow_shrink(vd.type_id);
}

recursive fn tc_grow_shrink_elems_walk(tid: u32, out_base: i64, vis_base: i64) {
    if tid == NO_ID || tc_stopped() { return; }
    let t = g_ast_types[tid as i64];
    if !tc_kind_may_hold_array(t.kind) { return; }
    var vi = vis_base;
    while vi < g_tc_tmp_vis.len {
        if g_tc_tmp_vis[vi] == tid { return; }
        vi += 1;
    }
    g_tc_tmp_vis.push(tid);
    if t.kind == TY_ARRAY {
        if t.akind == AK_GROWSHRINK && t.sub != NO_ID {
            var seen = false;
            var oi = out_base;
            while oi < g_tc_tmp_types2.len {
                if tc_type_eq(g_tc_tmp_types2[oi], t.sub) { seen = true; break; }
                oi += 1;
            }
            if !seen { g_tc_tmp_types2.push(t.sub); }
        } else {
            tc_grow_shrink_elems_walk(t.sub, out_base, vis_base);
        }
    } else if t.kind == TY_STRUCT {
        if !g_ast_structs[t.sub as i64].is_root {
            let si = tc_get_struct_inst(tid);
            if si != NO_ID && !tc_stopped() {
                let inst = g_tc_sinsts[si as i64];
                var i: u32 = 0;
                while i < inst.ftypes_len {
                    let ft = g_tc_type_ids[(inst.ftypes_off + i) as i64];
                    if ft != NO_ID { tc_grow_shrink_elems_walk(ft, out_base, vis_base); }
                    i += 1;
                }
            }
        }
    } else if t.kind == TY_ENUM {
        let ei = tc_get_enum_inst(tid);
        if ei != NO_ID && !tc_stopped() {
            let inst = g_tc_einsts[ei as i64];
            var evi: u32 = 0;
            while evi < inst.vft_len {
                let run = g_tc_vruns[(inst.vft_off + evi) as i64];
                var fi: u32 = 0;
                while fi < run.fields_len {
                    let ft = g_tc_type_ids[(run.ftypes_off + fi) as i64];
                    if ft != NO_ID { tc_grow_shrink_elems_walk(ft, out_base, vis_base); }
                    fi += 1;
                }
                evi += 1;
            }
        }
    } else if t.kind == TY_VARIANT {
        let ei = tc_get_enum_inst(t.sub);
        if ei != NO_ID && !tc_stopped() {
            let run = g_tc_vruns[(g_tc_einsts[ei as i64].vft_off + t.variant_idx) as i64];
            var fi: u32 = 0;
            while fi < run.fields_len {
                let ft = g_tc_type_ids[(run.ftypes_off + fi) as i64];
                if ft != NO_ID { tc_grow_shrink_elems_walk(ft, out_base, vis_base); }
                fi += 1;
            }
        }
    }
    g_tc_tmp_vis.pop();
}

fn tc_struct_ensure_gselems(tid: u32, si: u32) -> bool {
    if si == NO_ID || tc_stopped() { return false; }
    if g_tc_sinsts[si as i64].gselems_ready { return true; }
    if g_tc_typesbuild > 0 || !g_tc_sinsts[si as i64].validated || g_tc_in_gselems_fill { return false; }
    g_tc_in_gselems_fill = true;
    defer { g_tc_in_gselems_fill = false; }
    let ob = g_tc_tmp_types2.len;
    let vb = g_tc_tmp_vis.len;
    tc_grow_shrink_elems_walk(tid, ob, vb);
    if g_tc_tmp_vis.len > vb { g_tc_tmp_vis.pop_n(g_tc_tmp_vis.len - vb); }
    let glen = (g_tc_tmp_types2.len - ob) as u32;
    if tc_stopped() {
        if glen > 0 { g_tc_tmp_types2.pop_n(glen as i64); }
        return false;
    }
    let goff = g_tc_type_ids.len as u32;
    if glen > 0 {
        g_tc_type_ids.append(g_tc_tmp_types2[ob..g_tc_tmp_types2.len]);
        g_tc_tmp_types2.pop_n(glen as i64);
    }
    g_tc_sinsts[si as i64].gselems_off = goff;
    g_tc_sinsts[si as i64].gselems_len = glen;
    g_tc_sinsts[si as i64].gselems_ready = true;
    return true;
}

fn tc_grow_shrink_can_hold(r: u32, of_ty: u32) -> bool {
    if !tc_is_grow_shrink_root(r) { return false; }
    if of_ty == NO_ID { return true; }
    let vd = g_tc_vars[r as i64];
    if vd.type_id != NO_ID {
        let vbase = g_tc_tmp_vis.len;
        let ok = tc_grow_shrink_contains_walk(vd.type_id, of_ty, vbase);
        if g_tc_tmp_vis.len > vbase { g_tc_tmp_vis.pop_n(g_tc_tmp_vis.len - vbase); }
        return ok;
    }
    if (vd.flags & VF_GSVIA) != 0 || vd.gselems_len == 0 { return true; }
    var i: u32 = 0;
    while i < vd.gselems_len {
        let e = g_tc_type_ids[(vd.gselems_off + i) as i64];
        if tc_can_contain(e, of_ty) { return true; }
        i += 1;
    }
    return false;
}

recursive fn tc_image_safe_walk(tid: u32, vis_base: i64) -> bool {
    if tid == NO_ID || tc_stopped() { return true; }
    if tc_runtime_callable_type(tid) == tid { return false; }
    if tc_class_of(tid) == SC_ROOT { return false; }
    let t = g_ast_types[tid as i64];
    if t.kind == TY_SLICE || t.kind == TY_FN { return false; }
    if t.kind == TY_REF {
        if !tc_is_rel_ref(tid) { return false; }
        if t.name.len > 0 { return false; }
        return true;
    }
    if t.kind == TY_ARRAY {
        return tc_image_safe_walk(t.sub, vis_base);
    }
    if t.kind != TY_STRUCT && t.kind != TY_ENUM && t.kind != TY_VARIANT { return true; }
    var vi = vis_base;
    while vi < g_tc_tmp_vis.len {
        if g_tc_tmp_vis[vi] == tid { return true; }
        vi += 1;
    }
    g_tc_tmp_vis.push(tid);
    var ok = true;
    if t.kind == TY_STRUCT {
        let si = tc_get_struct_inst(tid);
        if si != NO_ID && !tc_stopped() {
            let inst = g_tc_sinsts[si as i64];
            var i: u32 = 0;
            while i < inst.ftypes_len {
                let ft = g_tc_type_ids[(inst.ftypes_off + i) as i64];
                if ft != NO_ID && !tc_image_safe_walk(ft, vis_base) { ok = false; break; }
                i += 1;
            }
        }
    } else if t.kind == TY_ENUM {
        let ei = tc_get_enum_inst(tid);
        if ei != NO_ID && !tc_stopped() {
            let inst = g_tc_einsts[ei as i64];
            var evi: u32 = 0;
            while evi < inst.vft_len && ok {
                let run = g_tc_vruns[(inst.vft_off + evi) as i64];
                var fi: u32 = 0;
                while fi < run.fields_len {
                    let ft = g_tc_type_ids[(run.ftypes_off + fi) as i64];
                    if ft != NO_ID && !tc_image_safe_walk(ft, vis_base) { ok = false; break; }
                    fi += 1;
                }
                evi += 1;
            }
        }
    } else if t.kind == TY_VARIANT {
        let ei = tc_get_enum_inst(t.sub);
        if ei != NO_ID && !tc_stopped() {
            let run = g_tc_vruns[(g_tc_einsts[ei as i64].vft_off + t.variant_idx) as i64];
            var fi: u32 = 0;
            while fi < run.fields_len {
                let ft = g_tc_type_ids[(run.ftypes_off + fi) as i64];
                if ft != NO_ID && !tc_image_safe_walk(ft, vis_base) { ok = false; break; }
                fi += 1;
            }
        }
    }
    g_tc_tmp_vis.pop();
    return ok;
}

fn tc_image_safe_quick(tid: u32) -> bool {
    let vbase = g_tc_tmp_vis.len;
    let ok = tc_image_safe_walk(tid, vbase);
    if g_tc_tmp_vis.len > vbase { g_tc_tmp_vis.pop_n(g_tc_tmp_vis.len - vbase); }
    return ok;
}

recursive fn tc_viewable_walk(tid: u32, vis_base: i64) -> bool {
    if tid == NO_ID || tc_stopped() { return false; }
    let t = g_ast_types[tid as i64];
    if t.kind == TY_ARRAY {
        return tc_image_safe_quick(t.sub) || tc_viewable_walk(t.sub, vis_base);
    }
    if t.kind != TY_STRUCT && t.kind != TY_ENUM && t.kind != TY_VARIANT { return false; }
    var vi = vis_base;
    while vi < g_tc_tmp_vis.len {
        if g_tc_tmp_vis[vi] == tid { return false; }
        vi += 1;
    }
    g_tc_tmp_vis.push(tid);
    var ok = false;
    if t.kind == TY_STRUCT {
        let si = tc_get_struct_inst(tid);
        if si != NO_ID && !tc_stopped() {
            let inst = g_tc_sinsts[si as i64];
            var i: u32 = 0;
            while i < inst.ftypes_len {
                let ft = g_tc_type_ids[(inst.ftypes_off + i) as i64];
                if ft != NO_ID && tc_viewable_walk(ft, vis_base) { ok = true; break; }
                i += 1;
            }
        }
    } else if t.kind == TY_ENUM {
        let ei = tc_get_enum_inst(tid);
        if ei != NO_ID && !tc_stopped() {
            let inst = g_tc_einsts[ei as i64];
            var evi: u32 = 0;
            while evi < inst.vft_len && !ok {
                let run = g_tc_vruns[(inst.vft_off + evi) as i64];
                var fi: u32 = 0;
                while fi < run.fields_len {
                    let ft = g_tc_type_ids[(run.ftypes_off + fi) as i64];
                    if ft != NO_ID && tc_viewable_walk(ft, vis_base) { ok = true; break; }
                    fi += 1;
                }
                evi += 1;
            }
        }
    } else if t.kind == TY_VARIANT {
        let ei = tc_get_enum_inst(t.sub);
        if ei != NO_ID && !tc_stopped() {
            let run = g_tc_vruns[(g_tc_einsts[ei as i64].vft_off + t.variant_idx) as i64];
            var fi: u32 = 0;
            while fi < run.fields_len {
                let ft = g_tc_type_ids[(run.ftypes_off + fi) as i64];
                if ft != NO_ID && tc_viewable_walk(ft, vis_base) { ok = true; break; }
                fi += 1;
            }
        }
    }
    g_tc_tmp_vis.pop();
    return ok;
}

fn tc_viewable(tid: u32) -> bool {
    let vbase = g_tc_tmp_vis.len;
    let ok = tc_viewable_walk(tid, vbase);
    if g_tc_tmp_vis.len > vbase { g_tc_tmp_vis.pop_n(g_tc_tmp_vis.len - vbase); }
    return ok;
}

fn tc_may_be_viewed(r: u32) -> bool {
    if r == ROOT_STATIC || r == NO_ID || r >= g_tc_vars.len { return true; }
    let vd = g_tc_vars[r as i64];
    if vd.type_id == NO_ID || tc_is_ref_or_slice(vd.type_id) { return true; }
    return tc_viewable(tc_load_type(vd.type_id));
}

recursive fn tc_struct_ensure_refpts(tid: u32, si: u32) -> bool {
    if si == NO_ID || tc_stopped() { return false; }
    if g_tc_sinsts[si as i64].refpts_ready { return true; }
    if g_tc_typesbuild > 0 || !g_tc_sinsts[si as i64].validated || g_tc_in_refpts_fill { return false; }
    g_tc_in_refpts_fill = true;
    defer { g_tc_in_refpts_fill = false; }
    let ob = g_tc_tmp_types2.len;
    let vb = g_tc_tmp_vis.len;
    tc_collect_ref_pointees(tid, ob, vb);
    if g_tc_tmp_vis.len > vb { g_tc_tmp_vis.pop_n(g_tc_tmp_vis.len - vb); }
    let rlen = (g_tc_tmp_types2.len - ob) as u32;
    if tc_stopped() {
        if rlen > 0 { g_tc_tmp_types2.pop_n(rlen as i64); }
        return false;
    }
    let roff = g_tc_type_ids.len as u32;
    if rlen > 0 {
        g_tc_type_ids.append(g_tc_tmp_types2[ob..g_tc_tmp_types2.len]);
        g_tc_tmp_types2.pop_n(rlen as i64);
    }
    g_tc_sinsts[si as i64].refpts_off = roff;
    g_tc_sinsts[si as i64].refpts_len = rlen;
    g_tc_sinsts[si as i64].refpts_ready = true;
    return true;
}

recursive fn tc_collect_ref_pointees(tid: u32, out_base: i64, vis_base: i64) {
    if tid == NO_ID || tc_stopped() { return; }
    let t = g_ast_types[tid as i64];
    if !tc_kind_may_reach_array(t.kind) { return; }
    if t.kind == TY_STRUCT {
        let si = tc_get_struct_inst(tid);
        if si == NO_ID || tc_stopped() { return; }
        if !g_tc_sinsts[si as i64].refpts_ready && !g_tc_in_refpts_fill &&
           g_tc_typesbuild == 0 && g_tc_sinsts[si as i64].validated {
            let _ = tc_struct_ensure_refpts(tid, si);
        }
        if g_tc_sinsts[si as i64].refpts_ready {
            let rlen = g_tc_sinsts[si as i64].refpts_len;
            if rlen == 0 { return; }
            let roff = g_tc_sinsts[si as i64].refpts_off;
            if g_tc_tmp_types2.len == out_base {
                g_tc_tmp_types2.append(g_tc_type_ids[(roff as i64)..((roff + rlen) as i64)]);
            } else {
                var ri: u32 = 0;
                while ri < rlen {
                    let rp = g_tc_type_ids[(roff + ri) as i64];
                    var seen = false;
                    var oi = out_base;
                    while oi < g_tc_tmp_types2.len {
                        if tc_type_eq(g_tc_tmp_types2[oi], rp) { seen = true; break; }
                        oi += 1;
                    }
                    if !seen { g_tc_tmp_types2.push(rp); }
                    ri += 1;
                }
            }
            return;
        }
    }
    var vi = vis_base;
    while vi < g_tc_tmp_vis.len {
        if g_tc_tmp_vis[vi] == tid { return; }
        vi += 1;
    }
    g_tc_tmp_vis.push(tid);
    if t.kind == TY_REF {
        if !tc_is_rel_ref(tid) && t.sub != NO_ID {
            let p = tc_load_type(t.sub);
            var seen = false;
            var oi = out_base;
            while oi < g_tc_tmp_types2.len {
                if tc_type_eq(g_tc_tmp_types2[oi], p) { seen = true; break; }
                oi += 1;
            }
            if !seen { g_tc_tmp_types2.push(p); }
        }
    } else if t.kind == TY_SLICE {
        if t.sub != NO_ID {
            var seen = false;
            var oi = out_base;
            while oi < g_tc_tmp_types2.len {
                if tc_type_eq(g_tc_tmp_types2[oi], t.sub) { seen = true; break; }
                oi += 1;
            }
            if !seen { g_tc_tmp_types2.push(t.sub); }
        }
    } else if t.kind == TY_ARRAY {
        tc_collect_ref_pointees(t.sub, out_base, vis_base);
    } else if t.kind == TY_STRUCT {
        let si = tc_get_struct_inst(tid);
        if si != NO_ID && !tc_stopped() {
            let inst = g_tc_sinsts[si as i64];
            var i: u32 = 0;
            while i < inst.ftypes_len {
                let ft = g_tc_type_ids[(inst.ftypes_off + i) as i64];
                if ft != NO_ID { tc_collect_ref_pointees(ft, out_base, vis_base); }
                i += 1;
            }
        }
    } else if t.kind == TY_ENUM {
        let ei = tc_get_enum_inst(tid);
        if ei != NO_ID && !tc_stopped() {
            let inst = g_tc_einsts[ei as i64];
            var evi: u32 = 0;
            while evi < inst.vft_len {
                let run = g_tc_vruns[(inst.vft_off + evi) as i64];
                var fi: u32 = 0;
                while fi < run.fields_len {
                    let ft = g_tc_type_ids[(run.ftypes_off + fi) as i64];
                    if ft != NO_ID { tc_collect_ref_pointees(ft, out_base, vis_base); }
                    fi += 1;
                }
                evi += 1;
            }
        }
    } else if t.kind == TY_VARIANT {
        let ei = tc_get_enum_inst(t.sub);
        if ei != NO_ID && !tc_stopped() {
            let run = g_tc_vruns[(g_tc_einsts[ei as i64].vft_off + t.variant_idx) as i64];
            var fi: u32 = 0;
            while fi < run.fields_len {
                let ft = g_tc_type_ids[(run.ftypes_off + fi) as i64];
                if ft != NO_ID { tc_collect_ref_pointees(ft, out_base, vis_base); }
                fi += 1;
            }
        }
    }
    g_tc_tmp_vis.pop();
}

fn tc_reaches_through_refs(tid: u32, of_ty: u32) -> bool {
    if tid == NO_ID || of_ty == NO_ID || tc_stopped() { return false; }
    let ctid = tc_canon_type(tid);
    let cofid = tc_canon_type(of_ty);
    let key = tc_pair_key(2, ctid, cofid);
    let hit = tc_pair_get(key);
    if hit >= 0 { return hit != 0; }
    let out_base = g_tc_tmp_types2.len;
    let vis_base = g_tc_tmp_vis.len;
    tc_collect_ref_pointees(ctid, out_base, vis_base);
    var cur = out_base;
    var found = false;
    while cur < g_tc_tmp_types2.len {
        let p = g_tc_tmp_types2[cur];
        if tc_can_contain(p, cofid) {
            found = true;
            break;
        }
        tc_collect_ref_pointees(p, out_base, vis_base);
        cur += 1;
    }
    if g_tc_tmp_types2.len > out_base { g_tc_tmp_types2.pop_n(g_tc_tmp_types2.len - out_base); }
    if g_tc_tmp_vis.len > vis_base { g_tc_tmp_vis.pop_n(g_tc_tmp_vis.len - vis_base); }
    if g_tc_typesbuild == 0 && tc_stable_ready(ctid) && tc_stable_ready(cofid) {
        tc_pair_put(key, found);
    }
    return found;
}

fn tc_reached_through_refs_list(tid: u32, out_base: i64) {
    if tid == NO_ID || tc_stopped() { return; }
    let vis_base = g_tc_tmp_vis.len;
    tc_collect_ref_pointees(tid, out_base, vis_base);
    var cur = out_base;
    while cur < g_tc_tmp_types2.len {
        let p = g_tc_tmp_types2[cur];
        tc_collect_ref_pointees(p, out_base, vis_base);
        cur += 1;
    }
    if g_tc_tmp_vis.len > vis_base { g_tc_tmp_vis.pop_n(g_tc_tmp_vis.len - vis_base); }
}

fn tc_bound_reach(r: u32, out_base: i64) {
    if r == ROOT_STATIC || r == NO_ID || r >= g_tc_vars.len { return; }
    let vd = g_tc_vars[r as i64];
    if vd.type_id != NO_ID {
        tc_reached_through_refs_list(vd.type_id, out_base);
    } else {
        var i: u32 = 0;
        while i < vd.creach_len {
            g_tc_tmp_types2.push(g_tc_type_ids[(vd.creach_off + i) as i64]);
            i += 1;
        }
    }
}

fn tc_bound_reaches_grow_shrink(r: u32, of_ty: u32, byteview: bool) -> bool {
    let base = g_tc_tmp_types2.len;
    tc_bound_reach(r, base);
    var ok = false;
    var i = base;
    while i < g_tc_tmp_types2.len {
        let t = g_tc_tmp_types2[i];
        if of_ty != NO_ID {
            let vbase = g_tc_tmp_vis.len;
            let hit = tc_grow_shrink_contains_walk(t, of_ty, vbase);
            if g_tc_tmp_vis.len > vbase { g_tc_tmp_vis.pop_n(g_tc_tmp_vis.len - vbase); }
            if hit { ok = true; break; }
        }
        if byteview && tc_contains_grow_shrink(t) && tc_viewable(t) {
            ok = true;
            break;
        }
        i += 1;
    }
    if g_tc_tmp_types2.len > base { g_tc_tmp_types2.pop_n(g_tc_tmp_types2.len - base); }
    return ok;
}

fn tc_cand_consider(v: u32, of_ty: u32, rd: i32, slots: bool, out: TcRoots&) {
    if v == NO_ID || v >= g_tc_vars.len { return; }
    let vd = g_tc_vars[v as i64];
    if vd.type_id == NO_ID { return; }
    let vt = g_ast_types[vd.type_id as i64];
    let is_param = (vd.flags & VF_ISPARAM) != 0;
    let ref_known = (vd.flags & VF_REFROOTKNOWN) != 0;
    if tc_is_ref_or_slice(vd.type_id) {
        if !ref_known { return; }
        if slots && vt.kind == TY_SLICE && ((vd.flags & (VF_SLOTREF | VF_ISGLOBAL)) != 0) &&
           vd.depth <= rd && tc_can_contain(vd.type_id, of_ty) {
            let _ = tc_roots_add_alt(out, TcRootAlt { root: v, from: NO_ID, flags: RAF_EXACT });
        }
        let pt = if vt.kind == TY_REF { tc_load_type(vt.sub) } else { vt.sub };
        if pt == NO_ID { return; }
        if tc_can_contain(pt, of_ty) {
            var ai: i64 = 0;
            while ai < vd.ref_prov.roots.len {
                let a = tc_roots_get(vd.ref_prov.roots, ai);
                if tc_root_depth(a.root) <= rd {
                    let _ = tc_roots_add_alt(out, TcRootAlt {
                        root:  a.root,
                        from:  a.from,
                        flags: a.flags & RAF_EXACT,
                    });
                }
                ai += 1;
            }
        }
        if is_param && tc_reaches_through_refs(pt, of_ty) {
            var ai: i64 = 0;
            while ai < vd.ref_prov.roots.len {
                let a = tc_roots_get(vd.ref_prov.roots, ai);
                if tc_root_depth(a.root) <= rd {
                    let _ = tc_roots_add_alt(out, TcRootAlt { root: a.root, from: NO_ID, flags: 0 });
                }
                ai += 1;
            }
        }
    } else {
        if vd.depth <= rd && tc_can_contain(vd.type_id, of_ty) {
            let _ = tc_roots_add_alt(out, TcRootAlt { root: v, from: NO_ID, flags: RAF_EXACT });
        }
        if is_param && vd.contents.len > 0 && tc_reaches_through_refs(vd.type_id, of_ty) {
            var ai: i64 = 0;
            while ai < vd.contents.len {
                let a = tc_roots_get(vd.contents, ai);
                if tc_root_depth(a.root) <= rd {
                    let _ = tc_roots_add_alt(out, TcRootAlt { root: a.root, from: NO_ID, flags: 0 });
                }
                ai += 1;
            }
        }
    }
}

fn tc_rcand_ensure_globs() {
    if g_tc_rcand_built_n == g_tc_glob_vids.len && g_tc_rcand_built_v == g_tc_glob_ver { return; }
    g_tc_rcand_built_n = g_tc_glob_vids.len;
    g_tc_rcand_built_v = g_tc_glob_ver;
    g_tc_glob_static.clear();
    g_tc_glob_dyn.clear();
    g_tc_rcand_keys.clear();
    g_tc_rcand_vals.clear();
    g_tc_rcand_cnt = 0;
    var gi: i64 = 0;
    while gi < g_tc_glob_vids.len {
        let gvid = g_tc_glob_vids[gi];
        if gvid != NO_ID && gvid < g_tc_vars.len {
            let gvd = g_tc_vars[gvid as i64];
            var is_stat = gvd.type_id != NO_ID && !tc_is_pending_array(gvd.type_id) && !tc_is_ref_or_slice(gvd.type_id);
            if is_stat && gvd.comps_len > 0 {
                var ci: u32 = 0;
                while ci < gvd.comps_len {
                    let cv = g_tc_var_ids[(gvd.comps_off + ci) as i64];
                    if cv == NO_ID || cv >= g_tc_vars.len { is_stat = false; break; }
                    let cty = g_tc_vars[cv as i64].type_id;
                    if cty == NO_ID || tc_is_pending_array(cty) || tc_is_ref_or_slice(cty) { is_stat = false; break; }
                    ci += 1;
                }
            }
            if is_stat {
                g_tc_glob_static.push(gvid);
                var ci: u32 = 0;
                while ci < gvd.comps_len {
                    g_tc_glob_static.push(g_tc_var_ids[(gvd.comps_off + ci) as i64]);
                    ci += 1;
                }
            } else {
                g_tc_glob_dyn.push(gvid);
            }
        }
        gi += 1;
    }
}

fn tc_rcand_static_globs(of_ty: u32) -> TcRoots {
    let can_cache = of_ty != NO_ID && g_tc_typesbuild == 0 && tc_stable_ready(of_ty);
    if can_cache && g_tc_rcand_keys.len > 0 {
        let k = of_ty + 1;
        let mask = (g_tc_rcand_keys.len - 1) as u64;
        var sl = (((((of_ty as u64) * 0x9E3779B97F4A7C15) >> 32) & mask)) as i64;
        while true {
            let ek = g_tc_rcand_keys[sl];
            if ek == 0 { break; }
            if ek == k { return g_tc_rcand_vals[sl]; }
            sl = (((sl + 1) as u64) & mask) as i64;
        }
    }
    let base = g_tc_roots_tmp_buf.len;
    var i: i64 = 0;
    while i < g_tc_glob_static.len {
        let v = g_tc_glob_static[i];
        let vty = g_tc_vars[v as i64].type_id;
        if tc_can_contain(vty, of_ty) {
            g_tc_roots_tmp_buf.push(TcRootAlt { root: v, from: NO_ID, flags: RAF_EXACT });
        }
        i += 1;
    }
    let res = tc_roots_from_buf(g_tc_roots_tmp_buf[base..g_tc_roots_tmp_buf.len], false);
    if g_tc_roots_tmp_buf.len > base { g_tc_roots_tmp_buf.pop_n(g_tc_roots_tmp_buf.len - base); }
    if can_cache {
        if g_tc_rcand_keys.len == 0 || (g_tc_rcand_cnt + 1) * 2 >= g_tc_rcand_keys.len {
            let old_n = g_tc_rcand_keys.len;
            let new_n = if old_n == 0 { 256 } else { old_n * 2 };
            var nkeys: u32[>..<]     = [];
            var nvals: TcRoots[>..<] = [];
            var zi:    i64           = 0;
            while zi < new_n { nkeys.push(0); nvals.push(TcRoots {}); zi += 1; }
            let nmask = (new_n - 1) as u64;
            zi = 0;
            while zi < old_n {
                let ek = g_tc_rcand_keys[zi];
                if ek != 0 {
                    var sl = ((((((ek - 1) as u64) * 0x9E3779B97F4A7C15) >> 32) & nmask)) as i64;
                    while nkeys[sl] != 0 { sl = (((sl + 1) as u64) & nmask) as i64; }
                    nkeys[sl] = ek;
                    nvals[sl] = g_tc_rcand_vals[zi];
                }
                zi += 1;
            }
            g_tc_rcand_keys.clear(); g_tc_rcand_keys.append(nkeys[..]);
            g_tc_rcand_vals.clear(); g_tc_rcand_vals.append(nvals[..]);
        }
        let k = of_ty + 1;
        let mask = (g_tc_rcand_keys.len - 1) as u64;
        var sl = (((((of_ty as u64) * 0x9E3779B97F4A7C15) >> 32) & mask)) as i64;
        while g_tc_rcand_keys[sl] != 0 {
            if g_tc_rcand_keys[sl] == k { g_tc_rcand_vals[sl] = res; return res; }
            sl = (((sl + 1) as u64) & mask) as i64;
        }
        g_tc_rcand_keys[sl] = k;
        g_tc_rcand_vals[sl] = res;
        g_tc_rcand_cnt += 1;
    }
    return res;
}

fn tc_root_candidates(of_ty: u32, d: i32, globalsonly: bool, writable: bool, slots: bool) -> TcRoots {
    tc_rcand_ensure_globs();
    let static_ok = of_ty != NO_ID && g_ast_types[of_ty as i64].kind == TY_INT &&
                    g_ast_types[of_ty as i64].storage == IS_U8;
    var out = TcRoots {};
    var checked_local_or_dyn = false;
    if !globalsonly && g_tc_frames.len > 0 {
        var fi: i32 = (g_tc_frames.len - 1) as i32;
        while fi >= 0 {
            let fr = g_tc_frames[fi as i64];
            let lim = if fi == (g_tc_frames.len - 1) as i32 {
                g_tc_scope_vars.len as i32
            } else {
                g_tc_frames[(fi + 1) as i64].var_base
            };
            var i = lim - 1;
            while i >= fr.var_base {
                let vid = g_tc_scope_vars[i as i64];
                if (g_tc_vars[vid as i64].flags & VF_ISGLOBAL) == 0 {
                    tc_cand_consider(vid, of_ty, d, slots, out);
                    let clen = g_tc_vars[vid as i64].comps_len;
                    let coff = g_tc_vars[vid as i64].comps_off;
                    var ci: u32 = 0;
                    while ci < clen {
                        tc_cand_consider(g_tc_var_ids[(coff + ci) as i64], of_ty, d, slots, out);
                        ci += 1;
                    }
                }
                i -= 1;
            }
            fi = if fr.isdefault { fi - 1 } else { fr.lex_frame };
        }
        checked_local_or_dyn = out.len > 0;
    }
    var unchecked = false;
    var di: i64 = 0;
    while di < g_tc_glob_dyn.len {
        let gvid = g_tc_glob_dyn[di];
        if gvid != NO_ID && gvid < g_tc_vars.len {
            let gvd = g_tc_vars[gvid as i64];
            tc_cand_consider(gvid, of_ty, 0, slots, out);
            var ci: u32 = 0;
            while ci < gvd.comps_len {
                tc_cand_consider(g_tc_var_ids[(gvd.comps_off + ci) as i64], of_ty, 0, slots, out);
                ci += 1;
            }
            if gvd.type_id == NO_ID {
                unchecked = true;
            }
            checked_local_or_dyn = true;
        }
        di += 1;
    }
    // Merge cached static value globals (zero-copy fast path when no locals/dyn matched!)
    let sglobs = tc_rcand_static_globs(of_ty);
    if out.len == 0 && !out.unknown {
        out = sglobs;
    } else if sglobs.len > 0 {
        let _ = tc_roots_add(out, sglobs);
    }
    var has_static = static_ok;
    var had_static_entry = false;
    if checked_local_or_dyn {
        var oi: i64 = 0;
        while oi < out.len {
            if tc_roots_get(out, oi).root == ROOT_STATIC {
                has_static = true;
                had_static_entry = true;
                break;
            }
            oi += 1;
        }
    }
    if !had_static_entry {
        if writable && out.len > 0 { has_static = false; }
        if has_static {
            let _ = tc_roots_add_alt(out, TcRootAlt { root: ROOT_STATIC, from: NO_ID, flags: RAF_EXACT });
        }
        if unchecked && tc_cur_spec() != NO_ID {
            let _ = tc_roots_add_alt(out, TcRootAlt { root: ROOT_STATIC, from: NO_ID, flags: 0 });
        }
        return out;
    }
    // Strip ROOT_STATIC in O(N) via single contiguous pool write when it was already in `out`
    let base = g_tc_roots_tmp_buf.len;
    var oi: i64 = 0;
    while oi < out.len {
        let a = tc_roots_get(out, oi);
        if a.root != ROOT_STATIC { g_tc_roots_tmp_buf.push(a); }
        oi += 1;
    }
    let non_static_cnt = g_tc_roots_tmp_buf.len - base;
    if writable && non_static_cnt > 0 { has_static = false; }
    if has_static {
        g_tc_roots_tmp_buf.push(TcRootAlt { root: ROOT_STATIC, from: NO_ID, flags: if unchecked && tc_cur_spec() != NO_ID { 0 } else { RAF_EXACT } });
    } else if unchecked && tc_cur_spec() != NO_ID {
        g_tc_roots_tmp_buf.push(TcRootAlt { root: ROOT_STATIC, from: NO_ID, flags: 0 });
    }
    let filtered = tc_roots_from_buf(g_tc_roots_tmp_buf[base..g_tc_roots_tmp_buf.len], out.unknown);
    if g_tc_roots_tmp_buf.len > base { g_tc_roots_tmp_buf.pop_n(g_tc_roots_tmp_buf.len - base); }
    return filtered;
}

struct TcShrinkTarget {
    root:     u32  = NO_ID,
    bound:    bool = false,
    viaclass: bool = false,
}

var g_sh_targets: TcShrinkTarget[>..<] = [];

recursive fn tc_may_same_type(a: u32, b: u32) -> bool {
    if a == NO_ID || b == NO_ID { return false; }
    let at = g_ast_types[a as i64];
    let bt = g_ast_types[b as i64];
    let a_adt = at.kind == TY_ENUM || at.kind == TY_VARIANT;
    let b_adt = bt.kind == TY_ENUM || bt.kind == TY_VARIANT;
    if a_adt || b_adt {
        if !a_adt || !b_adt { return false; }
        if at.kind == TY_ENUM && bt.kind == TY_ENUM { return at.sub == bt.sub; }
        return true;
    }
    if at.kind != bt.kind { return false; }
    if at.kind == TY_STRUCT { return at.sub == bt.sub; }
    if at.kind == TY_INT {
        return at.storage == bt.storage || at.storage == IS_VARINT || bt.storage == IS_VARINT;
    }
    if at.kind == TY_FLT { return at.storage == bt.storage; }
    if at.kind == TY_ARRAY {
        return at.akind == bt.akind && tc_may_same_type(at.sub, bt.sub);
    }
    return true;
}

recursive fn tc_may_hold_value_of_walk(tid: u32, of_ty: u32, vis_base: i64) -> bool {
    if tid == NO_ID || of_ty == NO_ID || tc_stopped() { return false; }
    if tc_may_same_type(tid, of_ty) { return true; }
    let t = g_ast_types[tid as i64];
    if t.kind == TY_ARRAY { return tc_may_hold_value_of_walk(t.sub, of_ty, vis_base); }
    if t.kind != TY_STRUCT && t.kind != TY_ENUM && t.kind != TY_VARIANT { return false; }
    var vi = vis_base;
    while vi < g_tc_tmp_vis.len {
        if g_tc_tmp_vis[vi] == tid { return false; }
        vi += 1;
    }
    g_tc_tmp_vis.push(tid);
    var res = false;
    if t.kind == TY_STRUCT {
        let si = tc_get_struct_inst(tid);
        if si != NO_ID && !tc_stopped() {
            let inst = g_tc_sinsts[si as i64];
            var i: u32 = 0;
            while i < inst.ftypes_len {
                let ft = g_tc_type_ids[(inst.ftypes_off + i) as i64];
                if ft != NO_ID && tc_may_hold_value_of_walk(ft, of_ty, vis_base) { res = true; break; }
                i += 1;
            }
        }
    } else if t.kind == TY_ENUM {
        let ei = tc_get_enum_inst(tid);
        if ei != NO_ID && !tc_stopped() {
            let inst = g_tc_einsts[ei as i64];
            var evi: u32 = 0;
            while evi < inst.vft_len && !res {
                let run = g_tc_vruns[(inst.vft_off + evi) as i64];
                var fi: u32 = 0;
                while fi < run.fields_len {
                    let ft = g_tc_type_ids[(run.ftypes_off + fi) as i64];
                    if ft != NO_ID && tc_may_hold_value_of_walk(ft, of_ty, vis_base) { res = true; break; }
                    fi += 1;
                }
                evi += 1;
            }
        }
    } else if t.kind == TY_VARIANT {
        let ei = tc_get_enum_inst(t.sub);
        if ei != NO_ID && !tc_stopped() {
            let run = g_tc_vruns[(g_tc_einsts[ei as i64].vft_off + t.variant_idx) as i64];
            var fi: u32 = 0;
            while fi < run.fields_len {
                let ft = g_tc_type_ids[(run.ftypes_off + fi) as i64];
                if ft != NO_ID && tc_may_hold_value_of_walk(ft, of_ty, vis_base) { res = true; break; }
                fi += 1;
            }
        }
    }
    g_tc_tmp_vis.pop();
    return res;
}

fn tc_may_hold_value_of(tid: u32, of_ty: u32) -> bool {
    let vbase = g_tc_tmp_vis.len;
    let ok = tc_may_hold_value_of_walk(tid, of_ty, vbase);
    if g_tc_tmp_vis.len > vbase { g_tc_tmp_vis.pop_n(g_tc_tmp_vis.len - vbase); }
    return ok;
}

fn tc_add_shrink_target(base: i64, r: u32, bound: bool, viaclass: bool) {
    var i = base;
    while i < g_sh_targets.len {
        if g_sh_targets[i].root == r {
            g_sh_targets[i].bound = g_sh_targets[i].bound && bound;
            g_sh_targets[i].viaclass = g_sh_targets[i].viaclass && viaclass;
            return;
        }
        i += 1;
    }
    g_sh_targets.push(TcShrinkTarget { root: r, bound: bound, viaclass: viaclass });
}

fn tc_collect_shrink_targets(base: i64, roots: TcRoots, arr_ty: u32, slots: bool, classbound: bool) {
    let own = if classbound { tc_cur_spec() } else { NO_ID };
    var ai: i64 = 0;
    while ai < roots.len {
        let a = tc_roots_get(roots, ai);
        let root = a.root;
        if (a.flags & RAF_EXACT) != 0 {
            if root != ROOT_STATIC && root != NO_ID {
                tc_add_shrink_target(base, root, false, false);
            }
            ai += 1;
            continue;
        }
        var behind = false;
        if own != NO_ID && tc_is_class_root(root) && (a.from == NO_ID || a.from == root) {
            let osp = g_tc_specs[own as i64];
            var ci: u32 = 0;
            while ci < osp.classroots_len {
                if g_tc_var_ids[(osp.classroots_off + ci) as i64] == root { behind = true; break; }
                ci += 1;
            }
        }
        let cands = if arr_ty != NO_ID {
            tc_root_candidates(arr_ty, tc_root_depth(root), false, true, slots)
        } else {
            TcRoots {}
        };
        if root != ROOT_STATIC && root != NO_ID {
            var isbound = false;
            if !tc_is_temp(root) {
                isbound = true;
                var ci: i64 = 0;
                while ci < cands.len {
                    let ca = tc_roots_get(cands, ci);
                    if ca.root == root && (ca.flags & RAF_EXACT) != 0 { isbound = false; break; }
                    ci += 1;
                }
            }
            tc_add_shrink_target(base, root, isbound, false);
        }
        var ci: i64 = 0;
        while ci < cands.len {
            let ca = tc_roots_get(cands, ci);
            if ca.root != ROOT_STATIC && ca.root != NO_ID && ca.root != root {
                tc_add_shrink_target(base, ca.root, (ca.flags & RAF_EXACT) == 0, behind);
            }
            ci += 1;
        }
        ai += 1;
    }
}

// ============================================================================
// Read-Back Root Derivation (`ReadBackRoot`, `src/typecheck_types.h:1609`)
// ============================================================================

fn tc_contents_read_back(croot: u32, of_ty: u32, out: TcRoots&) -> bool {
    if croot == ROOT_STATIC || croot == NO_ID || croot >= g_tc_vars.len { return false; }
    let vd = g_tc_vars[croot as i64];
    if vd.type_id == NO_ID || (tc_is_ref_or_slice(vd.type_id) && vd.comp_owner == NO_ID) {
        return false;
    }
    if vd.contents.unknown {
        out.unknown = true;
        return true;
    }
    if vd.contents.len == 0 { return false; }
    let base = g_tc_roots_tmp_buf.len;
    var known = false;
    let n = vd.contents.len as i64;
    var i: i64 = 0;
    while i < n {
        let a = tc_roots_get(vd.contents, i);
        let a_exact = (a.flags & RAF_EXACT) != 0;
        let a_cread = (a.flags & RAF_CLASSREAD) != 0;
        if a_cread {
            g_tc_roots_tmp_buf.push(TcRootAlt { root: a.root, from: croot, flags: RAF_CLASSREAD });
            known = true;
        } else if a.root == ROOT_STATIC {
            g_tc_roots_tmp_buf.push(TcRootAlt { root: ROOT_STATIC, from: NO_ID, flags: a.flags & RAF_EXACT });
            known = true;
        } else if a_exact {
            let rty = if a.root < g_tc_vars.len { g_tc_vars[a.root as i64].type_id } else { NO_ID };
            if of_ty == NO_ID || rty == NO_ID || tc_can_contain(tc_load_type(rty), of_ty) {
                g_tc_roots_tmp_buf.push(TcRootAlt { root: a.root, from: croot, flags: RAF_EXACT });
            }
            known = true;
        } else if tc_is_class_root(a.root) ||
                  (a.root < g_tc_vars.len && tc_task_input_lifetime(a.root, g_tc_vars[a.root as i64].owner_spec)) {
            g_tc_roots_tmp_buf.push(TcRootAlt { root: a.root, from: croot, flags: 0 });
            known = true;
        } else {
            if g_tc_roots_tmp_buf.len > base { g_tc_roots_tmp_buf.pop_n(g_tc_roots_tmp_buf.len - base); }
            return false;
        }
        i += 1;
    }
    if !known {
        if g_tc_roots_tmp_buf.len > base { g_tc_roots_tmp_buf.pop_n(g_tc_roots_tmp_buf.len - base); }
        return false;
    }
    let r = tc_roots_from_buf(g_tc_roots_tmp_buf[base..g_tc_roots_tmp_buf.len], false);
    if g_tc_roots_tmp_buf.len > base { g_tc_roots_tmp_buf.pop_n(g_tc_roots_tmp_buf.len - base); }
    let _ = tc_roots_add(out, r);
    return true;
}

fn tc_read_back_root(rt: u32, container: TcRoots, byteview: bool,
                     has_temp_holds: bool, temp_holds: TcRoots,
                     slotread: bool) -> TcRoots {
    var out = TcRoots {};
    if container.unknown {
        out.unknown = true;
        return out;
    }
    let relative = tc_is_rel_ref(rt);
    if has_temp_holds && !relative {
        var ti: i64 = 0;
        while ti < container.len {
            if tc_is_temp(tc_roots_get(container, ti).root) {
                return temp_holds;
            }
            ti += 1;
        }
    }
    if relative && rt != NO_ID {
        let t = g_ast_types[rt as i64];
        if t.name.len > 0 && t.detail_id < g_tc_ty_pool.len {
            let pv = tc_resolve_pool_var(rt);
            if pv != NO_ID {
                tc_roots_set(out, pv, true, NO_ID, false);
                return out;
            }
        }
    }
    let of_ty = if rt != NO_ID && tc_is_ref_or_slice(rt) {
        if g_ast_types[rt as i64].kind == TY_REF { tc_load_type(g_ast_types[rt as i64].sub) } else { g_ast_types[rt as i64].sub }
    } else {
        NO_ID
    };
    let rt_wr = rt != NO_ID && (g_ast_types[rt as i64].flags & TYF_CONST) == 0;
    let rt_is_ref = rt != NO_ID && g_ast_types[rt as i64].kind == TY_REF;
    var eff_bv = byteview;
    if !eff_bv && slotread && !relative && of_ty != NO_ID {
        let is_u8 = g_ast_types[of_ty as i64].kind == TY_INT && g_ast_types[of_ty as i64].storage == IS_U8;
        var bi: i64 = 0;
        while bi < container.len {
            let br = tc_roots_get(container, bi).root;
            if br != ROOT_STATIC && br != NO_ID && br < g_tc_vars.len {
                let bvd = g_tc_vars[br as i64];
                if (bvd.flags & VF_CONTENTBYTEVIEW) != 0 ||
                   (bvd.held_holder != NO_ID && bvd.held_holder < g_tc_vars.len &&
                    (g_tc_vars[bvd.held_holder as i64].flags & VF_CONTENTBYTEVIEW) != 0) ||
                   ((bvd.flags & VF_ISGLOBAL) != 0 && !rt_wr && is_u8) {
                    eff_bv = true;
                    break;
                }
            }
            bi += 1;
        }
    }
    let cur_sp = tc_cur_spec();
    let n = container.len as i64;
    var i: i64 = 0;
    while i < n {
        let c = tc_roots_get(container, i);
        let croot = c.root;
        let c_exact = (c.flags & RAF_EXACT) != 0;
        let from = if c_exact && croot != ROOT_STATIC { croot } else { NO_ID };
        let cread = from != NO_ID && tc_is_class_root(croot);
        let is_glob = croot != ROOT_STATIC && croot < g_tc_vars.len &&
                      (g_tc_vars[croot as i64].flags & VF_ISGLOBAL) != 0;
        if croot != ROOT_STATIC && croot < g_tc_vars.len && !is_glob &&
           g_tc_vars[croot as i64].contents.unknown {
            out.unknown = true;
            i += 1;
            continue;
        }
        if relative {
            let fl: u8 = (c.flags & (RAF_EXACT | RAF_PROJECTED));
            let _ = tc_roots_add_alt(out, TcRootAlt { root: croot, from: NO_ID, flags: fl });
            i += 1;
            continue;
        }
        if eff_bv {
            if from != NO_ID && !is_glob && g_tc_vars[croot as i64].contents.len > 0 {
                let cn = g_tc_vars[croot as i64].contents.len as i64;
                var ci: i64 = 0;
                while ci < cn {
                    let ca = tc_roots_get(g_tc_vars[croot as i64].contents, ci);
                    let _ = tc_roots_add_alt(out, TcRootAlt { root: ca.root, from: from, flags: 0 });
                    ci += 1;
                }
            } else {
                let fl: u8 = if cread { RAF_CLASSREAD } else { 0 };
                let _ = tc_roots_add_alt(out, TcRootAlt { root: croot, from: from, flags: fl });
            }
            i += 1;
            continue;
        }
        if of_ty == NO_ID || croot == ROOT_STATIC || tc_is_temp(croot) {
            let _ = tc_roots_add_alt(out, TcRootAlt { root: croot, from: NO_ID, flags: 0 });
            i += 1;
            continue;
        }
        let cvd = g_tc_vars[croot as i64];
        if c_exact && cvd.held_holder != NO_ID {
            tc_note_env_read(cvd.held_holder);
            if tc_contents_read_back(cvd.held_holder, of_ty, out) {
                i += 1;
                continue;
            }
        }
        if !is_glob && (!c_exact || cvd.owner_spec != cur_sp) {
            if c_exact && cvd.type_id != NO_ID && !tc_is_temp(croot) && cvd.owner_spec != NO_ID &&
               tc_is_outer_local(croot) && tc_contents_read_back(croot, of_ty, out) {
                i += 1;
                continue;
            }
            var fl: u8 = if cread { RAF_CLASSREAD } else { 0 };
            if slotread { fl = fl | RAF_SLOTREAD; }
            let _ = tc_roots_add_alt(out, TcRootAlt { root: croot, from: from, flags: fl });
            i += 1;
            continue;
        }
        if !is_glob && tc_contents_read_back(croot, of_ty, out) {
            i += 1;
            continue;
        }
        // Global or untracked local container: enumerate candidates at croot's depth or shallower (§9.5).
        let cands = tc_root_candidates(of_ty, tc_root_depth(croot), is_glob, rt_wr, rt_is_ref);
        var added_any = false;
        var ci: i64 = 0;
        while ci < cands.len {
            let ca = tc_roots_get(cands, ci);
            if slotread && (ca.flags & RAF_EXACT) != 0 && tc_grow_shrink_can_hold(ca.root, of_ty) {
                ci += 1;
                continue;
            }
            var fl: u8 = ca.flags & RAF_EXACT;
            if slotread { fl = fl | RAF_SLOTREAD; }
            let _ = tc_roots_add_alt(out, TcRootAlt { root: ca.root, from: from, flags: fl });
            added_any = true;
            ci += 1;
        }
        if !added_any {
            var fl: u8 = if cread { RAF_CLASSREAD } else { 0 };
            let _ = tc_roots_add_alt(out, TcRootAlt { root: croot, from: from, flags: fl });
        }
        i += 1;
    }
    if slotread && !relative && rt != NO_ID && tc_slot_readable(rt) {
        tc_roots_mark_slotread(out);
    }
    return out;
}

// ============================================================================
// Grow-Shrink Never-Stored Safety (§5.2, `src/typecheck_flow.h:128-202`)
// ============================================================================

fn tc_bound_anywhere(vid: u32) -> bool {
    if vid == NO_ID || vid == ROOT_STATIC || vid >= g_tc_vars.len { return false; }
    let vd = g_tc_vars[vid as i64];
    return (vd.flags & VF_ISGLOBAL) != 0 && (vd.flags & VF_ISVAR) != 0 &&
           vd.type_id != NO_ID && tc_is_ref_or_slice(vd.type_id) &&
           !tc_is_self_rel_ref(vd.type_id);
}

fn tc_global_var_read(vid: u32) -> TcProv {
    let vd = g_tc_vars[vid as i64];
    let t = vd.type_id;
    var p = vd.ref_prov;
    var self_r = TcRoots {};
    tc_roots_set(self_r, vid, true, NO_ID, false);
    let sr = tc_slot_readable(t);
    p.roots = tc_read_back_root(t, self_r, (p.flags & PRVF_BYTEVIEW) != 0, false, TcRoots {}, sr);
    if sr { tc_roots_mark_slotread(p.roots); }
    return p;
}

fn tc_ref_roots_of(vid: u32) -> TcRoots {
    if vid == NO_ID || vid == ROOT_STATIC || vid >= g_tc_vars.len { return TcRoots {}; }
    let vd = g_tc_vars[vid as i64];
    let rfi = tc_real_frame_idx();
    let cur_spec = if rfi >= 0 { g_tc_frames[rfi].spec_id } else { NO_ID };
    if tc_bound_anywhere(vid) && cur_spec != NO_ID { return tc_global_var_read(vid).roots; }
    if (vd.flags & VF_REFROOTKNOWN) != 0 { return vd.ref_prov.roots; }
    var r = TcRoots {};
    tc_roots_set(r, tc_temp_root(), false, NO_ID, false);
    return r;
}

fn tc_ref_prov_of(vid: u32) -> TcProv {
    if vid == NO_ID || vid == ROOT_STATIC || vid >= g_tc_vars.len { return TcProv {}; }
    let vd = g_tc_vars[vid as i64];
    let rfi = tc_real_frame_idx();
    let cur_spec = if rfi >= 0 { g_tc_frames[rfi].spec_id } else { NO_ID };
    if tc_bound_anywhere(vid) && cur_spec != NO_ID { return tc_global_var_read(vid); }
    var p = vd.ref_prov;
    if (vd.flags & VF_REFROOTKNOWN) == 0 {
        let is_opt = vd.type_id != NO_ID && g_ast_types[vd.type_id as i64].kind == TY_REF &&
                     (g_ast_types[vd.type_id as i64].flags & TYF_OPTIONAL) != 0;
        let seen = (vd.flags & VF_ISGLOBAL) == 0 || (vd.flags & VF_ISVAR) == 0 ||
                   vd.owner_spec == cur_spec;
        if is_opt && seen { return p; }
        tc_roots_set(p.roots, tc_temp_root(), false, NO_ID, false);
    }
    if (vd.flags & VF_ISGLOBAL) != 0 && vd.type_id != NO_ID && tc_slot_readable(vd.type_id) {
        tc_roots_mark_slotread(p.roots);
    }
    if (vd.flags & VF_REFROOTKNOWN) == 0 && vd.type_id != NO_ID &&
       g_ast_types[vd.type_id as i64].kind == TY_REF &&
       (g_ast_types[vd.type_id as i64].flags & TYF_OPTIONAL) != 0 {
        let vt = g_ast_types[vd.type_id as i64];
        let cands = tc_root_candidates(tc_load_type(vt.sub), vd.depth, false,
                                       (vt.flags & TYF_CONST) == 0, true);
        var has_real = false;
        var ci: i64 = 0;
        while ci < cands.len {
            if tc_roots_get(cands, ci).root != ROOT_STATIC { has_real = true; break; }
            ci += 1;
        }
        if has_real { p.roots = cands; }
    }
    return p;
}

fn tc_slot_view(p: TcProv, slice_ty: u32) -> TcProv {
    var out = p;
    tc_roots_clear(out.roots);
    if slice_ty != NO_ID && (g_ast_types[slice_ty as i64].flags & TYF_CONST) != 0 {
        out.flags = out.flags & (~PRVF_WRITABLE);
    }
    let n = p.roots.len as i64;
    var i: i64 = 0;
    while i < n {
        let a = tc_roots_get(p.roots, i);
        let r = a.root;
        if r == ROOT_STATIC || r == NO_ID || r >= g_tc_vars.len || (a.flags & RAF_EXACT) == 0 {
            let _ = tc_roots_add_alt(out.roots, TcRootAlt { root: r, from: NO_ID, flags: a.flags & RAF_EXACT });
            i += 1;
            continue;
        }
        let rvd = g_tc_vars[r as i64];
        if rvd.type_id == NO_ID && rvd.held_slice != NO_ID && rvd.held_slice < g_tc_vars.len {
            tc_note_env_read(rvd.held_slice);
            let h = g_tc_vars[rvd.held_slice as i64];
            let _ = tc_roots_add(out.roots, h.ref_prov.roots);
            if (h.ref_prov.flags & PRVF_WRITABLE) == 0 { out.flags = out.flags & (~PRVF_WRITABLE); }
            if (h.ref_prov.flags & PRVF_BYTEVIEW) != 0 { out.flags = out.flags | PRVF_BYTEVIEW; }
            if (h.ref_prov.flags & PRVF_FRESHVIEW) != 0 { out.flags = out.flags | PRVF_FRESHVIEW; }
            i += 1;
            continue;
        }
        if rvd.type_id != NO_ID && tc_is_ref_or_slice(rvd.type_id) {
            let v = tc_ref_prov_of(r);
            let _ = tc_roots_add(out.roots, v.roots);
            if (v.flags & PRVF_WRITABLE) == 0 { out.flags = out.flags & (~PRVF_WRITABLE); }
            if (v.flags & PRVF_BYTEVIEW) != 0 { out.flags = out.flags | PRVF_BYTEVIEW; }
            if (v.flags & PRVF_FRESHVIEW) != 0 { out.flags = out.flags | PRVF_FRESHVIEW; }
            i += 1;
            continue;
        }
        if rvd.type_id == NO_ID {
            let _ = tc_roots_add_alt(out.roots, TcRootAlt { root: r, from: r, flags: RAF_CLASSREAD });
            if (rvd.flags & VF_CONTENTBYTEVIEW) != 0 {
                out.flags = out.flags | PRVF_BYTEVIEW | PRVF_FRESHVIEW;
            }
            i += 1;
            continue;
        }
        var one = TcRoots {};
        tc_roots_set(one, r, true, NO_ID, false);
        let rb = tc_read_back_root(slice_ty, one, (p.flags & PRVF_BYTEVIEW) != 0, false, TcRoots {}, true);
        let _ = tc_roots_add(out.roots, rb);
        i += 1;
    }
    return out;
}

fn tc_into_grow_shrink(p: TcProv, root: u32, tid: u32, holder: bool) -> bool {
    var intogs = (p.flags & PRVF_BYTEVIEW) != 0 && tc_is_grow_shrink_root(root) && tc_may_be_viewed(root);
    if intogs { return true; }
    if holder {
        let obase = g_tc_tmp_types2.len;
        let vbase = g_tc_tmp_vis.len;
        tc_collect_ref_pointees(tid, obase, vbase);
        if g_tc_tmp_vis.len > vbase { g_tc_tmp_vis.pop_n(g_tc_tmp_vis.len - vbase); }
        var i = obase;
        while i < g_tc_tmp_types2.len {
            if tc_grow_shrink_can_hold(root, g_tc_tmp_types2[i]) {
                intogs = true;
                break;
            }
            i += 1;
        }
        if g_tc_tmp_types2.len > obase { g_tc_tmp_types2.pop_n(g_tc_tmp_types2.len - obase); }
        return intogs;
    }
    let pt = tc_pointee_of(tid);
    return tc_grow_shrink_can_hold(root, pt);
}

recursive fn tc_grow_shrink_taint(p: TcProv, tid: u32) -> u32, bool {
    if tid == NO_ID || !tc_is_ref_or_slice(tid) { return NO_ID, false; }
    let pt = tc_pointee_of(tid);
    let fresh = (p.flags & PRVF_FRESHVIEW) != 0;
    let n = p.roots.len as i64;
    var i: i64 = 0;
    while i < n {
        let a = tc_roots_get(p.roots, i);
        if (a.flags & RAF_SLOTREAD) != 0 {
            i += 1;
            continue;
        }
        if tc_into_grow_shrink(p, a.root, tid, false) {
            return a.root, false;
        }
        if (a.flags & RAF_EXACT) == 0 && tc_bound_reaches_grow_shrink(a.root, pt, fresh) {
            return a.root, true;
        }
        i += 1;
    }
    let t = g_ast_types[tid as i64];
    if t.kind == TY_REF && t.sub != NO_ID && g_ast_types[t.sub as i64].kind == TY_SLICE {
        return tc_grow_shrink_taint(tc_slot_view(p, t.sub), t.sub);
    }
    return NO_ID, false;
}

fn tc_stored_into_grow_shrink(v: TcVal, roots: TcRoots, tid: u32, holder: bool) -> u32, bool {
    if holder {
        let n = roots.len as i64;
        var i: i64 = 0;
        while i < n {
            let a = tc_roots_get(roots, i);
            if (a.flags & RAF_SLOTREAD) == 0 && tc_into_grow_shrink(v.prov, a.root, tid, true) {
                return a.root, false;
            }
            i += 1;
        }
        return NO_ID, false;
    }
    var p = v.prov;
    p.roots = roots;
    return tc_grow_shrink_taint(p, tid);
}

fn tc_may_point_wording(roots: TcRoots, gs: u32) -> bool {
    return !(roots.len == 1 && tc_roots_get(roots, 0).root == gs);
}

fn tc_read_back_why(out: u8[>..<]&, r: TcRoots) -> bool {
    let from = tc_roots_from(r);
    if from == NO_ID || from == ROOT_STATIC || from >= g_tc_vars.len { return false; }
    let n = r.len as i64;
    let is_glob = tc_bound_anywhere(from);
    if is_glob {
        out.append(ast_str(g_tc_vars[from as i64].name));
        out.append(" is a global var, which any function may bind, and may point into ");
    } else {
        out.append("it was read out of ");
        out.append(ast_str(g_tc_vars[from as i64].name));
        out.append(" and may point into ");
    }
    var i: i64 = 0;
    while i < n {
        let a = tc_roots_get(r, i);
        if i > 0 { out.append(if i + 1 == n { " or " } else { ", " }); }
        if a.root == ROOT_STATIC || a.root == NO_ID {
            out.append(if (a.flags & RAF_EXACT) != 0 { "static data" } else { "any global" });
        } else if is_glob && a.root == from {
            out.append("any global");
        } else {
            let avd = g_tc_vars[a.root as i64];
            if (a.flags & RAF_EXACT) == 0 && avd.type_id == NO_ID && (avd.flags & VF_ISGLOBAL) == 0 {
                out.append("the caller's storage behind ");
            }
            out.append(ast_str(avd.name));
        }
        i += 1;
    }
    return true;
}

fn tc_target_str_append(out: u8[>..<]&, root: u32, bound: bool) {
    if !bound {
        tc_root_name_append(out, root);
        return;
    }
    if root != NO_ID && root != ROOT_STATIC && root < g_tc_vars.len && g_tc_vars[root as i64].type_id == NO_ID {
        out.append("the caller's storage behind ");
        tc_root_name_append(out, root);
        return;
    }
    out.append("what ");
    tc_root_name_append(out, root);
    out.append("'s references lead to");
}

fn tc_describe_rebind_root(out: u8[>..<]&, r: u32) {
    if r == NO_ID || r == ROOT_STATIC {
        out.append("static data");
        return;
    }
    if tc_is_temp(r) {
        out.append("a temporary");
        return;
    }
    if !tc_is_class_root(r) {
        out.append(ast_str(g_tc_vars[r as i64].name));
        return;
    }
    out.append("the caller's storage behind ");
    out.append(ast_str(g_tc_vars[r as i64].name));
    let u = tc_ultimate_root(r);
    if u != NO_ID && u != ROOT_STATIC && u < g_tc_vars.len &&
       g_tc_vars[u as i64].type_id != NO_ID && (g_tc_vars[u as i64].flags & VF_ISGLOBAL) == 0 {
        out.append(" (");
        out.append(ast_str(g_tc_vars[u as i64].name));
        out.append(")");
    }
}

fn tc_append_reached_through(out: u8[>..<]&, root: u32) {
    if root != NO_ID && root != ROOT_STATIC && root < g_tc_vars.len && g_tc_vars[root as i64].type_id != NO_ID {
        out.append("reached through ");
        out.append(ast_str(g_tc_vars[root as i64].name));
        out.append("'s references");
    } else {
        out.append("reached through the caller's storage behind ");
        tc_root_name_append(out, root);
    }
}

fn tc_error_never_stored(nid: u32, gs: u32, may: bool, reach: bool) {
    g_tc_msg.clear();
    if reach {
        g_tc_msg.append("storing a reference that may point into a grow-shrink array ");
        tc_append_reached_through(g_tc_msg, gs);
    } else if may && (gs == NO_ID || gs == ROOT_STATIC || gs >= g_tc_vars.len ||
                      g_tc_vars[gs as i64].type_id == NO_ID || tc_is_ref_or_slice(g_tc_vars[gs as i64].type_id)) {
        g_tc_msg.append("storing a reference that may point into a grow-shrink array, as ");
        tc_root_name_append(g_tc_msg, gs);
        g_tc_msg.append(" may");
    } else {
        g_tc_msg.append("storing a reference ");
        if may {
            g_tc_msg.append("that may point ");
        }
        g_tc_msg.append("into ");
        tc_root_name_append(g_tc_msg, gs);
        g_tc_msg.append(", which holds a grow-shrink array");
    }
    g_tc_msg.append(": such a reference lives in a variable, is passed down or returned, and is never stored (§5.2)");
    tc_error_node(nid, g_tc_msg[..]);
}

fn tc_check_never_stored(nid: u32, v: TcVal, roots: TcRoots, tid: u32, holder: bool) {
    if tc_stopped() || tid == NO_ID || (v.flags & VALF_ISNULL) != 0 { return; }
    let gs, reach = tc_stored_into_grow_shrink(v, roots, tid, holder);
    if gs != NO_ID {
        tc_error_never_stored(nid, gs, tc_may_point_wording(roots, gs), reach);
    }
}

// ============================================================================
// Destination Stack (`TcDest`)
// ============================================================================

fn tc_dest_push(d: TcDest) {
    g_tc_dests.push(d);
}

fn tc_dest_pop() {
    if g_tc_dests.len > 0 { g_tc_dests.pop(); }
}

fn tc_dest_cur() -> TcDest {
    if g_tc_dests.len == 0 { return TcDest {}; }
    return g_tc_dests[g_tc_dests.len - 1];
}

fn tc_dest_of_roots(r: TcRoots, varbind: bool, reached: u32) -> TcDest {
    var fl: u8 = 0;
    if varbind { fl = fl | DSTF_VARBIND; }
    if r.len == 0 && !r.unknown { fl = fl | DSTF_UNKNOWN; }
    return TcDest { roots: r, reached: reached, flags: fl };
}

fn tc_dest_of_var(vid: u32, varbind: bool) -> TcDest {
    var fl: u8 = 0;
    if varbind { fl = fl | DSTF_VARBIND; }
    return TcDest { roots: tc_roots_single(vid, true), flags: fl };
}

fn tc_result_dest(spec_id: u32, idx: i32) -> TcDest {
    return TcDest { result_spec: spec_id, result_index: idx };
}

// ============================================================================
// Store Recording & Outlives / Const-Slot Rule (§9.2, §9.5)
// ============================================================================

fn tc_record_store(container: u32, roots: TcRoots, byteview: bool, pointee: u32,
                   src: u32, reached: u32, at_node: u32,
                   is_bound: bool, is_slot: bool, is_sliceref: bool) {
    if container == NO_ID || container == ROOT_STATIC || container >= g_tc_vars.len { return; }
    if src == container { return; }
    let cvd = g_tc_vars[container as i64];
    let holds = cvd.type_id != NO_ID && (!tc_is_ref_or_slice(cvd.type_id) || cvd.comp_owner != NO_ID);
    let had_bv = (cvd.flags & VF_CONTENTBYTEVIEW) != 0;
    if byteview {
        g_tc_vars[container as i64].flags = g_tc_vars[container as i64].flags | VF_CONTENTBYTEVIEW;
        if !had_bv { tc_note_loop_fact(container); }
    }
    if holds && roots.unknown {
        if !g_tc_vars[container as i64].contents.unknown {
            g_tc_vars[container as i64].contents.unknown = true;
            tc_note_loop_fact(container);
        }
    }
    let n = roots.len as i64;
    var i: i64 = 0;
    while i < n {
        let a = tc_roots_get(roots, i);
        let a_exact = (a.flags & RAF_EXACT) != 0;
        let from = if (a.flags & RAF_CLASSREAD) != 0 { a.root } else { a.from };
        if !a_exact && from == container && !is_bound {
            i += 1;
            continue;
        }
        var ev_src = if src != NO_ID && !tc_is_temp(src) { src } else { NO_ID };
        if ev_src == NO_ID && !a_exact && from != NO_ID && !tc_is_temp(from) { ev_src = from; }
        let cread = tc_is_class_root(ev_src) && (src != NO_ID || (a.flags & RAF_CLASSREAD) != 0);
        var fl: u16 = 0;
        if a_exact { fl = fl | SEF_EXACT; }
        if byteview { fl = fl | SEF_BYTEVIEW; }
        if is_bound { fl = fl | SEF_BOUND; }
        if is_slot { fl = fl | SEF_SLOT; }
        if is_sliceref { fl = fl | SEF_SLICEREF; }
        if cread { fl = fl | SEF_CLASSREAD; }
        if (a.flags & RAF_SLOTREAD) != 0 { fl = fl | SEF_SLOTREAD; }
        let ev_pt = if byteview { NO_ID } else { pointee };
        var dup_loop_ev = false;
        if g_tc_loop_passes.len > 0 {
            let lp = g_tc_loop_passes[g_tc_loop_passes.len - 1];
            var di_lp = lp.first_store;
            while di_lp < g_tc_stores.len {
                let pe = g_tc_stores[di_lp];
                if pe.container == container && pe.root == a.root && pe.src == ev_src &&
                   pe.pointee == ev_pt && pe.flags == fl {
                    dup_loop_ev = true;
                    break;
                }
                di_lp += 1;
            }
        }
        if !dup_loop_ev {
            let ev_id = g_tc_stores.len as u32;
            let ev = TcStoreEvent {
                container: container,
                root:      a.root,
                src:       ev_src,
                pointee:   ev_pt,
                reached:   reached,
                at_node:   at_node,
                flags:     fl,
            };
            g_tc_stores.push(ev);
            if container != NO_ID && container < g_tc_vars.len {
                let tail = g_tc_vars[container as i64].store_tail;
                if tail == NO_ID {
                    g_tc_vars[container as i64].store_head = ev_id;
                } else {
                    g_tc_stores[tail as i64].next_container = ev_id;
                }
                g_tc_vars[container as i64].store_tail = ev_id;
            }
        }
        g_tc_vars[container as i64].flags = g_tc_vars[container as i64].flags | VF_STOREDINTO;
        if holds {
            let held_fl: u8 = (a.flags & (RAF_EXACT | RAF_SLOTREAD)) |
                              (if (a.flags & RAF_CLASSREAD) != 0 || (cread && ev_src == a.root) { RAF_CLASSREAD } else { 0 });
            let added_c = tc_roots_add_alt(g_tc_vars[container as i64].contents, TcRootAlt {
                root:  a.root,
                from:  a.from,
                flags: held_fl,
            });
            if added_c {
                tc_note_loop_fact(container);
                if (cvd.flags & (VF_ISGLOBAL | VF_POOLCLASS)) == 0 &&
                   cvd.owner_spec != NO_ID && cvd.owner_spec != tc_cur_spec() {
                    g_tc_cycle_changed = true;
                }
            }
        }
        // Keep parameter class views (`held_holder` / `held_slice`) in sync with stores (`NoteSlotStore`)
        if cvd.type_id == NO_ID && (cvd.flags & VF_ISGLOBAL) == 0 && !tc_is_temp(container) {
            let rfi_ns = tc_real_frame_idx();
            let own_sp = if rfi_ns >= 0 { g_tc_frames[rfi_ns].spec_id } else { NO_ID };
            var nfi = g_tc_frames.len - 1;
            while nfi >= rfi_ns && nfi >= 0 {
                var lsp = g_tc_frames[nfi].lex_spec;
                var lsteps: i32 = 0;
                while lsp != NO_ID && lsp < g_tc_specs.len && lsteps < 32 {
                    let sp_ns = g_tc_specs[lsp as i64];
                    var ci_ns: u32 = 0;
                    while ci_ns < sp_ns.classroots_len {
                        let slot = g_tc_var_ids[(sp_ns.classroots_off + ci_ns) as i64];
                        if slot != NO_ID && slot < g_tc_vars.len {
                            let svd = g_tc_vars[slot as i64];
                            if svd.held_holder != NO_ID && svd.held_holder < g_tc_vars.len {
                                let hh = svd.held_holder;
                                var ha = TcRootAlt {
                                    root:  a.root,
                                    from:  a.from,
                                    flags: (a.flags & (RAF_EXACT | RAF_SLOTREAD)) |
                                           (if (a.flags & RAF_CLASSREAD) != 0 || (cread && ev_src == a.root) { RAF_CLASSREAD } else { 0 }),
                                };
                                if g_tc_vars[hh as i64].owner_spec != own_sp {
                                    ha = TcRootAlt { root: slot, from: NO_ID, flags: RAF_CLASSREAD };
                                }
                                let add_hh = tc_roots_add_alt(g_tc_vars[hh as i64].contents, ha);
                                if byteview && (g_tc_vars[hh as i64].flags & VF_CONTENTBYTEVIEW) == 0 {
                                    g_tc_vars[hh as i64].flags = g_tc_vars[hh as i64].flags | VF_CONTENTBYTEVIEW;
                                    tc_note_loop_fact(hh);
                                } else if add_hh {
                                    tc_note_loop_fact(hh);
                                }
                            }
                            if svd.held_slice != NO_ID && svd.held_slice < g_tc_vars.len {
                                let hs = svd.held_slice;
                                let hty = g_tc_vars[hs as i64].type_id;
                                var match_sl = container == slot;
                                if !match_sl && hty != NO_ID {
                                    let hsub = g_ast_types[hty as i64].sub;
                                    let pt_ok = ev_pt == NO_ID || (hsub != NO_ID && tc_top_const_eq(ev_pt, hsub));
                                    let rc_ok = reached == NO_ID || tc_can_contain(reached, hty);
                                    match_sl = pt_ok && rc_ok;
                                }
                                if match_sl {
                                    var sa = TcRootAlt {
                                        root:  a.root,
                                        from:  a.from,
                                        flags: a.flags & (RAF_EXACT | RAF_SLOTREAD),
                                    };
                                    if g_tc_vars[hs as i64].owner_spec != own_sp {
                                        sa = TcRootAlt { root: slot, from: NO_ID, flags: 0 };
                                    }
                                    var ch_hs = tc_roots_add_alt(g_tc_vars[hs as i64].ref_prov.roots, sa);
                                    if byteview && (g_tc_vars[hs as i64].ref_prov.flags & PRVF_BYTEVIEW) == 0 {
                                        g_tc_vars[hs as i64].ref_prov.flags = g_tc_vars[hs as i64].ref_prov.flags | PRVF_BYTEVIEW;
                                        ch_hs = true;
                                    }
                                    if ch_hs { tc_note_loop_fact(hs); }
                                }
                            }
                        }
                        ci_ns += 1;
                    }
                    lsp = sp_ns.lex_parent;
                    lsteps += 1;
                }
                nfi -= 1;
            }
        }
        i += 1;
    }
}

fn tc_root_name_append(out: u8[>..<]&, r: u32) {
    if r == ROOT_STATIC || r == NO_ID || r >= g_tc_vars.len {
        out.append("static data");
    } else {
        out.append(ast_str(g_tc_vars[r as i64].name));
    }
}

fn tc_ultimate_root(r: u32) -> u32 {
    var cur = r;
    var steps: i32 = 0;
    while cur != NO_ID && cur != ROOT_STATIC && cur < g_tc_vars.len && steps < 64 {
        let cf = g_tc_vars[cur as i64].class_from;
        if cf == NO_ID || cf == cur { break; }
        cur = cf;
        steps += 1;
    }
    return cur;
}

fn tc_cycle_storable(r: u32) -> bool {
    if r == NO_ID || r == ROOT_STATIC || r >= g_tc_vars.len { return true; }
    let vd = g_tc_vars[r as i64];
    if (vd.flags & VF_ISGLOBAL) != 0 || (vd.flags2 & VF2_TRUE_POOLCLASS) != 0 { return true; }
    if tc_is_class_root(r) && (vd.class_from == NO_ID || vd.class_from == ROOT_STATIC) && vd.depth == 0 { return true; }
    let cur_sp = tc_cur_spec();
    if vd.owner_spec != NO_ID && vd.owner_spec != cur_sp && vd.owner_spec < g_tc_specs.len {
        let osp = g_tc_specs[vd.owner_spec as i64];
        if (osp.flags & SPF_INCYCLE) == 0 && (g_ast_fns[osp.fn_id as i64].flags & FNF_REC) == 0 {
            return true;
        }
    }
    return false;
}

fn tc_thread_storable(r: u32) -> bool {
    if r == NO_ID || r == ROOT_STATIC || r >= g_tc_vars.len { return false; }
    let vd = g_tc_vars[r as i64];
    if (vd.flags2 & VF2_THREADED) == 0 || (vd.flags2 & VF2_UNTHREADED) != 0 { return false; }
    let u = tc_ultimate_root(r);
    if u == NO_ID || u == ROOT_STATIC || u >= g_tc_vars.len { return false; }
    let uvd = g_tc_vars[u as i64];
    if (uvd.flags & VF_ISGLOBAL) != 0 { return true; }
    if uvd.owner_spec != NO_ID && uvd.owner_spec < g_tc_specs.len {
        let osp = g_tc_specs[uvd.owner_spec as i64];
        return (osp.flags & SPF_INCYCLE) == 0 && (g_ast_fns[osp.fn_id as i64].flags & FNF_REC) == 0;
    }
    return false;
}

fn tc_threaded_chain(r: u32) -> bool {
    if r == NO_ID || r == ROOT_STATIC || r >= g_tc_vars.len { return true; }
    let vd = g_tc_vars[r as i64];
    if vd.class_from == NO_ID || (vd.flags2 & VF2_TRUE_POOLCLASS) != 0 { return true; }
    return (vd.flags2 & VF2_THREADED) != 0 && (vd.flags2 & (VF2_UNTHREADED | VF2_THREAD_BOUNDED)) == 0;
}

fn tc_add_thread_heir(parent: u32, child: u32) {
    if parent == NO_ID || parent == ROOT_STATIC || child == NO_ID || child == ROOT_STATIC || parent == child { return; }
    var i: i64 = 0;
    while i < g_tc_thread_heirs_p.len {
        if g_tc_thread_heirs_p[i] == parent && g_tc_thread_heirs_c[i] == child { return; }
        i += 1;
    }
    g_tc_thread_heirs_p.push(parent);
    g_tc_thread_heirs_c.push(child);
}

recursive fn tc_unthread_class(cr: u32, why: AstSpan) {
    if cr == NO_ID || cr == ROOT_STATIC || cr >= g_tc_vars.len { return; }
    if (g_tc_vars[cr as i64].flags2 & VF2_THREADED) == 0 ||
       (g_tc_vars[cr as i64].flags2 & VF2_UNTHREADED) != 0 {
        return;
    }
    g_tc_vars[cr as i64].flags2 = g_tc_vars[cr as i64].flags2 | VF2_UNTHREADED;
    if why.len > 0 { g_tc_vars[cr as i64].thread_why = why; }
    g_tc_cycle_changed = true;
    var hi: i64 = 0;
    while hi < g_tc_thread_heirs_p.len {
        if g_tc_thread_heirs_p[hi] == cr {
            tc_unthread_class(g_tc_thread_heirs_c[hi], why);
        }
        hi += 1;
    }
    // Also propagate unthreading to any child class roots created from `cr`
    var ti: i64 = 0;
    while ti < g_tc_threaded_vars.len {
        let vi = g_tc_threaded_vars[ti] as i64;
        if vi < g_tc_vars.len && (g_tc_vars[vi].flags2 & VF2_THREADED) != 0 &&
           (g_tc_vars[vi].flags2 & VF2_UNTHREADED) == 0 {
            var p = g_tc_vars[vi].class_from;
            var steps: i32 = 0;
            while p != NO_ID && p != ROOT_STATIC && p < g_tc_vars.len && steps < 64 {
                if p == cr {
                    tc_unthread_class(vi as u32, why);
                    break;
                }
                if (g_tc_vars[p as i64].flags2 & VF2_TRUE_POOLCLASS) != 0 { break; }
                let nxt = g_tc_vars[p as i64].class_from;
                if nxt == p { break; }
                p = nxt;
                steps += 1;
            }
        }
        ti += 1;
    }
}

recursive fn tc_bound_thread_class(cr: u32, why: AstSpan) {
    if cr == NO_ID || cr == ROOT_STATIC || cr >= g_tc_vars.len { return; }
    if (g_tc_vars[cr as i64].flags2 & VF2_THREADED) == 0 ||
       (g_tc_vars[cr as i64].flags2 & (VF2_UNTHREADED | VF2_THREAD_BOUNDED)) != 0 {
        return;
    }
    g_tc_vars[cr as i64].flags2 = g_tc_vars[cr as i64].flags2 | VF2_THREAD_BOUNDED;
    if why.len > 0 { g_tc_vars[cr as i64].thread_why = why; }
    g_tc_thread_bounds += 1;
    g_tc_cycle_changed = true;
    var hi: i64 = 0;
    while hi < g_tc_thread_heirs_p.len {
        if g_tc_thread_heirs_p[hi] == cr {
            tc_bound_thread_class(g_tc_thread_heirs_c[hi], why);
        }
        hi += 1;
    }
}

fn tc_validate_pool_args(spec_id: u32, arg_base: i64, nwritten: i64, call_nid: u32) {
    if spec_id == NO_ID { return; }
    let sp = g_tc_specs[spec_id as i64];
    var pi: i64 = 0;
    while pi < nwritten && pi < sp.params_len && pi < sp.argtypes_len {
        let pvid = g_tc_var_ids[sp.params_off + pi];
        let pr = tc_roots_root(g_tc_vars[pvid as i64].ref_prov.roots);
        if pr == NO_ID || pr == ROOT_STATIC || pr >= g_tc_vars.len {
            pi += 1;
            continue;
        }
        let pty = g_tc_type_ids[sp.argtypes_off + pi];
        let av = g_tc_arg_vals[arg_base + pi];
        let is_rs = pty != NO_ID && tc_is_ref_or_slice(pty);
        let ar = if is_rs { av.prov.roots } else { tc_contents_of(av) };
        if ar.len == 0 {
            pi += 1;
            continue;
        }
        let pvd = g_tc_vars[pr as i64];
        let ar_r = tc_roots_root(ar);
        let ar_ex = tc_roots_exact(ar);
        if pvd.class_pool != NO_ID && (!ar_ex || tc_pool_of_root(ar_r) != pvd.class_pool) {
            g_tc_msg.clear();
            g_tc_msg.append("recursive call passes ");
            g_tc_msg.append(ast_str(g_tc_vars[pvid as i64].name));
            g_tc_msg.append(" rooted outside ");
            g_tc_msg.append(ast_str(g_tc_vars[pvd.class_pool as i64].name));
            g_tc_msg.append(", which the cycle's entry call rooted there (§3.9)");
            tc_error_node(call_nid, g_tc_msg[..]);
            return;
        }
        if (pvd.flags2 & VF2_TRUE_POOLCLASS) != 0 {
            if !ar_ex || tc_ultimate_root(pr) != tc_ultimate_root(ar_r) {
                g_tc_msg.clear();
                g_tc_msg.append("recursive call passes ");
                g_tc_msg.append(ast_str(g_tc_vars[pvid as i64].name));
                g_tc_msg.append(" rooted differently from the cycle's entry call; this parameter must keep the same storage throughout the cycle (§7.8)");
                tc_error_node(call_nid, g_tc_msg[..]);
                return;
            }
        }
        pi += 1;
    }
}

fn tc_unthread_on_backedge(spec_id: u32, arg_base: i64, nwritten: i64, call_nid: u32) {
    if spec_id == NO_ID { return; }
    let sp = g_tc_specs[spec_id as i64];
    let fn_d = g_ast_fns[sp.fn_id as i64];
    let inprog = (sp.flags & SPF_INPROGRESS) != 0;
    let cn = if call_nid != NO_ID && call_nid < g_ast_nodes.len { g_ast_nodes[call_nid as i64] } else { AstNode {} };
    var pi: i64 = 0;
    while pi < nwritten && pi < sp.rootargs_len && pi < sp.argtypes_len {
        let ra = g_tc_root_args[sp.rootargs_off + pi];
        if ra.cls > 0 && (ra.cls as u32) <= sp.classroots_len {
            let cr = g_tc_var_ids[(sp.classroots_off + ((ra.cls - 1) as u32)) as i64];
            if cr != NO_ID && cr < g_tc_vars.len &&
               (g_tc_vars[cr as i64].flags2 & VF2_THREADED) != 0 &&
               (g_tc_vars[cr as i64].flags2 & VF2_UNTHREADED) == 0 {
                let pty = g_tc_type_ids[sp.argtypes_off + pi];
                let av = g_tc_arg_vals[arg_base + pi];
                let is_rs = pty != NO_ID && tc_is_ref_or_slice(pty);
                let ar = if is_rs { av.prov.roots } else { tc_contents_of(av) };
                if ar.len == 0 {
                    pi += 1;
                    continue;
                }
                let ar0 = tc_roots_root(ar);
                let ar_ex = tc_roots_exact(ar);
                if ar_ex && ar0 == cr {
                    pi += 1;
                    continue;
                }
                let is_bnd = (g_tc_vars[cr as i64].flags2 & VF2_THREAD_BOUNDED) != 0;
                let rooted = is_rs && (ar_ex || (is_bnd && ar.len == 1));
                if rooted && tc_ultimate_root(cr) == tc_ultimate_root(ar0) && tc_threaded_chain(ar0) {
                    if ar0 != NO_ID && ar0 != ROOT_STATIC && ar0 < g_tc_vars.len &&
                       (g_tc_vars[ar0 as i64].flags2 & VF2_THREADED) != 0 {
                        tc_add_thread_heir(ar0, cr);
                    }
                    pi += 1;
                    continue;
                }
                g_tc_msg2.clear();
                g_tc_msg2.append(if inprog { "the recursive call at " } else { "the call at " });
                tc_append_where(g_tc_msg2, cn.fileidx, cn.line);
                g_tc_msg2.append(" passes ");
                if pi < sp.params_len {
                    g_tc_msg2.append(ast_str(g_tc_vars[g_tc_var_ids[sp.params_off + pi] as i64].name));
                } else {
                    g_tc_msg2.append(ast_str(g_tc_vars[cr as i64].name));
                }
                g_tc_msg2.append(" rooted differently from ");
                if inprog {
                    g_tc_msg2.append("the cycle's entry call");
                } else {
                    g_tc_msg2.append("the first call of ");
                    g_tc_msg2.append(ast_str(fn_d.name));
                }
                let why_sp = ast_text_add(g_tc_msg2[..]);
                let th_base = g_tc_tmp_vars.len;
                var outside = !ar.unknown;
                var ai: i64 = 0;
                while outside && ai < ar.len {
                    let r = tc_roots_get(ar, ai).root;
                    if r != cr {
                        if tc_root_depth(r) > tc_root_depth(cr) {
                            outside = false;
                        } else if tc_cycle_storable(r) {
                        } else if tc_thread_storable(r) {
                            g_tc_tmp_vars.push(r);
                        } else {
                            outside = false;
                        }
                    }
                    ai += 1;
                }
                if outside {
                    var ti = th_base;
                    while ti < g_tc_tmp_vars.len {
                        tc_add_thread_heir(g_tc_tmp_vars[ti], cr);
                        ti += 1;
                    }
                    if g_tc_tmp_vars.len > th_base { g_tc_tmp_vars.pop_n(g_tc_tmp_vars.len - th_base); }
                    tc_bound_thread_class(cr, why_sp);
                } else {
                    if g_tc_tmp_vars.len > th_base { g_tc_tmp_vars.pop_n(g_tc_tmp_vars.len - th_base); }
                    tc_unthread_class(cr, why_sp);
                }
            }
        }
        pi += 1;
    }
}

fn tc_check_rebind_safety(at: u32, vid: u32, rv: TcProv, via: const u8[:]) {
    if tc_stopped() || vid == NO_ID || vid == ROOT_STATIC || vid >= g_tc_vars.len { return; }
    let vd = g_tc_vars[vid as i64];
    if (vd.flags & VF_REFROOTKNOWN) == 0 || vd.type_id == NO_ID || !tc_is_ref_or_slice(vd.type_id) {
        return;
    }
    if rv.roots.len == 0 || vd.ref_prov.roots.len == 0 { return; }

    var added = false;
    var i: i64 = 0;
    while i < rv.roots.len {
        let a = tc_roots_get(rv.roots, i);
        if !tc_roots_has(vd.ref_prov.roots, a.root) { added = true; break; }
        i += 1;
    }
    let nr = tc_roots_root(rv.roots);
    let old_r = tc_roots_root(vd.ref_prov.roots);
    if added {
        g_tc_vars[vid as i64].flags = g_tc_vars[vid as i64].flags | VF_REBOUND;
        if tc_root_depth(nr) != tc_root_depth(old_r) {
            g_tc_msg.clear();
            if via.len > 0 {
                g_tc_msg.append("storing a slice rooted at ");
                tc_root_name_append(g_tc_msg, nr);
                g_tc_msg.append(" into ");
                g_tc_msg.append(ast_str(vd.name));
                g_tc_msg.append(via);
                g_tc_msg.append(": ");
                g_tc_msg.append(ast_str(vd.name));
                g_tc_msg.append(" is bound to one rooted at ");
                tc_root_name_append(g_tc_msg, old_r);
                g_tc_msg.append(", at a different scope depth (§9.2)");
            } else {
                g_tc_msg.append("re-binding ");
                g_tc_msg.append(ast_str(vd.name));
                g_tc_msg.append(" with a reference rooted at a different scope depth is not supported; declare a new variable (§9.2): ");
                g_tc_msg.append(ast_str(vd.name));
                g_tc_msg.append(" is bound to one rooted at ");
                tc_describe_rebind_root(g_tc_msg, old_r);
                g_tc_msg.append(", and this one is rooted at ");
                tc_describe_rebind_root(g_tc_msg, nr);
            }
            tc_error_node(at, g_tc_msg[..]);
            return;
        }
    }
    // Nor does a ref/slice var that pointed into no grow-shrink array start to (§5.2)
    let was_gs, _ = tc_grow_shrink_taint(vd.ref_prov, vd.type_id);
    if was_gs == NO_ID {
        let new_gs, reach = tc_grow_shrink_taint(rv, vd.type_id);
        if new_gs != NO_ID {
            g_tc_msg.clear();
            g_tc_msg.append("re-binding ");
            g_tc_msg.append(ast_str(vd.name));
            g_tc_msg.append(" to a reference that may point into a grow-shrink array (");
            if reach { tc_append_reached_through(g_tc_msg, new_gs); }
            else { tc_root_name_append(g_tc_msg, new_gs); }
            g_tc_msg.append("), where it pointed into none, is not supported; declare a new variable (§5.2)");
            tc_error_node(at, g_tc_msg[..]);
            return;
        }
    }
    // §5.4: a pool reference stays a pool reference of the same kind for its whole life.
    if (vd.ref_prov.ru_mode & (~rv.ru_mode)) != 0 {
        if vd.ref_prov.ru_mode == (RU_SLOTS | RU_SLICES) {
            g_tc_vars[vid as i64].ref_prov.ru_mode = vd.ref_prov.ru_mode & rv.ru_mode;
            tc_note_loop_fact(vid);
        } else {
            g_tc_msg.clear();
            g_tc_msg.append("re-binding ");
            g_tc_msg.append(ast_str(vd.name));
            g_tc_msg.append(" to a reference ");
            if rv.ru_mode == RU_SLICES { g_tc_msg.append("to a reusable[] pool"); }
            else if rv.ru_mode == RU_SLOTS { g_tc_msg.append("to a reusable pool"); }
            else { g_tc_msg.append("that is not a pool reference"); }
            g_tc_msg.append(", where it was bound to a ");
            if vd.ref_prov.ru_mode == RU_SLICES { g_tc_msg.append("reusable[]"); }
            else { g_tc_msg.append("reusable"); }
            g_tc_msg.append(" pool, is not supported; declare a new variable (§5.4)");
            tc_error_node(at, g_tc_msg[..]);
            return;
        }
    }
}

fn tc_rebind_slice_var(at: u32, sv: u32, rv: TcProv, via: const u8[:]) {
    if tc_stopped() || sv == NO_ID || sv == ROOT_STATIC || sv >= g_tc_vars.len { return; }
    let vd = g_tc_vars[sv as i64];
    if (vd.flags & VF_REFROOTKNOWN) == 0 || vd.ref_prov.roots.unknown { return; }
    tc_note_env_read(sv);
    tc_check_rebind_safety(at, sv, rv, via);
    if tc_stopped() { return; }
    tc_record_var_ref_bind(sv, rv);
}

fn tc_store_into_slot(at: u32, r: u32, is_bound: bool, slice_ty: u32, rv: TcProv, via: const u8[:]) {
    if tc_stopped() || is_bound || r == NO_ID || r == ROOT_STATIC || r >= g_tc_vars.len { return; }
    let rvd = g_tc_vars[r as i64];
    if rvd.type_id != NO_ID && g_ast_types[rvd.type_id as i64].kind == TY_SLICE {
        tc_rebind_slice_var(at, r, rv, via);
        return;
    }
    if !tc_is_class_root(r) { return; }
    var nv = rv;
    tc_roots_clear(nv.roots);
    var ri: i64 = 0;
    while ri < rv.roots.len {
        let a = tc_roots_get(rv.roots, ri);
        if !((a.flags & RAF_EXACT) == 0 && a.from == r) {
            let _ = tc_roots_add_alt(nv.roots, a);
        }
        ri += 1;
    }
    if nv.roots.len == 0 && !nv.roots.unknown { return; }
    let r_depth = tc_root_depth(r);
    var fi = (g_tc_frames.len - 1) as i32;
    var max_idx: i32 = -1;
    while fi >= 0 && !tc_stopped() {
        let fr = g_tc_frames[fi as i64];
        var lim = if fi == (g_tc_frames.len - 1) as i32 {
            g_tc_scope_vars.len as i32
        } else {
            g_tc_frames[(fi + 1) as i64].var_base
        };
        if max_idx >= 0 && max_idx < lim { lim = max_idx; }
        var vi = lim - 1;
        while vi >= fr.var_base && !tc_stopped() {
            let x = g_tc_scope_vars[vi as i64];
            if x < g_tc_vars.len {
                let xvd = g_tc_vars[x as i64];
                if xvd.type_id != NO_ID && g_ast_types[xvd.type_id as i64].kind == TY_SLICE &&
                   (xvd.flags & VF_SLOTREF) != 0 && (xvd.flags & VF_ISGLOBAL) == 0 &&
                   xvd.depth <= r_depth && (slice_ty == NO_ID || tc_type_eq(xvd.type_id, slice_ty)) {
                    tc_rebind_slice_var(at, x, nv, via);
                }
            }
            vi -= 1;
        }
        max_idx = fr.lex_var_limit;
        fi = fr.lex_frame;
    }
}

fn tc_check_store_fit(nid: u32, v: TcVal, dst_ty: u32, dst: TcDest, constslot: bool) {
    if tc_stopped() || dst_ty == NO_ID || v.type_id == NO_ID { return; }
    if (v.flags & VALF_ISNULL) != 0 { return; }
    let dt = g_ast_types[dst_ty as i64];
    let is_rs_dst = tc_is_ref_or_slice(dst_ty);
    let is_rs_val = tc_is_ref_or_slice(v.type_id);
    // 1. Constness (§9.5): a read-only reference or slice lands in a slot only if the slot says `const`.
    if is_rs_dst && is_rs_val && (v.prov.flags & PRVF_WRITABLE) == 0 && (dt.flags & TYF_CONST) == 0 && constslot {
        g_tc_msg.clear();
        g_tc_msg.append("storing a read-only ");
        g_tc_msg.append(if dt.kind == TY_SLICE { "slice" } else { "reference" });
        g_tc_msg.append(" of type ");
        tc_append_type_str(g_tc_msg, v.type_id);
        if (g_ast_types[v.type_id as i64].flags & TYF_CONST) == 0 {
            g_tc_msg.append(" (read-only in this instantiation)");
        }
        g_tc_msg.append(" in a slot of type ");
        tc_append_type_str(g_tc_msg, dst_ty);
        g_tc_msg.append(" (§9.5); declare the slot const");
        tc_error_node(nid, g_tc_msg[..]);
        return;
    }
    if tc_is_rel_ref(dst_ty) { return; }
    let holder = !is_rs_dst && !is_rs_val && tc_holds_plain_ref(dst_ty);
    if !((is_rs_dst && is_rs_val) || holder) { return; }
    if dst.roots.len == 0 && !dst.roots.unknown { return; }

    let roots = if holder { tc_contents_of(v) } else { v.prov.roots };
    let dst_n = dst.roots.len as i64;
    let src_n = roots.len as i64;
    let reached = if dst.reached != NO_ID { dst.reached } else { dst_ty };
    let is_slot = (dst.flags & DSTF_SLOT) != 0;
    let tbase = g_sh_targets.len;
    tc_collect_shrink_targets(tbase, dst.roots, reached, is_slot, false);
    defer { if g_sh_targets.len > tbase { g_sh_targets.pop_n(g_sh_targets.len - tbase); } }
    // 2. Outlives (§9.2): every place `roots` may point must outlive every destination target.
    var si: i64 = 0;
    while si < src_n {
        let a = tc_roots_get(roots, si);
        let ad = tc_root_depth(a.root);
        var ti = tbase;
        while ti < g_sh_targets.len {
            let t = g_sh_targets[ti];
            let dd = tc_root_depth(t.root);
            if ad > dd {
                g_tc_msg.clear();
                let is_unann_bind = (((dst.flags & DSTF_VARBIND) != 0 && !constslot) ||
                                     (dst.flags & DSTF_LOCAL_INIT) != 0) && tc_roots_exact(dst.roots);
                if is_unann_bind {
                    let dr = tc_roots_root(dst.roots);
                    g_tc_msg.append("binding ");
                    tc_root_name_append(g_tc_msg, dr);
                    g_tc_msg.append(" to ");
                    if !is_rs_dst { g_tc_msg.append("a value holding references"); }
                    else if dt.kind == TY_SLICE { g_tc_msg.append("a slice"); }
                    else { g_tc_msg.append("a reference"); }
                    g_tc_msg.append(" rooted at ");
                    if tc_is_temp(a.root) {
                        g_tc_msg.append("a temporary, which does not outlive it (§9.2): a temporary lasts until the end of its statement, so bind it to a variable of its own first");
                    } else {
                        tc_root_name_append(g_tc_msg, a.root);
                        g_tc_msg.append(", which does not outlive it (§9.2)");
                    }
                } else {
                    g_tc_msg.append("storing a reference rooted at ");
                    tc_root_name_append(g_tc_msg, a.root);
                    g_tc_msg.append(", which does not outlive the destination");
                    if !tc_roots_exact(dst.roots) {
                        g_tc_msg.append(": it is reached through a reference that may point into ");
                        tc_target_str_append(g_tc_msg, t.root, t.bound);
                    }
                    g_tc_msg.append(" (§9.2)");
                }
                tc_error_node(nid, g_tc_msg[..]);
                return;
            }
            ti += 1;
        }
        si += 1;
    }

    // 2b. Recursive cycle store rule (§7.8): cannot store activation-local or unthreaded refs outside own vars.
    let cur_sp = tc_cur_spec();
    if cur_sp != NO_ID && ((g_tc_specs[cur_sp as i64].flags & SPF_INCYCLE) != 0 ||
                           (g_ast_fns[g_tc_specs[cur_sp as i64].fn_id as i64].flags & FNF_REC) != 0) {
        let own_var = (dst.flags & (DSTF_VARBIND | DSTF_LOCAL_INIT)) != 0 && tc_roots_exact(dst.roots) &&
                      tc_roots_root(dst.roots) < g_tc_vars.len &&
                      g_tc_vars[tc_roots_root(dst.roots) as i64].owner_spec == cur_sp;
        if !own_var {
            var all_cs = true;
            var ci: i64 = 0;
            while ci < src_n {
                if !tc_cycle_storable(tc_roots_get(roots, ci).root) { all_cs = false; break; }
                ci += 1;
            }
            if !all_cs {
                let sp_cs = g_tc_specs[cur_sp as i64];
                let fn_cs = g_ast_fns[sp_cs.fn_id as i64];
                let has_joined = (fn_cs.flags & FNF_REC) == 0 && sp_cs.joined_at != NO_ID &&
                                 sp_cs.joined_at < g_ast_nodes.len;
                ci = 0;
                while ci < src_n {
                    let ar = tc_roots_get(roots, ci).root;
                    if !tc_cycle_storable(ar) && !tc_thread_storable(ar) {
                        g_tc_msg.clear();
                        g_tc_msg.append("references may only be passed down, not stored, inside a recursive cycle (§7.8)");
                        var has_sep = false;
                        if ar != NO_ID && ar != ROOT_STATIC && ar < g_tc_vars.len && g_tc_vars[ar as i64].thread_why.len > 0 {
                            g_tc_msg.append(": ");
                            g_tc_msg.append(ast_str(g_tc_vars[ar as i64].thread_why));
                            has_sep = true;
                        }
                        if has_joined {
                            g_tc_msg.append(if has_sep { "; " } else { ": " });
                            g_tc_msg.append(ast_str(fn_cs.name));
                            g_tc_msg.append(" calls into its recursive cycle at ");
                            let jn = g_ast_nodes[sp_cs.joined_at as i64];
                            tc_append_where(g_tc_msg, jn.fileidx, jn.line);
                        }
                        tc_error_node(nid, g_tc_msg[..]);
                        return;
                    }
                    ci += 1;
                }
                var di_c: i64 = 0;
                while di_c < dst_n {
                    let dr = tc_roots_get(dst.roots, di_c).root;
                    if !tc_threaded_chain(dr) {
                        g_tc_msg.clear();
                        g_tc_msg.append("references may only be passed down, not stored, inside a recursive cycle (§7.8)");
                        var has_sep = false;
                        if dr != NO_ID && dr != ROOT_STATIC && dr < g_tc_vars.len && g_tc_vars[dr as i64].thread_why.len > 0 {
                            g_tc_msg.append(": ");
                            g_tc_msg.append(ast_str(g_tc_vars[dr as i64].thread_why));
                            has_sep = true;
                        }
                        if has_joined {
                            g_tc_msg.append(if has_sep { "; " } else { ": " });
                            g_tc_msg.append(ast_str(fn_cs.name));
                            g_tc_msg.append(" calls into its recursive cycle at ");
                            let jn = g_ast_nodes[sp_cs.joined_at as i64];
                            tc_append_where(g_tc_msg, jn.fileidx, jn.line);
                        }
                        tc_error_node(nid, g_tc_msg[..]);
                        return;
                    }
                    di_c += 1;
                }
            }
        }
    }

    // 3. Grow-shrink never-stored (§5.2) + record store into destination containers
    let dst_is_global_bind = (dst.flags & DSTF_VARBIND) != 0 && dst_n == 1 &&
                             tc_roots_get(dst.roots, 0).root < g_tc_vars.len &&
                             (g_tc_vars[tc_roots_get(dst.roots, 0).root as i64].flags & VF_ISGLOBAL) != 0;
    if (dst.flags & (DSTF_VARBIND | DSTF_LOCAL_INIT)) == 0 || dst_is_global_bind {
        let is_lit_holder = holder && nid != NO_ID && nid < g_ast_nodes.len &&
                            (g_ast_nodes[nid as i64].kind == NK_STRUCTLIT ||
                             g_ast_nodes[nid as i64].kind == NK_ARRAYLIT);
        if !is_lit_holder {
            tc_check_never_stored(nid, v, roots, dst_ty, holder);
            if tc_stopped() { return; }
        }
    }
    if (dst.flags & DSTF_VARBIND) == 0 {
        let bv = (v.prov.flags & PRVF_BYTEVIEW) != 0;
        let pt = if is_rs_val { g_ast_types[v.type_id as i64].sub } else { NO_ID };
        let is_sliceref = is_rs_val && g_ast_types[v.type_id as i64].kind == TY_REF &&
                          pt != NO_ID && g_ast_types[pt as i64].kind == TY_SLICE;
        var ti = tbase;
        while ti < g_sh_targets.len {
            let t = g_sh_targets[ti];
            if holder {
                tc_record_store(t.root, roots, bv, NO_ID, v.holder_from, reached, nid, t.bound, false, false);
            } else {
                tc_record_store(t.root, roots, bv, pt, NO_ID, reached, nid, t.bound, is_slot, is_sliceref);
                if is_slot && dt.kind == TY_SLICE {
                    let via_s = if tc_roots_exact(dst.roots) { " through a reference" }
                                else { " through a reference that may name it" };
                    tc_store_into_slot(nid, t.root, t.bound, dst_ty, v.prov, via_s);
                    if tc_stopped() { return; }
                }
            }
            ti += 1;
        }
    }
}

// ============================================================================
// Return Outlives Safety & RetRoot Summary (§9.2, §7.9)
// ============================================================================

fn tc_ensure_spec_retroots(spec_id: u32, count: u32) {
    let sp = g_tc_specs[spec_id as i64];
    if sp.retroots_len >= count { return; }
    let new_off = g_tc_ret_roots.len as u32;
    var i: u32 = 0;
    while i < sp.retroots_len {
        g_tc_ret_roots.push(g_tc_ret_roots[(sp.retroots_off + i) as i64]);
        i += 1;
    }
    while i < count {
        g_tc_ret_roots.push(TcRetRoot { flags: RRF_WRITABLE });
        i += 1;
    }
    g_tc_specs[spec_id as i64].retroots_off = new_off;
    g_tc_specs[spec_id as i64].retroots_len = count;
}

fn tc_check_return_safety(nid: u32, v: TcVal, ret_ty: u32, target_spec: u32, ret_idx: u32,
                          inferred_earlier: bool = false) {
    if tc_stopped() || target_spec == NO_ID || ret_ty == NO_ID { return; }
    let is_rs = tc_is_ref_or_slice(ret_ty);
    let holder = !is_rs && tc_holds_plain_ref(ret_ty);
    if !is_rs && !holder { return; }
    if (v.flags & VALF_ISNULL) != 0 { return; }

    var roots = if holder { tc_contents_of(v) } else { v.prov.roots };
    // Clear activation-local `from` when leaving the function
    var clean = TcRoots { unknown: roots.unknown };
    var ri: i64 = 0;
    while ri < roots.len {
        var a = tc_roots_get(roots, ri);
        a.from = NO_ID;
        let _ = tc_roots_add_alt(clean, a);
        ri += 1;
    }
    roots = clean;

    // Locate target frame on g_tc_frames so long-distance returns reject all unwound frames too
    var target_fr: i64 = -1;
    var fi = g_tc_frames.len - 1;
    while fi >= 0 {
        if !g_tc_frames[fi].isfunval && g_tc_frames[fi].spec_id == target_spec {
            target_fr = fi;
            break;
        }
        fi -= 1;
    }

    let n = roots.len as i64;
    var i: i64 = 0;
    while i < n {
        let a = tc_roots_get(roots, i);
        let root = a.root;
        if tc_is_temp(root) {
            tc_error_node(nid, "returning a reference into a temporary");
            return;
        }
        if root != ROOT_STATIC && root < g_tc_vars.len {
            let rvd = g_tc_vars[root as i64];
            if rvd.owner_spec == target_spec {
                g_tc_msg.clear();
                g_tc_msg.append("returning a reference rooted in ");
                g_tc_msg.append(ast_str(rvd.name));
                g_tc_msg.append(", which dies with this function (§9.2)");
                if inferred_earlier {
                    g_tc_msg.append("; the result type ");
                    tc_append_type_str(g_tc_msg, ret_ty);
                    g_tc_msg.append(" is inferred from an earlier return");
                }
                tc_error_node(nid, g_tc_msg[..]);
                return;
            }
            if target_fr >= 0 && rvd.owner_spec != NO_ID {
                var ufi = g_tc_frames.len - 1;
                while ufi > target_fr {
                    if !g_tc_frames[ufi].isfunval && g_tc_frames[ufi].spec_id == rvd.owner_spec {
                        g_tc_msg.clear();
                        g_tc_msg.append("returning a reference rooted in ");
                        g_tc_msg.append(ast_str(rvd.name));
                        g_tc_msg.append(", which dies with an unwound function (§7.9)");
                        tc_error_node(nid, g_tc_msg[..]);
                        return;
                    }
                    ufi -= 1;
                }
            }
        }
        i += 1;
    }

    tc_ensure_spec_retroots(target_spec, ret_idx + 1);
    let ridx = (g_tc_specs[target_spec as i64].retroots_off + ret_idx) as i64;
    let _ = tc_roots_add(g_tc_ret_roots[ridx].roots, roots);
    let v_wr = (v.prov.flags & PRVF_WRITABLE) != 0 && (g_ast_types[ret_ty as i64].flags & TYF_CONST) == 0;
    if !v_wr {
        g_tc_ret_roots[ridx].flags = g_tc_ret_roots[ridx].flags & (~RRF_WRITABLE);
    }
    if (v.prov.flags & PRVF_BYTEVIEW) != 0 {
        g_tc_ret_roots[ridx].flags = g_tc_ret_roots[ridx].flags | RRF_BYTEVIEW;
    }
    if is_rs && (v.prov.flags & PRVF_FRESHVIEW) != 0 {
        g_tc_ret_roots[ridx].flags = g_tc_ret_roots[ridx].flags | RRF_FRESHVIEW;
    }
    if holder {
        g_tc_ret_roots[ridx].flags = g_tc_ret_roots[ridx].flags | RRF_IS_HOLD;
    }
    g_tc_ret_roots[ridx].flags = g_tc_ret_roots[ridx].flags | RRF_SET;
}

// ============================================================================
// Parameter Root Equivalence Classes (`TcRootArg`, `src/typecheck_calls.h:2760`)
// ============================================================================

recursive fn tc_pool_of_root(vid: u32) -> u32 {
    if vid == ROOT_STATIC || vid == NO_ID || vid >= g_tc_vars.len { return NO_ID; }
    let vd = g_tc_vars[vid as i64];
    if (vd.flags & VF_ISGLOBAL) != 0 {
        return if (vd.flags & VF_POOLGLOBAL) != 0 { vid } else { NO_ID };
    }
    if vd.class_pool != NO_ID { return vd.class_pool; }
    if vd.comp_owner != NO_ID && vd.comp_field >= 0 {
        let owner = tc_pool_of_root(vd.comp_owner);
        if owner != NO_ID && owner < g_tc_vars.len {
            let ovd = g_tc_vars[owner as i64];
            if (vd.comp_field as u32) < ovd.comps_len &&
               (vd.comp_base == NO_ID || ovd.type_id == NO_ID || tc_type_eq(ovd.type_id, vd.comp_base)) {
                let c = g_tc_var_ids[(ovd.comps_off + (vd.comp_field as u32)) as i64];
                if c != NO_ID && c < g_tc_vars.len && (g_tc_vars[c as i64].flags & VF_POOLGLOBAL) != 0 {
                    return c;
                }
            }
        }
    }
    return NO_ID;
}

fn tc_arg_held_prov(pt: u32, av: TcVal, reach: i32 = 0) -> bool, TcProv {
    if pt == NO_ID || !tc_is_plain_ref(pt) || (g_ast_types[pt as i64].flags & TYF_OPTIONAL) != 0 {
        return false, TcProv {};
    }
    let sub = g_ast_types[pt as i64].sub;
    if sub == NO_ID { return false, TcProv {}; }
    let sub_k = g_ast_types[sub as i64].kind;
    if sub_k == TY_SLICE {
        let slice_slot_arg = av.type_id != NO_ID && g_ast_types[av.type_id as i64].kind == TY_SLICE &&
                             av.slot_root != NO_ID;
        let r = if slice_slot_arg { av.slot_root } else { tc_roots_root(av.prov.roots) };
        let ex = if slice_slot_arg { av.slot_exact } else { tc_roots_exact(av.prov.roots) };
        if r == ROOT_STATIC || r == NO_ID || r >= g_tc_vars.len || (!ex && !tc_is_temp(r)) {
            return false, TcProv {};
        }
        if tc_root_depth(r) <= reach { return false, TcProv {}; }
        let rvd = g_tc_vars[r as i64];
        if rvd.type_id != NO_ID {
            if g_ast_types[rvd.type_id as i64].kind != TY_SLICE { return false, TcProv {}; }
        } else if !tc_is_temp(r) && rvd.held_slice == NO_ID {
            return false, TcProv {};
        }
        if slice_slot_arg { return true, av.prov; }
        return true, tc_slot_view(av.prov, sub);
    }
    if !tc_holds_plain_ref(sub) { return false, TcProv {}; }
    if !tc_roots_exact(av.prov.roots) { return false, TcProv {}; }
    let r = tc_roots_root(av.prov.roots);
    if r == ROOT_STATIC || r == NO_ID || r >= g_tc_vars.len || tc_is_temp(r) { return false, TcProv {}; }
    if tc_root_depth(r) <= reach { return false, TcProv {}; }
    let rvd = g_tc_vars[r as i64];
    if rvd.type_id != NO_ID {
        if tc_is_ref_or_slice(rvd.type_id) { return false, TcProv {}; }
    } else if rvd.held_holder == NO_ID {
        return false, TcProv {};
    }
    let held = tc_held_at(av.prov.roots, false);
    if !tc_roots_exact(held) { return false, TcProv {}; }
    var hp = TcProv { roots: held, flags: PRVF_WRITABLE };
    if (rvd.flags & VF_CONTENTBYTEVIEW) != 0 ||
       (rvd.held_holder != NO_ID && rvd.held_holder < g_tc_vars.len &&
        (g_tc_vars[rvd.held_holder as i64].flags & VF_CONTENTBYTEVIEW) != 0) {
           hp.flags = hp.flags | PRVF_BYTEVIEW;
       }
    return true, hp;
}

// Compute TcRootArg entries into `g_tc_tmp_rargs[ra_base..ra_base+2*nparams]`:
// first `nparams` for parameter roots, next `nparams` for parameter views (`HasView`, cls == -1 if none).
fn tc_compute_root_args(fn_id: u32, pt_base: i64, nparams: i64,
                        arg_base: i64, nwritten: i64, fv_base: i64, fv_cnt: i64) -> i64 {
    let f = g_ast_fns[fn_id as i64];
    let ra_base = g_tc_tmp_rargs.len;
    let va_base = ra_base + nparams;
    let dist_base = g_tc_tmp_distinct.len;
    let dkey_base = g_tc_tmp_dkeys.len;

    var i: i64 = 0;
    while i < nparams {
        g_tc_tmp_rargs.push(TcRootArg {});
        i += 1;
    }
    i = 0;
    while i < nparams {
        g_tc_tmp_rargs.push(TcRootArg { cls: -1 });
        i += 1;
    }

    let is_ext = (f.flags & FNF_EXTERN) != 0;
    let is_rec = (f.flags & FNF_REC) != 0;
    let can_views = !is_ext && !is_rec;

    i = 0;
    while i < nparams {
        let pt = g_tc_tmp_types[pt_base + i];
        let is_rs = pt != NO_ID && tc_is_ref_or_slice(pt);
        let holder = pt != NO_ID && !is_rs && tc_holds_plain_ref(pt);
        if !is_rs && !holder {
            i += 1;
            continue;
        }
        var ra = TcRootArg {};
        if holder { ra.flags = ra.flags | RGF_IS_HOLDER; }
        let pt_const = (g_ast_types[pt as i64].flags & TYF_CONST) != 0;
        if i >= nwritten {
            // Standalone/unreached/default parameter: give each its own global-depth class
            if !pt_const { ra.flags = ra.flags | RGF_WRITABLE; }
            ra.flags = ra.flags | RGF_EXACT | RGF_CONCRETE;
            if holder && !is_rec { ra.flags = ra.flags | RGF_HELD_EXACT; }
            if is_rs {
                if tc_carries_pool(pt) {
                    let arr_t = g_ast_types[g_ast_types[pt as i64].sub as i64];
                    if arr_t.sub != NO_ID && tc_class_of(arr_t.sub) == SC_FIXED {
                        ra.ru_mode = RU_SLOTS | RU_SLICES;
                    }
                }
                let ptt = g_ast_types[pt as i64];
                if tc_is_rel_ref(pt) && ptt.name.len > 0 && ptt.detail_id < g_tc_ty_pool.len {
                    ra.pool = tc_resolve_pool_var(pt);
                } else {
                    let of_ty = if ptt.kind == TY_REF { tc_load_type(ptt.sub) } else { ptt.sub };
                    if of_ty != NO_ID {
                        let cands = tc_root_candidates(of_ty, 0, true, false, false);
                        if cands.len == 1 && (cands.alt0.flags & RAF_EXACT) != 0 && cands.alt0.root != ROOT_STATIC {
                            ra.pool = cands.alt0.root;
                        }
                    }
                }
            }
            let d_idx = (g_tc_tmp_distinct.len - dist_base) as i32;
            g_tc_tmp_distinct.push(NO_ID);
            ra.cls = d_idx + 1;
            ra.depth = 0;
            ra.depthkey = 0;
            if g_ast_types[pt as i64].kind == TY_REF && g_ast_types[pt as i64].sub != NO_ID {
                let sub_u = tc_load_type(g_ast_types[pt as i64].sub);
                var cached_oa = false;
                if sub_u != NO_ID && g_ast_types[sub_u as i64].kind == TY_STRUCT {
                    let si_u = tc_get_struct_inst(sub_u);
                    if si_u != NO_ID && tc_struct_ensure_onearr(sub_u, si_u) {
                        ra.onearr_off = g_tc_sinsts[si_u as i64].onearr_off;
                        ra.onearr_len = g_tc_sinsts[si_u as i64].onearr_len;
                        cached_oa = true;
                    }
                }
                if !cached_oa {
                    let oa_ob_u = g_tc_tmp_types2.len;
                    let oa_vb_u = g_tc_tmp_vis.len;
                    tc_array_elems_reached_walk(pt, oa_ob_u, oa_vb_u);
                    if g_tc_tmp_vis.len > oa_vb_u { g_tc_tmp_vis.pop_n(g_tc_tmp_vis.len - oa_vb_u); }
                    let oa_end_u = g_tc_tmp_types2.len;
                    var keep_u = oa_ob_u;
                    var oai_u = oa_ob_u;
                    while oai_u < oa_end_u {
                        let e_oa_u = g_tc_tmp_types2[oai_u];
                        if tc_elem_array_places(sub_u, e_oa_u) == 1 {
                            g_tc_tmp_types2[keep_u] = e_oa_u;
                            keep_u += 1;
                        }
                        oai_u += 1;
                    }
                    let oa_off_u = g_tc_type_ids.len as u32;
                    let oa_len_u = (keep_u - oa_ob_u) as u32;
                    if oa_len_u > 0 { g_tc_type_ids.append(g_tc_tmp_types2[oa_ob_u..keep_u]); }
                    if g_tc_tmp_types2.len > oa_ob_u { g_tc_tmp_types2.pop_n(g_tc_tmp_types2.len - oa_ob_u); }
                    ra.onearr_off = oa_off_u;
                    ra.onearr_len = oa_len_u;
                }
            }
            g_tc_tmp_rargs[ra_base + i] = ra;
            i += 1;
            continue;
        }

        var av = g_tc_arg_vals[arg_base + i];
        let pt_t = g_ast_types[pt as i64];
        if pt_t.kind == TY_SLICE && av.type_id != NO_ID && tc_is_plain_ref(av.type_id) {
            let av_sub = g_ast_types[av.type_id as i64].sub;
            if av_sub != NO_ID && g_ast_types[av_sub as i64].kind == TY_SLICE {
                av.prov = tc_slot_view(av.prov, av_sub);
            } else if av_sub != NO_ID && g_ast_types[av_sub as i64].kind == TY_ARRAY {
                tc_roots_clear_reads(av.prov.roots);
            }
        }
        let slice_slot_arg = pt_t.kind == TY_REF && pt_t.sub != NO_ID &&
                             g_ast_types[pt_t.sub as i64].kind == TY_SLICE &&
                             av.type_id != NO_ID && g_ast_types[av.type_id as i64].kind == TY_SLICE &&
                             av.slot_root != NO_ID;
        var ar = if holder { tc_contents_of(av) } else { av.prov.roots };
        if slice_slot_arg {
            tc_roots_set(ar, av.slot_root, av.slot_exact, NO_ID, false);
        }
        let r = tc_roots_root(ar);
        ra.caller_root = r;
        let is_unk = if is_rs { ar.len == 0 && ar.unknown } else { ar.unknown };
        if is_unk { ra.flags = ra.flags | RGF_UNKNOWN; }
        let is_null_rs = is_rs && !is_unk && ((av.flags & VALF_ISNULL) != 0 || ar.len == 0);
        if is_null_rs { ra.flags = ra.flags | RGF_IS_NULL; }
        let wr = if holder || (av.flags & VALF_ISNULL) != 0 {
            !pt_const
        } else if slice_slot_arg {
            (av.flags & VALF_SLOT_WRITABLE) != 0 && !pt_const
        } else {
            (av.prov.flags & PRVF_WRITABLE) != 0 && !pt_const
        };
        if wr { ra.flags = ra.flags | RGF_WRITABLE; }
        let exact = tc_roots_exact(ar);
        if exact { ra.flags = ra.flags | RGF_EXACT; }
        if !ar.unknown {
            var ns_cnt: i64 = 0;
            var ns_r = ROOT_STATIC;
            var nsi: i64 = 0;
            while nsi < ar.len {
                let nr = tc_roots_get(ar, nsi).root;
                if nr != ROOT_STATIC && nr != NO_ID {
                    ns_cnt += 1;
                    ns_r = nr;
                }
                nsi += 1;
            }
            if ns_cnt == 1 {
                ra.caller_root = ns_r;
                ra.flags = ra.flags | RGF_SINGLE_ROOT;
            }
        }
        if holder && exact && !is_rec { ra.flags = ra.flags | RGF_HELD_EXACT; }
        // Grow-shrink provenance on parameter class root (§5.2, `src/typecheck_calls.h:2828-2855`)
        let pt_pointee = if is_rs { tc_pointee_of(pt) } else { NO_ID };
        var gsroot = false;
        var gspointee = false;
        var ari: i64 = 0;
        while ari < ar.len {
            let a = tc_roots_get(ar, ari);
            if tc_is_grow_shrink_root(a.root) {
                if pt_pointee == NO_ID || (av.prov.flags & PRVF_BYTEVIEW) != 0 ||
                   tc_contains_grow_shrink(pt_pointee) ||
                   tc_grow_shrink_can_hold(a.root, pt_pointee) ||
                   ((a.flags & RAF_EXACT) == 0 && tc_bound_reaches_grow_shrink(a.root, pt_pointee, false)) {
                    gsroot = true;
                }
            }
            if is_rs && (a.flags & RAF_EXACT) == 0 && pt_pointee != NO_ID && tc_contains_grow_shrink(pt_pointee) {
                gspointee = true;
            }
            ari += 1;
        }
        var gstaint = false;
        if is_rs {
            var tp = av.prov;
            tp.roots = ar;
            let tgs, _ = tc_grow_shrink_taint(tp, pt);
            if tgs != NO_ID { gstaint = true; }
        }
        if gsroot || gspointee || gstaint {
            ra.flags = ra.flags | RGF_GROWSHRINK;
            let is_own_gs = exact && tc_is_grow_shrink_root(r);
            if !is_own_gs {
                ra.flags = ra.flags | RGF_GSVIA;
            } else {
                let rvd = g_tc_vars[r as i64];
                if rvd.type_id != NO_ID {
                    var cached_gs = false;
                    if g_ast_types[rvd.type_id as i64].kind == TY_STRUCT {
                        let gsi = tc_get_struct_inst(rvd.type_id);
                        if gsi != NO_ID && tc_struct_ensure_gselems(rvd.type_id, gsi) {
                            ra.gselems_off = g_tc_sinsts[gsi as i64].gselems_off;
                            ra.gselems_len = g_tc_sinsts[gsi as i64].gselems_len;
                            if ra.gselems_len == 0 { ra.flags = ra.flags | RGF_GSVIA; }
                            cached_gs = true;
                        }
                    }
                    if !cached_gs {
                        let obase = g_tc_tmp_types2.len;
                        let vbase = g_tc_tmp_vis.len;
                        tc_grow_shrink_elems_walk(rvd.type_id, obase, vbase);
                        if g_tc_tmp_vis.len > vbase { g_tc_tmp_vis.pop_n(g_tc_tmp_vis.len - vbase); }
                        let gcnt = g_tc_tmp_types2.len - obase;
                        if gcnt > 0 {
                            ra.gselems_off = g_tc_type_ids.len as u32;
                            ra.gselems_len = gcnt as u32;
                            g_tc_type_ids.append(g_tc_tmp_types2[obase..g_tc_tmp_types2.len]);
                            g_tc_tmp_types2.pop_n(gcnt);
                        } else {
                            ra.flags = ra.flags | RGF_GSVIA;
                        }
                    }
                } else {
                    ra.gselems_off = rvd.gselems_off;
                    ra.gselems_len = rvd.gselems_len;
                    if ra.gselems_len == 0 { ra.flags = ra.flags | RGF_GSVIA; }
                }
            }
            if (gsroot || gspointee) && tc_roots_all_slotread(ar) {
                ra.flags = ra.flags | RGF_SLOTREAD;
            }
        }
        var arg_bv = (av.prov.flags & PRVF_BYTEVIEW) != 0;
        if !arg_bv && pt_t.kind == TY_REF && pt_t.sub != NO_ID && g_ast_types[pt_t.sub as i64].kind == TY_SLICE {
            var bi: i64 = 0;
            while bi < ar.len {
                let br = tc_roots_get(ar, bi).root;
                if br != ROOT_STATIC && br != NO_ID && br < g_tc_vars.len {
                    let bvd = g_tc_vars[br as i64];
                    if bvd.type_id != NO_ID && tc_is_ref_or_slice(bvd.type_id) &&
                       (bvd.ref_prov.flags & PRVF_BYTEVIEW) != 0 {
                        arg_bv = true;
                        break;
                    }
                }
                bi += 1;
            }
        }
        if arg_bv { ra.flags = ra.flags | RGF_BYTEVIEW; }
        ra.ru_mode = if tc_carries_pool(pt) { av.prov.ru_mode } else { RU_NONE };
        if exact && r != ROOT_STATIC { ra.pool = tc_pool_of_root(r); }
        if ra.pool == NO_ID && tc_is_rel_ref(pt) {
            let ptt = g_ast_types[pt as i64];
            if ptt.name.len > 0 && ptt.detail_id < g_tc_ty_pool.len {
                ra.pool = tc_resolve_pool_var(pt);
            }
        }

        // Classify `r` into `g_tc_tmp_distinct[dist_base..]` ordered by depth!
        if r == ROOT_STATIC || r == NO_ID {
            ra.cls = 0;
            ra.depth = 0;
        } else {
            var found_idx: i64 = -1;
            if exact {
                var pj: i64 = 0;
                while pj < i {
                    let prev = g_tc_tmp_rargs[ra_base + pj];
                    if prev.cls > 0 && (prev.flags & RGF_EXACT) != 0 && prev.caller_root == r {
                        found_idx = prev.cls - 1;
                        break;
                    }
                    pj += 1;
                }
            }
            if found_idx < 0 {
                let rd = tc_root_depth(r);
                let cur_n = g_tc_tmp_distinct.len - dist_base;
                var ins = cur_n;
                while ins > 0 && tc_root_depth(g_tc_tmp_distinct[dist_base + ins - 1]) > rd {
                    ins -= 1;
                }
                g_tc_tmp_distinct.push(r);
                var sh = cur_n;
                while sh > ins {
                    g_tc_tmp_distinct[dist_base + sh] = g_tc_tmp_distinct[dist_base + sh - 1];
                    sh -= 1;
                }
                g_tc_tmp_distinct[dist_base + ins] = r;
                // Bump earlier members with cls > ins
                var pj: i64 = 0;
                while pj < i {
                    if g_tc_tmp_rargs[ra_base + pj].cls > (ins as i32) {
                        g_tc_tmp_rargs[ra_base + pj].cls += 1;
                    }
                    pj += 1;
                }
                found_idx = ins;
            }
            ra.cls = (found_idx + 1) as i32;
        }
        g_tc_tmp_rargs[ra_base + i] = ra;
        i += 1;
    }

    // Compute `onearr` across all parameters sharing each class (§3.3 OneArrayOf)
    var oi_oa: i64 = 0;
    while oi_oa < nparams && oi_oa < nwritten {
        let ra_oa = g_tc_tmp_rargs[ra_base + oi_oa];
        if ra_oa.cls > 0 && (ra_oa.flags & RGF_EXACT) != 0 &&
           ra_oa.caller_root != ROOT_STATIC && ra_oa.caller_root != NO_ID &&
           ra_oa.caller_root < g_tc_vars.len {
            let rvd_oa = g_tc_vars[ra_oa.caller_root as i64];
            var handled_oa = false;
            if rvd_oa.type_id == NO_ID {
                if rvd_oa.onearr_len == 0 { handled_oa = true; }
            } else if g_ast_types[rvd_oa.type_id as i64].kind == TY_STRUCT {
                let rsi = tc_get_struct_inst(rvd_oa.type_id);
                if rsi != NO_ID && tc_struct_ensure_onearr(rvd_oa.type_id, rsi) {
                    let r_olen = g_tc_sinsts[rsi as i64].onearr_len;
                    if r_olen == 0 {
                        handled_oa = true;
                    } else {
                        var same_cnt: i64 = 0;
                        var same_pt = NO_ID;
                        var sj: i64 = 0;
                        while sj < nparams {
                            if g_tc_tmp_rargs[ra_base + sj].cls == ra_oa.cls {
                                same_cnt += 1;
                                same_pt = g_tc_tmp_types[pt_base + sj];
                            }
                            sj += 1;
                        }
                        if same_cnt == 1 && same_pt != NO_ID {
                            let sp_t = g_ast_types[same_pt as i64];
                            let sp_target = if sp_t.kind == TY_REF && sp_t.sub != NO_ID {
                                tc_load_type(sp_t.sub)
                            } else {
                                same_pt
                            };
                            if sp_target != NO_ID && g_ast_types[sp_target as i64].kind == TY_STRUCT &&
                               tc_get_struct_inst(sp_target) == rsi {
                                g_tc_tmp_rargs[ra_base + oi_oa].onearr_off = g_tc_sinsts[rsi as i64].onearr_off;
                                g_tc_tmp_rargs[ra_base + oi_oa].onearr_len = r_olen;
                                handled_oa = true;
                            }
                        }
                    }
                }
            }
            if !handled_oa {
                let oa_ob = g_tc_tmp_types2.len;
                let oa_vb = g_tc_tmp_vis.len;
                var oj_oa: i64 = 0;
                while oj_oa < nparams {
                    if g_tc_tmp_rargs[ra_base + oj_oa].cls == ra_oa.cls {
                        let pt_j = g_tc_tmp_types[pt_base + oj_oa];
                        if pt_j != NO_ID {
                            tc_array_elems_reached_walk(pt_j, oa_ob, oa_vb);
                        }
                    }
                    oj_oa += 1;
                }
                if g_tc_tmp_vis.len > oa_vb { g_tc_tmp_vis.pop_n(g_tc_tmp_vis.len - oa_vb); }
                let oa_end = g_tc_tmp_types2.len;
                var keep_oa = oa_ob;
                var oai = oa_ob;
                while oai < oa_end {
                    let e_oa = g_tc_tmp_types2[oai];
                    if tc_one_array_of(ra_oa.caller_root, e_oa) {
                        g_tc_tmp_types2[keep_oa] = e_oa;
                        keep_oa += 1;
                    }
                    oai += 1;
                }
                let oa_off = g_tc_type_ids.len as u32;
                let oa_len = (keep_oa - oa_ob) as u32;
                if oa_len > 0 { g_tc_type_ids.append(g_tc_tmp_types2[oa_ob..keep_oa]); }
                if g_tc_tmp_types2.len > oa_ob { g_tc_tmp_types2.pop_n(g_tc_tmp_types2.len - oa_ob); }
                g_tc_tmp_rargs[ra_base + oi_oa].onearr_off = oa_off;
                g_tc_tmp_rargs[ra_base + oi_oa].onearr_len = oa_len;
            }
        }
        oi_oa += 1;
    }

    // Compute lexical environment reach (`EnvReach`, `src/typecheck_calls.h:4160`)
    var env_reach: i32 = 0;
    if (f.flags & FNF_NESTED) != 0 {
        let lfi_v = tc_lookup_local_fn_entry(fn_id);
        if lfi_v >= 0 {
            let ef = g_tc_local_fns[lfi_v].env_frame;
            if ef >= 0 && ef < g_tc_frames.len {
                let next_sb = if ef + 1 < g_tc_frames.len { g_tc_frames[ef + 1].scope_base } else { tc_cur_depth() };
                env_reach = next_sb;
            }
        }
    }
    var fvi_r: i64 = 0;
    while fvi_r < fv_cnt {
        let fvb_r = g_tc_fnvals[fv_base + fvi_r];
        if fvb_r.lex_spec != NO_ID || fvb_r.lex_frame >= 0 {
            let lf_r = fvb_r.lex_frame;
            let open_r = if lf_r < 0 || lf_r + 1 >= (g_tc_frames.len as i32) {
                tc_cur_depth()
            } else {
                g_tc_frames[(lf_r + 1) as i64].scope_base
            };
            if open_r > env_reach { env_reach = open_r; }
        }
        fvi_r += 1;
    }

    // Compute view classes (`HasView`) into `g_tc_tmp_rargs[va_base..va_base+nparams]`
    if can_views {
        var has_fn_param = false;
        var fpi: i64 = 0;
        while fpi < nparams {
            let fpt = g_tc_tmp_types[pt_base + fpi];
            if fpt != NO_ID && g_ast_types[fpt as i64].kind == TY_FN { has_fn_param = true; break; }
            fpi += 1;
        }
        if !has_fn_param {
            i = 0;
            while i < nparams && i < nwritten {
                let pt = g_tc_tmp_types[pt_base + i];
                let av = g_tc_arg_vals[arg_base + i];
                let has_v, hp = tc_arg_held_prov(pt, av, env_reach);
                if has_v {
                    let contents = g_ast_types[pt as i64].sub;
                    let is_h = g_ast_types[contents as i64].kind != TY_SLICE;
                    let hr = tc_roots_root(hp.roots);
                    var va = TcRootArg { cls: 0, caller_root: hr };
                    if hp.roots.len == 0 && hp.roots.unknown { va.flags = va.flags | RGF_UNKNOWN; }
                    if (hp.flags & PRVF_WRITABLE) != 0 && (g_ast_types[contents as i64].flags & TYF_CONST) == 0 {
                        va.flags = va.flags | RGF_WRITABLE;
                    }
                    let hex = tc_roots_exact(hp.roots);
                    if hex { va.flags = va.flags | RGF_EXACT; }
                    if !hp.roots.unknown {
                        var vns_cnt: i64 = 0;
                        var vns_r = ROOT_STATIC;
                        var vnsi: i64 = 0;
                        while vnsi < hp.roots.len {
                            let vnr = tc_roots_get(hp.roots, vnsi).root;
                            if vnr != ROOT_STATIC && vnr != NO_ID {
                                vns_cnt += 1;
                                vns_r = vnr;
                            }
                            vnsi += 1;
                        }
                        if vns_cnt == 1 {
                            va.caller_root = vns_r;
                            va.flags = va.flags | RGF_SINGLE_ROOT;
                        }
                    }
                    if is_h && hex { va.flags = va.flags | RGF_HELD_EXACT; }
                    if (hp.flags & PRVF_BYTEVIEW) != 0 { va.flags = va.flags | RGF_BYTEVIEW; }
                    va.ru_mode = if tc_carries_pool(contents) { hp.ru_mode } else { RU_NONE };
                    if hex && hr != ROOT_STATIC { va.pool = tc_pool_of_root(hr); }
                    var v_gsroot = false;
                    var v_gspointee = false;
                    let c_pt = if !is_h { tc_pointee_of(contents) } else { NO_ID };
                    var hi: i64 = 0;
                    while hi < hp.roots.len {
                        let a = tc_roots_get(hp.roots, hi);
                        if tc_is_grow_shrink_root(a.root) { v_gsroot = true; }
                        if !is_h && (a.flags & RAF_EXACT) == 0 && c_pt != NO_ID && tc_contains_grow_shrink(c_pt) {
                            v_gspointee = true;
                        }
                        hi += 1;
                    }
                    var v_gstaint = false;
                    if !is_h {
                        let tgs, _ = tc_grow_shrink_taint(hp, contents);
                        if tgs != NO_ID { v_gstaint = true; }
                    }
                    if v_gsroot || v_gspointee || v_gstaint {
                        va.flags = va.flags | RGF_GROWSHRINK;
                        if !(hex && tc_is_grow_shrink_root(hr)) {
                            va.flags = va.flags | RGF_GSVIA;
                        } else {
                            let hvd = g_tc_vars[hr as i64];
                            if hvd.type_id != NO_ID {
                                var cached_vgs = false;
                                if g_ast_types[hvd.type_id as i64].kind == TY_STRUCT {
                                    let hgsi = tc_get_struct_inst(hvd.type_id);
                                    if hgsi != NO_ID && tc_struct_ensure_gselems(hvd.type_id, hgsi) {
                                        va.gselems_off = g_tc_sinsts[hgsi as i64].gselems_off;
                                        va.gselems_len = g_tc_sinsts[hgsi as i64].gselems_len;
                                        if va.gselems_len == 0 { va.flags = va.flags | RGF_GSVIA; }
                                        cached_vgs = true;
                                    }
                                }
                                if !cached_vgs {
                                    let obase = g_tc_tmp_types2.len;
                                    let vbase = g_tc_tmp_vis.len;
                                    tc_grow_shrink_elems_walk(hvd.type_id, obase, vbase);
                                    if g_tc_tmp_vis.len > vbase { g_tc_tmp_vis.pop_n(g_tc_tmp_vis.len - vbase); }
                                    let gcnt = g_tc_tmp_types2.len - obase;
                                    if gcnt > 0 {
                                        va.gselems_off = g_tc_type_ids.len as u32;
                                        va.gselems_len = gcnt as u32;
                                        g_tc_type_ids.append(g_tc_tmp_types2[obase..g_tc_tmp_types2.len]);
                                        g_tc_tmp_types2.pop_n(gcnt);
                                    } else {
                                        va.flags = va.flags | RGF_GSVIA;
                                    }
                                }
                            } else {
                                va.gselems_off = hvd.gselems_off;
                                va.gselems_len = hvd.gselems_len;
                                if va.gselems_len == 0 { va.flags = va.flags | RGF_GSVIA; }
                            }
                        }
                        if (v_gsroot || v_gspointee) && tc_roots_all_slotread(hp.roots) {
                            va.flags = va.flags | RGF_SLOTREAD;
                        }
                    }
                    if hr == ROOT_STATIC || hr == NO_ID {
                        va.cls = 0;
                        va.depth = 0;
                    } else {
                        var found_idx: i64 = -1;
                        if hex {
                            var pj: i64 = 0;
                            while pj < nparams {
                                let prev = g_tc_tmp_rargs[ra_base + pj];
                                if prev.cls > 0 && (prev.flags & RGF_EXACT) != 0 && prev.caller_root == hr {
                                    found_idx = prev.cls - 1;
                                    break;
                                }
                                pj += 1;
                            }
                            if found_idx < 0 {
                                pj = 0;
                                while pj < i {
                                    let prev = g_tc_tmp_rargs[va_base + pj];
                                    if prev.cls > 0 && (prev.flags & RGF_EXACT) != 0 && prev.caller_root == hr {
                                        found_idx = prev.cls - 1;
                                        break;
                                    }
                                    pj += 1;
                                }
                            }
                        }
                        if found_idx < 0 {
                            let rd = tc_root_depth(hr);
                            let cur_n = g_tc_tmp_distinct.len - dist_base;
                            var ins = cur_n;
                            while ins > 0 && tc_root_depth(g_tc_tmp_distinct[dist_base + ins - 1]) > rd {
                                ins -= 1;
                            }
                            g_tc_tmp_distinct.push(hr);
                            var sh = cur_n;
                            while sh > ins {
                                g_tc_tmp_distinct[dist_base + sh] = g_tc_tmp_distinct[dist_base + sh - 1];
                                sh -= 1;
                            }
                            g_tc_tmp_distinct[dist_base + ins] = hr;
                            var pj: i64 = 0;
                            while pj < nparams {
                                if g_tc_tmp_rargs[ra_base + pj].cls > (ins as i32) {
                                    g_tc_tmp_rargs[ra_base + pj].cls += 1;
                                }
                                pj += 1;
                            }
                            pj = 0;
                            while pj < i {
                                if g_tc_tmp_rargs[va_base + pj].cls > (ins as i32) {
                                    g_tc_tmp_rargs[va_base + pj].cls += 1;
                                }
                                pj += 1;
                            }
                            found_idx = ins;
                        }
                        va.cls = (found_idx + 1) as i32;
                    }
                    g_tc_tmp_rargs[va_base + i] = va;
                }
                i += 1;
            }
        }
    }

    // Compute relative depth keys (`depthkey`) so equal depths vs strict outlives order are distinguished
    let ndist = g_tc_tmp_distinct.len - dist_base;
    var rank: i32 = 0;
    var k:    i64 = 0;
    while k < ndist {
        let dr = g_tc_tmp_distinct[dist_base + k];
        let d = tc_root_depth(dr);
        if is_ext || d == 0 {
            g_tc_tmp_dkeys.push(0);
        } else if d <= env_reach {
            g_tc_tmp_dkeys.push(d);
        } else {
            if k == 0 || tc_root_depth(g_tc_tmp_distinct[dist_base + k - 1]) != d {
                rank += 1;
            }
            g_tc_tmp_dkeys.push(-rank);
        }
        k += 1;
    }
    i = 0;
    while i < nparams {
        let cls = g_tc_tmp_rargs[ra_base + i].cls;
        if cls > 0 {
            let idx = (cls - 1) as i64;
            g_tc_tmp_rargs[ra_base + i].depth = tc_root_depth(g_tc_tmp_distinct[dist_base + idx]);
            g_tc_tmp_rargs[ra_base + i].depthkey = g_tc_tmp_dkeys[dkey_base + idx];
        }
        let vcls = g_tc_tmp_rargs[va_base + i].cls;
        if vcls > 0 {
            let vidx = (vcls - 1) as i64;
            g_tc_tmp_rargs[va_base + i].depth = tc_root_depth(g_tc_tmp_distinct[dist_base + vidx]);
            g_tc_tmp_rargs[va_base + i].depthkey = g_tc_tmp_dkeys[dkey_base + vidx];
        }
        // Link a SC_ROOT component argument (e.g. `pool.items` element, directly or via pool class) to its owner root parameter (§3.3)
        let ra_i = g_tc_tmp_rargs[ra_base + i];
        let comp_src = if (ra_i.flags & RGF_EXACT) != 0 && ra_i.caller_root != ROOT_STATIC &&
                          ra_i.caller_root < g_tc_vars.len && g_tc_vars[ra_i.caller_root as i64].comp_owner != NO_ID {
            ra_i.caller_root
        } else if ra_i.pool != NO_ID && ra_i.pool < g_tc_vars.len && g_tc_vars[ra_i.pool as i64].comp_owner != NO_ID {
            ra_i.pool
        } else {
            NO_ID
        };
        if comp_src != NO_ID {
            let own_r = g_tc_vars[comp_src as i64].comp_owner;
            let own_f = g_tc_vars[comp_src as i64].comp_field;
            var pj: i64 = 0;
            while pj < nparams {
                if pj != i {
                    let ra_p = g_tc_tmp_rargs[ra_base + pj];
                    if ((ra_p.flags & RGF_EXACT) != 0 && ra_p.caller_root == own_r) || ra_p.pool == own_r {
                        g_tc_tmp_rargs[ra_base + i].owner_param = pj as i32;
                        g_tc_tmp_rargs[ra_base + i].owner_field = own_f;
                        break;
                    }
                }
                pj += 1;
            }
        }
        i += 1;
    }

    // Compute `RGF_CONCRETE` and `via_head` across call-site frames (`src/typecheck_calls.h:2946-2985`)
    var owner_sp = NO_ID;
    var ext_mix = false;
    i = 0;
    while i < nparams && i < nwritten {
        let ar_r = g_tc_tmp_rargs[ra_base + i].caller_root;
        let pt_i = g_tc_tmp_types[pt_base + i];
        let is_fat = ar_r != NO_ID && ar_r != ROOT_STATIC && pt_i != NO_ID &&
                     g_ast_types[pt_i as i64].kind == TY_REF && g_ast_types[pt_i as i64].storage < 0 &&
                     g_ast_types[pt_i as i64].sub != NO_ID &&
                     (tc_class_of(g_ast_types[pt_i as i64].sub) == SC_RESIZABLE ||
                      tc_class_of(g_ast_types[pt_i as i64].sub) == SC_ROOT);
        if is_fat {
            var cls_sp = NO_ID;
            var fi_c = (g_tc_frames.len - 1) as i32;
            while fi_c >= 0 && cls_sp == NO_ID {
                let fsp = g_tc_frames[fi_c as i64].spec_id;
                if fsp != NO_ID {
                    let sp_c = g_tc_specs[fsp as i64];
                    var pj_c: u32 = 0;
                    while pj_c < sp_c.params_len {
                        let pvid_c = g_tc_var_ids[(sp_c.params_off + pj_c) as i64];
                        let pr_c = tc_roots_root(g_tc_vars[pvid_c as i64].ref_prov.roots);
                        if tc_projected_from(ar_r, pr_c) {
                            cls_sp = fsp;
                            break;
                        }
                        pj_c += 1;
                    }
                }
                fi_c -= 1;
            }
            if cls_sp != NO_ID {
                if owner_sp != NO_ID && cls_sp != owner_sp { ext_mix = true; }
                owner_sp = cls_sp;
            }
        }
        i += 1;
    }
    if owner_sp != NO_ID && !ext_mix {
        i = 0;
        while i < nparams && i < nwritten {
            let ar_r = g_tc_tmp_rargs[ra_base + i].caller_root;
            let pt_i = g_tc_tmp_types[pt_base + i];
            let is_fat = ar_r != NO_ID && ar_r != ROOT_STATIC && pt_i != NO_ID &&
                         g_ast_types[pt_i as i64].kind == TY_REF && g_ast_types[pt_i as i64].storage < 0 &&
                         g_ast_types[pt_i as i64].sub != NO_ID &&
                         (tc_class_of(g_ast_types[pt_i as i64].sub) == SC_RESIZABLE ||
                          tc_class_of(g_ast_types[pt_i as i64].sub) == SC_ROOT);
            if is_fat && ar_r < g_tc_vars.len {
                var is_cls_arg = false;
                var fi_c = (g_tc_frames.len - 1) as i32;
                while fi_c >= 0 && !is_cls_arg {
                    let fsp = g_tc_frames[fi_c as i64].spec_id;
                    if fsp != NO_ID {
                        let sp_c = g_tc_specs[fsp as i64];
                        var pj_c: u32 = 0;
                        while pj_c < sp_c.params_len {
                            let pvid_c = g_tc_var_ids[(sp_c.params_off + pj_c) as i64];
                            let pr_c = tc_roots_root(g_tc_vars[pvid_c as i64].ref_prov.roots);
                            if tc_projected_from(ar_r, pr_c) { is_cls_arg = true; break; }
                            pj_c += 1;
                        }
                    }
                    fi_c -= 1;
                }
                if !is_cls_arg {
                    let osp = g_tc_vars[ar_r as i64].owner_spec;
                    if osp == NO_ID || !tc_spec_within(osp, owner_sp) { ext_mix = true; }
                }
            }
            i += 1;
        }
    }
    i = 0;
    while i < nparams && i < nwritten {
        let ar_r = g_tc_tmp_rargs[ra_base + i].caller_root;
        if ar_r != NO_ID && ar_r != ROOT_STATIC && ar_r < g_tc_vars.len {
            var cls_sp = NO_ID;
            var cls_pj: i32 = -1;
            var fi_c = (g_tc_frames.len - 1) as i32;
            while fi_c >= 0 && cls_sp == NO_ID {
                let fsp = g_tc_frames[fi_c as i64].spec_id;
                if fsp != NO_ID {
                    let sp_c = g_tc_specs[fsp as i64];
                    var pj_c: u32 = 0;
                    while pj_c < sp_c.params_len {
                        let pvid_c = g_tc_var_ids[(sp_c.params_off + pj_c) as i64];
                        let pr_c = tc_roots_root(g_tc_vars[pvid_c as i64].ref_prov.roots);
                        if tc_projected_from(ar_r, pr_c) {
                            cls_sp = fsp;
                            cls_pj = pj_c as i32;
                            break;
                        }
                        pj_c += 1;
                    }
                }
                fi_c -= 1;
            }
            if cls_sp != NO_ID {
                if !ext_mix { g_tc_tmp_rargs[ra_base + i].flags = g_tc_tmp_rargs[ra_base + i].flags | RGF_CONCRETE; }
                let vid_via = g_tc_rarg_vias.len as u32;
                g_tc_rarg_vias.push(TcRootVia {
                    spec_id:   cls_sp,
                    param_idx: cls_pj,
                    next:      g_tc_tmp_rargs[ra_base + i].via_head,
                });
                g_tc_tmp_rargs[ra_base + i].via_head = vid_via;
            } else {
                let rvd_c = g_tc_vars[ar_r as i64];
                let ok_conc = ((rvd_c.flags & VF_ISGLOBAL) != 0 || rvd_c.owner_spec != NO_ID) &&
                              (owner_sp == NO_ID || (!ext_mix && rvd_c.owner_spec != NO_ID && tc_spec_within(rvd_c.owner_spec, owner_sp)));
                if ok_conc { g_tc_tmp_rargs[ra_base + i].flags = g_tc_tmp_rargs[ra_base + i].flags | RGF_CONCRETE; }
            }
        }
        i += 1;
    }

    if g_tc_tmp_distinct.len > dist_base { g_tc_tmp_distinct.pop_n(g_tc_tmp_distinct.len - dist_base); }
    if g_tc_tmp_dkeys.len > dkey_base { g_tc_tmp_dkeys.pop_n(g_tc_tmp_dkeys.len - dkey_base); }
    return ra_base;
}

fn tc_projected_from(root: u32, base: u32) -> bool {
    if base == NO_ID || base == ROOT_STATIC { return false; }
    var r = root;
    while r != NO_ID && r != ROOT_STATIC && r < g_tc_vars.len {
        if r == base { return true; }
        r = g_tc_vars[r as i64].comp_owner;
    }
    return false;
}

fn tc_spec_within(s: u32, p: u32) -> bool {
    var cur = s;
    while cur != NO_ID && cur < g_tc_specs.len {
        if cur == p { return true; }
        cur = g_tc_specs[cur as i64].lex_parent;
    }
    return false;
}

fn tc_merge_spec_root_args(spec_id: u32, ra_base: i64, nparams: i64, rootsok: bool) {
    let sp = g_tc_specs[spec_id as i64];
    var i: i64 = 0;
    while i < nparams && (i as u32) < sp.rootargs_len {
        let sidx = sp.rootargs_off + i;
        let incoming = g_tc_tmp_rargs[ra_base + i];
        if (incoming.flags & RGF_EXACT) == 0 {
            g_tc_root_args[sidx].flags = g_tc_root_args[sidx].flags & (~RGF_EXACT);
        }
        if !rootsok || (incoming.flags & RGF_CONCRETE) == 0 {
            g_tc_root_args[sidx].flags = g_tc_root_args[sidx].flags & (~RGF_CONCRETE);
        }
        var vc = incoming.via_head;
        while vc != NO_ID {
            let ve = g_tc_rarg_vias[vc as i64];
            var dup = false;
            var sc = g_tc_root_args[sidx].via_head;
            while sc != NO_ID {
                let se = g_tc_rarg_vias[sc as i64];
                if se.spec_id == ve.spec_id && se.param_idx == ve.param_idx { dup = true; break; }
                sc = se.next;
            }
            if !dup {
                let nid_v = g_tc_rarg_vias.len as u32;
                g_tc_rarg_vias.push(TcRootVia {
                    spec_id:   ve.spec_id,
                    param_idx: ve.param_idx,
                    next:      g_tc_root_args[sidx].via_head,
                });
                g_tc_root_args[sidx].via_head = nid_v;
            }
            vc = ve.next;
        }
        if rootsok && (i as u32) < sp.views_len {
            let vidx = sp.views_off + i;
            if (g_tc_tmp_rargs[ra_base + nparams + i].flags & RGF_EXACT) == 0 {
                g_tc_root_args[vidx].flags = g_tc_root_args[vidx].flags & (~RGF_EXACT);
            }
        }
        i += 1;
    }
}

fn tc_settle_param_root_exactness() {
    var changed = true;
    while changed {
        changed = false;
        var si: i64 = 0;
        while si < g_tc_specs.len {
            let sp = g_tc_specs[si];
            var ri: u32 = 0;
            while ri < sp.rootargs_len {
                let ridx = (sp.rootargs_off + ri) as i64;
                if (g_tc_root_args[ridx].flags & RGF_CONCRETE) != 0 {
                    var vc = g_tc_root_args[ridx].via_head;
                    while vc != NO_ID {
                        let ve = g_tc_rarg_vias[vc as i64];
                        if ve.spec_id != NO_ID && ve.spec_id < g_tc_specs.len {
                            let psp = g_tc_specs[ve.spec_id as i64];
                            if ve.param_idx < 0 || (ve.param_idx as u32) >= psp.rootargs_len {
                                g_tc_root_args[ridx].flags = g_tc_root_args[ridx].flags & (~RGF_CONCRETE);
                                changed = true;
                                break;
                            }
                            let pra = g_tc_root_args[(psp.rootargs_off + (ve.param_idx as u32)) as i64];
                            if (pra.flags & RGF_CONCRETE) == 0 || (pra.flags & RGF_EXACT) == 0 {
                                g_tc_root_args[ridx].flags = g_tc_root_args[ridx].flags & (~RGF_CONCRETE);
                                changed = true;
                                break;
                            }
                        }
                        vc = ve.next;
                    }
                }
                ri += 1;
            }
            si += 1;
        }
    }
}

fn tc_root_args_match(spec_id: u32, ra_base: i64, nparams: i64) -> bool {
    let sp = g_tc_specs[spec_id as i64];
    if sp.rootargs_len != nparams || sp.views_len != nparams { return false; }
    // Even a back edge must satisfy `onearray` for every parameter class (§3.3, §7.8)
    var oi_ch: i64 = 0;
    while oi_ch < nparams {
        let sa_o = g_tc_root_args[sp.rootargs_off + oi_ch];
        if sa_o.onearr_len > 0 {
            let sb_o = g_tc_tmp_rargs[ra_base + oi_ch];
            if !(sa_o.onearr_off == sb_o.onearr_off && sa_o.onearr_len == sb_o.onearr_len) {
                var oe: u32 = 0;
                while oe < sa_o.onearr_len {
                    let ot = g_tc_type_ids[(sa_o.onearr_off + oe) as i64];
                    var has_oa = false;
                    var of: u32 = 0;
                    while of < sb_o.onearr_len {
                        if tc_type_eq(ot, g_tc_type_ids[(sb_o.onearr_off + of) as i64]) {
                            has_oa = true;
                            break;
                        }
                        of += 1;
                    }
                    if !has_oa { return false; }
                    oe += 1;
                }
            }
        }
        oi_ch += 1;
    }
    // Recursive back-edges reuse in-progress spec regardless of root classes (§7.8)
    if (sp.flags & SPF_INPROGRESS) != 0 { return true; }
    let key_mask: u16 = RGF_WRITABLE | RGF_HELD_EXACT | RGF_GROWSHRINK | RGF_GSVIA |
                        RGF_SLOTREAD | RGF_UNKNOWN | RGF_BYTEVIEW | RGF_IS_HOLDER | RGF_IS_NULL;
    var i: i64 = 0;
    while i < nparams {
        let a = g_tc_root_args[sp.rootargs_off + i];
        let b = g_tc_tmp_rargs[ra_base + i];
        if a.cls != b.cls || a.depthkey != b.depthkey || a.ru_mode != b.ru_mode || a.pool != b.pool ||
           a.owner_param != b.owner_param || a.owner_field != b.owner_field {
            return false;
        }
        if (a.flags & key_mask) != (b.flags & key_mask) { return false; }
        if a.gselems_len != b.gselems_len { return false; }
        if a.gselems_off != b.gselems_off {
            var gi: u32 = 0;
            while gi < a.gselems_len {
                if !tc_type_eq(g_tc_type_ids[(a.gselems_off + gi) as i64],
                               g_tc_type_ids[(b.gselems_off + gi) as i64]) {
                    return false;
                }
                gi += 1;
            }
        }
        if a.onearr_len != b.onearr_len { return false; }
        if a.onearr_off != b.onearr_off {
            var oi_m: u32 = 0;
            while oi_m < a.onearr_len {
                if !tc_type_eq(g_tc_type_ids[(a.onearr_off + oi_m) as i64],
                               g_tc_type_ids[(b.onearr_off + oi_m) as i64]) {
                    return false;
                }
                oi_m += 1;
            }
        }
        let va = g_tc_root_args[sp.views_off + i];
        let vb = g_tc_tmp_rargs[ra_base + nparams + i];
        if va.cls != vb.cls || va.depthkey != vb.depthkey || va.ru_mode != vb.ru_mode || va.pool != vb.pool {
            return false;
        }
        if va.cls >= 0 && (va.flags & key_mask) != (vb.flags & key_mask) { return false; }
        i += 1;
    }
    return true;
}

fn tc_commit_root_args(spec_id: u32, ra_base: i64, nparams: i64) {
    let off = g_tc_root_args.len as u32;
    var i: i64 = 0;
    while i < nparams {
        g_tc_root_args.push(g_tc_tmp_rargs[ra_base + i]);
        i += 1;
    }
    let voff = g_tc_root_args.len as u32;
    i = 0;
    while i < nparams {
        g_tc_root_args.push(g_tc_tmp_rargs[ra_base + nparams + i]);
        i += 1;
    }
    g_tc_specs[spec_id as i64].rootargs_off = off;
    g_tc_specs[spec_id as i64].rootargs_len = nparams as u32;
    g_tc_specs[spec_id as i64].views_off = voff;
    g_tc_specs[spec_id as i64].views_len = nparams as u32;
}

// Allocate synthetic class roots (`VF_POOLCLASS`) for `spec_id`'s parameters and wire
// parameter `ref_prov` / `contents` to their class roots (`src/typecheck_calls.h:4420-4505`).
fn tc_setup_spec_class_roots(spec_id: u32) {
    let sp = g_tc_specs[spec_id as i64];
    let nparams = sp.params_len as i64;
    if nparams == 0 || sp.rootargs_len < nparams { return; }

    var max_cls: i32 = 0;
    var i:       i64 = 0;
    while i < nparams {
        let c = g_tc_root_args[sp.rootargs_off + i].cls;
        if c > max_cls { max_cls = c; }
        if i < sp.views_len {
            let vc = g_tc_root_args[sp.views_off + i].cls;
            if vc > max_cls { max_cls = vc; }
        }
        i += 1;
    }
    let cbase = g_tc_tmp_cls_vars.len;
    var ci: i32 = 0;
    while ci <= max_cls {
        g_tc_tmp_cls_vars.push(NO_ID);
        ci += 1;
    }
    // On Round 2+ of a recursive cycle, reuse the exact same class root VarIds!
    if sp.classroots_len > 0 {
        var ri_re: u32 = 0;
        while ri_re < sp.classroots_len && ((ri_re + 1) as i32) <= max_cls {
            let ex_cr = g_tc_var_ids[(sp.classroots_off + ri_re) as i64];
            g_tc_tmp_cls_vars[cbase + (ri_re + 1)] = ex_cr;
            if ex_cr != NO_ID && ex_cr < g_tc_vars.len {
                tc_roots_clear(g_tc_vars[ex_cr as i64].contents);
                g_tc_vars[ex_cr as i64].flags = g_tc_vars[ex_cr as i64].flags & (~VF_STOREDINTO);
                g_tc_vars[ex_cr as i64].held_holder = NO_ID;
                g_tc_vars[ex_cr as i64].held_slice = NO_ID;
                g_tc_vars[ex_cr as i64].onearr_off = 0;
                g_tc_vars[ex_cr as i64].onearr_len = 0;
            }
            ri_re += 1;
        }
    }

    i = 0;
    while i < nparams {
        let vid = g_tc_var_ids[sp.params_off + i];
        let pty = g_tc_type_ids[sp.argtypes_off + i];
        let ra = g_tc_root_args[sp.rootargs_off + i];
        let is_rs = pty != NO_ID && tc_is_ref_or_slice(pty);
        let holder = pty != NO_ID && !is_rs && tc_holds_plain_ref(pty);
        if !is_rs && !holder {
            i += 1;
            continue;
        }
        if (ra.flags & RGF_UNKNOWN) != 0 {
            tc_roots_set_unknown(g_tc_vars[vid as i64].ref_prov.roots);
            g_tc_vars[vid as i64].flags = g_tc_vars[vid as i64].flags | VF_REFROOTKNOWN;
            if holder { tc_roots_set_unknown(g_tc_vars[vid as i64].contents); }
            i += 1;
            continue;
        }
        var cr = ROOT_STATIC;
        if ra.cls > 0 {
            let slot = cbase + ra.cls;
            if g_tc_tmp_cls_vars[slot] == NO_ID {
                let cr_id = g_tc_vars.len as u32;
                let vd = g_tc_vars[vid as i64];
                var cr_fl: u32 = VF_POOLCLASS | VF_ASSIGNED | VF_MAYBEASSIGNED;
                if (ra.flags & RGF_GROWSHRINK) != 0 { cr_fl = cr_fl | VF_GROWSHRINK; }
                if (ra.flags & RGF_GSVIA) != 0 { cr_fl = cr_fl | VF_GSVIA; }
                var cr_fl2: u8 = if is_rs { VF2_TRUE_POOLCLASS } else { 0 };
                var cr_why = AstSpan {};
                var heir_of = NO_ID;
                if ra.caller_root != NO_ID && ra.caller_root != ROOT_STATIC && ra.caller_root < g_tc_vars.len {
                    let pvd = g_tc_vars[ra.caller_root as i64];
                    if (ra.flags & RGF_EXACT) != 0 {
                        if pvd.class_from == NO_ID || (pvd.flags2 & VF2_TRUE_POOLCLASS) != 0 {
                            cr_fl2 = cr_fl2 | VF2_THREADED;
                        } else if (pvd.flags2 & VF2_THREADED) != 0 {
                            cr_fl2 = cr_fl2 | (pvd.flags2 & (VF2_THREADED | VF2_UNTHREADED | VF2_THREAD_BOUNDED));
                            cr_why = pvd.thread_why;
                            if (pvd.flags2 & VF2_UNTHREADED) == 0 { heir_of = ra.caller_root; }
                        }
                    } else if (ra.flags & RGF_SINGLE_ROOT) != 0 {
                        let p_ok = if pvd.class_from == NO_ID {
                            !tc_is_class_root(ra.caller_root) || pvd.depth == 0
                        } else if (pvd.flags2 & VF2_TRUE_POOLCLASS) != 0 {
                            true
                        } else if (ra.flags & RGF_IS_HOLDER) != 0 {
                            (pvd.flags2 & VF2_THREADED) != 0 && (pvd.flags2 & VF2_UNTHREADED) == 0
                        } else {
                            (pvd.flags2 & VF2_THREADED) != 0 &&
                            (pvd.flags2 & (VF2_UNTHREADED | VF2_THREAD_BOUNDED)) == 0
                        };
                        if p_ok {
                            cr_fl2 = cr_fl2 | VF2_THREADED | VF2_THREAD_BOUNDED;
                            if (pvd.flags2 & VF2_THREADED) != 0 && (pvd.flags2 & VF2_UNTHREADED) == 0 {
                                heir_of = ra.caller_root;
                            }
                        }
                    }
                }
                g_tc_vars.push(TcVar {
                    name:        vd.name,
                    fileidx:     vd.fileidx,
                    line:        vd.line,
                    col:         vd.col,
                    flags:       cr_fl,
                    flags2:      cr_fl2,
                    depth:       ra.depth,
                    owner_spec:  NO_ID, // Lives outside this activation so returns can reference it!
                    class_from:  ra.caller_root,
                    class_pool:  ra.pool,
                    gselems_off: ra.gselems_off,
                    gselems_len: ra.gselems_len,
                    onearr_off:  ra.onearr_off,
                    onearr_len:  ra.onearr_len,
                    class_idx:   ra.cls,
                    thread_why:  cr_why,
                });
                g_tc_tmp_cls_vars[slot] = cr_id;
                if (cr_fl2 & VF2_THREADED) != 0 { g_tc_threaded_vars.push(cr_id); }
                if heir_of != NO_ID { tc_add_thread_heir(heir_of, cr_id); }
            }
            cr = g_tc_tmp_cls_vars[slot];
            if ra.pool == NO_ID { g_tc_vars[cr as i64].class_pool = NO_ID; }
            if !is_rs {
                g_tc_vars[cr as i64].flags2 = g_tc_vars[cr as i64].flags2 & (~VF2_TRUE_POOLCLASS);
            } else {
                let pt_pc = g_ast_types[pty as i64];
                let ok_pool_ty = pt_pc.kind == TY_REF && pt_pc.sub != NO_ID &&
                                 (tc_class_of(pt_pc.sub) == SC_RESIZABLE ||
                                  (tc_class_of(pt_pc.sub) == SC_ROOT && tc_needs_cycle_stack(pt_pc.sub)));
                if !ok_pool_ty || (ra.flags & RGF_EXACT) == 0 {
                    g_tc_vars[cr as i64].flags2 = g_tc_vars[cr as i64].flags2 & (~VF2_TRUE_POOLCLASS);
                }
            }
            if g_tc_vars[cr as i64].onearr_len == 0 && ra.onearr_len > 0 {
                g_tc_vars[cr as i64].onearr_off = ra.onearr_off;
                g_tc_vars[cr as i64].onearr_len = ra.onearr_len;
            }
            // Record `classreach` (what this class's parameter types reach through refs)
            let cr_base = g_tc_tmp_types2.len;
            tc_reached_through_refs_list(pty, cr_base);
            if g_tc_tmp_types2.len > cr_base {
                let old_off = g_tc_vars[cr as i64].creach_off;
                let old_len = g_tc_vars[cr as i64].creach_len;
                let new_off = g_tc_type_ids.len as u32;
                var oi: u32 = 0;
                while oi < old_len {
                    g_tc_type_ids.push(g_tc_type_ids[(old_off + oi) as i64]);
                    oi += 1;
                }
                var ni = cr_base;
                while ni < g_tc_tmp_types2.len {
                    let nt = g_tc_tmp_types2[ni];
                    var dup = false;
                    var ci_d: u32 = 0;
                    while ci_d < (g_tc_type_ids.len as u32) - new_off {
                        if tc_type_eq(g_tc_type_ids[(new_off + ci_d) as i64], nt) { dup = true; break; }
                        ci_d += 1;
                    }
                    if !dup { g_tc_type_ids.push(nt); }
                    ni += 1;
                }
                g_tc_vars[cr as i64].creach_off = new_off;
                g_tc_vars[cr as i64].creach_len = (g_tc_type_ids.len as u32) - new_off;
                g_tc_tmp_types2.pop_n(g_tc_tmp_types2.len - cr_base);
            }
        }
        let is_wr = (ra.flags & RGF_WRITABLE) != 0;
        let is_bv = (ra.flags & RGF_BYTEVIEW) != 0;
        let is_sr = (ra.flags & RGF_SLOTREAD) != 0;
        if is_rs {
            var rprov = TcProv {
                flags:   (if is_wr { PRVF_WRITABLE } else { 0 }) | (if is_bv { PRVF_BYTEVIEW } else { 0 }),
                ru_mode: ra.ru_mode,
            };
            if (ra.flags & RGF_IS_NULL) == 0 {
                tc_roots_set(rprov.roots, cr, true, NO_ID, is_sr);
            }
            g_tc_vars[vid as i64].ref_prov = rprov;
            g_tc_vars[vid as i64].flags = g_tc_vars[vid as i64].flags | VF_REFROOTKNOWN;
            if is_bv && cr != ROOT_STATIC {
                g_tc_vars[cr as i64].flags = g_tc_vars[cr as i64].flags | VF_CONTENTBYTEVIEW;
            }
        } else {
            // Holder parameter: contents bounded by class root `cr`
            let hex = (ra.flags & RGF_HELD_EXACT) != 0;
            var hroots = TcRoots {};
            tc_roots_set(hroots, cr, hex, NO_ID, is_sr);
            g_tc_vars[vid as i64].ref_prov.roots = hroots;
            g_tc_vars[vid as i64].flags = g_tc_vars[vid as i64].flags | VF_REFROOTKNOWN;
            let was_stored = (g_tc_vars[vid as i64].flags & VF_STOREDINTO) != 0;
            let st_first = g_tc_stores.len;
            tc_record_store(vid, hroots, is_bv, NO_ID, NO_ID, pty, NO_ID, false, false, false);
            if !was_stored {
                g_tc_vars[vid as i64].flags = g_tc_vars[vid as i64].flags & (~VF_STOREDINTO);
            }
            if !hex {
                var sk = st_first;
                while sk < g_tc_stores.len {
                    g_tc_stores[sk].flags = g_tc_stores[sk].flags | SEF_INCOMING;
                    sk += 1;
                }
            }
            if is_bv {
                g_tc_vars[vid as i64].flags = g_tc_vars[vid as i64].flags | VF_CONTENTBYTEVIEW;
            }
        }
        i += 1;
    }

    // Wire view classes (`held_holder` / `held_slice`) for `HasView` parameters
    i = 0;
    while i < nparams && i < sp.views_len {
        let va = g_tc_root_args[sp.views_off + i];
        if va.cls >= 0 {
            let vid = g_tc_var_ids[sp.params_off + i];
            let pty = g_tc_type_ids[sp.argtypes_off + i];
            let sub = g_ast_types[pty as i64].sub;
            var vr = ROOT_STATIC;
            if va.cls > 0 {
                let vslot = cbase + va.cls;
                if g_tc_tmp_cls_vars[vslot] == NO_ID {
                    let vcr_id = g_tc_vars.len as u32;
                    let vd = g_tc_vars[vid as i64];
                    var vcr_fl: u32 = VF_POOLCLASS | VF_ASSIGNED | VF_MAYBEASSIGNED;
                    if (va.flags & RGF_GROWSHRINK) != 0 { vcr_fl = vcr_fl | VF_GROWSHRINK; }
                    if (va.flags & RGF_GSVIA) != 0 { vcr_fl = vcr_fl | VF_GSVIA; }
                    if (va.flags & RGF_BYTEVIEW) != 0 { vcr_fl = vcr_fl | VF_CONTENTBYTEVIEW; }
                    var vcr_fl2: u8 = 0;
                    if va.caller_root != NO_ID && va.caller_root != ROOT_STATIC && va.caller_root < g_tc_vars.len {
                        let vpvd = g_tc_vars[va.caller_root as i64];
                        if (va.flags & RGF_EXACT) != 0 {
                            if vpvd.class_from == NO_ID || (vpvd.flags2 & VF2_TRUE_POOLCLASS) != 0 {
                                vcr_fl2 = vcr_fl2 | VF2_THREADED;
                            } else if (vpvd.flags2 & VF2_THREADED) != 0 {
                                vcr_fl2 = vcr_fl2 | (vpvd.flags2 & (VF2_THREADED | VF2_UNTHREADED | VF2_THREAD_BOUNDED));
                            }
                        } else if (va.flags & RGF_SINGLE_ROOT) != 0 {
                            let vp_ok = if vpvd.class_from == NO_ID {
                                !tc_is_class_root(va.caller_root) || vpvd.depth == 0
                            } else if (vpvd.flags2 & VF2_TRUE_POOLCLASS) != 0 {
                                true
                            } else {
                                (vpvd.flags2 & VF2_THREADED) != 0 &&
                                (vpvd.flags2 & (VF2_UNTHREADED | VF2_THREAD_BOUNDED)) == 0
                            };
                            if vp_ok { vcr_fl2 = vcr_fl2 | VF2_THREADED | VF2_THREAD_BOUNDED; }
                        }
                    }
                    g_tc_vars.push(TcVar {
                        name:        vd.name,
                        fileidx:     vd.fileidx,
                        line:        vd.line,
                        col:         vd.col,
                        flags:       vcr_fl,
                        flags2:      vcr_fl2,
                        depth:       va.depth,
                        owner_spec:  NO_ID,
                        class_from:  va.caller_root,
                        class_pool:  va.pool,
                        gselems_off: va.gselems_off,
                        gselems_len: va.gselems_len,
                        class_idx:   va.cls,
                    });
                    if (vcr_fl2 & VF2_THREADED) != 0 { g_tc_threaded_vars.push(vcr_id); }
                    g_tc_tmp_cls_vars[vslot] = vcr_id;
                }
                vr = g_tc_tmp_cls_vars[vslot];
                g_tc_vars[vr as i64].flags2 = g_tc_vars[vr as i64].flags2 & (~VF2_TRUE_POOLCLASS);
                if va.pool == NO_ID { g_tc_vars[vr as i64].class_pool = NO_ID; }
                let cr_base = g_tc_tmp_types2.len;
                tc_reached_through_refs_list(sub, cr_base);
                if g_tc_tmp_types2.len > cr_base {
                    let old_off = g_tc_vars[vr as i64].creach_off;
                    let old_len = g_tc_vars[vr as i64].creach_len;
                    let new_off = g_tc_type_ids.len as u32;
                    var oi: u32 = 0;
                    while oi < old_len { g_tc_type_ids.push(g_tc_type_ids[(old_off + oi) as i64]); oi += 1; }
                    var ni = cr_base;
                    while ni < g_tc_tmp_types2.len { g_tc_type_ids.push(g_tc_tmp_types2[ni]); ni += 1; }
                    g_tc_vars[vr as i64].creach_off = new_off;
                    g_tc_vars[vr as i64].creach_len = (g_tc_type_ids.len as u32) - new_off;
                    g_tc_tmp_types2.pop_n(g_tc_tmp_types2.len - cr_base);
                }
            }
            let slot_cr = tc_roots_root(g_tc_vars[vid as i64].ref_prov.roots);
            if slot_cr != ROOT_STATIC && slot_cr != NO_ID && slot_cr < g_tc_vars.len {
                let is_h = g_ast_types[sub as i64].kind != TY_SLICE;
                let has_already = if is_h { g_tc_vars[slot_cr as i64].held_holder != NO_ID }
                                  else { g_tc_vars[slot_cr as i64].held_slice != NO_ID };
                if !has_already {
                    let h_id = g_tc_vars.len as u32;
                    let vd = g_tc_vars[vid as i64];
                    var h_fl: u32 = VF_ASSIGNED | VF_MAYBEASSIGNED | VF_REFROOTKNOWN;
                    if (va.flags & RGF_BYTEVIEW) != 0 { h_fl = h_fl | VF_CONTENTBYTEVIEW; }
                    var hvar = TcVar {
                        name:       vd.name,
                        type_id:    sub,
                        fileidx:    vd.fileidx,
                        line:       vd.line,
                        col:        vd.col,
                        flags:      h_fl,
                        depth:      vd.depth,
                        owner_spec: spec_id,
                    };
                    if is_h {
                        if (va.flags & RGF_UNKNOWN) != 0 {
                            tc_roots_set_unknown(hvar.contents);
                        } else {
                            tc_roots_set(hvar.contents, vr, (va.flags & RGF_HELD_EXACT) != 0, NO_ID, false);
                        }
                        g_tc_vars.push(hvar);
                        g_tc_vars[slot_cr as i64].held_holder = h_id;
                    } else {
                        if (va.flags & RGF_UNKNOWN) != 0 {
                            tc_roots_set_unknown(hvar.ref_prov.roots);
                        } else {
                            tc_roots_set(hvar.ref_prov.roots, vr, true, NO_ID, (va.flags & RGF_SLOTREAD) != 0);
                        }
                        hvar.ref_prov.flags = (if (va.flags & RGF_WRITABLE) != 0 { PRVF_WRITABLE } else { 0 }) |
                                              (if (va.flags & RGF_BYTEVIEW) != 0 { PRVF_BYTEVIEW } else { 0 });
                        hvar.ref_prov.ru_mode = va.ru_mode;
                        g_tc_vars.push(hvar);
                        g_tc_vars[slot_cr as i64].held_slice = h_id;
                    }
                }
            }
        }
        i += 1;
    }

    // Record classroots slice on TcFnSpec (preserve existing slice on Round 2+ reuse)
    var croff = sp.classroots_off;
    if sp.classroots_len == 0 {
        croff = g_tc_var_ids.len as u32;
        ci = 1;
        while ci <= max_cls {
            g_tc_var_ids.push(g_tc_tmp_cls_vars[cbase + ci]);
            ci += 1;
        }
        g_tc_specs[spec_id as i64].classroots_off = croff;
        g_tc_specs[spec_id as i64].classroots_len = max_cls as u32;
    }
    g_tc_tmp_cls_vars.pop_n(g_tc_tmp_cls_vars.len - cbase);

    // Wire any SC_ROOT component parameter (`owner_param >= 0`) directly to its owner class root's component!
    i = 0;
    while i < nparams {
        let ra = g_tc_root_args[sp.rootargs_off + i];
        if ra.owner_param >= 0 && ra.owner_field >= 0 && ra.owner_param < nparams {
            let opi = ra.owner_param as i64;
            let ora = g_tc_root_args[sp.rootargs_off + opi];
            let opty = g_tc_type_ids[sp.argtypes_off + opi];
            if ora.cls > 0 && (ora.cls as u32) <= (max_cls as u32) {
                let ocr = g_tc_var_ids[(croff + ((ora.cls - 1) as u32)) as i64];
                if ocr != NO_ID && ocr < g_tc_vars.len {
                    if g_tc_vars[ocr as i64].comps_len == 0 {
                        tc_alloc_root_components_for(ocr, opty);
                    }
                    let ocvd = g_tc_vars[ocr as i64];
                    if (ra.owner_field as u32) < ocvd.comps_len {
                        let comp_cr = g_tc_var_ids[(ocvd.comps_off + (ra.owner_field as u32)) as i64];
                        let vid = g_tc_var_ids[sp.params_off + i];
                        let pty = g_tc_type_ids[sp.argtypes_off + i];
                        let is_sr = (ra.flags & RGF_SLOTREAD) != 0;
                        if tc_is_ref_or_slice(pty) {
                            tc_roots_set(g_tc_vars[vid as i64].ref_prov.roots, comp_cr, true, NO_ID, is_sr);
                        } else if tc_holds_plain_ref(pty) {
                            let hex = (ra.flags & RGF_HELD_EXACT) != 0;
                            tc_roots_set(g_tc_vars[vid as i64].ref_prov.roots, comp_cr, hex, NO_ID, is_sr);
                            tc_roots_set(g_tc_vars[vid as i64].contents, comp_cr, hex, NO_ID, is_sr);
                        }
                    }
                }
            }
        }
        i += 1;
    }
}

fn tc_check_branch_root(v: TcVal, depth: i32, at: u32, construct: const u8[:]) {
    if tc_stopped() || v.type_id == NO_ID || (v.flags & VALF_ISNULL) != 0 { return; }
    let is_rs = tc_is_ref_or_slice(v.type_id);
    if !is_rs && !tc_holds_plain_ref(v.type_id) { return; }
    let roots = if is_rs { v.prov.roots } else { tc_contents_of(v) };
    var i: i64 = 0;
    while i < roots.len {
        let r = tc_roots_get(roots, i).root;
        let lim = depth + (if tc_is_temp(r) { 1 } else { 0 });
        if r != ROOT_STATIC && r != NO_ID && tc_root_depth(r) > lim {
            g_tc_msg.clear();
            g_tc_msg.append("the ");
            g_tc_msg.append(construct);
            g_tc_msg.append("'s value ");
            if !is_rs {
                g_tc_msg.append("holds references");
            } else if g_ast_types[v.type_id as i64].kind == TY_SLICE {
                g_tc_msg.append("is a slice");
            } else {
                g_tc_msg.append("is a reference");
            }
            g_tc_msg.append(" rooted at ");
            if tc_is_temp(r) {
                g_tc_msg.append("a temporary, which does not outlive it (§9.2): a temporary lasts until the end of its statement, or of the block whose final expression made it; make the value in a variable before the statement");
                let vt_br = g_ast_types[v.type_id as i64];
                if vt_br.kind == TY_SLICE {
                    g_tc_msg.append(", or, where every branch makes a new array of one type, slice the whole construct: `(if c { a } else { b })[..]`");
                    if tc_is_u8(vt_br.sub) {
                        g_tc_msg.append("; for byte-string branches (including mixed literals and builders), declare an explicitly owned result: `let text: u8[>..] = if c { a } else { b };`");
                    }
                }
            } else {
                tc_root_name_append(g_tc_msg, r);
                g_tc_msg.append(", which does not outlive it (§9.2)");
            }
            tc_error_node(at, g_tc_msg[..]);
            return;
        }
        i += 1;
    }
}

fn tc_return_through_calls(v: TcVal&, target_spec: u32, at: u32) {
    if tc_stopped() || v.type_id == NO_ID || target_spec == NO_ID { return; }
    let is_rs = tc_is_ref_or_slice(v.type_id);
    if !is_rs && !tc_holds_plain_ref(v.type_id) { return; }
    var tf: i64 = -1;
    var fi = g_tc_frames.len - 1;
    while fi >= 0 {
        if !g_tc_frames[fi].isfunval && g_tc_frames[fi].spec_id == target_spec {
            tf = fi;
            break;
        }
        fi -= 1;
    }
    if tf < 0 { return; }
    var mapped_r = if is_rs { v.prov.roots } else { tc_contents_of(v) };
    var mapped_wr = true;
    var mapped_bv = (v.prov.flags & PRVF_BYTEVIEW) != 0;
    var k = g_tc_frames.len - 1;
    while k > tf {
        let fr = g_tc_frames[k];
        if fr.isfunval || fr.spec_id == NO_ID || fr.spec_id == target_spec {
            k -= 1;
            continue;
        }
        let s = fr.spec_id;
        let sp = g_tc_specs[s as i64];
        g_tc_specs[s as i64].flags = sp.flags | SPF_STORESOUT;
        var ai: i64 = 0;
        while ai < mapped_r.len {
            let r = tc_roots_get(mapped_r, ai).root;
            if r != ROOT_STATIC && r != NO_ID && r < g_tc_vars.len && g_tc_vars[r as i64].owner_spec == s {
                g_tc_msg.clear();
                g_tc_msg.append("returning a reference rooted in ");
                tc_root_name_append(g_tc_msg, r);
                g_tc_msg.append(", which dies with the call of ");
                g_tc_msg.append(ast_str(g_ast_fns[sp.fn_id as i64].name));
                g_tc_msg.append(" that this return leaves (§7.9)");
                tc_error_node(at, g_tc_msg[..]);
                return;
            }
            ai += 1;
        }
        if sp.classroots_len > 0 && fr.arg_base >= 0 {
            var out_r = TcRoots { unknown: mapped_r.unknown };
            var out_wr = mapped_wr;
            var out_bv = mapped_bv;
            ai = 0;
            while ai < mapped_r.len {
                let alt = tc_roots_get(mapped_r, ai);
                tc_map_class_root_to_args(s, alt, fr.arg_base, fr.arg_len,
                                          (alt.flags & RAF_CLASSREAD) != 0,
                                          out_r, out_wr, out_bv);
                ai += 1;
            }
            mapped_r = out_r;
            mapped_wr = out_wr;
            mapped_bv = out_bv;
        }
        k -= 1;
    }
    if mapped_bv { v.prov.flags = v.prov.flags | PRVF_BYTEVIEW; }
    if !is_rs {
        v.holder_roots = mapped_r;
        v.flags = v.flags | VALF_HOLDER_SET;
    } else {
        v.prov.roots = mapped_r;
        if !mapped_wr { v.prov.flags = v.prov.flags & (~PRVF_WRITABLE); }
    }
}

// Snapshot stores into `spec_id`'s parameter class roots into `g_tc_cls_stores` when body finishes.
fn tc_finalize_spec_stores(spec_id: u32, store_start: u32) {
    let store_end = g_tc_stores.len as u32;
    g_tc_specs[spec_id as i64].store_start = store_start;
    g_tc_specs[spec_id as i64].store_end = store_end;
    let sp = g_tc_specs[spec_id as i64];
    let coff = g_tc_cls_stores.len as u32;
    var si = store_start;
    while si < store_end {
        let ev = g_tc_stores[si as i64];
        var keep = false;
        // 1. Store into one of `spec_id`'s class roots (or one of its SC_ROOT components)
        var base_c = ev.container;
        if base_c != NO_ID && base_c != ROOT_STATIC && base_c < g_tc_vars.len &&
           g_tc_vars[base_c as i64].comp_owner != NO_ID {
            base_c = g_tc_vars[base_c as i64].comp_owner;
        }
        var ci: u32 = 0;
        while ci < sp.classroots_len {
            if g_tc_var_ids[(sp.classroots_off + ci) as i64] == base_c {
                keep = true;
                break;
            }
            ci += 1;
        }
        // 2. Store into an outer caller/enclosing local holder (nested fn / funval) — never a popped callee's own local!
        if !keep && ev.container != NO_ID && ev.container != ROOT_STATIC && ev.container < g_tc_vars.len {
            let cvd = g_tc_vars[ev.container as i64];
            if cvd.type_id != NO_ID && (cvd.flags & (VF_ISGLOBAL | VF_ISTEMP | VF_POOLCLASS)) == 0 &&
               cvd.owner_spec != spec_id {
                if cvd.owner_spec != NO_ID {
                    var fi_o: i64 = 0;
                    while fi_o + 1 < g_tc_frames.len {
                        if !g_tc_frames[fi_o].isfunval && g_tc_frames[fi_o].spec_id == cvd.owner_spec {
                            keep = true;
                            break;
                        }
                        fi_o += 1;
                    }
                } else if g_tc_frames.len > 0 && cvd.depth <= g_tc_frames[g_tc_frames.len - 1].scope_base {
                    keep = true;
                }
            }
        }
        if keep {
            var kev = ev;
            if kev.src != NO_ID && kev.src != ROOT_STATIC && kev.src < g_tc_vars.len &&
               g_tc_vars[kev.src as i64].owner_spec == spec_id {
                kev.src = NO_ID;
            }
            var dup_cs = false;
            var di_cs = coff as i64;
            while di_cs < g_tc_cls_stores.len {
                let pe = g_tc_cls_stores[di_cs];
                if pe.container == kev.container && pe.root == kev.root && pe.src == kev.src &&
                   pe.flags == kev.flags &&
                   (pe.pointee == NO_ID) == (kev.pointee == NO_ID) &&
                   (pe.pointee == NO_ID || tc_type_eq(pe.pointee, kev.pointee)) &&
                   (pe.reached == NO_ID) == (kev.reached == NO_ID) &&
                   (pe.reached == NO_ID || tc_type_eq(pe.reached, kev.reached)) {
                    dup_cs = true;
                    break;
                }
                di_cs += 1;
            }
            if !dup_cs { g_tc_cls_stores.push(kev); }
        }
        si += 1;
    }
    g_tc_specs[spec_id as i64].cls_stores_off = coff;
    g_tc_specs[spec_id as i64].cls_stores_len = (g_tc_cls_stores.len as u32) - coff;
}

// ============================================================================
// Callee Effect Replay at Call Site (`RetAltVal` & `ApplyCalleeStores`)
// ============================================================================

fn tc_map_class_root_to_args(spec_id: u32, alt: TcRootAlt, arg_base: i64, nwritten: i64,
                             is_classread: bool,
                             out_roots: TcRoots&, out_wr: bool&, out_bv: bool&, for_ret: bool = false) {
    let r = alt.root;
    let sp = g_tc_specs[spec_id as i64];
    // Find if `r` is one of `spec_id`'s class roots (`1..classroots_len`), or a SC_ROOT component of one
    var base_r = r;
    var comp_fi: i32 = -1;
    if r != ROOT_STATIC && r < g_tc_vars.len && g_tc_vars[r as i64].comp_owner != NO_ID &&
       tc_is_class_root(g_tc_vars[r as i64].comp_owner) {
        base_r = g_tc_vars[r as i64].comp_owner;
        comp_fi = g_tc_vars[r as i64].comp_field;
    }
    var matched_cls: i32 = -1;
    if base_r != ROOT_STATIC && base_r < g_tc_vars.len && tc_is_class_root(base_r) {
        var ci: u32 = 0;
        while ci < sp.classroots_len {
            if g_tc_var_ids[(sp.classroots_off + ci) as i64] == base_r {
                matched_cls = (ci + 1) as i32;
                break;
            }
            ci += 1;
        }
    }
    if matched_cls < 0 {
        // Global, static, or outer local: stays itself
        let _ = tc_roots_add_alt(out_roots, alt);
        return;
    }
    let alt_exact = (alt.flags & RAF_EXACT) != 0;
    var pi: i64 = 0;
    while pi < nwritten && pi < sp.rootargs_len {
        let ra = g_tc_root_args[sp.rootargs_off + pi];
        if ra.cls == matched_cls {
            let av = g_tc_arg_vals[arg_base + pi];
            let pty = g_tc_type_ids[sp.argtypes_off + pi];
            let is_rs = tc_is_ref_or_slice(pty);
            let pty_t = g_ast_types[pty as i64];
            let slice_slot_arg = pty_t.kind == TY_REF && pty_t.sub != NO_ID &&
                                 g_ast_types[pty_t.sub as i64].kind == TY_SLICE &&
                                 av.type_id != NO_ID && g_ast_types[av.type_id as i64].kind == TY_SLICE &&
                                 av.slot_root != NO_ID;
            var mapped = if is_rs { av.prov.roots } else { tc_contents_of(av) };
            if slice_slot_arg {
                tc_roots_set(mapped, av.slot_root, av.slot_exact, NO_ID, false);
            }
            if comp_fi >= 0 {
                let comp_rty = if g_tc_vars[r as i64].comp_base != NO_ID {
                    g_tc_vars[r as i64].comp_base
                } else {
                    tc_plain_of(if g_ast_types[pty as i64].kind == TY_REF { g_ast_types[pty as i64].sub } else { pty })
                };
                var proj = TcRoots { unknown: mapped.unknown };
                var mi: i64 = 0;
                while mi < mapped.len {
                    let ma = tc_roots_get(mapped, mi);
                    if ma.root != ROOT_STATIC && ma.root < g_tc_vars.len &&
                       (tc_is_class_root(ma.root) ||
                        (g_tc_vars[ma.root as i64].type_id != NO_ID &&
                         tc_type_eq(tc_plain_of(g_tc_vars[ma.root as i64].type_id), comp_rty))) {
                           if g_tc_vars[ma.root as i64].comps_len == 0 {
                               tc_alloc_root_components_for(ma.root, comp_rty);
                           }
                           let mvd = g_tc_vars[ma.root as i64];
                           if (comp_fi as u32) < mvd.comps_len {
                               let cv = g_tc_var_ids[(mvd.comps_off + (comp_fi as u32)) as i64];
                               if g_tc_vars[cv as i64].comp_base == NO_ID ||
                                  tc_type_eq(g_tc_vars[cv as i64].comp_base, comp_rty) {
                                   let _ = tc_roots_add_alt(proj, TcRootAlt {
                                       root:  cv,
                                       from:  ma.from,
                                       flags: (ma.flags & RAF_EXACT) | RAF_PROJECTED,
                                   });
                                   mi += 1;
                                   continue;
                               }
                           }
                       }
                    let _ = tc_roots_add_alt(proj, ma);
                    mi += 1;
                }
                mapped = proj;
            }
            if is_classread && is_rs && !for_ret {
                if slice_slot_arg {
                    // `SEF_CLASSREAD` on a slice-ref parameter bound to a slice lvalue (`take(cur, 5)`):
                    // use the slot variable's current binding (which may have been rebound during the call).
                    var cur_sl = av.prov.roots;
                    if av.slot_exact && av.slot_root != ROOT_STATIC && av.slot_root < g_tc_vars.len {
                        let svd_cr = g_tc_vars[av.slot_root as i64];
                        if svd_cr.type_id != NO_ID && g_ast_types[svd_cr.type_id as i64].kind == TY_SLICE &&
                           (svd_cr.flags & VF_REFROOTKNOWN) != 0 {
                            cur_sl = svd_cr.ref_prov.roots;
                        }
                    }
                    mapped = cur_sl;
                } else {
                    // `SEF_CLASSREAD`: views stored inside `av`'s container, not references to `av` itself.
                    var held = TcRoots { unknown: mapped.unknown };
                    var mi: i64 = 0;
                    while mi < mapped.len {
                        let ma = tc_roots_get(mapped, mi);
                        let mr = ma.root;
                        if (ma.flags & RAF_EXACT) != 0 && mr != ROOT_STATIC && mr < g_tc_vars.len {
                            let mvd = g_tc_vars[mr as i64];
                            if mvd.held_holder != NO_ID && mvd.held_holder < g_tc_vars.len {
                                let _ = tc_roots_add(held, g_tc_vars[mvd.held_holder as i64].contents);
                            } else if mvd.type_id != NO_ID && g_ast_types[mvd.type_id as i64].kind == TY_SLICE &&
                                      (mvd.flags & VF_REFROOTKNOWN) != 0 {
                                let _ = tc_roots_add(held, mvd.ref_prov.roots);
                            } else if mvd.type_id != NO_ID && (mvd.flags & VF_ISGLOBAL) == 0 &&
                                      !tc_is_ref_or_slice(mvd.type_id) && mvd.contents.len > 0 {
                                let _ = tc_roots_add(held, mvd.contents);
                            } else {
                                let fl: u8 = if tc_is_class_root(mr) { RAF_CLASSREAD } else { 0 };
                                let _ = tc_roots_add_alt(held, TcRootAlt { root: mr, from: NO_ID, flags: fl });
                            }
                        } else {
                            let _ = tc_roots_add_alt(held, TcRootAlt { root: mr, from: NO_ID, flags: 0 });
                        }
                        mi += 1;
                    }
                    mapped = held;
                }
            } else if !alt_exact {
                let raw_mapped = mapped;
                mapped = tc_bounds(mapped);
                if (alt.flags & RAF_PROJECTED) != 0 {
                    var mi_pr: i64 = 0;
                    while mi_pr < mapped.len && mi_pr < raw_mapped.len {
                        let rma = tc_roots_get(raw_mapped, mi_pr);
                        if (rma.flags & (RAF_EXACT | RAF_PROJECTED)) != 0 {
                            var ca_pr = tc_roots_get(mapped, mi_pr);
                            ca_pr.flags = ca_pr.flags | RAF_PROJECTED;
                            tc_roots_set_at(mapped, mi_pr, ca_pr);
                        }
                        mi_pr += 1;
                    }
                }
                if for_ret && is_classread {
                    var mi_cr: i64 = 0;
                    while mi_cr < mapped.len && mi_cr < raw_mapped.len {
                        let rma = tc_roots_get(raw_mapped, mi_cr);
                        if (rma.flags & RAF_EXACT) != 0 && tc_is_class_root(rma.root) {
                            var ca_cr = tc_roots_get(mapped, mi_cr);
                            ca_cr.flags = ca_cr.flags | RAF_CLASSREAD;
                            tc_roots_set_at(mapped, mi_cr, ca_cr);
                        }
                        mi_cr += 1;
                    }
                }
            }
            if (alt.flags & RAF_SLOTREAD) == 0 {
                var mi: i64 = 0;
                while mi < mapped.len {
                    var ma = tc_roots_get(mapped, mi);
                    ma.flags = ma.flags & (~RAF_SLOTREAD);
                    tc_roots_set_at(mapped, mi, ma);
                    mi += 1;
                }
            }
            let _ = tc_roots_add(out_roots, mapped);
            if is_rs {
                let arg_wr = if slice_slot_arg {
                    (av.flags & VALF_SLOT_WRITABLE) != 0
                } else {
                    (av.prov.flags & PRVF_WRITABLE) != 0
                };
                if !arg_wr { out_wr = false; }
            }
            if !slice_slot_arg && (av.prov.flags & PRVF_BYTEVIEW) != 0 { out_bv = true; }
            if !slice_slot_arg && is_rs && (av.prov.flags & PRVF_FRESHVIEW) != 0 &&
               (alt.flags & RAF_SLOTREAD) == 0 {
                g_tc_map_fv = true;
            }
        }
        if pi < sp.views_len {
            let va = g_tc_root_args[sp.views_off + pi];
            if va.cls == matched_cls {
                let av = g_tc_arg_vals[arg_base + pi];
                let pty = g_tc_type_ids[sp.argtypes_off + pi];
                let ok_h, hp = tc_arg_held_prov(pty, av);
                if ok_h {
                    var mapped = hp.roots;
                    if !alt_exact { mapped = tc_bounds(mapped); }
                    if (alt.flags & RAF_SLOTREAD) == 0 {
                        var mi: i64 = 0;
                        while mi < mapped.len {
                            var ma = tc_roots_get(mapped, mi);
                            ma.flags = ma.flags & (~RAF_SLOTREAD);
                            tc_roots_set_at(mapped, mi, ma);
                            mi += 1;
                        }
                    }
                    let _ = tc_roots_add(out_roots, mapped);
                    if (hp.flags & PRVF_WRITABLE) == 0 { out_wr = false; }
                    if (hp.flags & PRVF_BYTEVIEW) != 0 { out_bv = true; }
                    if (hp.flags & PRVF_FRESHVIEW) != 0 && (alt.flags & RAF_SLOTREAD) == 0 {
                        g_tc_map_fv = true;
                    }
                }
            }
        }
        pi += 1;
    }
}

fn tc_record_class_uses(spec_id: u32, arg_base: i64, nwritten: i64) {
    let sp = g_tc_specs[spec_id as i64];
    if sp.classroots_len == 0 || nwritten <= 0 { return; }
    var pi: i64 = 0;
    while pi < nwritten && pi < sp.rootargs_len {
        if pi < sp.views_len {
            let va = g_tc_root_args[sp.views_off + pi];
            if va.cls > 0 && (va.cls as u32) <= sp.classroots_len {
                let vr = g_tc_var_ids[(sp.classroots_off + ((va.cls - 1) as u32)) as i64];
                if vr != NO_ID && vr < g_tc_vars.len {
                    let av_v = g_tc_arg_vals[arg_base + pi];
                    let pty_v = g_tc_type_ids[sp.argtypes_off + pi];
                    let ok_vh, hp_v = tc_arg_held_prov(pty_v, av_v);
                    if ok_vh {
                        let uid_v = g_tc_class_uses.len as u32;
                        g_tc_class_uses.push(TcClassUse {
                            roots:    hp_v.roots,
                            src:      NO_ID,
                            byteview: (hp_v.flags & PRVF_BYTEVIEW) != 0,
                            next:     g_tc_vars[vr as i64].class_use_head,
                        });
                        g_tc_vars[vr as i64].class_use_head = uid_v;
                    }
                }
            }
        }
        let ra = g_tc_root_args[sp.rootargs_off + pi];
        if ra.cls > 0 && (ra.cls as u32) <= sp.classroots_len {
            let cr = g_tc_var_ids[(sp.classroots_off + ((ra.cls - 1) as u32)) as i64];
            if cr != NO_ID && cr < g_tc_vars.len {
                let av = g_tc_arg_vals[arg_base + pi];
                let pty = g_tc_type_ids[sp.argtypes_off + pi];
                let is_rs = tc_is_ref_or_slice(pty);
                let pty_t = g_ast_types[pty as i64];
                let slice_slot_arg = pty_t.kind == TY_REF && pty_t.sub != NO_ID &&
                                     g_ast_types[pty_t.sub as i64].kind == TY_SLICE &&
                                     av.type_id != NO_ID && g_ast_types[av.type_id as i64].kind == TY_SLICE &&
                                     av.slot_root != NO_ID;
                var ar = if is_rs { av.prov.roots } else { tc_contents_of(av) };
                if slice_slot_arg {
                    tc_roots_set(ar, av.slot_root, av.slot_exact, NO_ID, false);
                }
                let src = if !is_rs && av.holder_from != NO_ID && !tc_is_temp(av.holder_from) { av.holder_from } else { NO_ID };
                let uid = g_tc_class_uses.len as u32;
                g_tc_class_uses.push(TcClassUse {
                    roots:    ar,
                    src:      src,
                    byteview: (av.prov.flags & PRVF_BYTEVIEW) != 0,
                    next:     g_tc_vars[cr as i64].class_use_head,
                });
                g_tc_vars[cr as i64].class_use_head = uid;
            }
        }
        pi += 1;
    }
}

fn tc_is_spec_class_root(spec_id: u32, vid: u32) -> bool {
    if spec_id == NO_ID || vid == NO_ID || vid == ROOT_STATIC || vid >= g_tc_vars.len { return false; }
    var target = vid;
    let vd = g_tc_vars[vid as i64];
    if vd.comp_owner != NO_ID && vd.comp_owner < g_tc_vars.len { target = vd.comp_owner; }
    let sp = g_tc_specs[spec_id as i64];
    var ci: u32 = 0;
    while ci < sp.classroots_len {
        if g_tc_var_ids[(sp.classroots_off + ci) as i64] == target { return true; }
        ci += 1;
    }
    return false;
}

fn tc_replay_callee_effects(call_nid: u32, spec_id: u32, arg_base: i64, nwritten: i64,
                            ret_idx: u32, rv: TcVal&) {
    let sp = g_tc_specs[spec_id as i64];
    tc_record_class_uses(spec_id, arg_base, nwritten);

    let backedge = (sp.flags & SPF_INPROGRESS) != 0;
    if !backedge && sp.classroots_len > 0 && g_tc_frames.len > 0 {
        let top_fi = (g_tc_frames.len - 1) as i32;
        var max_vidx: i32 = -1;
        var fi_r = top_fi;
        while fi_r >= 0 {
            let fr_r = g_tc_frames[fi_r as i64];
            var lim_r = if fi_r == top_fi { g_tc_scope_vars.len as i32 } else { g_tc_frames[(fi_r + 1) as i64].var_base };
            if max_vidx >= 0 && max_vidx < lim_r { lim_r = max_vidx; }
            var vi_r = fr_r.var_base;
            while vi_r < lim_r {
                let x = g_tc_scope_vars[vi_r as i64];
                if x != NO_ID && x < g_tc_vars.len {
                    let xvd = g_tc_vars[x as i64];
                    if xvd.type_id != NO_ID && tc_is_ref_or_slice(xvd.type_id) &&
                       (xvd.flags & VF_ISGLOBAL) == 0 && (xvd.flags & VF_REFROOTKNOWN) != 0 {
                        var has_cls = false;
                        var ai_x: i64 = 0;
                        while ai_x < xvd.ref_prov.roots.len {
                            if tc_is_spec_class_root(spec_id, tc_roots_get(xvd.ref_prov.roots, ai_x).root) {
                                has_cls = true;
                                break;
                            }
                            ai_x += 1;
                        }
                        if has_cls {
                            g_tc_specs[spec_id as i64].flags = g_tc_specs[spec_id as i64].flags | SPF_STORESOUT;
                            var keep_r = TcRoots { unknown: xvd.ref_prov.roots.unknown };
                            var bound_r = TcRoots {};
                            var b_wr = (xvd.ref_prov.flags & PRVF_WRITABLE) != 0;
                            var b_bv = (xvd.ref_prov.flags & PRVF_BYTEVIEW) != 0;
                            ai_x = 0;
                            while ai_x < xvd.ref_prov.roots.len {
                                let xa = tc_roots_get(xvd.ref_prov.roots, ai_x);
                                if tc_is_spec_class_root(spec_id, xa.root) {
                                    tc_map_class_root_to_args(spec_id, xa, arg_base, nwritten,
                                                              (xa.flags & RAF_CLASSREAD) != 0,
                                                              bound_r, b_wr, b_bv);
                                } else {
                                    let _ = tc_roots_add_alt(keep_r, xa);
                                }
                                ai_x += 1;
                            }
                            let _ = tc_roots_add(keep_r, bound_r);
                            g_tc_vars[x as i64].ref_prov.roots = keep_r;
                            if !b_wr { g_tc_vars[x as i64].ref_prov.flags = g_tc_vars[x as i64].ref_prov.flags & (~PRVF_WRITABLE); }
                            if b_bv { g_tc_vars[x as i64].ref_prov.flags = g_tc_vars[x as i64].ref_prov.flags | PRVF_BYTEVIEW; }
                            tc_note_loop_fact(x);
                            if xvd.owner_spec != tc_cur_spec() { g_tc_cycle_changed = true; }
                        }
                    }
                }
                vi_r += 1;
            }
            max_vidx = fr_r.lex_var_limit;
            fi_r = fr_r.lex_frame;
        }
    }
    var cs_off = sp.cls_stores_off;
    var cs_len = sp.cls_stores_len;
    var rr_off = sp.retroots_off;
    var rr_len = sp.retroots_len;
    if backedge {
        if sp.prev_rec != NO_ID {
            let snap = g_tc_prev_recs[sp.prev_rec as i64];
            cs_off = snap.cls_stores_off;
            cs_len = snap.cls_stores_len;
            rr_off = snap.retroots_off;
            rr_len = snap.retroots_len;
        } else {
            cs_off = 0;
            cs_len = 0;
            rr_off = 0;
            rr_len = 0;
        }
    }

    // 1. Replay stores through parameter class roots onto caller's arguments (§9.2)
    var si: u32 = 0;
    while si < cs_len && !tc_stopped() {
        let ev = g_tc_cls_stores[(cs_off + si) as i64];
        var dst_r = TcRoots {};
        var dst_wr = true;
        var dst_bv = false;
        tc_map_class_root_to_args(spec_id, TcRootAlt { root: ev.container, flags: RAF_EXACT },
                                  arg_base, nwritten, false, dst_r, dst_wr, dst_bv);
        var src_r = TcRoots {};
        var src_wr = true;
        var src_bv = (ev.flags & SEF_BYTEVIEW) != 0;
        let s_alt = TcRootAlt {
            root:  ev.root,
            flags: (if (ev.flags & SEF_EXACT) != 0 { RAF_EXACT } else { 0 }) |
                   (if (ev.flags & SEF_SLOTREAD) != 0 { RAF_SLOTREAD } else { 0 }),
        };
        let map_held = (ev.flags & SEF_CLASSREAD) != 0 && ev.src == ev.root && (ev.flags & SEF_EXACT) == 0;
        tc_map_class_root_to_args(spec_id, s_alt, arg_base, nwritten, map_held, src_r, src_wr, src_bv);

        // Filter out exact roots whose storage cannot hold `ev.pointee` (`ApplyCalleeStores`, §9.2)
        if ev.pointee != NO_ID && !src_bv && src_r.len > 0 {
            var filt_src = TcRoots { unknown: src_r.unknown };
            var fi_s: i64 = 0;
            while fi_s < src_r.len {
                let fa = tc_roots_get(src_r, fi_s);
                var keep_s = true;
                if (fa.flags & RAF_EXACT) != 0 && fa.root != ROOT_STATIC && fa.root < g_tc_vars.len {
                    let fty = g_tc_vars[fa.root as i64].type_id;
                    if fty != NO_ID && !tc_may_hold_value_of(tc_load_type(fty), ev.pointee) {
                        keep_s = false;
                    }
                }
                if keep_s { let _ = tc_roots_add_alt(filt_src, fa); }
                fi_s += 1;
            }
            src_r = filt_src;
        }

        // Record mapped stores onto caller containers (C++ ApplyCalleeStores::push does not promote a.from to e.src)
        var si_clr: i64 = 0;
        while si_clr < src_r.len {
            var sa = tc_roots_get(src_r, si_clr);
            sa.from = NO_ID;
            tc_roots_set_at(src_r, si_clr, sa);
            si_clr += 1;
        }
        let is_sl_ev = (ev.flags & SEF_SLOT) != 0;
        let st_before = g_tc_stores.len;
        let is_callee_cls = tc_is_spec_class_root(spec_id, ev.container);
        if is_callee_cls {
            let dst_was_exact = tc_roots_exact(dst_r);
            let widen = (ev.flags & SEF_BOUND) != 0 || !dst_was_exact;
            if (ev.flags & SEF_BOUND) != 0 { dst_r = tc_bounds(dst_r); }
            let tbase = g_sh_targets.len;
            tc_collect_shrink_targets(tbase, dst_r, ev.reached, is_sl_ev, false);
            let cyclecall = backedge || (sp.flags & SPF_INCYCLE) != 0;
            var ai: i64 = 0;
            while ai < src_r.len && !tc_stopped() {
                let a = tc_roots_get(src_r, ai);
                let ad = tc_root_depth(a.root);
                var is_cloc = false;
                if cyclecall && a.root != ROOT_STATIC && a.root < g_tc_vars.len {
                    let o_sp = g_tc_vars[a.root as i64].owner_spec;
                    if o_sp != NO_ID && o_sp < g_tc_specs.len {
                        is_cloc = (g_tc_specs[o_sp as i64].flags & SPF_INCYCLE) != 0 ||
                                  (g_ast_fns[g_tc_specs[o_sp as i64].fn_id as i64].flags & FNF_REC) != 0;
                    }
                }
                if widen || !cyclecall || !is_cloc {
                    var ti = tbase;
                    while ti < g_sh_targets.len {
                        let t = g_sh_targets[ti];
                        if ad > tc_root_depth(t.root) {
                            let fn_nm_s = ast_str(g_ast_fns[sp.fn_id as i64].name);
                            let pnm_s = ast_str(g_tc_vars[ev.container as i64].name);
                            g_tc_msg.clear();
                            g_tc_msg.append("call ");
                            g_tc_msg.append(fn_nm_s);
                            g_tc_msg.append(" stores a reference rooted at ");
                            tc_root_name_append(g_tc_msg, a.root);
                            if (ev.flags & SEF_BOUND) != 0 {
                                g_tc_msg.append(" into what its parameter ");
                                g_tc_msg.append(pnm_s);
                                g_tc_msg.append(" leads to, which may be ");
                            } else {
                                g_tc_msg.append(" through its parameter ");
                                g_tc_msg.append(pnm_s);
                                g_tc_msg.append(", whose argument ");
                                g_tc_msg.append(if dst_was_exact { "points" } else { "may point" });
                                g_tc_msg.append(" into ");
                            }
                            tc_target_str_append(g_tc_msg, t.root, t.bound);
                            g_tc_msg.append(", which ");
                            tc_root_name_append(g_tc_msg, a.root);
                            g_tc_msg.append(" does not outlive (§9.2)");
                            tc_error_node(call_nid, g_tc_msg[..]);
                            if g_sh_targets.len > tbase { g_sh_targets.pop_n(g_sh_targets.len - tbase); }
                            return;
                        }
                        ti += 1;
                    }
                }
                ai += 1;
            }
            var ti = tbase;
            while ti < g_sh_targets.len && !tc_stopped() {
                let t = g_sh_targets[ti];
                tc_record_store(t.root, src_r, src_bv, ev.pointee, NO_ID, ev.reached, call_nid,
                                t.bound, is_sl_ev, (ev.flags & SEF_SLICEREF) != 0);
                if is_sl_ev && ev.reached != NO_ID && g_ast_types[ev.reached as i64].kind == TY_SLICE {
                    let slot_prov = TcProv {
                        roots: src_r,
                        flags: (if src_wr { PRVF_WRITABLE } else { 0 }) | (if src_bv { PRVF_BYTEVIEW } else { 0 }),
                    };
                    let st_v = g_tc_scratch_text.len;
                    g_tc_msg2.clear();
                    g_tc_msg2.append(" through ");
                    g_tc_msg2.append(ast_str(g_ast_fns[sp.fn_id as i64].name));
                    g_tc_msg2.append("'s parameter ");
                    g_tc_msg2.append(ast_str(g_tc_vars[ev.container as i64].name));
                    if widen { g_tc_msg2.append(", which may name it"); }
                    let via_sp = tc_scratch_add(g_tc_msg2[..]);
                    tc_store_into_slot(call_nid, t.root, t.bound, ev.reached, slot_prov, tc_scratch_str(via_sp));
                    if g_tc_scratch_text.len > st_v { g_tc_scratch_text.pop_n(g_tc_scratch_text.len - st_v); }
                }
                ti += 1;
            }
            if g_sh_targets.len > tbase { g_sh_targets.pop_n(g_sh_targets.len - tbase); }
        } else {
            // Lexical parent's or global container: mark SPF_STORESOUT only when storing callee's own class root.
            if tc_is_spec_class_root(spec_id, ev.root) &&
               !tc_is_class_root(ev.container) &&
               ev.container < g_tc_vars.len &&
               (g_tc_vars[ev.container as i64].flags & VF_ISGLOBAL) == 0 {
                g_tc_specs[spec_id as i64].flags = g_tc_specs[spec_id as i64].flags | SPF_STORESOUT;
            }
            var ai: i64 = 0;
            while ai < src_r.len && !tc_stopped() {
                let a = tc_roots_get(src_r, ai);
                let ad = tc_root_depth(a.root);
                var di: i64 = 0;
                while di < dst_r.len {
                    let d = tc_roots_get(dst_r, di);
                    if ad > tc_root_depth(d.root) {
                        g_tc_msg.clear();
                        g_tc_msg.append("storing a reference rooted at ");
                        tc_root_name_append(g_tc_msg, a.root);
                        g_tc_msg.append(", which does not outlive the destination (§9.2)");
                        tc_error_node(call_nid, g_tc_msg[..]);
                        return;
                    }
                    di += 1;
                }
                ai += 1;
            }
            var di: i64 = 0;
            while di < dst_r.len && !tc_stopped() {
                let d = tc_roots_get(dst_r, di);
                if !backedge && tc_is_spec_class_root(spec_id, ev.root) &&
                   d.root != NO_ID && d.root != ROOT_STATIC && d.root < g_tc_vars.len {
                    let dvd_m = g_tc_vars[d.root as i64];
                    if dvd_m.type_id != NO_ID && !tc_is_ref_or_slice(dvd_m.type_id) &&
                       (dvd_m.flags & (VF_ISGLOBAL | VF_ISTEMP)) == 0 {
                        var keep_c = TcRoots { unknown: dvd_m.contents.unknown };
                        var ci_m: i64 = 0;
                        while ci_m < dvd_m.contents.len {
                            let ca_m = tc_roots_get(dvd_m.contents, ci_m);
                            if ca_m.root != ev.root { let _ = tc_roots_add_alt(keep_c, ca_m); }
                            ci_m += 1;
                        }
                        g_tc_vars[d.root as i64].contents = keep_c;
                        var gi_m = sp.store_start as i64;
                        let ge_m: i64 = if sp.store_end < g_tc_stores.len { sp.store_end } else { g_tc_stores.len };
                        while gi_m < ge_m {
                            if g_tc_stores[gi_m].container == d.root && g_tc_stores[gi_m].root == ev.root {
                                g_tc_stores[gi_m].container = NO_ID;
                            }
                            gi_m += 1;
                        }
                    }
                }
                let is_bnd = (ev.flags & SEF_BOUND) != 0 || (d.flags & RAF_EXACT) == 0;
                tc_record_store(d.root, src_r, src_bv, ev.pointee, NO_ID, ev.reached, call_nid,
                                is_bnd, is_sl_ev, (ev.flags & SEF_SLICEREF) != 0);
                if is_sl_ev && ev.reached != NO_ID && g_ast_types[ev.reached as i64].kind == TY_SLICE {
                    let slot_prov = TcProv {
                        roots: src_r,
                        flags: (if src_wr { PRVF_WRITABLE } else { 0 }) | (if src_bv { PRVF_BYTEVIEW } else { 0 }),
                    };
                    tc_store_into_slot(call_nid, d.root, is_bnd, ev.reached, slot_prov, " through a reference");
                }
                di += 1;
            }
        }
        if g_tc_replay_tracking {
            let added = g_tc_stores.len - st_before;
            var k: i64 = 0;
            while k < added {
                g_tc_co_origins.push(si as i32);
                k += 1;
            }
        }
        si += 1;
    }
    if tc_stopped() { return; }

    // 2. Map callee's RetRoot[ret_idx] back onto rv.prov / rv.holder_roots
    let is_rs = rv.type_id != NO_ID && tc_is_ref_or_slice(rv.type_id);
    let is_holder = rv.type_id != NO_ID && !is_rs && tc_holds_plain_ref(rv.type_id);
    if !is_rs && !is_holder { return; }
    // A back edge passing a non-static root to a parameter keyed at cls == 0 (static)
    // has no class to map a holder result through: give it a grow-shrink local root (§7.8).
    if backedge && is_holder {
        var unkeyed = false;
        var up: i64 = 0;
        while up < nwritten && up < sp.argtypes_len && up < sp.rootargs_len {
            let upt = g_tc_type_ids[sp.argtypes_off + up];
            if (tc_is_ref_or_slice(upt) || tc_holds_plain_ref(upt)) &&
               g_tc_root_args[sp.rootargs_off + up].cls == 0 {
                let uav = g_tc_arg_vals[arg_base + up];
                let uar = if tc_is_ref_or_slice(upt) { uav.prov.roots } else { tc_contents_of(uav) };
                if tc_roots_root(uar) != ROOT_STATIC && tc_roots_root(uar) != NO_ID {
                    unkeyed = true;
                    break;
                }
            }
            up += 1;
        }
        if unkeyed {
            let rvid = g_tc_vars.len as u32;
            g_tc_vars.push(TcVar {
                name:       ast_text_add("<recursive result>"),
                flags:      VF_GROWSHRINK,
                depth:      tc_cur_depth(),
                owner_spec: tc_cur_spec(),
            });
            tc_roots_set(rv.holder_roots, rvid, false, NO_ID, false);
            rv.flags = rv.flags | VALF_HOLDER_SET;
            return;
        }
    }
    let has_rr = ret_idx < rr_len && (g_tc_ret_roots[(rr_off + ret_idx) as i64].flags & RRF_SET) != 0;
    if !has_rr {
        if backedge {
            var u8_bv = false;
            if is_rs {
                let pt = g_ast_types[rv.type_id as i64].sub;
                u8_bv = pt != NO_ID && g_ast_types[pt as i64].kind == TY_INT && g_ast_types[pt as i64].storage == IS_U8;
                tc_roots_set_unknown(rv.prov.roots);
                if (g_ast_types[rv.type_id as i64].flags & TYF_CONST) == 0 {
                    rv.prov.flags = rv.prov.flags | PRVF_WRITABLE;
                }
                if u8_bv { rv.prov.flags = rv.prov.flags | PRVF_BYTEVIEW | PRVF_FRESHVIEW; }
            } else {
                tc_roots_set_unknown(rv.holder_roots);
                rv.flags = rv.flags | VALF_HOLDER_SET;
            }
        }
        return;
    }
    let rr = g_tc_ret_roots[(rr_off + ret_idx) as i64];
    var mapped_r = TcRoots { unknown: rr.roots.unknown };
    var mapped_wr = (rr.flags & RRF_WRITABLE) != 0;
    var mapped_bv = (rr.flags & RRF_BYTEVIEW) != 0;
    var mapped_fv = (rr.flags & RRF_FRESHVIEW) != 0;
    g_tc_map_fv = false;
    var ri: i64 = 0;
    while ri < rr.roots.len {
        var ralt = tc_roots_get(rr.roots, ri);
        if backedge && ralt.root == ROOT_STATIC {
            ralt.flags = ralt.flags & (~RAF_EXACT);
        }
        tc_map_class_root_to_args(spec_id, ralt, arg_base, nwritten,
                                  (ralt.flags & RAF_CLASSREAD) != 0,
                                  mapped_r, mapped_wr, mapped_bv, true);
        ri += 1;
    }
    if g_tc_map_fv { mapped_fv = true; }
    if backedge {
        var ci_be: i64 = 0;
        while ci_be < mapped_r.len {
            var ca = tc_roots_get(mapped_r, ci_be);
            ca.flags = ca.flags & (~(RAF_SLOTREAD | RAF_CLASSREAD));
            tc_roots_set_at(mapped_r, ci_be, ca);
            ci_be += 1;
        }
        if is_rs {
            let pt = g_ast_types[rv.type_id as i64].sub;
            if pt != NO_ID && g_ast_types[pt as i64].kind == TY_INT && g_ast_types[pt as i64].storage == IS_U8 {
                mapped_bv = true;
                mapped_fv = true;
            }
        }
    }
    if is_rs {
        rv.prov.roots = mapped_r;
        let ret_const = (g_ast_types[rv.type_id as i64].flags & TYF_CONST) != 0;
        if mapped_wr && !ret_const {
            rv.prov.flags = rv.prov.flags | PRVF_WRITABLE;
        } else {
            rv.prov.flags = rv.prov.flags & (~PRVF_WRITABLE);
        }
        if mapped_bv { rv.prov.flags = rv.prov.flags | PRVF_BYTEVIEW; }
        if mapped_fv { rv.prov.flags = rv.prov.flags | PRVF_FRESHVIEW; }
    } else if is_holder {
        rv.holder_roots = mapped_r;
        rv.flags = rv.flags | VALF_HOLDER_SET;
        if mapped_bv { rv.prov.flags = rv.prov.flags | PRVF_BYTEVIEW; }
    }
}

// ============================================================================
// §3.9 Relative Reference Destinations, Named Results & No-Copy Checks
// ============================================================================

fn tc_static_can_contain(tid: u32) -> bool {
    if tid == NO_ID { return false; }
    let t = g_ast_types[tid as i64];
    return t.kind == TY_INT && t.storage == IS_U8;
}

fn tc_result_layout_fits(from_t: u32, to_t: u32) -> bool {
    if to_t == NO_ID || g_ast_types[to_t as i64].kind == TY_VOID || tc_top_const_eq(from_t, to_t) {
        return true;
    }
    return from_t != NO_ID && g_ast_types[from_t as i64].kind == TY_VARIANT &&
           g_ast_types[to_t as i64].kind == TY_ENUM &&
           tc_same_adt(g_ast_types[from_t as i64].sub, to_t);
}

fn tc_real_frame_idx() -> i32 {
    var fi = (g_tc_frames.len - 1) as i32;
    while fi >= 0 {
        if !g_tc_frames[fi as i64].isfunval { return fi; }
        fi -= 1;
    }
    return -1;
}

fn tc_frame_of_spec(spec_id: u32) -> i32 {
    var fi = (g_tc_frames.len - 1) as i32;
    while fi >= 0 {
        if !g_tc_frames[fi as i64].isfunval && g_tc_frames[fi as i64].spec_id == spec_id { return fi; }
        fi -= 1;
    }
    return -1;
}

fn tc_relative_destination(source: TcRoots, dest: TcDest, at: u32, record: bool, forwarding: bool) -> bool {
    let _ = at;
    if (source.len == 0 && !source.unknown) || (dest.flags & DSTF_UNKNOWN) != 0 { return true; }
    if !tc_roots_exact(source) || (dest.result_spec == NO_ID && !tc_roots_exact(dest.roots)) {
        return false;
    }
    var roots = source;
    let rfi = tc_real_frame_idx();
    var spec = if rfi >= 0 { g_tc_frames[rfi as i64].spec_id } else { NO_ID };
    if dest.result_spec != NO_ID && dest.result_spec != spec {
        let target = tc_frame_of_spec(dest.result_spec);
        if target < 0 { return false; }
        var k = rfi;
        while k > target {
            let fr = g_tc_frames[k as i64];
            let s = fr.spec_id;
            if fr.isfunval || s == NO_ID || s == dest.result_spec { k -= 1; continue; }
            if record { g_tc_specs[s as i64].flags = g_tc_specs[s as i64].flags | SPF_STORESOUT; }
            var ai: i64 = 0;
            while ai < roots.len {
                let r = tc_roots_get(roots, ai).root;
                if tc_is_temp(r) || (r != ROOT_STATIC && r < g_tc_vars.len && g_tc_vars[r as i64].owner_spec == s) {
                    return false;
                }
                ai += 1;
            }
            if fr.arg_base >= 0 && fr.arg_len > 0 {
                var mapped = TcRoots {};
                var d_wr = true;
                var d_bv = false;
                ai = 0;
                while ai < roots.len {
                    tc_map_class_root_to_args(s, tc_roots_get(roots, ai), fr.arg_base,
                                              fr.arg_len, false, mapped, d_wr, d_bv);
                    ai += 1;
                }
                roots = mapped;
            }
            k -= 1;
        }
        spec = dest.result_spec;
        if !tc_roots_exact(roots) { return false; }
    }
    let have = tc_roots_root(roots);
    let want = tc_roots_root(dest.roots);
    let have_pool = tc_pool_of_root(have);
    let want_pool = tc_pool_of_root(want);
    let same = dest.result_spec == NO_ID && have != ROOT_STATIC && want != ROOT_STATIC &&
               (have == want || (have_pool != NO_ID && have_pool == want_pool));
    if same {
        if record && dest.used_slot >= 0 && dest.used_slot < g_tc_dest_used.len {
            g_tc_dest_used[dest.used_slot as i64] = 1;
        }
        return true;
    }
    if dest.result_spec == NO_ID && dest.used_slot < 0 && !forwarding { return false; }
    let have_local = tc_is_temp(have) || (have != ROOT_STATIC && have < g_tc_vars.len &&
                     g_tc_vars[have as i64].owner_spec == spec && (g_tc_vars[have as i64].flags & VF_ISGLOBAL) == 0);
    let want_local = dest.result_spec == NO_ID && (tc_is_temp(want) || (want != ROOT_STATIC && want < g_tc_vars.len &&
                     g_tc_vars[want as i64].owner_spec == spec && (g_tc_vars[want as i64].flags & VF_ISGLOBAL) == 0));
    if spec == NO_ID || have == ROOT_STATIC || have_local || want_local { return false; }
    if dest.result_spec == NO_ID && !tc_is_class_root(have) && !tc_is_class_root(want) { return false; }
    if !record { return true; }
    if dest.used_slot >= 0 && dest.used_slot < g_tc_dest_used.len {
        g_tc_dest_used[dest.used_slot as i64] = 1;
    }
    let res_idx: i32 = if dest.result_spec != NO_ID { dest.result_index } else { -1 };
    let dst_r:   u32 = if dest.result_spec != NO_ID { ROOT_STATIC } else { want };
    var cur = g_tc_specs[spec as i64].relstore_head;
    while cur != NO_ID {
        let rs = g_tc_relstores[cur as i64];
        if rs.result == res_idx && rs.src_root == have && rs.dst_root == dst_r { return true; }
        cur = rs.next;
    }
    let nid_rs = g_tc_relstores.len as u32;
    g_tc_relstores.push(TcRelStore {
        src_root: have,
        dst_root: dst_r,
        result:   res_idx,
        next:     g_tc_specs[spec as i64].relstore_head,
    });
    g_tc_specs[spec as i64].relstore_head = nid_rs;
    return true;
}

fn tc_check_callee_relative(call_nid: u32, spec_id: u32, arg_base: i64, arg_cnt: i64) {
    if tc_stopped() || !g_tc_reachable || spec_id == NO_ID { return; }
    let sp = g_tc_specs[spec_id as i64];
    var cur = sp.relstore_head;
    if (sp.flags & SPF_INPROGRESS) != 0 {
        if sp.prev_rec == NO_ID { return; }
        cur = g_tc_prev_recs[sp.prev_rec as i64].relstore_head;
    }
    if cur == NO_ID { return; }
    // Snapshot entries in case a recursive call appends to this very spec's list
    let sbase = g_tc_tmp_seen.len;
    while cur != NO_ID {
        g_tc_tmp_seen.push(cur);
        cur = g_tc_relstores[cur as i64].next;
    }
    let scnt = g_tc_tmp_seen.len - sbase;
    var si: i64 = 0;
    while si < scnt && !tc_stopped() {
        let rs = g_tc_relstores[g_tc_tmp_seen[sbase + si] as i64];
        var src_mapped = TcRoots {};
        var d_wr = true;
        var d_bv = false;
        tc_map_class_root_to_args(spec_id, TcRootAlt { root: rs.src_root, flags: RAF_EXACT },
                                  arg_base, arg_cnt, false, src_mapped, d_wr, d_bv);
        var dest = TcDest {};
        if rs.result < 0 {
            var dst_mapped = TcRoots {};
            tc_map_class_root_to_args(spec_id, TcRootAlt { root: rs.dst_root, flags: RAF_EXACT },
                                      arg_base, arg_cnt, false, dst_mapped, d_wr, d_bv);
            dest = tc_dest_of_roots(dst_mapped, false, NO_ID);
        } else {
            let ri = rs.result as i64;
            if ri < g_tc_call_dst_len {
                dest = g_tc_call_dsts[g_tc_call_dst_base + ri];
            } else if g_tc_call_fwd && g_tc_call_dst_len > 0 &&
                      g_tc_call_dsts[g_tc_call_dst_base].result_spec != NO_ID {
                dest = g_tc_call_dsts[g_tc_call_dst_base];
                dest.result_index += rs.result;
            }
            if (dest.flags & DSTF_FILL) != 0 {
                tc_error_node(call_nid, "a result containing relative links to its destination cannot be a resize fill value, which is constructed once and copied");
                break;
            }
            var want = if ri == 0 { g_tc_call_res_ty } else { NO_ID };
            if want == NO_ID && dest.result_spec != NO_ID {
                let dsp = g_tc_specs[dest.result_spec as i64];
                if dest.result_index >= 0 && (dest.result_index as u32) < dsp.rets_len {
                    want = g_tc_type_ids[(dsp.rets_off + (dest.result_index as u32)) as i64];
                }
            }
            if (ri as u32) < sp.rets_len && !tc_result_layout_fits(g_tc_type_ids[(sp.rets_off + (ri as u32)) as i64], want) {
                tc_error_node(call_nid, "a result containing relative links to its destination cannot change representation; return the receiver's type");
                break;
            }
        }
        if !tc_relative_destination(src_mapped, dest, call_nid, true, true) {
            g_tc_msg.clear();
            g_tc_msg.append("a relative reference must point within the same root as its location (§3.9); call of ");
            g_tc_msg.append(ast_str(g_ast_fns[sp.fn_id as i64].name));
            g_tc_msg.append(" links a target rooted at ");
            tc_root_name_append(g_tc_msg, tc_roots_root(src_mapped));
            g_tc_msg.append(" to receiving storage ");
            if dest.result_spec != NO_ID {
                g_tc_msg.append("result ");
                sh_append_i64(g_tc_msg, (dest.result_index as i64) + 1);
                g_tc_msg.append(" of ");
                g_tc_msg.append(ast_str(g_ast_fns[g_tc_specs[dest.result_spec as i64].fn_id as i64].name));
            } else if tc_roots_root(dest.roots) != ROOT_STATIC {
                tc_root_name_append(g_tc_msg, tc_roots_root(dest.roots));
            } else {
                g_tc_msg.append("a temporary or argument slot");
            }
            tc_error_node(call_nid, g_tc_msg[..]);
            break;
        }
        si += 1;
    }
    if g_tc_tmp_seen.len > sbase { g_tc_tmp_seen.pop_n(g_tc_tmp_seen.len - sbase); }
}

recursive fn tc_breaks_built_where_received(nid: u32, target_nid: u32, result_idx: u32) -> bool {
    if nid == NO_ID || nid >= g_ast_nodes.len { return true; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_FNDECL || k == NK_FUNVAL { return true; }
    if k == NK_BREAK {
        if g_tc_nsym[nid as i64] == target_nid {
            return tc_built_where_received(n.a, result_idx);
        }
        return true;
    }
    if k == NK_BLOCK {
        var i: u32 = 0;
        while i < n.b {
            if !tc_breaks_built_where_received(g_ast_node_ids[(n.a + i) as i64], target_nid, result_idx) { return false; }
            i += 1;
        }
        return tc_breaks_built_where_received(n.c, target_nid, result_idx);
    }
    if k == NK_IFEXPR {
        return tc_breaks_built_where_received(n.a, target_nid, result_idx) &&
               tc_breaks_built_where_received(n.b, target_nid, result_idx) &&
               tc_breaks_built_where_received(n.c, target_nid, result_idx);
    }
    if k == NK_MATCHEXPR {
        if !tc_breaks_built_where_received(n.a, target_nid, result_idx) { return false; }
        var i: u32 = 0;
        while i < n.c {
            if !tc_breaks_built_where_received(g_ast_arms[(n.b + i) as i64].body, target_nid, result_idx) { return false; }
            i += 1;
        }
        return true;
    }
    if k == NK_WHILE || k == NK_BINARY || k == NK_ASSIGN || k == NK_INDEX || k == NK_RANGEEXPR {
        return tc_breaks_built_where_received(n.a, target_nid, result_idx) &&
               tc_breaks_built_where_received(n.b, target_nid, result_idx);
    }
    if k == NK_FORLOOP {
        let fd = g_ast_fors[n.b as i64];
        return tc_breaks_built_where_received(fd.iter, target_nid, result_idx) &&
               tc_breaks_built_where_received(fd.body, target_nid, result_idx);
    }
    if k == NK_LOOPEXPR || k == NK_EARLYBLOCK || k == NK_DEFER || k == NK_UNARY || k == NK_ASCAST || k == NK_DOT || k == NK_INCDEC {
        return tc_breaks_built_where_received(n.a, target_nid, result_idx);
    }
    if k == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        var i: u32 = 0;
        while i < vd.inits_len {
            if !tc_breaks_built_where_received(g_ast_node_ids[(vd.inits_off + i) as i64], target_nid, result_idx) { return false; }
            i += 1;
        }
        return true;
    }
    if k == NK_CALL {
        if !tc_breaks_built_where_received(n.a, target_nid, result_idx) { return false; }
        let cd = g_ast_calls[n.b as i64];
        var i: u32 = 0;
        while i < cd.args_len {
            if !tc_breaks_built_where_received(g_ast_node_ids[(cd.args_off + i) as i64], target_nid, result_idx) { return false; }
            i += 1;
        }
        return true;
    }
    return true;
}

recursive fn tc_built_where_received(nid: u32, result_idx: u32) -> bool {
    if nid == NO_ID || nid >= g_ast_nodes.len { return true; }
    let et = tc_get_node_ty(nid);
    if et != NO_ID && g_ast_types[et as i64].kind == TY_VOID { return true; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_BLOCK { return tc_built_where_received(n.c, result_idx); }
    if k == NK_IFEXPR {
        return tc_built_where_received(n.b, result_idx) && tc_built_where_received(n.c, result_idx);
    }
    if k == NK_MATCHEXPR {
        var i: u32 = 0;
        while i < n.c {
            if !tc_built_where_received(g_ast_arms[(n.b + i) as i64].body, result_idx) { return false; }
            i += 1;
        }
        return true;
    }
    if k == NK_LOOPEXPR { return tc_breaks_built_where_received(n.a, nid, result_idx); }
    if k == NK_EARLYBLOCK {
        return tc_breaks_built_where_received(n.a, nid, result_idx) &&
               tc_built_where_received(g_ast_nodes[n.a as i64].c, result_idx);
    }
    if k == NK_STRUCTLIT || k == NK_ARRAYLIT { return true; }
    if k == NK_DOT && (g_tc_nflags[nid as i64] & TCNF_VARIANT_CONST) != 0 { return true; }
    if k == NK_CALL {
        if g_tc_nbi[nid as i64] == B_DEFAULT { return true; }
        if (g_tc_nflags[nid as i64] & TCNF_HAS_CINFO) != 0 {
            let ci = g_tc_calls[g_tc_naux[nid as i64] as i64];
            if ci.fv_body != NO_ID && result_idx == 0 {
                return tc_built_where_received(g_ast_nodes[ci.fv_body as i64].c, 0);
            }
            if g_tc_nbi[nid as i64] == B_NONE && result_idx < ci.rettypes_len {
                let rt = g_tc_type_ids[(ci.rettypes_off + result_idx) as i64];
                if !tc_is_ref_or_slice(rt) {
                    if (ci.flags & CF_DISPATCH) != 0 {
                        var di: u32 = 0;
                        while di < ci.dispatch_len {
                            let dsp = g_tc_spec_ids[(ci.dispatch_off + di) as i64];
                            if dsp == NO_ID || (g_ast_fns[g_tc_specs[dsp as i64].fn_id as i64].flags & FNF_EXTERN) != 0 {
                                return false;
                            }
                            di += 1;
                        }
                        return ci.dispatch_len > 0;
                    }
                    return ci.spec_id != NO_ID &&
                           (g_ast_fns[g_tc_specs[ci.spec_id as i64].fn_id as i64].flags & FNF_EXTERN) == 0;
                }
            }
        }
    }
    return false;
}

recursive fn tc_self_rel_pointees(tid: u32) {
    if tid == NO_ID || tc_stopped() { return; }
    let t = g_ast_types[tid as i64];
    if t.kind == TY_REF {
        if t.storage >= 0 && t.name.len == 0 {
            g_tc_tmp_types2.push(tc_load_type(t.sub));
        }
        return;
    }
    if t.kind == TY_ARRAY { tc_self_rel_pointees(t.sub); return; }
    if t.kind == TY_STRUCT {
        let si = tc_get_struct_inst(tid);
        if si == NO_ID || tc_stopped() { return; }
        let inst = g_tc_sinsts[si as i64];
        var i: u32 = 0;
        while i < inst.ftypes_len {
            let ft = g_tc_type_ids[(inst.ftypes_off + i) as i64];
            if ft != NO_ID { tc_self_rel_pointees(ft); }
            i += 1;
        }
    } else if t.kind == TY_ENUM {
        let ei = tc_get_enum_inst(tid);
        if ei == NO_ID || tc_stopped() { return; }
        let inst = g_tc_einsts[ei as i64];
        var vi: u32 = 0;
        while vi < inst.vft_len {
            let run = g_tc_vruns[(inst.vft_off + vi) as i64];
            var fi: u32 = 0;
            while fi < run.fields_len {
                let ft = g_tc_type_ids[(run.ftypes_off + fi) as i64];
                if ft != NO_ID { tc_self_rel_pointees(ft); }
                fi += 1;
            }
            vi += 1;
        }
    } else if t.kind == TY_VARIANT {
        let ei = tc_get_enum_inst(t.sub);
        if ei == NO_ID || tc_stopped() { return; }
        let inst = g_tc_einsts[ei as i64];
        let run = g_tc_vruns[(inst.vft_off + t.variant_idx) as i64];
        var fi: u32 = 0;
        while fi < run.fields_len {
            let ft = g_tc_type_ids[(run.ftypes_off + fi) as i64];
            if ft != NO_ID { tc_self_rel_pointees(ft); }
            fi += 1;
        }
    }
}

fn tc_named_result_keeps_links(tid: u32) -> bool {
    let hbase = g_tc_tmp_types.len;
    let pbase = g_tc_tmp_types2.len;
    var tail = tid;
    while tail != NO_ID && g_ast_types[tail as i64].kind == TY_STRUCT && tc_class_of(tail) == SC_RESIZABLE {
        let si = tc_get_struct_inst(tail);
        if si == NO_ID || tc_stopped() { break; }
        let inst = g_tc_sinsts[si as i64];
        var last_ft = NO_ID;
        var last_i: i64 = -1;
        var fi:     u32 = 0;
        while fi < inst.ftypes_len {
            let ft = g_tc_type_ids[(inst.ftypes_off + fi) as i64];
            if ft != NO_ID { last_ft = ft; last_i = fi; }
            fi += 1;
        }
        if last_i < 0 { break; }
        fi = 0;
        while fi < last_i {
            let ft = g_tc_type_ids[(inst.ftypes_off + fi) as i64];
            if ft != NO_ID { g_tc_tmp_types.push(ft); }
            fi += 1;
        }
        tail = last_ft;
    }
    var ok = true;
    if tail != NO_ID && g_ast_types[tail as i64].kind != TY_ARRAY && tc_class_of(tail) == SC_RESIZABLE {
        ok = false;
    }
    if ok {
        tc_self_rel_pointees(tail);
        var hi = hbase;
        while hi < g_tc_tmp_types.len && ok {
            let h = g_tc_tmp_types[hi];
            if tc_has_rel_ref(h, false) { ok = false; break; }
            var pi = pbase;
            while pi < g_tc_tmp_types2.len {
                if tc_can_contain(h, g_tc_tmp_types2[pi]) { ok = false; break; }
                pi += 1;
            }
            hi += 1;
        }
    }
    if g_tc_tmp_types.len > hbase { g_tc_tmp_types.pop_n(g_tc_tmp_types.len - hbase); }
    if g_tc_tmp_types2.len > pbase { g_tc_tmp_types2.pop_n(g_tc_tmp_types2.len - pbase); }
    return ok;
}

fn tc_allow_named_result(ident_nid: u32, tid: u32) -> bool {
    if g_tc_frames.len == 0 || ident_nid == NO_ID { return false; }
    let fr = g_tc_frames[g_tc_frames.len - 1];
    let spec_id = fr.spec_id;
    let vid = g_tc_nsym[ident_nid as i64];
    if spec_id == NO_ID || fr.fn_id == NO_ID || fr.isfunval || fr.isdefault || vid == NO_ID || vid >= g_tc_vars.len {
        return false;
    }
    let sp = g_tc_specs[spec_id as i64];
    let vd = g_tc_vars[vid as i64];
    if sp.body == NO_ID || vd.type_id == NO_ID ||
       ((sp.flags & SPF_RETSKNOWN) != 0 && sp.rets_len != 1) ||
       tc_class_of(tid) == SC_FIXED {
        return false;
    }
    let bn = g_ast_nodes[sp.body as i64];
    var top = false;
    var si: u32 = 0;
    while si < bn.b {
        let st = g_ast_node_ids[(bn.a + si) as i64];
        if g_ast_nodes[st as i64].kind == NK_VARDECL && g_ast_vardecls[g_ast_nodes[st as i64].b as i64].names_len == 1 &&
           g_tc_nsym[st as i64] == vid {
            top = true;
            break;
        }
        si += 1;
    }
    if !top { return false; }
    let ct = vd.type_id;
    let ctt = g_ast_types[ct as i64];
    let tt = g_ast_types[tid as i64];
    let elems = ctt.kind == TY_ARRAY && (ctt.akind == AK_GROW || ctt.akind == AK_GROWSHRINK);
    if !tc_type_eq(ct, tid) && !(elems && tt.kind == TY_ARRAY && tt.akind == AK_VAR && tc_type_eq(ctt.sub, tt.sub)) {
        return false;
    }
    if !tc_named_result_keeps_links(ct) { return false; }
    g_tc_named_ret_uses.push(TcNamedRetUse { spec_id: spec_id, at_node: ident_nid, vid: vid });
    return true;
}

recursive fn tc_named_result_walk(nid: u32, spec_id: u32, top_base: i64, cand: u32&, ok: bool&) {
    if nid == NO_ID || !ok || nid >= g_ast_nodes.len { return; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_FNDECL || k == NK_FUNVAL { return; }
    if k == NK_RETURN {
        let rspec = g_tc_nsym[nid as i64];
        if rspec == spec_id || rspec == NO_ID {
            if n.b != 1 { ok = false; return; }
            let rv = g_ast_node_ids[n.a as i64];
            if rv == NO_ID || g_ast_nodes[rv as i64].kind != NK_IDENT { ok = false; return; }
            let rvid = g_tc_nsym[rv as i64];
            var in_top = false;
            var ti = top_base;
            while ti < g_tc_tmp_vars.len {
                if g_tc_tmp_vars[ti] == rvid { in_top = true; break; }
                ti += 1;
            }
            if !in_top || (cand != NO_ID && cand != rvid) { ok = false; return; }
            cand = rvid;
        }
        return;
    }
    if k == NK_BLOCK {
        var i: u32 = 0;
        while i < n.b && ok { tc_named_result_walk(g_ast_node_ids[(n.a + i) as i64], spec_id, top_base, cand, ok); i += 1; }
        tc_named_result_walk(n.c, spec_id, top_base, cand, ok);
        return;
    }
    if k == NK_IFEXPR {
        tc_named_result_walk(n.a, spec_id, top_base, cand, ok);
        tc_named_result_walk(n.b, spec_id, top_base, cand, ok);
        tc_named_result_walk(n.c, spec_id, top_base, cand, ok);
        return;
    }
    if k == NK_MATCHEXPR {
        tc_named_result_walk(n.a, spec_id, top_base, cand, ok);
        var i: u32 = 0;
        while i < n.c && ok { tc_named_result_walk(g_ast_arms[(n.b + i) as i64].body, spec_id, top_base, cand, ok); i += 1; }
        return;
    }
    if k == NK_WHILE || k == NK_BINARY || k == NK_ASSIGN || k == NK_INDEX || k == NK_RANGEEXPR {
        tc_named_result_walk(n.a, spec_id, top_base, cand, ok);
        tc_named_result_walk(n.b, spec_id, top_base, cand, ok);
        return;
    }
    if k == NK_FORLOOP {
        let fd = g_ast_fors[n.b as i64];
        tc_named_result_walk(fd.iter, spec_id, top_base, cand, ok);
        tc_named_result_walk(fd.body, spec_id, top_base, cand, ok);
        return;
    }
    if k == NK_LOOPEXPR || k == NK_EARLYBLOCK || k == NK_DEFER || k == NK_UNARY || k == NK_ASCAST || k == NK_DOT || k == NK_INCDEC || k == NK_BREAK {
        tc_named_result_walk(n.a, spec_id, top_base, cand, ok);
        return;
    }
    if k == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        var i: u32 = 0;
        while i < vd.inits_len && ok { tc_named_result_walk(g_ast_node_ids[(vd.inits_off + i) as i64], spec_id, top_base, cand, ok); i += 1; }
        return;
    }
    if k == NK_CALL {
        tc_named_result_walk(n.a, spec_id, top_base, cand, ok);
        let cd = g_ast_calls[n.b as i64];
        var i: u32 = 0;
        while i < cd.args_len && ok { tc_named_result_walk(g_ast_node_ids[(cd.args_off + i) as i64], spec_id, top_base, cand, ok); i += 1; }
        if (g_tc_nflags[nid as i64] & TCNF_HAS_CINFO) != 0 {
            let ci = g_tc_calls[g_tc_naux[nid as i64] as i64];
            if ci.fv_body != NO_ID { tc_named_result_walk(ci.fv_body, spec_id, top_base, cand, ok); }
        }
    }
}

fn tc_named_result_of(spec_id: u32) -> u32 {
    let body = g_tc_specs[spec_id as i64].body;
    if body == NO_ID { return NO_ID; }
    let bn = g_ast_nodes[body as i64];
    let top_base = g_tc_tmp_vars.len;
    var si: u32 = 0;
    while si < bn.b {
        let st = g_ast_node_ids[(bn.a + si) as i64];
        if g_ast_nodes[st as i64].kind == NK_VARDECL && g_ast_vardecls[g_ast_nodes[st as i64].b as i64].names_len == 1 {
            let v = g_tc_nsym[st as i64];
            if v != NO_ID { g_tc_tmp_vars.push(v); }
        }
        si += 1;
    }
    var cand = NO_ID;
    var ok = true;
    tc_named_result_walk(body, spec_id, top_base, cand, ok);
    if ok && bn.c != NO_ID {
        let tt = tc_get_node_ty(bn.c);
        if tt != NO_ID && g_ast_types[tt as i64].kind != TY_VOID {
            if g_ast_nodes[bn.c as i64].kind != NK_IDENT {
                ok = false;
            } else {
                let rvid = g_tc_nsym[bn.c as i64];
                var in_top = false;
                var ti = top_base;
                while ti < g_tc_tmp_vars.len {
                    if g_tc_tmp_vars[ti] == rvid { in_top = true; break; }
                    ti += 1;
                }
                if !in_top || (cand != NO_ID && cand != rvid) { ok = false; }
                else { cand = rvid; }
            }
        }
    }
    if g_tc_tmp_vars.len > top_base { g_tc_tmp_vars.pop_n(g_tc_tmp_vars.len - top_base); }
    return if ok { cand } else { NO_ID };
}

fn tc_roots_may_reach(r: TcRoots, vid: u32) -> bool {
    if r.unknown { return true; }
    var i: i64 = 0;
    while i < r.len {
        let a = tc_roots_get(r, i);
        if a.root == vid || (a.flags & RAF_EXACT) == 0 { return true; }
        i += 1;
    }
    return false;
}

recursive fn tc_may_reach_local_walk(nid: u32, vid: u32, found: bool&) {
    if nid == NO_ID || found || nid >= g_ast_nodes.len { return; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_IDENT {
        let d = g_tc_nsym[nid as i64];
        if d != NO_ID && d < g_tc_vars.len {
            if d == vid { found = true; return; }
            let vd = g_tc_vars[d as i64];
            if (vd.flags & (VF_ISGLOBAL | VF_ISPARAM)) == 0 && vd.type_id != NO_ID {
                let refs = tc_is_ref_or_slice(vd.type_id);
                if (refs && ((vd.flags & VF_REFROOTKNOWN) == 0 || vd.ref_prov.roots.len == 0 ||
                             tc_roots_may_reach(vd.ref_prov.roots, vid))) ||
                   tc_roots_may_reach(vd.contents, vid) {
                    found = true;
                    return;
                }
            }
        }
        return;
    }
    if k == NK_FNDECL || k == NK_FUNVAL { return; }
    if k == NK_BLOCK {
        var i: u32 = 0;
        while i < n.b && !found { tc_may_reach_local_walk(g_ast_node_ids[(n.a + i) as i64], vid, found); i += 1; }
        tc_may_reach_local_walk(n.c, vid, found);
        return;
    }
    if k == NK_IFEXPR || k == NK_SLICEEXPR {
        tc_may_reach_local_walk(n.a, vid, found);
        tc_may_reach_local_walk(n.b, vid, found);
        tc_may_reach_local_walk(n.c, vid, found);
        return;
    }
    if k == NK_WHILE || k == NK_BINARY || k == NK_ASSIGN || k == NK_INDEX || k == NK_RANGEEXPR {
        tc_may_reach_local_walk(n.a, vid, found);
        tc_may_reach_local_walk(n.b, vid, found);
        return;
    }
    if k == NK_LOOPEXPR || k == NK_EARLYBLOCK || k == NK_DEFER || k == NK_UNARY || k == NK_ASCAST || k == NK_DOT || k == NK_INCDEC || k == NK_BREAK {
        tc_may_reach_local_walk(n.a, vid, found);
        return;
    }
    if k == NK_INLINEBLOCK { tc_may_reach_local_walk(n.c, vid, found); return; }
    if k == NK_FORLOOP {
        let fd = g_ast_fors[n.b as i64];
        tc_may_reach_local_walk(fd.iter, vid, found);
        tc_may_reach_local_walk(fd.body, vid, found);
        return;
    }
    if k == NK_MATCHEXPR {
        tc_may_reach_local_walk(n.a, vid, found);
        var i: u32 = 0;
        while i < n.c && !found { tc_may_reach_local_walk(g_ast_arms[(n.b + i) as i64].body, vid, found); i += 1; }
        return;
    }
    if k == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        var i: u32 = 0;
        while i < vd.inits_len && !found { tc_may_reach_local_walk(g_ast_node_ids[(vd.inits_off + i) as i64], vid, found); i += 1; }
        return;
    }
    if k == NK_RETURN {
        var i: u32 = 0;
        while i < n.b && !found { tc_may_reach_local_walk(g_ast_node_ids[(n.a + i) as i64], vid, found); i += 1; }
        return;
    }
    if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG1) != 0 { tc_may_reach_local_walk(n.c, vid, found); }
        else if (n.flags & NF_FLAG0) != 0 { tc_may_reach_local_walk(n.a, vid, found); tc_may_reach_local_walk(n.b, vid, found); }
        else {
            var i: u32 = 0;
            while i < n.b && !found { tc_may_reach_local_walk(g_ast_node_ids[(n.a + i) as i64], vid, found); i += 1; }
        }
        return;
    }
    if k == NK_STRUCTLIT {
        let sl = g_ast_slits[n.b as i64];
        var i: u32 = 0;
        while i < sl.inits_len && !found { tc_may_reach_local_walk(g_ast_inits[(sl.inits_off + i) as i64].val, vid, found); i += 1; }
        tc_may_reach_local_walk(sl.spread, vid, found);
        return;
    }
    if k == NK_CALL {
        tc_may_reach_local_walk(n.a, vid, found);
        let cd = g_ast_calls[n.b as i64];
        var i: u32 = 0;
        while i < cd.args_len && !found { tc_may_reach_local_walk(g_ast_node_ids[(cd.args_off + i) as i64], vid, found); i += 1; }
        if nid < g_tc_nflags.len && (g_tc_nflags[nid as i64] & TCNF_HAS_CINFO) != 0 &&
           g_tc_naux[nid as i64] < g_tc_calls.len {
            let ci = g_tc_calls[g_tc_naux[nid as i64] as i64];
            if ci.fv_body != NO_ID { tc_may_reach_local_walk(ci.fv_body, vid, found); }
        }
    }
}

fn tc_may_reach_local(nid: u32, vid: u32) -> bool {
    if vid == NO_ID || vid >= g_tc_vars.len { return false; }
    if (g_tc_vars[vid as i64].flags & VF_CAPTURED) != 0 { return true; }
    var found = false;
    tc_may_reach_local_walk(nid, vid, found);
    return found;
}

var g_tc_nr_others: u32[>..<] = [];

recursive fn tc_nr_slot_walk(nid: u32, spec_id: u32, nrets: u32, ridx: u32, top_base: i64,
                             cand: u32&, stop_kind: u8&, stop_at: u32&, stop_other: u32&) {
    if nid == NO_ID || nid >= g_ast_nodes.len { return; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_FNDECL || k == NK_FUNVAL { return; }
    if k == NK_RETURN {
        let rspec = g_tc_nsym[nid as i64];
        if rspec == spec_id || rspec == NO_ID {
            if n.b != nrets {
                if stop_kind == 0 { stop_kind = 1; stop_at = nid; }
            } else {
                let rv = g_ast_node_ids[(n.a + ridx) as i64];
                if rv != NO_ID && g_ast_nodes[rv as i64].kind == NK_IDENT {
                    let rvid = g_tc_nsym[rv as i64];
                    var in_top = false;
                    var ti = top_base;
                    while ti < g_tc_tmp_vars.len {
                        if g_tc_tmp_vars[ti] == rvid { in_top = true; break; }
                        ti += 1;
                    }
                    if in_top {
                        if cand != NO_ID && cand != rvid {
                            if stop_kind == 0 { stop_kind = 2; stop_at = rv; stop_other = rvid; }
                        } else if cand == NO_ID {
                            cand = rvid;
                        }
                    } else {
                        g_tc_nr_others.push(rv);
                    }
                } else if rv != NO_ID {
                    g_tc_nr_others.push(rv);
                }
            }
        }
        var ri: u32 = 0;
        while ri < n.b { tc_nr_slot_walk(g_ast_node_ids[(n.a + ri) as i64], spec_id, nrets, ridx, top_base, cand, stop_kind, stop_at, stop_other); ri += 1; }
        return;
    }
    if k == NK_BLOCK {
        var i: u32 = 0;
        while i < n.b { tc_nr_slot_walk(g_ast_node_ids[(n.a + i) as i64], spec_id, nrets, ridx, top_base, cand, stop_kind, stop_at, stop_other); i += 1; }
        tc_nr_slot_walk(n.c, spec_id, nrets, ridx, top_base, cand, stop_kind, stop_at, stop_other);
        return;
    }
    if k == NK_IFEXPR || k == NK_SLICEEXPR {
        tc_nr_slot_walk(n.a, spec_id, nrets, ridx, top_base, cand, stop_kind, stop_at, stop_other);
        tc_nr_slot_walk(n.b, spec_id, nrets, ridx, top_base, cand, stop_kind, stop_at, stop_other);
        tc_nr_slot_walk(n.c, spec_id, nrets, ridx, top_base, cand, stop_kind, stop_at, stop_other);
        return;
    }
    if k == NK_WHILE || k == NK_BINARY || k == NK_ASSIGN || k == NK_INDEX || k == NK_RANGEEXPR {
        tc_nr_slot_walk(n.a, spec_id, nrets, ridx, top_base, cand, stop_kind, stop_at, stop_other);
        tc_nr_slot_walk(n.b, spec_id, nrets, ridx, top_base, cand, stop_kind, stop_at, stop_other);
        return;
    }
    if k == NK_LOOPEXPR || k == NK_EARLYBLOCK || k == NK_DEFER || k == NK_UNARY || k == NK_ASCAST || k == NK_DOT || k == NK_INCDEC || k == NK_BREAK {
        tc_nr_slot_walk(n.a, spec_id, nrets, ridx, top_base, cand, stop_kind, stop_at, stop_other);
        return;
    }
    if k == NK_FORLOOP {
        let fd = g_ast_fors[n.b as i64];
        tc_nr_slot_walk(fd.iter, spec_id, nrets, ridx, top_base, cand, stop_kind, stop_at, stop_other);
        tc_nr_slot_walk(fd.body, spec_id, nrets, ridx, top_base, cand, stop_kind, stop_at, stop_other);
        return;
    }
    if k == NK_MATCHEXPR {
        tc_nr_slot_walk(n.a, spec_id, nrets, ridx, top_base, cand, stop_kind, stop_at, stop_other);
        var i: u32 = 0;
        while i < n.c { tc_nr_slot_walk(g_ast_arms[(n.b + i) as i64].body, spec_id, nrets, ridx, top_base, cand, stop_kind, stop_at, stop_other); i += 1; }
        return;
    }
    if k == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        var i: u32 = 0;
        while i < vd.inits_len { tc_nr_slot_walk(g_ast_node_ids[(vd.inits_off + i) as i64], spec_id, nrets, ridx, top_base, cand, stop_kind, stop_at, stop_other); i += 1; }
        return;
    }
    if k == NK_CALL {
        tc_nr_slot_walk(n.a, spec_id, nrets, ridx, top_base, cand, stop_kind, stop_at, stop_other);
        let cd = g_ast_calls[n.b as i64];
        var i: u32 = 0;
        while i < cd.args_len { tc_nr_slot_walk(g_ast_node_ids[(cd.args_off + i) as i64], spec_id, nrets, ridx, top_base, cand, stop_kind, stop_at, stop_other); i += 1; }
        if nid < g_tc_nflags.len && (g_tc_nflags[nid as i64] & TCNF_HAS_CINFO) != 0 &&
           g_tc_naux[nid as i64] < g_tc_calls.len {
            let ci = g_tc_calls[g_tc_naux[nid as i64] as i64];
            if ci.fv_body != NO_ID { tc_nr_slot_walk(ci.fv_body, spec_id, nrets, ridx, top_base, cand, stop_kind, stop_at, stop_other); }
        }
    }
}

fn tc_named_result_copy_warnings(spec_id: u32) {
    if spec_id == NO_ID || spec_id >= g_tc_specs.len { return; }
    let sp = g_tc_specs[spec_id as i64];
    if sp.body == NO_ID || sp.rets_len == 0 { return; }
    let bn = g_ast_nodes[sp.body as i64];
    let top_base = g_tc_tmp_vars.len;
    var si: u32 = 0;
    while si < bn.b {
        let st = g_ast_node_ids[(bn.a + si) as i64];
        if g_ast_nodes[st as i64].kind == NK_VARDECL && g_ast_vardecls[g_ast_nodes[st as i64].b as i64].names_len == 1 {
            let v = g_tc_nsym[st as i64];
            if v != NO_ID { g_tc_tmp_vars.push(v); }
        }
        si += 1;
    }
    var j: u32 = 0;
    while j < sp.rets_len {
        let rt = g_tc_type_ids[(sp.rets_off + j) as i64];
        if tc_class_of(rt) != SC_FIXED {
            let obase = g_tc_nr_others.len;
            var cand = NO_ID;
            var stop_kind: u8 = 0;
            var stop_at = NO_ID;
            var stop_other = NO_ID;
            tc_nr_slot_walk(sp.body, spec_id, sp.rets_len, j, top_base, cand, stop_kind, stop_at, stop_other);
            if bn.c != NO_ID && sp.rets_len == 1 {
                let tt = tc_get_node_ty(bn.c);
                if tt != NO_ID && g_ast_types[tt as i64].kind != TY_VOID {
                    if g_ast_nodes[bn.c as i64].kind == NK_IDENT {
                        let rvid = g_tc_nsym[bn.c as i64];
                        var in_top = false;
                        var ti = top_base;
                        while ti < g_tc_tmp_vars.len {
                            if g_tc_tmp_vars[ti] == rvid { in_top = true; break; }
                            ti += 1;
                        }
                        if in_top {
                            if cand != NO_ID && cand != rvid {
                                if stop_kind == 0 { stop_kind = 2; stop_at = bn.c; stop_other = rvid; }
                            } else if cand == NO_ID {
                                cand = rvid;
                            }
                        } else {
                            g_tc_nr_others.push(bn.c);
                        }
                    } else {
                        g_tc_nr_others.push(bn.c);
                    }
                }
            }
            if cand != NO_ID {
                var oi = obase;
                while oi < g_tc_nr_others.len && stop_kind == 0 {
                    let ov = g_tc_nr_others[oi];
                    if tc_may_reach_local(ov, cand) {
                        stop_kind = 3;
                        stop_at = ov;
                    }
                    oi += 1;
                }
                if stop_kind != 0 && stop_at != NO_ID {
                    g_tc_warn_buf.clear();
                    g_tc_warn_buf.push('`');
                    g_tc_warn_buf.append(ast_str(g_tc_vars[cand as i64].name));
                    g_tc_warn_buf.append("` is copied on return rather than built where the result goes: ");
                    if stop_kind == 1 {
                        g_tc_warn_buf.append("a return forwards several results of a call");
                    } else if stop_kind == 2 {
                        g_tc_warn_buf.append("another return hands back `");
                        g_tc_warn_buf.append(ast_str(g_tc_vars[stop_other as i64].name));
                        g_tc_warn_buf.push('`');
                    } else {
                        g_tc_warn_buf.append("another return's value may read or write it");
                    }
                    g_tc_warn_buf.append(" (§7.3)");
                    tc_warn_node(stop_at, g_tc_warn_buf[..]);
                }
            }
            if g_tc_nr_others.len > obase { g_tc_nr_others.pop_n(g_tc_nr_others.len - obase); }
        }
        j += 1;
    }
    if g_tc_tmp_vars.len > top_base { g_tc_tmp_vars.pop_n(g_tc_tmp_vars.len - top_base); }
}

fn tc_check_named_result_uses(spec_id: u32) {
    var named = NO_ID;
    var found = false;
    var wi: i64 = 0;
    var ri: i64 = 0;
    while ri < g_tc_named_ret_uses.len {
        let u = g_tc_named_ret_uses[ri];
        if u.spec_id != spec_id {
            if wi != ri { g_tc_named_ret_uses[wi] = u; }
            wi += 1;
        } else {
            if !found {
                named = tc_named_result_of(spec_id);
                found = true;
            }
            if named != u.vid && !tc_stopped() {
                g_tc_msg.clear();
                g_tc_msg.append("copying a value of type ");
                tc_append_type_str(g_tc_msg, g_tc_vars[u.vid as i64].type_id);
                g_tc_msg.append(", which contains self-relative references, is not supported: ");
                g_tc_msg.append(ast_str(g_tc_vars[u.vid as i64].name));
                g_tc_msg.append(" is built where the result goes only where every return of ");
                g_tc_msg.append(ast_str(g_ast_fns[g_tc_specs[spec_id as i64].fn_id as i64].name));
                g_tc_msg.append(" gives it (§7.3); construct it in place");
                tc_error_node(u.at_node, g_tc_msg[..]);
            }
            g_tc_specs[spec_id as i64].flags = g_tc_specs[spec_id as i64].flags | SPF_RELNAMEDRESULT;
        }
        ri += 1;
    }
    if g_tc_named_ret_uses.len > wi { g_tc_named_ret_uses.pop_n(g_tc_named_ret_uses.len - wi); }
}

recursive fn tc_defer_collect_callees(nid: u32, out_base: i64) {
    if nid == NO_ID { return; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_CALL {
        let cd = g_ast_calls[n.b as i64];
        let has_cinfo = (g_tc_nflags[nid as i64] & TCNF_HAS_CINFO) != 0 &&
                        g_tc_naux[nid as i64] < (g_tc_calls.len as u32);
        if has_cinfo {
            let ci = g_tc_calls[g_tc_naux[nid as i64] as i64];
            if ci.spec_id != NO_ID { g_tc_tmp_vis.push(ci.spec_id); }
            var di: u32 = 0;
            while di < ci.dispatch_len { g_tc_tmp_vis.push(g_tc_spec_ids[(ci.dispatch_off + di) as i64]); di += 1; }
            var fi: u32 = 0;
            while fi < ci.fmtspecs_len { g_tc_tmp_vis.push(g_tc_spec_ids[(ci.fmtspecs_off + fi) as i64]); fi += 1; }
            if ci.fv_body != NO_ID { tc_defer_collect_callees(ci.fv_body, out_base); }
        }
        tc_defer_collect_callees(n.a, out_base);
        var ai: u32 = 0;
        while ai < cd.args_len { tc_defer_collect_callees(g_ast_node_ids[(cd.args_off + ai) as i64], out_base); ai += 1; }
        return;
    }
    if k == NK_BLOCK {
        var i: u32 = 0;
        while i < n.b { tc_defer_collect_callees(g_ast_node_ids[(n.a + i) as i64], out_base); i += 1; }
        tc_defer_collect_callees(n.c, out_base);
        return;
    }
    if k == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        var i: u32 = 0;
        while i < vd.inits_len { tc_defer_collect_callees(g_ast_node_ids[(vd.inits_off + i) as i64], out_base); i += 1; }
        return;
    }
    if k == NK_ASSIGN || k == NK_WHILE || k == NK_BINARY || k == NK_INDEX || k == NK_RANGEEXPR {
        tc_defer_collect_callees(n.a, out_base);
        tc_defer_collect_callees(n.b, out_base);
        return;
    }
    if k == NK_IFEXPR || k == NK_SLICEEXPR {
        tc_defer_collect_callees(n.a, out_base);
        tc_defer_collect_callees(n.b, out_base);
        tc_defer_collect_callees(n.c, out_base);
        return;
    }
    if k == NK_MATCHEXPR {
        tc_defer_collect_callees(n.a, out_base);
        var i: u32 = 0;
        while i < n.c { tc_defer_collect_callees(g_ast_arms[(n.b + i) as i64].body, out_base); i += 1; }
        return;
    }
    if k == NK_FORLOOP {
        let fd = g_ast_fors[n.b as i64];
        tc_defer_collect_callees(fd.iter, out_base);
        tc_defer_collect_callees(fd.body, out_base);
        return;
    }
    if k == NK_LOOPEXPR || k == NK_EARLYBLOCK || k == NK_DEFER || k == NK_UNARY || k == NK_ASCAST || k == NK_DOT || k == NK_BREAK || k == NK_INCDEC {
        tc_defer_collect_callees(n.a, out_base);
        return;
    }
    if k == NK_RETURN {
        var i: u32 = 0;
        while i < n.b { tc_defer_collect_callees(g_ast_node_ids[(n.a + i) as i64], out_base); i += 1; }
        return;
    }
    if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG1) != 0 { tc_defer_collect_callees(n.c, out_base); }
        else if (n.flags & NF_FLAG0) != 0 { tc_defer_collect_callees(n.a, out_base); tc_defer_collect_callees(n.b, out_base); }
        else {
            var i: u32 = 0;
            while i < n.b { tc_defer_collect_callees(g_ast_node_ids[(n.a + i) as i64], out_base); i += 1; }
        }
        return;
    }
    if k == NK_STRUCTLIT {
        let sd = g_ast_slits[n.b as i64];
        var i: u32 = 0;
        while i < sd.inits_len { tc_defer_collect_callees(g_ast_inits[(sd.inits_off + i) as i64].val, out_base); i += 1; }
        return;
    }
    if k == NK_CONSTFOR || k == NK_CONSTIF {
        let blk = g_tc_naux[nid as i64];
        if blk != NO_ID { tc_defer_collect_callees(blk, out_base); }
    }
}

recursive fn tc_check_defers_walk(nid: u32, spec_id: u32, named_vid: u32, rfvia: const u32[:]) {
    if nid == NO_ID || tc_stopped() { return; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_DEFER {
        let kw = if (n.flags & NF_FLAG0) != 0 { "errdefer" } else { "defer" };
        let cbase = g_tc_tmp_vis.len;
        tc_defer_collect_callees(n.a, cbase);
        var ci = cbase;
        while ci < g_tc_tmp_vis.len {
            let ksp = g_tc_tmp_vis[ci];
            if ksp != NO_ID && ksp < rfvia.len && rfvia[ksp as i64] != NO_ID {
                g_tc_msg.clear();
                g_tc_msg.append(kw);
                g_tc_msg.append(" body calls ");
                g_tc_msg.append(ast_str(g_ast_fns[g_tc_specs[ksp as i64].fn_id as i64].qname));
                g_tc_msg.append(", which");
                var cur_s = ksp;
                var steps: i32 = 0;
                while cur_s != NO_ID && cur_s < rfvia.len && rfvia[cur_s as i64] != cur_s && steps < 64 {
                    let nxt_s = rfvia[cur_s as i64];
                    if nxt_s == NO_ID || nxt_s >= g_tc_specs.len { break; }
                    g_tc_msg.append(" calls ");
                    g_tc_msg.append(ast_str(g_ast_fns[g_tc_specs[nxt_s as i64].fn_id as i64].qname));
                    g_tc_msg.append(", which");
                    cur_s = nxt_s;
                    steps += 1;
                }
                g_tc_msg.append(" uses a long-distance return (a `return ... from` site, a frame one passes through, or a catch, §7.9): a defer body runs while such a return may be in flight (§6.6)");
                tc_item_error(nid, g_tc_msg[..]);
                break;
            }
            ci += 1;
        }
        if named_vid != NO_ID {
            var mi: i64 = 0;
            while mi < g_tc_defer_mentions.len {
                let dm = g_tc_defer_mentions[mi];
                if dm.defer_nid == nid && dm.vid == named_vid {
                    g_tc_msg.clear();
                    g_tc_msg.append(kw);
                    g_tc_msg.append(" body names ");
                    g_tc_msg.append(ast_str(g_tc_vars[named_vid as i64].name));
                    g_tc_msg.append(", which ");
                    g_tc_msg.append(ast_str(g_ast_fns[g_tc_specs[spec_id as i64].fn_id as i64].qname));
                    g_tc_msg.append(" returns by name and so builds at its destination (§7.3): a defer runs after the value is complete (§6.6)");
                    tc_item_error(nid, g_tc_msg[..]);
                    break;
                }
                mi += 1;
            }
            var ci2 = cbase;
            while ci2 < g_tc_tmp_vis.len {
                let ksp = g_tc_tmp_vis[ci2];
                if ksp != NO_ID && ksp < g_tc_specs.len {
                    var er = g_tc_specs[ksp as i64].env_read_head;
                    while er != NO_ID {
                        if g_tc_env_reads[er as i64].vid == named_vid {
                            g_tc_msg.clear();
                            g_tc_msg.append(kw);
                            g_tc_msg.append(" body calls ");
                            g_tc_msg.append(ast_str(g_ast_fns[g_tc_specs[ksp as i64].fn_id as i64].qname));
                            g_tc_msg.append(", which names ");
                            g_tc_msg.append(ast_str(g_tc_vars[named_vid as i64].name));
                            g_tc_msg.append(", which ");
                            g_tc_msg.append(ast_str(g_ast_fns[g_tc_specs[spec_id as i64].fn_id as i64].qname));
                            g_tc_msg.append(" returns by name and so builds at its destination (§7.3): a defer runs after the value is complete (§6.6)");
                            tc_item_error(nid, g_tc_msg[..]);
                            break;
                        }
                        er = g_tc_env_reads[er as i64].next;
                    }
                }
                ci2 += 1;
            }
        }
        if g_tc_tmp_vis.len > cbase { g_tc_tmp_vis.pop_n(g_tc_tmp_vis.len - cbase); }
        return;
    }
    if k == NK_BLOCK {
        var i: u32 = 0;
        while i < n.b { tc_check_defers_walk(g_ast_node_ids[(n.a + i) as i64], spec_id, named_vid, rfvia); i += 1; }
        tc_check_defers_walk(n.c, spec_id, named_vid, rfvia);
        return;
    }
    if k == NK_IFEXPR {
        tc_check_defers_walk(n.a, spec_id, named_vid, rfvia);
        tc_check_defers_walk(n.b, spec_id, named_vid, rfvia);
        tc_check_defers_walk(n.c, spec_id, named_vid, rfvia);
        return;
    }
    if k == NK_MATCHEXPR {
        var i: u32 = 0;
        while i < n.c { tc_check_defers_walk(g_ast_arms[(n.b + i) as i64].body, spec_id, named_vid, rfvia); i += 1; }
        return;
    }
    if k == NK_WHILE { tc_check_defers_walk(n.b, spec_id, named_vid, rfvia); return; }
    if k == NK_FORLOOP { tc_check_defers_walk(g_ast_fors[n.b as i64].body, spec_id, named_vid, rfvia); return; }
    if k == NK_LOOPEXPR || k == NK_EARLYBLOCK { tc_check_defers_walk(n.a, spec_id, named_vid, rfvia); return; }
    if k == NK_CONSTFOR || k == NK_CONSTIF {
        let blk = g_tc_naux[nid as i64];
        if blk != NO_ID { tc_check_defers_walk(blk, spec_id, named_vid, rfvia); }
    }
}

fn tc_check_defers() {
    let nsp = g_tc_specs.len;
    if nsp == 0 { return; }
    var any_defer = false;
    var any_rf = false;
    var rfvia: u32[>..] = [];
    var ri:    i64      = 0;
    while ri < nsp {
        let sp = g_tc_specs[ri];
        if (sp.flags & SPF_HASDEFER) != 0 && (sp.flags & SPF_FAILED) == 0 && sp.body != NO_ID {
            any_defer = true;
        }
        if sp.long_ret_target != NO_ID {
            rfvia.push(ri as u32);
            any_rf = true;
        } else {
            rfvia.push(NO_ID);
        }
        ri += 1;
    }
    if !any_defer { return; }
    var ni: i64 = 0;
    while ni < g_tc_needs.len {
        let nd = g_tc_needs[ni];
        if nd.spec_id < nsp {
            rfvia[nd.spec_id as i64] = nd.spec_id;
            any_rf = true;
        }
        ni += 1;
    }
    // Single-pass reachability from SPF_HASDEFER specs + O(E) reverse BFS (never re-walks ASTs)
    if any_rf {
        var vis:      u8[>..]  = [];
        var rev_head: i32[>..] = [];
        var rev_to:   u32[>..] = [];
        var rev_next: i32[>..] = [];
        var fwd_q:    u32[>..] = [];
        var rev_q:    u32[>..] = [];
        var zi:       i64      = 0;
        while zi < nsp {
            vis.push(0);
            rev_head.push(-1);
            zi += 1;
        }
        var si: i64 = 0;
        while si < nsp {
            let sp = g_tc_specs[si];
            if (sp.flags & SPF_HASDEFER) != 0 && (sp.flags & SPF_FAILED) == 0 && sp.body != NO_ID {
                vis[si] = 1;
                fwd_q.push(si as u32);
            }
            si += 1;
        }
        var fq_i: i64 = 0;
        while fq_i < fwd_q.len {
            let u = fwd_q[fq_i];
            fq_i += 1;
            let sp = g_tc_specs[u as i64];
            if rfvia[u as i64] != NO_ID {
                rev_q.push(u);
                continue;
            }
            if (sp.flags & SPF_FAILED) != 0 || sp.body == NO_ID { continue; }
            let cbase = g_tc_tmp_vis.len;
            tc_defer_collect_callees(sp.body, cbase);
            var ci = cbase;
            while ci < g_tc_tmp_vis.len {
                let ksp = g_tc_tmp_vis[ci];
                if ksp != NO_ID && ksp < nsp && ksp != u {
                    let eidx = rev_to.len as i32;
                    rev_to.push(u);
                    rev_next.push(rev_head[ksp as i64]);
                    rev_head[ksp as i64] = eidx;
                    if vis[ksp as i64] == 0 {
                        vis[ksp as i64] = 1;
                        fwd_q.push(ksp);
                    }
                }
                ci += 1;
            }
            if g_tc_tmp_vis.len > cbase { g_tc_tmp_vis.pop_n(g_tc_tmp_vis.len - cbase); }
        }
        var rq_i: i64 = 0;
        while rq_i < rev_q.len {
            let v = rev_q[rq_i];
            rq_i += 1;
            var e = rev_head[v as i64];
            while e >= 0 {
                let caller = rev_to[e as i64];
                if rfvia[caller as i64] == NO_ID {
                    rfvia[caller as i64] = v;
                    rev_q.push(caller);
                }
                e = rev_next[e as i64];
            }
        }
    }
    var si: i64 = 0;
    while si < nsp {
        let sp = g_tc_specs[si];
        if (sp.flags & SPF_HASDEFER) != 0 && (sp.flags & SPF_FAILED) == 0 && sp.body != NO_ID {
            var named = NO_ID;
            if sp.rets_len == 1 {
                let r0 = g_tc_type_ids[sp.rets_off as i64];
                if tc_class_of(r0) != SC_FIXED {
                    named = tc_named_result_of(si as u32);
                }
            }
            tc_check_defers_walk(sp.body, si as u32, named, rfvia[..]);
        }
        si += 1;
    }
}

fn tc_no_rel_ref_copy(nid: u32, tid: u32, result_idx: u32, bind_nid: u32 = NO_ID, src_has_lval_or_ptr: bool = false) {
    if tc_stopped() || !g_tc_reachable || tid == NO_ID || nid == NO_ID { return; }
    if tc_is_ref_or_slice(tid) || !tc_has_rel_ref(tid, false) { return; }
    if tc_built_where_received(nid, result_idx) { return; }
    if g_ast_nodes[nid as i64].kind == NK_IDENT && nid == g_tc_retval_node && tc_allow_named_result(nid, tid) {
        return;
    }
    var refcall = false;
    let n = g_ast_nodes[nid as i64];
    if n.kind == NK_CALL && nid < g_tc_naux.len {
        var r_off: u32 = 0;
        var r_len: u32 = 0;
        if (g_tc_nflags[nid as i64] & TCNF_HAS_CINFO) != 0 {
            let ci = g_tc_calls[g_tc_naux[nid as i64] as i64];
            if ci.rettypes_len > 0 {
                r_off = ci.rettypes_off;
                r_len = ci.rettypes_len;
            } else if ci.spec_id != NO_ID && ci.spec_id < g_tc_specs.len {
                r_off = g_tc_specs[ci.spec_id as i64].rets_off;
                r_len = g_tc_specs[ci.spec_id as i64].rets_len;
            } else if ci.dispatch_len > 0 {
                let dsp0 = g_tc_spec_ids[ci.dispatch_off as i64];
                if dsp0 != NO_ID && dsp0 < g_tc_specs.len {
                    r_off = g_tc_specs[dsp0 as i64].rets_off;
                    r_len = g_tc_specs[dsp0 as i64].rets_len;
                }
            }
        } else if g_tc_nsym[nid as i64] != NO_ID && g_tc_nsym[nid as i64] < g_tc_specs.len {
            let csp_r = g_tc_specs[g_tc_nsym[nid as i64] as i64];
            r_off = csp_r.rets_off;
            r_len = csp_r.rets_len;
        }
        if result_idx < r_len {
            let rt = g_tc_type_ids[(r_off + result_idx) as i64];
            if rt != NO_ID && g_ast_types[rt as i64].kind == TY_REF && (g_ast_types[rt as i64].flags & TYF_OPTIONAL) == 0 &&
               g_ast_types[rt as i64].storage < 0 {
                refcall = true;
            }
        }
    }
    let is_path = n.kind == NK_IDENT || n.kind == NK_DOT || n.kind == NK_INDEX;
    g_tc_msg.clear();
    g_tc_msg.append("copying a value of type ");
    tc_append_type_str(g_tc_msg, tid);
    g_tc_msg.append(", which contains self-relative references, is not supported; construct it in place");
    if bind_nid != NO_ID && ((is_path && src_has_lval_or_ptr) || refcall) {
        let bn = g_ast_nodes[bind_nid as i64];
        let bvd = g_ast_vardecls[bn.b as i64];
        g_tc_msg.append(", or bind a reference to it with .=: ");
        g_tc_msg.append(if (bn.flags & NF_FLAG1) != 0 { "var " } else { "let " });
        var first_nm = true;
        var bi: u32 = 0;
        while bi < bvd.names_len {
            if bvd.inits_len == 1 || (bi < bvd.inits_len && g_ast_node_ids[(bvd.inits_off + bi) as i64] == nid) {
                if !first_nm { g_tc_msg.append(", "); }
                first_nm = false;
                g_tc_msg.append(ast_str(g_ast_spans[(bvd.names_off + bi) as i64]));
            }
            bi += 1;
        }
        g_tc_msg.append(" .= ");
        var eb: u8[>..] = [];
        tc_expr_str_into(eb, nid);
        g_tc_msg.append(eb[..]);
    } else {
        g_tc_msg.append(", or bind a reference to it");
    }
    tc_error_node(nid, g_tc_msg[..]);
}

fn tc_no_rel_ref_temp_read(base_nid: u32, base_t: u32, member_t: u32) {
    if tc_stopped() || !g_tc_reachable || base_nid == NO_ID || member_t == NO_ID { return; }
    let bk = g_ast_nodes[base_nid as i64].kind;
    if bk == NK_IDENT || bk == NK_DOT || bk == NK_INDEX { return; }
    if !tc_has_rel_ref(member_t, false) || tc_built_where_received(base_nid, 0) { return; }
    g_tc_msg.clear();
    g_tc_msg.append("copying a value of type ");
    tc_append_type_str(g_tc_msg, base_t);
    g_tc_msg.append(", which contains self-relative references, is not supported: its links, read out of this copy, would be measured from the copy; read them where the value is stored");
    tc_error_node(base_nid, g_tc_msg[..]);
}

fn tc_is_branch_construct(nid: u32) -> bool {
    if nid == NO_ID || nid >= g_ast_nodes.len { return false; }
    let k = g_ast_nodes[nid as i64].kind;
    return k == NK_IFEXPR || k == NK_MATCHEXPR || k == NK_BLOCK || k == NK_EARLYBLOCK || k == NK_LOOPEXPR;
}

fn tc_viewed_whole(arg_nid: u32, v: TcVal, pt: u32) -> bool {
    if pt == NO_ID || g_ast_types[pt as i64].kind != TY_SLICE { return false; }
    if (v.flags & VALF_EMPTYARR) != 0 { return true; }
    if !tc_is_branch_construct(arg_nid) { return false; }
    return (v.type_id != NO_ID && g_ast_types[v.type_id as i64].kind == TY_ARRAY) ||
           (v.flags & VALF_JOIN_SLICE) != 0;
}

fn tc_no_array_join(v: TcVal) {
    if tc_stopped() { return; }
    if (v.flags & VALF_JOIN_SLICE) != 0 && (v.flags & VALF_JOIN_HAS_SLICE) == 0 {
        let ja = if v.join_a != NO_ID && g_ast_types[v.join_a as i64].kind == TY_REF { g_ast_types[v.join_a as i64].sub } else { v.join_a };
        let jb = if v.join_b != NO_ID && g_ast_types[v.join_b as i64].kind == TY_REF { g_ast_types[v.join_b as i64].sub } else { v.join_b };
        g_tc_msg.clear();
        g_tc_msg.append("branches have mismatched types: ");
        tc_append_type_str(g_tc_msg, ja);
        g_tc_msg.append(" vs ");
        tc_append_type_str(g_tc_msg, jb);
        tc_error_node(v.join_at, g_tc_msg[..]);
    }
}

fn tc_note_writable_ref_node(arg_nid: u32, at_nid: u32) {
    if arg_nid == NO_ID || g_ast_nodes[arg_nid as i64].kind != NK_IDENT { return; }
    let bvid = g_tc_nsym[arg_nid as i64];
    if bvid == NO_ID || bvid >= g_tc_vars.len { return; }
    if g_tc_vars[bvid as i64].ref_write == NO_ID {
        g_tc_vars[bvid as i64].ref_write = at_nid;
    }
    let vd = g_tc_vars[bvid as i64];
    if vd.nonneg_use != NO_ID {
        let un = g_ast_nodes[vd.nonneg_use as i64];
        g_tc_msg.clear();
        g_tc_msg.append(ast_str(vd.name));
        g_tc_msg.append(" is bound to a writable reference here, through which it may become negative, while the comparison with a u64 at ");
        tc_append_where(g_tc_msg, un.fileidx, un.line);
        g_tc_msg.append(" relies on its value being non-negative (§4.4, §6.1); convert the signed side with `as` there");
        tc_error_node(at_nid, g_tc_msg[..]);
        return;
    }
    if vd.mark_use != NO_ID {
        let un = g_ast_nodes[vd.mark_use as i64];
        g_tc_msg.clear();
        g_tc_msg.append(ast_str(vd.name));
        g_tc_msg.append(" is bound to a writable reference here, through which it may change, while the resize at ");
        tc_append_where(g_tc_msg, un.fileidx, un.line);
        g_tc_msg.append(" relies on it still holding the length it was bound to (§4.4, §5.2); bind the reference to a copy of it, or make ");
        g_tc_msg.append(ast_str(vd.name));
        g_tc_msg.append(" a var");
        tc_error_node(at_nid, g_tc_msg[..]);
        return;
    }
    if vd.const_use != NO_ID {
        let un = g_ast_nodes[vd.const_use as i64];
        g_tc_msg.clear();
        g_tc_msg.append(ast_str(vd.name));
        g_tc_msg.append(" is bound to a writable reference here, through which it may change, while the ");
        g_tc_msg.append(if vd.const_what.len > 0 { ast_str(vd.const_what) } else { "array size" });
        g_tc_msg.append(" at ");
        tc_append_where(g_tc_msg, un.fileidx, un.line);
        g_tc_msg.append(" relies on it keeping its initializer's value, as a named constant (§4.4, §11.1); bind the reference to a copy of it, or declare ");
        g_tc_msg.append(ast_str(vd.name));
        g_tc_msg.append(" const");
        tc_error_node(at_nid, g_tc_msg[..]);
        return;
    }
    if vd.extent_use != NO_ID && !tc_type_fixes_extent(bvid, (vd.flags2 & VF2_EXTENT_CAP) != 0) {
        let un = g_ast_nodes[vd.extent_use as i64];
        let ewhat = if (vd.flags2 & VF2_EXTENT_CAP) != 0 { "capacity" } else { "length" };
        g_tc_msg.clear();
        g_tc_msg.append(ast_str(vd.name));
        g_tc_msg.append(" is bound to a writable reference here, through which its ");
        g_tc_msg.append(ewhat);
        g_tc_msg.append(" may change, while the ");
        g_tc_msg.append(if vd.extent_what.len > 0 { ast_str(vd.extent_what) } else { "array size" });
        g_tc_msg.append(" at ");
        tc_append_where(g_tc_msg, un.fileidx, un.line);
        g_tc_msg.append(" relies on it keeping its initializer's (§3.3, §4.4, §11.1); bind the reference to a copy of it, or give ");
        g_tc_msg.append(ast_str(vd.name));
        g_tc_msg.append(" a type that fixes its ");
        g_tc_msg.append(ewhat);
        tc_error_node(at_nid, g_tc_msg[..]);
        return;
    }
}

recursive fn tc_fields_in_frame(dot_nid: u32) -> bool {
    if dot_nid == NO_ID { return false; }
    let dn = g_ast_nodes[dot_nid as i64];
    var ot = if dn.a != NO_ID && dn.a < g_tc_nty.len { g_tc_nty[dn.a as i64] } else { NO_ID };
    if ot == NO_ID { return false; }
    let pointee = g_ast_types[ot as i64].kind == TY_REF;
    if pointee { ot = g_ast_types[ot as i64].sub; }
    if ot == NO_ID || g_ast_types[ot as i64].kind != TY_STRUCT { return false; }
    if g_ast_structs[g_ast_types[ot as i64].sub as i64].is_root { return true; }
    let si = tc_get_struct_inst(ot);
    if si == NO_ID || !g_tc_sinsts[si as i64].frameobj { return false; }
    let obj_is_dot = dn.a != NO_ID && g_ast_nodes[dn.a as i64].kind == NK_DOT;
    return pointee || !obj_is_dot || tc_fields_in_frame(dn.a);
}

recursive fn tc_referenceable(nid: u32, tid: u32) -> bool {
    if tid == NO_ID || tc_class_of(tid) != SC_RESIZABLE { return true; }
    if nid == NO_ID { return true; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_IDENT { return true; }
    if k == NK_DOT { return tc_fields_in_frame(nid); }
    if k == NK_BLOCK { return tc_referenceable(n.c, tid); }
    if k == NK_IFEXPR { return tc_referenceable(n.b, tid) && tc_referenceable(n.c, tid); }
    if k == NK_MATCHEXPR || k == NK_EARLYBLOCK || k == NK_LOOPEXPR { return true; }
    return false;
}

// ============================================================================
// Redundant `as` Cast Analysis (§6.3, `src/typecheck_exprs.h:2479-2759`)
// ============================================================================

fn tc_same_index(a: u32, b: u32) -> bool {
    let ta = g_ast_types[a as i64];
    let tb = g_ast_types[b as i64];
    let aix = (ta.flags & TYF_HAS_IX) != 0;
    let bix = (tb.flags & TYF_HAS_IX) != 0;
    if !aix || !bix { return !aix && !bix; }
    return tc_resolve_pool_var(a) == tc_resolve_pool_var(b) &&
           ((ta.flags & TYF_IX_UPTO) != 0) == ((tb.flags & TYF_IX_UPTO) != 0);
}

fn tc_same_num(a: u32, b: u32) -> bool {
    if a == NO_ID || b == NO_ID { return false; }
    let ta = g_ast_types[a as i64];
    let tb = g_ast_types[b as i64];
    if ta.kind != tb.kind { return false; }
    if ta.kind == TY_INT { return ta.storage == tb.storage && tc_same_index(a, b); }
    return ta.kind == TY_FLT && ta.storage == tb.storage;
}

fn tc_converts(v: TcVal, t_id: u32) -> bool {
    if v.type_id == NO_ID || t_id == NO_ID { return false; }
    let vt_id = tc_load_type(v.type_id);
    let vt = g_ast_types[vt_id as i64];
    let t = g_ast_types[t_id as i64];
    if t.kind == TY_INT {
        if vt.kind != TY_INT { return false; }
        if (t.flags & TYF_HAS_IX) != 0 {
            if (vt.flags & TYF_HAS_IX) == 0 { return false; }
            return tc_resolve_pool_var(vt_id) == tc_resolve_pool_var(t_id) &&
                   ((t.flags & TYF_IX_UPTO) != 0 || (vt.flags & TYF_IX_UPTO) == 0) &&
                   tc_implicit_int(vt.storage, t.storage);
        }
        if vt.storage == t.storage { return true; }
        if v.ck == CK_INT || ((v.flags & VALF_LITINT) != 0 && t.storage != IS_VARINT) {
            if (v.flags & VALF_LITINT) != 0 {
                return tc_fits_int_storage(v.litlo, (v.flags & VALF_UNS) != 0, t.storage) &&
                       tc_fits_int_storage(v.lithi, (v.flags & VALF_UNS) != 0, t.storage);
            }
            return tc_fits_int_storage(v.ival, (v.flags & VALF_UNS) != 0, t.storage);
        }
        if t.storage == IS_VARINT { return vt.storage != IS_U64; }
        return tc_implicit_int(vt.storage, t.storage);
    }
    if t.kind != TY_FLT { return false; }
    if vt.kind == TY_INT { return true; }
    if vt.kind != TY_FLT { return false; }
    if vt.storage == t.storage { return true; }
    let is_lit_flt = (v.flags & VALF_LITFLOAT) != 0 || v.ck == CK_FLT;
    return if t.storage == FS_F32 { is_lit_flt } else { vt.storage == FS_F32 };
}

fn tc_same_num_val(a: TcVal, b: TcVal) -> bool {
    if a.type_id == NO_ID || b.type_id == NO_ID { return false; }
    if !tc_same_num(tc_load_type(a.type_id), tc_load_type(b.type_id)) { return false; }
    let mask = VALF_LITFLOAT | VALF_LITINT | VALF_FLEXINT | VALF_UNSIZED | VALF_NOTCONST;
    if a.ck != b.ck || (a.flags & mask) != (b.flags & mask) { return false; }
    if (a.flags & VALF_NOTCONST) != 0 && a.litlo != b.litlo { return false; }
    if a.ck == CK_INT && (a.ival != b.ival || (a.flags & VALF_UNS) != (b.flags & VALF_UNS)) { return false; }
    if a.ck == CK_FLT && a.fval != b.fval { return false; }
    return (a.flags & VALF_LITINT) == 0 || (a.litlo == b.litlo && a.lithi == b.lithi);
}

fn tc_same_reach(a: TcCastAlt, at_ty: u32, typed: bool) -> bool {
    let cv = a.operand;
    let st = tc_load_type(cv.type_id);
    let tt = a.totype;
    if ((cv.flags & VALF_LITFLOAT) != 0 && cv.ck == CK_NONE) || (cv.flags & VALF_LITINT) != 0 {
        return tc_same_num(st, tt) && tc_same_num(tt, at_ty);
    }
    let ch = g_ast_nodes[a.cast_id as i64].a;
    if typed && tc_is_branch_construct(ch) && !tc_same_num(st, at_ty) { return false; }
    let rounds = if g_ast_types[st as i64].kind == TY_INT {
        g_ast_types[tt as i64].kind == TY_FLT
    } else {
        !tc_same_num(st, tt)
    };
    return !rounds || tc_same_num(tt, at_ty);
}

fn tc_reaches(a: TcCastAlt, at_ty: u32, typed: bool) -> bool {
    if a.pending {
        return a.settle == NO_ID || tc_same_num(at_ty, a.settle);
    }
    return tc_same_reach(a, at_ty, typed);
}

fn tc_append_type_into_warn(out: u8[>..]&, tid: u32) {
    g_tc_msg2.clear();
    tc_append_type_str(g_tc_msg2, tid);
    out.append(g_tc_msg2[..]);
}

fn tc_append_an_type(out: u8[>..]&, tid: u32) {
    g_tc_msg2.clear();
    tc_append_type_str(g_tc_msg2, tid);
    if g_tc_msg2.len > 0 && (g_tc_msg2[0] == 'i' || g_tc_msg2[0] == 'f') {
        out.append("an ");
    } else {
        out.append("a ");
    }
    out.append(g_tc_msg2[..]);
}

fn tc_append_const_str(out: u8[>..]&, v: TcVal) {
    if (v.flags & VALF_UNS) != 0 {
        sh_append_u64(out, v.ival as! u64);
    } else {
        sh_append_i64(out, v.ival);
    }
}

fn tc_cast_verdict(a: TcCastAlt, redundant: bool, reach: u32, bycast: bool, dep_cast: u32) {
    if g_tc_quiet || tc_stopped() || a.cast_id == NO_ID { return; }
    let cn = g_ast_nodes[a.cast_id as i64];
    let cfidx, cln, ccol, celn, cecol = tc_node_loc(a.cast_id);
    var w = TcPendingWarn {
        fileidx:   cfidx,
        line:      cln,
        col:       ccol,
        end_line:  celn,
        end_col:   cecol,
        cast_fidx: cn.fileidx,
        cast_line: cn.line,
        cast_col:  cn.col,
        redundant: redundant,
    };
    if redundant {
        let cv = a.operand;
        let st = tc_load_type(cv.type_id);
        let tt = a.totype;
        let ch = cn.a;
        let literal = cv.ck != CK_NONE || (cv.flags & (VALF_LITINT | VALF_LITFLOAT)) != 0;
        g_tc_warn_buf.clear();
        g_tc_warn_buf.append("redundant `as");
        g_tc_warn_buf.append(if (cn.flags & NF_FLAG0) != 0 { "! " } else { " " });
        tc_append_type_into_warn(g_tc_warn_buf, tt);
        g_tc_warn_buf.append("`: ");
        if !literal && tc_same_num(st, tt) {
            tc_expr_str_into(g_tc_warn_buf, ch);
            g_tc_warn_buf.append(" is already ");
            tc_append_type_into_warn(g_tc_warn_buf, tt);
        } else if bycast {
            g_tc_warn_buf.append("the cast to ");
            tc_append_type_into_warn(g_tc_warn_buf, reach);
            g_tc_warn_buf.append(" around it converts ");
            tc_expr_str_into(g_tc_warn_buf, ch);
            g_tc_warn_buf.append(" as well");
        } else if !literal && tc_same_num(st, reach) {
            tc_expr_str_into(g_tc_warn_buf, ch);
            g_tc_warn_buf.append(" is already ");
            tc_append_type_into_warn(g_tc_warn_buf, reach);
            g_tc_warn_buf.append(" here");
        } else if cv.ck == CK_INT && reach != NO_ID && g_ast_types[reach as i64].kind == TY_INT {
            if cv.const_from != NO_ID {
                tc_expr_str_into(g_tc_warn_buf, ch);
                g_tc_warn_buf.append(" is ");
                tc_append_const_str(g_tc_warn_buf, cv);
                g_tc_warn_buf.append(", which");
            } else {
                tc_append_const_str(g_tc_warn_buf, cv);
            }
            g_tc_warn_buf.append(" fits ");
            tc_append_type_into_warn(g_tc_warn_buf, reach);
            g_tc_warn_buf.append(" here");
        } else if cv.ck != CK_NONE || (cv.flags & VALF_LITFLOAT) != 0 {
            tc_expr_str_into(g_tc_warn_buf, ch);
            g_tc_warn_buf.append(" is ");
            tc_append_an_type(g_tc_warn_buf, reach);
            g_tc_warn_buf.append(" here");
        } else if (cv.flags & VALF_LITINT) != 0 {
            g_tc_warn_buf.append("its constants ");
            sh_append_i64(g_tc_warn_buf, cv.litlo);
            g_tc_warn_buf.append(" to ");
            sh_append_i64(g_tc_warn_buf, cv.lithi);
            g_tc_warn_buf.append(" fit ");
            tc_append_type_into_warn(g_tc_warn_buf, reach);
            g_tc_warn_buf.append(" here");
        } else {
            tc_append_an_type(g_tc_warn_buf, st);
            g_tc_warn_buf.append(" converts to ");
            tc_append_type_into_warn(g_tc_warn_buf, reach);
            g_tc_warn_buf.append(" implicitly here");
        }
        w.msg = ast_text_add(g_tc_warn_buf[..]);
        if celn > 0 && cln > 0 {
            let op_fidx, op_ln, op_col, op_eln, op_ecol = tc_node_loc(ch);
            if op_fidx == cfidx && op_ln == cln && op_col == ccol && op_eln > 0 &&
               (op_eln < celn || (op_eln == celn && op_ecol < cecol)) {
                w.fix_line = op_eln;
                w.fix_col = op_ecol;
            }
        }
        if dep_cast != NO_ID {
            let dn = g_ast_nodes[dep_cast as i64];
            w.dep_fidx = dn.fileidx;
            w.dep_line = dn.line;
            w.dep_col = dn.col;
        }
    }
    if tc_warnings_held() {
        g_tc_pending_warns.push(w);
    } else {
        g_tc_cast_verdicts.push(w);
    }
}

fn tc_note_cast(nid: u32, totype: u32, raw: TcVal, cv: TcVal, v: TcVal) {
    let removable = !tc_in_generic_code() && tc_converts(cv, totype);
    let ch = g_ast_nodes[nid as i64].a;
    let cidx = tc_cast_alt_find(ch);
    if cidx >= 0 {
        let a = g_tc_cast_alts[cidx];
        let same = if a.pending {
            a.settle == NO_ID || g_ast_types[a.settle as i64].storage != FS_F32
        } else {
            tc_same_reach(a, totype, false)
        };
        let rch = if a.reach != NO_ID { a.reach } else { totype };
        tc_cast_verdict(a, same, rch, !a.pending, if removable { nid } else { NO_ID });
    }
    if !removable { return; }
    tc_cast_alt_put(TcCastAlt {
        node_id: nid,
        cast_id: nid,
        totype:  totype,
        operand: cv,
        raw:     raw,
        alt:     cv,
        typed:   !tc_same_num_val(cv, v),
    });
}

fn tc_follow_cast(nid: u32, a: TcCastAlt, tv: TcVal, v: TcVal, at_ty: u32) {
    if tv.type_id == NO_ID {
        tc_cast_verdict(a, false, NO_ID, false, NO_ID);
        return;
    }
    var next = a;
    next.node_id = nid;
    next.alt = tv;
    next.pending = true;
    next.typed = true;
    if (tv.flags & VALF_LITFLOAT) != 0 && (v.flags & VALF_LITFLOAT) == 0 &&
       g_ast_types[v.type_id as i64].kind == TY_FLT {
        let cv = a.operand;
        let settle = if a.pending { a.settle }
                     else if (cv.flags & VALF_LITFLOAT) != 0 && cv.ck == CK_NONE { tc_load_type(cv.type_id) }
                     else { a.totype };
        if settle == NO_ID || !tc_same_num(settle, tc_load_type(v.type_id)) || !tc_reaches(a, settle, false) {
            tc_cast_verdict(a, false, NO_ID, false, NO_ID);
            return;
        }
        next.settle = settle;
        if next.reach == NO_ID { next.reach = settle; }
    } else {
        if !tc_reaches(a, at_ty, false) {
            tc_cast_verdict(a, false, NO_ID, false, NO_ID);
            return;
        }
        if tc_same_num_val(tv, v) {
            let rch = if a.reach != NO_ID { a.reach } else { at_ty };
            tc_cast_verdict(a, true, rch, false, NO_ID);
            return;
        }
        if !tc_same_num(tc_load_type(tv.type_id), tc_load_type(v.type_id)) ||
           (tv.flags & (VALF_LITFLOAT | VALF_LITINT | VALF_FLEXINT)) != 0 ||
           (v.flags & (VALF_LITFLOAT | VALF_LITINT | VALF_FLEXINT)) != 0 {
            tc_cast_verdict(a, false, NO_ID, false, NO_ID);
            return;
        }
        next.settle = NO_ID;
        if next.reach == NO_ID { next.reach = at_ty; }
    }
    tc_cast_alt_put(next);
}

fn tc_judge_cast_at(nid: u32, dt_in: u32, v: TcVal) {
    if g_tc_cast_alts.len == 0 || nid == NO_ID { return; }
    let idx = tc_cast_alt_find(nid);
    if idx < 0 { return; }
    let a = g_tc_cast_alts[idx];
    let tv = a.alt;
    var dt = dt_in;
    if dt != NO_ID && g_ast_types[dt as i64].kind == TY_VOID { dt = NO_ID; }
    var same = false;
    if tc_builtin_fb_has(nid) {
        same = false;
    } else if dt == NO_ID {
        dt = tc_load_type(v.type_id);
        same = tc_same_num_val(tv, v);
    } else {
        let dk = g_ast_types[dt as i64].kind;
        same = (dk == TY_INT || dk == TY_FLT) && tc_converts(tv, dt) && tc_reaches(a, dt, true);
    }
    let rch = if a.reach != NO_ID { a.reach } else { dt };
    tc_cast_verdict(a, same, rch, false, NO_ID);
}

struct TcCastTally {
    fidx:   i32  = 0,
    line:   u32  = 0,
    col:    u32  = 0,
    first:  i32  = -1,
    needed: bool = false,
    state:  u8   = 0,
}

struct TcCastDepEdge {
    from_t: i32 = 0,
    to_t:   i32 = 0,
}

recursive fn tc_cast_tally_warn(ti: i64, tallies: TcCastTally[>..]&, deps: const TcCastDepEdge[:]) -> bool {
    if ti < 0 || ti >= tallies.len { return false; }
    if tallies[ti].state == 1 { return false; }
    if tallies[ti].state == 2 { return true; }
    if tallies[ti].state == 3 { return false; }
    tallies[ti].state = 3;
    var w = !tallies[ti].needed && tallies[ti].first >= 0;
    if w {
        var di: i64 = 0;
        while di < deps.len {
            if deps[di].from_t == ti {
                if tc_cast_tally_warn(deps[di].to_t, tallies, deps) {
                    w = false;
                    break;
                }
            }
            di += 1;
        }
    }
    tallies[ti].state = if w { 2 } else { 1 };
    return w;
}

fn tc_report_redundant_casts() {
    tc_flush_warnings();
    if g_tc_cast_verdicts.len == 0 { return; }
    var tallies: TcCastTally[>..]   = [];
    var deps:    TcCastDepEdge[>..] = [];
    var vi:      i64                = 0;
    while vi < g_tc_cast_verdicts.len {
        let w = g_tc_cast_verdicts[vi];
        var ti: i64 = -1;
        var k:  i64 = 0;
        while k < tallies.len {
            if tallies[k].fidx == w.cast_fidx && tallies[k].line == w.cast_line && tallies[k].col == w.cast_col {
                ti = k;
                break;
            }
            k += 1;
        }
        if ti < 0 {
            ti = tallies.len;
            tallies.push(TcCastTally { fidx: w.cast_fidx, line: w.cast_line, col: w.cast_col });
        }
        if !w.redundant {
            tallies[ti].needed = true;
        } else {
            if tallies[ti].first < 0 { tallies[ti].first = vi as i32; }
            if w.dep_fidx >= 0 {
                var dti: i64 = -1;
                var dk:  i64 = 0;
                while dk < tallies.len {
                    if tallies[dk].fidx == w.dep_fidx && tallies[dk].line == w.dep_line && tallies[dk].col == w.dep_col {
                        dti = dk;
                        break;
                    }
                    dk += 1;
                }
                if dti < 0 {
                    dti = tallies.len;
                    tallies.push(TcCastTally { fidx: w.dep_fidx, line: w.dep_line, col: w.dep_col });
                }
                deps.push(TcCastDepEdge { from_t: ti as i32, to_t: dti as i32 });
            }
        }
        vi += 1;
    }
    var out: i32[>..] = [];
    var ti2: i64      = 0;
    while ti2 < tallies.len {
        if tc_cast_tally_warn(ti2, tallies, deps[..]) {
            out.push(tallies[ti2].first);
        }
        ti2 += 1;
    }
    var si: i64 = 1;
    while si < out.len {
        let idx_v = out[si];
        let wv = g_tc_cast_verdicts[idx_v];
        var sj = si - 1;
        while sj >= 0 {
            let p_idx = out[sj];
            let wp = g_tc_cast_verdicts[p_idx];
            let after = (wp.cast_fidx > wv.cast_fidx) ||
                        (wp.cast_fidx == wv.cast_fidx && wp.cast_line > wv.cast_line) ||
                        (wp.cast_fidx == wv.cast_fidx && wp.cast_line == wv.cast_line && p_idx > idx_v);
            if !after { break; }
            out[sj + 1] = p_idx;
            sj -= 1;
        }
        out[sj + 1] = idx_v;
        si += 1;
    }
    var oi: i64 = 0;
    while oi < out.len {
        let w = g_tc_cast_verdicts[out[oi]];
        let prev_diags = g_ast_diags.len;
        tc_emit_warn_dedup_span(w.fileidx, w.line, w.col, w.end_line, w.end_col, ast_str(w.msg));
        if g_ast_diags.len > prev_diags && w.fix_line > 0 && w.end_line > 0 {
            ast_attach_last_diag_fix("Remove redundant cast", w.fileidx, w.fix_line, w.fix_col,
                                     w.end_line, w.end_col, "");
        }
        oi += 1;
    }
}

recursive fn tc_retype_branch(nid: u32, tid: u32) {
    if nid == NO_ID { return; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_NULLLIT {
        tc_set_node_ty(nid, tid);
        return;
    }
    let cur = tc_get_node_ty(nid);
    if nid < g_tc_nflags.len && (g_tc_nflags[nid as i64] & TCNF_TOFLOAT) != 0 &&
       g_ast_types[tid as i64].kind == TY_FLT {
        tc_mark_tofloat(nid, NO_ID, tid);
        tc_set_node_ty(nid, tid);
        return;
    }
    if k == NK_BLOCK || k == NK_EARLYBLOCK || k == NK_IFEXPR || k == NK_MATCHEXPR || k == NK_LOOPEXPR {
        if cur != NO_ID && (g_ast_types[cur as i64].kind != TY_VOID ||
                            (k == NK_BLOCK && n.c != NO_ID) || k == NK_IFEXPR || k == NK_MATCHEXPR) {
            tc_set_node_ty(nid, tid);
            tc_retype_branches(nid, tid);
        }
        return;
    }
    if cur == NO_ID || g_ast_types[cur as i64].kind == TY_VOID { return; }
    let nt = tc_load_type(cur);
    let ntt = g_ast_types[nt as i64];
    let tt = g_ast_types[tid as i64];
    if k == NK_ARRAYLIT && (tt.kind == TY_ARRAY || tt.kind == TY_SLICE) && tt.sub != NO_ID {
        let arr_dst = if tt.kind == TY_ARRAY {
            tid
        } else if ntt.kind == TY_ARRAY {
            tc_array_of(tt.sub, ntt.akind, ntt.size_expr, ntt.fileidx, ntt.line, ntt.col)
        } else {
            tid
        };
        tc_set_node_ty(nid, arr_dst);
        if (n.flags & NF_FLAG0) != 0 {
            tc_retype_branch(n.a, tt.sub);
        } else if (n.flags & NF_FLAG1) == 0 {
            var ei: u32 = 0;
            while ei < n.b {
                tc_retype_branch(g_ast_node_ids[(n.a + ei) as i64], tt.sub);
                ei += 1;
            }
        }
        return;
    }
    if tc_type_eq(nt, tid) { return; }
    let is_fl = nid < g_tc_nflags.len && (g_tc_nflags[nid as i64] & TCNF_FLEXINT) != 0;
    if ntt.kind == TY_INT && tt.kind == TY_FLT {
        tc_mark_tofloat(nid, nt, tid);
        tc_set_node_ty(nid, tid);
    } else if tt.kind == TY_INT && ((k == NK_BINARY || k == NK_UNARY) && is_fl) {
        tc_retype_flex_int(nid, tid);
    } else if ntt.kind == TY_FLT && tt.kind == TY_FLT && tt.storage == FS_F32 {
        tc_retype_flex(nid, tid);
    } else if ntt.kind == TY_INT && tt.kind == TY_INT && !tc_implicit_int(ntt.storage, tt.storage) {
        tc_set_node_ty(nid, tid);
        if k == NK_UNARY && n.op == TK_MINUS && n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_INTLIT {
            tc_set_node_ty(n.a, tid);
        }
    } else if tc_is_untyped_empty_array(nt) {
        tc_set_node_ty(nid, tid);
    }
}

recursive fn tc_retype_flex(nid: u32, tid: u32) {
    if nid == NO_ID { return; }
    let n = g_ast_nodes[nid as i64];
    let is_lf = nid < g_tc_nflags.len && (g_tc_nflags[nid as i64] & TCNF_LITFLOAT) != 0;
    let is_tf = nid < g_tc_nflags.len && (g_tc_nflags[nid as i64] & TCNF_TOFLOAT) != 0;
    tc_set_node_ty(nid, tid);
    if n.kind == NK_BINARY && is_lf {
        tc_retype_flex(n.a, tid);
        tc_retype_flex(n.b, tid);
    } else if n.kind == NK_UNARY && is_lf {
        tc_retype_flex(n.a, tid);
    } else if is_tf {
        tc_mark_tofloat(nid, NO_ID, tid);
    } else {
        tc_retype_branches(nid, tid);
    }
}

recursive fn tc_retype_breaks(nid: u32, target: u32, tid: u32) {
    if nid == NO_ID || nid >= g_ast_nodes.len { return; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_FNDECL || k == NK_FUNVAL || k == NK_DEFER { return; }
    if k == NK_BREAK {
        if nid < g_tc_nsym.len && g_tc_nsym[nid as i64] == target && n.a != NO_ID {
            tc_retype_branch(n.a, tid);
        }
        return;
    }
    if k == NK_BLOCK {
        var i: u32 = 0;
        while i < n.b {
            tc_retype_breaks(g_ast_node_ids[(n.a + i) as i64], target, tid);
            i += 1;
        }
        tc_retype_breaks(n.c, target, tid);
        return;
    }
    if k == NK_IFEXPR || k == NK_SLICEEXPR {
        tc_retype_breaks(n.a, target, tid);
        tc_retype_breaks(n.b, target, tid);
        tc_retype_breaks(n.c, target, tid);
        return;
    }
    if k == NK_MATCHEXPR {
        tc_retype_breaks(n.a, target, tid);
        var i: u32 = 0;
        while i < n.c {
            tc_retype_breaks(g_ast_arms[(n.b + i) as i64].body, target, tid);
            i += 1;
        }
        return;
    }
    if k == NK_WHILE || k == NK_BINARY || k == NK_ASSIGN || k == NK_INDEX || k == NK_RANGEEXPR {
        tc_retype_breaks(n.a, target, tid);
        tc_retype_breaks(n.b, target, tid);
        return;
    }
    if k == NK_EARLYBLOCK || k == NK_LOOPEXPR || k == NK_UNARY || k == NK_ASCAST || k == NK_DOT || k == NK_INCDEC {
        tc_retype_breaks(n.a, target, tid);
        return;
    }
    if k == NK_FORLOOP {
        let fd = g_ast_fors[n.b as i64];
        tc_retype_breaks(fd.iter, target, tid);
        tc_retype_breaks(fd.body, target, tid);
        return;
    }
    if k == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        var i: u32 = 0;
        while i < vd.inits_len {
            tc_retype_breaks(g_ast_node_ids[(vd.inits_off + i) as i64], target, tid);
            i += 1;
        }
        return;
    }
    if k == NK_CALL {
        let cd = g_ast_calls[n.b as i64];
        tc_retype_breaks(n.a, target, tid);
        var i: u32 = 0;
        while i < cd.args_len {
            tc_retype_breaks(g_ast_node_ids[(cd.args_off + i) as i64], target, tid);
            i += 1;
        }
        if nid < g_tc_nflags.len && (g_tc_nflags[nid as i64] & TCNF_HAS_CINFO) != 0 {
            tc_retype_breaks(g_tc_calls[g_tc_naux[nid as i64] as i64].fv_body, target, tid);
        }
        return;
    }
    if k == NK_STRUCTLIT {
        let sd = g_ast_slits[n.b as i64];
        var i: u32 = 0;
        while i < sd.inits_len {
            tc_retype_breaks(g_ast_inits[(sd.inits_off + i) as i64].val, target, tid);
            i += 1;
        }
        return;
    }
    if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG0) != 0 {
            tc_retype_breaks(n.a, target, tid);
            tc_retype_breaks(n.b, target, tid);
        } else if (n.flags & NF_FLAG1) == 0 {
            var i: u32 = 0;
            while i < n.b {
                tc_retype_breaks(g_ast_node_ids[(n.a + i) as i64], target, tid);
                i += 1;
            }
        }
        return;
    }
    if k == NK_RETURN {
        var i: u32 = 0;
        while i < n.b {
            tc_retype_breaks(g_ast_node_ids[(n.a + i) as i64], target, tid);
            i += 1;
        }
        return;
    }
}

recursive fn tc_retype_branches(nid: u32, tid: u32) {
    if nid == NO_ID { return; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_BLOCK {
        if n.c != NO_ID {
            let bt = tc_get_node_ty(nid);
            let ck = g_ast_nodes[n.c as i64].kind;
            if bt != NO_ID && (g_ast_types[bt as i64].kind != TY_VOID ||
                               ck == NK_NULLLIT || ck == NK_ARRAYLIT || ck == NK_IFEXPR || ck == NK_BLOCK || ck == NK_MATCHEXPR) {
                tc_set_node_ty(nid, tid);
                tc_retype_branch(n.c, tid);
            }
        }
    } else if k == NK_EARLYBLOCK {
        if n.a != NO_ID {
            tc_retype_branches(n.a, tid);
            tc_retype_breaks(n.a, nid, tid);
        }
    } else if k == NK_LOOPEXPR {
        if n.a != NO_ID {
            tc_retype_breaks(n.a, nid, tid);
        }
    } else if k == NK_IFEXPR {
        if n.b != NO_ID { tc_retype_branch(n.b, tid); }
        if n.c != NO_ID { tc_retype_branch(n.c, tid); }
    } else if k == NK_ARRAYLIT {
        tc_retype_branch(nid, tid);
    } else if k == NK_MATCHEXPR {
        var i: u32 = 0;
        while i < n.c {
            tc_retype_branch(g_ast_arms[(n.b + i) as i64].body, tid);
            i += 1;
        }
    }
}

recursive fn tc_retype_flex_int(nid: u32, tid: u32) {
    if nid == NO_ID { return; }
    tc_set_node_ty(nid, tid);
    let n = g_ast_nodes[nid as i64];
    let is_fl = nid < g_tc_nflags.len && (g_tc_nflags[nid as i64] & TCNF_FLEXINT) != 0;
    if n.kind == NK_BINARY && is_fl {
        tc_retype_flex_int(n.a, tid);
        if n.op != TK_SHL && n.op != TK_SHR {
            tc_retype_flex_int(n.b, tid);
        }
    } else if n.kind == NK_UNARY && is_fl {
        tc_retype_flex_int(n.a, tid);
    } else {
        tc_retype_branches(nid, tid);
    }
}

fn tc_adapt_val(nid: u32, v: TcVal, dst_id: u32, append_literal: bool = false, constslot: bool = false) -> TcVal {
    if dst_id == NO_ID || tc_stopped() { return v; }
    if !g_tc_in_call_adapt && g_tc_cast_alts.len > 0 && nid != NO_ID {
        tc_judge_cast_at(nid, dst_id, v);
        tc_cast_alt_forget(nid);
    }
    let allow_ro_adapt = !constslot && (g_tc_in_call_adapt || g_tc_in_return);
    let fits_adapt = if allow_ro_adapt {
        let ok_fp, _ = tc_fits_param(v, dst_id);
        ok_fp
    } else {
        tc_fits_at(v, dst_id)
    };
    if fits_adapt {
        if (v.flags & VALF_UNSIZED) != 0 && v.unsized_param != NO_ID &&
           g_ast_types[dst_id as i64].kind == TY_INT {
            let uvd = g_tc_vars[v.unsized_param as i64];
            if uvd.owner_spec != NO_ID && uvd.owner_spec < g_tc_specs.len {
                let usp = g_tc_specs[uvd.owner_spec as i64];
                var upi: u32 = 0;
                while upi < usp.params_len {
                    if g_tc_var_ids[(usp.params_off + upi) as i64] == v.unsized_param {
                        g_tc_lit_adapts.push(TcLitAdapt {
                            spec_id: uvd.owner_spec,
                            param:   upi,
                            type_id: dst_id,
                            line:    if nid != NO_ID { g_ast_nodes[nid as i64].line } else { 0 },
                        });
                        break;
                    }
                    upi += 1;
                }
            }
        }
        if !g_tc_defer_icopy {
            tc_require_copyable(v, nid, dst_id);
            if tc_stopped() { return v; }
        }
        if g_ast_types[dst_id as i64].kind == TY_REF &&
           v.type_id != NO_ID && g_ast_types[v.type_id as i64].kind != TY_REF &&
           !tc_referenceable(nid, v.type_id) {
            tc_error_node(nid, "cannot reference a resizable value nested in a variable-size prefix or an ADT payload; reference the owning variable instead");
            return v;
        }
        if nid != NO_ID && g_ast_nodes[nid as i64].kind == NK_ARRAYLIT &&
           g_ast_types[dst_id as i64].kind == TY_SLICE &&
           tc_class_of(g_ast_types[dst_id as i64].sub) != SC_FIXED && !append_literal {
            g_tc_msg.clear();
            g_tc_msg.append("an array literal of variable-size elements is a ");
            tc_append_type_str(g_tc_msg, g_ast_types[dst_id as i64].sub);
            g_tc_msg.append("[], built only in a construction context (§4.2), never as a temporary for a slice or reference to view; bind it to a variable first");
            tc_error_node(nid, g_tc_msg[..]);
            return v;
        }
        let curdst_ad = tc_dest_cur();
        if (v.flags & VALF_ISNULL) == 0 && (curdst_ad.roots.len > 0 || curdst_ad.roots.unknown) {
            let is_rs_ad = tc_is_ref_or_slice(dst_id);
            let is_h_ad = !is_rs_ad && tc_holds_plain_ref(dst_id);
            if is_rs_ad || is_h_ad {
                var chk_v = v;
                if v.type_id != NO_ID && g_ast_types[v.type_id as i64].kind == TY_REF &&
                   (g_ast_types[v.type_id as i64].flags & TYF_OPTIONAL) == 0 &&
                   g_ast_types[dst_id as i64].kind != TY_REF {
                    let vsub_c = g_ast_types[v.type_id as i64].sub;
                    if vsub_c != NO_ID && g_ast_types[vsub_c as i64].kind == TY_SLICE {
                        chk_v.prov = tc_slot_view(v.prov, vsub_c);
                    } else {
                        chk_v = tc_decay_ref(v);
                    }
                }
                let r_ad = if is_h_ad { tc_contents_of(chk_v) } else { chk_v.prov.roots };
                let rch_ad = if curdst_ad.reached != NO_ID { curdst_ad.reached } else { dst_id };
                let tbase_ad = g_sh_targets.len;
                tc_collect_shrink_targets(tbase_ad, curdst_ad.roots, rch_ad, (curdst_ad.flags & DSTF_SLOT) != 0, false);
                var si_ad: i64 = 0;
                while si_ad < r_ad.len && !tc_stopped() {
                    let a_ad = tc_roots_get(r_ad, si_ad);
                    let ad_d = tc_root_depth(a_ad.root);
                    var ti_ad = tbase_ad;
                    while ti_ad < g_sh_targets.len {
                        let t_ad = g_sh_targets[ti_ad];
                        if ad_d > tc_root_depth(t_ad.root) {
                            g_tc_msg.clear();
                            g_tc_msg.append("storing a reference rooted at ");
                            tc_root_name_append(g_tc_msg, a_ad.root);
                            g_tc_msg.append(", which does not outlive the destination");
                            if !tc_roots_exact(curdst_ad.roots) {
                                g_tc_msg.append(": it is reached through a reference that may point into ");
                                tc_target_str_append(g_tc_msg, t_ad.root, t_ad.bound);
                            }
                            g_tc_msg.append(" (§9.2)");
                            tc_error_node(nid, g_tc_msg[..]);
                            break;
                        }
                        ti_ad += 1;
                    }
                    si_ad += 1;
                }
                if g_sh_targets.len > tbase_ad { g_sh_targets.pop_n(g_sh_targets.len - tbase_ad); }
                if tc_stopped() { return v; }
                if !tc_is_rel_ref(dst_id) {
                    let d_glob_b = (curdst_ad.flags & DSTF_VARBIND) != 0 && curdst_ad.roots.len == 1 &&
                                   tc_roots_get(curdst_ad.roots, 0).root < g_tc_vars.len &&
                                   (g_tc_vars[tc_roots_get(curdst_ad.roots, 0).root as i64].flags & VF_ISGLOBAL) != 0;
                    if (curdst_ad.flags & DSTF_VARBIND) == 0 || d_glob_b {
                        let is_lit_h_ad = is_h_ad && nid != NO_ID && nid < g_ast_nodes.len &&
                                          (g_ast_nodes[nid as i64].kind == NK_STRUCTLIT ||
                                           g_ast_nodes[nid as i64].kind == NK_ARRAYLIT);
                        if !is_lit_h_ad {
                            tc_check_never_stored(nid, chk_v, r_ad, dst_id, is_h_ad);
                            if tc_stopped() { return v; }
                        }
                    }
                }
            }
        }
        if tc_is_rel_ref(dst_id) && (v.flags & VALF_ISNULL) == 0 {
            let dt = g_ast_types[dst_id as i64];
            let has_pool = dt.name.len > 0 && dt.detail_id < g_tc_ty_pool.len;
            let pvid = if has_pool { tc_resolve_pool_var(dst_id) } else { NO_ID };
            let vt_opt = v.type_id != NO_ID && g_ast_types[v.type_id as i64].kind == TY_REF &&
                         (g_ast_types[v.type_id as i64].flags & TYF_OPTIONAL) != 0;
            let vt_sub = if v.type_id != NO_ID && g_ast_types[v.type_id as i64].kind == TY_REF {
                g_ast_types[v.type_id as i64].sub
            } else {
                NO_ID
            };
            let v_wr = (v.prov.flags & PRVF_WRITABLE) != 0;
            var links = TcRoots {};
            var ri: i64 = 0;
            while ri < v.prov.roots.len {
                let a = tc_roots_get(v.prov.roots, ri);
                let is_nullalt = a.root == ROOT_STATIC && (a.flags & RAF_EXACT) != 0 &&
                                 vt_opt && (v_wr || !tc_static_can_contain(vt_sub));
                if !is_nullalt { let _ = tc_roots_add_alt(links, a); }
                ri += 1;
            }
            let curdst = tc_dest_cur();
            if !((links.len == 0 && !links.unknown) || (!has_pool && (curdst.flags & DSTF_UNKNOWN) != 0)) {
                let fits = if has_pool {
                    pvid != NO_ID && tc_roots_exact(links) && tc_pool_of_root(tc_roots_root(links)) == pvid
                } else {
                    tc_relative_destination(links, curdst, nid, true, false)
                };
                if !fits {
                    g_tc_msg.clear();
                    if has_pool {
                        g_tc_msg.append("a relative reference in ");
                        g_tc_msg.append(ast_str(dt.name));
                        g_tc_msg.append(" must point into ");
                        g_tc_msg.append(ast_str(dt.name));
                        g_tc_msg.append(" (§3.9); ");
                    } else {
                        g_tc_msg.append("a relative reference must point within the same root as its location (§3.9); ");
                    }
                    if !tc_roots_exact(links) {
                        if !tc_read_back_why(g_tc_msg, links) {
                            g_tc_msg.append("this reference's root is not known exactly, only that it outlives ");
                            tc_root_name_append(g_tc_msg, tc_roots_root(links));
                        }
                    } else {
                        g_tc_msg.append("this reference is rooted at ");
                        tc_root_name_append(g_tc_msg, tc_roots_root(links));
                    }
                    tc_error_node(nid, g_tc_msg[..]);
                    return v;
                }
            }
        }
        if !g_tc_defer_icopy {
            tc_no_rel_ref_copy(nid, dst_id, 0);
            if tc_stopped() { return v; }
        }
        if v.const_from != NO_ID && v.type_id != NO_ID {
            let from_t = tc_load_type(v.type_id);
            let dst_t = g_ast_types[dst_id as i64];
            if dst_t.kind == TY_INT && dst_t.storage != IS_VARINT && !tc_type_eq(from_t, dst_id) {
                tc_rely_on_named(v, nid);
                if tc_stopped() { return v; }
            } else if dst_t.kind == TY_FLT && dst_t.storage == FS_F32 &&
                      g_ast_types[from_t as i64].kind == TY_FLT &&
                      g_ast_types[from_t as i64].storage != FS_F32 {
                tc_rely_on_named(v, nid);
                if tc_stopped() { return v; }
            }
        }
        var out = v;
        if v.type_id != NO_ID && g_ast_types[v.type_id as i64].kind == TY_REF &&
           (g_ast_types[v.type_id as i64].flags & TYF_OPTIONAL) == 0 &&
           g_ast_types[dst_id as i64].kind != TY_REF {
            let vsub = g_ast_types[v.type_id as i64].sub;
            if vsub != NO_ID && g_ast_types[vsub as i64].kind == TY_SLICE {
                out.prov = tc_slot_view(v.prov, vsub);
                out.slot_root = tc_roots_root(v.prov.roots);
                out.slot_exact = tc_roots_exact(v.prov.roots);
                if (v.prov.flags & PRVF_WRITABLE) != 0 && (g_ast_types[v.type_id as i64].flags & TYF_CONST) == 0 {
                    out.flags = out.flags | VALF_SLOT_WRITABLE;
                }
            } else {
                out = tc_decay_ref(v);
            }
        }
        if constslot && tc_is_ref_or_slice(dst_id) &&
           (g_ast_types[dst_id as i64].flags & TYF_CONST) == 0 && (v.flags & VALF_ISNULL) == 0 {
            let dt_cs = g_ast_types[dst_id as i64];
            let vt_cs = if v.type_id != NO_ID { g_ast_types[v.type_id as i64] } else { AstType {} };
            var ro_eff = NO_ID;
            if dt_cs.kind == TY_REF && v.type_id != NO_ID && vt_cs.kind != TY_REF {
                let wr_ok = if vt_cs.kind == TY_SLICE && v.slot_root != NO_ID {
                    (v.flags & VALF_SLOT_WRITABLE) != 0 &&
                    ((g_ast_types[dt_cs.sub as i64].flags & TYF_CONST) != 0 || (v.prov.flags & PRVF_WRITABLE) != 0)
                } else {
                    (v.prov.flags & PRVF_WRITABLE) != 0 && (vt_cs.flags & TYF_CONST) == 0 && (v.flags & VALF_ISVARINT) == 0
                };
                if !wr_ok {
                    let base_sub = if (v.flags & VALF_ISVARINT) != 0 { g_tc_prim_ints[IS_VARINT as i64] }
                                   else { tc_plain_of(v.type_id) };
                    ro_eff = tc_ref_to(base_sub, dt_cs.fileidx, dt_cs.line, dt_cs.col, false, true);
                }
            } else if dt_cs.kind == TY_SLICE && v.type_id != NO_ID {
                if vt_cs.kind == TY_ARRAY {
                    if (v.prov.flags & PRVF_WRITABLE) == 0 || (vt_cs.flags & TYF_CONST) != 0 || (v.flags & VALF_CONST_CONTENTS) != 0 {
                        ro_eff = tc_slice_of(vt_cs.sub, dt_cs.fileidx, dt_cs.line, dt_cs.col, true);
                    }
                } else if vt_cs.kind == TY_REF && (vt_cs.flags & TYF_OPTIONAL) == 0 &&
                          g_ast_types[vt_cs.sub as i64].kind == TY_ARRAY {
                    let sub_a = g_ast_types[vt_cs.sub as i64];
                    if (v.prov.flags & PRVF_WRITABLE) == 0 || (vt_cs.flags & TYF_CONST) != 0 || (sub_a.flags & TYF_CONST) != 0 {
                        ro_eff = tc_slice_of(sub_a.sub, dt_cs.fileidx, dt_cs.line, dt_cs.col, true);
                    }
                } else if vt_cs.kind == TY_REF && (vt_cs.flags & TYF_OPTIONAL) == 0 &&
                          g_ast_types[vt_cs.sub as i64].kind == TY_SLICE {
                    if (out.prov.flags & PRVF_WRITABLE) == 0 {
                        ro_eff = vt_cs.sub;
                    }
                } else if vt_cs.kind == TY_SLICE && (v.prov.flags & PRVF_WRITABLE) == 0 {
                    ro_eff = v.type_id;
                }
            }
            if ro_eff != NO_ID {
                g_tc_msg.clear();
                g_tc_msg.append("storing a read-only ");
                g_tc_msg.append(if dt_cs.kind == TY_SLICE { "slice" } else { "reference" });
                g_tc_msg.append(" of type ");
                tc_append_type_str(g_tc_msg, ro_eff);
                if (g_ast_types[ro_eff as i64].flags & TYF_CONST) == 0 {
                    g_tc_msg.append(" (read-only in this instantiation)");
                }
                g_tc_msg.append(" in a slot of type ");
                tc_append_type_str(g_tc_msg, dst_id);
                g_tc_msg.append(" (§9.5); declare the slot const");
                tc_error_node(nid, g_tc_msg[..]);
                return v;
            }
        }
        out.type_id = dst_id;
        if !constslot && (v.flags & VALF_ISNULL) == 0 && v.type_id != NO_ID &&
           g_ast_types[dst_id as i64].kind == TY_SLICE && (g_ast_types[dst_id as i64].flags & TYF_CONST) == 0 {
            let vt_ro = g_ast_types[v.type_id as i64];
            if vt_ro.kind == TY_ARRAY {
                if (v.prov.flags & PRVF_WRITABLE) == 0 || (vt_ro.flags & TYF_CONST) != 0 || (v.flags & VALF_CONST_CONTENTS) != 0 {
                    out.type_id = tc_const_of(dst_id);
                }
            } else if vt_ro.kind == TY_REF && (vt_ro.flags & TYF_OPTIONAL) == 0 &&
                      g_ast_types[vt_ro.sub as i64].kind == TY_ARRAY {
                if (v.prov.flags & PRVF_WRITABLE) == 0 || (vt_ro.flags & TYF_CONST) != 0 ||
                   (g_ast_types[vt_ro.sub as i64].flags & TYF_CONST) != 0 {
                    out.type_id = tc_const_of(dst_id);
                }
            }
        }
        if (v.flags & VALF_ISNULL) != 0 {
            tc_roots_clear(out.prov.roots);
            out.prov.flags = PRVF_WRITABLE;
        } else if g_ast_types[dst_id as i64].kind == TY_REF &&
                  g_ast_types[dst_id as i64].sub != NO_ID &&
                  g_ast_types[g_ast_types[dst_id as i64].sub as i64].kind == TY_SLICE &&
                  v.type_id != NO_ID && g_ast_types[v.type_id as i64].kind == TY_SLICE &&
                  v.slot_root != NO_ID {
            tc_roots_set(out.prov.roots, v.slot_root, v.slot_exact, NO_ID, false);
            if v.slot_root != ROOT_STATIC && v.slot_root < g_tc_vars.len {
                let svd_ad = g_tc_vars[v.slot_root as i64];
                if svd_ad.type_id != NO_ID && g_ast_types[svd_ad.type_id as i64].kind == TY_SLICE {
                    g_tc_vars[v.slot_root as i64].flags = svd_ad.flags | VF_SLOTREF;
                }
            }
            if (v.flags & VALF_SLOT_WRITABLE) != 0 && (g_ast_types[dst_id as i64].flags & TYF_CONST) == 0 {
                out.prov.flags = (out.prov.flags & (~PRVF_BYTEVIEW)) | PRVF_WRITABLE;
            } else {
                out.prov.flags = out.prov.flags & (~(PRVF_WRITABLE | PRVF_BYTEVIEW));
            }
        } else if g_ast_types[dst_id as i64].kind == TY_REF && (v.flags & VALF_ISVARINT) != 0 {
            out.prov.flags = out.prov.flags & (~PRVF_WRITABLE);
        }
        if !g_tc_in_call_adapt && nid != NO_ID && g_ast_types[dst_id as i64].kind == TY_REF && tc_user_ref_of(nid) {
            g_tc_warn_buf.clear();
            g_tc_warn_buf.append("redundant &: ");
            tc_expr_str_into(g_tc_warn_buf, g_ast_nodes[nid as i64].a);
            g_tc_warn_buf.append(" binds by reference here without it (§4.1)");
            tc_warn_node(nid, g_tc_warn_buf[..]);
        }
        if !g_tc_no_node_mut && nid != NO_ID && g_ast_types[dst_id as i64].kind == TY_REF &&
           (v.flags & VALF_ISNULL) == 0 &&
           v.type_id != NO_ID && g_ast_types[v.type_id as i64].kind != TY_REF {
            if nid >= g_tc_nflags.len { tc_ensure_node_tables(); }
            g_tc_nflags[nid as i64] = g_tc_nflags[nid as i64] | TCNF_AUTOREF;
        }
        if nid != NO_ID && g_ast_types[dst_id as i64].kind == TY_REF &&
           (g_ast_types[dst_id as i64].flags & TYF_CONST) == 0 &&
           (v.flags & VALF_ISNULL) == 0 &&
           (v.type_id == NO_ID || g_ast_types[v.type_id as i64].kind != TY_REF) &&
           (out.prov.flags & PRVF_WRITABLE) != 0 {
            tc_note_writable_ref_node(nid, nid);
            if tc_stopped() { return out; }
        }
        if !g_tc_no_node_mut && nid != NO_ID {
            let from_l = if v.type_id != NO_ID { tc_load_type(v.type_id) } else { NO_ID };
            let nk_a = g_ast_nodes[nid as i64].kind;
            let dst_k = g_ast_types[dst_id as i64].kind;
            if dst_k == TY_FLT {
                if from_l != NO_ID && g_ast_types[from_l as i64].kind == TY_INT {
                    tc_mark_tofloat(nid, from_l, dst_id);
                    tc_set_node_ty(nid, dst_id);
                } else if (v.flags & VALF_LITFLOAT) != 0 && (from_l == NO_ID || !tc_type_eq(from_l, dst_id)) {
                    tc_retype_flex(nid, dst_id);
                } else if v.ck == CK_FLT && nk_a != NK_ASCAST {
                    tc_set_node_ty(nid, dst_id);
                    tc_retype_branches(nid, dst_id);
                } else if v.type_id != NO_ID && g_ast_types[v.type_id as i64].kind == TY_REF &&
                          (g_ast_types[v.type_id as i64].flags & TYF_OPTIONAL) == 0 &&
                          nk_a != NK_CALL && from_l != NO_ID {
                    tc_set_node_ty(nid, from_l);
                }
            } else if dst_k == TY_INT {
                let dst_is_vi = g_ast_types[dst_id as i64].storage == IS_VARINT;
                if dst_is_vi {
                    if nk_a == NK_ASCAST || nk_a == NK_UNARY {
                        // Keep narrower cast/unary type so codegen wraps/flips at its own width (§6.1-6.3)
                    } else {
                        tc_set_node_ty(nid, dst_id);
                    }
                } else if (v.flags & VALF_FLEXINT) != 0 {
                    tc_retype_flex_int(nid, dst_id);
                } else if (v.flags & VALF_LITINT) != 0 {
                    tc_set_node_ty(nid, dst_id);
                    if nk_a == NK_UNARY && g_ast_nodes[nid as i64].op == TK_MINUS &&
                       g_ast_nodes[nid as i64].a != NO_ID &&
                       g_ast_nodes[g_ast_nodes[nid as i64].a as i64].kind == NK_INTLIT {
                        tc_set_node_ty(g_ast_nodes[nid as i64].a, dst_id);
                    }
                    tc_retype_branches(nid, dst_id);
                } else if v.ck == CK_INT && nk_a != NK_ASCAST &&
                          (nk_a != NK_UNARY || (g_ast_nodes[nid as i64].op == TK_MINUS &&
                           g_ast_nodes[nid as i64].a != NO_ID &&
                           g_ast_nodes[g_ast_nodes[nid as i64].a as i64].kind == NK_INTLIT)) {
                              tc_set_node_ty(nid, dst_id);
                              if nk_a == NK_UNARY && g_ast_nodes[nid as i64].op == TK_MINUS &&
                                 g_ast_nodes[nid as i64].a != NO_ID &&
                                 g_ast_nodes[g_ast_nodes[nid as i64].a as i64].kind == NK_INTLIT {
                                  tc_set_node_ty(g_ast_nodes[nid as i64].a, dst_id);
                              }
                              tc_retype_branches(nid, dst_id);
                          } else if nk_a == NK_ASCAST || nk_a == NK_UNARY {
                              // Keep narrower cast/unary type so codegen wraps/flips at its own width (§6.1-6.3)
                          } else if v.type_id != NO_ID && g_ast_types[v.type_id as i64].kind == TY_REF &&
                          (g_ast_types[v.type_id as i64].flags & TYF_OPTIONAL) == 0 &&
                          nk_a == NK_CALL {
                    // Keep TY_REF on call result (e.g. a.push(x)) so cg_gen_xd dereferences it
                } else {
                    tc_set_node_ty(nid, dst_id);
                }
            } else {
                let keep_arr_src = dst_k == TY_ARRAY &&
                                   g_ast_types[dst_id as i64].akind == AK_LIMITED &&
                                   tc_class_of(dst_id) == SC_FIXED &&
                                   from_l != NO_ID &&
                                   (g_ast_types[from_l as i64].kind == TY_ARRAY || g_ast_types[from_l as i64].kind == TY_SLICE) &&
                                   !tc_type_eq(from_l, dst_id) &&
                                   nk_a != NK_ARRAYLIT && nk_a != NK_STRLIT &&
                                   (v.flags & (VALF_EMPTYARR | VALF_LITELEMS)) == 0 &&
                                   !tc_is_untyped_empty_array(v.type_id);
                if !keep_arr_src {
                    tc_set_node_ty(nid, dst_id);
                }
                if (v.flags & (VALF_EMPTYARR | VALF_ISNULL | VALF_LITELEMS)) != 0 || tc_is_untyped_empty_array(v.type_id) {
                    tc_retype_branches(nid, dst_id);
                }
                if dst_k == TY_TASK && from_l != NO_ID &&
                   g_ast_types[from_l as i64].kind == TY_STRUCT &&
                   g_ast_structs[g_ast_types[from_l as i64].sub as i64].task_join != NO_ID {
                    let tsi = tc_get_struct_inst(from_l);
                    var has_bi = false;
                    if tsi != NO_ID && !tc_stopped() {
                        let tinst = g_tc_sinsts[tsi as i64];
                        var tfi: u32 = 0;
                        while tfi < tinst.ftypes_len {
                            let tft = g_tc_type_ids[(tinst.ftypes_off + tfi) as i64];
                            if tft != NO_ID && (tc_is_ref_or_slice(tft) || tc_holds_plain_ref(tft)) {
                                has_bi = true;
                                break;
                            }
                            tfi += 1;
                        }
                    }
                    if has_bi {
                        tc_error_node(nid, "cannot convert a task with borrowed inputs to task<...>");
                        return v;
                    }
                    g_tc_pending_tboxes.push(TcPendingTaskBox {
                        nid:    nid,
                        src_ty: from_l,
                        dst_ty: dst_id,
                    });
                }
            }
        }
        return out;
    }
    if tc_mentions_unknown(dst_id) || tc_mentions_unknown(v.type_id) {
        tc_abandon();
        return v;
    }
    let dt_f = g_ast_types[dst_id as i64];
    let vt_f = g_ast_types[v.type_id as i64];
    g_tc_msg.clear();
    if (v.flags & VALF_ISNULL) != 0 {
        g_tc_msg.append("null is only a value of optional types, not ");
        tc_append_type_str(g_tc_msg, dst_id);
        tc_error_node(nid, g_tc_msg[..]);
        return v;
    }
    if constslot && tc_is_ref_or_slice(dst_id) && (dt_f.flags & TYF_CONST) == 0 {
        var ro_ty = NO_ID;
        if dt_f.kind == TY_REF && vt_f.kind == TY_REF &&
           ((vt_f.flags & TYF_OPTIONAL) == 0 || (dt_f.flags & TYF_OPTIONAL) != 0) &&
           ((vt_f.flags & TYF_CONST) != 0 || (v.prov.flags & PRVF_WRITABLE) == 0) &&
           tc_top_const_eq(vt_f.sub, dt_f.sub) {
            ro_ty = v.type_id;
        } else if dt_f.kind == TY_SLICE {
            if vt_f.kind == TY_SLICE &&
               ((vt_f.flags & TYF_CONST) != 0 || (v.prov.flags & PRVF_WRITABLE) == 0) &&
               tc_top_const_eq(vt_f.sub, dt_f.sub) {
                ro_ty = v.type_id;
            } else if vt_f.kind == TY_REF && (vt_f.flags & TYF_OPTIONAL) == 0 {
                let sub_f = g_ast_types[vt_f.sub as i64];
                if sub_f.kind == TY_SLICE &&
                   ((vt_f.flags & TYF_CONST) != 0 || (sub_f.flags & TYF_CONST) != 0 || (v.prov.flags & PRVF_WRITABLE) == 0) &&
                   tc_top_const_eq(sub_f.sub, dt_f.sub) {
                    ro_ty = vt_f.sub;
                } else if sub_f.kind == TY_ARRAY &&
                          ((vt_f.flags & TYF_CONST) != 0 || (v.prov.flags & PRVF_WRITABLE) == 0) &&
                          tc_top_const_eq(sub_f.sub, dt_f.sub) {
                    ro_ty = tc_slice_of(sub_f.sub, dt_f.fileidx, dt_f.line, dt_f.col, true);
                }
            } else if vt_f.kind == TY_ARRAY && (v.prov.flags & PRVF_WRITABLE) == 0 &&
                      tc_top_const_eq(vt_f.sub, dt_f.sub) {
                ro_ty = tc_slice_of(vt_f.sub, dt_f.fileidx, dt_f.line, dt_f.col, true);
            }
        }
        if ro_ty != NO_ID {
            g_tc_msg.append("storing a read-only ");
            g_tc_msg.append(if dt_f.kind == TY_SLICE { "slice" } else { "reference" });
            g_tc_msg.append(" of type ");
            tc_append_type_str(g_tc_msg, ro_ty);
            if (g_ast_types[ro_ty as i64].flags & TYF_CONST) == 0 {
                g_tc_msg.append(" (read-only in this instantiation)");
            }
            g_tc_msg.append(" in a slot of type ");
            tc_append_type_str(g_tc_msg, dst_id);
            g_tc_msg.append(" (§9.5); declare the slot const");
            tc_error_node(nid, g_tc_msg[..]);
            return v;
        }
    }
    if dt_f.kind == TY_INT && (dt_f.flags & TYF_HAS_IX) != 0 {
        g_tc_msg.append("expected a value of type ");
        tc_append_type_str(g_tc_msg, dst_id);
        g_tc_msg.append(", got ");
        tc_append_type_str(g_tc_msg, v.type_id);
        if v.ck == CK_INT || (v.flags & VALF_LITINT) != 0 { g_tc_msg.append(" constant"); }
        g_tc_msg.append(" (only `x as ");
        tc_append_type_str(g_tc_msg, dst_id);
        g_tc_msg.append("` makes one, checking x against ");
        g_tc_msg.append(ast_str(dt_f.name));
        g_tc_msg.append(".len, §3.11)");
        tc_error_node(nid, g_tc_msg[..]);
        return v;
    }
    if dt_f.kind == TY_INT {
        if (v.flags & VALF_NOTCONST) != 0 && dt_f.storage != IS_VARINT &&
           !tc_fits_int_storage(v.litlo, false, dt_f.storage) {
            g_tc_msg.append("~");
            sh_append_i64(g_tc_msg, v.litlo);
            g_tc_msg.append(" does not fit ");
            tc_append_type_str(g_tc_msg, dst_id);
            g_tc_msg.append(": ");
            sh_append_i64(g_tc_msg, v.litlo);
            g_tc_msg.append(" does not");
            tc_error_node(nid, g_tc_msg[..]);
            return v;
        }
        if (v.flags & VALF_FLEXINT) != 0 && dt_f.storage != IS_VARINT && v.litlo != v.lithi {
            g_tc_msg.append("the constants ");
            tc_append_const_str(g_tc_msg, v.litlo, (v.flags & VALF_UNS) != 0);
            g_tc_msg.append(" to ");
            tc_append_const_str(g_tc_msg, v.lithi, (v.flags & VALF_UNS) != 0);
            g_tc_msg.append(" it is computed from do not all fit ");
            tc_append_type_str(g_tc_msg, dst_id);
            tc_error_node(nid, g_tc_msg[..]);
            return v;
        }
        if (v.flags & VALF_LITINT) != 0 && dt_f.storage != IS_VARINT && v.litlo != v.lithi {
            g_tc_msg.append("the branches' constants ");
            tc_append_const_str(g_tc_msg, v.litlo, (v.flags & VALF_UNS) != 0);
            g_tc_msg.append(" to ");
            tc_append_const_str(g_tc_msg, v.lithi, (v.flags & VALF_UNS) != 0);
            g_tc_msg.append(" do not all fit ");
            tc_append_type_str(g_tc_msg, dst_id);
            tc_error_node(nid, g_tc_msg[..]);
            return v;
        }
        if (v.ck == CK_INT || (v.flags & VALF_LITINT) != 0 || ((v.flags & VALF_FLEXINT) != 0 && v.litlo == v.lithi)) &&
           !tc_fits_int_storage(if v.ck == CK_INT { v.ival } else { v.litlo }, (v.flags & VALF_UNS) != 0, dt_f.storage) {
            g_tc_msg.append("constant ");
            tc_append_const_str(g_tc_msg, if v.ck == CK_INT { v.ival } else { v.litlo }, (v.flags & VALF_UNS) != 0);
            g_tc_msg.append(" does not fit ");
            tc_append_type_str(g_tc_msg, dst_id);
            tc_error_node(nid, g_tc_msg[..]);
            return v;
        }
    }
    if dt_f.kind == TY_ARRAY && dt_f.akind == AK_FIXED {
        let fcap = tc_array_size(dst_id);
        if fcap >= 0 {
            if (v.flags & VALF_STRLIT) != 0 && v.ival != fcap {
                g_tc_msg.append("string literal of length ");
                sh_append_i64(g_tc_msg, v.ival);
                g_tc_msg.append(" does not fit ");
                tc_append_type_str(g_tc_msg, dst_id);
                tc_error_node(nid, g_tc_msg[..]);
                return v;
            }
            if vt_f.kind == TY_ARRAY && vt_f.akind == AK_FIXED {
                let fsz = tc_array_size(v.type_id);
                if fsz >= 0 && fsz != fcap && tc_top_const_eq(vt_f.sub, dt_f.sub) {
                    sh_append_i64(g_tc_msg, fsz);
                    g_tc_msg.append(" elements do not fill ");
                    tc_append_type_str(g_tc_msg, dst_id);
                    tc_error_node(nid, g_tc_msg[..]);
                    return v;
                }
            }
        }
    }
    if dt_f.kind == TY_ARRAY && dt_f.akind == AK_LIMITED && dt_f.size_expr != NO_ID {
        let cap_f = tc_array_size(dst_id);
        if cap_f >= 0 {
            if (v.flags & VALF_STRLIT) != 0 && v.ival > cap_f {
                g_tc_msg.append("string literal of length ");
                sh_append_i64(g_tc_msg, v.ival);
                g_tc_msg.append(" exceeds the capacity of ");
                tc_append_type_str(g_tc_msg, dst_id);
                tc_error_node(nid, g_tc_msg[..]);
                return v;
            }
            if vt_f.kind == TY_ARRAY && vt_f.akind == AK_FIXED {
                let fsz = tc_array_size(v.type_id);
                if fsz > cap_f && tc_top_const_eq(vt_f.sub, dt_f.sub) {
                    sh_append_i64(g_tc_msg, fsz);
                    g_tc_msg.append(" element(s) exceed the capacity of ");
                    tc_append_type_str(g_tc_msg, dst_id);
                    tc_error_node(nid, g_tc_msg[..]);
                    return v;
                }
            }
        }
    }
    if dt_f.kind == TY_ARRAY && dt_f.akind == AK_VAR && dt_f.storage >= 0 &&
       vt_f.kind == TY_ARRAY && vt_f.akind == AK_FIXED && tc_top_const_eq(vt_f.sub, dt_f.sub) {
        let fsz = tc_array_size(v.type_id);
        if fsz >= 0 && !tc_fits_int_storage(fsz, false, dt_f.storage) {
            g_tc_msg.append("array length ");
            sh_append_i64(g_tc_msg, fsz);
            g_tc_msg.append(" exceeds storage range of ");
            g_tc_msg.append(ast_int_storage_name(dt_f.storage));
            tc_error_node(nid, g_tc_msg[..]);
            return v;
        }
    }
    if dt_f.kind == TY_TASK && vt_f.kind == TY_STRUCT && g_ast_structs[vt_f.sub as i64].task_join != NO_ID {
        let jfn = g_ast_fns[g_ast_structs[vt_f.sub as i64].task_join as i64];
        if jfn.rets_len == 1 && dt_f.args_len == 1 {
            let rty_j = g_ast_type_ids[jfn.rets_off as i64];
            g_tc_msg.append("task result type ");
            tc_append_type_str(g_tc_msg, rty_j);
            g_tc_msg.append(" does not match ");
            tc_append_type_str(g_tc_msg, dst_id);
            tc_error_node(nid, g_tc_msg[..]);
            return v;
        }
    }
    g_tc_msg.append("expected a value of type ");
    tc_append_type_str(g_tc_msg, dst_id);
    g_tc_msg.append(", got ");
    if dt_f.kind == TY_REF && (v.flags & VALF_ISVARINT) != 0 {
        g_tc_msg.append("varint");
    } else {
        tc_append_type_str(g_tc_msg, v.type_id);
    }
    var want_as_fix = false;
    if vt_f.kind == TY_INT && dt_f.kind == TY_INT {
        g_tc_msg.append(" (narrowing and sign changes require an explicit `as`)");
        want_as_fix = (dt_f.flags & TYF_HAS_IX) == 0 && dt_f.storage >= IS_I8 && dt_f.storage <= IS_U64;
    } else if vt_f.kind == TY_FLT && dt_f.kind == TY_INT {
        g_tc_msg.append(" (a float converts to an integer only with an explicit `as`)");
        want_as_fix = (dt_f.flags & TYF_HAS_IX) == 0 && dt_f.storage >= IS_I8 && dt_f.storage <= IS_U64;
    } else if vt_f.kind == TY_FLT && vt_f.storage != FS_F32 && dt_f.kind == TY_FLT && dt_f.storage == FS_F32 {
        g_tc_msg.append(" (f64 to f32 requires an explicit `as f32` to round the value)");
        want_as_fix = true;
        if nid != NO_ID && g_ast_nodes[nid as i64].kind == NK_CALL {
            let csp_f = if nid < g_tc_nsym.len { g_tc_nsym[nid as i64] } else { NO_ID };
            if csp_f != NO_ID && csp_f < g_tc_specs.len && g_tc_specs[csp_f as i64].bindings_len > 0 {
                g_tc_msg.append("; this generic call has committed to f64; choose f32 before a typed argument, explicit type argument or overload commits the computation");
            }
        }
    }
    tc_error_node(nid, g_tc_msg[..]);
    if want_as_fix && nid != NO_ID && nid < g_ast_nodes.len {
        let en = g_ast_nodes[nid as i64];
        let ek = en.kind;
        if en.end_line > 0 &&
           (ek == NK_IDENT || ek == NK_CALL || ek == NK_DOT || ek == NK_INDEX) {
            g_tc_msg.clear();
            g_tc_msg.append("Add explicit cast 'as ");
            tc_append_type_str(g_tc_msg, dst_id);
            g_tc_msg.push('\'');
            g_tc_msg2.clear();
            g_tc_msg2.append(" as ");
            tc_append_type_str(g_tc_msg2, dst_id);
            ast_attach_last_diag_fix(g_tc_msg[..], en.fileidx, en.end_line, en.end_col,
                                     en.end_line, en.end_col, g_tc_msg2[..]);
        }
    }
    if vt_f.kind == TY_ENUM && vt_f.sub != NO_ID && vt_f.sub < g_ast_enums.len &&
       g_ast_enums[vt_f.sub as i64].is_fails_res && !g_ast_enums[vt_f.sub as i64].fails_is_void &&
       nid != NO_ID && nid < g_ast_nodes.len {
        let ok_ty = g_ast_enums[vt_f.sub as i64].fails_ok_ty;
        if ok_ty != NO_ID && ok_ty < g_ast_types.len && g_ast_types[ok_ty as i64].kind == dt_f.kind {
            let en = g_ast_nodes[nid as i64];
            if en.end_line > 0 {
                ast_attach_last_diag_fix("Propagate error with '?'", en.fileidx, en.end_line, en.end_col,
                                         en.end_line, en.end_col, "?");
            }
        }
    }
    return v;
}
