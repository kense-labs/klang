// Pure-K self-hosted compiler — shrink safety & live-view verification engine
// (Wave 4B: §5.1 grow-only shrinks, §5.2 grow-shrink shrinks, held operands,
// balanced shrinks, holder kills, interprocedural shrink/live-shrink replay,
// rebind safety, and global shrink reachability).
//
// Performance & §7.8 safety design:
// - Zero heap allocations on non-shrinking paths: O(1) push/pop on flat stacks
//   (`g_tc_block_pos`, `g_tc_held`, `g_tc_later`, `g_tc_kills`).
// - Intrusive linked lists in flat arenas (`g_tc_shrinks`, `g_tc_lshrinks`,
//   `g_tc_sorders`, `g_tc_class_uses`) avoid copying across nested/recursive specs.
// - All recursive graph traversals use stack-disciplined scratch buffers (`base`/`pop_n`).

import strutil;
import .token;
import .ast;
import .builtins;
import .tc_state;
import .tc_types;
import .tc_scope;
import .tc_safety;

struct TcShrinkHit {
    root:     u32  = NO_ID,
    bound_ty: u32  = NO_ID,
    arr_ty:   u32  = NO_ID,
    growonly: bool = false,
    balance:  u8   = SB_UNBALANCED,
    may_word: bool = false,
    order_id: u32  = NO_ID,
    viaclass: bool = false,
}

var g_sh_hits:        TcShrinkHit[>..<]  = [];
var g_sh_scan_seen:   u8[>..<]           = [];
var g_sh_tmp_ls:      TcLiveShrink[>..<] = [];
var g_sh_tmp_args:    TcRoots[>..<]      = [];
var g_sh_greach_seen: u32[>..<]          = [];
var g_sh_greach_cls:  u32[>..<]          = [];
var g_sh_greach_cex:  u8[>..<]           = [];
var g_sh_seen_fns:    u32[>..<]          = [];
var g_sh_dot_names:   AstSpan[>..<]      = [];
var g_sh_bu_walked:   u32[>..<]          = [];
var g_sh_bu_named:    u32[>..<]          = [];
var g_sh_bu_seen:     u32[>..<]          = [];
var g_sh_fa_u:        u32[>..<]          = [];
var g_sh_fa_l:        u32[>..<]          = [];

fn tc_shrink_reset() {
    g_sh_targets.clear();
    g_sh_hits.clear();
    g_sh_scan_seen.clear();
    g_sh_tmp_ls.clear();
    g_sh_tmp_args.clear();
    g_sh_greach_seen.clear();
    g_sh_greach_cls.clear();
    g_sh_greach_cex.clear();
    g_sh_seen_fns.clear();
    g_sh_dot_names.clear();
    g_sh_bu_walked.clear();
    g_sh_bu_named.clear();
    g_sh_bu_seen.clear();
    g_sh_fa_u.clear();
    g_sh_fa_l.clear();
}

// ============================================================================
// Held / Later / BlockPos Stack Helpers (O(1) push/pop)
// ============================================================================

fn tc_held_push(node: u32, val: TcVal, flags: u8, loop_node: u32, loop_vid: u32) {
    if val.type_id == NO_ID { return; }
    if (flags & HLF_ELEMS) != 0 {
        var d = if tc_is_plain_ref(val.type_id) { tc_decay_ref(val) } else { val };
        let dt = g_ast_types[d.type_id as i64];
        var elem = NO_ID;
        if dt.kind == TY_ARRAY || dt.kind == TY_SLICE { elem = dt.sub; }
        if elem == NO_ID { return; }
        let r0 = tc_roots_root(d.prov.roots);
        if tc_is_temp(r0) { tc_roots_set(d.prov.roots, r0, true, NO_ID, false); }
        let nd = if node != NO_ID && node < g_ast_nodes.len { g_ast_nodes[node as i64] } else { AstNode {} };
        d.type_id = tc_slice_of(elem, nd.fileidx, nd.line, nd.col, false);
        g_tc_held.push(TcHeldEntry {
            node:      node,
            loop_node: loop_node,
            loop_vid:  loop_vid,
            val:       d,
            flags:     flags,
        });
        return;
    }
    let is_rs = tc_is_ref_or_slice(val.type_id);
    if !is_rs && (flags & (HLF_LOCATION | HLF_INPLACE | HLF_LOOP | HLF_REREAD)) == 0 {
        if !tc_holds_plain_ref(val.type_id) { return; }
        let pbase = g_tc_tmp_types2.len;
        let vbase = g_tc_tmp_vis.len;
        tc_collect_ref_pointees(val.type_id, pbase, vbase);
        if g_tc_tmp_vis.len > vbase { g_tc_tmp_vis.pop_n(g_tc_tmp_vis.len - vbase); }
        var held = val;
        held.prov.roots = tc_contents_of(val);
        let nd = if node != NO_ID && node < g_ast_nodes.len { g_ast_nodes[node as i64] } else { AstNode {} };
        var pi = pbase;
        while pi < g_tc_tmp_types2.len {
            let pt = g_tc_tmp_types2[pi];
            held.type_id = tc_ref_to(pt, nd.fileidx, nd.line, nd.col, false, false);
            g_tc_held.push(TcHeldEntry {
                node:      node,
                loop_node: loop_node,
                loop_vid:  loop_vid,
                val:       held,
                flags:     flags,
            });
            pi += 1;
        }
        if g_tc_tmp_types2.len > pbase { g_tc_tmp_types2.pop_n(g_tc_tmp_types2.len - pbase); }
        return;
    }
    g_tc_held.push(TcHeldEntry {
        node:      node,
        loop_node: loop_node,
        loop_vid:  loop_vid,
        val:       val,
        flags:     flags,
    });
}

fn tc_held_pop_to(mark: i64) {
    if g_tc_held.len > mark { g_tc_held.pop_n(g_tc_held.len - mark); }
}

fn tc_later_push(node: u32) {
    if node == NO_ID { return; }
    let fi = if g_tc_frames.len > 0 { (g_tc_frames.len - 1) as i32 } else { -1 };
    g_tc_later.push(TcLaterEntry { node: node, frame_idx: fi });
}

fn tc_later_pop_to(mark: i64) {
    if g_tc_later.len > mark { g_tc_later.pop_n(g_tc_later.len - mark); }
}

// ============================================================================
// Type, Slot & Alias Predicates (`src/typecheck_types.h`, `typecheck_builtins.h`)
// ============================================================================

fn tc_is_u8(tid: u32) -> bool {
    if tid == NO_ID { return false; }
    let t = g_ast_types[tid as i64];
    return t.kind == TY_INT && t.storage == IS_U8 && (t.flags & TYF_HAS_IX) == 0;
}

recursive fn tc_collect_ref_slots(tid: u32, vis_base: i64) {
    if tid == NO_ID || tc_stopped() { return; }
    let t = g_ast_types[tid as i64];
    if t.kind == TY_REF {
        if !tc_is_rel_ref(tid) && t.sub != NO_ID {
            let st = tc_load_type(t.sub);
            g_tc_tmp_slots_ty.push(st);
            g_tc_tmp_slots_sl.push(if st != NO_ID && g_ast_types[st as i64].kind == TY_SLICE { 1 } else { 0 });
        }
        return;
    }
    if t.kind == TY_SLICE {
        if t.sub != NO_ID {
            g_tc_tmp_slots_ty.push(t.sub);
            g_tc_tmp_slots_sl.push(0);
        }
        return;
    }
    if t.kind == TY_ARRAY {
        tc_collect_ref_slots(t.sub, vis_base);
        return;
    }
    if t.kind != TY_STRUCT && t.kind != TY_ENUM && t.kind != TY_VARIANT { return; }
    var vi = vis_base;
    while vi < g_tc_tmp_vis.len {
        if g_tc_tmp_vis[vi] == tid { return; }
        vi += 1;
    }
    g_tc_tmp_vis.push(tid);
    if t.kind == TY_STRUCT {
        let si = tc_get_struct_inst(tid);
        if si != NO_ID && !tc_stopped() {
            let inst = g_tc_sinsts[si as i64];
            var i: u32 = 0;
            while i < inst.ftypes_len {
                let ft = g_tc_type_ids[(inst.ftypes_off + i) as i64];
                if ft != NO_ID { tc_collect_ref_slots(ft, vis_base); }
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
                    if ft != NO_ID { tc_collect_ref_slots(ft, vis_base); }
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
                if ft != NO_ID { tc_collect_ref_slots(ft, vis_base); }
                fi += 1;
            }
        }
    }
    g_tc_tmp_vis.pop();
}

recursive fn tc_refs_beside_tail_walk(tid: u32, vis_base: i64) -> bool {
    if tid == NO_ID || tc_stopped() { return false; }
    let t = g_ast_types[tid as i64];
    if t.kind == TY_ARRAY { return false; }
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
                if ft != NO_ID {
                    let hit = if tc_resizable_array_in(ft) != NO_ID {
                        tc_refs_beside_tail_walk(ft, vis_base)
                    } else {
                        tc_holds_plain_ref(ft)
                    };
                    if hit { res = true; break; }
                }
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
                    if ft != NO_ID {
                        let hit = if tc_resizable_array_in(ft) != NO_ID {
                            tc_refs_beside_tail_walk(ft, vis_base)
                        } else {
                            tc_holds_plain_ref(ft)
                        };
                        if hit { res = true; break; }
                    }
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
                if ft != NO_ID {
                    let hit = if tc_resizable_array_in(ft) != NO_ID {
                        tc_refs_beside_tail_walk(ft, vis_base)
                    } else {
                        tc_holds_plain_ref(ft)
                    };
                    if hit { res = true; break; }
                }
                fi += 1;
            }
        }
    }
    g_tc_tmp_vis.pop();
    return res;
}

fn tc_refs_beside_tail(tid: u32) -> bool {
    let vbase = g_tc_tmp_vis.len;
    let ok = tc_refs_beside_tail_walk(tid, vbase);
    if g_tc_tmp_vis.len > vbase { g_tc_tmp_vis.pop_n(g_tc_tmp_vis.len - vbase); }
    return ok;
}

fn tc_can_hold_view_into(tid: u32, arr_ty: u32) -> bool {
    if tid == NO_ID || tc_stopped() { return false; }
    let obase = g_tc_tmp_types2.len;
    tc_reached_through_refs_list(tid, obase);
    var ok = false;
    var i = obase;
    while i < g_tc_tmp_types2.len {
        let pt = g_tc_tmp_types2[i];
        if tc_class_of(pt) != SC_RESIZABLE {
            if arr_ty == NO_ID || tc_can_contain(arr_ty, pt) || (tc_is_u8(pt) && tc_viewable(arr_ty)) {
                ok = true;
                break;
            }
        }
        i += 1;
    }
    if g_tc_tmp_types2.len > obase { g_tc_tmp_types2.pop_n(g_tc_tmp_types2.len - obase); }
    return ok;
}

fn tc_grow_only_tail(tid: u32) -> bool {
    let arr = tc_resizable_array_in(tid);
    return arr != NO_ID && g_ast_types[arr as i64].akind == AK_GROW;
}

fn tc_is_grow_only_root_var(r: u32) -> bool {
    var v = r;
    var steps: i32 = 0;
    while v != NO_ID && v != ROOT_STATIC && v < g_tc_vars.len && steps < 32 {
        let vd = g_tc_vars[v as i64];
        if vd.type_id != NO_ID { return tc_grow_only_tail(tc_load_type(vd.type_id)); }
        v = vd.class_from;
        steps += 1;
    }
    return false;
}

fn tc_shrunk_type(vd: u32, bound: u32) -> u32 {
    if bound != NO_ID { return bound; }
    if vd != NO_ID && vd != ROOT_STATIC && vd < g_tc_vars.len {
        let v = g_tc_vars[vd as i64];
        if v.type_id != NO_ID { return tc_load_type(v.type_id); }
        if vd == g_tc_shrunk_cls && g_tc_shrunk_cls_ty != NO_ID { return g_tc_shrunk_cls_ty; }
    }
    return NO_ID;
}

fn tc_shrink_may_free(root: u32, bound: u32, growonly: bool, of_ty: u32, byteview: bool) -> bool {
    if byteview {
        return if bound != NO_ID { tc_viewable(bound) } else { tc_may_be_viewed(root) };
    }
    if bound != NO_ID {
        if of_ty == NO_ID { return true; }
        if growonly { return tc_can_contain(bound, of_ty); }
        let vbase = g_tc_tmp_vis.len;
        let ok = tc_grow_shrink_contains_walk(bound, of_ty, vbase);
        if g_tc_tmp_vis.len > vbase { g_tc_tmp_vis.pop_n(g_tc_tmp_vis.len - vbase); }
        return ok;
    }
    if growonly {
        let st = tc_shrunk_type(root, NO_ID);
        return of_ty == NO_ID || st == NO_ID || tc_can_contain(st, of_ty);
    }
    return tc_grow_shrink_can_hold(root, of_ty);
}

fn tc_shrink_may_move(root: u32, bound: u32, tid: u32) -> bool {
    if tid == NO_ID { return true; }
    if bound != NO_ID { return tc_can_contain(bound, tid) || tc_can_contain(tid, bound); }
    if root == NO_ID || root == ROOT_STATIC || root >= g_tc_vars.len { return true; }
    let rty = g_tc_vars[root as i64].type_id;
    return rty == NO_ID || tc_can_contain(tc_load_type(rty), tid);
}

fn tc_different_components(a: u32, a_ep: bool, b: u32, b_exact: bool) -> bool {
    if !a_ep || !b_exact { return false; }
    if a == NO_ID || a == ROOT_STATIC || a >= g_tc_vars.len { return false; }
    if b == NO_ID || b == ROOT_STATIC || b >= g_tc_vars.len { return false; }
    let va = g_tc_vars[a as i64];
    let vb = g_tc_vars[b as i64];
    if va.comp_base == NO_ID || vb.comp_base == NO_ID { return false; }
    return va.comp_field != vb.comp_field && tc_type_eq(va.comp_base, vb.comp_base);
}

fn tc_within_depth(arr: u32, r: u32) -> bool {
    if tc_is_class_root(r) && arr != NO_ID && arr != ROOT_STATIC && arr < g_tc_vars.len {
        let avd = g_tc_vars[arr as i64];
        if avd.type_id != NO_ID && (avd.flags & VF_ISGLOBAL) == 0 && avd.owner_spec == tc_cur_spec() {
            return false;
        }
    }
    return tc_root_depth(arr) <= tc_root_depth(r);
}

fn tc_task_input_disjoint(a: u32, b: u32, bexact: bool, current: u32) -> bool {
    if !bexact || current == NO_ID { return false; }
    if a == NO_ID || a == ROOT_STATIC || a >= g_tc_vars.len { return false; }
    if b == NO_ID || b == ROOT_STATIC || b >= g_tc_vars.len { return false; }
    let va = g_tc_vars[a as i64];
    if !tc_task_input_lifetime(a, current) || (va.flags & VF_TASK_INPUT_ROOT) != 0 { return false; }
    let vb = g_tc_vars[b as i64];
    if vb.type_id == NO_ID || (vb.flags & (VF_ISGLOBAL | VF_ISPARAM | VF_TASK_INPUT_ROOT)) != 0 ||
       vb.owner_spec != current {
        return false;
    }
    if vb.comp_owner != NO_ID && vb.comp_owner < g_tc_vars.len {
        let co = g_tc_vars[vb.comp_owner as i64];
        if (co.flags & (VF_ISGLOBAL | VF_ISPARAM | VF_TASK_INPUT_ROOT)) != 0 || co.owner_spec != current {
            return false;
        }
    }
    return true;
}

fn tc_may_alias_roots(a: u32, aexact: bool, b: u32, bexact: bool, current: u32) -> u8 {
    if a == NO_ID || a == ROOT_STATIC || b == NO_ID || b == ROOT_STATIC { return AL_NO; }
    if tc_is_temp(a) || tc_is_temp(b) { return AL_NO; }
    if a == b { return AL_YES; }
    if tc_different_components(a, aexact, b, bexact) { return AL_NO; }
    let a_cls = tc_is_class_root(a);
    let b_cls = tc_is_class_root(b);
    let a_own = aexact && !a_cls && a < g_tc_vars.len && g_tc_vars[a as i64].type_id != NO_ID &&
                (g_tc_vars[a as i64].flags & VF_ISGLOBAL) == 0 && g_tc_vars[a as i64].owner_spec == current;
    let b_own = bexact && !b_cls && b < g_tc_vars.len && g_tc_vars[b as i64].type_id != NO_ID &&
                (g_tc_vars[b as i64].flags & VF_ISGLOBAL) == 0 && g_tc_vars[b as i64].owner_spec == current;
    if a_cls || b_cls {
        if a_own || b_own { return AL_NO; }
        return if a_cls && b_cls { AL_DEFER } else { AL_YES };
    }
    if tc_task_input_disjoint(a, b, bexact, current) || tc_task_input_disjoint(b, a, aexact, current) {
        return AL_NO;
    }
    if !aexact && tc_root_depth(a) >= tc_root_depth(b) { return AL_YES; }
    if !bexact && tc_root_depth(b) >= tc_root_depth(a) { return AL_YES; }
    return AL_NO;
}

fn tc_stored_later(ev_idx: i64) -> bool {
    if !g_tc_co_active { return false; }
    if ev_idx < g_tc_co_stores_base { return false; }
    let off = ev_idx - g_tc_co_stores_base;
    if off >= g_tc_co_orig_len { return false; }
    let orig = g_tc_co_origins[g_tc_co_orig_base + off];
    if orig < 0 { return false; }
    return (orig as u32) >= g_tc_co_before;
}

fn tc_shrink_roots_known(roots: TcRoots) -> bool {
    if roots.unknown { return false; }
    var i: i64 = 0;
    while i < roots.len {
        let r = tc_roots_get(roots, i).root;
        if r == ROOT_STATIC || r == NO_ID || tc_is_temp(r) { return false; }
        i += 1;
    }
    return true;
}

// ============================================================================
// Scan Vars Collection (`ShrinkScanVars`, `src/typecheck_types.h:1473`)
// ============================================================================

fn tc_collect_scan_vars(out_base: i64) {
    let nf = g_tc_frames.len;
    if nf == 0 { return; }
    let sbase = g_sh_scan_seen.len;
    var k: i64 = 0;
    while k < nf { g_sh_scan_seen.push(0); k += 1; }

    var start_fi = (nf - 1) as i32;
    while start_fi >= 0 {
        var fi = start_fi;
        while fi >= 0 && g_sh_scan_seen[sbase + fi] == 0 {
            g_sh_scan_seen[sbase + fi] = 1;
            let fr = g_tc_frames[fi as i64];
            let lim = if fi == (nf - 1) as i32 {
                g_tc_scope_vars.len as i32
            } else {
                g_tc_frames[(fi + 1) as i64].var_base
            };
            var vi = lim - 1;
            while vi >= fr.var_base {
                g_tc_tmp_vars.push(g_tc_scope_vars[vi as i64]);
                vi -= 1;
            }
            fi = if fr.isdefault { fi - 1 } else { fr.lex_frame };
        }
        if !g_tc_frames[start_fi as i64].isfunval { break; }
        start_fi -= 1;
    }

    if g_sh_scan_seen.len > sbase { g_sh_scan_seen.pop_n(g_sh_scan_seen.len - sbase); }
}

// ============================================================================
// Syntactic Liveness: `MentionsName`, `EscapingContinue`, `UsedAfter`, `ExposedLater`
// ============================================================================

fn tc_frame_of_scope(sc_idx: i32) -> i32 {
    if g_tc_frames.len == 0 { return -1; }
    var fi = (g_tc_frames.len - 1) as i32;
    while fi >= 0 {
        if g_tc_frames[fi as i64].scope_base <= sc_idx { return fi; }
        fi -= 1;
    }
    return 0;
}

fn tc_names_frame(fi: i32, target_fi: i32) -> bool {
    if target_fi < 0 { return true; }
    var cur = fi;
    var steps: i32 = 0;
    while cur >= 0 && steps < 64 {
        if cur == target_fi { return true; }
        let fr = g_tc_frames[cur as i64];
        cur = if fr.isdefault { cur - 1 } else { fr.lex_frame };
        steps += 1;
    }
    return cur >= 0;
}

fn tc_find_break_scope_sh() -> i32 {
    var i = (g_tc_scopes.len - 1) as i32;
    while i >= 0 {
        let k = g_tc_scopes[i as i64].kind;
        if k == SK_LOOP || k == SK_BLOCK { return i; }
        if k == SK_FN { return -1; }
        i -= 1;
    }
    return -1;
}

fn tc_fn_seen_add(fn_id: u32, seen_base: i64) -> bool {
    var i = seen_base;
    while i < g_sh_seen_fns.len {
        if g_sh_seen_fns[i] == fn_id { return false; }
        i += 1;
    }
    g_sh_seen_fns.push(fn_id);
    return true;
}

recursive fn tc_mentions_name_walk(nid: u32, name: AstSpan, seen_base: i64) -> bool {
    if nid == NO_ID || nid >= g_ast_nodes.len { return false; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_IDENT {
        return ast_span_eq(n.text, name);
    }
    if k == NK_INTLIT || k == NK_FLTLIT || k == NK_BOOLLIT || k == NK_STRLIT ||
       k == NK_NULLLIT || k == NK_SELFREF || k == NK_CONTINUE ||
       k == NK_STRUCTDECL || k == NK_ENUMDECL || k == NK_ALIASDECL || k == NK_CONSTQUERY {
        return false;
    }
    if k == NK_FNDECL {
        let fid = n.a;
        if fid != NO_ID && fid < g_ast_fns.len {
            let f = g_ast_fns[fid as i64];
            if f.body != NO_ID && tc_fn_seen_add(fid, seen_base) {
                if tc_mentions_name_walk(f.body, name, seen_base) { return true; }
            }
        }
        return false;
    }
    if k == NK_CALL {
        let cd = g_ast_calls[n.b as i64];
        // Check if callee names a nested function in g_tc_local_fns whose body mentions `name`
        if n.a != NO_ID && n.a < g_ast_nodes.len {
            if g_tc_local_fns.len > 0 {
                let cn = g_ast_nodes[n.a as i64];
                if cn.kind == NK_IDENT || cn.kind == NK_DOT {
                    let cname = cn.text;
                    var li: i64 = 0;
                    while li < g_tc_local_fns.len {
                        let lfid = g_tc_local_fns[li].fn_id;
                        if lfid < g_ast_fns.len {
                            let lf = g_ast_fns[lfid as i64];
                            if ast_span_eq(lf.name, cname) && lf.body != NO_ID && tc_fn_seen_add(lfid, seen_base) {
                                if tc_mentions_name_walk(lf.body, name, seen_base) { return true; }
                            }
                        }
                        li += 1;
                    }
                }
            }
            if tc_mentions_name_walk(n.a, name, seen_base) { return true; }
        }
        var ai: u32 = 0;
        while ai < cd.args_len {
            if tc_mentions_name_walk(g_ast_node_ids[(cd.args_off + ai) as i64], name, seen_base) { return true; }
            ai += 1;
        }
        if cd.trailing != NO_ID && tc_mentions_name_walk(cd.trailing, name, seen_base) { return true; }
        if cd.async_block_fn != NO_ID && cd.async_block_fn < g_ast_fns.len {
            let af = g_ast_fns[cd.async_block_fn as i64];
            if af.body != NO_ID && tc_fn_seen_add(cd.async_block_fn, seen_base) {
                if tc_mentions_name_walk(af.body, name, seen_base) { return true; }
            }
        }
        return false;
    }
    if k == NK_UNARY || k == NK_ASCAST || k == NK_DOT || k == NK_INCDEC ||
       k == NK_DEFER || k == NK_LOOPEXPR || k == NK_EARLYBLOCK || k == NK_INLINEBLOCK {
        return tc_mentions_name_walk(n.a, name, seen_base);
    }
    if k == NK_BINARY || k == NK_ASSIGN || k == NK_INDEX || k == NK_RANGEEXPR || k == NK_WHILE {
        return tc_mentions_name_walk(n.a, name, seen_base) || tc_mentions_name_walk(n.b, name, seen_base);
    }
    if k == NK_SLICEEXPR || k == NK_IFEXPR {
        return tc_mentions_name_walk(n.a, name, seen_base) ||
               tc_mentions_name_walk(n.b, name, seen_base) ||
               tc_mentions_name_walk(n.c, name, seen_base);
    }
    if k == NK_BLOCK {
        var i: u32 = 0;
        while i < n.b {
            if tc_mentions_name_walk(g_ast_node_ids[(n.a + i) as i64], name, seen_base) { return true; }
            i += 1;
        }
        return tc_mentions_name_walk(n.c, name, seen_base);
    }
    if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG0) != 0 {
            return tc_mentions_name_walk(n.a, name, seen_base) || tc_mentions_name_walk(n.b, name, seen_base);
        }
        if (n.flags & NF_FLAG1) != 0 {
            return tc_mentions_name_walk(n.c, name, seen_base);
        }
        var i: u32 = 0;
        while i < n.b {
            if tc_mentions_name_walk(g_ast_node_ids[(n.a + i) as i64], name, seen_base) { return true; }
            i += 1;
        }
        return false;
    }
    if k == NK_STRUCTLIT {
        let sd = g_ast_slits[n.b as i64];
        if sd.spread != NO_ID && tc_mentions_name_walk(sd.spread, name, seen_base) { return true; }
        var i: u32 = 0;
        while i < sd.inits_len {
            if tc_mentions_name_walk(g_ast_inits[(sd.inits_off + i) as i64].val, name, seen_base) { return true; }
            i += 1;
        }
        return false;
    }
    if k == NK_MATCHEXPR {
        if tc_mentions_name_walk(n.a, name, seen_base) { return true; }
        var i: u32 = 0;
        while i < n.c {
            let arm = g_ast_arms[(n.b + i) as i64];
            if tc_mentions_name_walk(arm.body, name, seen_base) { return true; }
            var pi: u32 = 0;
            while pi < arm.items_len {
                let it = g_ast_patitems[(arm.items_off + pi) as i64];
                if tc_mentions_name_walk(it.lo, name, seen_base) || tc_mentions_name_walk(it.hi, name, seen_base) {
                    return true;
                }
                pi += 1;
            }
            if arm.expansion != NO_ID && tc_mentions_name_walk(arm.expansion, name, seen_base) { return true; }
            i += 1;
        }
        return false;
    }
    if k == NK_FORLOOP {
        let fd = g_ast_fors[n.b as i64];
        return tc_mentions_name_walk(fd.iter, name, seen_base) || tc_mentions_name_walk(fd.body, name, seen_base);
    }
    if k == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        var i: u32 = 0;
        while i < vd.inits_len {
            if tc_mentions_name_walk(g_ast_node_ids[(vd.inits_off + i) as i64], name, seen_base) { return true; }
            i += 1;
        }
        return false;
    }
    if k == NK_BREAK {
        return tc_mentions_name_walk(n.a, name, seen_base);
    }
    if k == NK_RETURN {
        if n.a == NO_ID { return false; }
        var i: u32 = 0;
        while i < n.b {
            if tc_mentions_name_walk(g_ast_node_ids[(n.a + i) as i64], name, seen_base) { return true; }
            i += 1;
        }
        return false;
    }
    if k == NK_FUNVAL {
        let fv = g_ast_funvals[n.b as i64];
        return tc_mentions_name_walk(fv.body, name, seen_base);
    }
    if k == NK_CONSTFOR {
        let cf = g_ast_cfs[n.b as i64];
        if tc_mentions_name_walk(cf.body, name, seen_base) { return true; }
        var i: u32 = 0;
        while i < cf.inits_len {
            if tc_mentions_name_walk(g_ast_inits[(cf.inits_off + i) as i64].val, name, seen_base) { return true; }
            i += 1;
        }
        i = 0;
        while i < cf.constants_len {
            if tc_mentions_name_walk(g_ast_node_ids[(cf.constants_off + i) as i64], name, seen_base) { return true; }
            i += 1;
        }
        i = 0;
        while i < cf.arms_len {
            if tc_mentions_name_walk(g_ast_arms[(cf.arms_off + i) as i64].body, name, seen_base) { return true; }
            i += 1;
        }
        return false;
    }
    if k == NK_CONSTIF {
        var i: u32 = 0;
        while i < n.b {
            let br = g_ast_cibr[(n.a + i) as i64];
            if tc_mentions_name_walk(br.cond, name, seen_base) || tc_mentions_name_walk(br.body, name, seen_base) {
                return true;
            }
            var j: u32 = 0;
            while j < br.inits_len {
                if tc_mentions_name_walk(g_ast_inits[(br.inits_off + j) as i64].val, name, seen_base) { return true; }
                j += 1;
            }
            j = 0;
            while j < br.arms_len {
                if tc_mentions_name_walk(g_ast_arms[(br.arms_off + j) as i64].body, name, seen_base) { return true; }
                j += 1;
            }
            i += 1;
        }
        return false;
    }
    return false;
}

pure fn tc_hash12_slot(h: u32) -> i64
    ensures in_range: 0 <= result && result < 4096
{
    return (h ^ (h >> 16)) & 4095;
}

fn tc_span_hash12(sp: AstSpan) -> i64 {
    let n = sp.len as i64;
    if n == 0 { return 0; }
    let o = sp.off as i64;
    var h: u32 = (n as u32) * 0x9E3779B1;
    h = (h ^ g_ast_text[o]) * 0x85EBCA77;
    h = (h ^ g_ast_text[o + n - 1]) * 0xC2B2AE3D;
    if n > 2 { h = (h ^ g_ast_text[o + (n >> 1)]) * 0x27D4EB2D; }
    return tc_hash12_slot(h);
}

fn tc_ensure_blk_lu_tables() {
    if g_tc_blk_lu_ep.len < 131072 {
        g_tc_blk_lu_ep.resize(131072, 0);
        g_tc_blk_lu_tbl.resize(131072, -1);
        g_tc_blk_lu_span.resize(131072, AstSpan {});
    }
}

fn tc_ensure_loop_ht_tables() {
    if g_tc_loop_ht_ep.len < 131072 {
        g_tc_loop_ht_ep.resize(131072, 0);
        g_tc_loop_ht_span.resize(131072, AstSpan {});
    }
}

// Exact open-addressing AstSpan summary walker (32 depth slots x 4096 entries, max 3072 distinct idents):
// - When slot_base >= 0 (block mode): records exact max stmt index `si` per ident in g_tc_blk_lu_span/tbl
//   (slot = slot_base >> 12). On >3072 distinct idents, sets g_tc_blk_lu_exact[slot] = 0 for sound fallback.
// - When slot_base < 0 (loop mode): records exact ident set in g_tc_loop_ht_span/ep (slot = bm_base >> 2).
// Visits the exact same subtree set as tc_mentions_name_walk (used only when g_tc_local_fns.len == 0).
recursive fn tc_ident_summary_walk(nid: u32, si: i32, slot_base: i64, bm_base: i64, seen_base: i64) {
    if nid == NO_ID || nid >= g_ast_nodes.len { return; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_IDENT {
        let h = tc_span_hash12(n.text);
        if slot_base >= 0 {
            let dslot = slot_base >> 12;
            if g_tc_blk_lu_exact[dslot] != 0 {
                let bep = g_tc_blk_lu_cur_ep[dslot];
                var p = h;
                var probes: i64 = 0;
                while probes < 4096 {
                    let idx = slot_base + p;
                    if g_tc_blk_lu_ep[idx] != bep {
                        if g_tc_blk_lu_cnt[dslot] < 3072 {
                            g_tc_blk_lu_ep[idx] = bep;
                            g_tc_blk_lu_span[idx] = n.text;
                            g_tc_blk_lu_tbl[idx] = si;
                            g_tc_blk_lu_cnt[dslot] += 1;
                        } else {
                            g_tc_blk_lu_exact[dslot] = 0;
                        }
                        break;
                    }
                    if ast_span_eq(g_tc_blk_lu_span[idx], n.text) {
                        g_tc_blk_lu_tbl[idx] = si;
                        break;
                    }
                    p = (p + 1) & 4095;
                    probes += 1;
                }
            }
        } else {
            let dslot = bm_base >> 2;
            let h8 = h & 255;
            let w = bm_base + (h8 >> 6);
            g_tc_loop_bm_bits[w] = g_tc_loop_bm_bits[w] | ((1 as u64) << ((h8 & 63) as u64));
            if g_tc_loop_bm_exact[dslot] != 0 {
                let lbase = dslot * 4096;
                let lep = g_tc_loop_ht_cur_ep[dslot];
                var p = h;
                var probes: i64 = 0;
                while probes < 4096 {
                    let idx = lbase + p;
                    if g_tc_loop_ht_ep[idx] != lep {
                        if g_tc_loop_bm_cnt[dslot] < 3072 {
                            g_tc_loop_ht_ep[idx] = lep;
                            g_tc_loop_ht_span[idx] = n.text;
                            g_tc_loop_bm_cnt[dslot] += 1;
                        } else {
                            g_tc_loop_bm_exact[dslot] = 0;
                        }
                        break;
                    }
                    if ast_span_eq(g_tc_loop_ht_span[idx], n.text) { break; }
                    p = (p + 1) & 4095;
                    probes += 1;
                }
            }
        }
        return;
    }
    if k == NK_INTLIT || k == NK_FLTLIT || k == NK_BOOLLIT || k == NK_STRLIT ||
       k == NK_NULLLIT || k == NK_SELFREF || k == NK_CONTINUE ||
       k == NK_STRUCTDECL || k == NK_ENUMDECL || k == NK_ALIASDECL || k == NK_CONSTQUERY {
        return;
    }
    if k == NK_FNDECL {
        let fid = n.a;
        if fid != NO_ID && fid < g_ast_fns.len {
            let f = g_ast_fns[fid as i64];
            if f.body != NO_ID && tc_fn_seen_add(fid, seen_base) {
                tc_ident_summary_walk(f.body, si, slot_base, bm_base, seen_base);
            }
        }
        return;
    }
    if k == NK_CALL {
        let cd = g_ast_calls[n.b as i64];
        tc_ident_summary_walk(n.a, si, slot_base, bm_base, seen_base);
        var ai: u32 = 0;
        while ai < cd.args_len {
            tc_ident_summary_walk(g_ast_node_ids[(cd.args_off + ai) as i64], si, slot_base, bm_base, seen_base);
            ai += 1;
        }
        if cd.trailing != NO_ID { tc_ident_summary_walk(cd.trailing, si, slot_base, bm_base, seen_base); }
        if cd.async_block_fn != NO_ID && cd.async_block_fn < g_ast_fns.len {
            let af = g_ast_fns[cd.async_block_fn as i64];
            if af.body != NO_ID && tc_fn_seen_add(cd.async_block_fn, seen_base) {
                tc_ident_summary_walk(af.body, si, slot_base, bm_base, seen_base);
            }
        }
        return;
    }
    if k == NK_UNARY || k == NK_ASCAST || k == NK_DOT || k == NK_INCDEC ||
       k == NK_DEFER || k == NK_LOOPEXPR || k == NK_EARLYBLOCK || k == NK_INLINEBLOCK || k == NK_BREAK {
        tc_ident_summary_walk(n.a, si, slot_base, bm_base, seen_base);
        return;
    }
    if k == NK_BINARY || k == NK_ASSIGN || k == NK_INDEX || k == NK_RANGEEXPR || k == NK_WHILE {
        tc_ident_summary_walk(n.a, si, slot_base, bm_base, seen_base);
        tc_ident_summary_walk(n.b, si, slot_base, bm_base, seen_base);
        return;
    }
    if k == NK_SLICEEXPR || k == NK_IFEXPR {
        tc_ident_summary_walk(n.a, si, slot_base, bm_base, seen_base);
        tc_ident_summary_walk(n.b, si, slot_base, bm_base, seen_base);
        tc_ident_summary_walk(n.c, si, slot_base, bm_base, seen_base);
        return;
    }
    if k == NK_BLOCK {
        var i: u32 = 0;
        while i < n.b {
            tc_ident_summary_walk(g_ast_node_ids[(n.a + i) as i64], si, slot_base, bm_base, seen_base);
            i += 1;
        }
        tc_ident_summary_walk(n.c, si, slot_base, bm_base, seen_base);
        return;
    }
    if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG0) != 0 {
            tc_ident_summary_walk(n.a, si, slot_base, bm_base, seen_base);
            tc_ident_summary_walk(n.b, si, slot_base, bm_base, seen_base);
            return;
        }
        if (n.flags & NF_FLAG1) != 0 {
            tc_ident_summary_walk(n.c, si, slot_base, bm_base, seen_base);
            return;
        }
        var i: u32 = 0;
        while i < n.b {
            tc_ident_summary_walk(g_ast_node_ids[(n.a + i) as i64], si, slot_base, bm_base, seen_base);
            i += 1;
        }
        return;
    }
    if k == NK_STRUCTLIT {
        let sd = g_ast_slits[n.b as i64];
        if sd.spread != NO_ID { tc_ident_summary_walk(sd.spread, si, slot_base, bm_base, seen_base); }
        var i: u32 = 0;
        while i < sd.inits_len {
            tc_ident_summary_walk(g_ast_inits[(sd.inits_off + i) as i64].val, si, slot_base, bm_base, seen_base);
            i += 1;
        }
        return;
    }
    if k == NK_MATCHEXPR {
        tc_ident_summary_walk(n.a, si, slot_base, bm_base, seen_base);
        var i: u32 = 0;
        while i < n.c {
            let arm = g_ast_arms[(n.b + i) as i64];
            tc_ident_summary_walk(arm.body, si, slot_base, bm_base, seen_base);
            var pi: u32 = 0;
            while pi < arm.items_len {
                let it = g_ast_patitems[(arm.items_off + pi) as i64];
                tc_ident_summary_walk(it.lo, si, slot_base, bm_base, seen_base);
                tc_ident_summary_walk(it.hi, si, slot_base, bm_base, seen_base);
                pi += 1;
            }
            if arm.expansion != NO_ID { tc_ident_summary_walk(arm.expansion, si, slot_base, bm_base, seen_base); }
            i += 1;
        }
        return;
    }
    if k == NK_FORLOOP {
        let fd = g_ast_fors[n.b as i64];
        tc_ident_summary_walk(fd.iter, si, slot_base, bm_base, seen_base);
        tc_ident_summary_walk(fd.body, si, slot_base, bm_base, seen_base);
        return;
    }
    if k == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        var i: u32 = 0;
        while i < vd.inits_len {
            tc_ident_summary_walk(g_ast_node_ids[(vd.inits_off + i) as i64], si, slot_base, bm_base, seen_base);
            i += 1;
        }
        return;
    }
    if k == NK_RETURN {
        if n.a == NO_ID { return; }
        var i: u32 = 0;
        while i < n.b {
            tc_ident_summary_walk(g_ast_node_ids[(n.a + i) as i64], si, slot_base, bm_base, seen_base);
            i += 1;
        }
        return;
    }
    if k == NK_FUNVAL {
        tc_ident_summary_walk(g_ast_funvals[n.b as i64].body, si, slot_base, bm_base, seen_base);
        return;
    }
    if k == NK_CONSTFOR {
        let cf = g_ast_cfs[n.b as i64];
        tc_ident_summary_walk(cf.body, si, slot_base, bm_base, seen_base);
        var i: u32 = 0;
        while i < cf.inits_len {
            tc_ident_summary_walk(g_ast_inits[(cf.inits_off + i) as i64].val, si, slot_base, bm_base, seen_base);
            i += 1;
        }
        i = 0;
        while i < cf.constants_len {
            tc_ident_summary_walk(g_ast_node_ids[(cf.constants_off + i) as i64], si, slot_base, bm_base, seen_base);
            i += 1;
        }
        i = 0;
        while i < cf.arms_len {
            tc_ident_summary_walk(g_ast_arms[(cf.arms_off + i) as i64].body, si, slot_base, bm_base, seen_base);
            i += 1;
        }
        return;
    }
    if k == NK_CONSTIF {
        var i: u32 = 0;
        while i < n.b {
            let br = g_ast_cibr[(n.a + i) as i64];
            tc_ident_summary_walk(br.cond, si, slot_base, bm_base, seen_base);
            tc_ident_summary_walk(br.body, si, slot_base, bm_base, seen_base);
            var j: u32 = 0;
            while j < br.inits_len {
                tc_ident_summary_walk(g_ast_inits[(br.inits_off + j) as i64].val, si, slot_base, bm_base, seen_base);
                j += 1;
            }
            j = 0;
            while j < br.arms_len {
                tc_ident_summary_walk(g_ast_arms[(br.arms_off + j) as i64].body, si, slot_base, bm_base, seen_base);
                j += 1;
            }
            i += 1;
        }
        return;
    }
}

fn tc_blk_ensure_summary(depth_idx: i64, blk_node: u32) {
    let slot = depth_idx & 31;
    if g_tc_blk_lu_node[slot] == blk_node { return; }
    tc_ensure_blk_lu_tables();
    let base = slot * 4096;
    g_tc_blk_lu_node[slot] = blk_node;
    g_tc_blk_lu_exact[slot] = 1;
    g_tc_blk_has_defer[slot] = 0;
    g_tc_blk_lu_cnt[slot] = 0;
    g_tc_blk_lu_epoch += 1;
    if g_tc_blk_lu_epoch == 0 {
        var zi: i64 = 0;
        while zi < 131072 { g_tc_blk_lu_ep[zi] = 0; zi += 1; }
        g_tc_blk_lu_epoch = 1;
    }
    g_tc_blk_lu_cur_ep[slot] = g_tc_blk_lu_epoch;
    let bn = g_ast_nodes[blk_node as i64];
    let sbase = g_sh_seen_fns.len;
    var si: u32 = 0;
    while si < bn.b {
        let st_i = g_ast_node_ids[(bn.a + si) as i64];
        if g_ast_nodes[st_i as i64].kind == NK_DEFER { g_tc_blk_has_defer[slot] = 1; }
        tc_ident_summary_walk(st_i, si as i32, base, 0, sbase);
        if g_sh_seen_fns.len > sbase { g_sh_seen_fns.pop_n(g_sh_seen_fns.len - sbase); }
        si += 1;
    }
    if bn.c != NO_ID {
        tc_ident_summary_walk(bn.c, bn.b as i32, base, 0, sbase);
        if g_sh_seen_fns.len > sbase { g_sh_seen_fns.pop_n(g_sh_seen_fns.len - sbase); }
    }
}

fn tc_blk_last_use_exact(depth_idx: i64, blk_node: u32, name: AstSpan, h: i64) -> i32, bool {
    let slot = depth_idx & 31;
    let base = slot * 4096;
    tc_blk_ensure_summary(depth_idx, blk_node);
    if g_tc_blk_lu_exact[slot] == 0 {
        return g_ast_nodes[blk_node as i64].b as i32, false;
    }
    let bep = g_tc_blk_lu_cur_ep[slot];
    var p = h;
    var probes: i64 = 0;
    while probes < 4096 {
        let idx = base + p;
        if g_tc_blk_lu_ep[idx] != bep { return -1, true; }
        if ast_span_eq(g_tc_blk_lu_span[idx], name) { return g_tc_blk_lu_tbl[idx], true; }
        p = (p + 1) & 4095;
        probes += 1;
    }
    return -1, true;
}

fn tc_loop_mentions_exact(loop_idx: i64, loop_node: u32, name: AstSpan, h: i64) -> bool, bool {
    let slot = loop_idx & 31;
    let base = slot * 4;
    let lbase = slot * 4096;
    if g_tc_loop_bm_node[slot] != loop_node {
        tc_ensure_loop_ht_tables();
        g_tc_loop_bm_node[slot] = loop_node;
        g_tc_loop_bm_exact[slot] = 1;
        g_tc_loop_bm_cnt[slot] = 0;
        g_tc_loop_ht_epoch += 1;
        if g_tc_loop_ht_epoch == 0 {
            var zi: i64 = 0;
            while zi < 131072 { g_tc_loop_ht_ep[zi] = 0; zi += 1; }
            g_tc_loop_ht_epoch = 1;
        }
        g_tc_loop_ht_cur_ep[slot] = g_tc_loop_ht_epoch;
        g_tc_loop_bm_bits[base] = 0;
        g_tc_loop_bm_bits[base + 1] = 0;
        g_tc_loop_bm_bits[base + 2] = 0;
        g_tc_loop_bm_bits[base + 3] = 0;
        let sbase = g_sh_seen_fns.len;
        tc_ident_summary_walk(loop_node, 0, -1, base, sbase);
        if g_sh_seen_fns.len > sbase { g_sh_seen_fns.pop_n(g_sh_seen_fns.len - sbase); }
    }
    if g_tc_loop_bm_exact[slot] != 0 {
        let lep = g_tc_loop_ht_cur_ep[slot];
        var p = h;
        var probes: i64 = 0;
        while probes < 4096 {
            let idx = lbase + p;
            if g_tc_loop_ht_ep[idx] != lep { return false, true; }
            if ast_span_eq(g_tc_loop_ht_span[idx], name) { return true, true; }
            p = (p + 1) & 4095;
            probes += 1;
        }
        return false, true;
    }
    let h8 = h & 255;
    let may = (g_tc_loop_bm_bits[base + (h8 >> 6)] & ((1 as u64) << ((h8 & 63) as u64))) != 0;
    return may, false;
}

fn tc_mentions_name(nid: u32, name: AstSpan) -> bool {
    let sbase = g_sh_seen_fns.len;
    let ok = tc_mentions_name_walk(nid, name, sbase);
    if g_sh_seen_fns.len > sbase { g_sh_seen_fns.pop_n(g_sh_seen_fns.len - sbase); }
    return ok;
}

recursive fn tc_escaping_continue(nid: u32) -> bool {
    if nid == NO_ID || nid >= g_ast_nodes.len { return false; }
    let ni = nid as i64;
    if ni < g_tc_esccont.len {
        let cv = g_tc_esccont[ni];
        if cv != 0 { return cv == 2; }
    }
    let n = g_ast_nodes[ni];
    let k = n.kind;
    var res = false;
    if k == NK_FNDECL || k == NK_FUNVAL || k == NK_LOOPEXPR {
        res = false;
    } else if k == NK_CONTINUE {
        res = true;
    } else if k == NK_WHILE {
        res = tc_escaping_continue(n.a);
    } else if k == NK_FORLOOP {
        res = tc_escaping_continue(g_ast_fors[n.b as i64].iter);
    } else if k == NK_BLOCK {
        var i: u32 = 0;
        while i < n.b {
            if tc_escaping_continue(g_ast_node_ids[(n.a + i) as i64]) { res = true; break; }
            i += 1;
        }
        if !res { res = tc_escaping_continue(n.c); }
    } else if k == NK_IFEXPR {
        res = tc_escaping_continue(n.a) || tc_escaping_continue(n.b) || tc_escaping_continue(n.c);
    } else if k == NK_MATCHEXPR {
        res = tc_escaping_continue(n.a);
        if !res {
            var i: u32 = 0;
            while i < n.c {
                if tc_escaping_continue(g_ast_arms[(n.b + i) as i64].body) { res = true; break; }
                i += 1;
            }
        }
    } else if k == NK_EARLYBLOCK || k == NK_INLINEBLOCK || k == NK_DEFER || k == NK_UNARY || k == NK_DOT || k == NK_ASCAST || k == NK_BREAK {
        res = tc_escaping_continue(n.a);
    } else if k == NK_BINARY || k == NK_ASSIGN || k == NK_INDEX || k == NK_RANGEEXPR {
        res = tc_escaping_continue(n.a) || tc_escaping_continue(n.b);
    } else if k == NK_SLICEEXPR {
        res = tc_escaping_continue(n.a) || tc_escaping_continue(n.b) || tc_escaping_continue(n.c);
    } else if k == NK_RETURN {
        var i: u32 = 0;
        while i < n.b {
            if tc_escaping_continue(g_ast_node_ids[(n.a + i) as i64]) { res = true; break; }
            i += 1;
        }
    } else if k == NK_STRUCTLIT {
        let sd = g_ast_slits[n.b as i64];
        res = tc_escaping_continue(sd.spread);
        if !res {
            var i: u32 = 0;
            while i < sd.inits_len {
                if tc_escaping_continue(g_ast_inits[(sd.inits_off + i) as i64].val) { res = true; break; }
                i += 1;
            }
        }
    } else if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG1) != 0 {
            res = tc_escaping_continue(n.c);
        } else if (n.flags & NF_FLAG0) != 0 {
            res = tc_escaping_continue(n.a) || tc_escaping_continue(n.b);
        } else {
            var i: u32 = 0;
            while i < n.b {
                if tc_escaping_continue(g_ast_node_ids[(n.a + i) as i64]) { res = true; break; }
                i += 1;
            }
        }
    } else if k == NK_CONSTFOR {
        if ni < g_tc_naux.len && g_tc_naux[ni] != NO_ID {
            res = tc_escaping_continue(g_tc_naux[ni]);
        } else {
            let cf = g_ast_cfs[n.b as i64];
            res = tc_escaping_continue(cf.body);
            var i: u32 = 0;
            while !res && i < cf.inits_len {
                if tc_escaping_continue(g_ast_inits[(cf.inits_off + i) as i64].val) { res = true; }
                i += 1;
            }
            i = 0;
            while !res && i < cf.arms_len {
                if tc_escaping_continue(g_ast_arms[(cf.arms_off + i) as i64].body) { res = true; }
                i += 1;
            }
        }
    } else if k == NK_CONSTIF {
        if ni < g_tc_naux.len && g_tc_naux[ni] != NO_ID {
            res = tc_escaping_continue(g_tc_naux[ni]);
        } else {
            var i: u32 = 0;
            while !res && i < n.b {
                let br = g_ast_cibr[(n.a + i) as i64];
                if tc_escaping_continue(br.cond) || tc_escaping_continue(br.body) { res = true; break; }
                var j: u32 = 0;
                while !res && j < br.inits_len {
                    if tc_escaping_continue(g_ast_inits[(br.inits_off + j) as i64].val) { res = true; }
                    j += 1;
                }
                j = 0;
                while !res && j < br.arms_len {
                    if tc_escaping_continue(g_ast_arms[(br.arms_off + j) as i64].body) { res = true; }
                    j += 1;
                }
                i += 1;
            }
        }
    } else if k == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        var i: u32 = 0;
        while i < vd.inits_len {
            if tc_escaping_continue(g_ast_node_ids[(vd.inits_off + i) as i64]) { res = true; break; }
            i += 1;
        }
    } else if k == NK_CALL {
        let cd = g_ast_calls[n.b as i64];
        res = tc_escaping_continue(n.a);
        if !res {
            var i: u32 = 0;
            while i < cd.args_len {
                if tc_escaping_continue(g_ast_node_ids[(cd.args_off + i) as i64]) { res = true; break; }
                i += 1;
            }
        }
    }
    if ni >= g_tc_esccont.len {
        let target = g_ast_nodes.len;
        while g_tc_esccont.len < target { g_tc_esccont.push(0); }
    }
    if ni < g_tc_esccont.len { g_tc_esccont[ni] = if res { 2 } else { 1 }; }
    return res;
}

fn tc_used_after(vid_in: u32) -> bool {
    var vid = vid_in;
    if vid == NO_ID || vid == ROOT_STATIC || vid >= g_tc_vars.len { return false; }
    if g_tc_vars[vid as i64].comp_owner != NO_ID && g_tc_vars[vid as i64].type_id != NO_ID {
        vid = g_tc_vars[vid as i64].comp_owner;
    }
    let vd = g_tc_vars[vid as i64];
    let vname = vd.name;
    let vdepth = vd.depth;
    let vframe = tc_frame_of_scope(vdepth - 1);

    // 1. LaterOperands in current frame/statement
    var li = g_tc_later_base;
    while li < g_tc_later.len {
        let le = g_tc_later[li];
        if tc_names_frame(le.frame_idx, vframe) && tc_mentions_name(le.node, vname) {
            return true;
        }
        li += 1;
    }

    // 2. Check for early `return` / `break` in innermost block cutting off later scopes
    var cut = g_tc_scopes.len as i32;
    var exit_at: u32 = 0xFFFFFFFF;
    if g_tc_block_pos.len > 0 {
        let bp = g_tc_block_pos[g_tc_block_pos.len - 1];
        let bn = g_ast_nodes[bp.blk_node as i64];
        let fr_idx = (g_tc_frames.len - 1) as i32;
        if bp.scope_idx == (g_tc_scopes.len - 1) as i32 && tc_frame_of_scope(bp.scope_idx) == fr_idx &&
           bp.idx < bn.b && !tc_escaping_continue(g_ast_node_ids[(bn.a + bp.idx) as i64]) {
            var si = bp.idx + 1;
            while si <= bn.b {
                let s = if si < bn.b { g_ast_node_ids[(bn.a + si) as i64] } else { bn.c };
                if s == NO_ID || tc_escaping_continue(s) { break; }
                let sk = g_ast_nodes[s as i64].kind;
                let to = if sk == NK_RETURN { g_tc_frames[fr_idx as i64].scope_base }
                         else if sk == NK_BREAK { tc_find_break_scope_sh() }
                         else { -1 };
                if to >= 0 {
                    cut = to;
                    exit_at = si;
                    break;
                }
                si += 1;
            }
        }
    }

    // 3. Enclosing loops before `cut`: next iteration re-runs the whole loop body
    let use_sum = g_tc_local_fns.len == 0;
    let vh = if use_sum { tc_span_hash12(vname) } else { 0 };
    var sci:    i32 = 0;
    var loop_d: i64 = 0;
    while sci < (g_tc_scopes.len as i32) && sci < cut {
        let sc = g_tc_scopes[sci as i64];
        if sc.kind == SK_LOOP && sc.node_id != NO_ID {
            let ln = g_ast_nodes[sc.node_id as i64];
            if ln.kind == NK_FORLOOP {
                if g_tc_nsym[sc.node_id as i64] == vid { return true; }
                if ln.b < g_tc_for_idx.len && g_tc_for_idx[ln.b as i64] == vid { return true; }
            }
            if vdepth <= sci && tc_names_frame(tc_frame_of_scope(sci), vframe) {
                if use_sum {
                    let hit, exact = tc_loop_mentions_exact(loop_d, sc.node_id, vname, vh);
                    if exact {
                        if hit { return true; }
                    } else if hit && tc_mentions_name(sc.node_id, vname) {
                        return true;
                    }
                } else if tc_mentions_name(sc.node_id, vname) {
                    return true;
                }
            }
            loop_d += 1;
        }
        sci += 1;
    }

    // 4. Remaining statements and tails in open blocks at or inside `v`'s scope
    var bpi: i64 = 0;
    while bpi < g_tc_block_pos.len {
        let bp = g_tc_block_pos[bpi];
        if bp.scope_idx < vdepth - 1 {
            bpi += 1;
            continue;
        }
        let fi = tc_frame_of_scope(bp.scope_idx);
        let names_ok = tc_names_frame(fi, vframe);
        if !names_ok {
            bpi += 1;
            continue;
        }
        let fr = g_tc_frames[fi as i64];
        // A function value body may be invoked again by its caller
        if fr.isfunval && !fr.isdefault &&
           (bp.scope_idx == fr.scope_base || bp.scope_idx == fr.scope_base + 1) &&
           vdepth - 1 < bp.scope_idx && tc_mentions_name(bp.blk_node, vname) {
            return true;
        }
        let bn = g_ast_nodes[bp.blk_node as i64];
        let can_blk_sum = use_sum && (bn.b >= 2 || (bn.b == 1 && bn.c != NO_ID));
        if can_blk_sum { tc_blk_ensure_summary(bpi, bp.blk_node); }
        // Earlier defers in this open block execute in LIFO order at scope exit (even across early return/break).
        if !can_blk_sum || g_tc_blk_has_defer[bpi & 31] != 0 {
            var di: u32 = 0;
            let d_lim = if bp.idx < bn.b { bp.idx } else { bn.b };
            while di < d_lim {
                let dst = g_ast_node_ids[(bn.a + di) as i64];
                if g_ast_nodes[dst as i64].kind == NK_DEFER && tc_mentions_name(dst, vname) {
                    return true;
                }
                di += 1;
            }
        }
        let is_last = bpi == g_tc_block_pos.len - 1;
        let exits = is_last && exit_at != 0xFFFFFFFF;
        if bp.scope_idx >= cut && !exits {
            bpi += 1;
            continue;
        }
        var end_i = if exits && exit_at + 1 < bn.b { exit_at + 1 } else { bn.b };
        var check_tail = (!exits || exit_at == bn.b) && bp.idx < bn.b && bn.c != NO_ID;
        if can_blk_sum {
            let lu, exact = tc_blk_last_use_exact(bpi, bp.blk_node, vname, vh);
            if lu <= (bp.idx as i32) {
                bpi += 1;
                continue;
            }
            if exact && (!exits || lu <= (exit_at as i32)) {
                return true;
            }
            let lu_end = (lu as u32) + 1;
            if lu_end < end_i { end_i = lu_end; }
            if lu < (bn.b as i32) { check_tail = false; }
        }
        var si = bp.idx + 1;
        while si < end_i {
            let st_id = g_ast_node_ids[(bn.a + si) as i64];
            if tc_mentions_name(st_id, vname) { return true; }
            si += 1;
        }
        if check_tail && tc_mentions_name(bn.c, vname) { return true; }
        bpi += 1;
    }
    return false;
}

fn tc_exposed_field_type(nid: u32, vname: AstSpan, vty: u32) -> u32 {
    if nid == NO_ID || vty == NO_ID { return NO_ID; }
    let dbase = g_sh_dot_names.len;
    var cur = nid;
    while cur != NO_ID && cur < g_ast_nodes.len && g_ast_nodes[cur as i64].kind == NK_DOT &&
          g_ast_nodes[cur as i64].a != NO_ID && g_ast_nodes[cur as i64].c == NO_ID {
        g_sh_dot_names.push(g_ast_nodes[cur as i64].text);
        cur = g_ast_nodes[cur as i64].a;
    }
    var res = NO_ID;
    if g_sh_dot_names.len > dbase && cur != NO_ID && cur < g_ast_nodes.len &&
       g_ast_nodes[cur as i64].kind == NK_IDENT && ast_span_eq(g_ast_nodes[cur as i64].text, vname) {
        var t = vty;
        var ok = true;
        var di = g_sh_dot_names.len - 1;
        while di >= dbase {
            if t == NO_ID { ok = false; break; }
            if g_ast_types[t as i64].kind == TY_REF { t = g_ast_types[t as i64].sub; }
            if t == NO_ID || g_ast_types[t as i64].kind != TY_STRUCT { ok = false; break; }
            let si = tc_get_struct_inst(t);
            if si == NO_ID || tc_stopped() { ok = false; break; }
            let inst = g_tc_sinsts[si as i64];
            let st = g_ast_structs[inst.st_id as i64];
            var ft = NO_ID;
            var fi: u32 = 0;
            while fi < st.fields_len && fi < inst.ftypes_len {
                if !g_ast_fields[(st.fields_off + fi) as i64].is_pad &&
                   ast_span_eq(g_ast_fields[(st.fields_off + fi) as i64].name, g_sh_dot_names[di]) {
                    ft = g_tc_type_ids[(inst.ftypes_off + fi) as i64];
                    break;
                }
                fi += 1;
            }
            if ft == NO_ID { ok = false; break; }
            t = ft;
            di -= 1;
        }
        if ok { res = t; }
    }
    if g_sh_dot_names.len > dbase { g_sh_dot_names.pop_n(g_sh_dot_names.len - dbase); }
    return res;
}

// Single-pass 3-state exposure walk: 0=not mentioned, 1=mentioned via non-ref field only, 2=exposes plain ref.
recursive fn tc_node_exposes_walk(nid: u32, vname: AstSpan, vty: u32) -> i32 {
    if nid == NO_ID || nid >= g_ast_nodes.len { return 0; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_IDENT { return if ast_span_eq(n.text, vname) { 2 } else { 0 }; }
    if k == NK_INTLIT || k == NK_FLTLIT || k == NK_BOOLLIT || k == NK_STRLIT ||
       k == NK_NULLLIT || k == NK_SELFREF || k == NK_CONTINUE ||
       k == NK_STRUCTDECL || k == NK_ENUMDECL || k == NK_ALIASDECL || k == NK_CONSTQUERY {
        return 0;
    }
    if k == NK_DOT {
        let ft = tc_exposed_field_type(nid, vname, vty);
        if ft != NO_ID { return if tc_holds_plain_ref(ft) { 2 } else { 1 }; }
        return tc_node_exposes_walk(n.a, vname, vty);
    }
    if k == NK_CALL {
        let cd = g_ast_calls[n.b as i64];
        var inchild = false;
        if n.a != NO_ID {
            let r = tc_node_exposes_walk(n.a, vname, vty);
            if r == 2 { return 2; }
            if r == 1 { inchild = true; }
        }
        var ai: u32 = 0;
        while ai < cd.args_len {
            let r = tc_node_exposes_walk(g_ast_node_ids[(cd.args_off + ai) as i64], vname, vty);
            if r == 2 { return 2; }
            if r == 1 { inchild = true; }
            ai += 1;
        }
        if cd.trailing != NO_ID {
            let r = tc_node_exposes_walk(cd.trailing, vname, vty);
            if r == 2 { return 2; }
            if r == 1 { inchild = true; }
        }
        if inchild { return 1; }
        if g_tc_local_fns.len > 0 || cd.async_block_fn != NO_ID {
            if tc_mentions_name(nid, vname) { return 2; }
        }
        return 0;
    }
    if k == NK_UNARY || k == NK_ASCAST || k == NK_INCDEC ||
       k == NK_DEFER || k == NK_LOOPEXPR || k == NK_EARLYBLOCK || k == NK_INLINEBLOCK {
        return tc_node_exposes_walk(n.a, vname, vty);
    }
    if k == NK_BINARY || k == NK_ASSIGN || k == NK_INDEX || k == NK_RANGEEXPR || k == NK_WHILE {
        let a = tc_node_exposes_walk(n.a, vname, vty);
        if a == 2 { return 2; }
        let b = tc_node_exposes_walk(n.b, vname, vty);
        if b == 2 { return 2; }
        return if a != 0 || b != 0 { 1 } else { 0 };
    }
    if k == NK_SLICEEXPR || k == NK_IFEXPR {
        let a = tc_node_exposes_walk(n.a, vname, vty);
        if a == 2 { return 2; }
        let b = tc_node_exposes_walk(n.b, vname, vty);
        if b == 2 { return 2; }
        let c = tc_node_exposes_walk(n.c, vname, vty);
        if c == 2 { return 2; }
        return if a != 0 || b != 0 || c != 0 { 1 } else { 0 };
    }
    if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG0) != 0 {
            let a = tc_node_exposes_walk(n.a, vname, vty);
            if a == 2 { return 2; }
            let b = tc_node_exposes_walk(n.b, vname, vty);
            if b == 2 { return 2; }
            return if a != 0 || b != 0 { 1 } else { 0 };
        }
        if (n.flags & NF_FLAG1) != 0 { return tc_node_exposes_walk(n.c, vname, vty); }
        var seen1 = false;
        var i: u32 = 0;
        while i < n.b {
            let r = tc_node_exposes_walk(g_ast_node_ids[(n.a + i) as i64], vname, vty);
            if r == 2 { return 2; }
            if r == 1 { seen1 = true; }
            i += 1;
        }
        return if seen1 { 1 } else { 0 };
    }
    if k == NK_STRUCTLIT {
        let sd = g_ast_slits[n.b as i64];
        var seen1 = false;
        if sd.spread != NO_ID {
            let r = tc_node_exposes_walk(sd.spread, vname, vty);
            if r == 2 { return 2; }
            if r == 1 { seen1 = true; }
        }
        var i: u32 = 0;
        while i < sd.inits_len {
            let r = tc_node_exposes_walk(g_ast_inits[(sd.inits_off + i) as i64].val, vname, vty);
            if r == 2 { return 2; }
            if r == 1 { seen1 = true; }
            i += 1;
        }
        return if seen1 { 1 } else { 0 };
    }
    if k == NK_BLOCK {
        var seen1 = false;
        var i: u32 = 0;
        while i < n.b {
            let r = tc_node_exposes_walk(g_ast_node_ids[(n.a + i) as i64], vname, vty);
            if r == 2 { return 2; }
            if r == 1 { seen1 = true; }
            i += 1;
        }
        let rc = tc_node_exposes_walk(n.c, vname, vty);
        if rc == 2 { return 2; }
        return if seen1 || rc == 1 { 1 } else { 0 };
    }
    return if tc_mentions_name(nid, vname) { 2 } else { 0 };
}

fn tc_node_exposes(nid: u32, vname: AstSpan, vty: u32) -> bool {
    return tc_node_exposes_walk(nid, vname, vty) == 2;
}

fn tc_exposed_later(vid: u32) -> bool {
    if vid == NO_ID || vid == ROOT_STATIC || vid >= g_tc_vars.len { return false; }
    let vd = g_tc_vars[vid as i64];
    let vframe = tc_frame_of_scope(vd.depth - 1);
    var li = g_tc_later_base;
    while li < g_tc_later.len {
        let le = g_tc_later[li];
        if tc_names_frame(le.frame_idx, vframe) && tc_node_exposes(le.node, vd.name, vd.type_id) {
            return true;
        }
        li += 1;
    }
    return false;
}

// ============================================================================
// Holder Emptying Kills (`KillPath`, `NoteKill`, `KilledFor`, `CallMayWrite`)
// ============================================================================

recursive fn tc_kill_path_walk(nid: u32) -> u32 {
    if nid == NO_ID || nid >= g_ast_nodes.len { return NO_ID; }
    let n = g_ast_nodes[nid as i64];
    if n.kind == NK_IDENT {
        let vid = g_tc_nsym[nid as i64];
        if vid == NO_ID || vid >= g_tc_vars.len { return NO_ID; }
        let vd = g_tc_vars[vid as i64];
        if (vd.flags & (VF_ISGLOBAL | VF_ISTEMP)) != 0 || vd.type_id == NO_ID { return NO_ID; }
        if tc_is_ref_or_slice(vd.type_id) &&
           (g_ast_types[vd.type_id as i64].kind != TY_REF || (vd.flags & VF_ISVAR) != 0) {
            return NO_ID;
        }
        g_tc_msg2.clear();
        return vid;
    }
    if n.kind == NK_DOT && n.a != NO_ID && n.c == NO_ID {
        let oty = tc_get_node_ty(n.a);
        if oty == NO_ID { return NO_ID; }
        let ot = g_ast_types[oty as i64];
        var base = NO_ID;
        if ot.kind == TY_REF {
            if g_ast_nodes[n.a as i64].kind != NK_IDENT { return NO_ID; }
            base = tc_kill_path_walk(n.a);
        } else if ot.kind == TY_STRUCT {
            base = tc_kill_path_walk(n.a);
        } else {
            return NO_ID;
        }
        if base == NO_ID { return NO_ID; }
        g_tc_msg2.append(".");
        g_tc_msg2.append(ast_str(n.text));
        return base;
    }
    return NO_ID;
}

fn tc_note_kill(lval_nid: u32, loc: TcRoots, target_ty: u32, v: TcVal, kill_at: u32) {
    if target_ty == NO_ID || !tc_holds_plain_ref(target_ty) { return; }
    let held = tc_contents_of(v);
    if !tc_roots_only_static(held) || held.unknown || !tc_roots_exact(loc) { return; }
    let container = tc_roots_root(loc);
    if container == NO_ID || container == ROOT_STATIC || container >= g_tc_vars.len { return; }
    let cvd = g_tc_vars[container as i64];
    if (cvd.flags & (VF_ISGLOBAL | VF_ISTEMP)) != 0 { return; }
    let base = tc_kill_path_walk(lval_nid);
    if base == NO_ID { return; }
    let bvd = g_tc_vars[base as i64];
    if bvd.type_id != NO_ID && !tc_is_ref_or_slice(bvd.type_id) && base != container { return; }
    let path_sp = if g_tc_msg2.len > 0 { ast_text_add(g_tc_msg2[..]) } else { AstSpan {} };
    // Replace existing matching kill in current frame
    var ki = g_tc_kills_base;
    while ki < g_tc_kills.len {
        let k = g_tc_kills[ki];
        if k.container == container && k.base == base && ast_span_eq(k.path, path_sp) {
            g_tc_kills[ki].at = kill_at;
            return;
        }
        ki += 1;
    }
    g_tc_kills.push(TcKill { container: container, base: base, path: path_sp, at: kill_at });
}

fn tc_note_kill_clear(recv_nid: u32, loc: TcRoots, elem_ty: u32, kill_at: u32) {
    if elem_ty == NO_ID || !tc_holds_plain_ref(elem_ty) || !tc_roots_exact(loc) { return; }
    let container = tc_roots_root(loc);
    if container == NO_ID || container == ROOT_STATIC || container >= g_tc_vars.len { return; }
    let cvd = g_tc_vars[container as i64];
    if (cvd.flags & (VF_ISGLOBAL | VF_ISTEMP)) != 0 { return; }
    let base = tc_kill_path_walk(recv_nid);
    if base == NO_ID { return; }
    let bvd = g_tc_vars[base as i64];
    if bvd.type_id != NO_ID && !tc_is_ref_or_slice(bvd.type_id) && base != container { return; }
    let path_sp = if g_tc_msg2.len > 0 { ast_text_add(g_tc_msg2[..]) } else { AstSpan {} };
    var ki = g_tc_kills_base;
    while ki < g_tc_kills.len {
        let k = g_tc_kills[ki];
        if k.container == container && k.base == base && ast_span_eq(k.path, path_sp) {
            g_tc_kills[ki].at = kill_at;
            return;
        }
        ki += 1;
    }
    g_tc_kills.push(TcKill { container: container, base: base, path: path_sp, at: kill_at });
}

fn tc_kill_whole(c: u32, b: u32) -> u32 {
    if b == c || b == NO_ID || b >= g_tc_vars.len || c >= g_tc_vars.len { return b; }
    let bty = g_tc_vars[b as i64].type_id;
    let cty = g_tc_vars[c as i64].type_id;
    if bty == NO_ID || cty == NO_ID || g_ast_types[bty as i64].kind != TY_REF || tc_is_ref_or_slice(cty) {
        return b;
    }
    if tc_type_eq(tc_load_type(g_ast_types[bty as i64].sub), tc_load_type(cty)) { return c; }
    return b;
}

recursive fn tc_killed_emptied(c: u32, base: u32, ft: u32, arr_ty: u32,
                               path_len: i64, min_at: u32&) -> bool {
    let cur_path = g_tc_msg2[0..path_len];
    var ki = g_tc_kills_base;
    while ki < g_tc_kills.len {
        let k = g_tc_kills[ki];
        if k.container == c {
            let kb = tc_kill_whole(c, k.base);
            let whole_hit = kb == c && k.path.len == 0;
            let exact_hit = kb == base && ast_str(k.path) == cur_path;
            if whole_hit || exact_hit {
                if k.at < min_at { min_at = k.at; }
                return true;
            }
        }
        ki += 1;
    }
    if !tc_can_hold_view_into(ft, arr_ty) { return true; }
    if ft == NO_ID || g_ast_types[ft as i64].kind != TY_STRUCT { return false; }
    let si = tc_get_struct_inst(ft);
    if si == NO_ID || tc_stopped() { return false; }
    let inst = g_tc_sinsts[si as i64];
    let st = g_ast_structs[inst.st_id as i64];
    var i: u32 = 0;
    while i < st.fields_len && i < inst.ftypes_len {
        let fld = g_ast_fields[(st.fields_off + i) as i64];
        let fty = g_tc_type_ids[(inst.ftypes_off + i) as i64];
        if !fld.is_pad && fty != NO_ID {
            let mark = g_tc_msg2.len;
            g_tc_msg2.append(".");
            g_tc_msg2.append(ast_str(fld.name));
            let ok = tc_killed_emptied(c, base, fty, arr_ty, g_tc_msg2.len, min_at);
            if g_tc_msg2.len > mark { g_tc_msg2.pop_n(g_tc_msg2.len - mark); }
            if !ok { return false; }
        }
        i += 1;
    }
    return true;
}

fn tc_killed_for(c: u32, base_in: u32, tid: u32, arr_ty: u32) -> bool, u32 {
    if g_tc_kills.len <= g_tc_kills_base { return false, 0; }
    let base = tc_kill_whole(c, base_in);
    var since: u32 = 0xFFFFFFFF;
    g_tc_msg2.clear();
    let ok = tc_killed_emptied(c, base, tid, arr_ty, 0, since);
    if ok && since != 0xFFFFFFFF { return true, since; }
    return false, 0;
}

fn tc_kill_part_type(k: TcKill) -> u32 {
    if k.base == NO_ID || k.base >= g_tc_vars.len { return NO_ID; }
    var t = g_tc_vars[k.base as i64].type_id;
    if t == NO_ID { return NO_ID; }
    if g_ast_types[t as i64].kind == TY_REF { t = g_ast_types[t as i64].sub; }
    t = tc_load_type(t);
    let ps = ast_str(k.path);
    var at: i64 = 0;
    while at < ps.len {
        var end = at + 1;
        while end < ps.len && ps[end] != '.' { end += 1; }
        let fname = ps[(at + 1)..end];
        at = end;
        if t == NO_ID || g_ast_types[t as i64].kind != TY_STRUCT { return NO_ID; }
        let si = tc_get_struct_inst(t);
        if si == NO_ID || tc_stopped() { return NO_ID; }
        let inst = g_tc_sinsts[si as i64];
        let st = g_ast_structs[inst.st_id as i64];
        var ft = NO_ID;
        var fi: u32 = 0;
        while fi < st.fields_len && fi < inst.ftypes_len {
            let fld = g_ast_fields[(st.fields_off + fi) as i64];
            if !fld.is_pad && ast_str(fld.name) == fname {
                ft = g_tc_type_ids[(inst.ftypes_off + fi) as i64];
                break;
            }
            fi += 1;
        }
        if ft == NO_ID { return NO_ID; }
        t = tc_load_type(ft);
    }
    return t;
}

fn tc_call_may_write(spec_id: u32, arg_base: i64, nwritten: i64, k: TcKill) -> bool {
    let part = tc_kill_part_type(k);
    if part == NO_ID || spec_id == NO_ID { return true; }
    let sp = g_tc_specs[spec_id as i64];
    let f = g_ast_fns[sp.fn_id as i64];
    if (f.flags & FNF_NESTED) != 0 || (sp.flags & SPF_ISFUNVAL) != 0 { return true; }
    var fvi: u32 = 0;
    while fvi < sp.fnvals_len {
        let fb = g_tc_fnvals[(sp.fnvals_off + fvi) as i64];
        if fb.fv_node != NO_ID { return true; }
        if fb.set_len > 0 { return true; }
        if fb.fn_id != NO_ID && (g_ast_fns[fb.fn_id as i64].flags & FNF_NESTED) != 0 { return true; }
        fvi += 1;
    }
    let cur_sp = tc_cur_spec();
    var pi: u32 = 0;
    while pi < sp.argtypes_len {
        let pt = g_tc_type_ids[(sp.argtypes_off + pi) as i64];
        if pt == NO_ID || g_ast_types[pt as i64].kind == TY_FN { return true; }
        var reach = pt;
        if tc_is_ref_or_slice(pt) {
            reach = tc_pointee_of(pt);
            var mayname = pi >= nwritten;
            if !mayname {
                let av = g_tc_arg_vals[arg_base + pi];
                if av.prov.roots.unknown {
                    mayname = true;
                } else {
                    var ai: i64 = 0;
                    while ai < av.prov.roots.len {
                        let a = tc_roots_get(av.prov.roots, ai);
                        if a.root == ROOT_STATIC ||
                           tc_may_alias_roots(a.root, (a.flags & RAF_EXACT) != 0, k.container, true, cur_sp) != AL_NO {
                            mayname = true;
                            break;
                        }
                        ai += 1;
                    }
                }
            }
            if mayname && reach != NO_ID && (tc_may_hold_value_of(reach, part) || tc_may_hold_value_of(part, reach)) {
                return true;
            }
        }
        let obase = g_tc_tmp_types2.len;
        tc_reached_through_refs_list(reach, obase);
        var hit = false;
        var ri = obase;
        while ri < g_tc_tmp_types2.len {
            let rt = g_tc_tmp_types2[ri];
            if tc_may_hold_value_of(rt, part) || tc_may_hold_value_of(part, rt) { hit = true; break; }
            ri += 1;
        }
        if g_tc_tmp_types2.len > obase { g_tc_tmp_types2.pop_n(g_tc_tmp_types2.len - obase); }
        if hit { return true; }
        pi += 1;
    }
    return false;
}

// ============================================================================
// Reference & Holder Reachability into Shrunk Array (`src/typecheck_flow.h:230-375`)
// ============================================================================

fn tc_ref_may_retarget(vid: u32, root: u32) -> bool {
    if vid == NO_ID || vid >= g_tc_vars.len { return false; }
    let vd = g_tc_vars[vid as i64];
    if (vd.flags & VF_REFROOTKNOWN) == 0 {
        return tc_root_depth(root) <= vd.depth;
    }
    if (vd.flags & VF_ISVAR) == 0 { return false; }
    // A `var` ref/slice can only be rebound to storage at the SAME scope depth as its first binding
    let first_r = tc_roots_root(vd.ref_prov.roots);
    return tc_root_depth(root) == tc_root_depth(first_r);
}

// Forward declarations via mutual recursion:
// `tc_holder_may_point_into_walk` <-> `tc_stored_slot_may_point_into`
recursive fn tc_stored_slot_may_point_into(holder: u32, pointee: u32, sliceref: bool,
                                           r: u32, exact: bool, arr: u32, arrtype: u32,
                                           seen_base: i64) -> u32, u32 {
    if r == NO_ID || r == ROOT_STATIC || r >= g_tc_vars.len { return NO_ID, NO_ID; }
    let rvd = g_tc_vars[r as i64];
    if (rvd.flags & VF_ISGLOBAL) != 0 { return NO_ID, NO_ID; }
    let sbase = g_tc_tmp_slots_ty.len;
    if pointee != NO_ID {
        g_tc_tmp_slots_ty.push(pointee);
        g_tc_tmp_slots_sl.push(if sliceref { 1 } else { 0 });
    } else if holder < g_tc_vars.len && g_tc_vars[holder as i64].type_id != NO_ID {
        let vbase = g_tc_tmp_vis.len;
        tc_collect_ref_slots(g_tc_vars[holder as i64].type_id, vbase);
        if g_tc_tmp_vis.len > vbase { g_tc_tmp_vis.pop_n(g_tc_tmp_vis.len - vbase); }
    }
    let bv = (rvd.flags & VF_CONTENTBYTEVIEW) != 0 ||
             (rvd.type_id != NO_ID && tc_is_ref_or_slice(rvd.type_id) && (rvd.ref_prov.flags & PRVF_BYTEVIEW) != 0);
    var via = NO_ID;
    var slice_via = NO_ID;
    var cont_via = NO_ID;
    var si = sbase;
    while si < g_tc_tmp_slots_ty.len {
        let st = g_tc_tmp_slots_ty[si];
        let is_sl = g_tc_tmp_slots_sl[si] != 0;
        let already = if is_sl { slice_via != NO_ID } else { cont_via != NO_ID };
        if !already && tc_holds_plain_ref(st) {
            let obase = g_tc_tmp_types2.len;
            tc_reached_through_refs_list(st, obase);
            var reaches = false;
            var ri = obase;
            while ri < g_tc_tmp_types2.len {
                let pt = g_tc_tmp_types2[ri];
                if arrtype == NO_ID || tc_can_contain(arrtype, pt) ||
                   (bv && tc_is_u8(pt) && tc_viewable(arrtype)) {
                    reaches = true;
                    break;
                }
                ri += 1;
            }
            if g_tc_tmp_types2.len > obase { g_tc_tmp_types2.pop_n(g_tc_tmp_types2.len - obase); }
            if reaches {
                if is_sl { slice_via = st; } else { cont_via = st; }
                if via == NO_ID { via = st; }
            }
        }
        si += 1;
    }
    if g_tc_tmp_slots_ty.len > sbase {
        let drop = g_tc_tmp_slots_ty.len - sbase;
        g_tc_tmp_slots_ty.pop_n(drop);
        g_tc_tmp_slots_sl.pop_n(drop);
    }
    if via == NO_ID { return NO_ID, NO_ID; }
    if exact && rvd.type_id != NO_ID && !tc_is_ref_or_slice(rvd.type_id) {
        let hit, wn, _, _, _ = tc_holder_may_point_into_walk(r, arr, arrtype, 0, seen_base);
        return if hit { via } else { NO_ID }, wn;
    }
    if exact && tc_is_class_root(r) {
        if slice_via != NO_ID && tc_within_depth(arr, r) { return slice_via, NO_ID; }
        if cont_via != NO_ID {
            let hit, wn, _, _, _ = tc_holder_may_point_into_walk(r, arr, arrtype, 0, seen_base);
            if hit { return cont_via, wn; }
        }
        return NO_ID, NO_ID;
    }
    if tc_within_depth(arr, r) { return via, NO_ID; }
    return NO_ID, NO_ID;
}

recursive fn tc_holder_may_point_into_walk(holder: u32, arr: u32, arrtype: u32, from: u32,
                                           seen_base: i64) -> bool, u32, u32, u32, u32 {
    if holder == NO_ID || holder == ROOT_STATIC || holder >= g_tc_vars.len {
        return false, NO_ID, 0, NO_ID, NO_ID;
    }
    var si = seen_base;
    while si < g_tc_tmp_seen.len {
        if g_tc_tmp_seen[si] == holder { return false, NO_ID, 0, NO_ID, NO_ID; }
        si += 1;
    }
    g_tc_tmp_seen.push(holder);
    let hvd = g_tc_vars[holder as i64];

    if hvd.type_id != NO_ID && tc_class_of(hvd.type_id) == SC_ROOT {
        var ci: u32 = 0;
        while ci < hvd.comps_len {
            let c = g_tc_var_ids[(hvd.comps_off + ci) as i64];
            if c != NO_ID && c < g_tc_vars.len {
                var start = from;
                if !g_tc_pathslive && g_tc_vars[c as i64].type_id != NO_ID {
                    let kok, since = tc_killed_for(c, c, tc_load_type(g_tc_vars[c as i64].type_id), arrtype);
                    if kok && since > start { start = since; }
                }
                let hit, wn, hi, via, inc = tc_holder_may_point_into_walk(c, arr, arrtype, start, seen_base);
                if hit { return true, wn, hi, via, inc; }
            }
            ci += 1;
        }
    }

    if !g_tc_pathslive && hvd.type_id != NO_ID && !tc_is_ref_or_slice(hvd.type_id) &&
       !tc_can_hold_view_into(tc_load_type(hvd.type_id), arrtype) {
        return false, NO_ID, 0, NO_ID, NO_ID;
    }

    // Pass 1: Direct stored references and copied containers
    var ei = from as i64;
    while ei < g_tc_stores.len {
        let e = g_tc_stores[ei];
        if e.container != holder || tc_stored_later(ei) {
            ei += 1;
            continue;
        }
        var hit = false;
        var wn = e.at_node;
        var inc = if (e.flags & SEF_INCOMING) != 0 { holder } else { NO_ID };
        var via = NO_ID;
        if e.src != NO_ID && e.src < g_tc_vars.len {
            let svd = g_tc_vars[e.src as i64];
            if (svd.flags & VF_ISGLOBAL) != 0 {
                if tc_within_depth(arr, e.src) && svd.type_id != NO_ID {
                    let obase = g_tc_tmp_types2.len;
                    let vbase = g_tc_tmp_vis.len;
                    tc_collect_ref_pointees(svd.type_id, obase, vbase);
                    if g_tc_tmp_vis.len > vbase { g_tc_tmp_vis.pop_n(g_tc_tmp_vis.len - vbase); }
                    var pi = obase;
                    while pi < g_tc_tmp_types2.len {
                        let pt = g_tc_tmp_types2[pi];
                        if (tc_is_u8(pt) && (arrtype == NO_ID || tc_viewable(arrtype))) ||
                           arrtype == NO_ID || tc_can_contain(arrtype, pt) {
                            hit = true;
                            break;
                        }
                        pi += 1;
                    }
                    if g_tc_tmp_types2.len > obase { g_tc_tmp_types2.pop_n(g_tc_tmp_types2.len - obase); }
                }
            } else if svd.type_id == NO_ID && (e.flags & SEF_CLASSREAD) != 0 {
                let h2, wn2, _, via2, inc2 = tc_holder_may_point_into_walk(e.src, arr, arrtype, 0, seen_base);
                hit = h2;
                if h2 { wn = wn2; via = via2; if inc2 != NO_ID { inc = inc2; } }
            } else if svd.type_id == NO_ID {
                hit = tc_within_depth(arr, e.src) &&
                      (e.pointee == NO_ID || arrtype == NO_ID || tc_can_contain(arrtype, e.pointee));
            } else {
                let h2, wn2, _, via2, inc2 = tc_holder_may_point_into_walk(e.src, arr, arrtype, 0, seen_base);
                hit = h2;
                if h2 { wn = wn2; via = via2; if inc2 != NO_ID { inc = inc2; } }
            }
        } else if (e.flags & SEF_EXACT) != 0 {
            hit = e.root == arr;
        } else if e.root != ROOT_STATIC && e.root != NO_ID {
            hit = tc_within_depth(arr, e.root) &&
                  (e.pointee == NO_ID || arrtype == NO_ID || tc_can_contain(arrtype, e.pointee));
        }
        if hit {
            return true, wn, ei as u32, via, inc;
        }
        ei += 1;
    }

    // Pass 2: Stored references to slots (slice slots / holder refs)
    ei = from;
    while ei < g_tc_stores.len {
        let e = g_tc_stores[ei];
        if e.container != holder || tc_stored_later(ei) {
            ei += 1;
            continue;
        }
        if e.src != NO_ID && e.src < g_tc_vars.len {
            let svd = g_tc_vars[e.src as i64];
            if svd.type_id != NO_ID || (svd.flags & VF_ISGLOBAL) != 0 {
                ei += 1;
                continue;
            }
        }
        let sr = if e.src != NO_ID { e.src } else { e.root };
        let sex = if e.src != NO_ID { (e.flags & SEF_CLASSREAD) != 0 } else { (e.flags & SEF_EXACT) != 0 };
        let through, wn2 = tc_stored_slot_may_point_into(holder, e.pointee, (e.flags & SEF_SLICEREF) != 0,
                                                         sr, sex, arr, arrtype, seen_base);
        if through != NO_ID {
            return true, if wn2 != NO_ID { wn2 } else { e.at_node }, ei as u32, through, NO_ID;
        }
        ei += 1;
    }

    return false, NO_ID, 0, NO_ID, NO_ID;
}

fn tc_holder_may_point_into(holder: u32, arr: u32, arrtype: u32, from: u32) -> bool, u32, u32, u32, u32 {
    let sbase = g_tc_tmp_seen.len;
    let hit, wn, hi, via, inc = tc_holder_may_point_into_walk(holder, arr, arrtype, from, sbase);
    if g_tc_tmp_seen.len > sbase { g_tc_tmp_seen.pop_n(g_tc_tmp_seen.len - sbase); }
    return hit, wn, hi, via, inc;
}

fn tc_class_read_may_point_into(cls: u32, root: u32, bound: u32, inplace: bool) -> bool {
    let arrtype = tc_shrunk_type(root, bound);
    let saved_pl = g_tc_pathslive;
    if inplace { g_tc_pathslive = true; }
    let hit, _, _, _, _ = tc_holder_may_point_into(cls, root, arrtype, 0);
    g_tc_pathslive = saved_pl;
    return hit;
}

fn tc_ref_may_point_into(vid: u32, root: u32, growonly: bool, bound: u32) -> bool {
    if vid == NO_ID || vid >= g_tc_vars.len { return false; }
    let vd = g_tc_vars[vid as i64];
    let cur_sp = tc_cur_spec();
    if (vd.flags & VF_REFROOTKNOWN) != 0 {
        var i: i64 = 0;
        while i < vd.ref_prov.roots.len {
            let a = tc_roots_get(vd.ref_prov.roots, i);
            if tc_different_components(a.root, (a.flags & (RAF_EXACT | RAF_PROJECTED)) != 0, root, bound == NO_ID) {
                i += 1;
                continue;
            }
            if growonly && (a.flags & RAF_CLASSREAD) != 0 && (vd.flags & VF_ISVAR) == 0 {
                if tc_class_read_may_point_into(a.root, root, bound, false) { return true; }
                i += 1;
                continue;
            }
            if tc_task_input_disjoint(a.root, root, bound == NO_ID, cur_sp) {
                i += 1;
                continue;
            }
            if a.root == root || ((a.flags & RAF_EXACT) == 0 && tc_root_depth(a.root) >= tc_root_depth(root)) {
                return true;
            }
            i += 1;
        }
    }
    return tc_ref_may_retarget(vid, root);
}

recursive fn tc_held_refs_may_point_into(v: u32, p: TcProv, tid: u32, root: u32,
                                         bound: u32, growonly: bool) -> bool {
    if tid == NO_ID || tc_stopped() { return false; }
    let t = g_ast_types[tid as i64];
    let is_slice = t.kind == TY_SLICE;
    let sub = if is_slice { t.sub } else if t.kind == TY_REF { t.sub } else { NO_ID };
    if sub == NO_ID { return false; }
    let sub_t = g_ast_types[sub as i64];
    let v_isvar = v != NO_ID && v < g_tc_vars.len && (g_tc_vars[v as i64].flags & VF_ISVAR) != 0;

    // Collect reachable pointees and check whether any can lie in the shrunk array
    var bv = (p.flags & PRVF_BYTEVIEW) != 0;
    var bi: i64 = 0;
    while bi < p.roots.len && !bv {
        let r = tc_roots_get(p.roots, bi).root;
        if r != ROOT_STATIC && r != NO_ID && r < g_tc_vars.len {
            let rvd = g_tc_vars[r as i64];
            if (rvd.flags & VF_CONTENTBYTEVIEW) != 0 { bv = true; }
            if !is_slice {
                let slot = if rvd.type_id == NO_ID && sub_t.kind == TY_SLICE { rvd.held_slice }
                           else if rvd.type_id != NO_ID && tc_is_ref_or_slice(rvd.type_id) { r }
                           else { NO_ID };
                if slot != NO_ID && slot < g_tc_vars.len && (g_tc_vars[slot as i64].ref_prov.flags & PRVF_BYTEVIEW) != 0 {
                    bv = true;
                }
            }
        }
        bi += 1;
    }
    let obase = g_tc_tmp_types2.len;
    if growonly {
        tc_reached_through_refs_list(sub, obase);
    } else {
        let vbase = g_tc_tmp_vis.len;
        tc_collect_ref_pointees(sub, obase, vbase);
        if g_tc_tmp_vis.len > vbase { g_tc_tmp_vis.pop_n(g_tc_tmp_vis.len - vbase); }
    }
    var freed = false;
    var ri = obase;
    while ri < g_tc_tmp_types2.len {
        let pt = g_tc_tmp_types2[ri];
        if (g_tc_pathslive || tc_class_of(pt) != SC_RESIZABLE) &&
           tc_shrink_may_free(root, bound, growonly, pt, bv && tc_is_u8(pt)) {
            freed = true;
            break;
        }
        ri += 1;
    }
    if g_tc_tmp_types2.len > obase { g_tc_tmp_types2.pop_n(g_tc_tmp_types2.len - obase); }
    if !freed { return false; }

    if v != NO_ID && v < g_tc_vars.len && (g_tc_vars[v as i64].flags & VF_REFROOTKNOWN) == 0 {
        return g_tc_vars[v as i64].depth >= tc_root_depth(root);
    }

    let arrtype = tc_shrunk_type(root, bound);
    var i: i64 = 0;
    while i < p.roots.len {
        let a = tc_roots_get(p.roots, i);
        let r = a.root;
        let a_ex = (a.flags & RAF_EXACT) != 0;
        let r_valid = r != ROOT_STATIC && r != NO_ID && r < g_tc_vars.len;
        let slot = if !is_slice && r_valid {
            let rvd = g_tc_vars[r as i64];
            if rvd.type_id == NO_ID && sub_t.kind == TY_SLICE { rvd.held_slice }
            else if rvd.type_id != NO_ID && tc_is_ref_or_slice(rvd.type_id) { r }
            else { NO_ID }
        } else {
            NO_ID
        };

        if growonly && (a.flags & RAF_CLASSREAD) != 0 && !v_isvar {
            if tc_class_read_may_point_into(r, root, bound, false) { return true; }
            i += 1;
            continue;
        }
        let is_holder = growonly && (is_slice || sub_t.kind != TY_SLICE) && r_valid &&
                        (g_tc_vars[r as i64].flags & VF_ISGLOBAL) == 0 && a_ex &&
                        (g_tc_vars[r as i64].type_id != NO_ID || tc_is_class_root(r)) &&
                        slot == NO_ID && !v_isvar;
        var emptied = false;
        var since: u32 = 0;
        if is_holder && !is_slice && v != NO_ID && !g_tc_pathslive {
            let kok, ks = tc_killed_for(r, v, tc_load_type(sub), arrtype);
            if kok { emptied = true; since = ks; }
        }
        if r == root && (!is_holder || is_slice || bound != NO_ID) && !emptied {
            return true;
        }
        if growonly && (is_slice || sub_t.kind != TY_SLICE) {
            if !r_valid || (g_tc_vars[r as i64].flags & VF_ISGLOBAL) != 0 {
                i += 1;
                continue;
            }
            if is_holder {
                var from = g_tc_vars[r as i64].live_event_base;
                if emptied && since > from { from = since; }
                let hit, _, _, _, _ = tc_holder_may_point_into(r, root, arrtype, from);
                if hit { return true; }
                i += 1;
                continue;
            }
        }
        if r_valid && g_tc_vars[r as i64].type_id == NO_ID && a_ex && slot != NO_ID {
            if tc_ref_may_point_into(slot, root, growonly, bound) ||
               (v_isvar && tc_root_depth(r) >= tc_root_depth(root)) {
                return true;
            }
            if growonly && tc_holds_plain_ref(sub_t.sub) &&
               tc_held_refs_may_point_into(slot, g_tc_vars[slot as i64].ref_prov, g_tc_vars[slot as i64].type_id, root, bound, true) {
                return true;
            }
            i += 1;
            continue;
        }
        if growonly || !a_ex || (r_valid && g_tc_vars[r as i64].type_id == NO_ID && sub_t.kind == TY_SLICE) {
            if tc_root_depth(r) >= tc_root_depth(root) { return true; }
            i += 1;
            continue;
        }
        if slot != NO_ID {
            if tc_ref_may_point_into(slot, root, false, bound) ||
               (v_isvar && tc_root_depth(slot) >= tc_root_depth(root)) {
                return true;
            }
            i += 1;
            continue;
        }
        if r_valid && g_tc_vars[r as i64].type_id == NO_ID && !tc_is_temp(r) {
            if v_isvar && tc_root_depth(r) == tc_root_depth(root) { return true; }
            i += 1;
            continue;
        }
        if tc_root_depth(r) == tc_root_depth(root) { return true; }
        i += 1;
    }
    return false;
}

// ============================================================================
// Shrink Recording (`NoteRootEvent`, `NoteShrink`, `NoteShrinkOrder`, `NoteLiveViews`)
// ============================================================================

fn tc_gs_key(spec_id: u32) -> u64 {
    return ((g_tc_specs[spec_id as i64].eff_gen as u64) << 32) | spec_id;
}

fn tc_gs_hash(skey: u64, kind: u8, param_idx: i32, ext_vid: u32) -> u32 {
    var h: u32 = ((skey as u32) ^ ((skey >> 32) as u32) * 0x27D4EB2D) * 0x9E3779B1;
    h = (h ^ (ext_vid * 0x85EBCA77)) * 0xC2B2AE3D;
    h = h ^ (((param_idx as u32) << 4) | kind);
    return h ^ (h >> 16);
}

fn tc_shrink_rehash(new_n: i64) {
    g_tc_shrink_bkt.clear();
    var i: i64 = 0;
    while i < new_n { g_tc_shrink_bkt.push(NO_ID); i += 1; }
    let mask = (new_n - 1) as u32;
    i = 0;
    while i < g_tc_shrinks.len {
        let e = g_tc_shrinks[i];
        let b = (tc_gs_hash(g_tc_shrink_spec[i], e.kind, e.param_idx, e.ext_vid) & mask) as i64;
        g_tc_shrink_hnext[i] = g_tc_shrink_bkt[b];
        g_tc_shrink_bkt[b] = i as u32;
        i += 1;
    }
}

fn tc_add_shrink_entry(spec_id: u32, kind: u8, param_idx: i32, ext_vid: u32, bound_ty: u32, balance: u8) {
    if g_tc_shrink_bkt.len == 0 { tc_shrink_rehash(4096); }
    let skey = tc_gs_key(spec_id);
    let h = tc_gs_hash(skey, kind, param_idx, ext_vid);
    let mask = (g_tc_shrink_bkt.len - 1) as u32;
    let b = (h & mask) as i64;
    var cur = g_tc_shrink_bkt[b];
    while cur != NO_ID {
        let ci = cur as i64;
        if g_tc_shrink_spec[ci] == skey {
            let e = g_tc_shrinks[ci];
            if e.kind == kind && e.param_idx == param_idx && e.ext_vid == ext_vid &&
               (e.bound_ty == bound_ty ||
                (e.bound_ty != NO_ID && bound_ty != NO_ID && tc_type_eq(e.bound_ty, bound_ty))) {
                   if balance > e.balance { g_tc_shrinks[ci].balance = balance; }
                   return;
               }
        }
        cur = g_tc_shrink_hnext[ci];
    }
    if g_tc_shrinks.len * 2 >= g_tc_shrink_bkt.len {
        tc_shrink_rehash(g_tc_shrink_bkt.len * 2);
    }
    let id = g_tc_shrinks.len as u32;
    g_tc_shrinks.push(TcShrinkEntry {
        kind:      kind,
        balance:   balance,
        param_idx: param_idx,
        ext_vid:   ext_vid,
        bound_ty:  bound_ty,
        next:      g_tc_specs[spec_id as i64].shrink_head,
    });
    g_tc_specs[spec_id as i64].shrink_head = id;
    let b2 = (h & ((g_tc_shrink_bkt.len - 1) as u32)) as i64;
    g_tc_shrink_spec.push(skey);
    g_tc_shrink_hnext.push(g_tc_shrink_bkt[b2]);
    g_tc_shrink_bkt[b2] = id;
}

fn tc_note_shrink(root: u32, bound: u32, balance: u8) {
    let current = tc_cur_spec();
    if current == NO_ID || root == NO_ID || root == ROOT_STATIC || root >= g_tc_vars.len { return; }
    let rvd = g_tc_vars[root as i64];
    if rvd.comp_owner != NO_ID && tc_is_class_root(root) {
        tc_add_shrink_entry(current, if bound != NO_ID { SHK_EXTERNAL_BOUND } else { SHK_EXTERNAL },
                            -1, root, bound, balance);
        return;
    }
    if rvd.type_id != NO_ID {
        if (rvd.flags & VF_ISGLOBAL) != 0 || rvd.owner_spec != current {
            tc_add_shrink_entry(current, if bound != NO_ID { SHK_EXTERNAL_BOUND } else { SHK_EXTERNAL },
                                -1, root, bound, balance);
        }
        return;
    }
    // Parameter class root: walk frames top-down to find which spec owns `root`
    var fi = (g_tc_frames.len - 1) as i32;
    while fi >= 0 {
        let sp_id = g_tc_frames[fi as i64].spec_id;
        if sp_id == NO_ID {
            fi -= 1;
            continue;
        }
        let sp = g_tc_specs[sp_id as i64];
        var found = false;
        var i: u32 = 0;
        while i < sp.params_len {
            let pvid = g_tc_var_ids[(sp.params_off + i) as i64];
            if tc_roots_root(g_tc_vars[pvid as i64].ref_prov.roots) == root {
                tc_add_shrink_entry(sp_id, if bound != NO_ID { SHK_PARAM_BOUND } else { SHK_PARAM },
                                    i as i32, NO_ID, bound, balance);
                found = true;
            }
            if i < sp.views_len {
                let vc = g_tc_root_args[(sp.views_off + i) as i64].cls;
                if vc > 0 && (vc as u32) <= sp.classroots_len &&
                   g_tc_var_ids[(sp.classroots_off + ((vc - 1) as u32)) as i64] == root {
                    tc_add_shrink_entry(sp_id, if bound != NO_ID { SHK_PARAM_BOUND } else { SHK_PARAM },
                                        (sp.params_len + i) as i32, NO_ID, bound, balance);
                    found = true;
                }
            }
            i += 1;
        }
        if found {
            if sp_id != current {
                tc_add_shrink_entry(current, if bound != NO_ID { SHK_EXTERNAL_BOUND } else { SHK_EXTERNAL },
                                    -1, root, bound, balance);
            }
            return;
        }
        fi -= 1;
    }
}

fn tc_add_shrink_order(spec_id: u32, param_idx: i32, ext_vid: u32, bound: u32) {
    let current = tc_cur_spec();
    let sp = g_tc_specs[spec_id as i64];
    let f = g_ast_fns[sp.fn_id as i64];
    let known = spec_id == current && (sp.flags & (SPF_ISFUNVAL | SPF_INCYCLE)) == 0 && (f.flags & FNF_REC) == 0;
    // Count how many stores into spec_id's class roots have occurred so far
    var before: u32 = 0xFFFFFFFF;
    if known {
        var cnt: u32 = 0;
        var si = sp.store_start;
        while si < (g_tc_stores.len as u32) {
            let ev = g_tc_stores[si as i64];
            if !tc_stored_later(si) {
                var ci: u32 = 0;
                while ci < sp.classroots_len {
                    if g_tc_var_ids[(sp.classroots_off + ci) as i64] == ev.container {
                        cnt += 1;
                        break;
                    }
                    ci += 1;
                }
            }
            si += 1;
        }
        before = cnt;
    }
    let koff = g_tc_okills.len as u32;
    if known {
        var pi: u32 = 0;
        while pi < sp.params_len && pi < sp.argtypes_len {
            let pt = g_tc_type_ids[(sp.argtypes_off + pi) as i64];
            if tc_is_plain_ref(pt) {
                let pvid = g_tc_var_ids[(sp.params_off + pi) as i64];
                let proot = tc_roots_root(g_tc_vars[pvid as i64].ref_prov.roots);
                var ki = g_tc_kills_base;
                while ki < g_tc_kills.len {
                    let k = g_tc_kills[ki];
                    if k.base == pvid && k.container == proot {
                        var stored_after = false;
                        var si_k = k.at as i64;
                        while si_k < g_tc_stores.len {
                            let se = g_tc_stores[si_k];
                            if se.container == proot && (se.root != ROOT_STATIC || se.src != NO_ID) {
                                stored_after = true;
                                break;
                            }
                            si_k += 1;
                        }
                        if !stored_after {
                            g_tc_okills.push(TcOrderKill { param_idx: pi as i32, path: k.path });
                        }
                    }
                    ki += 1;
                }
            }
            pi += 1;
        }
    }
    let klen = (g_tc_okills.len as u32) - koff;

    var cur = g_tc_specs[spec_id as i64].sorder_head;
    while cur != NO_ID {
        let o = g_tc_sorders[cur as i64];
        if o.param_idx == param_idx && o.ext_vid == ext_vid &&
           (o.bound_ty == NO_ID) == (bound == NO_ID) &&
           (bound == NO_ID || tc_type_eq(o.bound_ty, bound)) {
            if before > o.before { g_tc_sorders[cur as i64].before = before; }
            // Intersect kills conservatively: if counts/sets differ, clear kills on merge
            if o.kills_len > 0 {
                let noff = g_tc_okills.len as u32;
                var oi: u32 = 0;
                while oi < o.kills_len {
                    let ok = g_tc_okills[(o.kills_off + oi) as i64];
                    var found = false;
                    var ni: u32 = 0;
                    while ni < klen {
                        let nk = g_tc_okills[(koff + ni) as i64];
                        if nk.param_idx == ok.param_idx && ast_span_eq(nk.path, ok.path) {
                            found = true;
                            break;
                        }
                        ni += 1;
                    }
                    if found { g_tc_okills.push(ok); }
                    oi += 1;
                }
                g_tc_sorders[cur as i64].kills_off = noff;
                g_tc_sorders[cur as i64].kills_len = (g_tc_okills.len as u32) - noff;
            }
            return;
        }
        cur = o.next;
    }
    let id = g_tc_sorders.len as u32;
    g_tc_sorders.push(TcShrinkOrder {
        param_idx: param_idx,
        ext_vid:   ext_vid,
        bound_ty:  bound,
        before:    before,
        kills_off: koff,
        kills_len: klen,
        next:      g_tc_specs[spec_id as i64].sorder_head,
    });
    g_tc_specs[spec_id as i64].sorder_head = id;
}

fn tc_note_shrink_order(root: u32, bound: u32) {
    let current = tc_cur_spec();
    if current == NO_ID || root == NO_ID || root == ROOT_STATIC || root >= g_tc_vars.len { return; }
    let rvd = g_tc_vars[root as i64];
    if rvd.comp_owner != NO_ID && tc_is_class_root(root) {
        tc_add_shrink_order(current, -1, root, bound);
        return;
    }
    if rvd.type_id != NO_ID {
        if (rvd.flags & VF_ISGLOBAL) != 0 || rvd.owner_spec != current {
            tc_add_shrink_order(current, -1, root, bound);
        }
        return;
    }
    var fi = (g_tc_frames.len - 1) as i32;
    while fi >= 0 {
        let sp_id = g_tc_frames[fi as i64].spec_id;
        if sp_id != NO_ID {
            let sp = g_tc_specs[sp_id as i64];
            var found = false;
            var i: u32 = 0;
            while i < sp.params_len {
                let pvid = g_tc_var_ids[(sp.params_off + i) as i64];
                if tc_roots_root(g_tc_vars[pvid as i64].ref_prov.roots) == root {
                    tc_add_shrink_order(sp_id, i as i32, NO_ID, bound);
                    found = true;
                }
                if i < sp.views_len {
                    let vc = g_tc_root_args[(sp.views_off + i) as i64].cls;
                    if vc > 0 && (vc as u32) <= sp.classroots_len &&
                       g_tc_var_ids[(sp.classroots_off + ((vc - 1) as u32)) as i64] == root {
                        tc_add_shrink_order(sp_id, (sp.params_len + i) as i32, NO_ID, bound);
                        found = true;
                    }
                }
                i += 1;
            }
            if found {
                if sp_id != current { tc_add_shrink_order(current, -1, root, bound); }
                return;
            }
        }
        fi -= 1;
    }
}

// ============================================================================
// Live Views & Interprocedural LiveShrinks (`NoteLiveViews`, `NoteLiveShrink`)
// ============================================================================

fn tc_callers_judge(r: u32, root: u32) -> bool {
    return r != NO_ID && r != ROOT_STATIC && r != root && !tc_is_temp(r) &&
           (tc_is_class_root(r) || tc_is_class_root(root));
}

recursive fn tc_stored_views(r: u32, exact: bool, pointee: u32, sliceref: bool,
                             byteview: bool, ht: u32, seen_base: i64) {
    var ep = TcProv { flags: if byteview { PRVF_BYTEVIEW } else { 0 } };
    tc_roots_set(ep.roots, r, exact, NO_ID, false);
    g_tc_tmp_lviews.push(TcLiveView { prov: ep, pointee: pointee, flags: LVF_SH_REACHED });
    if r == NO_ID || r == ROOT_STATIC || r >= g_tc_vars.len { return; }
    let rvd = g_tc_vars[r as i64];
    if (rvd.flags & VF_ISGLOBAL) != 0 { return; }
    let sbase = g_tc_tmp_slots_ty.len;
    if pointee != NO_ID {
        g_tc_tmp_slots_ty.push(pointee);
        g_tc_tmp_slots_sl.push(if sliceref { 1 } else { 0 });
    } else if ht != NO_ID {
        let vbase = g_tc_tmp_vis.len;
        tc_collect_ref_slots(ht, vbase);
        if g_tc_tmp_vis.len > vbase { g_tc_tmp_vis.pop_n(g_tc_tmp_vis.len - vbase); }
    }
    var si = sbase;
    while si < g_tc_tmp_slots_ty.len {
        let st = g_tc_tmp_slots_ty[si];
        let is_sl = g_tc_tmp_slots_sl[si] != 0;
        if tc_holds_plain_ref(st) {
            if exact && rvd.type_id != NO_ID && !tc_is_ref_or_slice(rvd.type_id) {
                tc_recorded_views(r, 0, rvd.type_id, seen_base);
                break;
            }
            if exact && tc_is_class_root(r) && !is_sl {
                tc_recorded_views(r, 0, st, seen_base);
                var cv = TcProv {
                    flags: if byteview || (rvd.flags & VF_CONTENTBYTEVIEW) != 0 { PRVF_BYTEVIEW } else { 0 },
                };
                tc_roots_set(cv.roots, r, true, NO_ID, false);
                g_tc_tmp_lviews.push(TcLiveView { prov: cv, pointee: st, flags: LVF_SH_REACHED | LVF_SH_CONTENTS });
                si += 1;
                continue;
            }
            var bv_p = TcProv {
                flags: if (rvd.flags & VF_CONTENTBYTEVIEW) != 0 ||
                          (rvd.type_id != NO_ID && tc_is_ref_or_slice(rvd.type_id) &&
                           (rvd.ref_prov.flags & PRVF_BYTEVIEW) != 0) { PRVF_BYTEVIEW } else { 0 },
            };
            tc_roots_set(bv_p.roots, r, false, NO_ID, false);
            let obase = g_tc_tmp_types2.len;
            tc_reached_through_refs_list(st, obase);
            var pi = obase;
            while pi < g_tc_tmp_types2.len {
                g_tc_tmp_lviews.push(TcLiveView { prov: bv_p, pointee: g_tc_tmp_types2[pi], flags: LVF_SH_REACHED });
                pi += 1;
            }
            if g_tc_tmp_types2.len > obase { g_tc_tmp_types2.pop_n(g_tc_tmp_types2.len - obase); }
        }
        si += 1;
    }
    if g_tc_tmp_slots_ty.len > sbase {
        let drop = g_tc_tmp_slots_ty.len - sbase;
        g_tc_tmp_slots_ty.pop_n(drop);
        g_tc_tmp_slots_sl.pop_n(drop);
    }
}

recursive fn tc_recorded_views(h: u32, from: u32, ht: u32, seen_base: i64) {
    if h == NO_ID || h == ROOT_STATIC || h >= g_tc_vars.len { return; }
    var si = seen_base;
    while si < g_tc_tmp_seen.len {
        if g_tc_tmp_seen[si] == h { return; }
        si += 1;
    }
    g_tc_tmp_seen.push(h);
    var ei = from as i64;
    while ei < g_tc_stores.len {
        let e = g_tc_stores[ei];
        if e.container != h || tc_stored_later(ei) {
            ei += 1;
            continue;
        }
        if (e.flags & SEF_CLASSREAD) != 0 && e.src != NO_ID && e.src < g_tc_vars.len {
            tc_recorded_views(e.src, 0, ht, seen_base);
            var cv = TcProv {
                flags: if (e.flags & SEF_BYTEVIEW) != 0 ||
                          (g_tc_vars[e.src as i64].flags & VF_CONTENTBYTEVIEW) != 0 { PRVF_BYTEVIEW } else { 0 },
            };
            tc_roots_set(cv.roots, e.src, true, NO_ID, false);
            g_tc_tmp_lviews.push(TcLiveView { prov: cv, pointee: ht, flags: LVF_SH_REACHED | LVF_SH_CONTENTS });
        } else if e.src != NO_ID && e.src < g_tc_vars.len && g_tc_vars[e.src as i64].type_id != NO_ID &&
                  (g_tc_vars[e.src as i64].flags & VF_ISGLOBAL) == 0 {
            tc_recorded_views(e.src, 0, ht, seen_base);
        } else {
            tc_stored_views(e.root, (e.flags & SEF_EXACT) != 0, e.pointee, (e.flags & SEF_SLICEREF) != 0,
                            (e.flags & SEF_BYTEVIEW) != 0, ht, seen_base);
        }
        ei += 1;
    }
}

fn tc_held_views(p: TcProv, held_ty: u32, isvar: bool, base: u32, arrtype: u32) {
    let sbase = g_tc_tmp_seen.len;
    var i: i64 = 0;
    while i < p.roots.len {
        let a = tc_roots_get(p.roots, i);
        let r = a.root;
        if r == ROOT_STATIC || r == NO_ID || r >= g_tc_vars.len {
            i += 1;
            continue;
        }
        let rvd = g_tc_vars[r as i64];
        if (a.flags & RAF_EXACT) != 0 && (rvd.flags & VF_ISGLOBAL) == 0 && !isvar {
            if rvd.type_id != NO_ID && !tc_is_ref_or_slice(rvd.type_id) {
                var from = rvd.live_event_base;
                if !g_tc_pathslive && base != NO_ID && held_ty != NO_ID {
                    let kok, since = tc_killed_for(r, base, tc_load_type(held_ty), arrtype);
                    if kok && since > from { from = since; }
                }
                tc_recorded_views(r, from, rvd.type_id, sbase);
                i += 1;
                continue;
            }
            if tc_is_class_root(r) {
                var from = rvd.live_event_base;
                var emptied = false;
                if !g_tc_pathslive && base != NO_ID && held_ty != NO_ID {
                    let kok, since = tc_killed_for(r, base, tc_load_type(held_ty), arrtype);
                    if kok {
                        emptied = true;
                        if since > from { from = since; }
                    }
                }
                tc_recorded_views(r, from, held_ty, sbase);
                if !emptied {
                    var cv = TcProv {
                        flags: if (p.flags & PRVF_BYTEVIEW) != 0 || (rvd.flags & VF_CONTENTBYTEVIEW) != 0 { PRVF_BYTEVIEW } else { 0 },
                    };
                    tc_roots_set(cv.roots, r, true, NO_ID, false);
                    g_tc_tmp_lviews.push(TcLiveView { prov: cv, pointee: held_ty, flags: LVF_SH_REACHED | LVF_SH_CONTENTS });
                }
                i += 1;
                continue;
            }
        }
        if (a.flags & (RAF_EXACT | RAF_CLASSREAD)) != 0 && (rvd.flags & VF_ISGLOBAL) == 0 && !isvar && tc_is_class_root(r) {
            var from = rvd.live_event_base;
            var emptied = false;
            if !g_tc_pathslive && base != NO_ID && held_ty != NO_ID && (a.flags & RAF_EXACT) != 0 {
                let kok, since = tc_killed_for(r, base, tc_load_type(held_ty), arrtype);
                if kok {
                    emptied = true;
                    if since > from { from = since; }
                }
            }
            tc_recorded_views(r, from, held_ty, sbase);
            if !emptied {
                var cv = TcProv {
                    flags: if (p.flags & PRVF_BYTEVIEW) != 0 || (rvd.flags & VF_CONTENTBYTEVIEW) != 0 { PRVF_BYTEVIEW } else { 0 },
                };
                tc_roots_set(cv.roots, r, true, NO_ID, false);
                g_tc_tmp_lviews.push(TcLiveView { prov: cv, pointee: held_ty, flags: LVF_SH_REACHED | LVF_SH_CONTENTS });
            }
            i += 1;
            continue;
        }
        if !tc_is_temp(r) && (rvd.flags & VF_ISGLOBAL) == 0 {
            var bv_p = TcProv {
                flags: if (p.flags & PRVF_BYTEVIEW) != 0 || (rvd.flags & VF_CONTENTBYTEVIEW) != 0 { PRVF_BYTEVIEW } else { 0 },
            };
            tc_roots_set(bv_p.roots, r, false, NO_ID, false);
            let obase = g_tc_tmp_types2.len;
            tc_reached_through_refs_list(held_ty, obase);
            var pi = obase;
            while pi < g_tc_tmp_types2.len {
                g_tc_tmp_lviews.push(TcLiveView { prov: bv_p, pointee: g_tc_tmp_types2[pi], flags: LVF_SH_REACHED });
                pi += 1;
            }
            if g_tc_tmp_types2.len > obase { g_tc_tmp_types2.pop_n(g_tc_tmp_types2.len - obase); }
        }
        i += 1;
    }
    if g_tc_tmp_seen.len > sbase { g_tc_tmp_seen.pop_n(g_tc_tmp_seen.len - sbase); }
}

fn tc_note_live_shrink(ls: TcLiveShrink, current: u32) -> bool {
    let s = ls.shrunk;
    let l = ls.live;
    if s == NO_ID || s == ROOT_STATIC || l == NO_ID || l == ROOT_STATIC || tc_is_temp(s) || tc_is_temp(l) {
        return true;
    }
    let s_out = tc_is_class_root(s) || (s < g_tc_vars.len && g_tc_vars[s as i64].type_id != NO_ID &&
                ((g_tc_vars[s as i64].flags & VF_ISGLOBAL) != 0 || g_tc_vars[s as i64].owner_spec != current));
    let l_out = tc_is_class_root(l) || (l < g_tc_vars.len && g_tc_vars[l as i64].type_id != NO_ID &&
                ((g_tc_vars[l as i64].flags & VF_ISGLOBAL) != 0 || g_tc_vars[l as i64].owner_spec != current));
    let is_cont = (ls.flags & LSF_CONTENTS) != 0;
    let is_grow = (ls.flags & LSF_GROWONLY) != 0;
    let is_inp = (ls.flags & LSF_INPLACE) != 0;
    let is_sex = (ls.flags & LSF_SHRUNK_EXACT) != 0;
    let is_lex = (ls.flags & LSF_LIVE_EXACT) != 0;
    let is_lp = (ls.flags & LSF_LIVE_PROJ) != 0;
    let is_bv = (ls.flags & LSF_BYTEVIEW) != 0;

    if is_cont {
        if current == NO_ID { return false; }
        if !s_out { return true; }
    } else {
        if tc_different_components(l, is_lex || is_lp, s, is_sex) { return true; }
        let moves = is_inp && (ls.pointee == NO_ID || tc_class_of(ls.pointee) != SC_FIXED);
        var mayfree = if moves {
            tc_shrink_may_move(s, ls.bound_ty, ls.pointee)
        } else {
            tc_shrink_may_free(s, ls.bound_ty, is_grow, ls.pointee, is_bv)
        };
        if !mayfree && !is_sex && ls.bound_ty == NO_ID {
            let obase = g_tc_tmp_types2.len;
            tc_bound_reach(s, obase);
            var ri = obase;
            while ri < g_tc_tmp_types2.len {
                let rt = g_tc_tmp_types2[ri];
                let arr = tc_resizable_array_in(rt);
                if arr != NO_ID {
                    if moves {
                        if tc_shrink_may_move(s, rt, ls.pointee) { mayfree = true; break; }
                    } else if tc_grow_only_tail(arr) == is_grow &&
                              tc_shrink_may_free(s, arr, is_grow, ls.pointee, is_bv) {
                        mayfree = true;
                        break;
                    }
                }
                ri += 1;
            }
            if g_tc_tmp_types2.len > obase { g_tc_tmp_types2.pop_n(g_tc_tmp_types2.len - obase); }
        }
        if !mayfree { return true; }
        if ls.bound_ty != NO_ID && is_lex && l < g_tc_vars.len && g_tc_vars[l as i64].type_id != NO_ID &&
           !tc_can_contain(tc_load_type(g_tc_vars[l as i64].type_id), ls.bound_ty) {
            return true;
        }
        if tc_may_alias_roots(l, is_lex, s, is_sex, current) == AL_NO { return true; }
        if current == NO_ID || s == l || (!tc_is_class_root(s) && !tc_is_class_root(l)) || !s_out || !l_out {
            return false;
        }
    }

    // Deduplicate/merge onto current spec's lshrink list
    var cur = g_tc_specs[current as i64].lshrink_head;
    while cur != NO_ID {
        var e = g_tc_lshrinks[cur as i64];
        if e.shrunk == s && e.live == l &&
           (e.bound_ty == NO_ID) == (ls.bound_ty == NO_ID) &&
           ((e.flags & (LSF_CONTENTS | LSF_INPLACE | LSF_GROWONLY)) ==
            (ls.flags & (LSF_CONTENTS | LSF_INPLACE | LSF_GROWONLY))) &&
           (e.bound_ty == NO_ID || tc_type_eq(e.bound_ty, ls.bound_ty)) &&
           (!is_cont || e.pointee == NO_ID || ls.pointee == NO_ID || tc_type_eq(e.pointee, ls.pointee)) {
            if !is_sex { e.flags = e.flags & (~LSF_SHRUNK_EXACT); }
            if !is_lex { e.flags = e.flags & (~LSF_LIVE_EXACT); }
            if !is_lp { e.flags = e.flags & (~LSF_LIVE_PROJ); }
            if is_bv { e.flags = e.flags | LSF_BYTEVIEW; }
            if e.pointee != NO_ID && (ls.pointee == NO_ID || !tc_type_eq(e.pointee, ls.pointee)) {
                e.pointee = NO_ID;
            }
            g_tc_lshrinks[cur as i64] = e;
            return true;
        }
        cur = e.next;
    }
    let id = g_tc_lshrinks.len as u32;
    var nls = ls;
    nls.next = g_tc_specs[current as i64].lshrink_head;
    g_tc_lshrinks.push(nls);
    g_tc_specs[current as i64].lshrink_head = id;
    return true;
}

fn tc_collect_val_views(p: TcProv, tid: u32, slotonly: bool, isvar: bool, inplace: bool,
                        growonly: bool, base: u32, arrtype: u32) {
    if tid == NO_ID { return; }
    let t = g_ast_types[tid as i64];
    if inplace || t.kind != TY_REF || tc_class_of(t.sub) != SC_RESIZABLE {
        var own = p;
        if (growonly || inplace) && !isvar {
            var held_p = TcProv { flags: p.flags };
            var own_r = TcRoots { unknown: p.roots.unknown };
            var i: i64 = 0;
            while i < p.roots.len {
                let a = tc_roots_get(p.roots, i);
                if (a.flags & RAF_CLASSREAD) != 0 {
                    let _ = tc_roots_add_alt(held_p.roots, a);
                } else {
                    let _ = tc_roots_add_alt(own_r, a);
                }
                i += 1;
            }
            own.roots = own_r;
            if held_p.roots.len > 0 {
                let first = g_tc_tmp_lviews.len;
                tc_held_views(held_p, tid, false, NO_ID, arrtype);
                if inplace {
                    var k = first;
                    while k < g_tc_tmp_lviews.len {
                        g_tc_tmp_lviews[k].flags = g_tc_tmp_lviews[k].flags | LVF_SH_INPLACE;
                        k += 1;
                    }
                }
            }
        }
        g_tc_tmp_lviews.push(TcLiveView {
            prov:    own,
            pointee: tc_pointee_of(tid),
            flags:   if inplace { LVF_SH_INPLACE } else { 0 },
        });
    }
    if slotonly || inplace { return; }
    if t.kind == TY_SLICE {
        if growonly && tc_holds_plain_ref(t.sub) {
            tc_held_views(p, t.sub, isvar, NO_ID, arrtype);
        }
        return;
    }
    if t.kind != TY_REF { return; }
    let sub = t.sub;
    let sub_t = g_ast_types[sub as i64];
    if sub_t.kind == TY_SLICE {
        let sv = tc_slot_view(p, sub);
        g_tc_tmp_lviews.push(TcLiveView { prov: sv, pointee: sub_t.sub, flags: LVF_SH_REACHED });
        if growonly && tc_holds_plain_ref(sub_t.sub) {
            tc_held_views(sv, sub_t.sub, isvar, NO_ID, arrtype);
        }
    } else if growonly && tc_holds_plain_ref(sub) {
        tc_held_views(p, sub, isvar, base, arrtype);
    }
}

fn tc_note_live_views(at: u32, prefix: const u8[:], root: u32, what: const u8[:],
                      growonly: bool, bound: u32) {
    let current = tc_cur_spec();
    if current == NO_ID || root == NO_ID || root == ROOT_STATIC || root >= g_tc_vars.len { return; }
    let rvd = g_tc_vars[root as i64];
    if rvd.type_id != NO_ID && (rvd.flags & VF_ISGLOBAL) == 0 && rvd.owner_spec == current {
        return;
    }
    let arrtype = tc_shrunk_type(root, bound);

    // 1. Held operands
    var hi = g_tc_held_base;
    while hi < g_tc_held.len && !tc_stopped() {
        let h = g_tc_held[hi];
        let lv_base = g_tc_tmp_lviews.len;
        let slotonly = (h.flags & (HLF_LOCATION | HLF_REREAD)) != 0;
        let inplace = (h.flags & HLF_INPLACE) != 0;
        tc_collect_val_views(h.val.prov, h.val.type_id, slotonly, false, inplace, growonly, NO_ID, arrtype);
        let hfb = if (h.flags & HLF_LOOP) != 0 { "a for loop's sequence" } else { "an earlier expression value" };
        var h_eb: u8[>..] = [];
        if h.node != NO_ID { tc_expr_str_into(h_eb, h.node); }
        else { h_eb.append(hfb); }
        let hname = ast_text_add(h_eb[..]);
        var wi = lv_base;
        while wi < g_tc_tmp_lviews.len && !tc_stopped() {
            let w = g_tc_tmp_lviews[wi];
            let is_cont = (w.flags & LVF_SH_CONTENTS) != 0;
            let is_reach = (w.flags & LVF_SH_REACHED) != 0;
            let is_inp = (w.flags & LVF_SH_INPLACE) != 0;
            var ai: i64 = 0;
            while ai < w.prov.roots.len && !tc_stopped() {
                let a = tc_roots_get(w.prov.roots, ai);
                var judge = (is_cont || tc_callers_judge(a.root, root)) &&
                            (growonly || is_reach || is_inp || (a.flags & RAF_SLOTREAD) == 0);
                if judge && growonly && !g_tc_pathslive && is_cont && !is_inp &&
                   w.pointee != NO_ID && arrtype != NO_ID && !tc_can_hold_view_into(w.pointee, arrtype) {
                    judge = false;
                }
                if judge {
                    var ls_fl: u8 = 0;
                    if bound == NO_ID { ls_fl = ls_fl | LSF_SHRUNK_EXACT; }
                    if (a.flags & RAF_EXACT) != 0 { ls_fl = ls_fl | LSF_LIVE_EXACT; }
                    if (a.flags & RAF_PROJECTED) != 0 { ls_fl = ls_fl | LSF_LIVE_PROJ; }
                    if (w.prov.flags & PRVF_BYTEVIEW) != 0 { ls_fl = ls_fl | LSF_BYTEVIEW; }
                    if growonly { ls_fl = ls_fl | LSF_GROWONLY; }
                    if is_cont { ls_fl = ls_fl | LSF_CONTENTS; }
                    if is_inp { ls_fl = ls_fl | LSF_INPLACE; }
                    if !tc_note_live_shrink(TcLiveShrink {
                        shrunk:   root,
                        live:     a.root,
                        bound_ty: bound,
                        pointee:  w.pointee,
                        name:     hname,
                        flags:    ls_fl,
                    }, current) {
                        g_tc_msg.clear();
                        g_tc_msg.append(prefix);
                        g_tc_msg.append(" while ");
                        g_tc_msg.append(ast_str(hname));
                        g_tc_msg.append(" is still used: it may refer into ");
                        g_tc_msg.append(what);
                        g_tc_msg.append(if growonly { " (§5.1)" } else { " (§5.2)" });
                        tc_error_node(at, g_tc_msg[..]);
                    }
                }
                ai += 1;
            }
            wi += 1;
        }
        if g_tc_tmp_lviews.len > lv_base { g_tc_tmp_lviews.pop_n(g_tc_tmp_lviews.len - lv_base); }
        hi += 1;
    }

    // 2. Scan visible variables
    let vbase = g_tc_tmp_vars.len;
    tc_collect_scan_vars(vbase);
    var vi = vbase;
    while vi < g_tc_tmp_vars.len && !tc_stopped() {
        let vid = g_tc_tmp_vars[vi];
        if vid == root || vid >= g_tc_vars.len {
            vi += 1;
            continue;
        }
        let vd = g_tc_vars[vid as i64];
        if vd.type_id == NO_ID {
            vi += 1;
            continue;
        }
        let vtk = g_ast_types[vd.type_id as i64].kind;
        if vtk == TY_INT || vtk == TY_FLT || vtk == TY_BOOL || vtk == TY_VOID || vtk == TY_FN {
            vi += 1;
            continue;
        }
        let is_rs_own = tc_is_ref_or_slice(vd.type_id) && vd.comp_owner == NO_ID;
        if is_rs_own && (vd.flags & VF_REFROOTKNOWN) == 0 {
            vi += 1;
            continue;
        }
        if !is_rs_own && !(growonly && tc_holds_plain_ref(vd.type_id)) {
            vi += 1;
            continue;
        }
        let saved_pl = g_tc_pathslive;
        g_tc_pathslive = g_tc_rebuilding && tc_exposed_later(vid);
        let lv_base = g_tc_tmp_lviews.len;
        if is_rs_own {
            tc_collect_val_views(vd.ref_prov, vd.type_id, false, (vd.flags & VF_ISVAR) != 0,
                                 false, growonly, vid, arrtype);
        } else {
            var from = vd.live_event_base;
            if !g_tc_pathslive {
                let kok, since = tc_killed_for(vid, vid, tc_load_type(vd.type_id), arrtype);
                if kok && since > from { from = since; }
            }
            let sbase = g_tc_tmp_seen.len;
            tc_recorded_views(vid, from, vd.type_id, sbase);
            if g_tc_tmp_seen.len > sbase { g_tc_tmp_seen.pop_n(g_tc_tmp_seen.len - sbase); }
        }
        // Check if any view needs caller judgment before calling `tc_used_after`
        var any_judge = false;
        var wi = lv_base;
        while wi < g_tc_tmp_lviews.len && !any_judge {
            let w = g_tc_tmp_lviews[wi];
            let is_cont = (w.flags & LVF_SH_CONTENTS) != 0;
            let is_reach = (w.flags & LVF_SH_REACHED) != 0;
            let is_inp = (w.flags & LVF_SH_INPLACE) != 0;
            var ai: i64 = 0;
            while ai < w.prov.roots.len {
                let a = tc_roots_get(w.prov.roots, ai);
                var judge = (is_cont || tc_callers_judge(a.root, root)) &&
                            (growonly || is_reach || is_inp || (a.flags & RAF_SLOTREAD) == 0);
                if judge && growonly && !g_tc_pathslive && is_cont && !is_inp &&
                   w.pointee != NO_ID && arrtype != NO_ID && !tc_can_hold_view_into(w.pointee, arrtype) {
                    judge = false;
                }
                if judge { any_judge = true; break; }
                ai += 1;
            }
            wi += 1;
        }
        if any_judge && tc_used_after(vid) {
            wi = lv_base;
            while wi < g_tc_tmp_lviews.len && !tc_stopped() {
                let w = g_tc_tmp_lviews[wi];
                let is_cont = (w.flags & LVF_SH_CONTENTS) != 0;
                let is_reach = (w.flags & LVF_SH_REACHED) != 0;
                let is_inp = (w.flags & LVF_SH_INPLACE) != 0;
                var ai: i64 = 0;
                while ai < w.prov.roots.len && !tc_stopped() {
                    let a = tc_roots_get(w.prov.roots, ai);
                    var judge = (is_cont || tc_callers_judge(a.root, root)) &&
                                (growonly || is_reach || is_inp || (a.flags & RAF_SLOTREAD) == 0);
                    if judge && growonly && !g_tc_pathslive && is_cont && !is_inp &&
                       w.pointee != NO_ID && arrtype != NO_ID && !tc_can_hold_view_into(w.pointee, arrtype) {
                        judge = false;
                    }
                    if judge {
                        var ls_fl: u8 = 0;
                        if bound == NO_ID { ls_fl = ls_fl | LSF_SHRUNK_EXACT; }
                        if (a.flags & RAF_EXACT) != 0 { ls_fl = ls_fl | LSF_LIVE_EXACT; }
                        if (a.flags & RAF_PROJECTED) != 0 { ls_fl = ls_fl | LSF_LIVE_PROJ; }
                        if (w.prov.flags & PRVF_BYTEVIEW) != 0 { ls_fl = ls_fl | LSF_BYTEVIEW; }
                        if growonly { ls_fl = ls_fl | LSF_GROWONLY; }
                        if is_cont { ls_fl = ls_fl | LSF_CONTENTS; }
                        if is_inp { ls_fl = ls_fl | LSF_INPLACE; }
                        if !tc_note_live_shrink(TcLiveShrink {
                            shrunk:   root,
                            live:     a.root,
                            bound_ty: bound,
                            pointee:  w.pointee,
                            name:     vd.name,
                            flags:    ls_fl,
                        }, current) {
                            g_tc_msg.clear();
                            g_tc_msg.append(prefix);
                            g_tc_msg.append(" while ");
                            g_tc_msg.append(ast_str(vd.name));
                            g_tc_msg.append(" is still used: it may refer into ");
                            g_tc_msg.append(what);
                            g_tc_msg.append(if growonly { " (§5.1)" } else { " (§5.2)" });
                            tc_error_node(at, g_tc_msg[..]);
                        }
                    }
                    ai += 1;
                }
                wi += 1;
            }
        }
        if g_tc_tmp_lviews.len > lv_base { g_tc_tmp_lviews.pop_n(g_tc_tmp_lviews.len - lv_base); }
        g_tc_pathslive = saved_pl;
        vi += 1;
    }
    if g_tc_tmp_vars.len > vbase { g_tc_tmp_vars.pop_n(g_tc_tmp_vars.len - vbase); }
}

// ============================================================================
// Core Shrink Scans (`CheckHeldShrinks`, `CheckShrinkHolders`, `GrowOnlyShrinkAt`)
// ============================================================================

fn tc_check_held_shrinks(at: u32, op: const u8[:], root: u32, what: const u8[:],
                         growonly: bool, bound: u32) {
    let cur_sp = tc_cur_spec();
    var hi = g_tc_held_base;
    while hi < g_tc_held.len && !tc_stopped() {
        let h = g_tc_held[hi];
        let v = h.val;
        if v.type_id == NO_ID {
            hi += 1;
            continue;
        }
        let is_loop = (h.flags & HLF_LOOP) != 0;
        let is_loc = (h.flags & HLF_LOCATION) != 0;
        let is_reread = (h.flags & HLF_REREAD) != 0;
        let is_inp = (h.flags & HLF_INPLACE) != 0;
        if is_loop && h.loop_vid != NO_ID && root != NO_ID && root != ROOT_STATIC &&
           root < g_tc_vars.len && (g_tc_vars[root as i64].flags & VF_ISGLOBAL) == 0 &&
           !tc_is_class_root(root) && tc_root_depth(root) >= tc_root_depth(h.loop_vid) {
            hi += 1;
            continue;
        }
        let vt = g_ast_types[v.type_id as i64];
        let path = !is_inp && vt.kind == TY_REF && tc_class_of(vt.sub) == SC_RESIZABLE;
        let mayfree = if is_inp {
            tc_shrink_may_move(root, bound, if vt.kind == TY_REF { vt.sub } else { v.type_id })
        } else {
            tc_shrink_may_free(root, bound, growonly, tc_pointee_of(v.type_id), (v.prov.flags & PRVF_BYTEVIEW) != 0)
        };
        var held = false;
        if !path && mayfree {
            var ai: i64 = 0;
            while ai < v.prov.roots.len {
                let a = tc_roots_get(v.prov.roots, ai);
                if !growonly && !is_inp && (a.flags & RAF_SLOTREAD) != 0 {
                    ai += 1;
                    continue;
                }
                if (growonly || is_inp) && (a.flags & RAF_CLASSREAD) != 0 {
                    if tc_class_read_may_point_into(a.root, root, bound, is_inp) { held = true; break; }
                    ai += 1;
                    continue;
                }
                if tc_task_input_disjoint(a.root, root, bound == NO_ID, cur_sp) {
                    ai += 1;
                    continue;
                }
                if a.root == root || ((a.flags & RAF_EXACT) == 0 && !tc_is_temp(a.root) && tc_within_depth(root, a.root)) {
                    held = true;
                    break;
                }
                ai += 1;
            }
        }
        let reaches = if vt.kind == TY_REF {
            if growonly { tc_holds_plain_ref(vt.sub) } else { g_ast_types[vt.sub as i64].kind == TY_SLICE }
        } else {
            growonly && vt.kind == TY_SLICE && tc_holds_plain_ref(vt.sub)
        };
        var elems_refer = false;
        if !held && !is_loc && !is_reread && reaches {
            held = tc_held_refs_may_point_into(NO_ID, v.prov, v.type_id, root, bound, growonly);
            elems_refer = held && vt.kind == TY_SLICE;
        }
        if held {
            let sec_s = if growonly { " (§5.1)" } else { " (§5.2)" };
            g_tc_msg.clear();
            g_tc_msg.append("cannot ");
            g_tc_msg.append(op);
            if growonly {
                g_tc_msg.append(" ");
                g_tc_msg.append(what);
            }
            g_tc_msg.append(": ");
            var ebuf: u8[>..] = [];
            if h.node != NO_ID { tc_expr_str_into(ebuf, h.node); }
            let has_nl = sh_find_byte(ebuf[..], 0, '\n') >= 0;
            if h.render_bi != B_NONE {
                let rname = if h.render_bi == B_PRINT { "print" }
                            else if h.render_bi == B_STR { "str" }
                            else if h.render_bi == B_FORMAT { "format" }
                            else { "render" };
                g_tc_msg.append(rname);
                g_tc_msg.append(" runs it in the middle of rendering ");
                if has_nl || ebuf.len == 0 { g_tc_msg.append("its argument"); }
                else { g_tc_msg.append(ebuf[..]); }
                g_tc_msg.append(", which may refer into ");
                g_tc_msg.append(what);
            } else if is_loop {
                g_tc_msg.append("the for loop at ");
                let ln_n = if h.loop_node != NO_ID { h.loop_node } else { at };
                tc_append_where(g_tc_msg, g_ast_nodes[ln_n as i64].fileidx, g_ast_nodes[ln_n as i64].line);
                if is_reread {
                    g_tc_msg.append(" reads ");
                    if has_nl || ebuf.len == 0 { g_tc_msg.append("a reference or slice on the path to its sequence"); }
                    else { g_tc_msg.append(ebuf[..]); }
                    g_tc_msg.append(" again on every iteration, which may lie in ");
                } else {
                    g_tc_msg.append(" iterates ");
                    if has_nl || ebuf.len == 0 { g_tc_msg.append("its sequence"); }
                    else { g_tc_msg.append(ebuf[..]); }
                    let node_is_rs = h.node != NO_ID && h.node < g_tc_nty.len &&
                                     g_tc_nty[h.node as i64] != NO_ID && tc_is_ref_or_slice(g_tc_nty[h.node as i64]);
                    if elems_refer {
                        g_tc_msg.append(", whose elements may refer into ");
                    } else if node_is_rs {
                        g_tc_msg.append(", which may refer into ");
                    } else {
                        g_tc_msg.append(" in place, which may lie in ");
                    }
                }
                g_tc_msg.append(what);
            } else {
                var estr: u8[>..] = [];
                if has_nl || ebuf.len == 0 { estr.append("the value"); }
                else { estr.append(ebuf[..]); }
                if h.node != NO_ID && (g_ast_nodes[h.node as i64].line != g_ast_nodes[at as i64].line ||
                   g_ast_nodes[h.node as i64].fileidx != g_ast_nodes[at as i64].fileidx) {
                    estr.append(" (at ");
                    tc_append_where(estr, g_ast_nodes[h.node as i64].fileidx, g_ast_nodes[h.node as i64].line);
                    estr.push(')');
                }
                if is_loc {
                    g_tc_msg.append(estr[..]);
                    g_tc_msg.append(", which the assignment writes after it, may be in ");
                    g_tc_msg.append(what);
                } else if (h.flags & HLF_ELEMS) != 0 {
                    g_tc_msg.append("the elements of ");
                    g_tc_msg.append(estr[..]);
                    g_tc_msg.append(", which the statement reads after it, ");
                    g_tc_msg.append(if elems_refer { "may refer into " } else { "may be in " });
                    g_tc_msg.append(what);
                } else {
                    g_tc_msg.append(estr[..]);
                    g_tc_msg.append(", evaluated earlier in the statement, may still refer into ");
                    g_tc_msg.append(what);
                }
            }
            g_tc_msg.append(sec_s);
            tc_error_node(at, g_tc_msg[..]);
            return;
        }
        hi += 1;
    }
}

fn tc_check_shrink_holders(at: u32, op: const u8[:], root: u32, what: const u8[:], bound: u32) {
    tc_check_held_shrinks(at, op, root, what, false, bound);
    if tc_stopped() { return; }
    let cur_sp = tc_cur_spec();
    let vbase = g_tc_tmp_vars.len;
    tc_collect_scan_vars(vbase);
    var vi = vbase;
    while vi < g_tc_tmp_vars.len && !tc_stopped() {
        let vid = g_tc_tmp_vars[vi];
        if vid == root || vid >= g_tc_vars.len {
            vi += 1;
            continue;
        }
        let vd = g_tc_vars[vid as i64];
        if vd.type_id == NO_ID || !tc_is_ref_or_slice(vd.type_id) {
            vi += 1;
            continue;
        }
        let vt = g_ast_types[vd.type_id as i64];
        if vt.kind == TY_REF && tc_contains_grow_shrink(vt.sub) {
            vi += 1;
            continue;
        }
        var into = false;
        if tc_shrink_may_free(root, bound, false, tc_pointee_of(vd.type_id), (vd.ref_prov.flags & PRVF_BYTEVIEW) != 0) {
            var ai: i64 = 0;
            while ai < vd.ref_prov.roots.len {
                let a = tc_roots_get(vd.ref_prov.roots, ai);
                if !tc_task_input_disjoint(a.root, root, bound == NO_ID, cur_sp) &&
                   !tc_different_components(a.root, (a.flags & (RAF_EXACT | RAF_PROJECTED)) != 0, root, bound == NO_ID) &&
                   (a.flags & RAF_SLOTREAD) == 0 &&
                   (a.root == root || ((a.flags & RAF_EXACT) == 0 && tc_root_depth(a.root) >= tc_root_depth(root))) {
                    into = true;
                    break;
                }
                ai += 1;
            }
            if !into && tc_ref_may_retarget(vid, root) { into = true; }
        }
        let via = !into && vt.kind == TY_REF && vt.sub != NO_ID && g_ast_types[vt.sub as i64].kind == TY_SLICE &&
                  tc_held_refs_may_point_into(vid, vd.ref_prov, vd.type_id, root, bound, false);
        if (into || via) && tc_used_after(vid) {
            g_tc_msg.clear();
            g_tc_msg.append("cannot ");
            g_tc_msg.append(op);
            g_tc_msg.append(" while ");
            g_tc_msg.append(ast_str(vd.name));
            if vd.line > 0 {
                g_tc_msg.append(" (bound at ");
                tc_append_where(g_tc_msg, vd.fileidx, vd.line);
                g_tc_msg.push(')');
            }
            g_tc_msg.append(" is still used: ");
            g_tc_msg.append(if via { "the slice it refers to may point into " } else { "it may refer into " });
            g_tc_msg.append(what);
            g_tc_msg.append(" (§5.2)");
            tc_error_node(at, g_tc_msg[..]);
            break;
        }
        vi += 1;
    }
    if g_tc_tmp_vars.len > vbase { g_tc_tmp_vars.pop_n(g_tc_tmp_vars.len - vbase); }
}

fn tc_note_global_shrink(at: u32, prefix: const u8[:], vd: u32, bound: u32) {
    var i: i64 = 0;
    while i < g_tc_gshrinks.len {
        let e = g_tc_gshrinks[i];
        if e.vd == vd && e.bound_ty == bound { return; }
        i += 1;
    }
    g_tc_gshrinks.push(TcGlobalShrink {
        at_node:  at,
        op_text:  ast_text_add(prefix),
        vd:       vd,
        bound_ty: bound,
    });
}

fn tc_grow_only_shrink_at(at: u32, op: const u8[:], vd_id: u32, what: const u8[:],
                          bound: u32, arr_ty: u32, viaclass: bool) {
    if vd_id == NO_ID || vd_id == ROOT_STATIC || vd_id >= g_tc_vars.len { return; }
    let saved_cls = g_tc_shrunk_cls;
    let saved_cty = g_tc_shrunk_cls_ty;
    defer {
        g_tc_shrunk_cls = saved_cls;
        g_tc_shrunk_cls_ty = saved_cty;
    }
    let tvd = g_tc_vars[vd_id as i64];
    if bound == NO_ID && tvd.type_id == NO_ID && arr_ty != NO_ID {
        g_tc_shrunk_cls = vd_id;
        g_tc_shrunk_cls_ty = arr_ty;
    }
    if tc_cur_spec() == NO_ID {
        g_tc_msg.clear();
        g_tc_msg.append("cannot ");
        g_tc_msg.append(op);
        g_tc_msg.append(" ");
        g_tc_msg.append(what);
        g_tc_msg.append(" in a global initializer (§5.1)");
        tc_error_node(at, g_tc_msg[..]);
        return;
    }
    if tvd.ru_mode != RU_NONE {
        g_tc_msg.clear();
        g_tc_msg.append("cannot ");
        g_tc_msg.append(op);
        g_tc_msg.append(" reusable pool ");
        g_tc_msg.append(what);
        g_tc_msg.append(": its slots stay live for the freelist (§5.4)");
        tc_error_node(at, g_tc_msg[..]);
        return;
    }
    if (tvd.flags & VF_HAS_INDEX_TYPE) != 0 {
        g_tc_msg.clear();
        g_tc_msg.append("cannot ");
        g_tc_msg.append(op);
        g_tc_msg.append(" ");
        g_tc_msg.append(what);
        g_tc_msg.append(": an index type names ");
        g_tc_msg.append(ast_str(tvd.name));
        g_tc_msg.append(", so its length never goes down (§3.11)");
        tc_error_node(at, g_tc_msg[..]);
        return;
    }
    let arrtype = tc_shrunk_type(vd_id, bound);
    tc_check_held_shrinks(at, op, vd_id, what, true, bound);
    if tc_stopped() { return; }

    let vbase = g_tc_tmp_vars.len;
    tc_collect_scan_vars(vbase);
    var vi = vbase;
    while vi < g_tc_tmp_vars.len && !tc_stopped() {
        let vid = g_tc_tmp_vars[vi];
        if vid >= g_tc_vars.len {
            vi += 1;
            continue;
        }
        let vd = g_tc_vars[vid as i64];
        if vd.type_id == NO_ID || (vid == vd_id && (bound != NO_ID || !tc_refs_beside_tail(arrtype))) {
            vi += 1;
            continue;
        }
        let saved_pl = g_tc_pathslive;
        g_tc_pathslive = g_tc_rebuilding && tc_exposed_later(vid);
        let t = vd.type_id;
        if tc_is_ref_or_slice(t) && vd.comp_owner == NO_ID {
            let tt = g_ast_types[t as i64];
            let path = tt.kind == TY_REF && tc_class_of(tt.sub) == SC_RESIZABLE;
            let into = !path && tc_shrink_may_free(vd_id, bound, true, tc_pointee_of(t), (vd.ref_prov.flags & PRVF_BYTEVIEW) != 0) &&
                       tc_ref_may_point_into(vid, vd_id, true, bound);
            let held_sub = if tt.kind == TY_REF { tt.sub } else { tt.sub };
            let via = !into && held_sub != NO_ID && tc_holds_plain_ref(held_sub) &&
                      tc_held_refs_may_point_into(vid, vd.ref_prov, t, vd_id, bound, true);
            if (into || via) && tc_used_after(vid) {
                g_tc_msg.clear();
                g_tc_msg.append("cannot ");
                g_tc_msg.append(op);
                g_tc_msg.append(" ");
                g_tc_msg.append(what);
                g_tc_msg.append(" while ");
                g_tc_msg.append(ast_str(vd.name));
                g_tc_msg.append(" is still used: ");
                if via {
                    let h_is_slice = held_sub != NO_ID && g_ast_types[held_sub as i64].kind == TY_SLICE;
                    if tt.kind == TY_SLICE {
                        g_tc_msg.append(if h_is_slice { "the slices it views may point into it (§5.1)" }
                                        else { "what it views may hold a reference or slice into it (§5.1)" });
                    } else {
                        g_tc_msg.append(if h_is_slice { "the slice it refers to may point into it (§5.1)" }
                                        else { "what it refers to may hold a reference or slice into it (§5.1)" });
                    }
                } else {
                    g_tc_msg.append("it may hold a reference or slice into it");
                    if !tc_roots_exact(vd.ref_prov.roots) {
                        let rb_len = g_tc_msg.len;
                        g_tc_msg.append("; ");
                        if !tc_read_back_why(g_tc_msg, vd.ref_prov.roots) {
                            g_tc_msg.pop_n(g_tc_msg.len - rb_len);
                        }
                    }
                    g_tc_msg.append(" (§5.1)");
                }
                tc_error_node(at, g_tc_msg[..]);
            }
        } else if tc_holds_plain_ref(t) {
            var from = vd.live_event_base;
            if !g_tc_pathslive {
                let kok, since = tc_killed_for(vid, vid, tc_load_type(t), arrtype);
                if kok && since > from { from = since; }
            }
            let hit, wn_h, hi_h, via, inc = tc_holder_may_point_into(vid, vd_id, arrtype, from);
            if hit && tc_used_after(vid) {
                g_tc_msg.clear();
                g_tc_msg.append("cannot ");
                g_tc_msg.append(op);
                g_tc_msg.append(" ");
                g_tc_msg.append(what);
                g_tc_msg.append(" while ");
                g_tc_msg.append(ast_str(vd.name));
                if inc != NO_ID && !tc_carried_event(hi_h) {
                    g_tc_msg.append(" is still used: ");
                    if inc == vid {
                        g_tc_msg.append(ast_str(vd.name));
                        g_tc_msg.append("'s views are not of one array exactly, so they may point into it (§5.1)");
                    } else {
                        g_tc_msg.append("it may hold ");
                        g_tc_msg.append(ast_str(g_tc_vars[inc as i64].name));
                        g_tc_msg.append("'s views, which are not of one array exactly, so they may point into it (§5.1)");
                    }
                } else {
                    let stored_s = if via == NO_ID {
                        "a reference into it"
                    } else if g_ast_types[via as i64].kind == TY_SLICE {
                        "a reference to a slice that may point into it"
                    } else {
                        "a reference to what may hold a reference or slice into it"
                    };
                    let carried = tc_carried_event(hi_h);
                    g_tc_msg.append(if carried { " is in scope: " } else { " is still used: " });
                    g_tc_msg.append(stored_s);
                    g_tc_msg.append(if carried { " is stored there" } else { " was stored there" });
                    if wn_h != NO_ID && wn_h < g_ast_nodes.len {
                        g_tc_msg.append(" at ");
                        tc_append_where(g_tc_msg, g_ast_nodes[wn_h as i64].fileidx, g_ast_nodes[wn_h as i64].line);
                    }
                    if carried {
                        g_tc_msg.append(", which the next iteration reaches");
                    }
                    g_tc_msg.append(" (§5.1)");
                }
                tc_error_node(at, g_tc_msg[..]);
            }
        }
        g_tc_pathslive = saved_pl;
        vi += 1;
    }
    if g_tc_tmp_vars.len > vbase { g_tc_tmp_vars.pop_n(g_tc_tmp_vars.len - vbase); }
    if tc_stopped() || viaclass { return; }

    g_tc_msg2.clear();
    g_tc_msg2.append("cannot ");
    g_tc_msg2.append(op);
    g_tc_msg2.append(" ");
    g_tc_msg2.append(what);
    let pref_sp = ast_text_add(g_tc_msg2[..]);
    if (tvd.flags & VF_ISGLOBAL) != 0 {
        tc_note_global_shrink(at, ast_str(pref_sp), vd_id, bound);
    }
    tc_note_live_views(at, ast_str(pref_sp), vd_id, what, true, bound);
    if tc_stopped() { return; }
    tc_note_shrink(vd_id, bound, SB_UNBALANCED);
    tc_note_shrink_order(vd_id, bound);
}

fn tc_shrink_grow_shrink(at: u32, op: const u8[:], root: u32, what: const u8[:],
                         bound: u32, balance: u8) {
    if root == NO_ID || root == ROOT_STATIC { return; }
    tc_check_shrink_holders(at, op, root, what, bound);
    if tc_stopped() { return; }
    g_tc_msg2.clear();
    g_tc_msg2.append("cannot ");
    g_tc_msg2.append(op);
    let pref_sp = ast_text_add(g_tc_msg2[..]);
    tc_note_live_views(at, ast_str(pref_sp), root, what, false, bound);
    if tc_stopped() { return; }
    tc_note_shrink(root, bound, balance);
}

// ============================================================================
// Balanced Shrinks (`SamePath`, `ResizesToMark`) & `ShrinkTargets` / `ShrinkThrough`
// ============================================================================

recursive fn tc_same_path(a: u32, b: u32) -> bool {
    if a == NO_ID || b == NO_ID || a >= g_ast_nodes.len || b >= g_ast_nodes.len { return false; }
    let na = g_ast_nodes[a as i64];
    let nb = g_ast_nodes[b as i64];
    if na.kind == NK_DOT || nb.kind == NK_DOT {
        if na.kind != NK_DOT || nb.kind != NK_DOT { return false; }
        let ta = tc_get_node_ty(a);
        let tb = tc_get_node_ty(b);
        if ta == NO_ID || tb == NO_ID || tc_is_ref_or_slice(ta) || tc_is_ref_or_slice(tb) { return false; }
        return ast_span_eq(na.text, nb.text) && tc_same_path(na.a, nb.a);
    }
    if na.kind != NK_IDENT || nb.kind != NK_IDENT { return false; }
    let va = g_tc_nsym[a as i64];
    let vb = g_tc_nsym[b as i64];
    if va == NO_ID || va != vb || va >= g_tc_vars.len { return false; }
    let vd = g_tc_vars[va as i64];
    return vd.type_id != NO_ID && !((vd.flags & VF_ISVAR) != 0 && tc_is_ref_or_slice(vd.type_id));
}

fn tc_resizes_to_mark(recv_nid: u32, len_nid: u32) -> bool {
    if recv_nid == NO_ID || len_nid == NO_ID || len_nid >= g_ast_nodes.len { return false; }
    if g_ast_nodes[len_nid as i64].kind != NK_IDENT { return false; }
    let m = g_tc_nsym[len_nid as i64];
    let sp = tc_cur_spec();
    if m == NO_ID || m >= g_tc_vars.len || sp == NO_ID { return false; }
    let mvd = g_tc_vars[m as i64];
    if mvd.mark_of == NO_ID || (mvd.flags & VF_ISVAR) != 0 || mvd.owner_spec != sp || mvd.ref_write != NO_ID {
        return false;
    }
    if !tc_same_path(mvd.mark_of, recv_nid) { return false; }
    if mvd.mark_use == NO_ID { g_tc_vars[m as i64].mark_use = len_nid; }
    return true;
}

fn tc_shrink_through(at: u32, verb: const u8[:], recv_str: const u8[:],
                     roots: TcRoots, arr_ty: u32, balance: u8) {
    if tc_stopped() || arr_ty == NO_ID { return; }
    let growonly = tc_grow_only_tail(arr_ty);
    if growonly && !tc_shrink_roots_known(roots) {
        g_tc_msg.clear();
        g_tc_msg.append("cannot ");
        g_tc_msg.append(verb);
        g_tc_msg.append(" a grow-only array through a reference whose array is not known (§5.1)");
        tc_error_node(at, g_tc_msg[..]);
        return;
    }
    let root = tc_roots_root(roots);
    let tbase = g_sh_targets.len;
    tc_collect_shrink_targets(tbase, roots, arr_ty, false, growonly);
    var ti = tbase;
    while ti < g_sh_targets.len && !tc_stopped() {
        let t = g_sh_targets[ti];
        let bnd = if t.bound { arr_ty } else { NO_ID };
        let tname = if t.root < g_tc_vars.len { ast_str(g_tc_vars[t.root as i64].name) } else { "array" };
        if growonly {
            g_tc_msg2.clear();
            g_tc_msg2.append(tname);
            if t.root != root && recv_str.len > 0 {
                g_tc_msg2.append(" (which ");
                g_tc_msg2.append(recv_str);
                g_tc_msg2.append(" may point at)");
            }
            let what_sp = tc_scratch_add(g_tc_msg2[..]);
            tc_grow_only_shrink_at(at, verb, t.root, tc_scratch_str(what_sp), bnd, arr_ty, t.viaclass);
        } else {
            g_tc_msg2.clear();
            g_tc_msg2.append(verb);
            if recv_str.len > 0 {
                g_tc_msg2.append(" ");
                g_tc_msg2.append(recv_str);
            }
            let op_sp = tc_scratch_add(g_tc_msg2[..]);
            g_tc_msg2.clear();
            if t.root == root && recv_str.len > 0 {
                g_tc_msg2.append(recv_str);
            } else {
                g_tc_msg2.append(tname);
                if recv_str.len > 0 {
                    g_tc_msg2.append(", which ");
                    g_tc_msg2.append(recv_str);
                    g_tc_msg2.append(" may point at");
                }
            }
            let what_sp = tc_scratch_add(g_tc_msg2[..]);
            tc_shrink_grow_shrink(at, tc_scratch_str(op_sp), t.root, tc_scratch_str(what_sp), bnd, balance);
        }
        if !tc_stopped() {
            g_tc_msg2.clear();
            g_tc_msg2.append(verb);
            if recv_str.len > 0 {
                g_tc_msg2.append(" ");
                g_tc_msg2.append(recv_str);
            }
            tc_note_shrink_event(at, t.root, bnd, g_tc_msg2[..], arr_ty);
        }
        ti += 1;
    }
    if g_sh_targets.len > tbase { g_sh_targets.pop_n(g_sh_targets.len - tbase); }
}

// ============================================================================
// Interprocedural Replay (`ApplyCalleeLiveShrinks` & `ApplyCalleeShrinks`)
// ============================================================================

fn tc_class_arg_roots(pty: u32, av: TcVal) -> TcRoots {
    let is_rs = tc_is_ref_or_slice(pty);
    if !is_rs { return tc_contents_of(av); }
    let pt_t = g_ast_types[pty as i64];
    if pt_t.kind == TY_REF && pt_t.sub != NO_ID && g_ast_types[pt_t.sub as i64].kind == TY_SLICE &&
       av.type_id != NO_ID && g_ast_types[av.type_id as i64].kind == TY_SLICE && av.slot_root != NO_ID {
        return tc_roots_single(av.slot_root, av.slot_exact);
    }
    return av.prov.roots;
}

fn tc_map_shrink_root(spec_id: u32, r: u32, exact: bool, projected: bool,
                      arg_base: i64, nwritten: i64) -> TcRoots {
    var out = TcRoots {};
    var wr = true;
    var bv = false;
    var fl: u8 = 0;
    if exact { fl = fl | RAF_EXACT; }
    if projected { fl = fl | RAF_PROJECTED; }
    tc_map_class_root_to_args(spec_id, TcRootAlt { root: r, from: NO_ID, flags: fl },
                              arg_base, nwritten, false, out, wr, bv);
    return out;
}

fn tc_storage_of_class(spec_id: u32, r: u32) -> u32 {
    if r == NO_ID || r == ROOT_STATIC || r >= g_tc_vars.len { return NO_ID; }
    let rvd = g_tc_vars[r as i64];
    if rvd.comp_base != NO_ID && rvd.comp_field >= 0 {
        let si = tc_get_struct_inst(rvd.comp_base);
        if si != NO_ID && (rvd.comp_field as u32) < g_tc_sinsts[si as i64].ftypes_len {
            let fty = g_tc_type_ids[(g_tc_sinsts[si as i64].ftypes_off + (rvd.comp_field as u32)) as i64];
            if fty != NO_ID { return tc_load_type(fty); }
        }
    }
    let sp = g_tc_specs[spec_id as i64];
    var pi: u32 = 0;
    while pi < sp.params_len && pi < sp.argtypes_len {
        let pt = g_tc_type_ids[(sp.argtypes_off + pi) as i64];
        let pvid = g_tc_var_ids[(sp.params_off + pi) as i64];
        if tc_roots_root(g_tc_vars[pvid as i64].ref_prov.roots) == r &&
           g_ast_types[pt as i64].kind == TY_REF && tc_class_of(g_ast_types[pt as i64].sub) == SC_RESIZABLE {
            return tc_load_type(g_ast_types[pt as i64].sub);
        }
        pi += 1;
    }
    return NO_ID;
}

fn tc_live_shrink_error(at: u32, fn_name: const u8[:], x: TcLiveShrink, shrunk_exact: bool,
                        orig_name: const u8[:], orig_grow: bool) {
    let x_sex = (x.flags & LSF_SHRUNK_EXACT) != 0;
    let x_lex = (x.flags & LSF_LIVE_EXACT) != 0;
    var arr = if x_sex || !x_lex { x.shrunk } else { x.live };
    var unnamed = x.bound_ty != NO_ID && arr != x.live;
    let st_ls = if x.bound_ty != NO_ID { x.bound_ty }
                else if x.shrunk != NO_ID && x.shrunk < g_tc_vars.len && g_tc_vars[x.shrunk as i64].type_id != NO_ID {
        tc_load_type(g_tc_vars[x.shrunk as i64].type_id)
    } else { NO_ID };
    if !x_sex && !x_lex && st_ls != NO_ID {
        let caller = tc_cur_spec();
        var one = TcRoots {};
        tc_roots_set(one, x.shrunk, false, NO_ID, false);
        let tbase = g_sh_targets.len;
        tc_collect_shrink_targets(tbase, one, st_ls, false, false);
        var ti = tbase;
        while ti < g_sh_targets.len {
            let t = g_sh_targets[ti];
            if !t.bound && tc_may_alias_roots(x.live, false, t.root, true, caller) != AL_NO {
                arr = t.root;
                unnamed = false;
                break;
            }
            ti += 1;
        }
        if g_sh_targets.len > tbase { g_sh_targets.pop_n(g_sh_targets.len - tbase); }
    }
    let sname = if arr != NO_ID && arr < g_tc_vars.len { ast_str(g_tc_vars[arr as i64].name) } else { "array" };
    g_tc_msg.clear();
    g_tc_msg.append("cannot call ");
    g_tc_msg.append(fn_name);
    g_tc_msg.append(": it ");
    g_tc_msg.append(if x.bound_ty != NO_ID || !shrunk_exact { "may shrink " } else { "shrinks " });
    if unnamed {
        g_tc_msg.append("an array ");
        g_tc_msg.append(sname);
        g_tc_msg.append(" leads to");
    } else {
        g_tc_msg.append(sname);
    }
    g_tc_msg.append(" while ");
    g_tc_msg.append(orig_name);
    g_tc_msg.append(" is still used, and ");
    g_tc_msg.append(orig_name);
    g_tc_msg.append(" may refer into ");
    if unnamed { g_tc_msg.append("it"); }
    else { g_tc_msg.append(sname); }
    g_tc_msg.append(if orig_grow { " (§5.1)" } else { " (§5.2)" });
    tc_error_node(at, g_tc_msg[..]);
}

fn tc_apply_callee_live_shrinks(at: u32, spec_id: u32, arg_base: i64, nwritten: i64, fn_name: const u8[:]) {
    let sp = g_tc_specs[spec_id as i64];
    var lsh_head = sp.lshrink_head;
    if (sp.flags & SPF_INPROGRESS) != 0 {
        if sp.prev_rec == NO_ID { return; }
        lsh_head = g_tc_prev_recs[sp.prev_rec as i64].lshrink_head;
    }
    if lsh_head == NO_ID { return; }
    let caller = tc_cur_spec();
    // Snapshot callee's lshrinks to local scratch (caller may equal callee!)
    let snap_base = g_sh_tmp_ls.len;
    var cur = lsh_head;
    while cur != NO_ID {
        g_sh_tmp_ls.push(g_tc_lshrinks[cur as i64]);
        cur = g_tc_lshrinks[cur as i64].next;
    }

    var ki = g_sh_tmp_ls.len - 1;
    while ki >= snap_base && !tc_stopped() {
        let orig = g_sh_tmp_ls[ki];
        let orig_sex = (orig.flags & LSF_SHRUNK_EXACT) != 0;
        let orig_lex = (orig.flags & LSF_LIVE_EXACT) != 0;
        let orig_lp = (orig.flags & LSF_LIVE_PROJ) != 0;
        let orig_grow = (orig.flags & LSF_GROWONLY) != 0;
        let orig_cont = (orig.flags & LSF_CONTENTS) != 0;
        let orig_inp = (orig.flags & LSF_INPLACE) != 0;
        let orig_bv = (orig.flags & LSF_BYTEVIEW) != 0;

        let shrunk = tc_map_shrink_root(spec_id, orig.shrunk, orig_sex, false, arg_base, nwritten);
        let live = tc_map_shrink_root(spec_id, orig.live, orig_lex, orig_lp, arg_base, nwritten);
        let shrunk_at = if orig_sex && orig.bound_ty == NO_ID { tc_storage_of_class(spec_id, orig.shrunk) } else { NO_ID };

        var live_param = false;
        var pi: u32 = 0;
        while pi < sp.params_len {
            let pvid = g_tc_var_ids[(sp.params_off + pi) as i64];
            if tc_roots_root(g_tc_vars[pvid as i64].ref_prov.roots) == orig.live {
                live_param = true;
                break;
            }
            pi += 1;
        }
        let slot_safe = live_param && !orig_grow && !orig_inp && !orig_cont;

        var si: i64 = 0;
        while si < shrunk.len && !tc_stopped() {
            let sa = tc_roots_get(shrunk, si);
            var li: i64 = 0;
            while li < live.len && !tc_stopped() {
                let la = tc_roots_get(live, li);
                if slot_safe && (la.flags & RAF_SLOTREAD) != 0 {
                    li += 1;
                    continue;
                }
                if sa.root == ROOT_STATIC || sa.root == NO_ID || la.root == ROOT_STATIC || la.root == NO_ID {
                    li += 1;
                    continue;
                }
                var ls = orig;
                ls.shrunk = sa.root;
                ls.live = la.root;
                if (sa.flags & RAF_EXACT) != 0 { ls.flags = ls.flags | LSF_SHRUNK_EXACT; }
                else {
                    ls.flags = ls.flags & (~LSF_SHRUNK_EXACT);
                    if shrunk_at != NO_ID { ls.bound_ty = shrunk_at; }
                }
                if (la.flags & RAF_EXACT) != 0 { ls.flags = ls.flags | LSF_LIVE_EXACT; }
                else { ls.flags = ls.flags & (~LSF_LIVE_EXACT); }
                if (la.flags & RAF_PROJECTED) != 0 { ls.flags = ls.flags | LSF_LIVE_PROJ; }
                else { ls.flags = ls.flags & (~LSF_LIVE_PROJ); }
                if ls.live != orig.live && tc_is_class_root(ls.live) && ls.live < g_tc_vars.len {
                    ls.name = g_tc_vars[ls.live as i64].name;
                }

                var is_cont = orig_cont;
                var held_ty = orig.pointee;
                if !is_cont && (orig_grow || orig_inp) && orig.pointee != NO_ID && (la.flags & RAF_CLASSREAD) != 0 {
                    is_cont = true;
                    let an = g_ast_nodes[at as i64];
                    held_ty = tc_slice_of(orig.pointee, an.fileidx, an.line, an.col, false);
                }

                if !is_cont {
                    if !tc_note_live_shrink(ls, caller) {
                        tc_live_shrink_error(at, fn_name, ls, tc_roots_exact(shrunk), ast_str(orig.name), orig_grow);
                    }
                } else if tc_is_temp(la.root) {
                    var found_th = false;
                    var th_roots = TcRoots {};
                    var qi: i64 = 0;
                    while qi < nwritten && qi < sp.argtypes_len {
                        let qav = g_tc_arg_vals[arg_base + qi];
                        if qav.type_id != NO_ID && !tc_is_ref_or_slice(qav.type_id) &&
                           tc_roots_root(qav.prov.roots) == la.root {
                            found_th = true;
                            th_roots = tc_contents_of(qav);
                            break;
                        }
                        qi += 1;
                    }
                    if !found_th {
                        var x = ls;
                        x.flags = x.flags & (~(LSF_CONTENTS | LSF_LIVE_EXACT | LSF_LIVE_PROJ));
                        x.live = ls.shrunk;
                        x.pointee = NO_ID;
                        if !tc_note_live_shrink(x, caller) {
                            tc_live_shrink_error(at, fn_name, x, tc_roots_exact(shrunk), ast_str(orig.name), orig_grow);
                        }
                    } else {
                        let obase_th = g_tc_tmp_types2.len;
                        let vbase_th = g_tc_tmp_vis.len;
                        if held_ty != NO_ID {
                            tc_collect_ref_pointees(held_ty, obase_th, vbase_th);
                            if g_tc_tmp_vis.len > vbase_th { g_tc_tmp_vis.pop_n(g_tc_tmp_vis.len - vbase_th); }
                        }
                        var pti = obase_th;
                        let pt_end = if g_tc_tmp_types2.len > obase_th { g_tc_tmp_types2.len } else { obase_th + 1 };
                        while pti < pt_end && !tc_stopped() {
                            let pt_cur = if pti < g_tc_tmp_types2.len { g_tc_tmp_types2[pti] } else { NO_ID };
                            var bi: i64 = 0;
                            while bi < th_roots.len && !tc_stopped() {
                                let b = tc_roots_get(th_roots, bi);
                                if b.root != ROOT_STATIC && b.root != NO_ID {
                                    var x = ls;
                                    x.live = b.root;
                                    x.pointee = pt_cur;
                                    if (b.flags & RAF_EXACT) != 0 { x.flags = x.flags | LSF_LIVE_EXACT; }
                                    else { x.flags = x.flags & (~LSF_LIVE_EXACT); }
                                    if (b.flags & RAF_PROJECTED) != 0 { x.flags = x.flags | LSF_LIVE_PROJ; }
                                    else { x.flags = x.flags & (~LSF_LIVE_PROJ); }
                                    x.flags = x.flags & (~LSF_CONTENTS);
                                    if !tc_note_live_shrink(x, caller) {
                                        tc_live_shrink_error(at, fn_name, x, tc_roots_exact(shrunk), ast_str(orig.name), orig_grow);
                                    }
                                }
                                bi += 1;
                            }
                            pti += 1;
                        }
                        if g_tc_tmp_types2.len > obase_th { g_tc_tmp_types2.pop_n(g_tc_tmp_types2.len - obase_th); }
                    }
                } else {
                    var lp = TcProv { flags: if orig_bv { PRVF_BYTEVIEW } else { 0 } };
                    let _ = tc_roots_add_alt(lp.roots, la);
                    let lv_base = g_tc_tmp_lviews.len;
                    tc_held_views(lp, held_ty, false, NO_ID, NO_ID);
                    var wi = lv_base;
                    while wi < g_tc_tmp_lviews.len && !tc_stopped() {
                        let w = g_tc_tmp_lviews[wi];
                        var bi: i64 = 0;
                        while bi < w.prov.roots.len && !tc_stopped() {
                            let b = tc_roots_get(w.prov.roots, bi);
                            if b.root != ROOT_STATIC && b.root != NO_ID {
                                var x = ls;
                                x.live = b.root;
                                x.pointee = w.pointee;
                                if (b.flags & RAF_EXACT) != 0 { x.flags = x.flags | LSF_LIVE_EXACT; }
                                else { x.flags = x.flags & (~LSF_LIVE_EXACT); }
                                if (b.flags & RAF_PROJECTED) != 0 { x.flags = x.flags | LSF_LIVE_PROJ; }
                                else { x.flags = x.flags & (~LSF_LIVE_PROJ); }
                                if (w.prov.flags & PRVF_BYTEVIEW) != 0 { x.flags = x.flags | LSF_BYTEVIEW; }
                                else { x.flags = x.flags & (~LSF_BYTEVIEW); }
                                if (w.flags & LVF_SH_CONTENTS) != 0 { x.flags = x.flags | LSF_CONTENTS; }
                                else { x.flags = x.flags & (~LSF_CONTENTS); }
                                if !tc_note_live_shrink(x, caller) {
                                    tc_live_shrink_error(at, fn_name, x, tc_roots_exact(shrunk), ast_str(orig.name), orig_grow);
                                }
                            }
                            bi += 1;
                        }
                        wi += 1;
                    }
                    if g_tc_tmp_lviews.len > lv_base { g_tc_tmp_lviews.pop_n(g_tc_tmp_lviews.len - lv_base); }
                }
                li += 1;
            }
            si += 1;
        }
        ki -= 1;
    }
    if g_sh_tmp_ls.len > snap_base { g_sh_tmp_ls.pop_n(g_sh_tmp_ls.len - snap_base); }
}

fn tc_find_shrink_order(spec_id: u32, param_idx: i32, ext_vid: u32, bound: u32) -> u32 {
    let sp = g_tc_specs[spec_id as i64];
    let f = g_ast_fns[sp.fn_id as i64];
    if (sp.flags & (SPF_INPROGRESS | SPF_INCYCLE | SPF_ISFUNVAL)) != 0 || (f.flags & FNF_REC) != 0 {
        return NO_ID;
    }
    var cur = sp.sorder_head;
    while cur != NO_ID {
        let o = g_tc_sorders[cur as i64];
        if o.param_idx == param_idx && o.ext_vid == ext_vid &&
           (o.bound_ty == NO_ID) == (bound == NO_ID) &&
           (bound == NO_ID || tc_type_eq(o.bound_ty, bound)) {
            return cur;
        }
        cur = o.next;
    }
    return NO_ID;
}

fn tc_push_callee_shrink_hits(hit_base: i64, roots: TcRoots, arr_ty: u32,
                              may_word: bool, balance: u8, order_id: u32, classbound: bool) {
    let growonly = if arr_ty != NO_ID { tc_grow_only_tail(arr_ty) }
                   else { tc_is_grow_only_root_var(tc_roots_root(roots)) };
    let tbase = g_sh_targets.len;
    tc_collect_shrink_targets(tbase, roots, arr_ty, false, classbound && growonly);
    let r0 = tc_roots_root(roots);
    let rex = tc_roots_exact(roots);
    var ti = tbase;
    while ti < g_sh_targets.len {
        let t = g_sh_targets[ti];
        g_sh_hits.push(TcShrinkHit {
            root:     t.root,
            bound_ty: if t.bound { arr_ty } else { NO_ID },
            arr_ty:   arr_ty,
            growonly: growonly,
            balance:  if growonly { SB_UNBALANCED } else { balance },
            may_word: may_word || !(rex && t.root == r0),
            order_id: order_id,
            viaclass: t.viaclass,
        });
        ti += 1;
    }
    if g_sh_targets.len > tbase { g_sh_targets.pop_n(g_sh_targets.len - tbase); }
    let _ = hit_base;
}

fn tc_apply_callee_shrinks(at: u32, spec_id: u32, arg_base: i64, node_base: i64, nwritten: i64,
                           fn_name: const u8[:], co_stores_base: u32, co_orig_base: i64, co_orig_len: i64) {
    if tc_stopped() || spec_id == NO_ID { return; }
    // 1. Invalidate caller's active kills that this callee may write into
    var write_i = g_tc_kills_base;
    var read_i = g_tc_kills_base;
    while read_i < g_tc_kills.len {
        if !tc_call_may_write(spec_id, arg_base, nwritten, g_tc_kills[read_i]) {
            if write_i != read_i { g_tc_kills[write_i] = g_tc_kills[read_i]; }
            write_i += 1;
        }
        read_i += 1;
    }
    if g_tc_kills.len > write_i { g_tc_kills.pop_n(g_tc_kills.len - write_i); }

    let sp = g_tc_specs[spec_id as i64];
    if (g_ast_fns[sp.fn_id as i64].flags2 & FNF2_TASK_ERASED) != 0 {
        var gi: i64 = 0;
        while gi < g_tc_glob_vids.len && !tc_stopped() {
            let gd = g_tc_glob_vids[gi];
            if gd != NO_ID && gd < g_tc_vars.len {
                let gvd = g_tc_vars[gd as i64];
                if (gvd.flags & VF_ISVAR) != 0 && gvd.type_id != NO_ID && !tc_is_ref_or_slice(gvd.type_id) {
                    let gcls = tc_class_of(gvd.type_id);
                    let g_lim = g_ast_types[gvd.type_id as i64].kind == TY_ARRAY && g_ast_types[gvd.type_id as i64].akind == AK_LIMITED;
                    if gcls == SC_RESIZABLE || g_lim {
                        let gnm = ast_str(gvd.name);
                        g_tc_msg2.clear();
                        g_tc_msg2.append("run erased task ");
                        g_tc_msg2.append(fn_name);
                        g_tc_msg2.append(", which may shrink ");
                        g_tc_msg2.append(gnm);
                        let op_sp = tc_scratch_add(g_tc_msg2[..]);
                        tc_shrink_grow_shrink(at, tc_scratch_str(op_sp), gd, gnm, NO_ID, SB_UNBALANCED);
                        if !tc_stopped() {
                            tc_note_shrink_event(at, gd, NO_ID, tc_scratch_str(op_sp), tc_load_type(gvd.type_id));
                        }
                    }
                    var ci_g: u32 = 0;
                    while ci_g < gvd.comps_len && !tc_stopped() {
                        let cv = g_tc_var_ids[(gvd.comps_off + ci_g) as i64];
                        if cv != NO_ID && cv < g_tc_vars.len {
                            let cvd = g_tc_vars[cv as i64];
                            if cvd.type_id != NO_ID && !tc_is_ref_or_slice(cvd.type_id) {
                                let ccls = tc_class_of(cvd.type_id);
                                let c_lim = g_ast_types[cvd.type_id as i64].kind == TY_ARRAY && g_ast_types[cvd.type_id as i64].akind == AK_LIMITED;
                                if ccls == SC_RESIZABLE || c_lim {
                                    let cnm = ast_str(cvd.name);
                                    g_tc_msg2.clear();
                                    g_tc_msg2.append("run erased task ");
                                    g_tc_msg2.append(fn_name);
                                    g_tc_msg2.append(", which may shrink ");
                                    g_tc_msg2.append(cnm);
                                    let op_sp = tc_scratch_add(g_tc_msg2[..]);
                                    tc_shrink_grow_shrink(at, tc_scratch_str(op_sp), cv, cnm, NO_ID, SB_UNBALANCED);
                                    if !tc_stopped() {
                                        tc_note_shrink_event(at, cv, NO_ID, tc_scratch_str(op_sp), tc_load_type(cvd.type_id));
                                    }
                                }
                            }
                        }
                        ci_g += 1;
                    }
                }
            }
            gi += 1;
        }
        return;
    }
    var sh_head = sp.shrink_head;
    var lsh_head = sp.lshrink_head;
    if (sp.flags & SPF_INPROGRESS) != 0 {
        if sp.prev_rec == NO_ID { return; }
        let snap = g_tc_prev_recs[sp.prev_rec as i64];
        sh_head = snap.shrink_head;
        lsh_head = snap.lshrink_head;
    }
    if sh_head == NO_ID && lsh_head == NO_ID { return; }
    let caller = tc_cur_spec();

    let hit_base = g_sh_hits.len;
    var cur = sh_head;
    while cur != NO_ID {
        let e = g_tc_shrinks[cur as i64];
        if e.kind == SHK_PARAM {
            let pi = e.param_idx as i64;
            if pi >= sp.params_len {
                let vp = pi - sp.params_len;
                if vp >= 0 && vp < nwritten && vp < sp.argtypes_len {
                    let pt = g_tc_type_ids[sp.argtypes_off + vp];
                    let av = g_tc_arg_vals[arg_base + vp];
                    let ok_h, hp = tc_arg_held_prov(pt, av);
                    if ok_h {
                        let oid = tc_find_shrink_order(spec_id, e.param_idx, NO_ID, NO_ID);
                        tc_push_callee_shrink_hits(hit_base, hp.roots, NO_ID, false, e.balance, oid, false);
                    }
                }
            } else if pi >= 0 && pi < nwritten && pi < sp.argtypes_len {
                let pt = g_tc_type_ids[sp.argtypes_off + pi];
                let av = g_tc_arg_vals[arg_base + pi];
                let oid = tc_find_shrink_order(spec_id, e.param_idx, NO_ID, NO_ID);
                if !tc_is_ref_or_slice(pt) {
                    tc_push_callee_shrink_hits(hit_base, tc_class_arg_roots(pt, av), NO_ID, false, e.balance, oid, false);
                } else if g_ast_types[pt as i64].kind == TY_REF &&
                          tc_class_of(g_ast_types[pt as i64].sub) == SC_RESIZABLE &&
                          tc_roots_root(av.prov.roots) != ROOT_STATIC {
                    tc_push_callee_shrink_hits(hit_base, av.prov.roots, tc_load_type(g_ast_types[pt as i64].sub),
                                               false, e.balance, oid, false);
                }
            }
        } else if e.kind == SHK_PARAM_BOUND {
            let pi = e.param_idx as i64;
            if pi >= sp.params_len {
                let vp = pi - sp.params_len;
                if vp >= 0 && vp < nwritten && vp < sp.argtypes_len {
                    let pt = g_tc_type_ids[sp.argtypes_off + vp];
                    let av = g_tc_arg_vals[arg_base + vp];
                    let ok_h, hp = tc_arg_held_prov(pt, av);
                    if ok_h {
                        let oid = tc_find_shrink_order(spec_id, e.param_idx, NO_ID, e.bound_ty);
                        var roots = hp.roots;
                        tc_roots_weaken(roots);
                        tc_push_callee_shrink_hits(hit_base, roots, e.bound_ty, true, e.balance, oid, true);
                    }
                }
            } else if pi >= 0 && pi < nwritten && pi < sp.argtypes_len {
                let pt = g_tc_type_ids[sp.argtypes_off + pi];
                let av = g_tc_arg_vals[arg_base + pi];
                let oid = tc_find_shrink_order(spec_id, e.param_idx, NO_ID, e.bound_ty);
                var roots = tc_class_arg_roots(pt, av);
                tc_roots_weaken(roots);
                // Narrow bound through an exact local holder argument using its recorded contents!
                if tc_is_ref_or_slice(pt) {
                    let holder = tc_holder_source(av.prov.roots);
                    if holder != NO_ID && holder < g_tc_vars.len &&
                       g_tc_vars[holder as i64].type_id != NO_ID &&
                       (g_tc_vars[holder as i64].flags & VF_ISGLOBAL) == 0 &&
                       !tc_is_ref_or_slice(g_tc_vars[holder as i64].type_id) {
                        let held = tc_held_at(av.prov.roots, false);
                        if held.len > 0 && !held.unknown {
                            var all_ok = true;
                            var hi_c: i64 = 0;
                            while hi_c < held.len {
                                let ha = tc_roots_get(held, hi_c);
                                if (ha.flags & RAF_EXACT) != 0 {
                                    if ha.root == ROOT_STATIC || ha.root == NO_ID || ha.root >= g_tc_vars.len ||
                                       g_tc_vars[ha.root as i64].type_id == NO_ID ||
                                       tc_is_ref_or_slice(g_tc_vars[ha.root as i64].type_id) {
                                        all_ok = false;
                                        break;
                                    }
                                } else {
                                    var is_own_cls = false;
                                    if caller != NO_ID && tc_is_class_root(ha.root) {
                                        let csp = g_tc_specs[caller as i64];
                                        var ci_c: u32 = 0;
                                        while ci_c < csp.classroots_len {
                                            if g_tc_var_ids[(csp.classroots_off + ci_c) as i64] == ha.root {
                                                is_own_cls = true;
                                                break;
                                            }
                                            ci_c += 1;
                                        }
                                    }
                                    if !is_own_cls && ha.root != holder { all_ok = false; break; }
                                }
                                hi_c += 1;
                            }
                            if all_ok {
                                tc_roots_clear(roots);
                                hi_c = 0;
                                while hi_c < held.len {
                                    var ha = tc_roots_get(held, hi_c);
                                    ha.from = NO_ID;
                                    ha.flags = ha.flags & (~RAF_CLASSREAD);
                                    if (ha.flags & RAF_EXACT) == 0 && ha.root != holder {
                                        let _ = tc_roots_add_alt(roots, ha);
                                    } else {
                                        if ha.root == holder && (ha.flags & RAF_EXACT) == 0 {
                                            if !tc_may_hold_value_of(tc_load_type(g_tc_vars[holder as i64].type_id), e.bound_ty) {
                                                hi_c += 1;
                                                continue;
                                            }
                                            ha.flags = ha.flags | RAF_EXACT;
                                        }
                                        let rt = tc_load_type(g_tc_vars[ha.root as i64].type_id);
                                        let ob = g_tc_tmp_types2.len;
                                        tc_reached_through_refs_list(rt, ob);
                                        var leads = false;
                                        var ri_c = ob;
                                        while ri_c < g_tc_tmp_types2.len {
                                            if tc_may_hold_value_of(g_tc_tmp_types2[ri_c], e.bound_ty) {
                                                leads = true;
                                                break;
                                            }
                                            ri_c += 1;
                                        }
                                        if g_tc_tmp_types2.len > ob { g_tc_tmp_types2.pop_n(g_tc_tmp_types2.len - ob); }
                                        if leads || tc_may_hold_value_of(rt, e.bound_ty) {
                                            if !leads && tc_can_contain(rt, e.bound_ty) {
                                                ha.flags = ha.flags | RAF_EXACT;
                                            } else {
                                                ha.flags = ha.flags & (~RAF_EXACT);
                                            }
                                            let _ = tc_roots_add_alt(roots, ha);
                                        }
                                    }
                                    hi_c += 1;
                                }
                            }
                        }
                    }
                }
                tc_push_callee_shrink_hits(hit_base, roots, e.bound_ty, true, e.balance, oid, true);
            }
        } else if e.kind == SHK_EXTERNAL {
            let oid = tc_find_shrink_order(spec_id, -1, e.ext_vid, NO_ID);
            let st = tc_storage_of_class(spec_id, e.ext_vid);
            let mr = tc_map_shrink_root(spec_id, e.ext_vid, true, false, arg_base, nwritten);
            tc_push_callee_shrink_hits(hit_base, mr, st, false, e.balance, oid, false);
        } else if e.kind == SHK_EXTERNAL_BOUND {
            let oid = tc_find_shrink_order(spec_id, -1, e.ext_vid, e.bound_ty);
            var mr = tc_map_shrink_root(spec_id, e.ext_vid, false, false, arg_base, nwritten);
            tc_roots_weaken(mr);
            tc_push_callee_shrink_hits(hit_base, mr, e.bound_ty, true, e.balance, oid, false);
        }
        cur = e.next;
    }

    // Apply all collected hits with aliasing-aware balance judgment!
    var hi = hit_base;
    while hi < g_sh_hits.len && !tc_stopped() {
        let h = g_sh_hits[hi];
        var judged = h.balance;
        if !h.growonly && judged != SB_UNBALANCED {
            var ui = hit_base;
            while ui < g_sh_hits.len {
                let u = g_sh_hits[ui];
                if !u.growonly &&
                   tc_may_alias_roots(h.root, h.bound_ty == NO_ID, u.root, u.bound_ty == NO_ID, caller) != AL_NO {
                    if u.balance == SB_UNBALANCED { judged = SB_UNBALANCED; break; }
                    if u.balance > judged { judged = u.balance; }
                }
                ui += 1;
            }
        }
        let rname = if h.root < g_tc_vars.len { ast_str(g_tc_vars[h.root as i64].name) } else { "array" };
        g_tc_msg2.clear();
        g_tc_msg2.append("call ");
        g_tc_msg2.append(fn_name);
        g_tc_msg2.append(if h.may_word { ", which may shrink" } else { ", which shrinks" });
        let what_sp = tc_scratch_add(g_tc_msg2[..]);
        if h.growonly {
            let saved_co_act = g_tc_co_active;
            let saved_co_sb = g_tc_co_stores_base;
            let saved_co_bef = g_tc_co_before;
            let saved_co_ob = g_tc_co_orig_base;
            let saved_co_ol = g_tc_co_orig_len;
            let saved_kills = g_tc_kills.len;
            if h.order_id != NO_ID {
                let ord = g_tc_sorders[h.order_id as i64];
                g_tc_co_active = true;
                g_tc_co_stores_base = co_stores_base;
                g_tc_co_before = ord.before;
                g_tc_co_orig_base = co_orig_base;
                g_tc_co_orig_len = co_orig_len;
                var oki: u32 = 0;
                while oki < ord.kills_len {
                    let ok = g_tc_okills[(ord.kills_off + oki) as i64];
                    let pk = ok.param_idx as i64;
                    if pk >= 0 && pk < nwritten {
                        let av = g_tc_arg_vals[arg_base + pk];
                        if tc_roots_exact(av.prov.roots) {
                            let xr = tc_roots_root(av.prov.roots);
                            if xr != ROOT_STATIC && xr != NO_ID && xr < g_tc_vars.len &&
                               (g_tc_vars[xr as i64].flags & (VF_ISGLOBAL | VF_ISTEMP | VF_CAPTURED)) == 0 {
                                var an = g_tc_arg_nodes[node_base + pk];
                                if an != NO_ID && g_ast_nodes[an as i64].kind == NK_UNARY &&
                                   g_ast_nodes[an as i64].op == TK_BITAND {
                                    an = g_ast_nodes[an as i64].a;
                                }
                                let bvid = tc_kill_path_walk(an);
                                if bvid != NO_ID {
                                    let bvd = g_tc_vars[bvid as i64];
                                    let ok_base = if bvd.type_id != NO_ID && tc_is_ref_or_slice(bvd.type_id) {
                                        tc_roots_exact(bvd.ref_prov.roots) && tc_roots_root(bvd.ref_prov.roots) == xr
                                    } else {
                                        bvid == xr
                                    };
                                    if ok_base {
                                        g_tc_msg2.append(ast_str(ok.path));
                                        let psp = if g_tc_msg2.len > 0 { ast_text_add(g_tc_msg2[..]) } else { AstSpan {} };
                                        g_tc_kills.push(TcKill { container: xr, base: bvid, path: psp, at: g_tc_stores.len as u32 });
                                    }
                                }
                            }
                        }
                    }
                    oki += 1;
                }
            }
            tc_grow_only_shrink_at(at, tc_scratch_str(what_sp), h.root, rname, h.bound_ty, h.arr_ty, h.viaclass);
            g_tc_co_active = saved_co_act;
            g_tc_co_stores_base = saved_co_sb;
            g_tc_co_before = saved_co_bef;
            g_tc_co_orig_base = saved_co_ob;
            g_tc_co_orig_len = saved_co_ol;
            if g_tc_kills.len > saved_kills { g_tc_kills.pop_n(g_tc_kills.len - saved_kills); }
        } else if judged == SB_UNBALANCED {
            g_tc_msg2.clear();
            g_tc_msg2.append(tc_scratch_str(what_sp));
            g_tc_msg2.append(" ");
            g_tc_msg2.append(rname);
            let op_sp = tc_scratch_add(g_tc_msg2[..]);
            tc_shrink_grow_shrink(at, tc_scratch_str(op_sp), h.root, rname, h.bound_ty, SB_UNBALANCED);
        } else {
            tc_note_shrink(h.root, h.bound_ty, judged);
        }
        if !tc_stopped() {
            g_tc_msg2.clear();
            g_tc_msg2.append(tc_scratch_str(what_sp));
            g_tc_msg2.append(" ");
            g_tc_msg2.append(rname);
            tc_note_shrink_event(at, h.root, h.bound_ty, g_tc_msg2[..], h.arr_ty);
        }
        hi += 1;
    }
    if g_sh_hits.len > hit_base { g_sh_hits.pop_n(g_sh_hits.len - hit_base); }
    if !tc_stopped() {
        tc_apply_callee_live_shrinks(at, spec_id, arg_base, nwritten, fn_name);
    }
}

// ============================================================================
// End-of-Program Global Shrink Reachability (`CheckGlobalShrinks`, §5.1)
// ============================================================================

fn tc_gr_fits(arrtype: u32, pointee: u32, byteview: bool) -> bool {
    if byteview { return arrtype == NO_ID || tc_viewable(arrtype); }
    return pointee == NO_ID || arrtype == NO_ID || tc_can_contain(arrtype, pointee);
}

fn tc_gr_covered(src: u32, root: u32, exact: bool) -> bool {
    if src == NO_ID || src >= g_tc_vars.len { return false; }
    let svd = g_tc_vars[src as i64];
    if !exact && (root == src || (root == ROOT_STATIC && (svd.flags & VF_ISGLOBAL) != 0)) { return true; }
    var i: i64 = 0;
    while i < svd.contents.len {
        let c = tc_roots_get(svd.contents, i);
        if c.root == root && (exact || (c.flags & RAF_EXACT) == 0) { return true; }
        i += 1;
    }
    return false;
}

recursive fn tc_gr_class(cr: u32, exact: bool, pointee: u32, byteview: bool,
                         arr: u32, arrtype: u32) -> bool {
    var i: i64 = 0;
    while i < g_sh_greach_cls.len {
        if g_sh_greach_cls[i] == cr && (g_sh_greach_cex[i] != 0) == exact { return false; }
        i += 1;
    }
    g_sh_greach_cls.push(cr);
    g_sh_greach_cex.push(if exact { 1 } else { 0 });
    var uid = g_tc_vars[cr as i64].class_use_head;
    while uid != NO_ID {
        let u = g_tc_class_uses[uid as i64];
        if u.src != NO_ID && tc_gr_holds(u.src, arr, arrtype, false) { return true; }
        var ai: i64 = 0;
        while ai < u.roots.len {
            let a = tc_roots_get(u.roots, ai);
            let a_ex = (a.flags & RAF_EXACT) != 0;
            if u.src == NO_ID || !tc_gr_covered(u.src, a.root, a_ex) {
                if tc_gr_root(a.root, a_ex && exact, a.from, pointee, byteview || u.byteview, arr, arrtype) {
                    return true;
                }
            }
            ai += 1;
        }
        uid = u.next;
    }
    return false;
}

recursive fn tc_gr_root(r: u32, exact: bool, from: u32, pointee: u32, byteview: bool,
                        arr: u32, arrtype: u32) -> bool {
    if tc_is_class_root(r) { return tc_gr_class(r, exact, pointee, byteview, arr, arrtype); }
    if exact { return r == arr; }
    if from != NO_ID && !tc_is_temp(from) { return tc_gr_holds(from, arr, arrtype, false); }
    return tc_gr_fits(arrtype, pointee, byteview);
}

recursive fn tc_gr_holds(x: u32, arr: u32, arrtype: u32, set_where: bool = false) -> bool {
    if x == NO_ID || x == ROOT_STATIC || x >= g_tc_vars.len { return false; }
    var si: i64 = 0;
    while si < g_sh_greach_seen.len {
        if g_sh_greach_seen[si] == x { return false; }
        si += 1;
    }
    g_sh_greach_seen.push(x);
    let xvd = g_tc_vars[x as i64];
    if xvd.type_id != NO_ID && tc_class_of(xvd.type_id) == SC_ROOT {
        var ci: u32 = 0;
        while ci < xvd.comps_len {
            let c = g_tc_var_ids[(xvd.comps_off + ci) as i64];
            if tc_gr_holds(c, arr, arrtype, set_where) { return true; }
            ci += 1;
        }
    }
    if tc_is_class_root(x) {
        var uid = xvd.class_use_head;
        while uid != NO_ID {
            let u = g_tc_class_uses[uid as i64];
            var ai: i64 = 0;
            while ai < u.roots.len {
                let a = tc_roots_get(u.roots, ai);
                if (a.flags & RAF_EXACT) == 0 || (a.root != ROOT_STATIC && tc_gr_holds(a.root, arr, arrtype, false)) {
                    return true;
                }
                ai += 1;
            }
            uid = u.next;
        }
        return false;
    }
    var ei = xvd.store_head;
    while ei != NO_ID {
        let e = g_tc_stores[ei as i64];
        if e.container == x {
            let e_ex = (e.flags & SEF_EXACT) != 0;
            let e_bv = (e.flags & SEF_BYTEVIEW) != 0;
            var hit_e = false;
            if (e.flags & SEF_INCOMING) != 0 && tc_is_class_root(e.root) {
                hit_e = tc_gr_class(e.root, true, e.pointee, e_bv, arr, arrtype);
            } else if e.src != NO_ID {
                if tc_gr_holds(e.src, arr, arrtype, false) { hit_e = true; }
                else if !tc_gr_covered(e.src, e.root, e_ex) &&
                        tc_gr_root(e.root, e_ex, NO_ID, e.pointee, e_bv, arr, arrtype) {
                    hit_e = true;
                }
            } else if tc_gr_root(e.root, e_ex, NO_ID, e.pointee, e_bv, arr, arrtype) {
                hit_e = true;
            }
            if hit_e {
                if set_where && e.at_node != NO_ID && e.at_node < g_ast_nodes.len {
                    g_sh_gr_file = g_ast_nodes[e.at_node as i64].fileidx;
                    g_sh_gr_line = g_ast_nodes[e.at_node as i64].line;
                }
                return true;
            }
        }
        ei = e.next_container;
    }
    if xvd.type_id != NO_ID && tc_is_ref_or_slice(xvd.type_id) && (xvd.flags & VF_REFROOTKNOWN) != 0 {
        let pt = tc_pointee_of(xvd.type_id);
        let bv = (xvd.ref_prov.flags & PRVF_BYTEVIEW) != 0;
        var ai: i64 = 0;
        while ai < xvd.ref_prov.roots.len {
            let a = tc_roots_get(xvd.ref_prov.roots, ai);
            if tc_gr_root(a.root, (a.flags & RAF_EXACT) != 0, a.from, pt, bv, arr, arrtype) {
                if set_where {
                    g_sh_gr_file = xvd.fileidx;
                    g_sh_gr_line = xvd.line;
                }
                return true;
            }
            ai += 1;
        }
    }
    return false;
}

fn tc_check_global_shrinks() {
    if g_tc_gshrinks.len == 0 { return; }
    var gsi: i64 = 0;
    while gsi < g_tc_gshrinks.len {
        let gs = g_tc_gshrinks[gsi];
        var reported_gs = false;
        let abase = g_tc_tmp_vars.len;
        if gs.bound_ty == NO_ID {
            g_tc_tmp_vars.push(gs.vd);
        } else {
            var gi: i64 = 0;
            while gi < g_tc_glob_vids.len {
                let gd = g_tc_glob_vids[gi];
                if gd != NO_ID && gd < g_tc_vars.len {
                    let gvd = g_tc_vars[gd as i64];
                    if gvd.type_id != NO_ID && !tc_is_ref_or_slice(gvd.type_id) &&
                       tc_can_contain(tc_load_type(gvd.type_id), gs.bound_ty) {
                        g_tc_tmp_vars.push(gd);
                    }
                    var ci: u32 = 0;
                    while ci < gvd.comps_len {
                        let c = g_tc_var_ids[(gvd.comps_off + ci) as i64];
                        if c != NO_ID && c < g_tc_vars.len {
                            let cvd = g_tc_vars[c as i64];
                            if cvd.type_id != NO_ID && !tc_is_ref_or_slice(cvd.type_id) &&
                               tc_can_contain(tc_load_type(cvd.type_id), gs.bound_ty) {
                                g_tc_tmp_vars.push(c);
                            }
                        }
                        ci += 1;
                    }
                }
                gi += 1;
            }
        }
        var ai = abase;
        while ai < g_tc_tmp_vars.len && !reported_gs {
            let arr = g_tc_tmp_vars[ai];
            let arrtype = if gs.bound_ty != NO_ID { gs.bound_ty }
                          else if arr < g_tc_vars.len && g_tc_vars[arr as i64].type_id != NO_ID {
                tc_load_type(g_tc_vars[arr as i64].type_id)
            } else { NO_ID };
            var gi: i64 = 0;
            while gi < g_tc_glob_vids.len && !reported_gs {
                let gd = g_tc_glob_vids[gi];
                if gd != arr && gd != NO_ID && gd < g_tc_vars.len {
                    let gvd = g_tc_vars[gd as i64];
                    if gvd.type_id != NO_ID && tc_holds_plain_ref(gvd.type_id) {
                        let obase = g_tc_tmp_types2.len;
                        let vbase = g_tc_tmp_vis.len;
                        tc_collect_ref_pointees(gvd.type_id, obase, vbase);
                        if g_tc_tmp_vis.len > vbase { g_tc_tmp_vis.pop_n(g_tc_tmp_vis.len - vbase); }
                        var fits = false;
                        var pi = obase;
                        while pi < g_tc_tmp_types2.len {
                            let pt = g_tc_tmp_types2[pi];
                            if (tc_is_u8(pt) && (arrtype == NO_ID || tc_viewable(arrtype))) ||
                               arrtype == NO_ID || tc_can_contain(arrtype, pt) {
                                fits = true;
                                break;
                            }
                            pi += 1;
                        }
                        if g_tc_tmp_types2.len > obase { g_tc_tmp_types2.pop_n(g_tc_tmp_types2.len - obase); }
                        if fits {
                            g_sh_greach_seen.clear();
                            g_sh_greach_cls.clear();
                            g_sh_greach_cex.clear();
                            g_sh_gr_file = 0;
                            g_sh_gr_line = 0;
                            if tc_gr_holds(gd, arr, arrtype, true) {
                                g_tc_msg.clear();
                                g_tc_msg.append(ast_str(gs.op_text));
                                g_tc_msg.append(": global ");
                                g_tc_msg.append(ast_str(gvd.name));
                                g_tc_msg.append(" may hold a reference into ");
                                if gs.bound_ty != NO_ID { tc_root_name_append(g_tc_msg, arr); }
                                else { g_tc_msg.append("it"); }
                                if g_sh_gr_line > 0 {
                                    g_tc_msg.append(", stored at ");
                                    tc_append_where(g_tc_msg, g_sh_gr_file, g_sh_gr_line);
                                }
                                g_tc_msg.append(" (§5.1)");
                                tc_item_error(gs.at_node, g_tc_msg[..]);
                                reported_gs = true;
                            }
                        }
                    }
                }
                gi += 1;
            }
            ai += 1;
        }
        if g_tc_tmp_vars.len > abase { g_tc_tmp_vars.pop_n(g_tc_tmp_vars.len - abase); }
        gsi += 1;
    }
}

// ============================================================================
// §1.3 & §4.4 Build / Grow / Rebuild Safety (`NoteGrow`, `CheckGrowsSince`,
// `ApplyCalleeGrows`, `ResolveGrowConflicts`, `CheckBuiltUses`)
// ============================================================================

fn tc_built_in_place(elem: u32) -> bool {
    if elem == NO_ID { return false; }
    return tc_class_of(elem) != SC_FIXED ||
           (g_ast_types[elem as i64].kind != TY_REF && tc_has_rel_ref(elem, true));
}

recursive fn tc_sole_resizable_in(tid: u32) -> u32 {
    if tid == NO_ID || tc_class_of(tid) != SC_RESIZABLE { return NO_ID; }
    let t = g_ast_types[tid as i64];
    if t.kind == TY_ARRAY { return tid; }
    var arr = NO_ID;
    if t.kind == TY_STRUCT {
        let si = tc_get_struct_inst(tid);
        if si == NO_ID { return NO_ID; }
        let inst = g_tc_sinsts[si as i64];
        var fi: u32 = 0;
        while fi < inst.ftypes_len {
            let ft = g_tc_type_ids[(inst.ftypes_off + fi) as i64];
            if tc_class_of(ft) == SC_RESIZABLE {
                let a = tc_sole_resizable_in(ft);
                if a == NO_ID || (arr != NO_ID && !tc_type_eq(a, arr)) { return NO_ID; }
                arr = a;
            }
            fi += 1;
        }
    } else if t.kind == TY_ENUM {
        let ei = tc_get_enum_inst(tid);
        if ei == NO_ID { return NO_ID; }
        let einst = g_tc_einsts[ei as i64];
        var vi: u32 = 0;
        while vi < einst.vft_len {
            let run = g_tc_vruns[(einst.vft_off + vi) as i64];
            var fi: u32 = 0;
            while fi < run.fields_len {
                let ft = g_tc_type_ids[(run.ftypes_off + fi) as i64];
                if tc_class_of(ft) == SC_RESIZABLE {
                    let a = tc_sole_resizable_in(ft);
                    if a == NO_ID || (arr != NO_ID && !tc_type_eq(a, arr)) { return NO_ID; }
                    arr = a;
                }
                fi += 1;
            }
            vi += 1;
        }
    } else if t.kind == TY_VARIANT {
        let ei = tc_get_enum_inst(t.sub);
        if ei == NO_ID { return NO_ID; }
        let einst = g_tc_einsts[ei as i64];
        if t.variant_idx < einst.vft_len {
            let run = g_tc_vruns[(einst.vft_off + t.variant_idx) as i64];
            var fi: u32 = 0;
            while fi < run.fields_len {
                let ft = g_tc_type_ids[(run.ftypes_off + fi) as i64];
                if tc_class_of(ft) == SC_RESIZABLE {
                    let a = tc_sole_resizable_in(ft);
                    if a == NO_ID || (arr != NO_ID && !tc_type_eq(a, arr)) { return NO_ID; }
                    arr = a;
                }
                fi += 1;
            }
        }
    }
    return arr;
}

fn tc_grow_rehash(new_n: i64) {
    g_tc_grow_bkt.clear();
    var i: i64 = 0;
    while i < new_n { g_tc_grow_bkt.push(NO_ID); i += 1; }
    let mask = (new_n - 1) as u32;
    i = 0;
    while i < g_tc_grows.len {
        let ge = g_tc_grows[i];
        let b = (tc_gs_hash(g_tc_grow_spec[i], ge.kind, ge.param_idx, ge.ext_vid) & mask) as i64;
        g_tc_grow_hnext[i] = g_tc_grow_bkt[b];
        g_tc_grow_bkt[b] = i as u32;
        i += 1;
    }
}

fn tc_add_grow_entry(spec_id: u32, kind: u8, param_idx: i32, ext_vid: u32, arr_ty: u32) {
    if g_tc_grow_bkt.len == 0 { tc_grow_rehash(4096); }
    let skey = tc_gs_key(spec_id);
    let h = tc_gs_hash(skey, kind, param_idx, ext_vid);
    let mask = (g_tc_grow_bkt.len - 1) as u32;
    let b = (h & mask) as i64;
    var cur = g_tc_grow_bkt[b];
    while cur != NO_ID {
        let ci = cur as i64;
        if g_tc_grow_spec[ci] == skey {
            let ge = g_tc_grows[ci];
            if ge.kind == kind && ge.param_idx == param_idx && ge.ext_vid == ext_vid &&
               (ge.arr_ty == arr_ty ||
                (ge.arr_ty != NO_ID && arr_ty != NO_ID && tc_type_eq(ge.arr_ty, arr_ty))) {
                   return;
               }
        }
        cur = g_tc_grow_hnext[ci];
    }
    if g_tc_grows.len * 2 >= g_tc_grow_bkt.len {
        tc_grow_rehash(g_tc_grow_bkt.len * 2);
    }
    let id = g_tc_grows.len as u32;
    g_tc_grows.push(TcGrowEntry {
        kind:      kind,
        param_idx: param_idx,
        ext_vid:   ext_vid,
        arr_ty:    arr_ty,
        next:      g_tc_specs[spec_id as i64].grow_head,
    });
    g_tc_specs[spec_id as i64].grow_head = id;
    let b2 = (h & ((g_tc_grow_bkt.len - 1) as u32)) as i64;
    g_tc_grow_spec.push(skey);
    g_tc_grow_hnext.push(g_tc_grow_bkt[b2]);
    g_tc_grow_bkt[b2] = id;
}

fn tc_note_grow_root(root: u32, arr: u32) {
    let current = tc_cur_spec();
    if current == NO_ID || root == NO_ID || root == ROOT_STATIC || root >= g_tc_vars.len { return; }
    let rvd = g_tc_vars[root as i64];
    if rvd.comp_owner != NO_ID && tc_is_class_root(root) {
        tc_add_grow_entry(current, 1, -1, root, arr);
        return;
    }
    if rvd.type_id != NO_ID {
        if (rvd.flags & VF_ISGLOBAL) != 0 || rvd.owner_spec != current {
            tc_add_grow_entry(current, 1, -1, root, arr);
        }
        return;
    }
    var fi = (g_tc_frames.len - 1) as i32;
    while fi >= 0 {
        let sp_id = g_tc_frames[fi as i64].spec_id;
        if sp_id == NO_ID { fi -= 1; continue; }
        let sp = g_tc_specs[sp_id as i64];
        var found = false;
        var i: u32 = 0;
        while i < sp.params_len {
            let pvid = g_tc_var_ids[(sp.params_off + i) as i64];
            if tc_roots_root(g_tc_vars[pvid as i64].ref_prov.roots) == root {
                tc_add_grow_entry(sp_id, 0, i as i32, NO_ID, arr);
                found = true;
            }
            if i < sp.views_len {
                let vc = g_tc_root_args[(sp.views_off + i) as i64].cls;
                if vc > 0 && (vc as u32) <= sp.classroots_len &&
                   g_tc_var_ids[(sp.classroots_off + ((vc - 1) as u32)) as i64] == root {
                    tc_add_grow_entry(sp_id, 0, (sp.params_len + i) as i32, NO_ID, arr);
                    found = true;
                }
            }
            i += 1;
        }
        if found {
            if sp_id != current { tc_add_grow_entry(current, 1, -1, root, arr); }
            return;
        }
        fi -= 1;
    }
}

fn tc_note_grow(at: u32, roots: TcRoots, what: const u8[:], t: u32) {
    let arr = tc_sole_resizable_in(t);
    let what_sp = tc_scratch_add(what);
    var i: i64 = 0;
    while i < roots.len {
        let a = tc_roots_get(roots, i);
        if a.root != NO_ID && a.root != ROOT_STATIC && !tc_is_temp(a.root) {
            g_tc_growlog.push(TcGrowLog {
                at_node:   at,
                root:      a.root,
                exact:     (a.flags & RAF_EXACT) != 0,
                is_shrink: false,
                what:      what_sp,
                arr_ty:    arr,
            });
            tc_note_grow_root(a.root, arr);
        }
        i += 1;
    }
}

fn tc_note_shrink_event(at: u32, root: u32, bound: u32, what: const u8[:], t: u32) {
    if root == NO_ID || root == ROOT_STATIC || tc_is_temp(root) { return; }
    g_tc_growlog.push(TcGrowLog {
        at_node:   at,
        root:      root,
        exact:     bound == NO_ID,
        is_shrink: true,
        what:      tc_scratch_add(what),
        arr_ty:    tc_sole_resizable_in(t),
    });
}

fn tc_check_grows_since(base: i64, built: TcRoots, what: const u8[:], t: u32) {
    if tc_stopped() || base >= g_tc_growlog.len { return; }
    let arr = tc_sole_resizable_in(t);
    let cur_sp = tc_cur_spec();
    var i = base;
    while i < g_tc_growlog.len && !tc_stopped() {
        let e = g_tc_growlog[i];
        if arr != NO_ID && e.arr_ty != NO_ID && !tc_top_const_eq(arr, e.arr_ty) {
            i += 1;
            continue;
        }
        var bi: i64 = 0;
        while bi < built.len && !tc_stopped() {
            let b = tc_roots_get(built, bi);
            let may = tc_may_alias_roots(e.root, e.exact, b.root, (b.flags & RAF_EXACT) != 0, cur_sp);
            if may != AL_NO {
                g_tc_msg.clear();
                g_tc_msg.append("cannot ");
                g_tc_msg.append(tc_scratch_str(e.what));
                g_tc_msg.append(": ");
                g_tc_msg.append(what);
                g_tc_msg.append(" is still under construction, and the ");
                if e.is_shrink { g_tc_msg.append("shrink would free the storage it is built in"); }
                else { g_tc_msg.append("growth would land inside it"); }
                g_tc_msg.append(" (§1.3)");
                if may == AL_YES {
                    tc_error_node(e.at_node, g_tc_msg[..]);
                    return;
                }
                g_tc_grow_conflicts.push(TcGrowConflict {
                    at_node: e.at_node,
                    spec_id: cur_sp,
                    grown:   e.root,
                    built:   b.root,
                    msg:     ast_text_add(g_tc_msg[..]),
                });
            }
            bi += 1;
        }
        i += 1;
    }
}

fn tc_apply_callee_grows(at: u32, spec_id: u32, arg_base: i64, nwritten: i64, fn_name: const u8[:]) {
    if spec_id == NO_ID || tc_stopped() { return; }
    let sp = g_tc_specs[spec_id as i64];
    let f = g_ast_fns[sp.fn_id as i64];
    if (f.flags2 & FNF2_TASK_ERASED) != 0 {
        var gi: i64 = 0;
        while gi < g_tc_glob_vids.len && !tc_stopped() {
            let gd = g_tc_glob_vids[gi];
            if gd != NO_ID && gd < g_tc_vars.len {
                let gvd = g_tc_vars[gd as i64];
                if (gvd.flags & VF_ISVAR) != 0 && gvd.type_id != NO_ID && !tc_is_ref_or_slice(gvd.type_id) {
                    if tc_class_of(gvd.type_id) == SC_RESIZABLE {
                        g_tc_msg2.clear();
                        g_tc_msg2.append("run erased task ");
                        g_tc_msg2.append(fn_name);
                        g_tc_msg2.append(", which may grow ");
                        g_tc_msg2.append(ast_str(gvd.name));
                        tc_note_grow(at, tc_roots_single(gd, true), g_tc_msg2[..], tc_load_type(gvd.type_id));
                    }
                    var ci_g: u32 = 0;
                    while ci_g < gvd.comps_len && !tc_stopped() {
                        let cv = g_tc_var_ids[(gvd.comps_off + ci_g) as i64];
                        if cv != NO_ID && cv < g_tc_vars.len {
                            let cvd = g_tc_vars[cv as i64];
                            if cvd.type_id != NO_ID && !tc_is_ref_or_slice(cvd.type_id) &&
                               tc_class_of(cvd.type_id) == SC_RESIZABLE {
                                g_tc_msg2.clear();
                                g_tc_msg2.append("run erased task ");
                                g_tc_msg2.append(fn_name);
                                g_tc_msg2.append(", which may grow ");
                                g_tc_msg2.append(ast_str(cvd.name));
                                tc_note_grow(at, tc_roots_single(cv, true), g_tc_msg2[..], tc_load_type(cvd.type_id));
                            }
                        }
                        ci_g += 1;
                    }
                }
            }
            gi += 1;
        }
        return;
    }
    if (f.flags & FNF_EXTERN) != 0 {
        var i: u32 = 0;
        while i < sp.argtypes_len && i < nwritten {
            let pt = g_tc_type_ids[(sp.argtypes_off + i) as i64];
            if tc_is_plain_ref(pt) && tc_class_of(g_ast_types[pt as i64].sub) == SC_RESIZABLE {
                let av = g_tc_arg_vals[arg_base + i];
                let r = tc_roots_root(av.prov.roots);
                if r != NO_ID && r != ROOT_STATIC && !tc_is_temp(r) {
                    g_tc_msg2.clear();
                    g_tc_msg2.append("call ");
                    g_tc_msg2.append(fn_name);
                    g_tc_msg2.append(", which may grow ");
                    tc_root_name_append(g_tc_msg2, r);
                    tc_note_grow(at, av.prov.roots, g_tc_msg2[..], g_ast_types[pt as i64].sub);
                }
            }
            i += 1;
        }
        return;
    }
    var ghead = sp.grow_head;
    if (sp.flags & SPF_INPROGRESS) != 0 {
        if sp.prev_rec == NO_ID { return; }
        ghead = g_tc_prev_recs[sp.prev_rec as i64].grow_head;
    }
    var cur = ghead;
    while cur != NO_ID {
        let ge = g_tc_grows[cur as i64];
        if ge.kind == 0 {
            let view = (ge.param_idx as u32) >= sp.params_len;
            let idx = if view { (ge.param_idx as u32) - sp.params_len } else { ge.param_idx as u32 };
            if idx < nwritten && idx < sp.argtypes_len {
                let pt = g_tc_type_ids[(sp.argtypes_off + idx) as i64];
                let av = g_tc_arg_vals[arg_base + idx];
                var roots = TcRoots {};
                if view {
                    let has_v, hp = tc_arg_held_prov(pt, av);
                    if has_v { roots = hp.roots; }
                } else if !tc_is_ref_or_slice(pt) && tc_holds_plain_ref(pt) {
                    roots = tc_contents_of(av);
                } else {
                    roots = av.prov.roots;
                }
                let r = tc_roots_root(roots);
                if r != NO_ID && r != ROOT_STATIC && !tc_is_temp(r) {
                    g_tc_msg2.clear();
                    g_tc_msg2.append("call ");
                    g_tc_msg2.append(fn_name);
                    g_tc_msg2.append(", which grows ");
                    tc_root_name_append(g_tc_msg2, r);
                    tc_note_grow(at, roots, g_tc_msg2[..], ge.arr_ty);
                }
            }
        } else if ge.ext_vid != NO_ID && ge.ext_vid < g_tc_vars.len {
            var mapped = TcRoots {};
            var dummy_wr = true;
            var dummy_bv = false;
            tc_map_class_root_to_args(spec_id, TcRootAlt { root: ge.ext_vid, flags: RAF_EXACT },
                                      arg_base, nwritten, false, mapped, dummy_wr, dummy_bv);
            g_tc_msg2.clear();
            g_tc_msg2.append("call ");
            g_tc_msg2.append(fn_name);
            g_tc_msg2.append(", which grows ");
            tc_root_name_append(g_tc_msg2, ge.ext_vid);
            tc_note_grow(at, mapped, g_tc_msg2[..], ge.arr_ty);
        }
        cur = ge.next;
    }
}

fn tc_grow_conflict_distinct(spec_id: u32, cr: u32) -> bool {
    if spec_id == NO_ID || spec_id >= g_tc_specs.len { return false; }
    let sp = g_tc_specs[spec_id as i64];
    var found = false;
    var i: u32 = 0;
    while i < sp.params_len && i < sp.rootargs_len {
        let pvid = g_tc_var_ids[(sp.params_off + i) as i64];
        if tc_projected_from(cr, tc_roots_root(g_tc_vars[pvid as i64].ref_prov.roots)) {
            let ra = g_tc_root_args[(sp.rootargs_off + i) as i64];
            if (ra.flags & RGF_CONCRETE) == 0 || (ra.flags & RGF_EXACT) == 0 { return false; }
            found = true;
        }
        i += 1;
    }
    return found;
}

fn tc_resolve_grow_conflicts() {
    var i: i64 = 0;
    while i < g_tc_grow_conflicts.len {
        let gc = g_tc_grow_conflicts[i];
        if !tc_grow_conflict_distinct(gc.spec_id, gc.grown) ||
           !tc_grow_conflict_distinct(gc.spec_id, gc.built) {
            tc_item_error(gc.at_node, ast_str(gc.msg));
        }
        i += 1;
    }
}

fn tc_may_hold_built(y: u32, lval: u32, target: u32) -> bool {
    if y == NO_ID || target == NO_ID { return false; }
    var t = target;
    var steps: i32 = 0;
    while t != NO_ID && steps < 32 {
        steps += 1;
        if tc_type_eq(y, t) || tc_type_eq(tc_load_type(y), t) { return true; }
        let tt = g_ast_types[t as i64];
        if tt.kind == TY_ARRAY { break; }
        var next = NO_ID;
        if tt.kind == TY_STRUCT {
            let si = tc_get_struct_inst(t);
            if si != NO_ID {
                let inst = g_tc_sinsts[si as i64];
                var fi: u32 = 0;
                while fi < inst.ftypes_len {
                    let ft = g_tc_type_ids[(inst.ftypes_off + fi) as i64];
                    if tc_resizable_array_in(ft) != NO_ID { next = ft; break; }
                    fi += 1;
                }
            }
        } else if tt.kind == TY_ENUM {
            let ei = tc_get_enum_inst(t);
            if ei != NO_ID {
                let einst = g_tc_einsts[ei as i64];
                var vi: u32 = 0;
                while vi < einst.vft_len && next == NO_ID {
                    let run = g_tc_vruns[(einst.vft_off + vi) as i64];
                    var fi: u32 = 0;
                    while fi < run.fields_len {
                        let ft = g_tc_type_ids[(run.ftypes_off + fi) as i64];
                        if tc_resizable_array_in(ft) != NO_ID { next = ft; break; }
                        fi += 1;
                    }
                    vi += 1;
                }
            }
        }
        t = next;
    }
    let lvt = tc_get_node_ty(lval);
    if lvt != NO_ID && g_ast_types[lvt as i64].kind == TY_REF { return tc_can_contain(y, target); }
    let lvn = g_ast_nodes[lval as i64];
    if lvn.kind == NK_DOT {
        var h = tc_get_node_ty(lvn.a);
        if h != NO_ID && g_ast_types[h as i64].kind == TY_REF { h = g_ast_types[h as i64].sub; }
        return h == NO_ID || tc_can_contain(y, h);
    }
    if lvn.kind == NK_IDENT {
        let lv = g_tc_nsym[lval as i64];
        if lv != NO_ID && lv < g_tc_vars.len && g_tc_vars[lv as i64].type_id != NO_ID &&
           g_ast_types[g_tc_vars[lv as i64].type_id as i64].kind != TY_REF {
            return false;
        }
    }
    return tc_can_contain(y, target);
}

fn tc_reaches_built(v: u32, built: u32, exact: bool, lval: u32, target: u32, arr: u32,
                    out_root: u32&) -> u8 {
    if v == NO_ID || v >= g_tc_vars.len { return AL_NO; }
    let vd = g_tc_vars[v as i64];
    let t = vd.type_id;
    if t == NO_ID || g_ast_types[t as i64].kind == TY_SLICE || tc_is_rel_ref(t) { return AL_NO; }
    let isref = g_ast_types[t as i64].kind == TY_REF;
    if isref {
        if !tc_may_hold_built(g_ast_types[t as i64].sub, lval, target) { return AL_NO; }
    } else {
        if !tc_can_contain(t, arr) { return AL_NO; }
    }
    var roots = TcRoots {};
    if isref {
        roots = tc_ref_roots_of(v);
    } else {
        tc_roots_set(roots, v, true, NO_ID, false);
    }
    let cur_sp = tc_cur_spec();
    var worst: u8  = AL_NO;
    var i:     i64 = 0;
    while i < roots.len {
        let a = tc_roots_get(roots, i);
        let may = tc_may_alias_roots(a.root, (a.flags & RAF_EXACT) != 0, built, exact, cur_sp);
        if may != AL_NO {
            if worst == AL_NO || may == AL_YES { out_root = a.root; }
            if may == AL_YES { worst = AL_YES; }
            else if worst != AL_YES { worst = AL_DEFER; }
        }
        i += 1;
    }
    return worst;
}

fn tc_dot_field_type(dot_nid: u32) -> u32 {
    if dot_nid == NO_ID || dot_nid >= g_ast_nodes.len { return NO_ID; }
    let dn = g_ast_nodes[dot_nid as i64];
    if dn.kind != NK_DOT || (g_tc_nflags[dot_nid as i64] & TCNF_LVALUE) == 0 { return NO_ID; }
    var ot = tc_get_node_ty(dn.a);
    if ot == NO_ID { return NO_ID; }
    if g_ast_types[ot as i64].kind == TY_REF { ot = g_ast_types[ot as i64].sub; }
    let fi = g_tc_naux[dot_nid as i64];
    let ott = g_ast_types[ot as i64];
    if ott.kind == TY_STRUCT {
        let si = tc_get_struct_inst(ot);
        if si != NO_ID && fi < g_tc_sinsts[si as i64].ftypes_len {
            return g_tc_type_ids[(g_tc_sinsts[si as i64].ftypes_off + fi) as i64];
        }
    } else if ott.kind == TY_VARIANT {
        let ei = tc_get_enum_inst(ott.sub);
        if ei != NO_ID && ott.variant_idx < g_tc_einsts[ei as i64].vft_len {
            let run = g_tc_vruns[(g_tc_einsts[ei as i64].vft_off + ott.variant_idx) as i64];
            if fi < run.fields_len { return g_tc_type_ids[(run.ftypes_off + fi) as i64]; }
        }
    }
    return NO_ID;
}

fn tc_fields_apart(use_nid: u32, lval: u32, target: u32) -> bool {
    let ub = g_sh_fa_u.len;
    let lb = g_sh_fa_l.len;
    var cur = use_nid;
    while cur != NO_ID && cur < g_ast_nodes.len && g_ast_nodes[cur as i64].kind == NK_DOT {
        if (g_tc_nflags[cur as i64] & TCNF_LVALUE) == 0 {
            if g_sh_fa_u.len > ub { g_sh_fa_u.pop_n(g_sh_fa_u.len - ub); }
            return false;
        }
        g_sh_fa_u.push(cur);
        cur = g_ast_nodes[cur as i64].a;
    }
    let uvar = if cur != NO_ID && cur < g_ast_nodes.len && g_ast_nodes[cur as i64].kind == NK_IDENT {
        g_tc_nsym[cur as i64]
    } else {
        NO_ID
    };
    cur = lval;
    while cur != NO_ID && cur < g_ast_nodes.len && g_ast_nodes[cur as i64].kind == NK_DOT {
        if (g_tc_nflags[cur as i64] & TCNF_LVALUE) == 0 {
            if g_sh_fa_u.len > ub { g_sh_fa_u.pop_n(g_sh_fa_u.len - ub); }
            if g_sh_fa_l.len > lb { g_sh_fa_l.pop_n(g_sh_fa_l.len - lb); }
            return false;
        }
        g_sh_fa_l.push(cur);
        cur = g_ast_nodes[cur as i64].a;
    }
    let lvar = if cur != NO_ID && cur < g_ast_nodes.len && g_ast_nodes[cur as i64].kind == NK_IDENT {
        g_tc_nsym[cur as i64]
    } else {
        NO_ID
    };
    let ulen = g_sh_fa_u.len - ub;
    let llen = g_sh_fa_l.len - lb;
    var res = false;
    if uvar != NO_ID && uvar == lvar {
        var step: i64 = 1;
        while step <= ulen && step <= llen {
            let un = g_sh_fa_u[ub + ulen - step];
            let ln = g_sh_fa_l[lb + llen - step];
            if g_tc_naux[un as i64] != g_tc_naux[ln as i64] {
                let ft = tc_dot_field_type(g_sh_fa_u[ub]);
                if ft != NO_ID {
                    let lvt = tc_get_node_ty(lval);
                    if lvt != NO_ID && g_ast_types[lvt as i64].kind == TY_REF && tc_can_contain(ft, target) {
                        res = false;
                    } else if tc_is_flat(ft) {
                        res = true;
                    } else {
                        let rbase = g_tc_tmp_types2.len;
                        tc_reached_through_refs_list(ft, rbase);
                        res = true;
                        var ri = rbase;
                        while ri < g_tc_tmp_types2.len {
                            if tc_may_hold_built(g_tc_tmp_types2[ri], lval, target) { res = false; break; }
                            ri += 1;
                        }
                        if g_tc_tmp_types2.len > rbase { g_tc_tmp_types2.pop_n(g_tc_tmp_types2.len - rbase); }
                    }
                }
                break;
            }
            step += 1;
        }
    }
    if g_sh_fa_u.len > ub { g_sh_fa_u.pop_n(g_sh_fa_u.len - ub); }
    if g_sh_fa_l.len > lb { g_sh_fa_l.pop_n(g_sh_fa_l.len - lb); }
    return res;
}

recursive fn tc_bu_visit_spec(sp_id: u32, wbase: i64, nbase: i64, pending: bool&) {
    if sp_id == NO_ID || sp_id >= g_tc_specs.len { return; }
    let sp = g_tc_specs[sp_id as i64];
    if (g_ast_fns[sp.fn_id as i64].flags & FNF_EXTERN) != 0 { return; }
    var wi = wbase;
    while wi < g_sh_bu_walked.len {
        if g_sh_bu_walked[wi] == sp_id { return; }
        wi += 1;
    }
    g_sh_bu_walked.push(sp_id);
    if (sp.flags & SPF_INPROGRESS) != 0 && sp.prev_rec == NO_ID {
        pending = true;
        return;
    }
    tc_bu_walk_body_uses(sp.body, wbase, nbase, pending);
}

recursive fn tc_bu_walk_body_uses(nid: u32, wbase: i64, nbase: i64, pending: bool&) {
    if nid == NO_ID || nid >= g_ast_nodes.len { return; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_FNDECL || k == NK_FUNVAL { return; }
    if k == NK_ASSIGN && n.op == TK_DOTASSIGN && n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_IDENT {
        tc_bu_walk_body_uses(n.b, wbase, nbase, pending);
        return;
    }
    var base = nid;
    var prev_dot = NO_ID;
    while base != NO_ID && base < g_ast_nodes.len && g_ast_nodes[base as i64].kind == NK_DOT &&
          (g_tc_nflags[base as i64] & TCNF_LVALUE) != 0 {
        prev_dot = base;
        base = g_ast_nodes[base as i64].a;
    }
    if base != NO_ID && base < g_ast_nodes.len && g_ast_nodes[base as i64].kind == NK_IDENT {
        var vid = g_tc_nsym[base as i64];
        if vid != NO_ID && vid < g_tc_vars.len {
            if prev_dot != NO_ID {
                let bvd = g_tc_vars[vid as i64];
                if bvd.type_id != NO_ID {
                    var bt = bvd.type_id;
                    if g_ast_types[bt as i64].kind == TY_REF { bt = g_ast_types[bt as i64].sub; }
                    if bt != NO_ID && g_ast_types[bt as i64].kind == TY_STRUCT &&
                       tc_class_of(bt) == SC_ROOT && bvd.comps_len > 0 {
                        let fi_r = tc_find_struct_field(g_ast_types[bt as i64].sub, g_ast_nodes[prev_dot as i64].text);
                        if fi_r >= 0 && (fi_r as u32) < bvd.comps_len {
                            vid = g_tc_var_ids[(bvd.comps_off + (fi_r as u32)) as i64];
                        }
                    }
                }
            }
            g_sh_bu_named.push(vid);
        }
        if base != nid { return; }
    }
    if k == NK_CALL {
        if (g_tc_nflags[nid as i64] & TCNF_HAS_CINFO) != 0 {
            let ci = g_tc_calls[g_tc_naux[nid as i64] as i64];
            if ci.spec_id != NO_ID { tc_bu_visit_spec(ci.spec_id, wbase, nbase, pending); }
            var di: u32 = 0;
            while di < ci.dispatch_len {
                tc_bu_visit_spec(g_tc_spec_ids[(ci.dispatch_off + di) as i64], wbase, nbase, pending);
                di += 1;
            }
            var ti: u32 = 0;
            while ti < ci.scope_tasks_len {
                tc_bu_visit_spec(g_tc_spec_ids[(ci.scope_tasks_off + ti) as i64], wbase, nbase, pending);
                ti += 1;
            }
            if (ci.flags & CF_TASK_SCOPE) != 0 {
                var dti: i64 = 0;
                while dti < g_tc_scope_dyn_tasks.len {
                    if g_tc_scope_dyn_tasks[dti].scope_nid == nid {
                        tc_bu_visit_spec(g_tc_scope_dyn_tasks[dti].spec_id, wbase, nbase, pending);
                    }
                    dti += 1;
                }
            }
            if ci.scope_ctrl != NO_ID && ci.scope_ctrl < g_tc_vars.len && (ci.flags & CF_SCOPE_OP) != 0 {
                let snid = g_tc_vars[ci.scope_ctrl as i64].task_scope;
                if snid != NO_ID && (g_tc_nflags[snid as i64] & TCNF_HAS_CINFO) != 0 {
                    let sci = g_tc_calls[g_tc_naux[snid as i64] as i64];
                    var sti: u32 = 0;
                    while sti < sci.scope_tasks_len {
                        tc_bu_visit_spec(g_tc_spec_ids[(sci.scope_tasks_off + sti) as i64], wbase, nbase, pending);
                        sti += 1;
                    }
                    var dti: i64 = 0;
                    while dti < g_tc_scope_dyn_tasks.len {
                        if g_tc_scope_dyn_tasks[dti].scope_nid == snid {
                            tc_bu_visit_spec(g_tc_scope_dyn_tasks[dti].spec_id, wbase, nbase, pending);
                        }
                        dti += 1;
                    }
                }
            }
            var fi: u32 = 0;
            while fi < ci.fmtspecs_len {
                tc_bu_visit_spec(g_tc_spec_ids[(ci.fmtspecs_off + fi) as i64], wbase, nbase, pending);
                fi += 1;
            }
            if ci.fv_body != NO_ID { tc_bu_walk_body_uses(ci.fv_body, wbase, nbase, pending); }
        } else if g_tc_nsym[nid as i64] != NO_ID && g_tc_nsym[nid as i64] < g_tc_specs.len {
            tc_bu_visit_spec(g_tc_nsym[nid as i64], wbase, nbase, pending);
        }
        tc_bu_walk_body_uses(n.a, wbase, nbase, pending);
        let cd = g_ast_calls[n.b as i64];
        var ai: u32 = 0;
        while ai < cd.args_len {
            tc_bu_walk_body_uses(g_ast_node_ids[(cd.args_off + ai) as i64], wbase, nbase, pending);
            ai += 1;
        }
        return;
    }
    if k == NK_BLOCK {
        var i: u32 = 0;
        while i < n.b { tc_bu_walk_body_uses(g_ast_node_ids[(n.a + i) as i64], wbase, nbase, pending); i += 1; }
        tc_bu_walk_body_uses(n.c, wbase, nbase, pending);
        return;
    }
    if k == NK_IFEXPR {
        tc_bu_walk_body_uses(n.a, wbase, nbase, pending);
        tc_bu_walk_body_uses(n.b, wbase, nbase, pending);
        tc_bu_walk_body_uses(n.c, wbase, nbase, pending);
        return;
    }
    if k == NK_MATCHEXPR {
        tc_bu_walk_body_uses(n.a, wbase, nbase, pending);
        var i: u32 = 0;
        while i < n.c { tc_bu_walk_body_uses(g_ast_arms[(n.b + i) as i64].body, wbase, nbase, pending); i += 1; }
        return;
    }
    if k == NK_WHILE || k == NK_BINARY || k == NK_ASSIGN || k == NK_INDEX || k == NK_RANGEEXPR {
        tc_bu_walk_body_uses(n.a, wbase, nbase, pending);
        tc_bu_walk_body_uses(n.b, wbase, nbase, pending);
        return;
    }
    if k == NK_FORLOOP {
        let fd = g_ast_fors[n.b as i64];
        tc_bu_walk_body_uses(fd.iter, wbase, nbase, pending);
        tc_bu_walk_body_uses(fd.body, wbase, nbase, pending);
        return;
    }
    if k == NK_LOOPEXPR || k == NK_EARLYBLOCK || k == NK_INLINEBLOCK || k == NK_DEFER ||
       k == NK_UNARY || k == NK_DOT || k == NK_ASCAST || k == NK_BREAK {
        tc_bu_walk_body_uses(n.a, wbase, nbase, pending);
        return;
    }
    if k == NK_RETURN {
        var i: u32 = 0;
        while i < n.b { tc_bu_walk_body_uses(g_ast_node_ids[(n.a + i) as i64], wbase, nbase, pending); i += 1; }
        return;
    }
    if k == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        var i: u32 = 0;
        while i < vd.inits_len { tc_bu_walk_body_uses(g_ast_node_ids[(vd.inits_off + i) as i64], wbase, nbase, pending); i += 1; }
        return;
    }
    if k == NK_SLICEEXPR {
        tc_bu_walk_body_uses(n.a, wbase, nbase, pending);
        tc_bu_walk_body_uses(n.b, wbase, nbase, pending);
        tc_bu_walk_body_uses(n.c, wbase, nbase, pending);
        return;
    }
    if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG1) != 0 {
            tc_bu_walk_body_uses(n.c, wbase, nbase, pending);
        } else if (n.flags & NF_FLAG0) != 0 {
            tc_bu_walk_body_uses(n.a, wbase, nbase, pending);
            tc_bu_walk_body_uses(n.b, wbase, nbase, pending);
        } else {
            tc_bu_walk_body_uses(n.c, wbase, nbase, pending);
            var i: u32 = 0;
            while i < n.b { tc_bu_walk_body_uses(g_ast_node_ids[(n.a + i) as i64], wbase, nbase, pending); i += 1; }
        }
        return;
    }
    if k == NK_STRUCTLIT {
        let sd = g_ast_slits[n.b as i64];
        tc_bu_walk_body_uses(sd.spread, wbase, nbase, pending);
        var i: u32 = 0;
        while i < sd.inits_len { tc_bu_walk_body_uses(g_ast_inits[(sd.inits_off + i) as i64].val, wbase, nbase, pending); i += 1; }
        return;
    }
}

recursive fn tc_bu_add_unique(out_base: i64, v: u32) {
    if v == NO_ID || v >= g_tc_vars.len { return; }
    var i = out_base;
    while i < g_sh_bu_seen.len {
        if g_sh_bu_seen[i] == v { return; }
        i += 1;
    }
    g_sh_bu_seen.push(v);
    let vd = g_tc_vars[v as i64];
    var ci: u32 = 0;
    while ci < vd.comps_len {
        let c = g_tc_var_ids[(vd.comps_off + ci) as i64];
        if c != NO_ID { tc_bu_add_unique(out_base, c); }
        ci += 1;
    }
}

fn tc_named_outside(spec_id: u32, out_base: i64) -> bool {
    let wbase = g_sh_bu_walked.len;
    let nbase = g_sh_bu_named.len;
    var pending = false;
    tc_bu_visit_spec(spec_id, wbase, nbase, pending);
    var ni = nbase;
    while ni < g_sh_bu_named.len {
        let v = g_sh_bu_named[ni];
        if v != NO_ID && v < g_tc_vars.len {
            let vd = g_tc_vars[v as i64];
            var in_walked = false;
            if (vd.flags & VF_ISGLOBAL) == 0 {
                var wi = wbase;
                while wi < g_sh_bu_walked.len {
                    if g_sh_bu_walked[wi] == vd.owner_spec { in_walked = true; break; }
                    wi += 1;
                }
            }
            if (vd.flags & VF_ISGLOBAL) != 0 || !in_walked {
                tc_bu_add_unique(out_base, v);
            }
        }
        ni += 1;
    }
    if pending {
        var gi: i64 = 0;
        while gi < g_tc_global_vds.len {
            let gn = g_tc_global_vds[gi];
            let gvd = g_tc_nsym[gn as i64];
            if gvd != NO_ID { tc_bu_add_unique(out_base, gvd); }
            gi += 1;
        }
        var si: i64 = 0;
        while si < g_tc_scope_vars.len {
            tc_bu_add_unique(out_base, g_tc_scope_vars[si]);
            si += 1;
        }
    }
    if g_sh_bu_walked.len > wbase { g_sh_bu_walked.pop_n(g_sh_bu_walked.len - wbase); }
    if g_sh_bu_named.len > nbase { g_sh_bu_named.pop_n(g_sh_bu_named.len - nbase); }
    return pending;
}

fn tc_bu_report(at: u32, may: u8, root: u32, b_root: u32, how: const u8[:], why: const u8[:], what: const u8[:]) {
    g_tc_msg.clear();
    g_tc_msg.append("cannot ");
    g_tc_msg.append(how);
    g_tc_msg.append(" in the value assigned to ");
    g_tc_msg.append(what);
    g_tc_msg.append(": ");
    if why.len > 0 {
        g_tc_msg.append(why);
        g_tc_msg.append(", and ");
    }
    g_tc_msg.append("that value is built over the old contents of ");
    g_tc_msg.append(what);
    g_tc_msg.append(" (§4.4); build it in a variable of its own, and assign copy() of that");
    if may == AL_YES {
        tc_error_node(at, g_tc_msg[..]);
        return;
    }
    g_tc_grow_conflicts.push(TcGrowConflict {
        at_node: at,
        spec_id: tc_cur_spec(),
        grown:   root,
        built:   b_root,
        msg:     ast_text_add(g_tc_msg[..]),
    });
}

fn tc_bu_check_var(at: u32, v: u32, how: const u8[:], via: const u8[:], lval: u32, target: u32,
                   built: TcRoots, arr: u32, lvvar: u32, what: const u8[:]) {
    if v == NO_ID || v >= g_tc_vars.len || tc_stopped() { return; }
    var bi: i64 = 0;
    while bi < built.len && !tc_stopped() {
        let b = tc_roots_get(built, bi);
        if b.root != NO_ID && b.root != ROOT_STATIC && !tc_is_temp(b.root) {
            var root = NO_ID;
            let may = tc_reaches_built(v, b.root, (b.flags & RAF_EXACT) != 0, lval, target, arr, root);
            if may != AL_NO {
                let refers = g_tc_vars[v as i64].type_id != NO_ID &&
                             g_ast_types[g_tc_vars[v as i64].type_id as i64].kind == TY_REF && v != lvvar;
                g_tc_msg2.clear();
                if via.len == 0 {
                    if refers {
                        g_tc_msg2.append(ast_str(g_tc_vars[v as i64].name));
                        g_tc_msg2.append(" may refer to ");
                        g_tc_msg2.append(what);
                    }
                } else {
                    g_tc_msg2.append(via);
                    if refers {
                        g_tc_msg2.append(", which may refer to ");
                        g_tc_msg2.append(what);
                    }
                }
                let why_sp = tc_scratch_add(g_tc_msg2[..]);
                tc_bu_report(at, may, root, b.root, how, tc_scratch_str(why_sp), what);
            }
        }
        bi += 1;
    }
}

fn tc_bu_check_read(id_nid: u32, path_nid: u32, lval: u32, target: u32, built: TcRoots, what: const u8[:]) {
    let v = g_tc_nsym[id_nid as i64];
    let vt = tc_dot_field_type(path_nid);
    if v == NO_ID || v >= g_tc_vars.len || vt == NO_ID { return; }
    let vd = g_tc_vars[v as i64];
    if vd.type_id == NO_ID { return; }
    let rbase = g_tc_tmp_types2.len;
    tc_reached_through_refs_list(vt, rbase);
    var any_hold = false;
    var ri = rbase;
    while ri < g_tc_tmp_types2.len {
        if tc_may_hold_built(g_tc_tmp_types2[ri], lval, target) { any_hold = true; break; }
        ri += 1;
    }
    if g_tc_tmp_types2.len > rbase { g_tc_tmp_types2.pop_n(g_tc_tmp_types2.len - rbase); }
    if !any_hold { return; }
    var at = TcRoots {};
    if tc_is_ref_or_slice(vd.type_id) {
        at = tc_ref_roots_of(v);
        tc_roots_weaken(at);
    } else if (vd.flags & VF_ISGLOBAL) == 0 && !vd.contents.unknown {
        at = vd.contents;
    } else {
        tc_roots_set(at, v, false, NO_ID, false);
    }
    let cur_sp = tc_cur_spec();
    var bi: i64 = 0;
    while bi < built.len && !tc_stopped() {
        let b = tc_roots_get(built, bi);
        if b.root != NO_ID && b.root != ROOT_STATIC && !tc_is_temp(b.root) {
            var ai: i64 = 0;
            while ai < at.len {
                let a = tc_roots_get(at, ai);
                let may = tc_may_alias_roots(a.root, (a.flags & RAF_EXACT) != 0, b.root, (b.flags & RAF_EXACT) != 0, cur_sp);
                if may != AL_NO {
                    let st_mr = g_tc_scratch_text.len;
                    let p_sp = tc_expr_scratch(path_nid, ast_str(vd.name));
                    g_tc_msg2.clear();
                    g_tc_msg2.append("use ");
                    g_tc_msg2.append(tc_scratch_str(p_sp));
                    let how_sp = tc_scratch_add(g_tc_msg2[..]);
                    g_tc_msg2.clear();
                    g_tc_msg2.append(tc_scratch_str(p_sp));
                    g_tc_msg2.append(" may refer to ");
                    g_tc_msg2.append(what);
                    let why_sp = tc_scratch_add(g_tc_msg2[..]);
                    tc_bu_report(id_nid, may, a.root, b.root, tc_scratch_str(how_sp), tc_scratch_str(why_sp), what);
                    if g_tc_scratch_text.len > st_mr { g_tc_scratch_text.pop_n(g_tc_scratch_text.len - st_mr); }
                    break;
                }
                ai += 1;
            }
        }
        bi += 1;
    }
}

fn tc_bu_check_callee(call_nid: u32, sp_id: u32, is_scope_ctrl: bool, lval: u32, target: u32,
                      built: TcRoots, arr: u32, lvvar: u32, what: const u8[:]) {
    if sp_id == NO_ID || sp_id >= g_tc_specs.len || tc_stopped() { return; }
    let sbase = g_sh_bu_seen.len;
    let pending = tc_named_outside(sp_id, sbase);
    let fn_nm = ast_str(g_ast_fns[g_tc_specs[sp_id as i64].fn_id as i64].name);
    var i = sbase;
    while i < g_sh_bu_seen.len && !tc_stopped() {
        let v = g_sh_bu_seen[i];
        let vnm = ast_str(g_tc_vars[v as i64].name);
        let st_m = g_tc_scratch_text.len;
        if is_scope_ctrl {
            g_tc_msg2.clear();
            g_tc_msg2.append("a task may use ");
            g_tc_msg2.append(vnm);
            let via_sp = tc_scratch_add(g_tc_msg2[..]);
            tc_bu_check_var(call_nid, v, "call task scope", tc_scratch_str(via_sp), lval, target, built, arr, lvvar, what);
        } else {
            g_tc_msg2.clear();
            g_tc_msg2.append("call ");
            g_tc_msg2.append(fn_nm);
            let how_sp = tc_scratch_add(g_tc_msg2[..]);
            g_tc_msg2.clear();
            g_tc_msg2.append(fn_nm);
            if pending { g_tc_msg2.append(", still being checked, may use "); }
            else { g_tc_msg2.append(" uses "); }
            g_tc_msg2.append(vnm);
            let via_sp = tc_scratch_add(g_tc_msg2[..]);
            tc_bu_check_var(call_nid, v, tc_scratch_str(how_sp), tc_scratch_str(via_sp), lval, target, built, arr, lvvar, what);
        }
        if g_tc_scratch_text.len > st_m { g_tc_scratch_text.pop_n(g_tc_scratch_text.len - st_m); }
        i += 1;
    }
    if g_sh_bu_seen.len > sbase { g_sh_bu_seen.pop_n(g_sh_bu_seen.len - sbase); }
}

recursive fn tc_bu_walk_rhs(nid: u32, lval: u32, target: u32, built: TcRoots, arr: u32,
                            lvvar: u32, what: const u8[:]) {
    if nid == NO_ID || nid >= g_ast_nodes.len || tc_stopped() { return; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_FNDECL || k == NK_FUNVAL { return; }
    if k == NK_ASSIGN && n.op == TK_DOTASSIGN && n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_IDENT {
        tc_bu_walk_rhs(n.b, lval, target, built, arr, lvvar, what);
        return;
    }
    var base = nid;
    while base != NO_ID && base < g_ast_nodes.len && g_ast_nodes[base as i64].kind == NK_DOT &&
          (g_tc_nflags[base as i64] & TCNF_LVALUE) != 0 {
        base = g_ast_nodes[base as i64].a;
    }
    if base != NO_ID && base < g_ast_nodes.len && g_ast_nodes[base as i64].kind == NK_IDENT {
        let vid = g_tc_nsym[base as i64];
        if vid != NO_ID && vid < g_tc_vars.len {
            if !tc_fields_apart(nid, lval, target) {
                let st_m2 = g_tc_scratch_text.len;
                let n_sp = tc_expr_scratch(nid, ast_str(g_tc_vars[vid as i64].name));
                g_tc_msg2.clear();
                g_tc_msg2.append("use ");
                g_tc_msg2.append(tc_scratch_str(n_sp));
                let how_sp = tc_scratch_add(g_tc_msg2[..]);
                tc_bu_check_var(base, vid, tc_scratch_str(how_sp), "", lval, target, built, arr, lvvar, what);
                if g_tc_scratch_text.len > st_m2 { g_tc_scratch_text.pop_n(g_tc_scratch_text.len - st_m2); }
                if base != nid && !tc_stopped() {
                    tc_bu_check_read(base, nid, lval, target, built, what);
                }
            }
        }
        if base != nid { return; }
    }
    if tc_stopped() { return; }
    if k == NK_CALL {
        if (g_tc_nflags[nid as i64] & TCNF_HAS_CINFO) != 0 {
            let ci = g_tc_calls[g_tc_naux[nid as i64] as i64];
            if ci.spec_id != NO_ID {
                tc_bu_check_callee(nid, ci.spec_id, false, lval, target, built, arr, lvvar, what);
            }
            var di: u32 = 0;
            while di < ci.dispatch_len && !tc_stopped() {
                tc_bu_check_callee(nid, g_tc_spec_ids[(ci.dispatch_off + di) as i64], false, lval, target, built, arr, lvvar, what);
                di += 1;
            }
            var ti: u32 = 0;
            while ti < ci.scope_tasks_len && !tc_stopped() {
                tc_bu_check_callee(nid, g_tc_spec_ids[(ci.scope_tasks_off + ti) as i64], false, lval, target, built, arr, lvvar, what);
                ti += 1;
            }
            if (ci.flags & CF_TASK_SCOPE) != 0 {
                var dti: i64 = 0;
                while dti < g_tc_scope_dyn_tasks.len && !tc_stopped() {
                    if g_tc_scope_dyn_tasks[dti].scope_nid == nid {
                        tc_bu_check_callee(nid, g_tc_scope_dyn_tasks[dti].spec_id, false, lval, target, built, arr, lvvar, what);
                    }
                    dti += 1;
                }
            }
            if ci.scope_ctrl != NO_ID && ci.scope_ctrl < g_tc_vars.len && (ci.flags & CF_SCOPE_OP) != 0 {
                let snid = g_tc_vars[ci.scope_ctrl as i64].task_scope;
                if snid != NO_ID && (g_tc_nflags[snid as i64] & TCNF_HAS_CINFO) != 0 {
                    let sci = g_tc_calls[g_tc_naux[snid as i64] as i64];
                    var sti: u32 = 0;
                    while sti < sci.scope_tasks_len && !tc_stopped() {
                        tc_bu_check_callee(nid, g_tc_spec_ids[(sci.scope_tasks_off + sti) as i64], true, lval, target, built, arr, lvvar, what);
                        sti += 1;
                    }
                    var dti: i64 = 0;
                    while dti < g_tc_scope_dyn_tasks.len && !tc_stopped() {
                        if g_tc_scope_dyn_tasks[dti].scope_nid == snid {
                            tc_bu_check_callee(nid, g_tc_scope_dyn_tasks[dti].spec_id, true, lval, target, built, arr, lvvar, what);
                        }
                        dti += 1;
                    }
                }
            }
            var fi: u32 = 0;
            while fi < ci.fmtspecs_len && !tc_stopped() {
                tc_bu_check_callee(nid, g_tc_spec_ids[(ci.fmtspecs_off + fi) as i64], false, lval, target, built, arr, lvvar, what);
                fi += 1;
            }
            if ci.fv_body != NO_ID { tc_bu_walk_rhs(ci.fv_body, lval, target, built, arr, lvvar, what); }
        } else if g_tc_nsym[nid as i64] != NO_ID && g_tc_nsym[nid as i64] < g_tc_specs.len {
            tc_bu_check_callee(nid, g_tc_nsym[nid as i64], false, lval, target, built, arr, lvvar, what);
        }
        tc_bu_walk_rhs(n.a, lval, target, built, arr, lvvar, what);
        let cd = g_ast_calls[n.b as i64];
        var ai: u32 = 0;
        while ai < cd.args_len && !tc_stopped() {
            tc_bu_walk_rhs(g_ast_node_ids[(cd.args_off + ai) as i64], lval, target, built, arr, lvvar, what);
            ai += 1;
        }
        return;
    }
    if k == NK_BLOCK {
        var i: u32 = 0;
        while i < n.b && !tc_stopped() { tc_bu_walk_rhs(g_ast_node_ids[(n.a + i) as i64], lval, target, built, arr, lvvar, what); i += 1; }
        tc_bu_walk_rhs(n.c, lval, target, built, arr, lvvar, what);
        return;
    }
    if k == NK_IFEXPR {
        tc_bu_walk_rhs(n.a, lval, target, built, arr, lvvar, what);
        tc_bu_walk_rhs(n.b, lval, target, built, arr, lvvar, what);
        tc_bu_walk_rhs(n.c, lval, target, built, arr, lvvar, what);
        return;
    }
    if k == NK_MATCHEXPR {
        tc_bu_walk_rhs(n.a, lval, target, built, arr, lvvar, what);
        var i: u32 = 0;
        while i < n.c && !tc_stopped() { tc_bu_walk_rhs(g_ast_arms[(n.b + i) as i64].body, lval, target, built, arr, lvvar, what); i += 1; }
        return;
    }
    if k == NK_WHILE || k == NK_BINARY || k == NK_ASSIGN || k == NK_INDEX || k == NK_RANGEEXPR {
        tc_bu_walk_rhs(n.a, lval, target, built, arr, lvvar, what);
        tc_bu_walk_rhs(n.b, lval, target, built, arr, lvvar, what);
        return;
    }
    if k == NK_FORLOOP {
        let fd = g_ast_fors[n.b as i64];
        tc_bu_walk_rhs(fd.iter, lval, target, built, arr, lvvar, what);
        tc_bu_walk_rhs(fd.body, lval, target, built, arr, lvvar, what);
        return;
    }
    if k == NK_LOOPEXPR || k == NK_EARLYBLOCK || k == NK_INLINEBLOCK || k == NK_DEFER ||
       k == NK_UNARY || k == NK_DOT || k == NK_ASCAST || k == NK_BREAK {
        tc_bu_walk_rhs(n.a, lval, target, built, arr, lvvar, what);
        return;
    }
    if k == NK_RETURN {
        var i: u32 = 0;
        while i < n.b && !tc_stopped() { tc_bu_walk_rhs(g_ast_node_ids[(n.a + i) as i64], lval, target, built, arr, lvvar, what); i += 1; }
        return;
    }
    if k == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        var i: u32 = 0;
        while i < vd.inits_len && !tc_stopped() { tc_bu_walk_rhs(g_ast_node_ids[(vd.inits_off + i) as i64], lval, target, built, arr, lvvar, what); i += 1; }
        return;
    }
    if k == NK_SLICEEXPR {
        tc_bu_walk_rhs(n.a, lval, target, built, arr, lvvar, what);
        tc_bu_walk_rhs(n.b, lval, target, built, arr, lvvar, what);
        tc_bu_walk_rhs(n.c, lval, target, built, arr, lvvar, what);
        return;
    }
    if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG1) != 0 {
            tc_bu_walk_rhs(n.c, lval, target, built, arr, lvvar, what);
        } else if (n.flags & NF_FLAG0) != 0 {
            tc_bu_walk_rhs(n.a, lval, target, built, arr, lvvar, what);
            tc_bu_walk_rhs(n.b, lval, target, built, arr, lvvar, what);
        } else {
            tc_bu_walk_rhs(n.c, lval, target, built, arr, lvvar, what);
            var i: u32 = 0;
            while i < n.b && !tc_stopped() { tc_bu_walk_rhs(g_ast_node_ids[(n.a + i) as i64], lval, target, built, arr, lvvar, what); i += 1; }
        }
        return;
    }
    if k == NK_STRUCTLIT {
        let sd = g_ast_slits[n.b as i64];
        tc_bu_walk_rhs(sd.spread, lval, target, built, arr, lvvar, what);
        var i: u32 = 0;
        while i < sd.inits_len && !tc_stopped() { tc_bu_walk_rhs(g_ast_inits[(sd.inits_off + i) as i64].val, lval, target, built, arr, lvvar, what); i += 1; }
        return;
    }
}

fn tc_check_built_uses(rhs: u32, lval: u32, target: u32, built: TcRoots, arr: u32) {
    if tc_stopped() { return; }
    let br = tc_roots_root(built);
    if br == NO_ID || br == ROOT_STATIC || tc_is_temp(br) { return; }
    var base = lval;
    while base != NO_ID && base < g_ast_nodes.len && g_ast_nodes[base as i64].kind == NK_DOT {
        base = g_ast_nodes[base as i64].a;
    }
    let lvvar = if base != NO_ID && base < g_ast_nodes.len && g_ast_nodes[base as i64].kind == NK_IDENT {
        g_tc_nsym[base as i64]
    } else {
        NO_ID
    };
    let st_wb = g_tc_scratch_text.len;
    let fb = if lvvar != NO_ID && lvvar < g_tc_vars.len { ast_str(g_tc_vars[lvvar as i64].name) } else { "array" };
    let lv_sp = tc_expr_scratch(lval, fb);
    let what_sp = ast_text_add(tc_scratch_str(lv_sp));
    if g_tc_scratch_text.len > st_wb { g_tc_scratch_text.pop_n(g_tc_scratch_text.len - st_wb); }
    tc_bu_walk_rhs(rhs, lval, target, built, arr, lvvar, ast_str(what_sp));
}

// ============================================================================
// Task Resize Aliasing, Self-Relative Task Rebuild, & Borrowed Callable Proofs
// ============================================================================

fn tc_task_resize_overlaps(owner: u32, roots: TcRoots) -> bool {
    if owner == NO_ID || owner >= (g_tc_vars.len as u32) { return false; }
    if roots.unknown { return true; }
    let ovd = g_tc_vars[owner as i64];
    var i: i64 = 0;
    while i < roots.len {
        let a = tc_roots_get(roots, i);
        if ovd.comp_owner != NO_ID && ovd.comp_owner == a.root { return true; }
        if tc_may_alias_roots(owner, true, a.root, (a.flags & RAF_EXACT) != 0, ovd.owner_spec) != AL_NO {
            return true;
        }
        i += 1;
    }
    return false;
}

fn tc_trb_overlaps(target: u32, built: TcRoots, roots: TcRoots, tid: u32) -> bool {
    let compat = tid == NO_ID || tc_can_contain(target, tid) || tc_can_contain(tid, target);
    if roots.unknown && compat { return true; }
    let cur_sp = tc_cur_spec();
    var wi: i64 = 0;
    while wi < built.len {
        let w = tc_roots_get(built, wi);
        var ri: i64 = 0;
        while ri < roots.len {
            let r = tc_roots_get(roots, ri);
            if r.root != NO_ID && r.root != ROOT_STATIC {
                if r.root == w.root { return true; }
                if w.root != NO_ID && w.root != ROOT_STATIC && w.root < (g_tc_vars.len as u32) &&
                   g_tc_vars[w.root as i64].comp_owner == r.root {
                    return true;
                }
            }
            if compat && tc_may_alias_roots(r.root, (r.flags & RAF_EXACT) != 0,
                                            w.root, (w.flags & RAF_EXACT) != 0, cur_sp) != AL_NO {
                return true;
            }
            ri += 1;
        }
        wi += 1;
    }
    return false;
}

recursive fn tc_trb_reaches_overlap(part: u32, target: u32, vbase: i64) -> bool {
    if part == NO_ID || tc_stopped() { return false; }
    let t = g_ast_types[part as i64];
    if tc_is_ref_or_slice(part) && !tc_is_rel_ref(part) {
        let pt = tc_load_type(t.sub);
        if pt == NO_ID { return false; }
        let ptt = g_ast_types[pt as i64];
        if ptt.kind == TY_INT && ptt.storage == IS_U8 { return true; }
        return tc_can_contain(target, pt) || tc_can_contain(pt, target);
    }
    if t.kind == TY_ARRAY { return tc_trb_reaches_overlap(t.sub, target, vbase); }
    if t.kind == TY_STRUCT || t.kind == TY_ENUM || t.kind == TY_VARIANT {
        var vi = vbase;
        while vi < g_tc_tmp_vis.len {
            if tc_type_eq(g_tc_tmp_vis[vi], part) { return false; }
            vi += 1;
        }
        g_tc_tmp_vis.push(part);
        if t.kind == TY_STRUCT {
            let si = tc_get_struct_inst(part);
            if si == NO_ID || tc_stopped() { return false; }
            let inst = g_tc_sinsts[si as i64];
            var fi: u32 = 0;
            while fi < inst.ftypes_len {
                if tc_trb_reaches_overlap(g_tc_type_ids[(inst.ftypes_off + fi) as i64], target, vbase) { return true; }
                fi += 1;
            }
            return false;
        }
        let et = if t.kind == TY_VARIANT { t.sub } else { part };
        let ei = tc_get_enum_inst(et);
        if ei == NO_ID || tc_stopped() { return false; }
        let ein = g_tc_einsts[ei as i64];
        var vii: u32 = 0;
        while vii < ein.vft_len {
            if t.kind == TY_VARIANT && vii != t.variant_idx { vii += 1; continue; }
            let run = g_tc_vruns[(ein.vft_off + vii) as i64];
            var fi: u32 = 0;
            while fi < run.fields_len {
                if tc_trb_reaches_overlap(g_tc_type_ids[(run.ftypes_off + fi) as i64], target, vbase) { return true; }
                fi += 1;
            }
            vii += 1;
        }
    }
    return false;
}

fn tc_trb_check_callee(call_nid: u32, sp_id: u32, target: u32, built: TcRoots, what: const u8[:]) {
    if sp_id == NO_ID || sp_id >= (g_tc_specs.len as u32) || tc_stopped() { return; }
    let sbase = g_sh_bu_seen.len;
    let _ = tc_named_outside(sp_id, sbase);
    var i = sbase;
    while i < g_sh_bu_seen.len && !tc_stopped() {
        let v = g_sh_bu_seen[i];
        if v < (g_tc_vars.len as u32) {
            let vd = g_tc_vars[v as i64];
            var t = vd.type_id;
            var hit = false;
            if t != NO_ID {
                if tc_trb_overlaps(target, built, tc_roots_single(v, true), t) { hit = true; }
                if !hit && tc_is_ref_or_slice(t) && !tc_is_rel_ref(t) {
                    let pt = tc_load_type(g_ast_types[t as i64].sub);
                    let rr = if (vd.flags & VF_REFROOTKNOWN) != 0 { vd.ref_prov.roots } else { TcRoots { unknown: true } };
                    if tc_trb_overlaps(target, built, rr, pt) { hit = true; }
                    t = pt;
                }
                if !hit && t != NO_ID && tc_holds_plain_ref(t) {
                    if tc_trb_overlaps(target, built, vd.contents, NO_ID) {
                        hit = true;
                    } else {
                        let vb = g_tc_tmp_vis.len;
                        hit = tc_trb_reaches_overlap(t, target, vb);
                        if g_tc_tmp_vis.len > vb { g_tc_tmp_vis.pop_n(g_tc_tmp_vis.len - vb); }
                    }
                }
            }
            if hit {
                g_tc_msg.clear();
                g_tc_msg.append("a task may use ");
                g_tc_msg.append(ast_str(vd.name));
                g_tc_msg.append(" while ");
                g_tc_msg.append(what);
                g_tc_msg.append(" is being rebuilt in place");
                tc_error_node(call_nid, g_tc_msg[..]);
                break;
            }
        }
        i += 1;
    }
    if g_sh_bu_seen.len > sbase { g_sh_bu_seen.pop_n(g_sh_bu_seen.len - sbase); }
}

recursive fn tc_trb_walk(nid: u32, target: u32, built: TcRoots, what: const u8[:]) {
    if nid == NO_ID || nid >= (g_ast_nodes.len as u32) || tc_stopped() { return; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_FNDECL || k == NK_FUNVAL { return; }
    if k == NK_CALL {
        let cd = g_ast_calls[n.b as i64];
        if cd.task_await != TAW_NONE {
            tc_error_node(nid, "cannot suspend while rebuilding a value with self-relative links and limited arrays");
            return;
        }
        if (g_tc_nflags[nid as i64] & TCNF_HAS_CINFO) != 0 {
            let ci = g_tc_calls[g_tc_naux[nid as i64] as i64];
            if ci.scope_ctrl != NO_ID && ci.scope_ctrl < (g_tc_vars.len as u32) && (ci.flags & CF_SCOPE_OP) != 0 {
                let snid = g_tc_vars[ci.scope_ctrl as i64].task_scope;
                if snid != NO_ID && (g_tc_nflags[snid as i64] & TCNF_HAS_CINFO) != 0 {
                    let sci = g_tc_calls[g_tc_naux[snid as i64] as i64];
                    var sti: u32 = 0;
                    while sti < sci.scope_tasks_len && !tc_stopped() {
                        tc_trb_check_callee(nid, g_tc_spec_ids[(sci.scope_tasks_off + sti) as i64], target, built, what);
                        sti += 1;
                    }
                    var dti: i64 = 0;
                    while dti < g_tc_scope_dyn_tasks.len && !tc_stopped() {
                        if g_tc_scope_dyn_tasks[dti].scope_nid == snid {
                            tc_trb_check_callee(nid, g_tc_scope_dyn_tasks[dti].spec_id, target, built, what);
                        }
                        dti += 1;
                    }
                }
            }
            if ci.fv_body != NO_ID { tc_trb_walk(ci.fv_body, target, built, what); }
        }
        tc_trb_walk(n.a, target, built, what);
        var ai: u32 = 0;
        while ai < cd.args_len && !tc_stopped() {
            tc_trb_walk(g_ast_node_ids[(cd.args_off + ai) as i64], target, built, what);
            ai += 1;
        }
        return;
    }
    if k == NK_BLOCK {
        var i: u32 = 0;
        while i < n.b && !tc_stopped() { tc_trb_walk(g_ast_node_ids[(n.a + i) as i64], target, built, what); i += 1; }
        tc_trb_walk(n.c, target, built, what);
        return;
    }
    if k == NK_IFEXPR || k == NK_SLICEEXPR {
        tc_trb_walk(n.a, target, built, what);
        tc_trb_walk(n.b, target, built, what);
        tc_trb_walk(n.c, target, built, what);
        return;
    }
    if k == NK_MATCHEXPR {
        tc_trb_walk(n.a, target, built, what);
        var i: u32 = 0;
        while i < n.c && !tc_stopped() { tc_trb_walk(g_ast_arms[(n.b + i) as i64].body, target, built, what); i += 1; }
        return;
    }
    if k == NK_WHILE || k == NK_BINARY || k == NK_ASSIGN || k == NK_INDEX || k == NK_RANGEEXPR {
        tc_trb_walk(n.a, target, built, what);
        tc_trb_walk(n.b, target, built, what);
        return;
    }
    if k == NK_FORLOOP {
        let fd = g_ast_fors[n.b as i64];
        tc_trb_walk(fd.iter, target, built, what);
        tc_trb_walk(fd.body, target, built, what);
        return;
    }
    if k == NK_LOOPEXPR || k == NK_EARLYBLOCK || k == NK_INLINEBLOCK || k == NK_DEFER ||
       k == NK_UNARY || k == NK_DOT || k == NK_ASCAST || k == NK_BREAK {
        tc_trb_walk(n.a, target, built, what);
        return;
    }
    if k == NK_RETURN {
        var i: u32 = 0;
        while i < n.b && !tc_stopped() { tc_trb_walk(g_ast_node_ids[(n.a + i) as i64], target, built, what); i += 1; }
        return;
    }
    if k == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        var i: u32 = 0;
        while i < vd.inits_len && !tc_stopped() { tc_trb_walk(g_ast_node_ids[(vd.inits_off + i) as i64], target, built, what); i += 1; }
        return;
    }
    if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG1) != 0 { tc_trb_walk(n.c, target, built, what); }
        else if (n.flags & NF_FLAG0) != 0 { tc_trb_walk(n.a, target, built, what); tc_trb_walk(n.b, target, built, what); }
        else {
            tc_trb_walk(n.c, target, built, what);
            var i: u32 = 0;
            while i < n.b && !tc_stopped() { tc_trb_walk(g_ast_node_ids[(n.a + i) as i64], target, built, what); i += 1; }
        }
        return;
    }
    if k == NK_STRUCTLIT {
        let sd = g_ast_slits[n.b as i64];
        tc_trb_walk(sd.spread, target, built, what);
        var i: u32 = 0;
        while i < sd.inits_len && !tc_stopped() { tc_trb_walk(g_ast_inits[(sd.inits_off + i) as i64].val, target, built, what); i += 1; }
        return;
    }
}

fn tc_check_task_rebuild(rhs: u32, lval: u32, target: u32, built: TcRoots) {
    if tc_stopped() || (built.len == 0 && !built.unknown) { return; }
    var base = lval;
    while base != NO_ID && base < (g_ast_nodes.len as u32) && g_ast_nodes[base as i64].kind == NK_DOT {
        base = g_ast_nodes[base as i64].a;
    }
    let lvvar = if base != NO_ID && base < (g_ast_nodes.len as u32) && g_ast_nodes[base as i64].kind == NK_IDENT {
        g_tc_nsym[base as i64]
    } else {
        NO_ID
    };
    let what = if lvvar != NO_ID && lvvar < (g_tc_vars.len as u32) { ast_str(g_tc_vars[lvvar as i64].name) } else { "storage" };
    tc_trb_walk(rhs, target, built, what);
}

fn tc_stable_callable_capture_root(origin: TcRootAlt) -> bool {
    if (origin.flags & RAF_EXACT) == 0 { return false; }
    let owner = origin.root;
    if owner == ROOT_STATIC || owner == NO_ID { return true; }
    if tc_is_temp(owner) || owner >= (g_tc_vars.len as u32) { return false; }
    let ty = g_tc_vars[owner as i64].type_id;
    return ty != NO_ID && tc_class_of(ty) == SC_FIXED && !tc_task_shared_storage(ty);
}

fn tc_direct_callable_env(owner: u32, env_ty: u32) -> bool {
    if owner == NO_ID || owner == ROOT_STATIC || tc_is_temp(owner) || owner >= (g_tc_vars.len as u32) {
        return false;
    }
    let ty = g_tc_vars[owner as i64].type_id;
    return ty != NO_ID && tc_type_eq(tc_plain_of(ty), tc_plain_of(env_ty));
}

var g_tc_bc_seen_env:  u32[>..<] = [];
var g_tc_bc_seen_hold: u32[>..<] = [];
var g_tc_bc_seen_cls:  u32[>..<] = [];
var g_tc_bc_failed_at: u32       = NO_ID;

recursive fn tc_bc_holder_ok(v: u32) -> bool {
    if v == NO_ID || v == ROOT_STATIC || v >= (g_tc_vars.len as u32) { return false; }
    var si: i64 = 0;
    while si < g_tc_bc_seen_hold.len {
        if g_tc_bc_seen_hold[si] == v { return true; }
        si += 1;
    }
    g_tc_bc_seen_hold.push(v);
    if tc_is_class_root(v) {
        var uid = g_tc_vars[v as i64].class_use_head;
        if uid == NO_ID { return false; }
        while uid != NO_ID {
            let u = g_tc_class_uses[uid as i64];
            if u.roots.unknown { return false; }
            var ai: i64 = 0;
            while ai < u.roots.len {
                let a = tc_roots_get(u.roots, ai);
                if (a.flags & RAF_EXACT) == 0 || a.root == ROOT_STATIC || a.root == NO_ID || !tc_bc_holder_ok(a.root) {
                    return false;
                }
                ai += 1;
            }
            uid = u.next;
        }
        return true;
    }
    if g_tc_vars[v as i64].contents.unknown { return false; }
    var ei: i64 = 0;
    while ei < g_tc_stores.len {
        let e = g_tc_stores[ei];
        if e.container == v {
            let ex = (e.flags & SEF_EXACT) != 0 || ((e.flags & SEF_INCOMING) != 0 && tc_is_class_root(e.root));
            let alt = TcRootAlt { root: e.root, flags: if ex { RAF_EXACT } else { 0 } };
            if !tc_bc_root_ok(alt, e.src) {
                if g_tc_bc_failed_at == NO_ID { g_tc_bc_failed_at = e.at_node; }
                return false;
            }
        }
        ei += 1;
    }
    return true;
}

recursive fn tc_bc_root_ok(origin: TcRootAlt, source: u32) -> bool {
    if tc_stable_callable_capture_root(origin) { return true; }
    let v = origin.root;
    if (origin.flags & RAF_EXACT) == 0 {
        if source != NO_ID && source < (g_tc_vars.len as u32) &&
           (origin.from == source || v == source ||
            (v == ROOT_STATIC && (g_tc_vars[source as i64].flags & VF_ISGLOBAL) != 0)) {
               return tc_bc_holder_ok(source);
           }
        return false;
    }
    if !tc_is_class_root(v) { return false; }
    var si: i64 = 0;
    while si < g_tc_bc_seen_cls.len {
        if g_tc_bc_seen_cls[si] == v { return true; }
        si += 1;
    }
    g_tc_bc_seen_cls.push(v);
    var uid = g_tc_vars[v as i64].class_use_head;
    if uid == NO_ID { return false; }
    while uid != NO_ID {
        let u = g_tc_class_uses[uid as i64];
        if u.roots.unknown { return false; }
        var ai: i64 = 0;
        while ai < u.roots.len {
            if !tc_bc_root_ok(tc_roots_get(u.roots, ai), u.src) { return false; }
            ai += 1;
        }
        uid = u.next;
    }
    return true;
}

recursive fn tc_bc_env_ok(root: u32, env_ty: u32) -> bool {
    if root == NO_ID || root == ROOT_STATIC || root >= (g_tc_vars.len as u32) { return false; }
    var si: i64 = 0;
    while si < g_tc_bc_seen_env.len {
        if g_tc_bc_seen_env[si] == root { return true; }
        si += 1;
    }
    g_tc_bc_seen_env.push(root);
    if tc_direct_callable_env(root, env_ty) {
        return !tc_holds_plain_ref(env_ty) || tc_bc_holder_ok(root);
    }
    if !tc_is_class_root(root) { return false; }
    var uid = g_tc_vars[root as i64].class_use_head;
    if uid == NO_ID { return false; }
    while uid != NO_ID {
        let u = g_tc_class_uses[uid as i64];
        if u.roots.unknown || u.roots.len == 0 { return false; }
        var ai: i64 = 0;
        while ai < u.roots.len {
            let a = tc_roots_get(u.roots, ai);
            if (a.flags & RAF_EXACT) == 0 || !tc_bc_env_ok(a.root, env_ty) { return false; }
            ai += 1;
        }
        uid = u.next;
    }
    return true;
}

fn tc_verify_borrowed_callables() {
    var i: i64 = 0;
    while i < g_tc_borrowed_callables.len && !tc_stopped() {
        let bc = g_tc_borrowed_callables[i];
        g_tc_bc_seen_env.clear();
        g_tc_bc_seen_hold.clear();
        g_tc_bc_seen_cls.clear();
        g_tc_bc_failed_at = NO_ID;
        if !tc_bc_env_ok(bc.root, bc.env_ty) {
            let err_at = if g_tc_bc_failed_at != NO_ID { g_tc_bc_failed_at } else { bc.at_node };
            if g_tc_bc_failed_at != NO_ID || tc_direct_callable_env(bc.root, bc.env_ty) {
                g_tc_msg.clear();
                g_tc_msg.append("borrowed callable captures need read-only references to stable fixed storage");
                if bc.root < (g_tc_vars.len as u32) {
                    g_tc_msg.append(". ");
                    g_tc_msg.append(ast_str(g_tc_vars[bc.root as i64].name));
                    g_tc_msg.append(" is borrowed here");
                }
                tc_error_node(err_at, g_tc_msg[..]);
            } else {
                tc_error_node(err_at, "borrow_callable needs a closure in stable storage at every call site");
            }
            return;
        }
        i += 1;
    }
}
