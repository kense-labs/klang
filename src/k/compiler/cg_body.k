// Pure-K self-hosted compiler — C11 codegen body emitter: locations & views,
// stack construction, text rendering, builtins, task flow & scopes, calls,
// statements, and node dispatchers (`src/codegen_values.h`,
// `src/codegen_construct.h`, `src/codegen_render.h`, `src/codegen_builtins.h`,
// `src/codegen_task_flow.h`, `src/codegen_calls.h`, `src/codegen_stmts.h`,
// `src/codegen_nodes.h`).
//
// Performance & §7.8 safety design:
// - Zero local resizable buffers inside `recursive fn`: all recursive helpers
//   share stack-disciplined global pools (`g_cg_nest`, `g_cg_body_*`) with
//   mark/pop cleanup.
// - Preserves all generated-code runtime optimizations (BCE check elision,
//   hoisted loop array views, K_VEC SIMD including 8-byte f32 pairs, loop
//   divisor magic hoisting, strip-mining/blocking/countdown/sum-reduction,
//   K_F2I/K_F2U checked float-to-int casts, data-stack top caching, NRVO & copy elision).

import strutil;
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
import .cg_frames;
import .cg_values;

// ============================================================================
// Shared Body Scratch Pools & Task-Flow Active Context
// ============================================================================

struct CgTfAwaitSite {
    call_nid: u32   = NO_ID,
    resume:   CgStr = CgStr {},
}

struct CgTfSlotMap {
    vid:  u32 = NO_ID,
    slot: i32 = 0,
}

struct CgTfLoopEntry {
    for_nid: u32 = NO_ID,
    idx:     i32 = 0,
}

struct CgTfOpEntry {
    op_nid:  u32   = NO_ID,
    type_id: u32   = NO_ID,
    name:    CgStr = CgStr {},
}

struct CgTfLitScope {
    lit_nid:   u32 = NO_ID,
    vals_mark: i64 = 0,
}

struct CgTaskScopeTask {
    spec:       u32   = NO_ID,
    task:       CgStr = CgStr {},
    frame:      CgStr = CgStr {},
    loans:      CgStr = CgStr {},
    loan_count: i64   = 0,
}

struct CgTaskScopeRec {
    ctrl_vid:  u32   = NO_ID,
    name:      CgStr = CgStr {},
    fileidx:   i32   = 0,
    line:      u32   = 0,
    tasks_off: u32   = 0,
    tasks_len: u32   = 0,
    dyn_sp:    u32   = NO_ID,
    active:    bool  = false,
}

struct CgOpenedLoop {
    si:       i32 = -1,
    loopid:   i32 = -1,
    div_mark: i64 = 0,
}

struct CgNameScopeSnap {
    vid:       u32   = NO_ID,
    vname_ep:  u32   = 0,
    vname:     CgStr = CgStr {},
    vstk_ep:   u32   = 0,
    vstk:      CgStr = CgStr {},
    vpool_ep:  u32   = 0,
    vpool_fl:  CgStr = CgStr {},
    vpool_stk: CgStr = CgStr {},
}

struct CgViewScopeMark {
    refs_mark:   i64 = 0,
    fields_mark: i64 = 0,
}

// Active task-flow lowering state (populated by cg_emit_task_flow_join in cg_emit.k)
var g_cg_tf_active:                bool                = false;
var g_cg_tf_frame:                 CgStr               = CgStr {};
var g_cg_tf_poll_body:             CgStr               = CgStr {};
var g_cg_tf_pending_input_cleanup: bool                = false;
var g_cg_tf_sites:                 CgTfAwaitSite[>..<] = [];
var g_cg_tf_loops:                 CgTfLoopEntry[>..<] = [];
var g_cg_tf_storage:               CgTfSlotMap[>..<]   = [];
var g_cg_tf_freelists:             CgTfSlotMap[>..<]   = [];
var g_cg_tf_pinned:                CgTfSlotMap[>..<]   = [];
var g_cg_tf_ops:                   CgTfOpEntry[>..<]   = [];
var g_cg_tf_prep_lits:             CgTfLitScope[>..<]  = [];
var g_cg_tf_prep_vals:             u32[>..<]           = [];

// Active task scopes in current function
var g_cg_taskscopes:      CgTaskScopeRec[>..<]  = [];
var g_cg_taskscope_tasks: CgTaskScopeTask[>..<] = [];

// Active NameScope / ViewScope / DivMagic undo stacks (per-function, §7.8)
var g_cg_ns_snaps:   CgNameScopeSnap[>..<] = [];
var g_cg_vs_refs:    u32[>..<]             = [];
var g_cg_vs_fields:  i64[>..<]             = [];
var g_cg_div_added:  CgStr[>..<]           = [];
var g_cg_hoist_divs: CgDivision[>..<]      = [];
var g_cg_b_dst:      CgDst[>..<]           = [];
var g_cg_b_save:     CgStackSave[>..<]     = [];
var g_cg_b_defer:    CgDeferEntry[>..<]    = [];

// Global scratch stacks for §7.8 zero-local-allocation recursion
var g_cg_b_u32:    u32[>..<]   = [];
var g_cg_b_u32_2:  u32[>..<]   = [];
var g_cg_b_str:    CgStr[>..<] = [];
var g_cg_b_str2:   CgStr[>..<] = [];
var g_cg_b_str3:   CgStr[>..<] = [];
var g_cg_b_i32:    i32[>..<]   = [];
var g_cg_b_u8:     u8[>..<]    = [];
var g_cg_b_loc:    CgLoc[>..<] = [];
var g_cg_b_u32_3:  u32[>..<]   = [];
var g_cg_b_tmp_u8: u8[>..]     = [];

// Task holder visitor helper deduplication table
var g_cg_thv_tbl: CgStrSlot[>..] = [];
var g_cg_thv_cnt: i64            = 0;
// Callable thunk deduplication table
var g_cg_cthk_tbl: CgStrSlot[>..] = [];
var g_cg_cthk_cnt: i64            = 0;

fn cg_body_reset_globals() {
    g_cg_tf_active = false;
    g_cg_tf_frame = CgStr {};
    g_cg_tf_poll_body = CgStr {};
    g_cg_tf_pending_input_cleanup = false;
    g_cg_tf_sites.clear();
    g_cg_tf_loops.clear();
    g_cg_tf_storage.clear();
    g_cg_tf_freelists.clear();
    g_cg_tf_pinned.clear();
    g_cg_tf_ops.clear();
    g_cg_tf_prep_lits.clear();
    g_cg_tf_prep_vals.clear();
    g_cg_taskscopes.clear();
    g_cg_taskscope_tasks.clear();
    g_cg_ns_snaps.clear();
    g_cg_vs_refs.clear();
    g_cg_vs_fields.clear();
    g_cg_div_added.clear();
    g_cg_hoist_divs.clear();
    g_cg_b_dst.clear();
    g_cg_b_save.clear();
    g_cg_b_defer.clear();
    g_cg_b_u32.clear();
    g_cg_b_u32_2.clear();
    g_cg_b_u32_3.clear();
    g_cg_b_str.clear();
    g_cg_b_str2.clear();
    g_cg_b_str3.clear();
    g_cg_b_i32.clear();
    g_cg_b_u8.clear();
    g_cg_b_loc.clear();
    g_cg_thv_tbl.clear(); g_cg_thv_cnt = 0;
    g_cg_cthk_tbl.clear(); g_cg_cthk_cnt = 0;
}

// Default C type shorthand matching C++ `CT(t)` (unaligned=true)
fn cg_ct0(tid: u32) -> CgStr {
    return cg_ct(tid, true);
}

// Mark the most recent stack save for `stk` as initializing (prevents premature restore
// on a branch/error inside its own initializer — matches C++ `InitLastSave`).
fn cg_init_save_begin(stk: CgStr) -> i64 {
    if !g_cg_tf_active || g_cg_cscopes.len == 0 { return -1; }
    let si = g_cg_cscopes.len - 1;
    let lo = g_cg_cscopes[si].saves_base as i64;
    let hi = cg_scope_saves_end(si) as i64;
    if hi <= lo { return -1; }
    let j = hi - 1;
    let sv = g_cg_scope_saves[j];
    if cg_str_eq(sv.stack, stk) && !sv.task_owned && !sv.initializing {
        g_cg_scope_saves[j].initializing = true;
        return j;
    }
    return -1;
}

fn cg_init_save_end(idx: i64) {
    if idx >= 0 && idx < g_cg_scope_saves.len {
        g_cg_scope_saves[idx].initializing = false;
    }
}

// Lookup implicit int->float conversion recorded by TC (`g_tc_tofloats`)
fn cg_tofloat_of(nid: u32) -> u32, u32 {
    if nid == NO_ID || nid >= g_tc_nflags.len || (g_tc_nflags[nid as i64] & TCNF_TOFLOAT) == 0 {
        return NO_ID, NO_ID;
    }
    var i: i64 = g_tc_tofloats.len - 1;
    while i >= 0 {
        if g_tc_tofloats[i].nid == nid {
            return g_tc_tofloats[i].from_ty, g_tc_tofloats[i].flt_ty;
        }
        i -= 1;
    }
    return NO_ID, NO_ID;
}

fn cg_scope_has_cleanup(si: i64) -> bool {
    let sc = g_cg_cscopes[si];
    return cg_scope_saves_end(si) > sc.saves_base ||
           cg_scope_defers_end(si) > sc.defers_base ||
           sc.task_controller != NO_ID;
}

// TaskLiteralScope RAII pair (implemented in Part 5)
recursive fn cg_task_lit_enter(nid: u32) -> u32 {
    return cg_task_lit_enter_impl(nid);
}

fn cg_task_lit_exit(active: u32) {
    if active == 0 || g_cg_tf_prep_lits.len == 0 { return; }
    let sc = g_cg_tf_prep_lits.pop();
    while g_cg_tf_prep_vals.len > sc.vals_mark {
        let v = g_cg_tf_prep_vals.pop();
        cg_clear_fill(v);
    }
}

fn cg_var_is_named(vid: u32) -> bool {
    if vid == NO_ID || vid >= g_cg_vname_ep.len { return false; }
    if g_cg_vname_ep[vid as i64] == g_cg_fn_ep { return true; }
    if g_cg_gnames[vid as i64].len > 0 { return true; }
    if g_cg_aliasbound_ep[vid as i64] == g_cg_fn_ep { return true; }
    return false;
}

// Emit a C expression wrapped in parentheses if not a simple name
fn cg_parens(s: CgStr) -> CgStr {
    return cg_cat_s_str_s("(", s, ")");
}

fn cg_deref_expr(p: CgStr) -> CgStr {
    return cg_cat_s_str_s("(*", p, ")");
}

fn cg_cast_expr(ct: CgStr, x: CgStr) -> CgStr {
    let off = cg_str_begin();
    cg_str_push_c('(');
    cg_str_push_str(ct);
    cg_str_push_s(")(");
    cg_str_push_str(x);
    cg_str_push_c(')');
    return cg_str_end(off);
}

fn cg_cast_ptr_expr(ct: CgStr, x: CgStr) -> CgStr {
    let off = cg_str_begin();
    cg_str_push_c('(');
    cg_str_push_str(ct);
    cg_str_push_s(" *)(");
    cg_str_push_str(x);
    cg_str_push_c(')');
    return cg_str_end(off);
}

// ============================================================================
// Part 1: Locations, Views, Values & Slices (`src/codegen_values.h`)
// ============================================================================

recursive fn cg_deref_loc(lv: CgLoc&) {
    if lv.aliasof != NO_ID || lv.aliaspath != NO_ID {
        var nl = if lv.aliaspath != NO_ID { cg_gen_loc(lv.aliaspath) } else { cg_var_loc(lv.aliasof) };
        if lv.hbase.len > 0 && !cg_is_frame_obj(nl.t) { nl.s = lv.hbase; }
        if lv.hlen.len > 0 { nl.hlen = lv.hlen; }
        lv = nl;
        return;
    }
    let rt = g_ast_types[lv.t as i64];
    if rt.storage >= 0 {
        let faddr, off = cg_rel_parts(lv);
        let p = cg_t();
        let org = cg_rel_origin(lv.t, faddr);
        cg_b_ind();
        cg_b_s("uint8_t *");
        cg_b_str(p);
        cg_b_s(" = ");
        cg_b_str(org);
        cg_b_s(" + ");
        cg_b_str(off);
        cg_b_s(";\n");
        lv = cg_bytes_loc(p, rt.sub, lv);
        return;
    }
    let rv = lv.s;
    let sub = rt.sub;
    if cg_is_resz(sub) && cg_is_frame_obj(sub) {
        var nl = cg_fat_ref_loc(rv, sub);
        nl.viaref = lv.viaref;
        lv = nl;
        return;
    }
    if cg_is_resz(sub) {
        var nl = CgLoc {
            s:       if lv.hbase.len == 0 { cg_cat_sc(rv, ".hdr->base") } else { lv.hbase },
            t:       sub,
            val:     false,
            viaref:  lv.viaref,
            stk:     cg_cat_sc(rv, ".stk"),
            lenlv:   cg_cat_sc(rv, ".hdr->len"),
            fl:      if lv.ispref { cg_cat_s_str_s("(*", rv, ".fl)") } else { lv.fl },
            flstk:   if lv.ispref { cg_cat_sc(rv, ".flstk") } else { lv.flstk },
            lenroot: lv.lenroot,
            hdr:     cg_cat_s_str_s("(*", rv, ".hdr)"),
            hlen:    lv.hlen,
        };
        lv = nl;
        return;
    }
    if cg_is_bytes_t(sub) {
        lv = CgLoc {
            s:      rv,
            t:      sub,
            val:    false,
            viaref: lv.viaref,
            hlen:   lv.hlen,
        };
        return;
    }
    var ps = cg_pointee_lv(rv, sub);
    if cg_is_root(sub) {
        let desc = cg_named_root_desc(rv);
        if desc.len > 0 { ps = desc; }
    }
    lv = CgLoc {
        s:      ps,
        t:      sub,
        val:    true,
        viaref: lv.viaref,
        hlen:   lv.hlen,
    };
}

recursive fn cg_var_loc(vid: u32) -> CgLoc {
    cg_ensure_var_tables();
    let vd = g_tc_vars[vid as i64];
    var l = CgLoc { t: vd.type_id };
    let is_fvptr = g_cg_fvptr_ep[vid as i64] == g_cg_fn_ep;
    if cg_is_root(l.t) && !is_fvptr { l.rootowner = vid; }

    if g_cg_refalias_ep[vid as i64] == g_cg_fn_ep {
        let tg = g_cg_refalias[vid as i64];
        let ap = g_cg_aliaspath[vid as i64];
        if ap != NO_ID {
            let tl = cg_gen_loc(ap);
            let off = cg_str_begin();
            cg_str_push_s("((k_rref){ (k_rhdr *)&");
            cg_str_push_str(tl.hdr);
            cg_str_push_s(", ");
            cg_str_push_str(tl.stk);
            cg_str_push_s(" })");
            l.val = true;
            l.s = cg_str_end(off);
            l.aliaspath = ap;
        } else if g_ast_types[g_tc_vars[tg as i64].type_id as i64].kind == TY_REF {
            l = cg_var_loc(tg);
        } else if cg_is_root(g_tc_vars[tg as i64].type_id) {
            l.val = true;
            l.s = cg_cat_s_str_s("(&", cg_var_loc(tg).s, ")");
            l.aliasof = tg;
        } else {
            let off = cg_str_begin();
            cg_str_push_s("((k_rref){ (k_rhdr *)&");
            cg_str_push_str(cg_hdr_lv(tg));
            cg_str_push_s(", ");
            cg_str_push_str(cg_vstk_of(tg));
            cg_str_push_s(" })");
            l.val = true;
            l.s = cg_str_end(off);
            l.aliasof = tg;
        }
        l.t = vd.type_id;
        l.hbase = CgStr {};
        l.hlen = CgStr {};
        if g_cg_view_ep[vid as i64] == g_cg_fn_ep {
            l.hbase = g_cg_view_base[vid as i64];
            l.hlen = g_cg_view_len[vid as i64];
        }
        return l;
    }

    let name = cg_vname(vid);
    if g_cg_view_ep[vid as i64] == g_cg_fn_ep {
        l.hbase = g_cg_view_base[vid as i64];
        l.hlen = g_cg_view_len[vid as i64];
    }
    if vd.ru_mode != RU_NONE {
        let has_vp = g_cg_vpool_ep[vid as i64] == g_cg_fn_ep;
        let has_gp = g_cg_gpool_fl[vid as i64].len > 0;
        if has_vp || has_gp {
            let hdr = if is_fvptr { cg_deref_expr(name) } else { name };
            l.val = false;
            l.hdr = hdr;
            l.s = cg_pool_base_or(vid, cg_cat_sc(hdr, ".base"));
            l.lenlv = cg_cat_sc(hdr, ".len");
            l.stk = cg_vstk_of(vid);
            l.fl = if has_vp { g_cg_vpool_fl[vid as i64] } else { g_cg_gpool_fl[vid as i64] };
            l.flstk = if has_vp { g_cg_vpool_flstk[vid as i64] } else { g_cg_gpool_flstk[vid as i64] };
        } else {
            l.val = false;
            l.hdr = cg_cat_s_str_s("(*", name, ".hdr)");
            l.s = cg_cat_sc(name, ".hdr->base");
            l.lenlv = cg_cat_sc(name, ".hdr->len");
            l.stk = cg_cat_sc(name, ".stk");
            l.fl = cg_cat_s_str_s("(*", name, ".fl)");
            l.flstk = cg_cat_sc(name, ".flstk");
        }
        return l;
    }
    if cg_is_resz(vd.type_id) {
        let hdr = if is_fvptr { cg_deref_expr(name) } else { name };
        l.hdr = hdr;
        l.stk = cg_vstk_of(vid);
        if cg_is_frame_obj(vd.type_id) {
            l.val = true;
            l.s = hdr;
            return l;
        }
        l.val = false;
        l.s = cg_pool_base_or(vid, cg_cat_sc(hdr, ".base"));
        l.lenlv = cg_cat_sc(hdr, ".len");
        return l;
    }
    if cg_is_bytes_t(vd.type_id) {
        l.val = false;
        l.s = name;
        l.stk = cg_vstk_of(vid);
        return l;
    }
    l.val = true;
    l.s = if g_cg_splitroot[vid as i64] != 0 { cg_cat_s_str_s("(&", name, ")") }
          else if is_fvptr { cg_deref_expr(name) }
          else { name };
    l.viaref = (vd.flags & VF_ISVAR) != 0 && g_ast_types[vd.type_id as i64].kind == TY_REF;
    if cg_pref_var(vid) {
        l.ispref = true;
        l.fl = cg_cat_s_str_s("(*", l.s, ".fl)");
        l.flstk = cg_cat_sc(l.s, ".flstk");
    }
    return l;
}

recursive fn cg_field_loc_at(lv: CgLoc, fieldidx: i32) -> CgLoc {
    let lt = g_ast_types[lv.t as i64];
    if lt.kind == TY_STRUCT {
        let si = cg_si(lv.t);
        let inst = g_tc_sinsts[si as i64];
        let st = g_ast_structs[inst.st_id as i64];
        let ft = g_tc_type_ids[(inst.ftypes_off + (fieldidx as u32)) as i64];
        if st.is_root {
            if lv.rootowner != NO_ID {
                let rvd = g_tc_vars[lv.rootowner as i64];
                if (fieldidx as u32) < rvd.comps_len {
                    return cg_var_loc(g_tc_var_ids[(rvd.comps_off + (fieldidx as u32)) as i64]);
                }
            }
            let fnm = cg_sanitize_ast(g_ast_fields[(st.fields_off + (fieldidx as u32)) as i64].name);
            let r_s = cg_cat_str_s_str(lv.s, ".", fnm);
            let raw_rt = tc_new_type(AstType {
                kind:    TY_REF,
                storage: -1,
                fileidx: lt.fileidx,
                line:    lt.line,
                col:     lt.col,
                sub:     ft,
            });
            cg_ensure_type_tables();
            var r = CgLoc {
                s:      r_s,
                t:      raw_rt,
                val:    true,
                viaref: lv.viaref || g_ast_types[ft as i64].kind == TY_REF,
            };
            if g_ast_types[ft as i64].kind == TY_ARRAY && cg_is_resz(ft) {
                r.lenroot = cg_cat_sc(r_s, ".hdr");
            }
            cg_deref_loc(r);
            return r;
        }
        if lv.val {
            let fnm = cg_sanitize_ast(g_ast_fields[(st.fields_off + (fieldidx as u32)) as i64].name);
            var r = lv;
            r.t = ft;
            r.s = cg_cat_str_s_str(lv.s, ".", fnm);
            r.viaref = lv.viaref || g_ast_types[ft as i64].kind == TY_REF;
            r.hbase = CgStr {};
            r.hlen = CgStr {};
            r.lenlv = CgStr {};
            r.lenroot = CgStr {};
            if cg_is_resz(ft) {
                r.hdr = r.s;
                if !cg_is_frame_obj(ft) {
                    r.val = false;
                    r.lenlv = cg_cat_sc(r.s, ".len");
                    r.s = cg_cat_sc(r.s, ".base");
                }
            }
            return r;
        }
        let fp = cg_field_ptr(lv.s, st.fields_off, st.fields_len, inst.ftypes_off, fieldidx);
        return cg_bytes_loc(fp, ft, lv);
    }
    if lt.kind != TY_VARIANT {
        cg_fail(0, 0, "internal: field of a non-struct location");
        return lv;
    }
    let ei = cg_ei_var(lv.t);
    let ein = g_tc_einsts[ei as i64];
    let en = g_ast_enums[ein.en_id as i64];
    let vi = lt.variant_idx;
    let vd = g_ast_variants[(en.vars_off + vi) as i64];
    let vrun = g_tc_vruns[(ein.vft_off + vi) as i64];
    let ft = g_tc_type_ids[(vrun.ftypes_off + (fieldidx as u32)) as i64];
    if lv.val {
        let fnm = cg_sanitize_ast(g_ast_fields[(vd.fields_off + (fieldidx as u32)) as i64].name);
        var r = lv;
        r.t = ft;
        r.s = cg_cat_str_s_str(lv.s, ".", fnm);
        r.viaref = lv.viaref || g_ast_types[ft as i64].kind == TY_REF;
        return r;
    }
    let fp = cg_field_ptr(lv.s, vd.fields_off, vd.fields_len, vrun.ftypes_off, fieldidx);
    return cg_bytes_loc(fp, ft, lv);
}

recursive fn cg_member_loc(lv: CgLoc, dot_nid: u32) -> CgLoc {
    return cg_field_loc_at(lv, g_tc_naux[dot_nid as i64] as i32);
}

recursive fn cg_index_loc(lv_in: CgLoc, idxnode: u32, fileidx: i32, line: u32,
                          nobc: bool, task_place: bool) -> CgLoc {
    var lv = lv_in;
    if g_ast_types[lv.t as i64].kind == TY_REF { cg_deref_loc(lv); }
    var v = cg_array_view(lv, false);
    if !task_place && cg_has_stmts(idxnode) {
        let elems = cg_t();
        let len = cg_t();
        cg_b_ind();
        if v.typedelems { cg_b_str(cg_ct0(v.elem)); } else { cg_b_s("uint8_t"); }
        cg_b_s(" *");
        cg_b_str(elems);
        cg_b_s(" = ");
        cg_b_str(v.elems);
        cg_b_s(";\n");
        cg_b_ind();
        cg_b_s("int64_t ");
        cg_b_str(len);
        cg_b_s(" = ");
        cg_b_str(v.len);
        cg_b_s(";\n");
        v.elems = elems;
        v.len = len;
    }
    var ix = CgStr {};
    if task_place && cg_task_operand_type(idxnode) != NO_ID {
        let op_nm = cg_task_op_begin(idxnode);
        let idx = cg_gen_pure(idxnode);
        let in_n = g_ast_nodes[idxnode as i64];
        let statlen = if g_ast_types[lv.t as i64].kind == TY_ARRAY && g_ast_types[lv.t as i64].akind == AK_FIXED {
            cg_arr_size(lv.t)
        } else { -1 };
        let checked = if nobc || (in_n.kind == NK_INTLIT && statlen >= 0 &&
                                  g_ast_i64s[in_n.a as i64] >= 0 && g_ast_i64s[in_n.a as i64] < statlen) {
            idx
        } else {
            let off = cg_str_begin();
            cg_str_push_s("K_IDX((int64_t)(");
            cg_str_push_str(idx);
            cg_str_push_s("), ");
            cg_str_push_str(v.len);
            cg_str_push_s(", ");
            cg_str_push_str(cg_loc_args(fileidx, line));
            cg_str_push_c(')');
            cg_str_end(off)
        };
        ix = cg_task_op_end(idxnode, op_nm, checked);
    } else {
        var idx = CgStr {};
        if !task_place && g_cg_locnow && g_ast_nodes[idxnode as i64].kind == NK_IDENT {
            idx = cg_gen_x(idxnode);
            if !cg_is_c_name_str(idx) { idx = cg_snapshot(tc_get_node_ty(idxnode), idx); }
        } else {
            idx = cg_gen_pure(idxnode);
        }
        let in_n = g_ast_nodes[idxnode as i64];
        let statlen = if g_ast_types[lv.t as i64].kind == TY_ARRAY && g_ast_types[lv.t as i64].akind == AK_FIXED {
            cg_arr_size(lv.t)
        } else { -1 };
        let checked = if nobc || (in_n.kind == NK_INTLIT && statlen >= 0 &&
                                  g_ast_i64s[in_n.a as i64] >= 0 && g_ast_i64s[in_n.a as i64] < statlen) {
            idx
        } else {
            let off = cg_str_begin();
            cg_str_push_s("K_IDX((int64_t)(");
            cg_str_push_str(idx);
            cg_str_push_s("), ");
            cg_str_push_str(v.len);
            cg_str_push_s(", ");
            cg_str_push_str(cg_loc_args(fileidx, line));
            cg_str_push_c(')');
            cg_str_end(off)
        };
        ix = if task_place { cg_snapshot(g_tc_prim_ints[IS_I64 as i64], checked) } else { checked };
    }
    if g_ast_types[lv.t as i64].kind == TY_SLICE && !task_place {
        let p = cg_t();
        cg_b_ind();
        if cg_is_bytes_t(v.elem) { cg_b_s("uint8_t"); } else { cg_b_str(cg_ct0(v.elem)); }
        cg_b_s(" *");
        cg_b_str(p);
        cg_b_s(" = ");
        cg_b_str(v.elems);
        cg_b_s(";\n");
        v.elems = p;
    }
    if v.typedelems {
        let off = cg_str_begin();
        cg_str_push_str(v.elems);
        cg_str_push_c('[');
        cg_str_push_str(ix);
        cg_str_push_c(']');
        return CgLoc {
            s:      cg_str_end(off),
            t:      v.elem,
            val:    true,
            viaref: lv.viaref || g_ast_types[v.elem as i64].kind == TY_REF,
            stk:    lv.stk,
            fl:     lv.fl,
            flstk:  lv.flstk,
        };
    }
    let esz = cg_fixed_size(v.elem);
    let ek = g_ast_types[v.elem as i64].kind;
    if (ek == TY_INT || ek == TY_FLT) && (esz == 2 || esz == 4 || esz == 8) {
        var r = cg_bytes_loc(v.elems, v.elem, lv);
        let off = cg_str_begin();
        cg_str_push_s("(((");
        cg_str_push_str(cg_ct0(v.elem));
        cg_str_push_s(" *)(");
        cg_str_push_str(v.elems);
        cg_str_push_s("))[");
        cg_str_push_str(ix);
        cg_str_push_s("])");
        r.s = cg_str_end(off);
        return r;
    }
    let off = cg_str_begin();
    cg_str_push_c('(');
    cg_str_push_str(v.elems);
    cg_str_push_s(" + ");
    cg_str_push_str(ix);
    cg_str_push_s(" * ");
    cg_str_push_i64(esz);
    cg_str_push_c(')');
    return cg_bytes_loc(cg_str_end(off), v.elem, lv);
}

recursive fn cg_gen_loc(nid: u32) -> CgLoc {
    if cg_has_fill(nid) { return cg_get_fill(nid); }
    let n = g_ast_nodes[nid as i64];
    if n.kind == NK_IDENT {
        return cg_var_loc(g_tc_nsym[nid as i64]);
    }
    if n.kind == NK_DOT && bce_dot_is_field(nid) {
        var lv = cg_gen_loc(n.a);
        if g_ast_types[lv.t as i64].kind == TY_REF { cg_deref_loc(lv); }
        var ml = cg_member_loc(lv, nid);
        if g_cg_fieldviews.len > 0 { cg_use_field_view(nid, ml); }
        return ml;
    }
    if n.kind == NK_INDEX {
        var lv = cg_gen_loc(n.a);
        if g_ast_types[lv.t as i64].kind == TY_REF { cg_deref_loc(lv); }
        let tp = (g_tc_nflags[nid as i64] & TCNF_TASK_PLACE) != 0;
        if tp && g_ast_types[lv.t as i64].kind == TY_SLICE && cg_task_operand_type(n.a) != NO_ID {
            lv.s = cg_save_task_operand(n.a, lv.s);
        }
        return cg_index_loc(lv, n.b, n.fileidx, n.line, cg_node_nobc(nid), tp);
    }
    if n.kind == NK_UNARY && n.op == TK_BITAND {
        let ck = g_ast_nodes[n.a as i64].kind;
        let ct = tc_get_node_ty(n.a);
        if (ck == NK_IDENT || ck == NK_DOT || ck == NK_INDEX) &&
           ct != NO_ID && g_ast_types[ct as i64].kind != TY_REF {
            return cg_gen_loc(n.a);
        }
    }
    let et = tc_get_node_ty(nid);
    if cg_is_resz(et) { return cg_gen_rz_tmp(nid); }
    if cg_is_bytes_t(et) {
        let ptr, stk = cg_gen_ptr_stk(nid);
        return CgLoc { s: ptr, t: et, val: false, stk: stk };
    }
    let tv = cg_fixed_local(et, cg_t(), cg_gen_x(nid), false, NO_ID);
    return CgLoc { s: tv, t: et, val: true };
}

recursive fn cg_gen_loc_now(nid: u32) -> CgLoc {
    let saved = g_cg_locnow;
    g_cg_locnow = !cg_has_stmts(nid);
    let lv = cg_gen_loc(nid);
    g_cg_locnow = saved;
    return lv;
}

recursive fn cg_add_view(vid: u32, restrict_ptr: bool = false) -> bool {
    cg_ensure_var_tables();
    if g_cg_view_ep[vid as i64] == g_cg_fn_ep { return false; }
    let t = g_tc_vars[vid as i64].type_id;
    if t == NO_ID || g_ast_types[t as i64].kind != TY_REF { return false; }
    let rt = g_ast_types[t as i64];
    if (rt.flags & TYF_OPTIONAL) != 0 || rt.storage >= 0 { return false; }
    let s = rt.sub;
    let st = g_ast_types[s as i64];
    if st.kind != TY_ARRAY || st.akind == AK_FIXED { return false; }
    if st.akind == AK_VAR && cg_len_store(s) == IS_VARINT { return false; }
    if !cg_var_is_named(vid) { return false; }
    var lv = cg_var_loc(vid);
    cg_deref_loc(lv);
    let v = cg_array_view(lv, false);
    var nb = CgStr {};
    if cg_is_resz(s) {
        nb = cg_t();
        cg_b_ind();
        cg_b_s(if restrict_ptr { "uint8_t *__restrict " } else { "uint8_t *" });
        cg_b_str(nb);
        cg_b_s(" = ");
        cg_b_str(v.elems);
        cg_b_s(";\n");
    }
    let nl = cg_t();
    cg_b_ind();
    cg_b_s("int64_t ");
    cg_b_str(nl);
    cg_b_s(" = ");
    cg_b_str(v.len);
    cg_b_s(";\n");
    g_cg_view_ep[vid as i64] = g_cg_fn_ep;
    g_cg_view_base[vid as i64] = nb;
    g_cg_view_len[vid as i64] = nl;
    return true;
}

recursive fn cg_add_field_view(root_in: u32, path: const i32[:]) -> i64 {
    let vd = cg_field_root(root_in);
    let t = g_tc_vars[vd as i64].type_id;
    if t == NO_ID || path.len == 0 { return -1; }
    if cg_find_field_view(vd, path) >= 0 { return -1; }
    let tt = g_ast_types[t as i64];
    if tt.kind == TY_REF && ((tt.flags & TYF_OPTIONAL) != 0 || tt.storage >= 0) { return -1; }
    if !cg_var_is_named(vd) { return -1; }
    var lv = cg_var_loc(vd);
    if g_ast_types[lv.t as i64].kind == TY_REF { cg_deref_loc(lv); }
    var i: i64 = 0;
    while i < path.len {
        if g_ast_types[lv.t as i64].kind != TY_STRUCT || !lv.val { return -1; }
        lv = cg_field_loc_at(lv, path[i]);
        i += 1;
    }
    if g_ast_types[lv.t as i64].kind != TY_ARRAY || !cg_is_resz(lv.t) ||
       cg_is_frame_obj(lv.t) || lv.lenlv.len == 0 {
        return -1;
    }
    let v = cg_raw_array_view(lv, false);
    let nb = cg_t();
    let nl = cg_t();
    cg_b_ind();
    cg_b_s("uint8_t *");
    cg_b_str(nb);
    cg_b_s(" = ");
    cg_b_str(v.elems);
    cg_b_s(";\n");
    cg_b_ind();
    cg_b_s("int64_t ");
    cg_b_str(nl);
    cg_b_s(" = ");
    cg_b_str(v.len);
    cg_b_s(";\n");
    let poff = g_cg_fv_paths.len as u32;
    i = 0;
    while i < path.len { g_cg_fv_paths.push(path[i]); i += 1; }
    let idx = g_cg_fieldviews.len;
    g_cg_fieldviews.push(CgFieldView {
        rootv:    vd,
        path_off: poff,
        path_len: path.len as u32,
        hbase:    nb,
        hlen:     nl,
        active:   true,
    });
    return idx;
}

recursive fn cg_gen_rz_tmp(nid: u32) -> CgLoc {
    let prev_lit = cg_task_lit_enter(nid);
    let t = tc_get_node_ty(nid);
    let h, stk = cg_rz_temp(t);
    let isave = cg_init_save_begin(stk);
    cg_gen_any(nid, CgDst { k: DK_STACK, s: stk, t: t, lenlv: cg_rz_len_lv(t, h) });
    cg_init_save_end(isave);
    cg_task_lit_exit(prev_lit);
    return cg_rz_temp_loc(t, h, stk);
}

recursive fn cg_load_loc(lv_in: CgLoc, et: u32, fileidx: i32, line: u32) -> CgStr {
    var lv = lv_in;
    if g_ast_types[lv.t as i64].kind == TY_REF && (et == NO_ID || g_ast_types[et as i64].kind != TY_REF) {
        cg_deref_loc(lv);
        return cg_load_loc(lv, et, fileidx, line);
    }
    if tc_is_rel_ref(lv.t) {
        let rt = g_ast_types[lv.t as i64];
        let faddr, off = cg_rel_parts(lv);
        let org = cg_rel_origin(lv.t, faddr);
        let ov = cg_t();
        let p = cg_t();
        cg_b_ind();
        cg_b_s("int64_t ");
        cg_b_str(ov);
        cg_b_s(" = ");
        cg_b_str(off);
        cg_b_s(";\n");
        cg_b_ind();
        cg_b_s("uint8_t *");
        cg_b_str(p);
        cg_b_s(" = ");
        if (rt.flags & TYF_OPTIONAL) != 0 {
            cg_b_str(ov);
            cg_b_s(" ? ");
            cg_b_str(org);
            cg_b_s(" + ");
            cg_b_str(ov);
            cg_b_s(" : NULL;\n");
        } else {
            cg_b_str(org);
            cg_b_s(" + ");
            cg_b_str(ov);
            cg_b_s(";\n");
        }
        if cg_is_bytes_t(rt.sub) { return p; }
        let out = cg_str_begin();
        cg_str_push_s("((");
        cg_str_push_str(cg_ct0(rt.sub));
        cg_str_push_s(" *)");
        cg_str_push_str(p);
        cg_str_push_c(')');
        return cg_str_end(out);
    }
    if et != NO_ID && g_ast_types[et as i64].kind == TY_SLICE && g_ast_types[lv.t as i64].kind == TY_ARRAY {
        let v = cg_array_view(lv, false);
        let t = cg_t();
        let esub = g_ast_types[et as i64].sub;
        var dp = v.elems;
        if v.typedelems && cg_is_bytes_t(esub) {
            dp = cg_cat_s_str_s("(uint8_t *)(", v.elems, ")");
        } else if !v.typedelems && !cg_is_bytes_t(esub) {
            dp = cg_cast_ptr_expr(cg_ct0(esub), v.elems);
        }
        cg_b_ind();
        cg_b_str(cg_ct0(et));
        cg_b_c(' ');
        cg_b_str(t);
        cg_b_s(" = { ");
        cg_b_str(dp);
        cg_b_s(", ");
        cg_b_str(v.len);
        cg_b_s(" };\n");
        return t;
    }
    if !lv.val {
        if g_ast_types[lv.t as i64].kind == TY_INT {
            return cg_load_varint(lv.s);
        }
        if et != NO_ID && cg_is_fix(et) && !cg_teq(lv.t, et) {
            return cg_adapt_to_fixed(lv, et, fileidx, line);
        }
        return lv.s;
    }
    if et != NO_ID && lv.val && cg_is_static_limited(et) &&
       (g_ast_types[lv.t as i64].kind == TY_SLICE || (g_ast_types[lv.t as i64].kind == TY_ARRAY && !cg_teq(lv.t, et))) {
        return cg_adapt_to_fixed(lv, et, fileidx, line);
    }
    if et != NO_ID && g_ast_types[et as i64].kind == TY_ENUM && g_ast_types[lv.t as i64].kind == TY_VARIANT {
        return cg_adapt_to_fixed(lv, et, fileidx, line);
    }
    if lv.ispref && et != NO_ID && g_ast_types[et as i64].kind == TY_REF {
        let t = cg_t();
        cg_b_ind();
        cg_b_s("k_rref ");
        cg_b_str(t);
        cg_b_s(" = { ");
        cg_b_str(lv.s);
        cg_b_s(".hdr, ");
        cg_b_str(lv.s);
        cg_b_s(".stk };\n");
        return t;
    }
    return lv.s;
}

recursive fn cg_gen_into_limited(nid: u32, want: u32, dst: CgStr, overlap: bool) -> bool {
    let nt = tc_get_node_ty(nid);
    if want == NO_ID || !cg_is_static_limited(want) || nt == NO_ID || cg_has_fill(nid) { return false; }
    let n = g_ast_nodes[nid as i64];
    var lv = CgLoc {};
    if cg_adapts_to_limited(nid, want) {
        lv = cg_gen_loc(nid);
    } else if !cg_teq(nt, want) {
        return false;
    } else if n.kind == NK_SLICEEXPR {
        lv.val = true;
        lv.s = cg_gen_slice(nid, CgStr {});
        lv.t = tc_slice_of(g_ast_types[want as i64].sub, n.fileidx, n.line, n.col, false);
    } else if n.kind == NK_IDENT || n.kind == NK_INDEX || (n.kind == NK_DOT && bce_dot_is_field(nid)) {
        lv = cg_gen_loc(nid);
        while g_ast_types[lv.t as i64].kind == TY_REF { cg_deref_loc(lv); }
        if g_ast_types[lv.t as i64].kind != TY_SLICE &&
           (g_ast_types[lv.t as i64].kind != TY_ARRAY || cg_teq(lv.t, want)) {
            let v = cg_load_loc(lv, want, n.fileidx, n.line);
            cg_b_ind();
            cg_b_str(dst);
            cg_b_s(" = ");
            cg_b_str(v);
            cg_b_s(";\n");
            return true;
        }
    } else {
        return false;
    }
    while g_ast_types[lv.t as i64].kind == TY_REF { cg_deref_loc(lv); }
    cg_copy_into_limited(lv, want, n.fileidx, n.line, dst, overlap);
    return true;
}

recursive fn cg_gen_ref_val(child: u32, fileidx: i32, line: u32) -> CgStr {
    let cn = g_ast_nodes[child as i64];
    if cn.kind == NK_IDENT {
        let vid = g_tc_nsym[child as i64];
        if vid != NO_ID && cg_is_resz(g_tc_vars[vid as i64].type_id) {
            let stk = cg_vstk_of(vid);
            let t = cg_t();
            cg_b_ind();
            cg_b_s("k_rref ");
            cg_b_str(t);
            cg_b_s(" = { (k_rhdr *)&");
            cg_b_str(cg_hdr_lv(vid));
            cg_b_s(", ");
            cg_b_str(stk);
            cg_b_s(" };\n");
            return t;
        }
    }
    let lv = cg_gen_loc(child);
    if g_ast_types[lv.t as i64].kind == TY_REF {
        if g_ast_types[lv.t as i64].storage >= 0 { return cg_load_loc(lv, lv.t, fileidx, line); }
        return lv.s;
    }
    if cg_is_resz(lv.t) {
        if lv.hdr.len == 0 || lv.stk.len == 0 {
            cg_fail(fileidx, line, "a reference to a resizable value nested in a variable-size prefix or an ADT payload is unsupported; reference the owning variable");
            return CgStr {};
        }
        let t = cg_t();
        cg_b_ind();
        cg_b_s("k_rref ");
        cg_b_str(t);
        cg_b_s(" = { (k_rhdr *)&");
        cg_b_str(lv.hdr);
        cg_b_s(", ");
        cg_b_str(lv.stk);
        cg_b_s(" };\n");
        return t;
    }
    if !lv.val { return lv.s; }
    return cg_cat_ss("&", lv.s);
}

recursive fn cg_gen_xd(nid: u32, want: u32) -> CgStr {
    let n = g_ast_nodes[nid as i64];
    if cg_has_fill(nid) { return cg_load_loc(cg_get_fill(nid), want, n.fileidx, n.line); }
    if cg_adapts_to_limited(nid, want) {
        var lv = cg_gen_loc(nid);
        if g_ast_types[lv.t as i64].kind == TY_REF { cg_deref_loc(lv); }
        return cg_adapt_to_fixed(lv, want, n.fileidx, n.line);
    }
    let nt = tc_get_node_ty(nid);
    if cg_needs_deref(nt, want) {
        let sub = g_ast_types[nt as i64].sub;
        if g_ast_types[want as i64].kind == TY_SLICE && g_ast_types[sub as i64].kind == TY_ARRAY {
            var lv = cg_gen_loc(nid);
            if g_ast_types[lv.t as i64].kind == TY_REF { cg_deref_loc(lv); }
            return cg_load_loc(lv, want, n.fileidx, n.line);
        }
        let x = cg_gen_x(nid);
        if cg_is_varint_t(sub) { return cg_cat_s_str_s("k_zig_read(", x, ")"); }
        if cg_is_resz(sub) || cg_is_bytes_t(sub) { return x; }
        return cg_pointee_lv(x, sub);
    }
    if nt != NO_ID && want != NO_ID &&
       g_ast_types[nt as i64].kind == TY_ARRAY && g_ast_types[want as i64].kind == TY_SLICE {
        var lv = cg_gen_loc(nid);
        if g_ast_types[lv.t as i64].kind == TY_REF { cg_deref_loc(lv); }
        return cg_load_loc(lv, want, n.fileidx, n.line);
    }
    if nt != NO_ID && want != NO_ID &&
       g_ast_types[want as i64].kind == TY_REF && !tc_is_rel_ref(want) &&
       g_ast_types[nt as i64].kind != TY_REF && n.kind != NK_NULLLIT {
        return cg_gen_ref_val(nid, n.fileidx, n.line);
    }
    return cg_gen_x(nid);
}

recursive fn cg_gen_opt_ref(nid: u32) -> CgStr, u32 {
    let n = g_ast_nodes[nid as i64];
    var val = CgStr {};
    var reftype = NO_ID;
    if n.kind == NK_IDENT {
        let vid = g_tc_nsym[nid as i64];
        if vid != NO_ID && cg_is_optional(g_tc_vars[vid as i64].type_id) {
            reftype = g_tc_vars[vid as i64].type_id;
            val = cg_load_loc(cg_var_loc(vid), reftype, n.fileidx, n.line);
        }
    }
    if reftype == NO_ID {
        reftype = tc_get_node_ty(nid);
        val = cg_gen_x(nid);
    }
    if reftype != NO_ID {
        let rt = g_ast_types[reftype as i64];
        if rt.kind == TY_REF && rt.storage >= 0 {
            reftype = tc_ref_to(rt.sub, n.fileidx, n.line, n.col, true, (rt.flags & TYF_CONST) != 0);
        }
    }
    return val, reftype;
}

recursive fn cg_gen_truth(nid: u32) -> CgStr {
    let t = tc_get_node_ty(nid);
    let is_narr_opt = g_ast_nodes[nid as i64].kind == NK_IDENT && g_tc_nsym[nid as i64] != NO_ID &&
                      cg_is_optional(g_tc_vars[g_tc_nsym[nid as i64] as i64].type_id);
    if !is_narr_opt && t != NO_ID && g_ast_types[t as i64].kind == TY_REF &&
       (g_ast_types[t as i64].flags & TYF_OPTIONAL) == 0 &&
       g_ast_types[t as i64].sub != NO_ID &&
       g_ast_types[g_ast_types[t as i64].sub as i64].kind == TY_BOOL {
        return cg_gen_xd(nid, g_tc_prim_bool);
    }
    let x = cg_gen_x(nid);
    if t != NO_ID && g_ast_types[t as i64].kind == TY_REF && cg_is_resz(g_ast_types[t as i64].sub) {
        return cg_cat_s_str_s("(", x, ".hdr != 0)");
    }
    return x;
}

recursive fn cg_emit_branch_jump(c: CgStr, lbl: CgStr, exitscope: i32) {
    var restores = false;
    if exitscope >= 0 {
        var i: i64 = exitscope;
        while i < g_cg_cscopes.len {
            if cg_scope_has_cleanup(i) { restores = true; break; }
            i += 1;
        }
    }
    if !restores {
        cg_b_ind();
        if c.len > 0 {
            cg_b_s("if (");
            cg_b_str(c);
            cg_b_s(") ");
        }
        cg_b_s("goto ");
        cg_b_str(lbl);
        cg_b_s(";\n");
        return;
    }
    if c.len > 0 {
        cg_b_ind();
        cg_b_s("if (");
        cg_b_str(c);
        cg_b_s(") {\n");
        g_cg_ind += 1;
    }
    cg_emit_exit_restores(exitscope, false);
    cg_l3("goto ", lbl, ";");
    if c.len > 0 {
        g_cg_ind -= 1;
        cg_l1("}");
    }
}

// Inclusive byte intervals need one unsigned comparison. Subtraction
// below the lower endpoint wraps to a value larger than hi - lo.
recursive fn cg_byte_interval(nid: u32) -> CgStr {
    let n = g_ast_nodes[nid as i64];
    let outside = n.op == TK_OROR;
    let a = g_ast_nodes[n.a as i64];
    let b = g_ast_nodes[n.b as i64];
    if a.kind != NK_BINARY || b.kind != NK_BINARY ||
       a.op != (if outside { TK_LT } else { TK_GTEQ }) ||
       b.op != (if outside { TK_GT } else { TK_LTEQ }) { return CgStr {}; }
    if g_ast_nodes[a.a as i64].kind != NK_IDENT || !cg_same_path(a.a, b.a) ||
       !cg_teq(tc_get_node_ty(a.a), g_tc_prim_ints[IS_U8 as i64]) ||
       !cg_teq(tc_get_node_ty(b.a), tc_get_node_ty(a.a)) { return CgStr {}; }
    let left = g_ast_nodes[a.b as i64];
    let right = g_ast_nodes[b.b as i64];
    if left.kind != NK_INTLIT || right.kind != NK_INTLIT { return CgStr {}; }
    let lo = g_ast_i64s[left.a as i64];
    let hi = g_ast_i64s[right.a as i64];
    if lo < 0 || hi < lo || hi > 255 { return CgStr {}; }
    let value = cg_gen_x(a.a);
    let delta = cg_arith_x(TK_MINUS, g_tc_prim_ints[IS_U8 as i64], value, cg_int_str(lo), n.fileidx, n.line);
    return cg_cat_str_s_str(delta, if outside { " > " } else { " <= " }, cg_int_str(hi - lo));
}

recursive fn cg_gen_branch(nid: u32, when: bool, lbl: CgStr, exitscope: i32 = -1) {
    let n = g_ast_nodes[nid as i64];
    if n.kind == NK_UNARY && n.op == TK_NOT {
        cg_gen_branch(n.a, !when, lbl, exitscope);
        return;
    }
    let b = cg_chain_op(nid);
    var is_rt = false;
    var rx = NO_ID;
    var ry = NO_ID;
    if b != NO_ID {
        let interval = cg_byte_interval(b);
        if interval.len > 0 {
            let test = if when { interval } else { cg_cat_s_str_s("!(", interval, ")") };
            cg_emit_branch_jump(test, lbl, exitscope);
            return;
        }
        is_rt, rx, ry = cg_range_test(b);
    }
    if b != NO_ID && !is_rt {
        let bn = g_ast_nodes[b as i64];
        if (bn.op == TK_ANDAND) != when {
            cg_gen_branch(bn.a, when, lbl, exitscope);
            cg_gen_branch(bn.b, when, lbl, exitscope);
            return;
        }
        let skip = cg_lbl();
        cg_gen_branch(bn.a, !when, skip, -1);
        cg_gen_branch(bn.b, when, lbl, exitscope);
        cg_b_ind();
        cg_b_str(skip);
        cg_b_s(":;\n");
        return;
    }
    let ib = cg_branch_call(nid);
    if ib != NO_ID {
        cg_push_sc(CG_SC_PLAIN);
        let d = CgDst {
            k:         DK_BRANCH,
            s:         lbl,
            t:         tc_get_node_ty(ib),
            when:      when,
            exitscope: if exitscope >= 0 { exitscope } else { (g_cg_cscopes.len - 1) as i32 },
        };
        cg_emit_inline_block_body(ib, d);
        cg_pop_sc();
        return;
    }
    if n.kind == NK_BOOLLIT {
        if ((n.flags & NF_FLAG0) != 0) == when {
            cg_emit_branch_jump(CgStr {}, lbl, exitscope);
        }
        return;
    }
    if is_rt {
        let bn = g_ast_nodes[b as i64];
        let xl = cg_gen_x(rx);
        let xr = cg_gen_x(ry);
        let off = cg_str_begin();
        cg_str_push_s("(uint64_t)(int64_t)(");
        cg_str_push_str(xl);
        cg_str_push_s(if bn.op == TK_OROR { ") >= (uint64_t)(int64_t)(" } else { ") < (uint64_t)(int64_t)(" });
        cg_str_push_str(xr);
        cg_str_push_c(')');
        let x = cg_str_end(off);
        let cond = if when { x } else { cg_cat_s_str_s("!(", x, ")") };
        cg_emit_branch_jump(cond, lbl, exitscope);
        return;
    }
    cg_push_sc(CG_SC_PLAIN);
    var x = cg_gen_truth(nid);
    if cg_scope_has_cleanup(g_cg_cscopes.len - 1) {
        let tv = cg_t();
        cg_b_ind();
        cg_b_s("uint8_t ");
        cg_b_str(tv);
        cg_b_s(" = (uint8_t)(");
        cg_b_str(x);
        cg_b_s(" != 0);\n");
        x = tv;
    }
    cg_pop_sc();
    let cond = if when { x } else { cg_cat_s_str_s("!(", x, ")") };
    cg_emit_branch_jump(cond, lbl, exitscope);
}

recursive fn cg_ctl_val_x(nid: u32) -> CgStr {
    let n = g_ast_nodes[nid as i64];
    var vt = tc_get_node_ty(nid);
    if g_ast_types[vt as i64].kind == TY_INT && g_ast_types[vt as i64].storage == IS_VARINT {
        vt = g_tc_prim_ints[IS_I64 as i64];
    }
    if tc_is_rel_ref(vt) {
        let rt = g_ast_types[vt as i64];
        vt = tc_ref_to(rt.sub, n.fileidx, n.line, n.col, (rt.flags & TYF_OPTIONAL) != 0, false);
    }
    let tv = cg_fixed_local(vt, cg_t(), CgStr {}, false, NO_ID);
    cg_gen_any(nid, CgDst { k: DK_LVALUE, s: tv, t: vt });
    return tv;
}

recursive fn cg_leaf_any(nid: u32, d: CgDst) {
    let prev_lit = cg_task_lit_enter(nid);
    defer { cg_task_lit_exit(prev_lit); }
    if d.k == DK_STACK {
        cg_gen_construct(nid, d.s, d.t, d.lenlv);
        return;
    }
    let n = g_ast_nodes[nid as i64];
    let nt = tc_get_node_ty(nid);
    if d.k == DK_LVALUE {
        if d.pool {
            let pv = cg_gen_pref_val(nid);
            cg_b_ind();
            cg_b_str(d.s);
            cg_b_s(" = ");
            cg_b_str(pv);
            cg_b_s(";\n");
            return;
        }
        if cg_gen_into_limited(nid, d.t, d.s, true) { return; }
        let fixedlit = n.kind == NK_STRUCTLIT || n.kind == NK_ARRAYLIT;
        if fixedlit && cg_has_rel_ref(nt) {
            cg_fixed_lit_at(nid, d.s);
        } else if fixedlit && d.fresh && d.t != NO_ID && cg_ptr_abi(d.t) && cg_teq(d.t, nt) {
            if cg_has_uninit_slots(nt) {
                cg_b_ind();
                cg_b_s("K_MEMZERO(&");
                cg_b_str(d.s);
                cg_b_s(", sizeof(");
                cg_b_str(d.s);
                cg_b_s("));\n");
            }
            cg_fixed_lit_at_lv(nid, d.s, false);
        } else {
            let x = cg_gen_xd(nid, d.t);
            if !cg_str_eq(x, d.s) {
                cg_b_ind();
                cg_b_str(d.s);
                cg_b_s(" = ");
                cg_b_str(x);
                cg_b_s(";\n");
            }
        }
        return;
    }
    if n.kind == NK_NULLLIT { return; }
    if cg_is_void_t(nt) {
        cg_fail(n.fileidx, n.line, "internal: valueless leaf");
        return;
    }
    if cg_is_resz(nt) {
        let lv = cg_gen_loc(nid);
        cg_l3("(void)(", lv.s, ");");
        return;
    }
    let xv = cg_gen_val(nid);
    cg_l3("(void)(", xv, ");");
}

recursive fn cg_gen_fixed_array_lit(al_nid: u32) -> CgStr {
    let prev_lit = cg_task_lit_enter(al_nid);
    defer { cg_task_lit_exit(prev_lit); }
    let n = g_ast_nodes[al_nid as i64];
    let et = tc_get_node_ty(al_nid);
    if g_ast_types[et as i64].kind == TY_SLICE {
        let count = cg_lit_count(al_nid);
        let at = tc_array_of(g_ast_types[et as i64].sub, AK_FIXED, count, n.fileidx, n.line, n.col);
        g_tc_nty[al_nid as i64] = at;
        let av = cg_gen_fixed_array_lit(al_nid);
        g_tc_nty[al_nid as i64] = et;
        let tv = cg_t();
        cg_b_ind();
        cg_b_str(cg_ct0(et));
        cg_b_c(' ');
        cg_b_str(tv);
        cg_b_s(" = { ");
        cg_b_str(av);
        cg_b_s(".e, ");
        cg_b_i64(count);
        cg_b_s(" };\n");
        return tv;
    }
    let init = if cg_has_uninit_slots(et) { cg_str_add("{0}") } else { CgStr {} };
    let tv = cg_fixed_local(et, cg_t(), init, false, NO_ID);
    cg_fixed_array_lit_at(al_nid, tv, false);
    return tv;
}

recursive fn cg_gen_ptr_stk(nid: u32) -> CgStr, CgStr {
    if cg_has_fill(nid) {
        let fl = cg_get_fill(nid);
        return fl.s, fl.stk;
    }
    let n = g_ast_nodes[nid as i64];
    var path = NO_ID;
    if n.kind == NK_IDENT || n.kind == NK_INDEX { path = nid; }
    else if n.kind == NK_DOT && bce_dot_is_field(nid) { path = nid; }
    else if n.kind == NK_UNARY && n.op == TK_BITAND { path = n.a; }
    let et = tc_get_node_ty(nid);
    if path != NO_ID {
        var lv = cg_gen_loc(path);
        if g_ast_types[lv.t as i64].kind == TY_REF { cg_deref_loc(lv); }
        if g_ast_types[et as i64].kind != TY_ARRAY || cg_teq(lv.t, et) {
            return lv.s, lv.stk;
        }
        let base, stk = cg_bytes_temp();
        cg_construct_from_loc(lv, et, stk, CgStr {}, n.fileidx, n.line);
        return base, stk;
    }
    if n.kind == NK_STRLIT && g_ast_types[et as i64].kind == TY_ARRAY && g_ast_types[et as i64].akind == AK_VAR {
        return cg_gen_str_bytes(nid), CgStr {};
    }
    let prev_lit = cg_task_lit_enter(nid);
    let base, stk = cg_bytes_temp();
    let isave = cg_init_save_begin(stk);
    cg_gen_any(nid, CgDst { k: DK_STACK, s: stk, t: et });
    cg_init_save_end(isave);
    cg_task_lit_exit(prev_lit);
    return base, stk;
}

recursive fn cg_gen_ptr(nid: u32) -> CgStr {
    let p, _ = cg_gen_ptr_stk(nid);
    return p;
}

recursive fn cg_gen_val(nid: u32) -> CgStr {
    let nt = tc_get_node_ty(nid);
    let et = cg_operand_t(nt);
    if et != nt { return cg_gen_xd(nid, et); }
    return if cg_is_bytes_t(et) { cg_gen_ptr(nid) } else { cg_gen_x(nid) };
}

recursive fn cg_gen_pure(nid: u32) -> CgStr {
    let k = g_ast_nodes[nid as i64].kind;
    if k == NK_INTLIT || k == NK_FLTLIT || k == NK_BOOLLIT { return cg_gen_x(nid); }
    return cg_snapshot(tc_get_node_ty(nid), cg_gen_x(nid));
}

recursive fn cg_gen_pure_val(nid: u32) -> CgStr {
    let et = cg_operand_t(tc_get_node_ty(nid));
    if cg_is_bytes_t(et) {
        let p = cg_t();
        let pv = cg_gen_ptr(nid);
        cg_b_ind();
        cg_b_s("uint8_t *");
        cg_b_str(p);
        cg_b_s(" = (uint8_t *)(");
        cg_b_str(pv);
        cg_b_s(");\n");
        return p;
    }
    return cg_snapshot(et, cg_gen_val(nid));
}

recursive fn cg_gen_operand_val(nid: u32, later: bool) -> CgStr {
    if cg_task_operand_type(nid) != NO_ID {
        let op_nm = cg_task_op_begin(nid);
        return cg_task_op_end(nid, op_nm, cg_gen_val(nid));
    }
    let et = cg_operand_t(tc_get_node_ty(nid));
    if later || cg_is_bytes_t(et) { return cg_gen_pure_val(nid); }
    let x = cg_gen_val(nid);
    if cg_has_stmts(nid) && !cg_is_c_name_str(x) { return cg_snapshot(et, x); }
    let ek = g_ast_types[et as i64].kind;
    if ek == TY_INT || ek == TY_FLT { return cg_cast_expr(cg_ct0(et), x); }
    return x;
}

recursive fn cg_elemwise_operands(bin_nid: u32) -> CgStr, CgStr {
    let bn = g_ast_nodes[bin_nid as i64];
    let lt = cg_operand_t(tc_get_node_ty(bn.a));
    let rt = cg_operand_t(tc_get_node_ty(bn.b));
    let lsc = g_ast_types[lt as i64].kind == TY_INT || g_ast_types[lt as i64].kind == TY_FLT;
    let rsc = g_ast_types[rt as i64].kind == TY_INT || g_ast_types[rt as i64].kind == TY_FLT;
    var l = CgStr {};
    if cg_task_operand_type(bn.a) != NO_ID {
        let op_nm = cg_task_op_begin(bn.a);
        l = cg_task_op_end(bn.a, op_nm, cg_gen_val(bn.a));
    } else if lsc {
        l = cg_gen_pure_val(bn.a);
    } else if cg_has_stmts(bn.b) {
        let lv = cg_gen_val(bn.a);
        l = cg_fixed_local(lt, cg_t(), lv, false, NO_ID);
    } else {
        l = cg_gen_val(bn.a);
    }
    let r = if rsc { cg_gen_pure_val(bn.b) } else { cg_gen_val(bn.b) };
    return l, r;
}

recursive fn cg_gen_slice_bounds(se_nid: u32, length: CgStr) -> CgStr, CgStr {
    let n = g_ast_nodes[se_nid as i64];
    let lo_from_end = (n.flags & NF_FLAG0) != 0;
    let hi_from_end = (n.flags & NF_FLAG1) != 0;
    var lo = cg_str_add("0");
    if n.b != NO_ID {
        let x = cg_gen_x(n.b);
        if lo_from_end {
            let off = cg_str_begin();
            cg_str_push_c('(');
            cg_str_push_str(length);
            cg_str_push_s(" - (");
            cg_str_push_str(x);
            cg_str_push_s("))");
            lo = cg_str_end(off);
        } else {
            lo = x;
        }
    }
    let lov = cg_t();
    let hiv = cg_t();
    cg_b_ind();
    cg_b_s("int64_t ");
    cg_b_str(lov);
    cg_b_s(" = ");
    cg_b_str(lo);
    cg_b_s(";\n");

    var hi = length;
    if n.c != NO_ID {
        let x = cg_gen_x(n.c);
        if hi_from_end {
            let off = cg_str_begin();
            cg_str_push_c('(');
            cg_str_push_str(length);
            cg_str_push_s(" - (");
            cg_str_push_str(x);
            cg_str_push_s("))");
            hi = cg_str_end(off);
        } else {
            hi = x;
        }
    }
    cg_b_ind();
    cg_b_s("int64_t ");
    cg_b_str(hiv);
    cg_b_s(" = ");
    cg_b_str(hi);
    cg_b_s(";\n");

    let bc = cg_slice_boundchecks(se_nid);
    if bc != 0 {
        let off = cg_str_begin();
        var any = false;
        if (bc & SBC_LOWER) != 0 {
            cg_str_push_str(lov);
            cg_str_push_s(" < 0");
            any = true;
        }
        if (bc & SBC_ORDER) != 0 {
            if any { cg_str_push_s(" || "); }
            cg_str_push_str(hiv);
            cg_str_push_s(" < ");
            cg_str_push_str(lov);
            any = true;
        }
        if (bc & SBC_UPPER) != 0 {
            if any { cg_str_push_s(" || "); }
            cg_str_push_str(hiv);
            cg_str_push_s(" > ");
            cg_str_push_str(length);
        }
        let bad = cg_str_end(off);
        cg_b_ind();
        cg_b_s("if (");
        cg_b_str(bad);
        cg_b_s(") k_abort(K_E_SLICE, ");
        cg_b_str(cg_loc_args(n.fileidx, n.line));
        cg_b_s(");\n");
    }
    return lov, hiv;
}

recursive fn cg_gen_slice(se_nid: u32, into: CgStr) -> CgStr {
    let n = g_ast_nodes[se_nid as i64];
    var lv = cg_gen_loc(n.a);
    if g_ast_types[lv.t as i64].kind == TY_REF { cg_deref_loc(lv); }
    var v = cg_array_view(lv, false);
    let elems = cg_t();
    cg_b_ind();
    if v.typedelems { cg_b_str(cg_ct0(v.elem)); } else { cg_b_s("uint8_t"); }
    cg_b_s(" *");
    cg_b_str(elems);
    cg_b_s(" = ");
    cg_b_str(v.elems);
    cg_b_s(";\n");
    v.elems = elems;
    let len = cg_t();
    cg_b_ind();
    cg_b_s("int64_t ");
    cg_b_str(len);
    cg_b_s(" = ");
    cg_b_str(v.len);
    cg_b_s(";\n");
    let lov, hiv = cg_gen_slice_bounds(se_nid, len);
    let nt = tc_get_node_ty(se_nid);
    let et = if nt != NO_ID && g_ast_types[nt as i64].kind == TY_SLICE {
        nt
    } else {
        tc_slice_of(v.elem, n.fileidx, n.line, n.col, false)
    };
    var data = CgStr {};
    var count = CgStr {};
    if cg_is_fix(v.elem) {
        let dp = if v.typedelems { v.elems } else { cg_cast_ptr_expr(cg_ct0(v.elem), v.elems) };
        data = cg_cat_str_s_str(dp, " + ", lov);
        count = cg_cat_str_s_str(hiv, " - ", lov);
    } else {
        data = v.elems;
        count = len;
    }
    if into.len > 0 {
        cg_b_ind();
        cg_b_str(into);
        cg_b_s(".data = ");
        cg_b_str(data);
        cg_b_s("; ");
        cg_b_str(into);
        cg_b_s(".len = ");
        cg_b_str(count);
        cg_b_s(";\n");
        return into;
    }
    let tv = cg_t();
    cg_b_ind();
    cg_b_str(cg_ct0(et));
    cg_b_c(' ');
    cg_b_str(tv);
    cg_b_s(" = { ");
    cg_b_str(data);
    cg_b_s(", ");
    cg_b_str(count);
    cg_b_s(" };\n");
    return tv;
}

recursive fn cg_emit_hoisted_check(ta: u32, ea: u32, c: CgStr) {
    let tn = g_ast_nodes[ta as i64];
    let en = g_ast_nodes[ea as i64];
    var lv = cg_gen_loc(tn.a);
    while g_ast_types[lv.t as i64].kind == TY_REF { cg_deref_loc(lv); }
    let v = cg_array_view(lv, false);
    let idx = cg_gen_pure(tn.b);
    let tf = cg_loc_file(tn.fileidx);
    let ef = cg_loc_file(en.fileidx);
    let tl = cg_loc_line(tn.fileidx, tn.line);
    let el = cg_loc_line(en.fileidx, en.line);
    var file_s = tf;
    if !cg_str_eq(tf, ef) {
        let off = cg_str_begin();
        cg_str_push_c('(');
        cg_str_push_str(c);
        cg_str_push_s(") ? ");
        cg_str_push_str(tf);
        cg_str_push_s(" : ");
        cg_str_push_str(ef);
        file_s = cg_str_end(off);
    }
    var line_s = tl;
    if !cg_str_eq(tl, el) {
        let off = cg_str_begin();
        cg_str_push_c('(');
        cg_str_push_str(c);
        cg_str_push_s(") ? ");
        cg_str_push_str(tl);
        cg_str_push_s(" : ");
        cg_str_push_str(el);
        line_s = cg_str_end(off);
    }
    cg_b_ind();
    cg_b_s("(void)K_IDX((int64_t)(");
    cg_b_str(idx);
    cg_b_s("), ");
    cg_b_str(v.len);
    cg_b_s(", ");
    cg_b_str(file_s);
    cg_b_s(", ");
    cg_b_str(line_s);
    cg_b_s(");\n");
}

recursive fn cg_index_type_check(val: CgStr, ix_ty: u32, fileidx: i32, line: u32) -> CgStr {
    let t = g_ast_types[ix_ty as i64];
    let pvid = g_tc_ty_pool[t.detail_id as i64];
    if pvid == NO_ID { return val; }
    let glv = cg_global_len_lv(pvid);
    let loc = cg_loc_args(fileidx, line);
    let off = cg_str_begin();
    if (t.flags & TYF_IX_UPTO) == 0 {
        cg_str_push_s("K_IDX(");
        cg_str_push_str(val);
        cg_str_push_s(", ");
        cg_str_push_str(glv);
        cg_str_push_s(", ");
        cg_str_push_str(loc);
        cg_str_push_c(')');
    } else {
        cg_str_push_s("((uint64_t)(");
        cg_str_push_str(val);
        cg_str_push_s(") <= (uint64_t)(");
        cg_str_push_str(glv);
        cg_str_push_s(") ? (");
        cg_str_push_str(val);
        cg_str_push_s(") : (k_idxfail((int64_t)(");
        cg_str_push_str(val);
        cg_str_push_s("), (");
        cg_str_push_str(glv);
        cg_str_push_s("), ");
        cg_str_push_str(loc);
        cg_str_push_s("), (int64_t)0))");
    }
    return cg_str_end(off);
}

// ============================================================================
// Part 2: Stack Construction & Literals (`src/codegen_construct.h`)
// ============================================================================

fn cg_openat_count(stk: CgStr) -> u32 {
    let ok, cnt = cg_smap_get_str(g_cg_openat_tbl[..], stk);
    return if ok { cnt } else { 0 };
}

fn cg_openat_enter(stk: CgStr) {
    let cur = cg_openat_count(stk);
    let _ = cg_smap_put(g_cg_openat_tbl, g_cg_openat_cnt, stk, cur + 1);
}

fn cg_openat_exit(stk: CgStr) {
    let cur = cg_openat_count(stk);
    if cur > 0 {
        let _ = cg_smap_put(g_cg_openat_tbl, g_cg_openat_cnt, stk, cur - 1);
    }
}

fn cg_emit_val_store_tag(stk: CgStr, ts: i8, x: CgStr) {
    let sz = cg_str_i64(cg_int_size(ts));
    cg_room(stk, sz);
    let top = cg_top(stk);
    let ict = cg_int_ct(ts, true);
    cg_b_ind();
    cg_b_s("*(");
    cg_b_s(ict);
    cg_b_s(" *)");
    cg_b_str(top);
    cg_b_s(" = (");
    cg_b_s(ict);
    cg_b_s(")(");
    cg_b_str(x);
    cg_b_s(");\n");
    cg_bump(stk, sz);
}

fn cg_has_self_init(sl_nid: u32) -> bool {
    let sd = g_ast_slits[g_ast_nodes[sl_nid as i64].b as i64];
    var i: u32 = 0;
    while i < sd.inits_len {
        let v = g_ast_inits[(sd.inits_off + i) as i64].val;
        if v != NO_ID && g_ast_nodes[v as i64].kind == NK_SELFREF { return true; }
        i += 1;
    }
    return false;
}

fn cg_call_first_arg(call_nid: u32) -> u32 {
    let n = g_ast_nodes[call_nid as i64];
    if n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_DOT && g_ast_nodes[n.a as i64].a != NO_ID {
        return g_ast_nodes[n.a as i64].a;
    }
    let cd = g_ast_calls[n.b as i64];
    if cd.args_len > 0 { return g_ast_node_ids[cd.args_off as i64]; }
    return NO_ID;
}

fn cg_call_builds_at(call_nid: u32, rt: u32, et: u32, lenlv: CgStr) -> bool {
    if g_ast_types[rt as i64].kind != TY_ARRAY || g_ast_types[et as i64].kind != TY_ARRAY || cg_teq(rt, et) {
        return true;
    }
    let rt_var = g_ast_types[rt as i64].akind == AK_VAR;
    let et_var = g_ast_types[et as i64].akind == AK_VAR;
    if lenlv.len > 0 { return cg_is_resz(rt) || rt_var; }
    if cg_is_resz(rt) { return g_tc_nbi[call_nid as i64] == B_NONE || et_var; }
    return rt_var && et_var;
}

fn cg_variant_behind_tag(from: u32, to: u32, d: CgDst) -> CgDst {
    let ei = cg_ei_of(to);
    let vi = g_ast_types[from as i64].variant_idx;
    let en = g_ast_enums[g_tc_einsts[ei as i64].en_id as i64];
    cg_emit_val_store_tag(d.s, cg_tag_store(g_tc_einsts[ei as i64].en_id), cg_tag_const(ei, vi));
    let rz = cg_is_resz(from);
    if d.lenlv.len > 0 && !rz {
        cg_b_ind();
        cg_b_str(d.lenlv);
        cg_b_s(" = 0;\n");
    }
    return CgDst { k: DK_STACK, s: d.s, t: from, lenlv: if rz { d.lenlv } else { CgStr {} } };
}

recursive fn cg_rz_shape(tid: u32) -> bool, i64, u32 {
    let t = g_ast_types[tid as i64];
    if t.kind == TY_ARRAY {
        return true, 0, t.sub;
    }
    if t.kind == TY_STRUCT {
        let si = cg_si(tid);
        let inst = g_tc_sinsts[si as i64];
        let st = g_ast_structs[inst.st_id as i64];
        let last = tc_last_real_field(st.fields_off, st.fields_len);
        if last < 0 { return false, 0, NO_ID; }
        var i: i32 = 0;
        while i < last {
            let ft = g_tc_type_ids[(inst.ftypes_off + (i as u32)) as i64];
            if ft != NO_ID && !cg_is_fix(ft) { return false, 0, NO_ID; }
            i += 1;
        }
        let lo = cg_layout_fields_slice(st.fields_off, last as u32, inst.ftypes_off);
        let ok, sub, elem = cg_rz_shape(g_tc_type_ids[(inst.ftypes_off + (last as u32)) as i64]);
        if !ok { return false, 0, NO_ID; }
        return true, lo.size + sub, elem;
    }
    return false, 0, NO_ID;
}

recursive fn cg_fo_bytes(tid: u32, obj: CgStr, p: CgStr, tobytes: bool) {
    let si = cg_si(tid);
    let inst = g_tc_sinsts[si as i64];
    let st = g_ast_structs[inst.st_id as i64];
    var off: i64 = 0;
    var i:   u32 = 0;
    while i < st.fields_len {
        let f = g_ast_fields[(st.fields_off + i) as i64];
        let at = if off > 0 { cg_cat_s_str_s("(", cg_cat_str_s_i(p, " + ", off), ")") } else { p };
        if f.is_pad {
            if f.pad_size <= 0 { i += 1; continue; }
            if tobytes {
                cg_b_ind();
                cg_b_s("K_MEMZERO(");
                cg_b_str(at);
                cg_b_s(", ");
                cg_b_i64(f.pad_size);
                cg_b_s(");\n");
            }
            off += f.pad_size;
            i += 1;
            continue;
        }
        let ft = g_tc_type_ids[(inst.ftypes_off + i) as i64];
        let flv = cg_cat_str_s_str(obj, ".", cg_sanitize_ast(f.name));
        if cg_is_resz(ft) {
            if cg_is_frame_obj(ft) { cg_fo_bytes(ft, flv, at, tobytes); }
            return;
        }
        let ct = cg_ct0(ft);
        cg_b_ind();
        if tobytes {
            cg_b_s("*(");
            cg_b_str(ct);
            cg_b_s(" *)");
            cg_b_str(at);
            cg_b_s(" = ");
            cg_b_str(flv);
            cg_b_s(";\n");
        } else {
            cg_b_str(flv);
            cg_b_s(" = *(");
            cg_b_str(ct);
            cg_b_s(" *)");
            cg_b_str(at);
            cg_b_s(";\n");
        }
        off += cg_fixed_size(ft);
        i += 1;
    }
}

recursive fn cg_fo_view(lv: CgLoc) -> CgLoc {
    let tv = cg_t();
    cg_b_ind();
    cg_b_str(cg_ct0(lv.t));
    cg_b_c(' ');
    cg_b_str(tv);
    cg_b_s(";\n");
    cg_fo_bytes(lv.t, tv, lv.s, false);
    let th = cg_fo_tail_hdr(lv.t, tv);
    let pre = cg_fo_bytes_prefix(lv.t);
    cg_b_ind();
    cg_b_str(th);
    cg_b_s(".base = (");
    cg_b_str(lv.s);
    cg_b_s(") + ");
    cg_b_i64(pre);
    cg_b_s(";\n");
    cg_b_ind();
    cg_b_str(th);
    cg_b_s(".len = ");
    cg_b_str(lv.lenlv);
    cg_b_s(";\n");
    return CgLoc { s: tv, t: lv.t, val: true };
}

recursive fn cg_gen_src_elems(nid: u32) -> CgSrcElems {
    let n = g_ast_nodes[nid as i64];
    if n.kind == NK_STRLIT {
        let sv = ast_str(n.text);
        return CgSrcElems { elems: cg_str_raw(sv), n: cg_str_i64(sv.len) };
    }
    let t = tc_get_node_ty(nid);
    if g_ast_types[t as i64].kind == TY_SLICE {
        let x = cg_gen_pure(nid);
        return CgSrcElems { elems: cg_cat_sc(x, ".data"), n: cg_cat_sc(x, ".len") };
    }
    var lv = cg_gen_loc(nid);
    if g_ast_types[lv.t as i64].kind == TY_REF { cg_deref_loc(lv); }
    if g_ast_types[lv.t as i64].kind == TY_SLICE {
        return CgSrcElems { elems: cg_cat_sc(lv.s, ".data"), n: cg_cat_sc(lv.s, ".len") };
    }
    let v = cg_array_view(lv, false);
    let nn = cg_t();
    cg_b_ind();
    cg_b_s("int64_t ");
    cg_b_str(nn);
    cg_b_s(" = ");
    cg_b_str(v.len);
    cg_b_s(";\n");
    return CgSrcElems { elems: v.elems, n: nn };
}

recursive fn cg_gen_array_from_loc(lv: CgLoc, et: u32, stk: CgStr, fileidx: i32, line: u32, lenlv: CgStr) {
    if cg_is_static_limited(et) {
        cg_emit_val_store(stk, et, cg_adapt_to_fixed(lv, et, fileidx, line));
        return;
    }
    let v = cg_array_view(lv, false);
    let nn = cg_t();
    cg_b_ind();
    cg_b_s("int64_t ");
    cg_b_str(nn);
    cg_b_s(" = ");
    cg_b_str(v.len);
    cg_b_s(";\n");
    cg_emit_array_count(stk, et, lenlv, nn, true);
    cg_emit_copy_elems(stk, g_ast_types[et as i64].sub, v.elems, nn);
}

recursive fn cg_emit_rz_copy(lv_in: CgLoc, et: u32, stk: CgStr, lenlv: CgStr, fileidx: i32, line: u32) {
    var lv = lv_in;
    if cg_is_frame_obj(et) {
        if !lv.val { lv = cg_fo_view(lv); }
        let src = cg_t();
        cg_b_ind();
        cg_b_str(cg_ct0(et));
        cg_b_c(' ');
        cg_b_str(src);
        cg_b_s(" = ");
        cg_b_str(lv.s);
        cg_b_s(";\n");
        cg_b_ind();
        cg_b_str(lenlv);
        cg_b_s(" = ");
        cg_b_str(src);
        cg_b_s(";\n");
        let dh = cg_fo_tail_hdr(et, lenlv);
        let sh = cg_fo_tail_hdr(et, src);
        let top = cg_top(stk);
        cg_b_ind();
        cg_b_str(dh);
        cg_b_s(".base = ");
        cg_b_str(top);
        cg_b_s(";\n");
        let tail_arr = cg_fo_tail_arr(et);
        cg_emit_copy_elems(stk, g_ast_types[tail_arr as i64].sub, cg_cat_sc(sh, ".base"), cg_cat_sc(sh, ".len"));
        return;
    }
    let ok, prefix, elem = cg_rz_shape(et);
    if !ok {
        cg_fail(fileidx, line, "copying this resizable value is unsupported (variable-size prefix)");
        return;
    }
    let len = cg_t();
    cg_b_ind();
    cg_b_s("int64_t ");
    cg_b_str(len);
    cg_b_s(" = ");
    cg_b_str(lv.lenlv);
    cg_b_s(";\n");
    if prefix > 0 {
        let ps = cg_str_i64(prefix);
        cg_room(stk, ps);
        let top = cg_top(stk);
        cg_b_ind();
        cg_b_s("K_MEMCPY(");
        cg_b_str(top);
        cg_b_s(", ");
        cg_b_str(lv.s);
        cg_b_s(", ");
        cg_b_i64(prefix);
        cg_b_s(");\n");
        cg_bump(stk, ps);
    }
    let src_p = cg_cat_str_s_i(cg_parens(lv.s), " + ", prefix);
    cg_emit_copy_elems(stk, elem, src_p, len);
    cg_b_ind();
    cg_b_str(lenlv);
    cg_b_s(" = ");
    cg_b_str(len);
    cg_b_s(";\n");
}

recursive fn cg_gen_var_enum_from_loc(lv: CgLoc, et: u32, stk: CgStr) {
    let ei = cg_ei_of(et);
    let ein = g_tc_einsts[ei as i64];
    let en = g_ast_enums[ein.en_id as i64];
    let ts = cg_tag_store(ein.en_id);
    if g_ast_types[lv.t as i64].kind == TY_VARIANT {
        let vi = g_ast_types[lv.t as i64].variant_idx;
        cg_emit_val_store_tag(stk, ts, cg_tag_const(ei, vi));
        if !lv.val {
            let sz = cg_t();
            let sx = cg_size_x(lv.t, lv.s);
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
            cg_b_str(lv.s);
            cg_b_s(", (size_t)");
            cg_b_str(sz);
            cg_b_s(");\n");
            cg_bump(stk, sz);
        } else {
            cg_emit_val_store(stk, lv.t, lv.s);
        }
        return;
    }
    let sv = cg_fixed_local(lv.t, cg_t(), lv.s, false, NO_ID);
    cg_emit_val_store_tag(stk, ts, cg_cat_s_str_s("(int64_t)", sv, ".tag"));
    cg_b_ind();
    cg_b_s("switch (");
    cg_b_str(sv);
    cg_b_s(".tag) {\n");
    var vi: u32 = 0;
    while vi < en.vars_len {
        let psz = cg_variant_layout(ei, vi).size;
        let tc_c = cg_tag_const(ei, vi);
        cg_b_ind();
        cg_b_s("case ");
        cg_b_str(tc_c);
        cg_b_s(":\n");
        g_cg_ind += 1;
        if psz > 0 {
            let ps = cg_str_i64(psz);
            cg_room(stk, ps);
            let top = cg_top(stk);
            let vnm = cg_sanitize_ast(g_ast_variants[(en.vars_off + vi) as i64].name);
            cg_b_ind();
            cg_b_s("K_MEMCPY(");
            cg_b_str(top);
            cg_b_s(", &");
            cg_b_str(sv);
            cg_b_s(".u.v_");
            cg_b_str(vnm);
            cg_b_s(", ");
            cg_b_i64(psz);
            cg_b_s(");\n");
            cg_bump(stk, ps);
        }
        cg_l1("break;");
        g_cg_ind -= 1;
        vi += 1;
    }
    cg_l1("}");
}

recursive fn cg_construct_from_loc(lv_in: CgLoc, et: u32, stk: CgStr, lenlv: CgStr, fileidx: i32, line: u32) {
    var lv = lv_in;
    if g_ast_types[lv.t as i64].kind == TY_REF && g_ast_types[et as i64].kind != TY_REF {
        cg_deref_loc(lv);
    }
    if cg_is_resz(et) {
        if g_ast_types[lv.t as i64].kind == TY_SLICE && g_ast_types[et as i64].kind == TY_ARRAY {
            cg_gen_array_from_loc(lv, et, stk, fileidx, line, lenlv);
            return;
        }
        if g_ast_types[lv.t as i64].kind == TY_ARRAY || cg_teq(lv.t, et) {
            if cg_teq(lv.t, et) && g_ast_types[et as i64].kind != TY_ARRAY {
                cg_emit_rz_copy(lv, et, stk, lenlv, fileidx, line);
            } else {
                cg_gen_array_from_loc(lv, et, stk, fileidx, line, lenlv);
            }
            return;
        }
        if g_ast_types[et as i64].kind == TY_ENUM && !cg_is_resz(lv.t) {
            cg_gen_var_enum_from_loc(lv, et, stk);
            if lenlv.len > 0 {
                cg_b_ind();
                cg_b_str(lenlv);
                cg_b_s(" = 0;\n");
            }
            return;
        }
        cg_fail(fileidx, line, "unsupported resizable construction");
        return;
    }
    if lenlv.len > 0 && g_ast_types[et as i64].kind == TY_ARRAY {
        cg_gen_array_from_loc(lv, et, stk, fileidx, line, lenlv);
        return;
    }
    if cg_teq(lv.t, et) {
        let sz = cg_t();
        let sx = cg_size_x(et, lv.s);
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
        cg_b_str(lv.s);
        cg_b_s(", (size_t)");
        cg_b_str(sz);
        cg_b_s(");\n");
        cg_bump(stk, sz);
        return;
    }
    if g_ast_types[et as i64].kind == TY_ARRAY {
        cg_gen_array_from_loc(lv, et, stk, fileidx, line, lenlv);
        return;
    }
    if g_ast_types[et as i64].kind == TY_ENUM && (g_ast_types[et as i64].flags & TYF_VARMODE) != 0 {
        cg_gen_var_enum_from_loc(lv, et, stk);
        return;
    }
    cg_fail(fileidx, line, "unsupported construction adaptation");
}

recursive fn cg_gen_call_as(call_nid: u32, tid: u32, d: CgDst) {
    if d.k == DK_STACK {
        cg_construct_call(call_nid, tid, d.s, d.t, d.lenlv);
        return;
    }
    let rb = g_cg_b_str.len;
    cg_emit_call(call_nid, d, g_cg_b_str);
    let cnt = g_cg_b_str.len - rb;
    if d.k != DK_LVALUE || cnt == 0 {
        if cnt > 0 { g_cg_b_str.pop_n(cnt); }
        return;
    }
    let ret0 = g_cg_b_str[rb];
    g_cg_b_str.pop_n(cnt);
    let r0 = cg_call_val0(call_nid, ret0, tid);
    if !cg_str_eq(r0, d.s) {
        cg_b_ind();
        cg_b_str(d.s);
        cg_b_s(" = ");
        cg_b_str(r0);
        cg_b_s(";\n");
    }
}

// `src_kind`: 0 = call_nid (`cg_gen_call_as`), 1 = inlineblock_nid (`cg_emit_inline_block_body`)
recursive fn cg_gen_adt_adapted(from: u32, to: u32, d: CgDst, fileidx: i32, line: u32,
                                src_nid: u32, src_kind: u8) {
    if d.k == DK_DISCARD {
        if src_kind == 0 { cg_gen_call_as(src_nid, from, d); }
        else { cg_emit_inline_block_body(src_nid, d); }
        return;
    }
    if (g_ast_types[to as i64].flags & TYF_VARMODE) != 0 {
        if g_ast_types[from as i64].kind == TY_VARIANT {
            let td = cg_variant_behind_tag(from, to, d);
            if src_kind == 0 { cg_gen_call_as(src_nid, from, td); }
            else { cg_emit_inline_block_body(src_nid, td); }
            return;
        }
        let lv_s = cg_fixed_local(from, cg_t(), CgStr {}, false, NO_ID);
        let ld = CgDst { k: DK_LVALUE, s: lv_s, t: from };
        if src_kind == 0 { cg_gen_call_as(src_nid, from, ld); }
        else { cg_emit_inline_block_body(src_nid, ld); }
        cg_gen_var_enum_from_loc(CgLoc { s: lv_s, t: from, val: true }, to, d.s);
        if d.lenlv.len > 0 {
            cg_b_ind();
            cg_b_str(d.lenlv);
            cg_b_s(" = 0;\n");
        }
        return;
    }
    if g_ast_types[from as i64].kind == TY_VARIANT && cg_needs_result_location(from) {
        var base = d.s;
        if d.k == DK_STACK {
            let p = cg_t();
            let ct = cg_ct0(to);
            let top = cg_top(d.s);
            cg_b_ind();
            cg_b_str(ct);
            cg_b_s(" *");
            cg_b_str(p);
            cg_b_s(" = (");
            cg_b_str(ct);
            cg_b_s(" *)");
            cg_b_str(top);
            cg_b_s(";\n");
            cg_bump(d.s, cg_str_i64(cg_fixed_size(to)));
            base = cg_deref_expr(p);
        }
        let ei = cg_ei_of(to);
        let vi = g_ast_types[from as i64].variant_idx;
        let en = g_ast_enums[g_tc_einsts[ei as i64].en_id as i64];
        let vnm = cg_sanitize_ast(g_ast_variants[(en.vars_off + vi) as i64].name);
        cg_b_ind();
        cg_b_str(base);
        cg_b_s(".tag = ");
        cg_b_str(cg_tag_const(ei, vi));
        cg_b_s(";\n");
        let ld = CgDst { k: DK_LVALUE, s: cg_cat_str_s_str(base, ".u.v_", vnm), t: from };
        if src_kind == 0 { cg_gen_call_as(src_nid, from, ld); }
        else { cg_emit_inline_block_body(src_nid, ld); }
        return;
    }
    var lv = CgLoc { t: from };
    if cg_is_bytes_t(from) {
        let base, stk = cg_bytes_temp();
        lv.s = base;
        lv.stk = stk;
        let sd = CgDst { k: DK_STACK, s: stk, t: from };
        if src_kind == 0 { cg_gen_call_as(src_nid, from, sd); }
        else { cg_emit_inline_block_body(src_nid, sd); }
    } else {
        lv.val = true;
        lv.s = cg_fixed_local(from, cg_t(), CgStr {}, false, NO_ID);
        let ld = CgDst { k: DK_LVALUE, s: lv.s, t: from };
        if src_kind == 0 { cg_gen_call_as(src_nid, from, ld); }
        else { cg_emit_inline_block_body(src_nid, ld); }
    }
    let x = cg_adapt_to_fixed(lv, to, fileidx, line);
    if d.k == DK_LVALUE {
        cg_b_ind();
        cg_b_str(d.s);
        cg_b_s(" = ");
        cg_b_str(x);
        cg_b_s(";\n");
    } else {
        cg_emit_val_store(d.s, to, x);
    }
}

recursive fn cg_construct_call(call_nid: u32, et: u32, stk: CgStr, want: u32, lenlv: CgStr) {
    let n = g_ast_nodes[call_nid as i64];
    let has_ci = bce_has_cinfo(call_nid);
    let bi = g_tc_nbi[call_nid as i64];
    let rt0 = cg_call_ret_type(call_nid, 0);
    var fv_body = NO_ID;
    if has_ci {
        fv_body = g_tc_calls[g_tc_naux[call_nid as i64] as i64].fv_body;
    }
    let delivered = if fv_body != NO_ID { tc_get_node_ty(fv_body) } else { rt0 };
    if bi == B_NONE && delivered != NO_ID && cg_needs_result_location(delivered) && cg_teq(delivered, et) {
        let p = cg_t();
        let ct = cg_ct0(et);
        let top = cg_top(stk);
        cg_b_ind();
        cg_b_str(ct);
        cg_b_s(" *");
        cg_b_str(p);
        cg_b_s(" = (");
        cg_b_str(ct);
        cg_b_s(" *)");
        cg_b_str(top);
        cg_b_s(";\n");
        cg_bump(stk, cg_str_i64(cg_fixed_size(et)));
        let rb = g_cg_b_str.len;
        cg_emit_call(call_nid, CgDst { k: DK_LVALUE, s: cg_deref_expr(p), t: et }, g_cg_b_str);
        if g_cg_b_str.len > rb { g_cg_b_str.pop_n(g_cg_b_str.len - rb); }
        return;
    }
    let slot_c = if want != NO_ID { want } else { et };
    let fixarr_pre = rt0 != NO_ID && cg_is_fix(rt0) &&
                     (g_ast_types[rt0 as i64].kind == TY_ARRAY || g_ast_types[rt0 as i64].kind == TY_SLICE);
    let own = fv_body == NO_ID && rt0 != NO_ID &&
              ((cg_is_bytes_t(rt0) && (!cg_is_bytes_t(slot_c) || !cg_call_builds_at(call_nid, rt0, slot_c, lenlv))) ||
               (fixarr_pre && cg_is_bytes_t(slot_c)));
    let call_dst = if own { CgDst {} } else { CgDst { k: DK_STACK, s: stk, t: slot_c, lenlv: lenlv } };
    let rb = g_cg_b_str.len;
    cg_emit_call(call_nid, call_dst, g_cg_b_str);
    let rcnt = g_cg_b_str.len - rb;
    if rcnt == 0 || cg_is_void_t(et) {
        if rcnt > 0 { g_cg_b_str.pop_n(rcnt); }
        return;
    }
    let ret0 = g_cg_b_str[rb];
    g_cg_b_str.pop_n(rcnt);

    let slot = if want != NO_ID { want } else { et };
    if tc_is_rel_ref(slot) {
        cg_emit_rel_store(stk, slot, cg_call_val0(call_nid, ret0, slot), n.fileidx, n.line, CgRelFacts {});
        return;
    }
    if rt0 != NO_ID && cg_is_resz(rt0) && g_ast_types[rt0 as i64].kind == TY_ARRAY &&
       lenlv.len == 0 && g_ast_types[et as i64].kind == TY_ARRAY && ret0.len > 0 {
        let lv = CgLoc {
            s:     cg_cat_sc(ret0, ".base"),
            t:     rt0,
            val:   false,
            lenlv: cg_cat_sc(ret0, ".len"),
        };
        cg_gen_array_from_loc(lv, et, stk, n.fileidx, n.line, lenlv);
        return;
    }
    let fixarr = rt0 != NO_ID && cg_is_fix(rt0) &&
                 (g_ast_types[rt0 as i64].kind == TY_ARRAY || g_ast_types[rt0 as i64].kind == TY_SLICE);
    if rt0 != NO_ID && cg_is_bytes_t(et) && (tc_is_plain_ref(rt0) || fixarr || own) {
        cg_construct_from_loc(cg_call_res_loc(call_nid, ret0), et, stk, lenlv, n.fileidx, n.line);
        return;
    }
    if !cg_is_bytes_t(et) {
        if rt0 != NO_ID && cg_is_bytes_t(rt0) && cg_is_static_limited(et) {
            cg_emit_val_store(stk, et, cg_adapt_to_fixed(cg_call_res_loc(call_nid, ret0), et, n.fileidx, n.line));
        } else {
            cg_emit_val_store(stk, et, cg_call_val0(call_nid, ret0, et));
        }
    }
}

recursive fn cg_gen_construct(nid: u32, stk: CgStr, want: u32, lenlv: CgStr = CgStr {}) {
    let prev_lit = cg_task_lit_enter(nid);
    defer { cg_task_lit_exit(prev_lit); }
    let n = g_ast_nodes[nid as i64];
    if cg_has_fill(nid) {
        let fl = cg_get_fill(nid);
        let target = if want != NO_ID { want } else { fl.t };
        if tc_is_rel_ref(target) {
            cg_emit_rel_store(stk, target, cg_gen_x(nid), n.fileidx, n.line, cg_rel_value(nid));
        } else if cg_is_varint_t(target) {
            cg_emit_varint_store(stk, cg_gen_xd(nid, g_tc_prim_ints[IS_I64 as i64]));
        } else if cg_is_bytes_t(target) || cg_is_resz(target) {
            cg_construct_from_loc(fl, target, stk, lenlv, n.fileidx, n.line);
        } else {
            cg_emit_val_store(stk, target, cg_gen_xd(nid, target));
        }
        return;
    }
    let nrvo_vid = cg_nrvo_bound_at(nid, stk, lenlv);
    if nrvo_vid != NO_ID {
        cg_emit_nrvo_finish(g_cg_nrvo[nrvo_vid as i64]);
        return;
    }
    var et = tc_get_node_ty(nid);
    let eff = if want != NO_ID { want } else { et };
    if cg_is_varint_t(eff) {
        cg_emit_varint_store(stk, cg_gen_xd(nid, g_tc_prim_ints[IS_I64 as i64]));
        return;
    }
    if want != NO_ID && et != NO_ID && g_ast_types[want as i64].kind == TY_ARRAY && cg_is_bytes_t(want) &&
       g_ast_types[et as i64].kind == TY_ARRAY && cg_is_bytes_t(et) && !cg_teq(want, et) &&
       cg_teq(g_ast_types[want as i64].sub, g_ast_types[et as i64].sub) {
        et = want;
    }
    if want != NO_ID && et != NO_ID && cg_is_static_limited(want) &&
       (g_ast_types[et as i64].kind == TY_ARRAY || g_ast_types[et as i64].kind == TY_SLICE) && !cg_teq(et, want) {
        et = want;
    }
    if want != NO_ID && cg_needs_deref(tc_get_node_ty(nid), want) {
        if cg_is_bytes_t(want) { cg_construct_from_loc(cg_gen_loc(nid), want, stk, lenlv, n.fileidx, n.line); }
        else { cg_emit_val_store(stk, want, cg_gen_xd(nid, want)); }
        return;
    }
    if cg_is_ctl(nid) {
        cg_gen_any(nid, CgDst { k: DK_STACK, s: stk, t: want, lenlv: lenlv });
        return;
    }
    cg_openat_enter(stk);
    defer { cg_openat_exit(stk); }
    if n.kind == NK_CALL && g_tc_nbi[nid as i64] == B_COPY {
        let target = if want != NO_ID { want } else { et };
        let lv = cg_gen_loc(cg_call_first_arg(nid));
        if cg_is_bytes_t(target) { cg_construct_from_loc(lv, target, stk, lenlv, n.fileidx, n.line); }
        else { cg_emit_val_store(stk, target, cg_load_loc(lv, target, n.fileidx, n.line)); }
        return;
    }
    if want != NO_ID && et != NO_ID && cg_is_fix(et) &&
       (g_ast_types[et as i64].kind == TY_ARRAY || g_ast_types[et as i64].kind == TY_SLICE) &&
       g_ast_types[want as i64].kind == TY_ARRAY && cg_is_bytes_t(want) {
        let lv = CgLoc { s: cg_snapshot(et, cg_gen_xd(nid, et)), t: et, val: true };
        cg_construct_from_loc(lv, want, stk, lenlv, n.fileidx, n.line);
        return;
    }
    if n.kind == NK_CALL {
        let from = cg_adt_from(nid);
        if from != NO_ID {
            cg_gen_adt_adapted(from, et, CgDst { k: DK_STACK, s: stk, t: et, lenlv: lenlv },
                               n.fileidx, n.line, nid, 0);
            return;
        }
        cg_construct_call(nid, et, stk, want, lenlv);
        return;
    }
    if want != NO_ID && tc_is_rel_ref(want) && g_ast_types[et as i64].kind == TY_REF {
        cg_emit_rel_store(stk, want, cg_gen_x(nid), n.fileidx, n.line, cg_rel_value(nid));
        return;
    }
    if !cg_is_bytes_t(eff) && !cg_is_bytes_t(et) {
        let is_sl_no_sp = n.kind == NK_STRUCTLIT && g_ast_slits[n.b as i64].spread == NO_ID;
        if (is_sl_no_sp || n.kind == NK_ARRAYLIT) && cg_has_rel_ref(eff) {
            let cid = cg_mark_cons_begin(stk);
            cg_fixed_lit_at_stk(nid, stk);
            cg_mark_loop_end(cid);
            return;
        }
        cg_emit_val_store(stk, eff, cg_gen_xd(nid, eff));
        return;
    }
    if n.kind == NK_NULLLIT {
        let rt = g_ast_types[et as i64];
        if rt.storage == IS_VARINT {
            cg_room(stk, cg_str_add("1"));
            cg_b_ind();
            cg_b_s("*");
            cg_b_str(cg_top(stk));
            cg_b_s(" = 0;\n");
            cg_bump(stk, cg_str_add("1"));
        } else {
            let sz = cg_fixed_size(et);
            let szs = cg_str_i64(sz);
            cg_room(stk, szs);
            cg_b_ind();
            cg_b_s("K_MEMZERO(");
            cg_b_str(cg_top(stk));
            cg_b_s(", ");
            cg_b_i64(sz);
            cg_b_s(");\n");
            cg_bump(stk, szs);
        }
        return;
    }
    if n.kind == NK_STRLIT {
        let sv = ast_str(n.text);
        let lens = cg_str_i64(sv.len);
        cg_emit_array_count(stk, et, lenlv, lens, false);
        if sv.len > 0 {
            cg_room(stk, lens);
            let top = cg_top(stk);
            cg_b_ind();
            cg_b_s("K_MEMCPY(");
            cg_b_str(top);
            cg_b_s(", ");
            cg_b_str(cg_str_raw(sv));
            cg_b_s(", ");
            cg_b_i64(sv.len);
            cg_b_s(");\n");
            cg_bump(stk, lens);
        }
        return;
    }
    if n.kind == NK_ARRAYLIT {
        if (n.flags & NF_FLAG1) == 0 || cg_teq(et, tc_get_node_ty(nid)) {
            let cid = cg_mark_cons_begin(stk);
            cg_gen_array_lit(nid, stk, lenlv, et);
            cg_mark_loop_end(cid);
            return;
        }
    }
    if n.kind == NK_STRUCTLIT {
        let cid = cg_mark_cons_begin(stk);
        cg_gen_struct_lit(nid, stk, lenlv);
        cg_mark_loop_end(cid);
        return;
    }
    if n.kind == NK_DOT && (g_tc_nflags[nid as i64] & TCNF_VARIANT_CONST) != 0 {
        let ei = cg_ei_of(et);
        let vi = g_tc_naux[nid as i64];
        cg_emit_val_store_tag(stk, cg_tag_store(g_tc_einsts[ei as i64].en_id), cg_tag_const(ei, vi));
        if lenlv.len > 0 {
            cg_b_ind();
            cg_b_str(lenlv);
            cg_b_s(" = 0;\n");
        }
        return;
    }
    if n.kind == NK_SLICEEXPR && g_ast_types[et as i64].kind == TY_ARRAY {
        let slv = CgLoc {
            s:   cg_gen_slice(nid, CgStr {}),
            t:   tc_slice_of(g_ast_types[et as i64].sub, n.fileidx, n.line, n.col, false),
            val: true,
        };
        cg_gen_array_from_loc(slv, et, stk, n.fileidx, n.line, lenlv);
        return;
    }
    cg_construct_from_loc(cg_gen_loc(nid), et, stk, lenlv, n.fileidx, n.line);
}

recursive fn cg_gen_fo_as_bytes(nid: u32, stk: CgStr, tid: u32, lenlv: CgStr) {
    cg_openat_enter(stk);
    defer { cg_openat_exit(stk); }
    let n = g_ast_nodes[nid as i64];
    if n.kind == NK_STRUCTLIT && cg_teq(tc_get_node_ty(nid), tid) && !cg_has_fill(nid) {
        let si = cg_si(tid);
        let inst = g_tc_sinsts[si as i64];
        let st = g_ast_structs[inst.st_id as i64];
        cg_gen_field_inits(nid, st.fields_off, st.fields_len, inst.ftypes_off, stk, lenlv, CgStr {}, false, CgLoc {});
        return;
    }
    let pre = cg_fo_bytes_prefix(tid);
    var p = CgStr {};
    if pre > 0 {
        p = cg_t();
        let top = cg_top(stk);
        cg_b_ind();
        cg_b_s("uint8_t *");
        cg_b_str(p);
        cg_b_s(" = ");
        cg_b_str(top);
        cg_b_s(";\n");
        cg_bump(stk, cg_str_i64(pre));
    }
    let h = cg_t();
    cg_b_ind();
    cg_b_str(cg_ct0(tid));
    cg_b_c(' ');
    cg_b_str(h);
    cg_b_s(";\n");
    cg_gen_construct(nid, stk, tid, h);
    if pre > 0 { cg_fo_bytes(tid, h, p, true); }
    cg_b_ind();
    cg_b_str(lenlv);
    cg_b_s(" = ");
    cg_b_str(cg_fo_tail_hdr(tid, h));
    cg_b_s(".len;\n");
}

recursive fn cg_freeze_fill(nid: u32, tid_in: u32) {
    if nid == NO_ID || g_ast_nodes[nid as i64].kind == NK_SELFREF || cg_has_fill(nid) { return; }
    var tid = tid_in;
    let n = g_ast_nodes[nid as i64];
    if cg_has_rel_ref_any(tid) {
        if n.kind == NK_STRUCTLIT {
            var foff:       u32 = 0;
            var flen:       u32 = 0;
            var ftypes_off: u32 = 0;
            let t = g_ast_types[tid as i64];
            if t.kind == TY_STRUCT {
                let si = cg_si(tid);
                let inst = g_tc_sinsts[si as i64];
                let st = g_ast_structs[inst.st_id as i64];
                foff = st.fields_off;
                flen = st.fields_len;
                ftypes_off = inst.ftypes_off;
            } else {
                let ei = if t.kind == TY_VARIANT { cg_ei_var(tid) } else { cg_ei_of(tid) };
                let vi = if t.kind == TY_VARIANT { t.variant_idx } else { g_tc_naux[nid as i64] };
                let vr = g_tc_vruns[(g_tc_einsts[ei as i64].vft_off + vi) as i64];
                foff = vr.fields_off;
                flen = vr.fields_len;
                ftypes_off = vr.ftypes_off;
            }
            var fi: u32 = 0;
            while fi < flen {
                let iv = cg_structlit_init_for(nid, foff, flen, fi);
                if iv != NO_ID { cg_freeze_fill(iv, g_tc_type_ids[(ftypes_off + fi) as i64]); }
                fi += 1;
            }
            return;
        }
        if n.kind == NK_ARRAYLIT && g_ast_types[tid as i64].kind == TY_ARRAY {
            let sub = g_ast_types[tid as i64].sub;
            if (n.flags & NF_FLAG1) != 0 {
                cg_freeze_fill(n.c, g_tc_prim_ints[IS_I64 as i64]);
            } else if (n.flags & NF_FLAG0) != 0 {
                cg_freeze_fill(n.a, sub);
            } else {
                var i: u32 = 0;
                while i < n.b {
                    cg_freeze_fill(g_ast_node_ids[(n.a + i) as i64], sub);
                    i += 1;
                }
            }
            return;
        }
    }
    if cg_is_varint_t(tid) { tid = g_tc_prim_ints[IS_I64 as i64]; }
    if tc_is_rel_ref(tid) {
        let rt = g_ast_types[tid as i64];
        tid = tc_ref_to(rt.sub, n.fileidx, n.line, n.col, (rt.flags & TYF_OPTIONAL) != 0, false);
    }
    var lv = CgLoc { t: tid };
    if cg_is_resz(tid) {
        let h, stk = cg_rz_temp(tid);
        cg_gen_any(nid, CgDst { k: DK_STACK, s: stk, t: tid, lenlv: cg_rz_len_lv(tid, h) });
        lv = cg_rz_temp_loc(tid, h, stk);
    } else if cg_is_bytes_t(tid) {
        let base, stk = cg_bytes_temp();
        lv.s = base;
        lv.stk = stk;
        cg_gen_construct(nid, stk, tid, CgStr {});
    } else {
        lv.val = true;
        lv.s = cg_snapshot(tid, cg_gen_xd(nid, tid));
    }
    cg_set_fill(nid, lv);
    g_cg_b_u32_3.push(nid);
}

fn cg_unfreeze_fill(mark: i64) {
    while g_cg_b_u32_3.len > mark {
        cg_clear_fill(g_cg_b_u32_3.pop());
    }
}

fn cg_stk_gap(stk: CgStr, bytes: i64) {
    if bytes <= 0 { return; }
    let bs = cg_str_i64(bytes);
    cg_room(stk, bs);
    cg_b_ind();
    cg_b_s("K_MEMZERO(");
    cg_b_str(cg_top(stk));
    cg_b_s(", ");
    cg_b_i64(bytes);
    cg_b_s(");\n");
    cg_bump(stk, bs);
}

recursive fn cg_fixed_lit_emit_field(stk: CgStr, holder_ty: u32, init: u32, ft: u32,
                                     fieldoff: i64, fileidx: i32, line: u32) {
    if init == NO_ID {
        cg_stk_gap(stk, cg_fixed_size(ft));
        return;
    }
    if tc_is_rel_ref(ft) {
        if g_ast_nodes[init as i64].kind == NK_SELFREF {
            cg_emit_rel_self_store(stk, ft, fieldoff, fileidx, line);
        } else {
            var f = cg_rel_value(init);
            f.apart = cg_rel_slot_apart(ft, holder_ty, fieldoff);
            cg_emit_rel_store(stk, ft, cg_gen_x(init), fileidx, line, f);
        }
        return;
    }
    let ik = g_ast_nodes[init as i64].kind;
    if (ik == NK_STRUCTLIT || ik == NK_ARRAYLIT) && cg_has_rel_ref(ft) {
        cg_fixed_lit_at_stk(init, stk);
        return;
    }
    if cg_has_rel_ref(ft) && cg_is_fix(ft) {
        cg_gen_construct(init, stk, ft, CgStr {});
        return;
    }
    cg_emit_val_store(stk, ft, cg_gen_xd(init, ft));
}

recursive fn cg_fixed_lit_fields_stk(sl_nid: u32, stk: CgStr, holder_ty: u32,
                                     foff: u32, flen: u32, ftypes_off: u32,
                                     lo:   CgLayout, total: i64, base: i64,
                                     fileidx: i32, line: u32) {
    var cur: i64 = 0;
    var i:   u32 = 0;
    while i < flen {
        if g_ast_fields[(foff + i) as i64].is_pad { i += 1; continue; }
        let off = g_cg_lo_offs[(lo.offs_off + i) as i64];
        cg_stk_gap(stk, off - cur);
        cur = off;
        let ft = g_tc_type_ids[(ftypes_off + i) as i64];
        let iv = cg_structlit_init_for(sl_nid, foff, flen, i);
        cg_fixed_lit_emit_field(stk, holder_ty, iv, ft, base + off, fileidx, line);
        cur += cg_fixed_size(ft);
        i += 1;
    }
    cg_stk_gap(stk, total - cur);
}

recursive fn cg_fixed_lit_at_stk(nid: u32, stk: CgStr) {
    let n = g_ast_nodes[nid as i64];
    let et = tc_get_node_ty(nid);
    if n.kind == NK_ARRAYLIT {
        let t = g_ast_types[et as i64];
        let elem = t.sub;
        let count = cg_lit_count(nid);
        if t.akind == AK_LIMITED { cg_emit_len_store(stk, cg_len_store(et), cg_str_i64(count)); }
        if (n.flags & NF_FLAG0) != 0 {
            let fmark = g_cg_b_u32_3.len;
            cg_freeze_fill(n.a, elem);
            let iv = cg_t();
            cg_b_ind();
            cg_b_s("for (int64_t ");
            cg_b_str(iv);
            cg_b_s(" = 0; ");
            cg_b_str(iv);
            cg_b_s(" < ");
            cg_b_i64(count);
            cg_b_s("; ");
            cg_b_str(iv);
            cg_b_s("++) {\n");
            g_cg_ind += 1;
            cg_push_sc(CG_SC_PLAIN);
            cg_fixed_lit_emit_field(stk, et, n.a, elem, 0, n.fileidx, n.line);
            cg_pop_sc();
            g_cg_ind -= 1;
            cg_l1("}");
            cg_unfreeze_fill(fmark);
        } else {
            var i: u32 = 0;
            while i < n.b {
                cg_fixed_lit_emit_field(stk, et, g_ast_node_ids[(n.a + i) as i64], elem, 0, n.fileidx, n.line);
                i += 1;
            }
        }
        if t.akind == AK_LIMITED { cg_stk_gap(stk, (cg_arr_size(et) - count) * cg_fixed_size(elem)); }
        return;
    }
    let t = g_ast_types[et as i64];
    if t.kind == TY_STRUCT {
        let si = cg_si(et);
        let inst = g_tc_sinsts[si as i64];
        let st = g_ast_structs[inst.st_id as i64];
        let lo = cg_struct_layout(si);
        cg_fixed_lit_fields_stk(nid, stk, et, st.fields_off, st.fields_len, inst.ftypes_off,
                                lo, lo.size, 0, n.fileidx, n.line);
        return;
    }
    if t.kind == TY_VARIANT {
        let ei = cg_ei_var(et);
        let vi = t.variant_idx;
        let vr = g_tc_vruns[(g_tc_einsts[ei as i64].vft_off + vi) as i64];
        let lo = cg_variant_layout(ei, vi);
        cg_fixed_lit_fields_stk(nid, stk, et, vr.fields_off, vr.fields_len, vr.ftypes_off,
                                lo, lo.size, 0, n.fileidx, n.line);
        return;
    }
    let ei = cg_ei_of(et);
    let ein = g_tc_einsts[ei as i64];
    let vi = g_tc_naux[nid as i64];
    cg_emit_val_store_tag(stk, cg_tag_store(ein.en_id), cg_tag_const(ei, vi));
    let vr = g_tc_vruns[(ein.vft_off + vi) as i64];
    let lo = cg_variant_layout(ei, vi);
    let ts = cg_tag_size(ein.en_id);
    cg_fixed_lit_fields_stk(nid, stk, et, vr.fields_off, vr.fields_len, vr.ftypes_off,
                            lo, lo.size, ts, n.fileidx, n.line);
    cg_stk_gap(stk, cg_fixed_size(et) - ts - lo.size);
}

recursive fn cg_fixed_lit_at(nid: u32, dst: CgStr) {
    let p = cg_t();
    let ct = cg_ct0(tc_get_node_ty(nid));
    cg_b_ind();
    cg_b_str(ct);
    cg_b_s(" *");
    cg_b_str(p);
    cg_b_s(" = &");
    cg_b_str(dst);
    cg_b_s(";\n");
    cg_fixed_lit_at_lv(nid, cg_deref_expr(p), true);
}

recursive fn cg_fixed_lit_at_lv(nid: u32, base: CgStr, inroot: bool) {
    if g_ast_nodes[nid as i64].kind == NK_ARRAYLIT {
        cg_fixed_array_lit_at(nid, base, inroot);
        return;
    }
    cg_struct_lit_at(nid, base, inroot);
}

recursive fn cg_fixed_array_lit_at(al_nid: u32, base: CgStr, inroot: bool) {
    let n = g_ast_nodes[al_nid as i64];
    let et = tc_get_node_ty(al_nid);
    let t = g_ast_types[et as i64];
    let elem = t.sub;
    let rel = tc_is_rel_ref(elem);
    let count = cg_lit_count(al_nid);
    if t.akind == AK_LIMITED {
        cg_b_ind();
        cg_b_str(base);
        cg_b_s(".len = ");
        cg_b_i64(count);
        cg_b_s(";\n");
    }
    if (n.flags & NF_FLAG0) != 0 {
        if !cg_has_rel_ref(elem) {
            let ok_ub, ub = cg_uniform_fill_byte(n.a, elem);
            if ok_ub {
                cg_b_ind();
                cg_b_s("K_MEMSET(");
                cg_b_str(base);
                cg_b_s(".e, ");
                cg_b_i64(ub);
                cg_b_s(", ");
                cg_b_i64(count);
                cg_b_s(" * sizeof(");
                cg_b_str(base);
                cg_b_s(".e[0]));\n");
                return;
            }
        }
        let fmark = g_cg_b_u32_3.len;
        cg_freeze_fill(n.a, elem);
        let perelem = cg_has_rel_ref(elem);
        let fv = if perelem { CgStr {} } else { cg_gen_xd(n.a, elem) };
        let iv = cg_t();
        cg_b_ind();
        cg_b_s("for (int64_t ");
        cg_b_str(iv);
        cg_b_s(" = 0; ");
        cg_b_str(iv);
        cg_b_s(" < ");
        cg_b_i64(count);
        cg_b_s("; ");
        cg_b_str(iv);
        cg_b_s("++) {\n");
        g_cg_ind += 1;
        let path = cg_cat_sc(cg_cat_str_s_str(base, ".e[", iv), "]");
        cg_push_sc(CG_SC_PLAIN);
        if perelem {
            if rel {
                cg_emit_rel_store_at(cg_cat_ss("(uint8_t *)&", path), elem, cg_gen_x(n.a),
                                     n.fileidx, n.line, inroot, cg_rel_value(n.a));
            } else {
                cg_gen_any(n.a, CgDst { k: DK_LVALUE, s: path, t: elem });
            }
        } else {
            cg_b_ind();
            cg_b_str(path);
            cg_b_s(" = ");
            cg_b_str(fv);
            cg_b_s(";\n");
        }
        cg_pop_sc();
        g_cg_ind -= 1;
        cg_l1("}");
        cg_unfreeze_fill(fmark);
        return;
    }
    var i: u32 = 0;
    while i < n.b {
        let e = g_ast_node_ids[(n.a + i) as i64];
        let path = cg_cat_sc(cg_cat_str_s_i(base, ".e[", i), "]");
        if rel {
            cg_emit_rel_store_at(cg_cat_ss("(uint8_t *)&", path), elem, cg_gen_x(e),
                                 n.fileidx, n.line, inroot, cg_rel_value(e));
        } else {
            cg_gen_any(e, CgDst { k: DK_LVALUE, s: path, t: elem });
        }
        i += 1;
    }
}

recursive fn cg_struct_lit_fieldset(sl_nid: u32, b: CgStr, holder_ty: u32,
                                    foff: u32, flen: u32, ftypes_off: u32,
                                    lo: CgLayout, baseoff: i64, inroot: bool) {
    let n = g_ast_nodes[sl_nid as i64];
    let sd = g_ast_slits[n.b as i64];
    var i: u32 = 0;
    while i < flen {
        let f = g_ast_fields[(foff + i) as i64];
        if f.is_pad { i += 1; continue; }
        let init = cg_structlit_init_for(sl_nid, foff, flen, i);
        let ft = g_tc_type_ids[(ftypes_off + i) as i64];
        let path = cg_cat_str_s_str(b, ".", cg_sanitize_ast(f.name));
        if init == NO_ID {
            if sd.spread != NO_ID { i += 1; continue; }
            cg_b_ind();
            cg_b_s("K_MEMZERO(&");
            cg_b_str(path);
            cg_b_s(", sizeof(");
            cg_b_str(path);
            cg_b_s("));\n");
            i += 1;
            continue;
        }
        if tc_is_rel_ref(ft) {
            let foff_b = baseoff + g_cg_lo_offs[(lo.offs_off + i) as i64];
            if g_ast_nodes[init as i64].kind == NK_SELFREF {
                cg_emit_rel_self_at(cg_cat_ss("(uint8_t *)&", path), ft, foff_b, n.fileidx, n.line, inroot);
            } else {
                var rf = cg_rel_value(init);
                rf.apart = cg_rel_slot_apart(ft, holder_ty, foff_b);
                cg_emit_rel_store_at(cg_cat_ss("(uint8_t *)&", path), ft, cg_gen_x(init),
                                     n.fileidx, n.line, inroot, rf);
            }
            i += 1;
            continue;
        }
        cg_gen_any(init, CgDst { k: DK_LVALUE, s: path, t: ft });
        i += 1;
    }
}

recursive fn cg_struct_lit_at(sl_nid: u32, base: CgStr, inroot: bool) {
    let n = g_ast_nodes[sl_nid as i64];
    let sd = g_ast_slits[n.b as i64];
    let et = tc_get_node_ty(sl_nid);
    if cg_zero_default_value(sl_nid, et) {
        cg_emit_default_into(base, et);
        return;
    }
    let t = g_ast_types[et as i64];
    if t.kind == TY_STRUCT {
        let si = cg_si(et);
        let inst = g_tc_sinsts[si as i64];
        let st = g_ast_structs[inst.st_id as i64];
        if sd.spread != NO_ID {
            let bv = cg_gen_val(sd.spread);
            cg_b_ind();
            cg_b_str(base);
            cg_b_s(" = ");
            cg_b_str(bv);
            cg_b_s(";\n");
        } else if tc_last_real_field(st.fields_off, st.fields_len) < 0 {
            cg_b_ind();
            cg_b_s("K_MEMZERO(&");
            cg_b_str(base);
            cg_b_s(", sizeof(");
            cg_b_str(base);
            cg_b_s("));\n");
        }
        cg_struct_lit_fieldset(sl_nid, base, et, st.fields_off, st.fields_len, inst.ftypes_off,
                               cg_struct_layout(si), 0, inroot);
        return;
    }
    if t.kind == TY_VARIANT {
        let ei = cg_ei_var(et);
        let vi = t.variant_idx;
        let vr = g_tc_vruns[(g_tc_einsts[ei as i64].vft_off + vi) as i64];
        if tc_last_real_field(vr.fields_off, vr.fields_len) < 0 {
            cg_b_ind();
            cg_b_s("K_MEMZERO(&");
            cg_b_str(base);
            cg_b_s(", sizeof(");
            cg_b_str(base);
            cg_b_s("));\n");
        }
        cg_struct_lit_fieldset(sl_nid, base, et, vr.fields_off, vr.fields_len, vr.ftypes_off,
                               cg_variant_layout(ei, vi), 0, inroot);
        return;
    }
    let ei = cg_ei_of(et);
    let ein = g_tc_einsts[ei as i64];
    let en = g_ast_enums[ein.en_id as i64];
    let vi = g_tc_naux[sl_nid as i64];
    cg_b_ind();
    cg_b_str(base);
    cg_b_s(".tag = ");
    cg_b_str(cg_tag_const(ei, vi));
    cg_b_s(";\n");
    let vr = g_tc_vruns[(ein.vft_off + vi) as i64];
    if !cg_empty_layout(vr.fields_off, vr.fields_len) {
        let vnm = cg_sanitize_ast(g_ast_variants[(en.vars_off + vi) as i64].name);
        cg_struct_lit_fieldset(sl_nid, cg_cat_str_s_str(base, ".u.v_", vnm), et,
                               vr.fields_off, vr.fields_len, vr.ftypes_off,
                               cg_variant_layout(ei, vi), cg_tag_size(ein.en_id), inroot);
    }
}

recursive fn cg_gen_array_lit(al_nid: u32, stk: CgStr, lenlv: CgStr, as_ty: u32) {
    let n = g_ast_nodes[al_nid as i64];
    let et = if as_ty != NO_ID { as_ty } else { tc_get_node_ty(al_nid) };
    let elem = g_ast_types[et as i64].sub;
    if (n.flags & NF_FLAG1) != 0 {
        let cv = cg_gen_x(n.c);
        let tv = cg_t();
        cg_b_ind();
        cg_b_s("int64_t ");
        cg_b_str(tv);
        cg_b_s(" = ");
        cg_b_str(cv);
        cg_b_s(";\n");
        cg_b_ind();
        cg_b_s("if (");
        cg_b_str(tv);
        cg_b_s(" < 0 || ");
        cg_b_str(tv);
        cg_b_s(" > (int64_t)UINT32_MAX) k_abort(K_E_CAPRANGE, ");
        cg_b_str(cg_loc_args(n.fileidx, n.line));
        cg_b_s(");\n");
        let esz = cg_fixed_size(elem);
        cg_array_room(stk, tv, esz, 8);
        let top = cg_top(stk);
        if !g_cg_opts.checked_data_stacks && esz > 0 {
            cg_b_ind();
            cg_b_s("if (K_UNLIKELY((uint64_t)");
            cg_b_str(tv);
            cg_b_s(" > (UINT64_MAX - 8) / ");
            cg_b_i64(esz);
            cg_b_s(")) k_stack_overflow(");
            cg_b_str(top);
            cg_b_s(");\n");
            cg_b_ind();
            cg_b_s("if (K_UNLIKELY(8 + (uint64_t)");
            cg_b_str(tv);
            cg_b_s(" * ");
            cg_b_i64(esz);
            cg_b_s(" >= K_STACK_GAP)) k_stack_check_large(");
            cg_b_str(top);
            cg_b_s(", 8 + (uint64_t)");
            cg_b_str(tv);
            cg_b_s(" * ");
            cg_b_i64(esz);
            cg_b_s(");\n");
        }
        cg_b_ind();
        cg_b_s("*(k_u32 *)");
        cg_b_str(top);
        cg_b_s(" = (uint32_t)");
        cg_b_str(tv);
        cg_b_s(";\n");
        cg_b_ind();
        cg_b_s("*(k_u32 *)(");
        cg_b_str(top);
        cg_b_s(" + 4) = 0;\n");
        let off = cg_str_begin();
        cg_str_push_s("8 + (uint64_t)");
        cg_str_push_str(tv);
        cg_str_push_s(" * ");
        cg_str_push_i64(esz);
        cg_bump(stk, cg_str_end(off));
        return;
    }
    let count = cg_lit_count(al_nid);
    cg_emit_array_count(stk, et, lenlv, cg_str_i64(count), false);
    if (n.flags & NF_FLAG0) != 0 {
        let fmark = g_cg_b_u32_3.len;
        cg_freeze_fill(n.a, elem);
        if cg_is_varint_t(elem) {
            let i64t = g_tc_prim_ints[IS_I64 as i64];
            let fv = cg_snapshot(i64t, cg_gen_xd(n.a, i64t));
            let iv = cg_t();
            cg_b_ind();
            cg_b_s("for (int64_t ");
            cg_b_str(iv);
            cg_b_s(" = 0; ");
            cg_b_str(iv);
            cg_b_s(" < ");
            cg_b_i64(count);
            cg_b_s("; ");
            cg_b_str(iv);
            cg_b_s("++) {\n");
            g_cg_ind += 1;
            cg_emit_varint_store(stk, fv);
            g_cg_ind -= 1;
            cg_l1("}");
        } else if cg_is_bytes_t(elem) || cg_has_rel_ref(elem) {
            let iv = cg_t();
            cg_b_ind();
            cg_b_s("for (int64_t ");
            cg_b_str(iv);
            cg_b_s(" = 0; ");
            cg_b_str(iv);
            cg_b_s(" < ");
            cg_b_i64(count);
            cg_b_s("; ");
            cg_b_str(iv);
            cg_b_s("++) {\n");
            g_cg_ind += 1;
            cg_push_sc(CG_SC_PLAIN);
            cg_gen_construct(n.a, stk, elem, CgStr {});
            cg_pop_sc();
            g_cg_ind -= 1;
            cg_l1("}");
        } else {
            let fv = cg_gen_xd(n.a, elem);
            let iv = cg_t();
            cg_b_ind();
            cg_b_s("for (int64_t ");
            cg_b_str(iv);
            cg_b_s(" = 0; ");
            cg_b_str(iv);
            cg_b_s(" < ");
            cg_b_i64(count);
            cg_b_s("; ");
            cg_b_str(iv);
            cg_b_s("++) {\n");
            g_cg_ind += 1;
            cg_emit_val_store(stk, elem, fv);
            g_cg_ind -= 1;
            cg_l1("}");
        }
        cg_unfreeze_fill(fmark);
        return;
    }
    var i: u32 = 0;
    while i < n.b {
        cg_gen_construct(g_ast_node_ids[(n.a + i) as i64], stk, elem, CgStr {});
        i += 1;
    }
}

recursive fn cg_gen_frame_obj_lit(sl_nid: u32, si: u32, stk: CgStr, obj: CgStr,
                                  has_sp: bool, sploc: CgLoc) {
    let n = g_ast_nodes[sl_nid as i64];
    let inst = g_tc_sinsts[si as i64];
    let st = g_ast_structs[inst.st_id as i64];
    var i: u32 = 0;
    while i < st.fields_len {
        let f = g_ast_fields[(st.fields_off + i) as i64];
        if f.is_pad { i += 1; continue; }
        let init = cg_structlit_init_for(sl_nid, st.fields_off, st.fields_len, i);
        let ft = g_tc_type_ids[(inst.ftypes_off + i) as i64];
        let fnm = cg_sanitize_ast(f.name);
        let flv = cg_cat_str_s_str(obj, ".", fnm);
        if cg_is_resz(ft) {
            if cg_is_frame_obj(ft) {
                cg_gen_construct(init, stk, ft, flv);
            } else {
                let top = cg_top(stk);
                cg_b_ind();
                cg_b_str(flv);
                cg_b_s(".base = ");
                cg_b_str(top);
                cg_b_s(";\n");
                cg_b_ind();
                cg_b_str(flv);
                cg_b_s(".len = 0;\n");
                cg_gen_construct(init, stk, ft, cg_cat_sc(flv, ".len"));
            }
            i += 1;
            continue;
        }
        if init == NO_ID && has_sp {
            cg_b_ind();
            cg_b_str(flv);
            cg_b_s(" = ");
            cg_b_str(sploc.s);
            cg_b_c('.');
            cg_b_str(fnm);
            cg_b_s(";\n");
            i += 1;
            continue;
        }
        if init == NO_ID || g_ast_nodes[init as i64].kind == NK_NULLLIT {
            cg_b_ind();
            cg_b_s("K_MEMZERO(&");
            cg_b_str(flv);
            cg_b_s(", sizeof(");
            cg_b_str(flv);
            cg_b_s("));\n");
            i += 1;
            continue;
        }
        if tc_is_rel_ref(ft) {
            cg_emit_rel_store_at(cg_cat_ss("(uint8_t *)&", flv), ft, cg_gen_x(init),
                                 n.fileidx, n.line, true, cg_rel_value(init));
            i += 1;
            continue;
        }
        cg_gen_any(init, CgDst { k: DK_LVALUE, s: flv, t: ft });
        i += 1;
    }
}

recursive fn cg_gen_field_inits(sl_nid: u32, foff: u32, flen: u32, ftypes_off: u32,
                                stk: CgStr, lenlv: CgStr, selfbase: CgStr,
                                has_sp: bool, sploc: CgLoc) {
    let n = g_ast_nodes[sl_nid as i64];
    var i: u32 = 0;
    while i < flen {
        let f = g_ast_fields[(foff + i) as i64];
        if f.is_pad {
            if f.pad_size > 0 { cg_stk_gap(stk, f.pad_size); }
            i += 1;
            continue;
        }
        let init = cg_structlit_init_for(sl_nid, foff, flen, i);
        let ft = g_tc_type_ids[(ftypes_off + i) as i64];
        if init == NO_ID && has_sp {
            let fl = cg_field_loc_at(sploc, i as i32);
            if cg_is_varint_t(ft) {
                cg_emit_varint_store(stk, cg_load_loc(fl, g_tc_prim_ints[IS_I64 as i64], n.fileidx, n.line));
            } else {
                cg_emit_val_store(stk, ft, cg_load_loc(fl, ft, n.fileidx, n.line));
            }
            i += 1;
            continue;
        }
        if tc_is_rel_ref(ft) {
            if init == NO_ID {
                let ls = g_ast_types[ft as i64].storage;
                let sz = if ls == IS_VARINT { 1 } else { cg_int_size(ls) };
                let szs = cg_str_i64(sz);
                cg_room(stk, szs);
                if ls == IS_VARINT {
                    cg_b_ind();
                    cg_b_s("*");
                    cg_b_str(cg_top(stk));
                    cg_b_s(" = 0;\n");
                } else {
                    cg_b_ind();
                    cg_b_s("K_MEMZERO(");
                    cg_b_str(cg_top(stk));
                    cg_b_s(", ");
                    cg_b_i64(sz);
                    cg_b_s(");\n");
                }
                cg_bump(stk, szs);
                i += 1;
                continue;
            }
            let rv = if g_ast_nodes[init as i64].kind == NK_SELFREF { selfbase } else { cg_gen_x(init) };
            cg_emit_rel_store(stk, ft, rv, n.fileidx, n.line, cg_rel_value(init));
            i += 1;
            continue;
        }
        if init == NO_ID {
            cg_stk_gap(stk, cg_fixed_size(ft));
            i += 1;
            continue;
        }
        if cg_is_resz(ft) && cg_is_frame_obj(ft) {
            cg_gen_fo_as_bytes(init, stk, ft, lenlv);
        } else {
            cg_gen_construct(init, stk, ft, if cg_is_resz(ft) { lenlv } else { CgStr {} });
        }
        i += 1;
    }
}

recursive fn cg_gen_struct_lit(sl_nid: u32, stk: CgStr, lenlv: CgStr) {
    let n = g_ast_nodes[sl_nid as i64];
    let sd = g_ast_slits[n.b as i64];
    let et = tc_get_node_ty(sl_nid);
    var sploc = CgLoc {};
    var has_sp = false;
    if sd.spread != NO_ID {
        sploc = cg_gen_loc(sd.spread);
        if g_ast_types[sploc.t as i64].kind == TY_REF { cg_deref_loc(sploc); }
        if cg_is_frame_obj(et) {
            if !sploc.val { sploc = cg_fo_view(sploc); }
            let bp = cg_t();
            cg_b_ind();
            cg_b_s("const ");
            cg_b_str(cg_ct0(et));
            cg_b_s(" *");
            cg_b_str(bp);
            cg_b_s(" = &(");
            cg_b_str(sploc.s);
            cg_b_s(");\n");
            sploc.s = cg_deref_expr(bp);
        } else if sploc.val {
            let bp = cg_t();
            cg_b_ind();
            cg_b_s("const ");
            cg_b_str(cg_ct0(et));
            cg_b_s(" *");
            cg_b_str(bp);
            cg_b_s(" = &(");
            cg_b_str(sploc.s);
            cg_b_s(");\n");
            sploc.s = cg_deref_expr(bp);
        } else {
            cg_pin_loc(sploc);
        }
        has_sp = true;
    }
    var selfbase = CgStr {};
    if cg_has_self_init(sl_nid) {
        selfbase = cg_t();
        let top = cg_top(stk);
        cg_b_ind();
        cg_b_s("uint8_t *");
        cg_b_str(selfbase);
        cg_b_s(" = ");
        cg_b_str(top);
        cg_b_s(";\n");
    }
    let t = g_ast_types[et as i64];
    if t.kind == TY_ENUM {
        let ei = cg_ei_of(et);
        let ein = g_tc_einsts[ei as i64];
        let vi = g_tc_naux[sl_nid as i64];
        cg_emit_val_store_tag(stk, cg_tag_store(ein.en_id), cg_tag_const(ei, vi));
        if lenlv.len > 0 && cg_is_fix(cg_variant_type(et, vi)) {
            cg_b_ind();
            cg_b_str(lenlv);
            cg_b_s(" = 0;\n");
        }
        let vr = g_tc_vruns[(ein.vft_off + vi) as i64];
        cg_gen_field_inits(sl_nid, vr.fields_off, vr.fields_len, vr.ftypes_off,
                           stk, lenlv, selfbase, false, CgLoc {});
        return;
    }
    if t.kind == TY_VARIANT {
        let ei = cg_ei_var(et);
        let vi = t.variant_idx;
        let vr = g_tc_vruns[(g_tc_einsts[ei as i64].vft_off + vi) as i64];
        cg_gen_field_inits(sl_nid, vr.fields_off, vr.fields_len, vr.ftypes_off,
                           stk, lenlv, selfbase, false, CgLoc {});
        return;
    }
    let si = cg_si(et);
    if cg_is_frame_obj(et) {
        if selfbase.len > 0 {
            cg_fail(n.fileidx, n.line, "self references in a frame object are unsupported");
            return;
        }
        cg_gen_frame_obj_lit(sl_nid, si, stk, lenlv, has_sp, sploc);
        return;
    }
    let inst = g_tc_sinsts[si as i64];
    let st = g_ast_structs[inst.st_id as i64];
    cg_gen_field_inits(sl_nid, st.fields_off, st.fields_len, inst.ftypes_off,
                       stk, lenlv, selfbase, has_sp, sploc);
}

// ============================================================================
// Part 3: Text Formatting & Rendering (`src/codegen_render.h`)
// ============================================================================

recursive fn cg_ref_arg(lv: CgLoc, sub: u32, fileidx: i32, line: u32) -> CgStr {
    if cg_is_resz(sub) {
        if lv.hdr.len == 0 || lv.stk.len == 0 {
            cg_fail(fileidx, line, "a format overload by reference needs a resizable with its own header");
            return CgStr {};
        }
        let rr = cg_t();
        cg_b_ind();
        cg_b_s("k_rref ");
        cg_b_str(rr);
        cg_b_s(" = { (k_rhdr *)&");
        cg_b_str(lv.hdr);
        cg_b_s(", ");
        cg_b_str(lv.stk);
        cg_b_s(" };\n");
        return rr;
    }
    if cg_is_bytes_t(sub) {
        return if lv.val { cg_cat_ss("(uint8_t *)&", lv.s) } else { lv.s };
    }
    if cg_is_varint_t(lv.t) {
        let x = cg_t();
        let ct = cg_ct0(sub);
        let val = cg_load_loc(lv, sub, fileidx, line);
        cg_b_ind();
        cg_b_str(ct);
        cg_b_c(' ');
        cg_b_str(x);
        cg_b_s(" = ");
        cg_b_str(val);
        cg_b_s(";\n");
        return cg_cat_ss("&", x);
    }
    if lv.val { return cg_cat_ss("&", lv.s); }
    return cg_cast_ptr_expr(cg_ct0(sub), lv.s);
}

fn cg_pref_arg(lv: CgLoc, fileidx: i32, line: u32) -> CgStr {
    if lv.hdr.len == 0 || lv.stk.len == 0 || lv.fl.len == 0 || lv.flstk.len == 0 {
        cg_fail(fileidx, line, "internal: a pool reference to storage that is no pool");
        return CgStr {};
    }
    let p = cg_t();
    cg_b_ind();
    cg_b_s("k_pref ");
    cg_b_str(p);
    cg_b_s(" = { &");
    cg_b_str(lv.hdr);
    cg_b_s(", ");
    cg_b_str(lv.stk);
    cg_b_s(", &");
    cg_b_str(lv.fl);
    cg_b_s(", ");
    cg_b_str(lv.flstk);
    cg_b_s(" };\n");
    return p;
}

recursive fn cg_emit_user_format(out: CgLoc&, lv: CgLoc, sp: u32, fileidx: i32, line: u32) {
    cg_push_sc(CG_SC_PLAIN);
    let outpool = cg_is_pool_param(sp, 0);
    let pool = cg_is_pool_param(sp, 1);
    var r = CgStr {};
    if outpool {
        r = cg_pref_arg(out, fileidx, line);
    } else {
        r = cg_t();
        cg_b_ind();
        cg_b_s("k_rref ");
        cg_b_str(r);
        cg_b_s(" = { (k_rhdr *)&");
        cg_b_str(out.hdr);
        cg_b_s(", ");
        cg_b_str(out.stk);
        cg_b_s(" };\n");
    }
    let spec = g_tc_specs[sp as i64];
    let pt0 = g_tc_type_ids[spec.argtypes_off as i64];
    let pt = g_tc_type_ids[(spec.argtypes_off + 1) as i64];
    var arg = if pool { cg_pref_arg(lv, fileidx, line) }
              else if g_ast_types[pt as i64].kind == TY_REF { cg_ref_arg(lv, g_ast_types[pt as i64].sub, fileidx, line) }
              else { cg_load_loc(lv, pt, fileidx, line) };
    if cg_ptr_abi(pt) { arg = cg_cat_ss("&", cg_snapshot(pt, arg)); }
    cg_mark_flush_all();
    let ki = g_cg_sinfo[sp as i64];
    if ki.needssp {
        cg_no_stack_across_cycle_call(sp, fileidx, line);
        cg_note_stack_call(sp, fileidx, line);
    }
    let ab = g_cg_b_str2.len;
    cg_push_arg(g_cg_b_str2, pt0, outpool, r);
    if cg_ptr_abi(pt) { g_cg_b_str2.push(arg); }
    else { cg_push_arg(g_cg_b_str2, pt, pool, arg); }
    if ki.needssp { g_cg_b_str2.push(cg_sp_top()); }
    if ki.located { g_cg_b_str2.push(cg_caller_loc(fileidx, line)); }
    cg_b_ind();
    cg_b_str(ki.cname);
    cg_b_c('(');
    var i = ab;
    while i < g_cg_b_str2.len {
        if i > ab { cg_b_s(", "); }
        cg_b_str(g_cg_b_str2[i]);
        i += 1;
    }
    g_cg_b_str2.pop_n(g_cg_b_str2.len - ab);
    cg_b_s(");\n");
    cg_mark_reload_all();
    cg_pop_sc();
}

fn cg_render_fn(tid: u32, fileidx: i32, line: u32) -> CgStr {
    let m = cg_mangle(tid);
    let ok, existing = cg_strmap_get(g_cg_renderfns_tbl[..], m);
    if ok { return existing; }
    let name = cg_unique(cg_cat_ss("k_render_", m));
    let _ = cg_strmap_put(g_cg_renderfns_tbl, g_cg_renderfns_cnt, m, name);
    let vt = if cg_is_resz(tid) { cg_str_add("k_rref") }
             else if cg_is_bytes_t(tid) { cg_str_add("uint8_t *") }
             else { cg_cat_sc(cg_ct0(tid), " *") };
    let off = cg_str_begin();
    cg_str_push_s("static void ");
    cg_str_push_str(name);
    cg_str_push_s("(k_rref k_out, ");
    cg_str_push_str(vt);
    cg_str_push_s(" k_v)");
    let sig = cg_str_end(off);
    cg_out_str(g_cg_protos, sig);
    cg_out_s(g_cg_protos, ";\n");
    g_cg_renderqueue.push(CgRenderFnReq { t: tid, fileidx: fileidx, line: line, sig: sig });
    return name;
}

recursive fn cg_emit_render_call(out: CgLoc&, lv: CgLoc, tid: u32, fileidx: i32, line: u32) {
    let fnm = cg_render_fn(tid, fileidx, line);
    cg_mark_flush_all();
    let r = cg_t();
    cg_b_ind();
    cg_b_s("k_rref ");
    cg_b_str(r);
    cg_b_s(" = { (k_rhdr *)&");
    cg_b_str(out.hdr);
    cg_b_s(", ");
    cg_b_str(out.stk);
    cg_b_s(" };\n");
    let arg = cg_ref_arg(lv, tid, fileidx, line);
    cg_b_ind();
    cg_b_str(fnm);
    cg_b_c('(');
    cg_b_str(r);
    cg_b_s(", ");
    cg_b_str(arg);
    cg_b_s(");\n");
    cg_mark_reload_all();
}

recursive fn cg_render_variant(out: CgLoc&, lv: CgLoc, tid: u32, call_nid: u32,
                               fmt_off: u32, fmt_len: u32, fileidx: i32, line: u32) {
    let ei = cg_ei_var(tid);
    let ein = g_tc_einsts[ei as i64];
    let en = g_ast_enums[ein.en_id as i64];
    let vi = g_ast_types[tid as i64].variant_idx;
    let vd = g_ast_variants[(en.vars_off + vi) as i64];
    let vr = g_tc_vruns[(ein.vft_off + vi) as i64];
    if vd.fields_len == 0 {
        let m = cg_nest_mark();
        cg_nest_s(ast_str(en.name));
        cg_nest_c('.');
        cg_nest_s(ast_str(vd.name));
        let txt = cg_nest_to_str(m);
        cg_render_lit(out, cg_str(txt));
        return;
    }
    let m = cg_nest_mark();
    cg_nest_s(ast_str(vd.name));
    cg_nest_s(" { ");
    let hdr_s = cg_nest_to_str(m);
    cg_render_lit(out, cg_str(hdr_s));
    var first = true;
    var i: u32 = 0;
    while i < vr.fields_len {
        if g_ast_fields[(vr.fields_off + i) as i64].is_pad { i += 1; continue; }
        if !first { cg_render_lit(out, ", "); }
        first = false;
        cg_render_loc(out, cg_field_loc_at(lv, i as i32), g_tc_type_ids[(vr.ftypes_off + i) as i64],
                      true, call_nid, fmt_off, fmt_len, fileidx, line);
        i += 1;
    }
    cg_render_lit(out, " }");
}

recursive fn cg_render_loc(out: CgLoc&, lv_in: CgLoc, tid: u32, nested: bool,
                           call_nid: u32, fmt_off: u32, fmt_len: u32, fileidx: i32, line: u32) {
    var lv = lv_in;
    var rtid = tid;
    var t = g_ast_types[rtid as i64];
    if !nested && t.kind == TY_REF && t.sub != NO_ID &&
       g_ast_types[t.sub as i64].kind == TY_INT && g_ast_types[t.sub as i64].storage == IS_VARINT {
        if g_ast_types[lv.t as i64].kind == TY_REF { cg_deref_loc(lv); }
        rtid = g_tc_prim_ints[IS_I64 as i64];
        t = g_ast_types[rtid as i64];
    }
    if g_ast_types[lv.t as i64].kind == TY_REF && t.kind != TY_REF { cg_deref_loc(lv); }
    let fsp = cg_fmt_spec_for_range(call_nid, fmt_off, fmt_len, rtid);
    if fsp != NO_ID {
        cg_emit_user_format(out, lv, fsp, fileidx, line);
        return;
    }
    let nominal = t.kind == TY_STRUCT || t.kind == TY_VARIANT || t.kind == TY_ENUM;
    if nominal && (!cg_is_resz(tid) || (lv.hdr.len > 0 && lv.stk.len > 0)) {
        var ri: i64 = 0;
        while ri < g_cg_rendering.len {
            if cg_teq(g_cg_rendering[ri], tid) {
                cg_emit_render_call(out, lv, tid, fileidx, line);
                return;
            }
            ri += 1;
        }
    }
    if nominal { g_cg_rendering.push(tid); }
    defer { if nominal { g_cg_rendering.pop(); } }

    if lv.viaref && fmt_len > 0 && nominal { cg_pin_loc(lv); }
    let k = t.kind;
    if k == TY_INT {
        let vt = if t.storage == IS_VARINT { g_tc_prim_ints[IS_I64 as i64] } else { tid };
        let x = cg_load_loc(lv, vt, fileidx, line);
        let top = cg_top(out.stk);
        let off = cg_str_begin();
        if g_ast_types[vt as i64].storage == IS_U64 {
            cg_str_push_s("k_fmt_u64(");
            cg_str_push_str(top);
            cg_str_push_s(", ");
            cg_str_push_str(x);
            cg_str_push_c(')');
        } else {
            cg_str_push_s("k_fmt_i64(");
            cg_str_push_str(top);
            cg_str_push_s(", (int64_t)(");
            cg_str_push_str(x);
            cg_str_push_s("))");
        }
        cg_render_n(out, cg_str_end(off));
        return;
    }
    if k == TY_FLT {
        let x = cg_load_loc(lv, tid, fileidx, line);
        let top = cg_top(out.stk);
        let off = cg_str_begin();
        if cg_is_f32(tid) {
            cg_str_push_s("k_fmt_f32(");
            cg_str_push_str(top);
            cg_str_push_s(", ");
            cg_str_push_str(x);
            cg_str_push_c(')');
        } else {
            cg_str_push_s("k_fmt_f64(");
            cg_str_push_str(top);
            cg_str_push_s(", (double)(");
            cg_str_push_str(x);
            cg_str_push_s("))");
        }
        cg_render_n(out, cg_str_end(off));
        return;
    }
    if k == TY_BOOL {
        let x = cg_load_loc(lv, tid, fileidx, line);
        let top = cg_top(out.stk);
        let off = cg_str_begin();
        cg_str_push_s("k_fmt_bool(");
        cg_str_push_str(top);
        cg_str_push_s(", ");
        cg_str_push_str(x);
        cg_str_push_c(')');
        cg_render_n(out, cg_str_end(off));
        return;
    }
    if k == TY_REF {
        if g_ast_types[lv.t as i64].kind != TY_REF {
            if (t.flags & TYF_OPTIONAL) == 0 {
                cg_render_loc(out, lv, t.sub, nested, call_nid, fmt_off, fmt_len, fileidx, line);
                return;
            }
            cg_fail(fileidx, line, "internal: reference render of a value");
            return;
        }
        let x = cg_load_loc(lv, lv.t, fileidx, line);
        if (t.flags & TYF_OPTIONAL) != 0 {
            cg_b_ind();
            cg_b_s("if (");
            if cg_is_resz(t.sub) {
                cg_b_c('(');
                cg_b_str(x);
                cg_b_s(").hdr == 0");
            } else {
                cg_b_c('(');
                cg_b_str(x);
                cg_b_s(") == NULL");
            }
            cg_b_s(") {\n");
            g_cg_ind += 1;
            cg_render_lit(out, "null");
            g_cg_ind -= 1;
            cg_l1("} else {");
            g_cg_ind += 1;
            var pl = lv;
            cg_deref_loc(pl);
            cg_render_loc(out, pl, t.sub, nested, call_nid, fmt_off, fmt_len, fileidx, line);
            g_cg_ind -= 1;
            cg_l1("}");
            return;
        }
        cg_deref_loc(lv);
        cg_render_loc(out, lv, t.sub, nested, call_nid, fmt_off, fmt_len, fileidx, line);
        return;
    }
    if k == TY_ARRAY || k == TY_SLICE {
        let elem = t.sub;
        let v = cg_array_view(lv, false);
        if cg_is_u8(elem) {
            if nested {
                cg_array_room(out.stk, v.len, 2, 2);
                let top = cg_top(out.stk);
                let off = cg_str_begin();
                cg_str_push_s("k_fmt_quoted(");
                cg_str_push_str(top);
                cg_str_push_s(", (const uint8_t *)(");
                cg_str_push_str(v.elems);
                cg_str_push_s("), ");
                cg_str_push_str(v.len);
                cg_str_push_c(')');
                cg_render_n(out, cg_str_end(off));
            } else {
                let n = cg_t();
                cg_b_ind();
                cg_b_s("int64_t ");
                cg_b_str(n);
                cg_b_s(" = ");
                cg_b_str(v.len);
                cg_b_s(";\n");
                cg_room(out.stk, n);
                let top = cg_top(out.stk);
                cg_b_ind();
                cg_b_s(cg_copy_fn());
                cg_b_c('(');
                cg_b_str(top);
                cg_b_s(", (const uint8_t *)(");
                cg_b_str(v.elems);
                cg_b_s("), (size_t)");
                cg_b_str(n);
                cg_b_s(");\n");
                cg_bump(out.stk, n);
                cg_b_ind();
                cg_b_str(out.lenlv);
                cg_b_s(" += ");
                cg_b_str(n);
                cg_b_s(";\n");
            }
            return;
        }
        cg_render_lit(out, "[");
        let iv = cg_t();
        let cnt = cg_t();
        cg_b_ind();
        cg_b_s("int64_t ");
        cg_b_str(cnt);
        cg_b_s(" = ");
        cg_b_str(v.len);
        cg_b_s(";\n");
        let p = cg_t();
        cg_b_ind();
        if v.typedelems { cg_b_str(cg_ct0(elem)); } else { cg_b_s("uint8_t"); }
        cg_b_s(" *");
        cg_b_str(p);
        cg_b_s(" = ");
        cg_b_str(v.elems);
        cg_b_s(";\n");
        cg_b_ind();
        cg_b_s("for (int64_t ");
        cg_b_str(iv);
        cg_b_s(" = 0; ");
        cg_b_str(iv);
        cg_b_s(" < ");
        cg_b_str(cnt);
        cg_b_s("; ");
        cg_b_str(iv);
        cg_b_s("++) {\n");
        g_cg_ind += 1;
        cg_push_sc(CG_SC_PLAIN);
        cg_b_ind();
        cg_b_s("if (");
        cg_b_str(iv);
        cg_b_s(") {\n");
        g_cg_ind += 1;
        cg_render_lit(out, ", ");
        g_cg_ind -= 1;
        cg_l1("}");
        var el = CgLoc {};
        if v.typedelems {
            let off = cg_str_begin();
            cg_str_push_str(p);
            cg_str_push_c('[');
            cg_str_push_str(iv);
            cg_str_push_c(']');
            el = CgLoc { s: cg_str_end(off), t: elem, val: true, stk: lv.stk };
        } else if cg_is_fix(elem) {
            let off = cg_str_begin();
            cg_str_push_c('(');
            cg_str_push_str(p);
            cg_str_push_s(" + ");
            cg_str_push_str(iv);
            cg_str_push_s(" * ");
            cg_str_push_i64(cg_fixed_size(elem));
            cg_str_push_c(')');
            el = cg_bytes_loc(cg_str_end(off), elem, lv);
        } else {
            el = cg_bytes_loc(p, elem, lv);
        }
        el.viaref = g_ast_types[elem as i64].kind == TY_REF;
        cg_render_loc(out, el, elem, true, call_nid, fmt_off, fmt_len, fileidx, line);
        if !v.typedelems && !cg_is_fix(elem) {
            let sx = cg_size_x(elem, p);
            cg_b_ind();
            cg_b_str(p);
            cg_b_s(" += ");
            cg_b_str(sx);
            cg_b_s(";\n");
        }
        cg_pop_sc();
        g_cg_ind -= 1;
        cg_l1("}");
        cg_render_lit(out, "]");
        return;
    }
    if k == TY_STRUCT {
        let si = cg_si(tid);
        let inst = g_tc_sinsts[si as i64];
        let st = g_ast_structs[inst.st_id as i64];
        if st.callable_arity >= 0 {
            cg_render_lit(out, if st.callable_inline { "<owned callable>" } else { "<borrowed callable>" });
            return;
        }
        if st.task_erased {
            cg_render_lit(out, "<task>");
            return;
        }
        let dnm = cg_type_dump_str(tid);
        cg_render_lit(out, cg_str(cg_cat_sc(dnm, " { ")));
        var first = true;
        var i: u32 = 0;
        while i < st.fields_len {
            if g_ast_fields[(st.fields_off + i) as i64].is_pad { i += 1; continue; }
            if !first { cg_render_lit(out, ", "); }
            first = false;
            cg_render_loc(out, cg_field_loc_at(lv, i as i32), g_tc_type_ids[(inst.ftypes_off + i) as i64],
                          true, call_nid, fmt_off, fmt_len, fileidx, line);
            i += 1;
        }
        cg_render_lit(out, " }");
        return;
    }
    if k == TY_CALLABLE {
        cg_render_lit(out, if (t.flags & TYF_CALLABLE_INLINE) != 0 { "<owned callable>" } else { "<borrowed callable>" });
        return;
    }
    if k == TY_TASK {
        cg_render_lit(out, "<task>");
        return;
    }
    if k == TY_VARIANT {
        cg_render_variant(out, lv, tid, call_nid, fmt_off, fmt_len, fileidx, line);
        return;
    }
    if k == TY_ENUM {
        let ei = cg_ei_of(tid);
        let ein = g_tc_einsts[ei as i64];
        let en = g_ast_enums[ein.en_id as i64];
        let varmode = (t.flags & TYF_VARMODE) != 0;
        let ts = cg_tag_size(ein.en_id);
        var tag = CgStr {};
        if lv.val {
            tag = cg_cat_sc(lv.s, ".tag");
        } else if varmode {
            let off = cg_str_begin();
            cg_str_push_s("*(");
            cg_str_push_s(cg_int_ct(cg_tag_store(ein.en_id), true));
            cg_str_push_s(" *)(");
            cg_str_push_str(lv.s);
            cg_str_push_c(')');
            tag = cg_str_end(off);
        } else {
            let off = cg_str_begin();
            cg_str_push_s("((");
            cg_str_push_str(cg_ct0(tid));
            cg_str_push_s(" *)(");
            cg_str_push_str(lv.s);
            cg_str_push_s("))->tag");
            tag = cg_str_end(off);
        }
        cg_b_ind();
        cg_b_s("switch (");
        cg_b_str(tag);
        cg_b_s(") {\n");
        var vi: u32 = 0;
        while vi < en.vars_len {
            let tc_c = cg_tag_const(ei, vi);
            cg_b_ind();
            cg_b_s("case ");
            cg_b_str(tc_c);
            cg_b_s(": {\n");
            g_cg_ind += 1;
            cg_push_sc(CG_SC_PLAIN);
            let vt = cg_variant_type(tid, vi);
            let vr = g_tc_vruns[(ein.vft_off + vi) as i64];
            var pl = lv;
            pl.t = vt;
            if !cg_empty_layout(vr.fields_off, vr.fields_len) {
                let vnm = cg_sanitize_ast(g_ast_variants[(en.vars_off + vi) as i64].name);
                if lv.val {
                    pl.s = cg_cat_str_s_str(lv.s, ".u.v_", vnm);
                } else if varmode {
                    let off = cg_str_begin();
                    cg_str_push_s("((");
                    cg_str_push_str(lv.s);
                    cg_str_push_s(") + ");
                    cg_str_push_i64(ts);
                    cg_str_push_c(')');
                    pl = cg_bytes_loc(cg_str_end(off), vt, lv);
                } else {
                    let off = cg_str_begin();
                    cg_str_push_s("((uint8_t *)&((");
                    cg_str_push_str(cg_ct0(tid));
                    cg_str_push_s(" *)(");
                    cg_str_push_str(lv.s);
                    cg_str_push_s("))->u.v_");
                    cg_str_push_str(vnm);
                    cg_str_push_c(')');
                    pl = cg_bytes_loc(cg_str_end(off), vt, lv);
                }
                if !varmode && fmt_len > 0 {
                    pl.s = cg_fixed_local(vt, cg_t(), pl.s, false, NO_ID);
                    pl.viaref = false;
                }
            }
            cg_render_variant(out, pl, vt, call_nid, fmt_off, fmt_len, fileidx, line);
            cg_pop_sc();
            cg_l1("break;");
            g_cg_ind -= 1;
            cg_l1("}");
            vi += 1;
        }
        cg_l1("default: break;");
        cg_l1("}");
        return;
    }
    cg_fail(fileidx, line, "cannot render value of this type");
}

recursive fn cg_rendered_loc(arg_nid: u32) -> CgLoc {
    let n = g_ast_nodes[arg_nid as i64];
    var rt = NO_ID;
    if n.kind == NK_CALL && bce_has_cinfo(arg_nid) {
        let ci = g_tc_calls[g_tc_naux[arg_nid as i64] as i64];
        if ci.rettypes_len > 0 { rt = g_tc_type_ids[ci.rettypes_off as i64]; }
    } else if n.kind == NK_INLINEBLOCK && n.b != NO_ID {
        let sp = g_tc_specs[n.b as i64];
        if sp.rets_len == 1 { rt = g_tc_type_ids[sp.rets_off as i64]; }
    }
    if rt == NO_ID || !tc_is_plain_ref(rt) || cg_is_varint_t(g_ast_types[rt as i64].sub) {
        return cg_gen_loc(arg_nid);
    }
    var lv = CgLoc { t: rt, val: true };
    if n.kind == NK_CALL {
        let rb = g_cg_b_str.len;
        cg_emit_call(arg_nid, CgDst {}, g_cg_b_str);
        let ret0 = if g_cg_b_str.len > rb { g_cg_b_str[rb] } else { CgStr {} };
        if g_cg_b_str.len > rb { g_cg_b_str.pop_n(g_cg_b_str.len - rb); }
        lv.s = cg_fixed_local(rt, cg_t(), ret0, false, NO_ID);
    } else {
        lv.s = cg_fixed_local(rt, cg_t(), CgStr {}, false, NO_ID);
        cg_gen_any(arg_nid, CgDst { k: DK_LVALUE, s: lv.s, t: rt });
    }
    return lv;
}

recursive fn cg_render_to_temp(arg_nid: u32, call_nid: u32, fmt_off: u32, fmt_len: u32) -> CgLoc {
    var b = cg_temp_builder();
    let lv = cg_rendered_loc(arg_nid);
    let n = g_ast_nodes[arg_nid as i64];
    cg_render_loc(b, lv, tc_get_node_ty(arg_nid), false, call_nid, fmt_off, fmt_len, n.fileidx, n.line);
    return b;
}

recursive fn cg_fmt_call(arg_nid: u32, dst: CgStr) -> CgStr {
    let tid = tc_get_node_ty(arg_nid);
    let t = g_ast_types[tid as i64];
    let x = cg_gen_x(arg_nid);
    let off = cg_str_begin();
    if t.kind == TY_INT {
        if t.storage == IS_U64 {
            cg_str_push_s("k_fmt_u64(");
            cg_str_push_str(dst);
            cg_str_push_s(", ");
            cg_str_push_str(x);
            cg_str_push_c(')');
        } else {
            cg_str_push_s("k_fmt_i64(");
            cg_str_push_str(dst);
            cg_str_push_s(", (int64_t)(");
            cg_str_push_str(x);
            cg_str_push_s("))");
        }
        return cg_str_end(off);
    }
    if cg_is_f32(tid) {
        cg_str_push_s("k_fmt_f32(");
        cg_str_push_str(dst);
        cg_str_push_s(", ");
        cg_str_push_str(x);
        cg_str_push_c(')');
        return cg_str_end(off);
    }
    if t.kind == TY_FLT {
        cg_str_push_s("k_fmt_f64(");
        cg_str_push_str(dst);
        cg_str_push_s(", (double)(");
        cg_str_push_str(x);
        cg_str_push_s("))");
        return cg_str_end(off);
    }
    cg_str_push_s("k_fmt_bool(");
    cg_str_push_str(dst);
    cg_str_push_s(", ");
    cg_str_push_str(x);
    cg_str_push_c(')');
    return cg_str_end(off);
}

recursive fn cg_emit_format_into(lv: CgLoc, arg_nid: u32, fileidx: i32, line: u32, call_nid: u32) {
    let foff, flen = cg_fmt_arg_range(call_nid, arg_nid);
    let v = cg_array_view(lv, false);
    let limited = g_ast_types[lv.t as i64].akind == AK_LIMITED;
    let tid = tc_get_node_ty(arg_nid);
    let simple = cg_simple_text(call_nid, arg_nid, tid);
    if !simple && !limited {
        var out = lv;
        out.lenlv = v.lenlv;
        if out.hdr.len == 0 {
            cg_fail(fileidx, line, "internal: format destination without a header");
            return;
        }
        cg_render_loc(out, cg_rendered_loc(arg_nid), tid, false, call_nid, foff, flen, fileidx, line);
        return;
    }
    var bytes = g_ast_types[tid as i64].kind == TY_ARRAY || g_ast_types[tid as i64].kind == TY_SLICE;
    let n = cg_t();
    var src = CgStr {};
    if !simple {
        let b = cg_render_to_temp(arg_nid, call_nid, foff, flen);
        cg_b_ind();
        cg_b_s("int64_t ");
        cg_b_str(n);
        cg_b_s(" = ");
        cg_b_str(b.hdr);
        cg_b_s(".len;\n");
        src = cg_cat_sc(b.hdr, ".base");
        bytes = true;
    } else if bytes {
        let se = cg_gen_src_elems(arg_nid);
        cg_b_ind();
        cg_b_s("int64_t ");
        cg_b_str(n);
        cg_b_s(" = ");
        cg_b_str(se.n);
        cg_b_s(";\n");
        src = cg_cat_s_str_s("(const uint8_t *)(", se.elems, ")");
    } else if limited {
        src = cg_t();
        cg_b_ind();
        cg_b_s("uint8_t ");
        cg_b_str(src);
        cg_b_s("[K_FMT_MAX];\n");
        let fc = cg_fmt_call(arg_nid, src);
        cg_b_ind();
        cg_b_s("int64_t ");
        cg_b_str(n);
        cg_b_s(" = ");
        cg_b_str(fc);
        cg_b_s(";\n");
    } else {
        let fc = cg_fmt_call(arg_nid, cg_top(lv.stk));
        cg_room(lv.stk, cg_str_add("K_FMT_MAX"));
        cg_b_ind();
        cg_b_s("int64_t ");
        cg_b_str(n);
        cg_b_s(" = ");
        cg_b_str(fc);
        cg_b_s(";\n");
    }
    if limited || bytes {
        cg_append_bytes(lv, src, n, fileidx, line);
        return;
    }
    cg_bump(lv.stk, n);
    cg_b_ind();
    cg_b_str(v.lenlv);
    cg_b_s(" += ");
    cg_b_str(n);
    cg_b_s(";\n");
}

recursive fn cg_emit_str(call_nid: u32, ab: i64, acnt: i64, d0: CgDst, fileidx: i32, line: u32,
                         out_rets: CgStr[>..<]&) {
    cg_emit_core_types();
    var stk = d0.s;
    var lenlv = d0.lenlv;
    var pref = CgStr {};
    var hdr = CgStr {};
    var ls: i8 = IS_U32;
    if d0.k != DK_STACK {
        let h, s2 = cg_rz_temp(cg_grow_u8());
        hdr = h;
        stk = s2;
        lenlv = cg_cat_sc(hdr, ".len");
    } else if lenlv.len == 0 {
        if d0.t == NO_ID || g_ast_types[d0.t as i64].kind != TY_ARRAY || g_ast_types[d0.t as i64].akind != AK_VAR {
            cg_fail(fileidx, line, "str() needs a resizable or variable-array destination");
            return;
        }
        ls = cg_len_store(d0.t);
        pref = cg_t();
        let top = cg_top(stk);
        cg_b_ind();
        cg_b_s("uint8_t *");
        cg_b_str(pref);
        cg_b_s(" = ");
        cg_b_str(top);
        cg_b_s(";\n");
        cg_bump(stk, cg_str_i64(cg_prefix_bytes(ls)));
    }
    let elems = cg_t();
    cg_b_ind();
    cg_b_s("uint8_t *");
    cg_b_str(elems);
    cg_b_s(" = ");
    cg_b_str(cg_top(stk));
    cg_b_s(";\n");
    let cnt = cg_t();
    cg_b_ind();
    cg_b_s("int64_t ");
    cg_b_str(cnt);
    cg_b_s(" = 0;\n");

    var i: i64 = 0;
    while i < acnt {
        let a = g_cg_b_u32[ab + i];
        let foff, flen = cg_fmt_arg_range(call_nid, a);
        let tid = tc_get_node_ty(a);
        let n = cg_t();
        if !cg_simple_text(call_nid, a, tid) {
            let b = cg_render_to_temp(a, call_nid, foff, flen);
            cg_b_ind();
            cg_b_s("int64_t ");
            cg_b_str(n);
            cg_b_s(" = ");
            cg_b_str(b.hdr);
            cg_b_s(".len;\n");
            cg_room(stk, n);
            cg_b_ind();
            cg_b_s("K_MEMCPY(");
            cg_b_str(cg_top(stk));
            cg_b_s(", ");
            cg_b_str(b.hdr);
            cg_b_s(".base, (size_t)");
            cg_b_str(n);
            cg_b_s(");\n");
        } else if g_ast_types[tid as i64].kind == TY_ARRAY || g_ast_types[tid as i64].kind == TY_SLICE {
            let se = cg_gen_src_elems(a);
            cg_b_ind();
            cg_b_s("int64_t ");
            cg_b_str(n);
            cg_b_s(" = ");
            cg_b_str(se.n);
            cg_b_s(";\n");
            cg_room(stk, n);
            cg_b_ind();
            cg_b_s(cg_copy_fn());
            cg_b_c('(');
            cg_b_str(cg_top(stk));
            cg_b_s(", (const uint8_t *)(");
            cg_b_str(se.elems);
            cg_b_s("), (size_t)");
            cg_b_str(n);
            cg_b_s(");\n");
        } else {
            let fc = cg_fmt_call(a, cg_top(stk));
            cg_room(stk, cg_str_add("K_FMT_MAX"));
            cg_b_ind();
            cg_b_s("int64_t ");
            cg_b_str(n);
            cg_b_s(" = ");
            cg_b_str(fc);
            cg_b_s(";\n");
        }
        cg_bump(stk, n);
        cg_b_ind();
        cg_b_str(cnt);
        cg_b_s(" += ");
        cg_b_str(n);
        cg_b_s(";\n");
        i += 1;
    }
    if pref.len > 0 {
        cg_emit_prefix_patch(pref, ls, stk, cnt, elems);
    } else {
        cg_b_ind();
        cg_b_str(lenlv);
        cg_b_s(" = ");
        cg_b_str(cnt);
        cg_b_s(";\n");
    }
    if hdr.len > 0 { out_rets.push(hdr); }
}

// ============================================================================
// Part 4: Builtins (`src/codegen_builtins.h`)
// ============================================================================

fn cg_elem_addr(v: CgArrView, idx: CgStr) -> CgStr {
    if v.typedelems {
        return cg_cat_str_s_str(v.elems, " + ", idx);
    }
    let off = cg_str_begin();
    cg_str_push_c('(');
    cg_str_push_str(v.elems);
    cg_str_push_s(") + ");
    cg_str_push_str(idx);
    cg_str_push_s(" * ");
    cg_str_push_i64(cg_fixed_size(v.elem));
    return cg_str_end(off);
}

fn cg_limited_cap(lv: CgLoc) -> CgStr {
    if lv.val { return cg_str_i64(cg_arr_size(lv.t)); }
    return cg_cat_s_str_s("(int64_t)*(k_u32 *)(", lv.s, ")");
}

fn cg_len_cast(lv: CgLoc) -> const u8[:] {
    let ak = g_ast_types[lv.t as i64].akind;
    if ak == AK_LIMITED { return if lv.val { cg_int_ct(cg_len_store(lv.t), true) } else { "uint32_t" }; }
    if ak == AK_VAR { return cg_int_ct(cg_len_store(lv.t), true); }
    return "int64_t";
}

fn cg_queue_for(tid: u32) -> CgStr {
    g_cg_usesthreads = true;
    let m = cg_mangle(tid);
    let ok, existing = cg_strmap_get(g_cg_queues_tbl[..], m);
    if ok { return existing; }
    let name = cg_unique(cg_cat_ss("k_q_", m));
    cg_out_s(g_cg_data, "static k_queue ");
    cg_out_str(g_cg_data, name);
    cg_out_s(g_cg_data, " = K_QUEUE_INIT;\n");
    let _ = cg_strmap_put(g_cg_queues_tbl, g_cg_queues_cnt, m, name);
    return name;
}

recursive fn cg_recv_loc(nid: u32) -> CgLoc {
    var lv = cg_gen_loc(nid);
    if g_ast_types[lv.t as i64].kind == TY_REF {
        var orig = lv;
        cg_deref_loc(orig);
        if lv.viaref && lv.val && g_ast_types[lv.t as i64].storage < 0 && !lv.ispref &&
           (orig.stk.len == 0 || !cg_cacheable_stk(orig.stk)) {
            lv.s = cg_snapshot(lv.t, lv.s);
            cg_deref_loc(lv);
        } else {
            lv = orig;
        }
        return lv;
    }
    if !lv.viaref || (lv.stk.len > 0 && cg_cacheable_stk(lv.stk)) { return lv; }
    cg_pin_loc(lv);
    return lv;
}

fn cg_push_u64_le(out: u8[>..<]&, v: u64, sz: i64) {
    var i: i64 = 0;
    while i < sz {
        out.push(((v >> ((8 * i) as u64)) & 255) as u8);
        i += 1;
    }
}

recursive fn cg_literal_bytes(nid: u32, tid: u32, out: u8[>..<]&) -> bool {
    if nid == NO_ID || tid == NO_ID || !cg_is_fix(tid) { return false; }
    let n = g_ast_nodes[nid as i64];
    let t = g_ast_types[tid as i64];
    if n.kind == NK_NULLLIT {
        if t.kind != TY_REF || (t.flags & TYF_OPTIONAL) == 0 { return false; }
        cg_push_u64_le(out, 0, cg_fixed_size(tid));
        return true;
    }
    let nt = tc_get_node_ty(nid);
    if nt != NO_ID && !cg_teq(nt, tid) { return false; }
    if t.kind == TY_INT {
        if n.kind != NK_INTLIT || t.storage == IS_VARINT { return false; }
        cg_push_u64_le(out, g_ast_i64s[n.a as i64] as u64, cg_int_size(t.storage));
        return true;
    }
    if t.kind == TY_BOOL {
        if n.kind != NK_BOOLLIT { return false; }
        out.push(if (n.flags & NF_FLAG0) != 0 { 1 } else { 0 });
        return true;
    }
    if t.kind == TY_FLT {
        if n.kind != NK_FLTLIT { return false; }
        let fv = g_ast_f64s[n.a as i64];
        if t.storage == FS_F32 {
            let arr = [fv as f32];
            let bs = bytes_of(arr);
            var i: i64 = 0;
            while i < bs.len { out.push(bs[i]); i += 1; }
        } else {
            let arr = [fv];
            let bs = bytes_of(arr);
            var i: i64 = 0;
            while i < bs.len { out.push(bs[i]); i += 1; }
        }
        return true;
    }
    if t.kind == TY_STRUCT {
        if n.kind != NK_STRUCTLIT { return false; }
        let si = cg_si(tid);
        if g_tc_nsym[nid as i64] != si { return false; }
        let inst = g_tc_sinsts[si as i64];
        let st = g_ast_structs[inst.st_id as i64];
        var fi: u32 = 0;
        while fi < st.fields_len {
            if g_ast_fields[(st.fields_off + fi) as i64].is_pad { fi += 1; continue; }
            let init = cg_structlit_init_for(nid, st.fields_off, st.fields_len, fi);
            let ft = g_tc_type_ids[(inst.ftypes_off + fi) as i64];
            if init == NO_ID {
                let ftt = g_ast_types[ft as i64];
                if ftt.kind != TY_REF || (ftt.flags & TYF_OPTIONAL) == 0 { return false; }
                cg_push_u64_le(out, 0, cg_fixed_size(ft));
            } else if !cg_literal_bytes(init, ft, out) {
                return false;
            }
            fi += 1;
        }
        return true;
    }
    if t.kind == TY_ARRAY {
        if n.kind != NK_ARRAYLIT || t.akind != AK_FIXED { return false; }
        let k = cg_arr_size(tid);
        if (n.flags & NF_FLAG0) != 0 {
            var e: i64 = 0;
            while e < k {
                if !cg_literal_bytes(n.a, t.sub, out) { return false; }
                e += 1;
            }
            return true;
        }
        if (n.flags & NF_FLAG1) != 0 || n.b != k { return false; }
        var i: u32 = 0;
        while i < n.b {
            if !cg_literal_bytes(g_ast_node_ids[(n.a + i) as i64], t.sub, out) { return false; }
            i += 1;
        }
        return true;
    }
    return false;
}

fn cg_uniform_fill_byte(nid: u32, tid: u32) -> bool, i64 {
    let base = g_cg_b_u8.len;
    let ok = cg_literal_bytes(nid, tid, g_cg_b_u8);
    let cnt = g_cg_b_u8.len - base;
    if !ok || cnt == 0 {
        if cnt > 0 { g_cg_b_u8.pop_n(cnt); }
        return false, 0;
    }
    let b0 = g_cg_b_u8[base];
    var i: i64 = 1;
    while i < cnt {
        if g_cg_b_u8[base + i] != b0 {
            g_cg_b_u8.pop_n(cnt);
            return false, 0;
        }
        i += 1;
    }
    g_cg_b_u8.pop_n(cnt);
    return true, b0;
}

recursive fn cg_elem_value(nid: u32, elem: u32) -> CgStr {
    if tc_is_rel_ref(elem) {
        let ev = cg_t();
        let x = cg_gen_x(nid);
        cg_b_ind();
        cg_b_s("uint8_t *");
        cg_b_str(ev);
        cg_b_s(" = (uint8_t *)(");
        cg_b_str(x);
        cg_b_s(");\n");
        return ev;
    }
    if cg_is_bytes_t(elem) || cg_has_rel_ref(elem) { return CgStr {}; }
    let x = cg_gen_xd(nid, elem);
    if g_ast_nodes[nid as i64].kind == NK_IDENT && cg_is_c_name_str(x) { return x; }
    return cg_snapshot(elem, x);
}

recursive fn cg_store_elem_at(nid: u32, elem: u32, e: CgStr, ev: CgStr, fileidx: i32, line: u32) {
    if tc_is_rel_ref(elem) {
        cg_emit_rel_store_at(cg_cat_ss("(uint8_t *)", e), elem, ev, fileidx, line, true, cg_rel_value(nid));
    } else if ev.len == 0 {
        cg_gen_any(nid, CgDst { k: DK_LVALUE, s: cg_deref_expr(e), t: elem });
    } else {
        cg_store_whole(e, elem, ev);
    }
}

recursive fn cg_new_elem_result(e: CgStr, elem: u32, lv: CgLoc, fileidx: i32, line: u32) -> CgStr {
    let t = g_ast_types[elem as i64];
    if t.kind != TY_REF { return e; }
    if t.storage >= 0 { return cg_load_loc(cg_bytes_loc(e, elem, lv), elem, fileidx, line); }
    return cg_snapshot(elem, cg_cat_ss("*", e));
}

recursive fn cg_emit_push(ab: i64, fileidx: i32, line: u32) -> CgStr {
    let a0 = g_cg_b_u32[ab];
    let a1 = g_cg_b_u32[ab + 1];
    let lv = cg_recv_loc(a0);
    let v = cg_array_view(lv, false);
    let elem = v.elem;
    let ak = g_ast_types[lv.t as i64].akind;
    let ev = cg_elem_value(a1, elem);
    var ref_s = CgStr {};
    if ak == AK_LIMITED {
        let nl = cg_t();
        cg_b_ind();
        cg_b_s("int64_t ");
        cg_b_str(nl);
        cg_b_s(" = ");
        cg_b_str(v.len);
        cg_b_s(";\n");
        cg_b_ind();
        cg_b_s("if (");
        cg_b_str(nl);
        cg_b_s(" >= ");
        cg_b_str(cg_limited_cap(lv));
        cg_b_s(") k_abort(K_E_CAPACITY, ");
        cg_b_str(cg_loc_args(fileidx, line));
        cg_b_s(");\n");
        let e = cg_t();
        let ct = cg_ct0(elem);
        cg_b_ind();
        cg_b_str(ct);
        cg_b_s(" *");
        cg_b_str(e);
        cg_b_s(" = (");
        cg_b_str(ct);
        cg_b_s(" *)(");
        cg_b_str(cg_elem_addr(v, nl));
        cg_b_s(");\n");
        if cg_task_holder_write(elem) {
            cg_check_task_holder_write(e, cg_str_i64(cg_fixed_size(elem)), fileidx, line);
        }
        cg_store_elem_at(a1, elem, e, ev, fileidx, line);
        cg_b_ind();
        cg_b_str(v.lenlv);
        cg_b_s(" = (");
        cg_b_s(cg_len_cast(lv));
        cg_b_s(")(");
        cg_b_str(nl);
        cg_b_s(" + 1);\n");
        ref_s = e;
    } else {
        cg_note_len(lv.stk, v.lenlv, lv.lenroot);
        if ev.len > 0 && !tc_is_rel_ref(elem) {
            cg_emit_val_store(lv.stk, elem, ev);
            cg_b_ind();
            cg_b_str(v.lenlv);
            cg_b_s("++;\n");
            let top = cg_top(lv.stk);
            let off = cg_str_begin();
            cg_str_push_s("((");
            cg_str_push_str(cg_ct0(elem));
            cg_str_push_s(" *)(");
            cg_str_push_str(top);
            cg_str_push_s(" - ");
            cg_str_push_i64(cg_fixed_size(elem));
            cg_str_push_s("))");
            return cg_new_elem_result(cg_str_end(off), elem, lv, fileidx, line);
        }
        let e = cg_t();
        let top = cg_top(lv.stk);
        cg_b_ind();
        if cg_is_bytes_t(elem) {
            cg_b_s("uint8_t *");
            cg_b_str(e);
            cg_b_s(" = ");
            cg_b_str(top);
            cg_b_s(";\n");
        } else {
            let ct = cg_ct0(elem);
            cg_b_str(ct);
            cg_b_s(" *");
            cg_b_str(e);
            cg_b_s(" = (");
            cg_b_str(ct);
            cg_b_s(" *)");
            cg_b_str(top);
            cg_b_s(";\n");
        }
        if tc_is_rel_ref(elem) {
            cg_emit_rel_store(lv.stk, elem, ev, fileidx, line, cg_rel_value(a1));
        } else if ev.len == 0 {
            cg_gen_construct(a1, lv.stk, elem, CgStr {});
        } else {
            cg_emit_val_store(lv.stk, elem, ev);
        }
        cg_b_ind();
        cg_b_str(v.lenlv);
        cg_b_s("++;\n");
        ref_s = e;
    }
    return cg_new_elem_result(ref_s, elem, lv, fileidx, line);
}

recursive fn cg_emit_append(ab: i64, fileidx: i32, line: u32) {
    let lv = cg_recv_loc(g_cg_b_u32[ab]);
    let v = cg_array_view(lv, false);
    let elem = v.elem;
    let ak = g_ast_types[lv.t as i64].akind;
    var src = g_cg_b_u32[ab + 1];
    if g_ast_nodes[src as i64].kind == NK_CALL && g_tc_nbi[src as i64] == B_COPY {
        src = cg_call_first_arg(src);
    }
    let st = tc_get_node_ty(src);
    let asrun = cg_is_resz(st) || (g_ast_types[st as i64].kind == TY_ARRAY && g_ast_types[st as i64].akind == AK_VAR);
    let fresh = g_ast_nodes[src as i64].kind == NK_CALL || cg_is_ctl(src);
    if ak != AK_LIMITED { cg_note_len(lv.stk, v.lenlv, lv.lenroot); }
    if fresh && asrun && ak != AK_LIMITED {
        let nn = cg_t();
        cg_b_ind();
        cg_b_s("int64_t ");
        cg_b_str(nn);
        cg_b_s(" = 0;\n");
        cg_gen_any(src, CgDst { k: DK_STACK, s: lv.stk, t: st, lenlv: nn });
        cg_b_ind();
        cg_b_str(v.lenlv);
        cg_b_s(" += ");
        cg_b_str(nn);
        cg_b_s(";\n");
        return;
    }
    if fresh && g_ast_types[st as i64].kind == TY_ARRAY && g_ast_types[st as i64].akind == AK_LIMITED &&
       cg_arr_size(st) < 0 && ak != AK_LIMITED {
        let base = cg_t();
        let nn = cg_t();
        let bytes = cg_t();
        cg_b_ind();
        cg_b_s("uint8_t *");
        cg_b_str(base);
        cg_b_s(" = ");
        cg_b_str(cg_top(lv.stk));
        cg_b_s(";\n");
        cg_gen_any(src, CgDst { k: DK_STACK, s: lv.stk, t: st });
        cg_b_ind();
        cg_b_s("int64_t ");
        cg_b_str(nn);
        cg_b_s(" = *(k_u32 *)(");
        cg_b_str(base);
        cg_b_s(" + 4);\n");
        cg_b_ind();
        cg_b_s("int64_t ");
        cg_b_str(bytes);
        cg_b_s(" = ");
        cg_b_str(nn);
        cg_b_s(" * ");
        cg_b_i64(cg_fixed_size(elem));
        cg_b_s(";\n");
        cg_b_ind();
        cg_b_s("k_memmove(");
        cg_b_str(base);
        cg_b_s(", ");
        cg_b_str(base);
        cg_b_s(" + 8, (size_t)");
        cg_b_str(bytes);
        cg_b_s(");\n");
        cg_b_ind();
        cg_b_str(cg_top_w(lv.stk));
        cg_b_s(" = ");
        cg_b_str(base);
        cg_b_s(" + ");
        cg_b_str(bytes);
        cg_b_s(";\n");
        cg_b_ind();
        cg_b_str(v.lenlv);
        cg_b_s(" += ");
        cg_b_str(nn);
        cg_b_s(";\n");
        return;
    }
    if g_ast_nodes[src as i64].kind == NK_ARRAYLIT && (cg_is_bytes_t(elem) || cg_has_rel_ref(elem)) {
        if cg_is_bytes_t(elem) {
            let nn = cg_t();
            cg_b_ind();
            cg_b_s("int64_t ");
            cg_b_str(nn);
            cg_b_s(" = 0;\n");
            cg_gen_array_lit(src, lv.stk, nn, NO_ID);
            cg_b_ind();
            cg_b_str(v.lenlv);
            cg_b_s(" += ");
            cg_b_str(nn);
            cg_b_s(";\n");
            return;
        }
        let count = cg_lit_count(src);
        var ol = CgStr {};
        var at = cg_top(lv.stk);
        if ak == AK_LIMITED {
            ol = cg_t();
            cg_b_ind();
            cg_b_s("int64_t ");
            cg_b_str(ol);
            cg_b_s(" = ");
            cg_b_str(v.len);
            cg_b_s(";\n");
            cg_b_ind();
            cg_b_s("if (");
            cg_b_str(ol);
            cg_b_s(" + ");
            cg_b_i64(count);
            cg_b_s(" > ");
            cg_b_str(cg_limited_cap(lv));
            cg_b_s(") k_abort(K_E_CAPACITY, ");
            cg_b_str(cg_loc_args(fileidx, line));
            cg_b_s(");\n");
            at = cg_elem_addr(v, ol);
            if cg_task_holder_write(elem) {
                cg_check_task_holder_write(at, cg_str_i64(count * cg_fixed_size(elem)), fileidx, line);
            }
        }
        if ak != AK_LIMITED { cg_array_room(lv.stk, cg_str_i64(count), cg_fixed_size(elem), 0); }
        let rt = cg_ct0(st);
        let p = cg_t();
        cg_b_ind();
        cg_b_str(rt);
        cg_b_s(" *");
        cg_b_str(p);
        cg_b_s(" = (");
        cg_b_str(rt);
        cg_b_s(" *)(");
        cg_b_str(at);
        cg_b_s(");\n");
        cg_fixed_array_lit_at(src, cg_deref_expr(p), true);
        if ak == AK_LIMITED {
            cg_b_ind();
            cg_b_str(v.lenlv);
            cg_b_s(" = (");
            cg_b_s(cg_len_cast(lv));
            cg_b_s(")(");
            cg_b_str(ol);
            cg_b_s(" + ");
            cg_b_i64(count);
            cg_b_s(");\n");
        } else {
            cg_bump(lv.stk, cg_str_i64(count * cg_fixed_size(elem)));
            cg_b_ind();
            cg_b_str(v.lenlv);
            cg_b_s(" += ");
            cg_b_i64(count);
            cg_b_s(";\n");
        }
        return;
    }
    let se = cg_gen_src_elems(src);
    let nn = cg_t();
    cg_b_ind();
    cg_b_s("int64_t ");
    cg_b_str(nn);
    cg_b_s(" = ");
    cg_b_str(se.n);
    cg_b_s(";\n");
    if ak == AK_LIMITED {
        let ol = cg_t();
        cg_b_ind();
        cg_b_s("int64_t ");
        cg_b_str(ol);
        cg_b_s(" = ");
        cg_b_str(v.len);
        cg_b_s(";\n");
        cg_b_ind();
        cg_b_s("if (");
        cg_b_str(ol);
        cg_b_s(" + ");
        cg_b_str(nn);
        cg_b_s(" > ");
        cg_b_str(cg_limited_cap(lv));
        cg_b_s(") k_abort(K_E_CAPACITY, ");
        cg_b_str(cg_loc_args(fileidx, line));
        cg_b_s(");\n");
        let ea = cg_elem_addr(v, ol);
        let esz = cg_fixed_size(elem);
        if cg_task_holder_write(elem) {
            let off = cg_str_begin();
            cg_str_push_s("(size_t)");
            cg_str_push_str(nn);
            cg_str_push_s(" * ");
            cg_str_push_i64(esz);
            cg_check_task_holder_write(ea, cg_str_end(off), fileidx, line);
        }
        cg_b_ind();
        cg_b_s(cg_copy_fn());
        cg_b_c('(');
        cg_b_str(ea);
        cg_b_s(", ");
        cg_b_str(se.elems);
        cg_b_s(", (size_t)(");
        cg_b_str(nn);
        cg_b_s(" * ");
        cg_b_i64(esz);
        cg_b_s("));\n");
        cg_b_ind();
        cg_b_str(v.lenlv);
        cg_b_s(" = (");
        cg_b_s(cg_len_cast(lv));
        cg_b_s(")(");
        cg_b_str(ol);
        cg_b_s(" + ");
        cg_b_str(nn);
        cg_b_s(");\n");
        return;
    }
    cg_emit_copy_elems(lv.stk, elem, se.elems, nn);
    cg_b_ind();
    cg_b_str(v.lenlv);
    cg_b_s(" += ");
    cg_b_str(nn);
    cg_b_s(";\n");
}

recursive fn cg_emit_alloc(call_nid: u32, ab: i64, fileidx: i32, line: u32) -> CgStr {
    let a1 = g_cg_b_u32[ab + 1];
    let lv = cg_recv_loc(g_cg_b_u32[ab]);
    let v = cg_array_view(lv, false);
    let elem = v.elem;
    let esz = cg_fixed_size(elem);
    let ev = cg_elem_value(a1, elem);
    let iv = cg_t();
    cg_b_ind();
    cg_b_s("int64_t ");
    cg_b_str(iv);
    cg_b_s(";\n");
    cg_b_ind();
    cg_b_s("if (");
    cg_b_str(lv.fl);
    cg_b_s(".len > 0) {\n");
    g_cg_ind += 1;
    cg_b_ind();
    cg_b_str(lv.fl);
    cg_b_s(".len--;\n");
    cg_b_ind();
    cg_b_str(cg_top_w(lv.flstk));
    cg_b_s(" -= 8;\n");
    cg_b_ind();
    cg_b_str(iv);
    cg_b_s(" = *(k_i64 *)");
    cg_b_str(cg_top(lv.flstk));
    cg_b_s(";\n");
    g_cg_ind -= 1;
    cg_l1("} else {");
    g_cg_ind += 1;
    cg_b_ind();
    cg_b_str(iv);
    cg_b_s(" = ");
    cg_b_str(lv.lenlv);
    cg_b_s(";\n");
    g_cg_ind -= 1;
    cg_l1("}");
    let e = cg_t();
    let ct = cg_ct0(elem);
    cg_b_ind();
    cg_b_str(ct);
    cg_b_s(" *");
    cg_b_str(e);
    cg_b_s(" = (");
    cg_b_str(ct);
    cg_b_s(" *)(");
    cg_b_str(cg_elem_addr(v, iv));
    cg_b_s(");\n");
    if g_cg_opts.checked_data_stacks {
        cg_b_ind();
        cg_b_s("if (");
        cg_b_str(iv);
        cg_b_s(" == ");
        cg_b_str(lv.lenlv);
        cg_b_s(") {\n");
        g_cg_ind += 1;
        cg_room(lv.stk, cg_str_i64(esz));
        g_cg_ind -= 1;
        cg_l1("}");
    }
    cg_store_elem_at(a1, elem, e, ev, fileidx, line);
    cg_b_ind();
    cg_b_s("if (");
    cg_b_str(iv);
    cg_b_s(" == ");
    cg_b_str(lv.lenlv);
    cg_b_s(") {\n");
    g_cg_ind += 1;
    cg_b_ind();
    cg_b_str(lv.lenlv);
    cg_b_s("++;\n");
    cg_b_ind();
    cg_b_str(cg_top_w(lv.stk));
    cg_b_s(" += ");
    cg_b_i64(esz);
    cg_b_s(";\n");
    g_cg_ind -= 1;
    cg_l1("}");
    if g_tc_nbi[call_nid as i64] == B_ALLOC_INDEX { return iv; }
    return cg_new_elem_result(e, elem, lv, fileidx, line);
}

fn cg_span_args(lv: CgLoc) -> CgStr {
    let off = cg_str_begin();
    cg_str_push_str(lv.fl);
    cg_str_push_s(".base, &");
    cg_str_push_str(lv.fl);
    cg_str_push_s(".len, &(");
    cg_str_push_str(cg_top_w(lv.flstk));
    cg_str_push_c(')');
    return cg_str_end(off);
}

fn cg_place_run(lv: CgLoc, n: CgStr) -> CgStr {
    let off = cg_str_begin();
    cg_str_push_c('(');
    cg_str_push_str(lv.fl);
    cg_str_push_s(".len ? k_spans_alloc(");
    cg_str_push_str(cg_span_args(lv));
    cg_str_push_s(", ");
    cg_str_push_str(lv.lenlv);
    cg_str_push_s(", ");
    cg_str_push_str(n);
    cg_str_push_s(") : ");
    cg_str_push_str(lv.lenlv);
    cg_str_push_c(')');
    return cg_str_end(off);
}

fn cg_fail_call(err_code: const u8[:], msg_nid: u32, fileidx: i32, line: u32) -> CgStr {
    if msg_nid != NO_ID && g_ast_nodes[msg_nid as i64].kind == NK_STRLIT {
        let sv = ast_str(g_ast_nodes[msg_nid as i64].text);
        let off = cg_str_begin();
        cg_str_push_s("k_abort_msg((const uint8_t *)");
        cg_str_push_str(cg_cstr(sv));
        cg_str_push_s(", ");
        cg_str_push_i64(sv.len);
        cg_str_push_s(", ");
        cg_str_push_str(cg_loc_args(fileidx, line));
        cg_str_push_c(')');
        return cg_str_end(off);
    }
    let off = cg_str_begin();
    cg_str_push_s("k_abort(");
    cg_str_push_s(err_code);
    cg_str_push_s(", ");
    cg_str_push_str(cg_loc_args(fileidx, line));
    cg_str_push_c(')');
    return cg_str_end(off);
}

recursive fn cg_slice_len(nid: u32, elem: u32, fileidx: i32, line: u32,
                          err_code: const u8[:] = "K_E_SLICELEN", msg_nid: u32 = NO_ID) -> CgStr {
    let nv = cg_t();
    let x = cg_gen_x(nid);
    cg_b_ind();
    cg_b_s("int64_t ");
    cg_b_str(nv);
    cg_b_s(" = (int64_t)(");
    cg_b_str(x);
    cg_b_s(");\n");
    let esz = cg_fixed_size(elem);
    let fc = cg_fail_call(err_code, msg_nid, fileidx, line);
    cg_b_ind();
    if esz > 0 {
        cg_b_s("if ((uint64_t)");
        cg_b_str(nv);
        cg_b_s(" > K_STACK_RESERVE / ");
        cg_b_i64(esz);
        cg_b_s(") ");
    } else {
        cg_b_s("if (");
        cg_b_str(nv);
        cg_b_s(" < 0) ");
    }
    cg_b_str(fc);
    cg_b_s(";\n");
    return nv;
}

fn cg_emit_slice_extend(lv: CgLoc, end_s: CgStr, esz: i64) {
    let ext = cg_t();
    cg_b_ind();
    cg_b_s("int64_t ");
    cg_b_str(ext);
    cg_b_s(" = ");
    cg_b_str(end_s);
    cg_b_s(" - ");
    cg_b_str(lv.lenlv);
    cg_b_s(";\n");
    cg_b_ind();
    cg_b_s("if (");
    cg_b_str(ext);
    cg_b_s(" > 0) {\n");
    g_cg_ind += 1;
    cg_b_ind();
    cg_b_str(lv.lenlv);
    cg_b_s(" += ");
    cg_b_str(ext);
    cg_b_s(";\n");
    cg_array_room(lv.stk, ext, esz, 0);
    cg_bump(lv.stk, cg_cat_str_s_i(ext, " * ", esz));
    g_cg_ind -= 1;
    cg_l1("}");
}

recursive fn cg_emit_default_elems(v: CgArrView, first: CgStr, count: CgStr, init_nid: u32) {
    let esz = cg_fixed_size(v.elem);
    if !cg_has_field_defaults(v.elem) || init_nid == NO_ID {
        cg_b_ind();
        cg_b_s("K_MEMZERO(");
        cg_b_str(cg_elem_addr(v, cg_parens(first)));
        cg_b_s(", (size_t)((");
        cg_b_str(count);
        cg_b_s(") * ");
        cg_b_i64(esz);
        cg_b_s("));\n");
        return;
    }
    let kv = cg_t();
    cg_b_ind();
    cg_b_s("for (int64_t ");
    cg_b_str(kv);
    cg_b_s(" = 0; ");
    cg_b_str(kv);
    cg_b_s(" < ");
    cg_b_str(count);
    cg_b_s("; ");
    cg_b_str(kv);
    cg_b_s("++) {\n");
    g_cg_ind += 1;
    let e = cg_t();
    let ct = cg_ct0(v.elem);
    let idx = cg_cat_s_str_s("(", cg_cat_str_s_str(first, " + ", kv), ")");
    cg_b_ind();
    cg_b_str(ct);
    cg_b_s(" *");
    cg_b_str(e);
    cg_b_s(" = (");
    cg_b_str(ct);
    cg_b_s(" *)(");
    cg_b_str(cg_elem_addr(v, idx));
    cg_b_s(");\n");
    cg_push_sc(CG_SC_PLAIN);
    cg_gen_any(init_nid, CgDst { k: DK_LVALUE, s: cg_deref_expr(e), t: v.elem });
    cg_pop_sc();
    g_cg_ind -= 1;
    cg_l1("}");
}

fn cg_pool_slice_indexof(lv: CgLoc, v: CgArrView, sv: CgStr, esz: i64,
                         poolcheck: bool, fileidx: i32, line: u32) -> CgStr {
    let iv = cg_t();
    if esz == 0 {
        cg_b_ind();
        cg_b_s("int64_t ");
        cg_b_str(iv);
        cg_b_s(" = 0;\n");
        if poolcheck {
            cg_b_ind();
            cg_b_s("if ((uint64_t)");
            cg_b_str(sv);
            cg_b_s(".len > (uint64_t)");
            cg_b_str(lv.lenlv);
            cg_b_s(") k_abort(K_E_POOLSLICE, ");
            cg_b_str(cg_loc_args(fileidx, line));
            cg_b_s(");\n");
        }
        return iv;
    }
    if !poolcheck {
        cg_b_ind();
        cg_b_s("int64_t ");
        cg_b_str(iv);
        cg_b_s(" = ");
        cg_b_str(sv);
        cg_b_s(".len ? ((uint8_t *)");
        cg_b_str(sv);
        cg_b_s(".data - (uint8_t *)");
        cg_b_str(v.elems);
        cg_b_s(") / ");
        cg_b_i64(esz);
        cg_b_s(" : 0;\n");
        return iv;
    }
    cg_b_ind();
    cg_b_s("int64_t ");
    cg_b_str(iv);
    cg_b_s(" = 0;\n");
    cg_b_ind();
    cg_b_s("if (");
    cg_b_str(sv);
    cg_b_s(".len) {\n");
    g_cg_ind += 1;
    let off = cg_t();
    cg_b_ind();
    cg_b_s("uint64_t ");
    cg_b_str(off);
    cg_b_s(" = (uint64_t)((uintptr_t)");
    cg_b_str(sv);
    cg_b_s(".data - (uintptr_t)");
    cg_b_str(v.elems);
    cg_b_s(");\n");
    cg_b_ind();
    cg_b_s("if (");
    cg_b_str(off);
    cg_b_s(" % ");
    cg_b_i64(esz);
    cg_b_s(" || ");
    cg_b_str(off);
    cg_b_s(" / ");
    cg_b_i64(esz);
    cg_b_s(" >= (uint64_t)");
    cg_b_str(lv.lenlv);
    cg_b_s(" || (uint64_t)");
    cg_b_str(sv);
    cg_b_s(".len > (uint64_t)");
    cg_b_str(lv.lenlv);
    cg_b_s(" - ");
    cg_b_str(off);
    cg_b_s(" / ");
    cg_b_i64(esz);
    cg_b_s(") k_abort(K_E_POOLSLICE, ");
    cg_b_str(cg_loc_args(fileidx, line));
    cg_b_s(");\n");
    cg_b_ind();
    cg_b_str(iv);
    cg_b_s(" = (int64_t)(");
    cg_b_str(off);
    cg_b_s(" / ");
    cg_b_i64(esz);
    cg_b_s(");\n");
    g_cg_ind -= 1;
    cg_l1("}");
    return iv;
}

recursive fn cg_emit_slice_pool(call_nid: u32, ab: i64, fileidx: i32, line: u32,
                                out_rets: CgStr[>..<]&) {
    let lv = cg_recv_loc(g_cg_b_u32[ab]);
    let v = cg_array_view(lv, false);
    let elem = v.elem;
    let esz = cg_fixed_size(elem);
    let bi = g_tc_nbi[call_nid as i64];
    let pchk = (g_tc_nflags[call_nid as i64] & TCNF_POOLCHECK) != 0;
    let dinit = bce_call_defaultinit(call_nid);
    if bi == B_FREE_SLICE {
        let sv = cg_gen_pure(g_cg_b_u32[ab + 1]);
        let idx = cg_pool_slice_indexof(lv, v, sv, esz, pchk, fileidx, line);
        cg_b_ind();
        cg_b_s("k_spans_free(");
        cg_b_str(cg_span_args(lv));
        cg_b_s(", ");
        cg_b_str(idx);
        cg_b_s(", ");
        cg_b_str(sv);
        cg_b_s(".len);\n");
        return;
    }
    var iv = CgStr {};
    var nv = CgStr {};
    if bi == B_ALLOC_SLICE {
        nv = cg_slice_len(g_cg_b_u32[ab + 1], elem, fileidx, line, "K_E_SLICELEN", NO_ID);
        iv = cg_t();
        cg_b_ind();
        cg_b_s("int64_t ");
        cg_b_str(iv);
        cg_b_s(" = ");
        cg_b_str(cg_place_run(lv, nv));
        cg_b_s(";\n");
        cg_emit_slice_extend(lv, cg_cat_str_s_str(iv, " + ", nv), esz);
        cg_emit_default_elems(v, iv, nv, dinit);
    } else {
        let sv = cg_gen_pure(g_cg_b_u32[ab + 1]);
        nv = cg_slice_len(g_cg_b_u32[ab + 2], elem, fileidx, line, "K_E_SLICELEN", NO_ID);
        iv = cg_pool_slice_indexof(lv, v, sv, esz, pchk, fileidx, line);
        let ol = cg_t();
        cg_b_ind();
        cg_b_s("int64_t ");
        cg_b_str(ol);
        cg_b_s(" = ");
        cg_b_str(sv);
        cg_b_s(".len;\n");
        cg_b_ind();
        cg_b_s("if (");
        cg_b_str(nv);
        cg_b_s(" <= ");
        cg_b_str(ol);
        cg_b_s(") {\n");
        g_cg_ind += 1;
        cg_b_ind();
        cg_b_s("k_spans_free(");
        cg_b_str(cg_span_args(lv));
        cg_b_s(", ");
        cg_b_str(iv);
        cg_b_s(" + ");
        cg_b_str(nv);
        cg_b_s(", ");
        cg_b_str(ol);
        cg_b_s(" - ");
        cg_b_str(nv);
        cg_b_s(");\n");
        g_cg_ind -= 1;
        cg_l1("} else {");
        g_cg_ind += 1;
        cg_b_ind();
        cg_b_s("if (");
        cg_b_str(ol);
        cg_b_s(" == 0) {\n");
        g_cg_ind += 1;
        cg_b_ind();
        cg_b_str(iv);
        cg_b_s(" = ");
        cg_b_str(cg_place_run(lv, nv));
        cg_b_s(";\n");
        g_cg_ind -= 1;
        cg_b_ind();
        cg_b_s("} else if (");
        cg_b_str(iv);
        cg_b_s(" + ");
        cg_b_str(ol);
        cg_b_s(" != ");
        cg_b_str(lv.lenlv);
        cg_b_s(") {\n");
        g_cg_ind += 1;
        let ni = cg_t();
        cg_b_ind();
        cg_b_s("int64_t ");
        cg_b_str(ni);
        cg_b_s(" = k_spans_regrow(");
        cg_b_str(cg_span_args(lv));
        cg_b_s(", ");
        cg_b_str(lv.lenlv);
        cg_b_s(", ");
        cg_b_str(iv);
        cg_b_s(", ");
        cg_b_str(ol);
        cg_b_s(", ");
        cg_b_str(nv);
        cg_b_s(");\n");
        let roff = cg_str_begin();
        cg_str_push_c('(');
        cg_str_push_str(ni);
        cg_str_push_s(" + ");
        cg_str_push_str(nv);
        cg_str_push_s(" > ");
        cg_str_push_str(lv.lenlv);
        cg_str_push_s(" ? ");
        cg_str_push_str(ni);
        cg_str_push_s(" + ");
        cg_str_push_str(nv);
        cg_str_push_s(" - ");
        cg_str_push_str(lv.lenlv);
        cg_str_push_s(" : 0)");
        cg_array_room(lv.stk, cg_str_end(roff), esz, 0);
        cg_b_ind();
        cg_b_s("if (");
        cg_b_str(ni);
        cg_b_s(" != ");
        cg_b_str(iv);
        cg_b_s(") k_memmove(");
        cg_b_str(cg_elem_addr(v, ni));
        cg_b_s(", ");
        cg_b_str(cg_elem_addr(v, iv));
        cg_b_s(", (size_t)(");
        cg_b_str(ol);
        cg_b_s(" * ");
        cg_b_i64(esz);
        cg_b_s("));\n");
        cg_b_ind();
        cg_b_str(iv);
        cg_b_s(" = ");
        cg_b_str(ni);
        cg_b_s(";\n");
        g_cg_ind -= 1;
        cg_l1("}");
        cg_emit_slice_extend(lv, cg_cat_str_s_str(iv, " + ", nv), esz);
        cg_emit_default_elems(v, cg_cat_str_s_str(iv, " + ", ol), cg_cat_str_s_str(nv, " - ", ol), dinit);
        g_cg_ind -= 1;
        cg_l1("}");
    }
    let r = cg_t();
    let sct = cg_ct0(tc_slice_of(elem, fileidx, line, 0, false));
    let ect = cg_ct0(elem);
    cg_b_ind();
    cg_b_str(sct);
    cg_b_c(' ');
    cg_b_str(r);
    cg_b_s(" = { (");
    cg_b_str(ect);
    cg_b_s(" *)(");
    cg_b_str(cg_elem_addr(v, iv));
    cg_b_s("), ");
    cg_b_str(nv);
    cg_b_s(" };\n");
    out_rets.push(r);
}

fn cg_bulk_lenof(nid: u32, arr: u32) -> bool {
    let n = g_ast_nodes[nid as i64];
    if n.kind != NK_DOT || bce_dot_is_field(nid) || !ast_span_eq_str(n.text, "len") { return false; }
    let arr_u = if g_ast_nodes[arr as i64].kind == NK_UNARY && g_ast_nodes[arr as i64].op == TK_BITAND {
        g_ast_nodes[arr as i64].a
    } else { arr };
    return cg_same_path(n.a, arr_u);
}

recursive fn cg_bulk_default_loop(for_nid: u32) -> bool {
    let n = g_ast_nodes[for_nid as i64];
    let fd = g_ast_fors[n.b as i64];
    let vdef = g_tc_nsym[for_nid as i64];
    let idef = if n.b < g_tc_for_idx.len { g_tc_for_idx[n.b as i64] } else { NO_ID };
    if idef != NO_ID || vdef == NO_ID || g_cg_captured[vdef as i64] != 0 { return false; }
    let vt = g_tc_vars[vdef as i64].type_id;
    if vt == NO_ID || g_ast_types[vt as i64].kind != TY_INT || g_ast_types[vt as i64].storage != IS_I64 {
        return false;
    }
    let bn = g_ast_nodes[fd.body as i64];
    if bn.kind != NK_BLOCK || bn.b != 1 || bn.c != NO_ID { return false; }
    let s0 = g_ast_node_ids[bn.a as i64];
    let s0n = g_ast_nodes[s0 as i64];
    let ik = g_tc_naux[for_nid as i64] as u8;
    var arr = NO_ID;
    var val = NO_ID;
    var end_n = NO_ID;
    var is_app = false;
    if s0n.kind == NK_ASSIGN && (s0n.op == TK_ASSIGN || s0n.op == TK_DOTASSIGN) && ik == IK_COUNT {
        let ln = g_ast_nodes[s0n.a as i64];
        if ln.kind != NK_INDEX { return false; }
        let idxn = g_ast_nodes[ln.b as i64];
        if idxn.kind != NK_IDENT || g_tc_nsym[ln.b as i64] != vdef || !cg_bulk_lenof(fd.iter, ln.a) {
            return false;
        }
        arr = ln.a;
        val = s0n.b;
    } else if s0n.kind == NK_CALL && g_tc_nbi[s0 as i64] == B_PUSH && ik == IK_RANGE {
        let ab = g_cg_b_u32.len;
        bce_call_push_argnodes(s0, g_cg_b_u32);
        let cnt = g_cg_b_u32.len - ab;
        if cnt != 2 { g_cg_b_u32.pop_n(cnt); return false; }
        let a0 = g_cg_b_u32[ab];
        let a1 = g_cg_b_u32[ab + 1];
        g_cg_b_u32.pop_n(cnt);
        let rn = g_ast_nodes[fd.iter as i64];
        if rn.kind != NK_RANGEEXPR || !cg_bulk_lenof(rn.a, a0) { return false; }
        let hk = g_ast_nodes[rn.b as i64].kind;
        let rty = tc_get_node_ty(fd.iter);
        if (hk != NK_IDENT && hk != NK_INTLIT) || rty == NO_ID ||
           g_ast_types[rty as i64].kind != TY_INT || g_ast_types[rty as i64].storage != IS_I64 {
            return false;
        }
        arr = a0;
        val = a1;
        end_n = rn.b;
        is_app = true;
    } else {
        return false;
    }
    let arr_u = if g_ast_nodes[arr as i64].kind == NK_UNARY && g_ast_nodes[arr as i64].op == TK_BITAND {
        g_ast_nodes[arr as i64].a
    } else { arr };
    var ty = tc_get_node_ty(arr_u);
    if ty != NO_ID && g_ast_types[ty as i64].kind == TY_REF { ty = g_ast_types[ty as i64].sub; }
    if ty == NO_ID { return false; }
    if is_app {
        if !cg_is_resz(ty) || g_ast_types[ty as i64].kind != TY_ARRAY { return false; }
    } else {
        if g_ast_types[ty as i64].kind != TY_SLICE { return false; }
    }
    let elem = g_ast_types[ty as i64].sub;
    if cg_field_chain_root(arr_u, true) == NO_ID || !cg_zero_default_value(val, elem) { return false; }
    let lv = cg_recv_loc(arr);
    let view = cg_array_view(lv, false);
    let esz = cg_fixed_size(elem);
    if esz == 0 { return false; }
    if is_app {
        cg_note_len(lv.stk, view.lenlv, lv.lenroot);
        let first = cg_t();
        let limit = cg_t();
        cg_b_ind();
        cg_b_s("int64_t ");
        cg_b_str(first);
        cg_b_s(" = ");
        cg_b_str(view.len);
        cg_b_s(";\n");
        let ex = cg_gen_x(end_n);
        cg_b_ind();
        cg_b_s("int64_t ");
        cg_b_str(limit);
        cg_b_s(" = ");
        cg_b_str(ex);
        cg_b_s(";\n");
        cg_b_ind();
        cg_b_s("if (");
        cg_b_str(limit);
        cg_b_s(" > ");
        cg_b_str(first);
        cg_b_s(") {\n");
        g_cg_ind += 1;
        let top = cg_top(lv.stk);
        cg_b_ind();
        cg_b_s("if ((uint64_t)");
        cg_b_str(limit);
        cg_b_s(" > K_STACK_RESERVE / ");
        cg_b_i64(esz);
        cg_b_s(") k_stack_overflow(");
        cg_b_str(top);
        cg_b_s(");\n");
        let diff = cg_cat_str_s_str(limit, " - ", first);
        cg_array_room(lv.stk, diff, esz, 0);
        cg_b_ind();
        cg_b_s("K_MEMZERO(");
        cg_b_str(cg_top(lv.stk));
        cg_b_s(", (size_t)((");
        cg_b_str(diff);
        cg_b_s(") * ");
        cg_b_i64(esz);
        cg_b_s("));\n");
        cg_bump(lv.stk, cg_cat_str_s_i(cg_parens(diff), " * ", esz));
        cg_b_ind();
        cg_b_str(view.lenlv);
        cg_b_s(" = ");
        cg_b_str(limit);
        cg_b_s(";\n");
        g_cg_ind -= 1;
        cg_l1("}");
    } else {
        cg_b_ind();
        cg_b_s("if (");
        cg_b_str(view.len);
        cg_b_s(") K_MEMZERO(");
        cg_b_str(view.elems);
        cg_b_s(", (size_t)(");
        cg_b_str(view.len);
        cg_b_s(" * ");
        cg_b_i64(esz);
        cg_b_s("));\n");
    }
    return true;
}

recursive fn cg_emit_rz_image(src_in: CgLoc, tid: u32, stk: CgStr, fileidx: i32, line: u32) {
    var src = src_in;
    if cg_is_frame_obj(tid) {
        if !src.val { src = cg_fo_view(src); }
        let th = cg_fo_tail_hdr(tid, src.s);
        cg_emit_val_store(stk, g_tc_prim_ints[IS_I64 as i64], cg_cat_sc(th, ".len"));
        let pre = cg_fo_prefix_size(tid);
        cg_room(stk, pre);
        cg_b_ind();
        cg_b_s("K_MEMCPY(");
        cg_b_str(cg_top(stk));
        cg_b_s(", &");
        cg_b_str(src.s);
        cg_b_s(", ");
        cg_b_str(pre);
        cg_b_s(");\n");
        cg_bump(stk, pre);
        let ta = cg_fo_tail_arr(tid);
        cg_emit_copy_elems(stk, g_ast_types[ta as i64].sub, cg_cat_sc(th, ".base"), cg_cat_sc(th, ".len"));
        return;
    }
    let cntp = cg_t();
    let lenv = cg_t();
    cg_b_ind();
    cg_b_s("k_i64 *");
    cg_b_str(cntp);
    cg_b_s(" = (k_i64 *)");
    cg_b_str(cg_top(stk));
    cg_b_s(";\n");
    cg_b_ind();
    cg_b_s("int64_t ");
    cg_b_str(lenv);
    cg_b_s(";\n");
    cg_emit_val_store(stk, g_tc_prim_ints[IS_I64 as i64], cg_str_add("0"));
    cg_emit_rz_copy(src, tid, stk, lenv, fileidx, line);
    cg_b_ind();
    cg_b_c('*');
    cg_b_str(cntp);
    cg_b_s(" = ");
    cg_b_str(lenv);
    cg_b_s(";\n");
}

// Thread globals discovery (flat epoch-stamped DFS, zero per-entry hash sets)
var g_cg_tg_sp_ep:   u32       = 0;
var g_cg_tg_sp_mark: u32[>..<] = [];
var g_cg_tg_v_mark:  u32[>..<] = [];

recursive fn cg_tg_walk_node(nid: u32) {
    if nid == NO_ID { return; }
    let n = g_ast_nodes[nid as i64];
    let nt = tc_get_node_ty(nid);
    if nt != NO_ID {
        let ab = g_cg_b_u32_2.len;
        cg_named_arrays_in(nt, g_cg_ty_seen_ep, false, g_cg_b_u32_2);
        var i = ab;
        while i < g_cg_b_u32_2.len {
            let v = g_cg_b_u32_2[i];
            if v < g_cg_tg_v_mark.len { g_cg_tg_v_mark[v as i64] = g_cg_tg_sp_ep; }
            i += 1;
        }
        g_cg_b_u32_2.pop_n(g_cg_b_u32_2.len - ab);
    }
    if n.kind == NK_IDENT {
        let v = g_tc_nsym[nid as i64];
        if v != NO_ID && v < g_tc_vars.len && (g_tc_vars[v as i64].flags & VF_ISGLOBAL) != 0 {
            g_cg_tg_v_mark[v as i64] = g_cg_tg_sp_ep;
        }
    } else if n.kind == NK_CALL {
        let sp = g_tc_nsym[nid as i64];
        if g_tc_nbi[nid as i64] == B_NONE && sp != NO_ID && sp < g_tc_specs.len {
            cg_tg_visit_spec(sp);
        }
        if bce_has_cinfo(nid) {
            let ci = g_tc_calls[g_tc_naux[nid as i64] as i64];
            var i: u32 = 0;
            while i < ci.dispatch_len { cg_tg_visit_spec(g_tc_spec_ids[(ci.dispatch_off + i) as i64]); i += 1; }
            i = 0;
            while i < ci.fmtspecs_len { cg_tg_visit_spec(g_tc_spec_ids[(ci.fmtspecs_off + i) as i64]); i += 1; }
        }
    }
    let cb = g_cg_b_u32.len;
    cg_push_run_children(nid, g_cg_b_u32);
    var ci = cb;
    while ci < g_cg_b_u32.len {
        cg_tg_walk_node(g_cg_b_u32[ci]);
        ci += 1;
    }
    g_cg_b_u32.pop_n(g_cg_b_u32.len - cb);
}

recursive fn cg_tg_visit_spec(sp: u32) {
    if sp == NO_ID || sp >= g_tc_specs.len { return; }
    let spec = g_tc_specs[sp as i64];
    if spec.body == NO_ID { return; }
    if g_cg_tg_sp_mark[sp as i64] == g_cg_tg_sp_ep { return; }
    g_cg_tg_sp_mark[sp as i64] = g_cg_tg_sp_ep;
    cg_tg_walk_node(spec.body);
}

fn cg_thread_globals(entry: u32) -> u32, u32 {
    cg_ensure_spec_tables();
    cg_ensure_var_tables();
    if g_cg_tglob_done[entry as i64] != 0 {
        return g_cg_tglob_off[entry as i64], g_cg_tglob_len[entry as i64];
    }
    while g_cg_tg_sp_mark.len < g_tc_specs.len { g_cg_tg_sp_mark.push(0); }
    while g_cg_tg_v_mark.len < g_tc_vars.len { g_cg_tg_v_mark.push(0); }
    g_cg_tg_sp_ep += 1;
    g_cg_ty_seen_ep += 1;
    cg_tg_visit_spec(entry);
    let off = g_cg_tglob_vars.len as u32;
    var gi: i64 = 0;
    while gi < g_prog_globals.len {
        let g = g_prog_globals[gi];
        let cnt = bce_vardecl_def_count(g);
        var di: u32 = 0;
        while di < cnt {
            let d = bce_vardecl_def_at(g, di);
            if d != NO_ID && d < g_cg_tg_v_mark.len && g_cg_tg_v_mark[d as i64] == g_cg_tg_sp_ep &&
               g_cg_gstatic[d as i64] == NO_ID && g_cg_gshared[d as i64] == 0 {
                g_cg_tglob_vars.push(d);
            }
            di += 1;
        }
        gi += 1;
    }
    let len = (g_cg_tglob_vars.len as u32) - off;
    g_cg_tglob_off[entry as i64] = off;
    g_cg_tglob_len[entry as i64] = len;
    g_cg_tglob_done[entry as i64] = 1;
    return off, len;
}

fn cg_ensure_thread_thunk(sp: u32) -> CgStr {
    cg_ensure_spec_tables();
    if g_cg_thunk[sp as i64].len > 0 { return g_cg_thunk[sp as i64]; }
    let sf = g_ast_fns[g_tc_specs[sp as i64].fn_id as i64];
    let name = cg_unique(cg_cat_ss("k_tmain_", cg_sanitize_ns_ast(sf.ns, sf.name)));
    g_cg_thunk[sp as i64] = name;
    cg_out_s(g_cg_protos, "static void ");
    cg_out_str(g_cg_protos, name);
    cg_out_s(g_cg_protos, "(uint8_t *p);\n");
    return name;
}

recursive fn cg_emit_thread_spawn(call_nid: u32, ab: i64) -> CgStr {
    g_cg_usesthreads = true;
    let n = g_ast_nodes[call_nid as i64];
    let sp = g_tc_nsym[call_nid as i64];
    let thunk = cg_ensure_thread_thunk(sp);
    let base, stk = cg_bytes_temp();
    let spec = g_tc_specs[sp as i64];
    var i: u32 = 0;
    while i < spec.argtypes_len {
        let pt = g_tc_type_ids[(spec.argtypes_off + i) as i64];
        if !cg_is_resz(pt) {
            cg_gen_construct(g_cg_b_u32[ab + 1 + i], stk, pt, CgStr {});
            i += 1;
            continue;
        }
        let szp = cg_t();
        cg_b_ind();
        cg_b_s("k_i64 *");
        cg_b_str(szp);
        cg_b_s(" = (k_i64 *)");
        cg_b_str(cg_top(stk));
        cg_b_s(";\n");
        cg_bump(stk, cg_str_add("8"));
        let cntp = cg_t();
        cg_b_ind();
        cg_b_s("k_i64 *");
        cg_b_str(cntp);
        cg_b_s(" = (k_i64 *)");
        cg_b_str(cg_top(stk));
        cg_b_s(";\n");
        cg_emit_val_store(stk, g_tc_prim_ints[IS_I64 as i64], cg_str_add("0"));
        if cg_is_frame_obj(pt) {
            let pre = cg_fo_prefix_size(pt);
            let pp = cg_t();
            let h = cg_t();
            cg_b_ind();
            cg_b_s("uint8_t *");
            cg_b_str(pp);
            cg_b_s(" = ");
            cg_b_str(cg_top(stk));
            cg_b_s(";\n");
            cg_bump(stk, pre);
            cg_b_ind();
            cg_b_str(cg_ct0(pt));
            cg_b_c(' ');
            cg_b_str(h);
            cg_b_s(";\n");
            cg_gen_construct(g_cg_b_u32[ab + 1 + i], stk, pt, h);
            cg_b_ind();
            cg_b_c('*');
            cg_b_str(cntp);
            cg_b_s(" = ");
            cg_b_str(cg_fo_tail_hdr(pt, h));
            cg_b_s(".len;\n");
            cg_b_ind();
            cg_b_s("K_MEMCPY(");
            cg_b_str(pp);
            cg_b_s(", &");
            cg_b_str(h);
            cg_b_s(", ");
            cg_b_str(pre);
            cg_b_s(");\n");
        } else {
            cg_gen_construct(g_cg_b_u32[ab + 1 + i], stk, pt, cg_deref_expr(cntp));
        }
        cg_b_ind();
        cg_b_c('*');
        cg_b_str(szp);
        cg_b_s(" = ");
        cg_b_str(cg_top(stk));
        cg_b_s(" - (uint8_t *)(");
        cg_b_str(szp);
        cg_b_s(" + 1);\n");
        i += 1;
    }
    let tgoff, tglen = cg_thread_globals(sp);
    var gi: u32 = 0;
    while gi < tglen {
        let d = g_cg_tglob_vars[(tgoff + gi) as i64];
        let vd = g_tc_vars[d as i64];
        let szp = cg_t();
        cg_b_ind();
        cg_b_s("k_i64 *");
        cg_b_str(szp);
        cg_b_s(" = (k_i64 *)");
        cg_b_str(cg_top(stk));
        cg_b_s(";\n");
        cg_bump(stk, cg_str_add("8"));
        let lv = cg_var_loc(d);
        if cg_is_resz(vd.type_id) {
            cg_emit_rz_image(lv, vd.type_id, stk, n.fileidx, n.line);
            if vd.ru_mode != RU_NONE {
                let fl = g_cg_gpool_fl[d as i64];
                let flsz = cg_fl_entry_size(d);
                cg_emit_val_store(stk, g_tc_prim_ints[IS_I64 as i64], cg_cat_sc(fl, ".len"));
                cg_b_ind();
                cg_b_s("K_MEMCPY(");
                cg_b_str(cg_top(stk));
                cg_b_s(", ");
                cg_b_str(fl);
                cg_b_s(".base, (size_t)(");
                cg_b_str(fl);
                cg_b_s(".len * ");
                cg_b_s(flsz);
                cg_b_s("));\n");
                let boff = cg_str_begin();
                cg_str_push_str(fl);
                cg_str_push_s(".len * ");
                cg_str_push_s(flsz);
                cg_bump(stk, cg_str_end(boff));
            }
        } else if cg_is_bytes_t(vd.type_id) {
            let nv = cg_t();
            let sx = cg_size_x(vd.type_id, lv.s);
            cg_b_ind();
            cg_b_s("int64_t ");
            cg_b_str(nv);
            cg_b_s(" = ");
            cg_b_str(sx);
            cg_b_s(";\n");
            cg_b_ind();
            cg_b_s("K_MEMCPY(");
            cg_b_str(cg_top(stk));
            cg_b_s(", ");
            cg_b_str(lv.s);
            cg_b_s(", (size_t)");
            cg_b_str(nv);
            cg_b_s(");\n");
            cg_bump(stk, nv);
        } else {
            let fsz = cg_fixed_size(vd.type_id);
            cg_b_ind();
            cg_b_s("K_MEMCPY(");
            cg_b_str(cg_top(stk));
            cg_b_s(", &");
            cg_b_str(lv.s);
            cg_b_s(", ");
            cg_b_i64(fsz);
            cg_b_s(");\n");
            cg_bump(stk, cg_str_i64(fsz));
        }
        cg_b_ind();
        cg_b_c('*');
        cg_b_str(szp);
        cg_b_s(" = ");
        cg_b_str(cg_top(stk));
        cg_b_s(" - (uint8_t *)(");
        cg_b_str(szp);
        cg_b_s(" + 1);\n");
        gi += 1;
    }
    let id = cg_t();
    let top = cg_top(stk);
    cg_b_ind();
    cg_b_s("int64_t ");
    cg_b_str(id);
    cg_b_s(" = k_thread_spawn(");
    cg_b_str(thunk);
    cg_b_s(", ");
    cg_b_str(base);
    cg_b_s(", ");
    cg_b_str(top);
    cg_b_s(" - ");
    cg_b_str(base);
    cg_b_s(if g_tc_nbi[call_nid as i64] == B_THREAD_SPAWN_CONTAINED { ", 1);\n" } else { ", 0);\n" });
    return id;
}

fn cg_emit_le_check(fileidx: i32, line: u32) {
    cg_emit_core_types();
    cg_b_ind();
    cg_b_s("if (!k_is_le()) k_abort(K_E_ENDIAN, ");
    cg_b_str(cg_loc_args(fileidx, line));
    cg_b_s(");\n");
}

recursive fn cg_payload_of(nid: u32) -> CgStr, CgStr {
    let nt = tc_get_node_ty(nid);
    let rt = if g_ast_types[nt as i64].kind == TY_REF { g_ast_types[nt as i64].sub } else { nt };
    let elem = g_ast_types[rt as i64].sub;
    var se = CgSrcElems {};
    if g_ast_types[rt as i64].kind == TY_ARRAY || g_ast_types[nt as i64].kind == TY_REF {
        let v = cg_array_view(cg_recv_loc(nid), false);
        let cnt = cg_t();
        cg_b_ind();
        cg_b_s("int64_t ");
        cg_b_str(cnt);
        cg_b_s(" = ");
        cg_b_str(v.len);
        cg_b_s(";\n");
        se.elems = v.elems;
        se.n = cnt;
    } else {
        se = cg_gen_src_elems(nid);
    }
    let src = cg_t();
    cg_b_ind();
    cg_b_s("const uint8_t *");
    cg_b_str(src);
    cg_b_s(" = (const uint8_t *)(");
    cg_b_str(se.elems);
    cg_b_s(");\n");
    let sz = cg_t();
    if cg_is_fix(elem) {
        cg_b_ind();
        cg_b_s("int64_t ");
        cg_b_str(sz);
        cg_b_s(" = (");
        cg_b_str(se.n);
        cg_b_s(") * ");
        cg_b_i64(cg_fixed_size(elem));
        cg_b_s(";\n");
    } else {
        let iv = cg_t();
        let sfn = cg_size_fn(elem);
        cg_b_ind();
        cg_b_s("int64_t ");
        cg_b_str(sz);
        cg_b_s(" = 0;\n");
        cg_b_ind();
        cg_b_s("for (int64_t ");
        cg_b_str(iv);
        cg_b_s(" = 0; ");
        cg_b_str(iv);
        cg_b_s(" < (");
        cg_b_str(se.n);
        cg_b_s("); ");
        cg_b_str(iv);
        cg_b_s("++) ");
        cg_b_str(sz);
        cg_b_s(" += ");
        cg_b_str(sfn);
        cg_b_c('(');
        cg_b_str(src);
        cg_b_s(" + ");
        cg_b_str(sz);
        cg_b_s(");\n");
    }
    return src, sz;
}

fn cg_append_bytes(lv: CgLoc, src: CgStr, n: CgStr, fileidx: i32, line: u32) {
    let v = cg_array_view(lv, false);
    if g_ast_types[lv.t as i64].akind == AK_LIMITED {
        let ol = cg_t();
        cg_b_ind();
        cg_b_s("int64_t ");
        cg_b_str(ol);
        cg_b_s(" = ");
        cg_b_str(v.len);
        cg_b_s(";\n");
        cg_b_ind();
        cg_b_s("if (");
        cg_b_str(ol);
        cg_b_s(" + ");
        cg_b_str(n);
        cg_b_s(" > ");
        cg_b_str(cg_limited_cap(lv));
        cg_b_s(") k_abort(K_E_CAPACITY, ");
        cg_b_str(cg_loc_args(fileidx, line));
        cg_b_s(");\n");
        cg_b_ind();
        cg_b_s(cg_copy_fn());
        cg_b_c('(');
        cg_b_str(cg_elem_addr(v, ol));
        cg_b_s(", ");
        cg_b_str(src);
        cg_b_s(", (size_t)");
        cg_b_str(n);
        cg_b_s(");\n");
        cg_b_ind();
        cg_b_str(v.lenlv);
        cg_b_s(" = (");
        cg_b_s(cg_len_cast(lv));
        cg_b_s(")(");
        cg_b_str(ol);
        cg_b_s(" + ");
        cg_b_str(n);
        cg_b_s(");\n");
        return;
    }
    cg_room(lv.stk, n);
    cg_b_ind();
    cg_b_s(cg_copy_fn());
    cg_b_c('(');
    cg_b_str(cg_top(lv.stk));
    cg_b_s(", ");
    cg_b_str(src);
    cg_b_s(", (size_t)");
    cg_b_str(n);
    cg_b_s(");\n");
    cg_bump(lv.stk, n);
    cg_b_ind();
    cg_b_str(v.lenlv);
    cg_b_s(" += ");
    cg_b_str(n);
    cg_b_s(";\n");
}

fn cg_open_rz_dest(tid: u32, d0: CgDst, fileidx: i32, line: u32, what: const u8[:]) -> CgRzDest {
    cg_emit_core_types();
    let resz = cg_is_resz(tid);
    var rd = CgRzDest { stk: d0.s, lenlv: d0.lenlv };
    if d0.k != DK_STACK {
        if resz {
            let h, s2 = cg_rz_temp(tid);
            rd.hdr = h;
            rd.stk = s2;
            rd.lenlv = cg_rz_len_lv(tid, h);
        } else {
            let base, s2 = cg_bytes_temp();
            rd.hdr = base;
            rd.stk = s2;
        }
    }
    if rd.lenlv.len == 0 {
        let at = if d0.t != NO_ID && g_ast_types[d0.t as i64].kind == TY_ARRAY && g_ast_types[d0.t as i64].akind == AK_VAR {
            d0.t
        } else if !resz {
            tid
        } else {
            NO_ID
        };
        if at == NO_ID {
            cg_fail(fileidx, line, "needs a resizable or variable-array destination");
            return rd;
        }
        rd.ls = cg_len_store(at);
        rd.pref = cg_t();
        cg_b_ind();
        cg_b_s("uint8_t *");
        cg_b_str(rd.pref);
        cg_b_s(" = ");
        cg_b_str(cg_top(rd.stk));
        cg_b_s(";\n");
        cg_bump(rd.stk, cg_str_i64(cg_prefix_bytes(rd.ls)));
    }
    rd.elems = cg_t();
    cg_b_ind();
    cg_b_s("uint8_t *");
    cg_b_str(rd.elems);
    cg_b_s(" = ");
    cg_b_str(cg_top(rd.stk));
    cg_b_s(";\n");
    return rd;
}

fn cg_close_rz_dest(rd: CgRzDest, count: CgStr) {
    if rd.pref.len > 0 {
        cg_emit_prefix_patch(rd.pref, rd.ls, rd.stk, count, rd.elems);
    } else {
        cg_b_ind();
        cg_b_str(rd.lenlv);
        cg_b_s(" = ");
        cg_b_str(count);
        cg_b_s(";\n");
    }
}

recursive fn cg_emit_bytes_of(call_nid: u32, ab: i64, fileidx: i32, line: u32) -> CgStr {
    cg_emit_le_check(fileidx, line);
    let src, sz = cg_payload_of(g_cg_b_u32[ab]);
    let sv = cg_t();
    cg_b_ind();
    cg_b_str(cg_ct0(tc_get_node_ty(call_nid)));
    cg_b_c(' ');
    cg_b_str(sv);
    cg_b_s(" = { (uint8_t *)");
    cg_b_str(src);
    cg_b_s(", ");
    cg_b_str(sz);
    cg_b_s(" };\n");
    return sv;
}

// A singleton image contains exactly its element's bytes. Only borrow a
// stable identifier until the fresh frame has copied it. Appends can alias.
recursive fn cg_frame_payload(nid: u32, acnt: i64) -> CgStr, CgStr {
    let n = g_ast_nodes[nid as i64];
    if acnt != 1 || n.kind != NK_ARRAYLIT || n.b != 1 || (n.flags & (NF_FLAG0 | NF_FLAG1)) != 0 {
        return cg_payload_of(nid);
    }
    let item = g_ast_node_ids[n.a as i64];
    if g_ast_nodes[item as i64].kind != NK_CALL || g_tc_nbi[item as i64] != B_COPY {
        return cg_payload_of(nid);
    }
    let id = cg_call_first_arg(item);
    let elem = g_ast_types[tc_get_node_ty(nid) as i64].sub;
    if id == NO_ID || g_ast_nodes[id as i64].kind != NK_IDENT || g_tc_nsym[id as i64] == NO_ID ||
       elem == NO_ID || g_ast_types[elem as i64].kind != TY_STRUCT || cg_cls(elem) != SC_VARIABLE ||
       cg_has_rel_ref_any(elem) || tc_get_node_ty(id) != elem {
        return cg_payload_of(nid);
    }
    let lv = cg_gen_loc(id);
    if lv.t != elem || lv.val { return cg_payload_of(nid); }
    let sz = cg_snapshot(g_tc_prim_ints[IS_I64 as i64], cg_size_x(elem, lv.s));
    return lv.s, sz;
}

recursive fn cg_emit_to_bytes(ab: i64, acnt: i64, d0: CgDst, fileidx: i32, line: u32,
                              out_rets: CgStr[>..<]&) {
    cg_emit_le_check(fileidx, line);
    let src, sz = cg_frame_payload(g_cg_b_u32[ab], acnt);
    let pfx = cg_t();
    let pn = cg_t();
    cg_b_ind();
    cg_b_s("uint8_t ");
    cg_b_str(pfx);
    cg_b_s("[10];\n");
    cg_b_ind();
    cg_b_s("int64_t ");
    cg_b_str(pn);
    cg_b_s(" = k_uleb_write(");
    cg_b_str(pfx);
    cg_b_s(", (uint64_t)");
    cg_b_str(sz);
    cg_b_s(");\n");
    if acnt > 1 {
        let out = cg_recv_loc(g_cg_b_u32[ab + 1]);
        cg_append_bytes(out, pfx, pn, fileidx, line);
        cg_append_bytes(out, src, sz, fileidx, line);
        return;
    }
    let rd = cg_open_rz_dest(cg_grow_u8(), d0, fileidx, line, "to_bytes");
    cg_room(rd.stk, pn);
    cg_b_ind();
    cg_b_s("K_MEMCPY(");
    cg_b_str(cg_top(rd.stk));
    cg_b_s(", ");
    cg_b_str(pfx);
    cg_b_s(", (size_t)");
    cg_b_str(pn);
    cg_b_s(");\n");
    cg_bump(rd.stk, pn);
    cg_room(rd.stk, sz);
    cg_b_ind();
    cg_b_s(cg_copy_fn());
    cg_b_c('(');
    cg_b_str(cg_top(rd.stk));
    cg_b_s(", ");
    cg_b_str(src);
    cg_b_s(", (size_t)");
    cg_b_str(sz);
    cg_b_s(");\n");
    cg_bump(rd.stk, sz);
    let tot = cg_t();
    cg_b_ind();
    cg_b_s("int64_t ");
    cg_b_str(tot);
    cg_b_s(" = ");
    cg_b_str(pn);
    cg_b_s(" + ");
    cg_b_str(sz);
    cg_b_s(";\n");
    cg_close_rz_dest(rd, tot);
    if rd.hdr.len > 0 { out_rets.push(rd.hdr); }
}

recursive fn cg_emit_from_bytes(call_nid: u32, ab: i64, d0: CgDst,
                                fileidx: i32, line: u32, out_rets: CgStr[>..<]&) {
    cg_emit_le_check(fileidx, line);
    let tid = cg_call_ret_type(call_nid, 0);
    let elem = g_ast_types[tid as i64].sub;
    let sl = cg_gen_pure(g_cg_b_u32[ab]);
    let vf = cg_verify_fn(elem);
    let fixed = cg_is_fix(elem);
    let pay = cg_t();
    let pn = cg_t();
    let ok = cg_t();
    let uv = cg_t();
    let kv = cg_t();
    cg_b_ind();
    cg_b_s("const uint8_t *");
    cg_b_str(pay);
    cg_b_s(" = ");
    cg_b_str(sl);
    cg_b_s(".data;\n");
    cg_b_ind();
    cg_b_s("int64_t ");
    cg_b_str(pn);
    cg_b_s(" = 0;\n");
    cg_b_ind();
    cg_b_s("uint8_t ");
    cg_b_str(ok);
    cg_b_s(" = 0;\n");
    cg_b_ind();
    cg_b_s("uint64_t ");
    cg_b_str(uv);
    cg_b_s(" = 0;\n");
    cg_b_ind();
    cg_b_s("int64_t ");
    cg_b_str(kv);
    cg_b_s(if fixed { " = k_uleb_check(" } else { " = k_uleb_check_image_prefix(" });
    cg_b_str(sl);
    cg_b_s(".data, ");
    cg_b_str(sl);
    if fixed {
        cg_b_s(".data + ");
        cg_b_str(sl);
    }
    cg_b_s(".len, &");
    cg_b_str(uv);
    cg_b_s(");\n");
    cg_b_ind();
    cg_b_s("if (");
    cg_b_str(kv);
    cg_b_s(" && ");
    cg_b_str(uv);
    cg_b_s(" <= (uint64_t)INT64_MAX && (int64_t)");
    cg_b_str(uv);
    cg_b_s(" == ");
    cg_b_str(sl);
    cg_b_s(".len - ");
    cg_b_str(kv);
    cg_b_s(") {\n");
    g_cg_ind += 1;
    cg_b_ind();
    cg_b_str(pay);
    cg_b_s(" += ");
    cg_b_str(kv);
    cg_b_s("; ");
    cg_b_str(pn);
    cg_b_s(" = (int64_t)");
    cg_b_str(uv);
    cg_b_s("; ");
    cg_b_str(ok);
    cg_b_s(" = 1;\n");
    g_cg_ind -= 1;
    cg_l1("}");
    var bm = cg_str_add("NULL");
    if !fixed && cg_has_rel_ref_any(elem) {
        let base, bstk = cg_bytes_temp();
        bm = base;
        let bn = cg_t();
        cg_b_ind();
        cg_b_s("int64_t ");
        cg_b_str(bn);
        cg_b_s(" = (");
        cg_b_str(pn);
        cg_b_s(" + 7) / 8;\n");
        cg_b_ind();
        cg_b_s("if (");
        cg_b_str(bn);
        cg_b_s(" > K_BM_MAX) { ");
        cg_b_str(bn);
        cg_b_s(" = 0; ");
        cg_b_str(ok);
        cg_b_s(" = 0; }\n");
        cg_room(bstk, bn);
        cg_b_ind();
        cg_b_s("K_MEMZERO(");
        cg_b_str(bm);
        cg_b_s(", (size_t)");
        cg_b_str(bn);
        cg_b_s(");\n");
        cg_bump(bstk, bn);
    }
    let cnt = cg_t();
    let gb = g_cg_b_u32_2.len;
    g_cg_ty_seen_ep += 1;
    cg_named_arrays_in(elem, g_cg_ty_seen_ep, false, g_cg_b_u32_2);
    if g_cg_b_u32_2.len > gb {
        cg_mark_flush_all();
        g_cg_b_u32_2.pop_n(g_cg_b_u32_2.len - gb);
    }
    cg_b_ind();
    cg_b_s("int64_t ");
    cg_b_str(cnt);
    cg_b_s(" = ");
    cg_b_str(ok);
    cg_b_s(" ? ");
    cg_b_str(vf);
    cg_b_c('(');
    cg_b_str(pay);
    cg_b_s(", ");
    cg_b_str(pn);
    cg_b_s(", ");
    cg_b_str(bm);
    cg_b_s(") : -1;\n");
    cg_b_ind();
    cg_b_str(ok);
    cg_b_s(" = ");
    cg_b_str(cnt);
    cg_b_s(" >= 0;\n");
    let rd = cg_open_rz_dest(tid, d0, fileidx, line, "from_bytes");
    cg_b_ind();
    cg_b_s("if (");
    cg_b_str(ok);
    cg_b_s(") {\n");
    g_cg_ind += 1;
    cg_room(rd.stk, pn);
    cg_b_ind();
    cg_b_s("K_MEMCPY(");
    cg_b_str(cg_top(rd.stk));
    cg_b_s(", ");
    cg_b_str(pay);
    cg_b_s(", (size_t)");
    cg_b_str(pn);
    cg_b_s(");\n");
    cg_bump(rd.stk, pn);
    g_cg_ind -= 1;
    cg_l1("}");
    let coff = cg_str_begin();
    cg_str_push_c('(');
    cg_str_push_str(ok);
    cg_str_push_s(" ? ");
    cg_str_push_str(cnt);
    cg_str_push_s(" : 0)");
    cg_close_rz_dest(rd, cg_str_end(coff));
    out_rets.push(rd.hdr);
    out_rets.push(ok);
}

recursive fn cg_emit_bounded_print(call_nid: u32, args_base: i64, count: i64) -> bool {
    // Bound native scratch even for a print inside a recursive function.
    if count > 16 { return false; }
    var literal_bytes: i64 = 0;
    var scalars: i64 = 0;
    for i in count {
        let arg = g_cg_b_u32[args_base + i];
        let tid = tc_get_node_ty(arg);
        let arg_node = g_ast_nodes[arg as i64];
        if !cg_simple_text(call_nid, arg, tid) { return false; }
        if arg_node.kind == NK_STRLIT {
            literal_bytes += ast_str(arg_node.text).len;
            if literal_bytes > 256 { return false; }
        } else {
            let kind = g_ast_types[tid as i64].kind;
            if kind != TY_INT && kind != TY_FLT && kind != TY_BOOL { return false; }
            if g_cg_tf_active && cg_contains_task_await(arg) { return false; }
            scalars += 1;
        }
    }

    let buffer = cg_t();
    let len = cg_t();
    let tail = cg_cat_str_s_str(buffer, " + ", len);
    cg_l1("{");
    g_cg_ind += 1;
    cg_b_ind();
    cg_b_s("uint8_t "); cg_b_str(buffer); cg_b_c('[');
    cg_b_i64(literal_bytes + 1);
    if scalars > 0 { cg_b_s(" + "); cg_b_i64(scalars); cg_b_s(" * K_FMT_MAX"); }
    cg_b_s("];\n");
    cg_b_ind();
    cg_b_s("int64_t "); cg_b_str(len); cg_b_s(" = 0;\n");
    for i in count {
        let arg = g_cg_b_u32[args_base + i];
        let arg_node = g_ast_nodes[arg as i64];
        if arg_node.kind == NK_STRLIT {
            let text = ast_str(arg_node.text);
            if text.len == 0 { continue; }
            let bytes = cg_str_raw(text);
            cg_b_ind();
            cg_b_s("K_MEMCPY("); cg_b_str(tail); cg_b_s(", ");
            cg_b_str(bytes); cg_b_s(", "); cg_b_i64(text.len); cg_b_s(");\n");
            cg_b_ind();
            cg_b_str(len); cg_b_s(" += "); cg_b_i64(text.len); cg_b_s(";\n");
        } else {
            let formatted = cg_fmt_call(arg, tail);
            cg_b_ind();
            cg_b_str(len); cg_b_s(" += "); cg_b_str(formatted); cg_b_s(";\n");
        }
    }
    cg_b_ind();
    cg_b_str(buffer); cg_b_c('['); cg_b_str(len); cg_b_s("++] = '\\n';\n");
    cg_b_ind();
    cg_b_s("k_out_bytes("); cg_b_str(buffer); cg_b_s(", "); cg_b_str(len); cg_b_s(");\n");
    g_cg_ind -= 1;
    cg_l1("}");
    return true;
}

recursive fn cg_emit_builtin(call_nid: u32, d0: CgDst, out_rets: CgStr[>..<]&) {
    let n = g_ast_nodes[call_nid as i64];
    let ab = g_cg_b_u32.len;
    bce_call_push_argnodes(call_nid, g_cg_b_u32);
    let acnt = g_cg_b_u32.len - ab;
    defer { if g_cg_b_u32.len > ab { g_cg_b_u32.pop_n(g_cg_b_u32.len - ab); } }
    let bi = g_tc_nbi[call_nid as i64];
    let fi = n.fileidx;
    let ln = n.line;

    if bi == B_PRINT {
        // These targets commit a whole data stack even for a short line.
        if g_cg_opts.checked_data_stacks && cg_emit_bounded_print(call_nid, ab, acnt) { return; }
        let can_susp = g_cg_tf_active && acnt == 1 && cg_contains_task_await(g_cg_b_u32[ab]);
        var val_loc = CgLoc {};
        if can_susp { val_loc = cg_rendered_loc(g_cg_b_u32[ab]); }
        var b = cg_temp_builder();
        if can_susp {
            let a0 = g_cg_b_u32[ab];
            let fo, fl = cg_fmt_arg_range(call_nid, a0);
            cg_render_loc(b, val_loc, tc_get_node_ty(a0), false, call_nid, fo, fl, fi, ln);
        } else {
            var i: i64 = 0;
            while i < acnt {
                cg_emit_format_into(b, g_cg_b_u32[ab + i], fi, ln, call_nid);
                i += 1;
            }
        }
        cg_render_lit(b, "\n");
        cg_b_ind();
        cg_b_s("k_out_bytes(");
        cg_b_str(b.hdr);
        cg_b_s(".base, ");
        cg_b_str(b.hdr);
        cg_b_s(".len);\n");
        return;
    }
    if bi == B_STR {
        cg_emit_str(call_nid, ab, acnt, d0, fi, ln, out_rets);
        return;
    }
    if bi == B_FORMAT {
        let lv = cg_recv_loc(g_cg_b_u32[ab]);
        var i: i64 = 1;
        while i < acnt {
            cg_emit_format_into(lv, g_cg_b_u32[ab + i], fi, ln, call_nid);
            i += 1;
        }
        return;
    }
    if bi == B_PROVE || bi == B_ENSURE {
        return; // Compile-time only BCE check; zero runtime code.
    }
    if bi == B_REQUIRE && call_nid < g_bce_nobc.len && g_bce_nobc[call_nid as i64] != 0 {
        return; // Statically proved precondition; zero runtime code.
    }
    if bi == B_ASSERT || bi == B_REQUIRE {
        let a0 = g_cg_b_u32[ab];
        if cg_branch_chain(a0) {
            let ok = cg_lbl();
            cg_gen_branch(a0, true, ok, -1);
            cg_b_ind();
            cg_b_s("k_abort(K_E_ASSERT, ");
            cg_b_str(cg_loc_args(fi, ln));
            cg_b_s(");\n");
            cg_b_ind();
            cg_b_str(ok);
            cg_b_s(":;\n");
            return;
        }
        let x = cg_gen_truth(a0);
        cg_b_ind();
        cg_b_s("if (!(");
        cg_b_str(x);
        cg_b_s(")) k_abort(K_E_ASSERT, ");
        cg_b_str(cg_loc_args(fi, ln));
        cg_b_s(");\n");
        return;
    }
    if bi == B_ABORT {
        let x = cg_gen_pure(g_cg_b_u32[ab]);
        cg_b_ind();
        cg_b_s("k_abort_msg(");
        cg_b_str(x);
        cg_b_s(".data, ");
        cg_b_str(x);
        cg_b_s(".len, ");
        cg_b_str(cg_loc_args(fi, ln));
        cg_b_s(");\n");
        return;
    }
    if bi == B_EXIT {
        let x = cg_gen_x(g_cg_b_u32[ab]);
        cg_b_ind();
        cg_b_s("k_runtime_exit(");
        cg_b_str(x);
        cg_b_s(");\n");
        return;
    }
    if bi == B_COPY {
        let ct = tc_get_node_ty(call_nid);
        if g_ast_types[ct as i64].kind != TY_SLICE {
            out_rets.push(cg_load_loc(cg_gen_loc(g_cg_b_u32[ab]), ct, fi, ln));
            return;
        }
        var raw_t = tc_get_node_ty(g_cg_b_u32[ab]);
        if raw_t != NO_ID && g_ast_types[raw_t as i64].kind == TY_REF { raw_t = g_ast_types[raw_t as i64].sub; }
        g_tc_nty[call_nid as i64] = raw_t;
        let lv = cg_gen_loc(call_nid);
        g_tc_nty[call_nid as i64] = ct;
        out_rets.push(cg_load_loc(lv, ct, fi, ln));
        return;
    }
    if bi == B_MOVE_FROM {
        let dst = cg_array_view(cg_recv_loc(g_cg_b_u32[ab]), false);
        let base = cg_t();
        let count = cg_t();
        cg_b_ind();
        cg_b_s("uint8_t *");
        cg_b_str(base);
        cg_b_s(" = (uint8_t *)(");
        cg_b_str(dst.elems);
        cg_b_s(");\n");
        cg_b_ind();
        cg_b_s("int64_t ");
        cg_b_str(count);
        cg_b_s(" = ");
        cg_b_str(dst.len);
        cg_b_s(";\n");
        let src = cg_gen_pure(g_cg_b_u32[ab + 1]);
        cg_b_ind();
        cg_b_s("if (");
        cg_b_str(count);
        cg_b_s(" != ");
        cg_b_str(src);
        cg_b_s(".len) k_abort_msg((const uint8_t *)\"move_from lengths differ\", sizeof(\"move_from lengths differ\") - 1, ");
        cg_b_str(cg_loc_args(fi, ln));
        cg_b_s(");\n");
        let sz = cg_fixed_size(dst.elem);
        if sz > 0 {
            cg_b_ind();
            cg_b_s("if (");
            cg_b_str(count);
            cg_b_s(") k_memmove(");
            cg_b_str(base);
            cg_b_s(", ");
            cg_b_str(src);
            cg_b_s(".data, (size_t)");
            cg_b_str(count);
            cg_b_s(" * ");
            cg_b_i64(sz);
            cg_b_s(");\n");
        }
        return;
    }
    if bi == B_TO_BYTES { cg_emit_to_bytes(ab, acnt, d0, fi, ln, out_rets); return; }
    if bi == B_BYTES_OF { out_rets.push(cg_emit_bytes_of(call_nid, ab, fi, ln)); return; }
    if bi == B_FROM_BYTES { cg_emit_from_bytes(call_nid, ab, d0, fi, ln, out_rets); return; }
    if bi == B_DEFAULT {
        let tid = cg_call_ret_type(call_nid, 0);
        if tid != NO_ID && g_ast_types[tid as i64].kind == TY_REF && !cg_is_resz(g_ast_types[tid as i64].sub) {
            out_rets.push(cg_str_add("NULL"));
            return;
        }
        let tv = cg_fixed_local(tid, cg_t(), CgStr {}, false, NO_ID);
        let dinit = bce_call_defaultinit(call_nid);
        if !cg_has_field_defaults(tid) || dinit == NO_ID {
            cg_emit_default_into(tv, tid);
        } else if g_ast_types[tid as i64].kind == TY_ARRAY {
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
            cg_push_sc(CG_SC_PLAIN);
            cg_gen_any(dinit, CgDst {
                k: DK_LVALUE,
                s: cg_cat_sc(cg_cat_str_s_str(tv, ".e[", iv), "]"),
                t: g_ast_types[tid as i64].sub,
            });
            cg_pop_sc();
            g_cg_ind -= 1;
            cg_l1("}");
        } else {
            cg_gen_any(dinit, CgDst { k: DK_LVALUE, s: tv, t: tid });
        }
        out_rets.push(tv);
        return;
    }
    if bi == B_HARDWARE_THREADS { out_rets.push(cg_str_add("k_hardware_threads()")); return; }
    if bi == B_FILE {
        let path = if fi >= 0 && fi < g_prog_files.len { ast_str(g_prog_files[fi as i64].path) } else { "?" };
        var sl: i64 = -1;
        var si: i64 = 0;
        while si < path.len {
            if path[si] == '/' || path[si] == '\\' { sl = si; }
            si += 1;
        }
        let name = if sl >= 0 { path[(sl + 1)..path.len] } else { path };
        let tv = cg_t();
        cg_b_ind();
        cg_b_str(cg_ct0(tc_get_node_ty(call_nid)));
        cg_b_c(' ');
        cg_b_str(tv);
        cg_b_s(" = { ");
        cg_b_str(cg_str_raw(name));
        cg_b_s(", ");
        cg_b_i64(name.len);
        cg_b_s(" };\n");
        out_rets.push(tv);
        return;
    }
    if bi == B_LINE { out_rets.push(cg_str_i64(ln)); return; }
    if bi == B_EMBED_FILE || bi == B_EMBED_SHADER {
        let bid = g_tc_naux[call_nid as i64];
        let b = if bid < g_tc_blobs.len { g_tc_blobs[bid as i64] } else { TcBlob {} };
        let data = g_tc_blob_bytes[(b.off as i64)..((b.off + b.len) as i64)];
        let tv = cg_t();
        cg_b_ind();
        cg_b_str(cg_ct0(tc_get_node_ty(call_nid)));
        cg_b_c(' ');
        cg_b_str(tv);
        cg_b_s(" = { ");
        cg_b_str(cg_blob_raw(data));
        cg_b_s(", ");
        cg_b_i64(data.len);
        cg_b_s(" };\n");
        out_rets.push(tv);
        return;
    }
    if bi == B_THREAD_WAIT {
        g_cg_usesthreads = true;
        let tv = cg_t();
        let id = cg_gen_x(g_cg_b_u32[ab]);
        if acnt == 1 {
            cg_b_ind();
            cg_b_s("uint8_t ");
            cg_b_str(tv);
            cg_b_s(" = k_thread_wait(");
            cg_b_str(id);
            cg_b_s(", NULL, NULL, ");
            cg_b_str(cg_loc_args(fi, ln));
            cg_b_s(");\n");
            out_rets.push(tv);
            return;
        }
        let mv = cg_t();
        let nv = cg_t();
        cg_b_ind();
        cg_b_s("uint8_t *");
        cg_b_str(mv);
        cg_b_s(";\n");
        cg_b_ind();
        cg_b_s("int64_t ");
        cg_b_str(nv);
        cg_b_s(";\n");
        cg_b_ind();
        cg_b_s("uint8_t ");
        cg_b_str(tv);
        cg_b_s(" = k_thread_wait(");
        cg_b_str(id);
        cg_b_s(", &");
        cg_b_str(mv);
        cg_b_s(", &");
        cg_b_str(nv);
        cg_b_s(", ");
        cg_b_str(cg_loc_args(fi, ln));
        cg_b_s(");\n");
        cg_b_ind();
        cg_b_s("if (");
        cg_b_str(mv);
        cg_b_s(") {\n");
        g_cg_ind += 1;
        cg_append_bytes(cg_recv_loc(g_cg_b_u32[ab + 1]), mv, nv, fi, ln);
        cg_b_ind();
        cg_b_s("k_free_msg(");
        cg_b_str(mv);
        cg_b_s(");\n");
        g_cg_ind -= 1;
        cg_l1("}");
        out_rets.push(tv);
        return;
    }
    if bi == B_THREAD_SPAWN || bi == B_THREAD_SPAWN_CONTAINED {
        out_rets.push(cg_emit_thread_spawn(call_nid, ab));
        return;
    }
    if bi == B_C_FN_PTR {
        g_cg_has_cfnptr = true;
        let esp = g_tc_nsym[call_nid as i64];
        let esf = g_ast_fns[g_tc_specs[esp as i64].fn_id as i64];
        out_rets.push(cg_cat_s_str_s("((uint64_t)(uintptr_t)&", cg_str_from_ast(esf.cname), ")"));
        return;
    }
    if bi == B_QPUT {
        let a0 = g_cg_b_u32[ab];
        let tid = tc_get_node_ty(a0);
        let q = cg_queue_for(tid);
        let ok = cg_t();
        if cg_is_resz(tid) {
            var src = cg_gen_loc(a0);
            if g_ast_types[src.t as i64].kind == TY_REF { cg_deref_loc(src); }
            let base, stk = cg_bytes_temp();
            cg_emit_rz_image(src, tid, stk, fi, ln);
            let top = cg_top(stk);
            cg_b_ind();
            cg_b_s("uint8_t ");
            cg_b_str(ok);
            cg_b_s(" = k_qput(&");
            cg_b_str(q);
            cg_b_s(", ");
            cg_b_str(base);
            cg_b_s(", ");
            cg_b_str(top);
            cg_b_s(" - ");
            cg_b_str(base);
            cg_b_s(");\n");
        } else if cg_is_bytes_t(tid) {
            let p = cg_gen_ptr(a0);
            let sx = cg_size_x(tid, p);
            cg_b_ind();
            cg_b_s("uint8_t ");
            cg_b_str(ok);
            cg_b_s(" = k_qput(&");
            cg_b_str(q);
            cg_b_s(", ");
            cg_b_str(p);
            cg_b_s(", ");
            cg_b_str(sx);
            cg_b_s(");\n");
        } else {
            let tv = cg_fixed_local(tid, cg_t(), cg_gen_x(a0), false, NO_ID);
            cg_b_ind();
            cg_b_s("uint8_t ");
            cg_b_str(ok);
            cg_b_s(" = k_qput(&");
            cg_b_str(q);
            cg_b_s(", &");
            cg_b_str(tv);
            cg_b_s(", ");
            cg_b_i64(cg_fixed_size(tid));
            cg_b_s(");\n");
        }
        out_rets.push(ok);
        return;
    }
    if bi == B_QLIMIT {
        let q = cg_queue_for(g_tc_naux[call_nid as i64]);
        let xv = cg_gen_x(g_cg_b_u32[ab]);
        cg_b_ind();
        cg_b_s("k_qlimit(&");
        cg_b_str(q);
        cg_b_s(", ");
        cg_b_str(xv);
        cg_b_s(", ");
        cg_b_str(cg_loc_args(fi, ln));
        cg_b_s(");\n");
        return;
    }
    if bi == B_QGET || bi == B_QPOLL {
        let tid = tc_get_node_ty(call_nid);
        let q = cg_queue_for(tid);
        let nn = cg_t();
        let poll = bi == B_QPOLL || acnt >= 1;
        cg_b_ind();
        cg_b_s("k_qnode *");
        cg_b_str(nn);
        if bi == B_QPOLL {
            cg_b_s(" = k_qpoll(&");
            cg_b_str(q);
            cg_b_s(");\n");
        } else if poll {
            let ms = cg_gen_x(g_cg_b_u32[ab]);
            cg_b_s(" = k_qwait(&");
            cg_b_str(q);
            cg_b_s(", ");
            cg_b_str(ms);
            cg_b_s(");\n");
        } else {
            cg_b_s(" = k_qget(&");
            cg_b_str(q);
            cg_b_s(");\n");
        }
        var got = CgStr {};
        if poll {
            got = cg_t();
            cg_b_ind();
            cg_b_s("uint8_t ");
            cg_b_str(got);
            cg_b_s(" = ");
            cg_b_str(nn);
            cg_b_s(" != NULL;\n");
        }
        if cg_is_resz(tid) {
            cg_emit_core_types();
            var stk = if d0.k == DK_STACK && d0.lenlv.len > 0 { d0.s } else { CgStr {} };
            var lenlv = if d0.k == DK_STACK { d0.lenlv } else { CgStr {} };
            var hv = CgStr {};
            if stk.len == 0 {
                let h, s2 = cg_rz_temp(tid);
                hv = h;
                stk = s2;
                lenlv = cg_rz_len_lv(tid, hv);
            }
            let fo = cg_is_frame_obj(tid);
            let cnt = if fo { cg_cat_sc(cg_fo_tail_hdr(tid, lenlv), ".len") } else { lenlv };
            var image = cg_cat_s_str_s("(uint8_t *)(", nn, " + 1) + 8");
            var rem_n = cg_cat_s_str_s("(", nn, "->size - 8)");
            if fo {
                cg_b_ind();
                cg_b_s("K_MEMZERO(&");
                cg_b_str(lenlv);
                cg_b_s(", sizeof(");
                cg_b_str(lenlv);
                cg_b_s("));\n");
                cg_b_ind();
                cg_b_str(cg_fo_tail_hdr(tid, lenlv));
                cg_b_s(".base = ");
                cg_b_str(cg_top(stk));
                cg_b_s(";\n");
            } else if poll {
                cg_b_ind();
                cg_b_str(lenlv);
                cg_b_s(" = 0;\n");
            }
            cg_b_ind();
            if poll { cg_b_s("if ("); cg_b_str(nn); cg_b_s(") {\n"); } else { cg_b_s("{\n"); }
            g_cg_ind += 1;
            if fo {
                let pre = cg_fo_prefix_size(tid);
                cg_b_ind();
                cg_b_s("K_MEMCPY(&");
                cg_b_str(lenlv);
                cg_b_s(", ");
                cg_b_str(image);
                cg_b_s(", ");
                cg_b_str(pre);
                cg_b_s(");\n");
                image = cg_cat_str_s_str(image, " + ", pre);
                let roff = cg_str_begin();
                cg_str_push_c('(');
                cg_str_push_str(nn);
                cg_str_push_s("->size - 8 - ");
                cg_str_push_str(pre);
                cg_str_push_c(')');
                rem_n = cg_str_end(roff);
            }
            cg_b_ind();
            cg_b_str(cnt);
            cg_b_s(" = *(k_i64 *)(");
            cg_b_str(nn);
            cg_b_s(" + 1);\n");
            cg_b_ind();
            cg_b_s("K_MEMCPY(");
            cg_b_str(cg_top(stk));
            cg_b_s(", ");
            cg_b_str(image);
            cg_b_s(", (size_t)");
            cg_b_str(rem_n);
            cg_b_s(");\n");
            cg_bump(stk, rem_n);
            cg_b_ind();
            cg_b_s("free(");
            cg_b_str(nn);
            cg_b_s(");\n");
            g_cg_ind -= 1;
            cg_l1("}");
            out_rets.push(hv);
            if poll { out_rets.push(got); }
            return;
        }
        if cg_is_bytes_t(tid) {
            var stk = if d0.k == DK_STACK { d0.s } else { CgStr {} };
            let base = cg_t();
            if stk.len == 0 {
                stk = cg_alloc_stk(false);
                cg_b_ind();
                cg_b_s("uint8_t *");
                cg_b_str(base);
                cg_b_s(" = ");
                cg_b_str(cg_top(stk));
                cg_b_s(";\n");
                cg_save_base(false, stk, base, NO_ID, false);
            } else {
                cg_b_ind();
                cg_b_s("uint8_t *");
                cg_b_str(base);
                cg_b_s(" = ");
                cg_b_str(cg_top(stk));
                cg_b_s(";\n");
            }
            cg_b_ind();
            if poll { cg_b_s("if ("); cg_b_str(nn); cg_b_s(") {\n"); } else { cg_b_s("{\n"); }
            g_cg_ind += 1;
            cg_b_ind();
            cg_b_s("K_MEMCPY(");
            cg_b_str(cg_top(stk));
            cg_b_s(", ");
            cg_b_str(nn);
            cg_b_s(" + 1, (size_t)");
            cg_b_str(nn);
            cg_b_s("->size);\n");
            cg_bump(stk, cg_cat_sc(nn, "->size"));
            cg_b_ind();
            cg_b_s("free(");
            cg_b_str(nn);
            cg_b_s(");\n");
            g_cg_ind -= 1;
            if poll {
                cg_l1("} else {");
                g_cg_ind += 1;
                let mb = cg_min_bytes(tid, true);
                cg_b_ind();
                cg_b_s("K_MEMZERO(");
                cg_b_str(cg_top(stk));
                cg_b_s(", ");
                cg_b_i64(mb);
                cg_b_s(");\n");
                cg_bump(stk, cg_str_i64(mb));
                g_cg_ind -= 1;
            }
            cg_l1("}");
            out_rets.push(base);
            if poll { out_rets.push(got); }
            return;
        }
        let tv = cg_fixed_local(tid, cg_t(), CgStr {}, false, NO_ID);
        if cg_fixed_size(tid) == 0 {
            cg_b_ind();
            cg_b_s("K_MEMZERO(&");
            cg_b_str(tv);
            cg_b_s(", sizeof(");
            cg_b_str(tv);
            cg_b_s("));\n");
            cg_b_ind();
            cg_b_s("free(");
            cg_b_str(nn);
            cg_b_s(");\n");
        } else if poll {
            cg_b_ind();
            cg_b_s("K_MEMZERO(&");
            cg_b_str(tv);
            cg_b_s(", sizeof(");
            cg_b_str(tv);
            cg_b_s("));\n");
            cg_b_ind();
            cg_b_s("if (");
            cg_b_str(nn);
            cg_b_s(") { K_MEMCPY(&");
            cg_b_str(tv);
            cg_b_s(", ");
            cg_b_str(nn);
            cg_b_s(" + 1, sizeof(");
            cg_b_str(tv);
            cg_b_s(")); free(");
            cg_b_str(nn);
            cg_b_s("); }\n");
        } else {
            cg_b_ind();
            cg_b_s("K_MEMCPY(&");
            cg_b_str(tv);
            cg_b_s(", ");
            cg_b_str(nn);
            cg_b_s(" + 1, sizeof(");
            cg_b_str(tv);
            cg_b_s("));\n");
            cg_b_ind();
            cg_b_s("free(");
            cg_b_str(nn);
            cg_b_s(");\n");
        }
        out_rets.push(tv);
        if poll { out_rets.push(got); }
        return;
    }
    if bi == B_PUSH { out_rets.push(cg_emit_push(ab, fi, ln)); return; }
    if bi == B_APPEND { cg_emit_append(ab, fi, ln); return; }
    if bi == B_INDEX_OF {
        let lv = cg_recv_loc(g_cg_b_u32[ab]);
        let v = cg_array_view(lv, false);
        let rx = cg_gen_x(g_cg_b_u32[ab + 1]);
        let esz = cg_fixed_size(v.elem);
        let off = cg_str_begin();
        if esz == 0 {
            cg_str_push_s("((void)(");
            cg_str_push_str(rx);
            cg_str_push_s("), (int64_t)0)");
        } else {
            cg_str_push_s("(((uint8_t *)(");
            cg_str_push_str(rx);
            cg_str_push_s(") - (uint8_t *)(");
            cg_str_push_str(v.elems);
            cg_str_push_s(")) / ");
            cg_str_push_i64(esz);
            cg_str_push_c(')');
        }
        out_rets.push(cg_str_end(off));
        return;
    }
    if bi == B_CHECK_LENGTH {
        let lv = cg_recv_loc(g_cg_b_u32[ab]);
        let v = cg_array_view(lv, false);
        let msg = if acnt > 2 { g_cg_b_u32[ab + 2] } else { NO_ID };
        out_rets.push(cg_slice_len(g_cg_b_u32[ab + 1], v.elem, fi, ln, "K_E_ARRAYLEN", msg));
        return;
    }
    if bi == B_RANGE_INDEX {
        let lv = cg_recv_loc(g_cg_b_u32[ab]);
        let v = cg_array_view(lv, false);
        let sv = cg_gen_pure(g_cg_b_u32[ab + 1]);
        let esz = cg_fixed_size(v.elem);
        let msg = if acnt > 2 { g_cg_b_u32[ab + 2] } else { NO_ID };
        let fail_s = cg_fail_call("K_E_ARRAYSLICE", msg, fi, ln);
        let iv = cg_t();
        cg_b_ind();
        cg_b_s("int64_t ");
        cg_b_str(iv);
        cg_b_s(" = 0;\n");
        if esz == 0 {
            cg_b_ind();
            cg_b_s("if ((uint64_t)");
            cg_b_str(sv);
            cg_b_s(".len > (uint64_t)(");
            cg_b_str(v.len);
            cg_b_s(")) ");
            cg_b_str(fail_s);
            cg_b_s(";\n");
        } else if (g_tc_nflags[call_nid as i64] & TCNF_POOLCHECK) == 0 {
            cg_b_ind();
            cg_b_s("if (");
            cg_b_str(sv);
            cg_b_s(".len) ");
            cg_b_str(iv);
            cg_b_s(" = ((uint8_t *)");
            cg_b_str(sv);
            cg_b_s(".data - (uint8_t *)(");
            cg_b_str(v.elems);
            cg_b_s(")) / ");
            cg_b_i64(esz);
            cg_b_s(";\n");
        } else {
            cg_b_ind();
            cg_b_s("if (");
            cg_b_str(sv);
            cg_b_s(".len) {\n");
            g_cg_ind += 1;
            let off = cg_t();
            cg_b_ind();
            cg_b_s("uint64_t ");
            cg_b_str(off);
            cg_b_s(" = (uint64_t)((uintptr_t)");
            cg_b_str(sv);
            cg_b_s(".data - (uintptr_t)(");
            cg_b_str(v.elems);
            cg_b_s("));\n");
            cg_b_ind();
            cg_b_s("if (");
            cg_b_str(off);
            cg_b_s(" % ");
            cg_b_i64(esz);
            cg_b_s(" || ");
            cg_b_str(off);
            cg_b_s(" / ");
            cg_b_i64(esz);
            cg_b_s(" >= (uint64_t)(");
            cg_b_str(v.len);
            cg_b_s(") || (uint64_t)");
            cg_b_str(sv);
            cg_b_s(".len > (uint64_t)(");
            cg_b_str(v.len);
            cg_b_s(") - ");
            cg_b_str(off);
            cg_b_s(" / ");
            cg_b_i64(esz);
            cg_b_s(") ");
            cg_b_str(fail_s);
            cg_b_s(";\n");
            cg_b_ind();
            cg_b_str(iv);
            cg_b_s(" = (int64_t)(");
            cg_b_str(off);
            cg_b_s(" / ");
            cg_b_i64(esz);
            cg_b_s(");\n");
            g_cg_ind -= 1;
            cg_l1("}");
        }
        out_rets.push(iv);
        return;
    }
    if bi == B_POP {
        let lv = cg_recv_loc(g_cg_b_u32[ab]);
        let v = cg_array_view(lv, false);
        let elem = v.elem;
        let esz = cg_fixed_size(elem);
        let ak = g_ast_types[lv.t as i64].akind;
        let nobc = cg_node_nobc(call_nid);
        var at = CgStr {};
        if ak == AK_GROWSHRINK || ak == AK_GROW {
            cg_note_len(lv.stk, v.lenlv, lv.lenroot);
            if !nobc {
                cg_b_ind();
                cg_b_s("if (");
                cg_b_str(v.len);
                cg_b_s(" <= 0) k_abort(K_E_POP, ");
                cg_b_str(cg_loc_args(fi, ln));
                cg_b_s(");\n");
            }
            cg_check_task_array_shrink(lv, fi, ln, CgStr {});
            cg_b_ind();
            cg_b_str(v.lenlv);
            cg_b_s("--;\n");
            cg_b_ind();
            cg_b_str(cg_top_w(lv.stk));
            cg_b_s(" -= ");
            cg_b_i64(esz);
            cg_b_s(";\n");
            at = cg_top(lv.stk);
        } else {
            let nl = cg_t();
            cg_b_ind();
            cg_b_s("int64_t ");
            cg_b_str(nl);
            cg_b_s(" = ");
            cg_b_str(v.len);
            cg_b_s(" - 1;\n");
            if !nobc {
                cg_b_ind();
                cg_b_s("if (");
                cg_b_str(nl);
                cg_b_s(" < 0) k_abort(K_E_POP, ");
                cg_b_str(cg_loc_args(fi, ln));
                cg_b_s(");\n");
            }
            cg_check_task_array_shrink(lv, fi, ln, CgStr {});
            cg_b_ind();
            cg_b_str(v.lenlv);
            cg_b_s(" = (");
            cg_b_s(cg_len_cast(lv));
            cg_b_s(")");
            cg_b_str(nl);
            cg_b_s(";\n");
            at = cg_parens(cg_elem_addr(v, nl));
        }
        if tc_is_rel_ref(elem) {
            out_rets.push(cg_load_loc(cg_bytes_loc(at, elem, lv), tc_get_node_ty(call_nid), fi, ln));
        } else {
            let off = cg_str_begin();
            cg_str_push_s("(*(");
            cg_str_push_str(cg_ct0(elem));
            cg_str_push_s(" *)");
            cg_str_push_str(at);
            cg_str_push_c(')');
            out_rets.push(cg_str_end(off));
        }
        return;
    }
    if bi == B_POP_N {
        let lv = cg_recv_loc(g_cg_b_u32[ab]);
        let v = cg_array_view(lv, false);
        let ak = g_ast_types[lv.t as i64].akind;
        if ak != AK_LIMITED { cg_note_len(lv.stk, v.lenlv, lv.lenroot); }
        let nn = cg_gen_pure(g_cg_b_u32[ab + 1]);
        let ol = cg_t();
        cg_b_ind();
        cg_b_s("int64_t ");
        cg_b_str(ol);
        cg_b_s(" = ");
        cg_b_str(v.len);
        cg_b_s(";\n");
        cg_b_ind();
        cg_b_s("if ((uint64_t)(");
        cg_b_str(nn);
        cg_b_s(") > (uint64_t)");
        cg_b_str(ol);
        cg_b_s(") k_abort(K_E_POPN, ");
        cg_b_str(cg_loc_args(fi, ln));
        cg_b_s(");\n");
        cg_check_task_array_shrink(lv, fi, ln, nn);
        cg_b_ind();
        cg_b_str(v.lenlv);
        cg_b_s(" = (");
        cg_b_s(cg_len_cast(lv));
        cg_b_s(")(");
        cg_b_str(ol);
        cg_b_s(" - (int64_t)(");
        cg_b_str(nn);
        cg_b_s("));\n");
        if ak == AK_GROWSHRINK || ak == AK_GROW {
            cg_b_ind();
            cg_b_str(cg_top_w(lv.stk));
            cg_b_s(" -= (int64_t)(");
            cg_b_str(nn);
            cg_b_s(") * ");
            cg_b_i64(cg_fixed_size(v.elem));
            cg_b_s(";\n");
        }
        return;
    }
    if bi == B_RESIZE {
        let lv = cg_recv_loc(g_cg_b_u32[ab]);
        let v = cg_array_view(lv, false);
        let elem = v.elem;
        let esz = cg_fixed_size(elem);
        let ak = g_ast_types[lv.t as i64].akind;
        let relref = tc_is_rel_ref(elem);
        if ak != AK_LIMITED { cg_note_len(lv.stk, v.lenlv, lv.lenroot); }
        let nn = cg_gen_pure(g_cg_b_u32[ab + 1]);
        var fv = CgStr {};
        if acnt > 2 {
            if relref {
                fv = cg_t();
                let x = cg_gen_x(g_cg_b_u32[ab + 2]);
                cg_b_ind();
                cg_b_s("uint8_t *");
                cg_b_str(fv);
                cg_b_s(" = (uint8_t *)(");
                cg_b_str(x);
                cg_b_s(");\n");
            } else {
                let fnid = g_cg_b_u32[ab + 2];
                fv = if cg_needs_deref(tc_get_node_ty(fnid), elem) {
                    cg_snapshot(elem, cg_gen_xd(fnid, elem))
                } else {
                    cg_gen_pure(fnid)
                };
            }
        }
        let ol = cg_t();
        cg_b_ind();
        cg_b_s("int64_t ");
        cg_b_str(ol);
        cg_b_s(" = ");
        cg_b_str(v.len);
        cg_b_s(";\n");
        cg_b_ind();
        cg_b_s("if ((int64_t)(");
        cg_b_str(nn);
        cg_b_s(") < 0) k_abort(K_E_RESIZENEG, ");
        cg_b_str(cg_loc_args(fi, ln));
        cg_b_s(");\n");
        cg_b_ind();
        cg_b_s("if (");
        cg_b_str(nn);
        cg_b_s(" < ");
        cg_b_str(ol);
        cg_b_s(") {\n");
        g_cg_ind += 1;
        cg_check_task_array_shrink(lv, fi, ln, CgStr {});
        cg_b_ind();
        cg_b_str(v.lenlv);
        cg_b_s(" = (");
        cg_b_s(cg_len_cast(lv));
        cg_b_s(")");
        cg_b_str(nn);
        cg_b_s(";\n");
        if ak == AK_GROWSHRINK || ak == AK_GROW {
            cg_b_ind();
            cg_b_str(cg_top_w(lv.stk));
            cg_b_s(" = (uint8_t *)(");
            cg_b_str(v.elems);
            cg_b_s(") + ");
            cg_b_str(nn);
            cg_b_s(" * ");
            cg_b_i64(esz);
            cg_b_s(";\n");
        }
        g_cg_ind -= 1;
        cg_b_ind();
        cg_b_s("} else if (");
        cg_b_str(nn);
        cg_b_s(" > ");
        cg_b_str(ol);
        cg_b_s(") {\n");
        g_cg_ind += 1;
        if fv.len == 0 {
            cg_b_ind();
            cg_b_s("k_abort(K_E_RESIZEFILL, ");
            cg_b_str(cg_loc_args(fi, ln));
            cg_b_s(");\n");
        } else {
            if ak == AK_LIMITED {
                cg_b_ind();
                cg_b_s("if (");
                cg_b_str(nn);
                cg_b_s(" > ");
                cg_b_str(cg_limited_cap(lv));
                cg_b_s(") k_abort(K_E_CAPACITY, ");
                cg_b_str(cg_loc_args(fi, ln));
                cg_b_s(");\n");
                if cg_task_holder_write(elem) {
                    let off = cg_str_begin();
                    cg_str_push_s("(size_t)(");
                    cg_str_push_str(nn);
                    cg_str_push_s(" - ");
                    cg_str_push_str(ol);
                    cg_str_push_s(") * ");
                    cg_str_push_i64(esz);
                    cg_check_task_holder_write(cg_elem_addr(v, ol), cg_str_end(off), fi, ln);
                }
            }
            var cur = CgStr {};
            if ak != AK_LIMITED && !(relref && g_ast_types[elem as i64].storage == IS_VARINT) {
                if esz > 0 {
                    cg_b_ind();
                    cg_b_s("if ((uint64_t)(");
                    cg_b_str(nn);
                    cg_b_s(" - ");
                    cg_b_str(ol);
                    cg_b_s(") > (uint64_t)K_STACK_RESERVE / ");
                    cg_b_i64(esz);
                    cg_b_s(") k_stack_overflow(");
                    cg_b_str(cg_top(lv.stk));
                    cg_b_s(");\n");
                }
                cg_array_room(lv.stk, cg_cat_str_s_str(nn, " - ", ol), esz, 0);
                cur = cg_t();
                cg_b_ind();
                cg_b_s("uint8_t *");
                cg_b_str(cur);
                cg_b_s(" = ");
                cg_b_str(cg_top(lv.stk));
                cg_b_s(";\n");
            }
            var did_memset = false;
            if cur.len > 0 && !relref {
                let ok_ub, ub = cg_uniform_fill_byte(g_cg_b_u32[ab + 2], elem);
                if ok_ub {
                    let boff = cg_str_begin();
                    cg_str_push_c('(');
                    cg_str_push_str(nn);
                    cg_str_push_s(" - ");
                    cg_str_push_str(ol);
                    cg_str_push_s(") * ");
                    cg_str_push_i64(esz);
                    let bytes = cg_str_end(boff);
                    cg_b_ind();
                    cg_b_s("K_MEMSET(");
                    cg_b_str(cur);
                    cg_b_s(", ");
                    cg_b_i64(ub);
                    cg_b_s(", (size_t)(");
                    cg_b_str(bytes);
                    cg_b_s("));\n");
                    cg_b_ind();
                    cg_b_str(cur);
                    cg_b_s(" += ");
                    cg_b_str(bytes);
                    cg_b_s(";\n");
                    did_memset = true;
                }
            }
            if !did_memset {
                let iv = cg_t();
                cg_b_ind();
                cg_b_s("for (int64_t ");
                cg_b_str(iv);
                cg_b_s(" = ");
                cg_b_str(ol);
                cg_b_s("; ");
                cg_b_str(iv);
                cg_b_s(" < ");
                cg_b_str(nn);
                cg_b_s("; ");
                cg_b_str(iv);
                cg_b_s("++) {\n");
                g_cg_ind += 1;
                if relref {
                    if ak == AK_LIMITED {
                        cg_emit_rel_store_at(cg_cat_s_str_s("(uint8_t *)(", cg_elem_addr(v, iv), ")"),
                                             elem, fv, fi, ln, true, CgRelFacts {});
                    } else if cur.len == 0 {
                        cg_emit_rel_store(lv.stk, elem, fv, fi, ln, CgRelFacts {});
                    } else {
                        cg_emit_rel_store_at(cur, elem, fv, fi, ln, true, CgRelFacts {});
                        cg_b_ind();
                        cg_b_str(cur);
                        cg_b_s(" += ");
                        cg_b_i64(esz);
                        cg_b_s(";\n");
                    }
                } else if ak == AK_LIMITED {
                    if v.typedelems {
                        cg_b_ind();
                        cg_b_str(v.elems);
                        cg_b_c('[');
                        cg_b_str(iv);
                        cg_b_s("] = ");
                        cg_b_str(fv);
                        cg_b_s(";\n");
                    } else {
                        cg_b_ind();
                        cg_b_s("*(");
                        cg_b_str(cg_ct0(elem));
                        cg_b_s(" *)(");
                        cg_b_str(cg_elem_addr(v, iv));
                        cg_b_s(") = ");
                        cg_b_str(fv);
                        cg_b_s(";\n");
                    }
                } else {
                    cg_b_ind();
                    cg_b_s("*(");
                    cg_b_str(cg_ct0(elem));
                    cg_b_s(" *)");
                    cg_b_str(cur);
                    cg_b_s(" = ");
                    cg_b_str(fv);
                    cg_b_s(";\n");
                    cg_b_ind();
                    cg_b_str(cur);
                    cg_b_s(" += ");
                    cg_b_i64(esz);
                    cg_b_s(";\n");
                }
                g_cg_ind -= 1;
                cg_l1("}");
            }
            if cur.len > 0 {
                cg_b_ind();
                cg_b_str(cg_top_w(lv.stk));
                cg_b_s(" = ");
                cg_b_str(cur);
                cg_b_s(";\n");
            }
            cg_b_ind();
            cg_b_str(v.lenlv);
            cg_b_s(" = (");
            cg_b_s(cg_len_cast(lv));
            cg_b_s(")");
            cg_b_str(nn);
            cg_b_s(";\n");
        }
        g_cg_ind -= 1;
        cg_l1("}");
        return;
    }
    if bi == B_CLEAR {
        let lv = cg_recv_loc(g_cg_b_u32[ab]);
        let v = cg_array_view(lv, false);
        let ak = g_ast_types[lv.t as i64].akind;
        cg_check_task_array_shrink(lv, fi, ln, CgStr {});
        if ak == AK_GROWSHRINK || ak == AK_GROW {
            cg_note_len(lv.stk, v.lenlv, lv.lenroot);
            cg_b_ind();
            cg_b_str(cg_top_w(lv.stk));
            cg_b_s(" = (uint8_t *)(");
            cg_b_str(v.elems);
            cg_b_s(");\n");
        }
        cg_b_ind();
        cg_b_str(v.lenlv);
        cg_b_s(" = 0;\n");
        return;
    }
    if bi == B_ALLOC_INDEX || bi == B_ALLOC_REF {
        out_rets.push(cg_emit_alloc(call_nid, ab, fi, ln));
        return;
    }
    if bi == B_ALLOC_SLICE || bi == B_REALLOC_SLICE || bi == B_FREE_SLICE {
        cg_emit_slice_pool(call_nid, ab, fi, ln, out_rets);
        return;
    }
    if bi == B_FREE {
        let lv = cg_recv_loc(g_cg_b_u32[ab]);
        let x = cg_gen_pure(g_cg_b_u32[ab + 1]);
        let iv = cg_t();
        cg_b_ind();
        cg_b_s("int64_t ");
        cg_b_str(iv);
        cg_b_s(" = K_IDX(");
        cg_b_str(x);
        cg_b_s(", ");
        cg_b_str(lv.lenlv);
        cg_b_s(", ");
        cg_b_str(cg_loc_args(fi, ln));
        cg_b_s(");\n");
        cg_room(lv.flstk, cg_str_add("8"));
        cg_b_ind();
        cg_b_s("*(k_i64 *)");
        cg_b_str(cg_top(lv.flstk));
        cg_b_s(" = ");
        cg_b_str(iv);
        cg_b_s(";\n");
        cg_b_ind();
        cg_b_str(cg_top_w(lv.flstk));
        cg_b_s(" += 8;\n");
        cg_b_ind();
        cg_b_str(lv.fl);
        cg_b_s(".len++;\n");
        return;
    }
    cg_fail(fi, ln, "builtin not implemented");
}

// ============================================================================
// Part 5: Task Flow, Loans, Scopes & Boxing (`src/codegen_task_flow.h`)
// ============================================================================

fn cg_task_result_field(ri: u32) -> CgStr {
    if ri == 0 { return cg_str_add("result"); }
    return cg_cat_si("result", ri);
}

fn cg_task_result_stk_field(ri: u32) -> CgStr {
    return cg_cat_si("result_stk", ri);
}

fn cg_task_owns_stack(vid: u32) -> bool {
    let vd = g_tc_vars[vid as i64];
    if (vd.flags & VF_TASK_STORAGE) != 0 { return true; }
    return (vd.flags & VF_TASK_PINNED) != 0 && cg_is_large_fixed(vd.type_id);
}

fn cg_set_initializing_saves(owner: u32, active: bool) {
    if !g_cg_tf_active || owner == NO_ID { return; }
    var si = g_cg_cscopes.len - 1;
    while si >= 0 {
        let lo = g_cg_cscopes[si].saves_base as i64;
        let hi = cg_scope_saves_end(si) as i64;
        var j = lo;
        while j < hi {
            if g_cg_scope_saves[j].owner == owner && !g_cg_scope_saves[j].task_owned {
                g_cg_scope_saves[j].initializing = active;
            }
            j += 1;
        }
        si -= 1;
    }
}

fn cg_tf_find_site(call_nid: u32) -> i64 {
    var i: i64 = 0;
    while i < g_cg_tf_sites.len {
        if g_cg_tf_sites[i].call_nid == call_nid { return i; }
        i += 1;
    }
    return -1;
}

fn cg_tf_find_loop(for_nid: u32) -> i32 {
    var i: i64 = 0;
    while i < g_cg_tf_loops.len {
        if g_cg_tf_loops[i].for_nid == for_nid { return g_cg_tf_loops[i].idx; }
        i += 1;
    }
    return -1;
}

fn cg_tf_find_storage(vid: u32) -> i32 {
    var i: i64 = 0;
    while i < g_cg_tf_storage.len {
        if g_cg_tf_storage[i].vid == vid { return g_cg_tf_storage[i].slot; }
        i += 1;
    }
    return -1;
}

fn cg_tf_find_freelist(vid: u32) -> i32 {
    var i: i64 = 0;
    while i < g_cg_tf_freelists.len {
        if g_cg_tf_freelists[i].vid == vid { return g_cg_tf_freelists[i].slot; }
        i += 1;
    }
    return -1;
}

fn cg_tf_find_pinned(vid: u32) -> i32 {
    var i: i64 = 0;
    while i < g_cg_tf_pinned.len {
        if g_cg_tf_pinned[i].vid == vid { return g_cg_tf_pinned[i].slot; }
        i += 1;
    }
    return -1;
}

fn cg_tf_find_op_idx(nid: u32) -> i64 {
    if !g_cg_tf_active || nid == NO_ID { return -1; }
    var i: i64 = 0;
    while i < g_cg_tf_ops.len {
        if g_cg_tf_ops[i].op_nid == nid { return i; }
        i += 1;
    }
    return -1;
}

fn cg_task_operand_type(nid: u32) -> u32 {
    let idx = cg_tf_find_op_idx(nid);
    if idx < 0 { return NO_ID; }
    return g_cg_tf_ops[idx].type_id;
}

fn cg_tf_set_op_name(nid: u32, nm: CgStr) {
    let idx = cg_tf_find_op_idx(nid);
    if idx >= 0 { g_cg_tf_ops[idx].name = nm; }
}

fn cg_tf_clear_op_name(nid: u32) {
    let idx = cg_tf_find_op_idx(nid);
    if idx >= 0 { g_cg_tf_ops[idx].name = CgStr {}; }
}

fn cg_tf_get_op_name(nid: u32) -> CgStr {
    let idx = cg_tf_find_op_idx(nid);
    if idx < 0 { return CgStr {}; }
    return g_cg_tf_ops[idx].name;
}

fn cg_task_op_begin(nid: u32) -> CgStr {
    let nm = cg_fixed_local(cg_task_operand_type(nid), cg_t(), CgStr {}, false, NO_ID);
    cg_push_sc(CG_SC_STMT);
    return nm;
}

recursive fn cg_task_op_end(nid: u32, name: CgStr, val: CgStr) -> CgStr {
    cg_b_ind();
    cg_b_str(name);
    cg_b_s(" = ");
    cg_b_str(val);
    cg_b_s(";\n");
    cg_pop_sc();
    cg_tf_set_op_name(nid, name);
    return name;
}

recursive fn cg_save_task_operand(nid: u32, val: CgStr) -> CgStr {
    let nm = cg_task_op_begin(nid);
    return cg_task_op_end(nid, nm, val);
}

fn cg_bind_pinned_task_local(vid: u32, forlocal: bool) -> CgStr {
    cg_ensure_var_tables();
    if !cg_task_owns_stack(vid) {
        let pslot = cg_tf_find_pinned(vid);
        let nm = cg_cat_si("f->pinned", pslot);
        g_cg_vname_ep[vid as i64] = g_cg_fn_ep;
        g_cg_vname[vid as i64] = nm;
        return nm;
    }
    let slot = cg_tf_find_storage(vid);
    let stk = cg_cat_s_str_s("f->stacks[", cg_str_i64(slot), "]");
    let ctype = cg_ct0(g_tc_vars[vid as i64].type_id);
    let pointer = cg_cat_si("f->local", slot);
    cg_b_ind();
    cg_b_s("k_task_stack_open(&");
    cg_b_str(stk);
    cg_b_s(");\n");
    cg_save_base(forlocal, stk, CgStr {}, vid, true);
    let top = cg_top(stk);
    cg_b_ind();
    cg_b_str(pointer);
    cg_b_s(" = (");
    cg_b_str(ctype);
    cg_b_s(" *)");
    cg_b_str(top);
    cg_b_s(";\n");
    cg_bump(stk, cg_cat_s_str_s("sizeof(", ctype, ")"));
    let nm = cg_deref_expr(pointer);
    g_cg_vname_ep[vid as i64] = g_cg_fn_ep;
    g_cg_vname[vid as i64] = nm;
    return nm;
}

recursive fn cg_contains_task_await(nid: u32) -> bool {
    if nid == NO_ID { return false; }
    let n = g_ast_nodes[nid as i64];
    if n.kind == NK_CALL && g_ast_calls[n.b as i64].task_await != TAW_NONE {
        return true;
    }
    let base = g_cg_b_u32.len;
    cg_push_run_children(nid, g_cg_b_u32);
    let hi = g_cg_b_u32.len;
    var found = false;
    var i = base;
    while i < hi {
        if cg_contains_task_await(g_cg_b_u32[i]) {
            found = true;
            break;
        }
        i += 1;
    }
    g_cg_b_u32.pop_n(hi - base);
    return found;
}

fn cg_literal_inputs(nid: u32, out_nodes: u32[>..<]&, out_tys: u32[>..<]&) {
    let n = g_ast_nodes[nid as i64];
    if n.kind == NK_ARRAYLIT {
        let elem = g_ast_types[tc_get_node_ty(nid) as i64].sub;
        if (n.flags & NF_FLAG1) != 0 {
            out_nodes.push(n.a);
            out_tys.push(tc_get_node_ty(n.a));
        } else if (n.flags & NF_FLAG0) != 0 {
            out_nodes.push(n.a);
            out_tys.push(elem);
        } else {
            var i: u32 = 0;
            while i < n.b {
                out_nodes.push(g_ast_node_ids[(n.a + i) as i64]);
                out_tys.push(elem);
                i += 1;
            }
        }
        return;
    }
    if n.kind == NK_STRUCTLIT {
        let sd = g_ast_slits[n.b as i64];
        let et = tc_get_node_ty(nid);
        let t = g_ast_types[et as i64];
        var foff:       u32 = 0;
        var flen:       u32 = 0;
        var ftypes_off: u32 = 0;
        if t.kind == TY_STRUCT {
            let si = cg_si(et);
            let st = g_ast_structs[g_tc_sinsts[si as i64].st_id as i64];
            foff = st.fields_off;
            flen = st.fields_len;
            ftypes_off = g_tc_sinsts[si as i64].ftypes_off;
        } else if t.kind == TY_VARIANT {
            let ei = cg_ei_var(et);
            let vr = g_tc_vruns[(g_tc_einsts[ei as i64].vft_off + t.variant_idx) as i64];
            foff = vr.fields_off;
            flen = vr.fields_len;
            ftypes_off = vr.ftypes_off;
        } else if t.kind == TY_ENUM {
            let ei = cg_ei_of(et);
            let vi = g_tc_naux[nid as i64];
            let vr = g_tc_vruns[(g_tc_einsts[ei as i64].vft_off + vi) as i64];
            foff = vr.fields_off;
            flen = vr.fields_len;
            ftypes_off = vr.ftypes_off;
        }
        var i: u32 = 0;
        while i < sd.inits_len {
            let ini = g_ast_inits[(sd.inits_off + i) as i64];
            var fidx: i32 = -1;
            if ini.name.len == 0 {
                // Positional init: find i-th non-pad field
                var nonpad: u32 = 0;
                var fi:     u32 = 0;
                while fi < flen {
                    if !g_ast_fields[(foff + fi) as i64].is_pad {
                        if nonpad == i { fidx = fi as i32; break; }
                        nonpad += 1;
                    }
                    fi += 1;
                }
            } else {
                var fi: u32 = 0;
                while fi < flen {
                    let f = g_ast_fields[(foff + fi) as i64];
                    if !f.is_pad && ast_span_eq(f.name, ini.name) { fidx = fi as i32; break; }
                    fi += 1;
                }
            }
            if fidx >= 0 {
                out_nodes.push(ini.val);
                out_tys.push(g_tc_type_ids[(ftypes_off + (fidx as u32)) as i64]);
            }
            i += 1;
        }
    }
}

recursive fn cg_task_lit_enter_impl(nid: u32) -> u32 {
    if !g_cg_tf_active || nid == NO_ID { return 0; }
    let k = g_ast_nodes[nid as i64].kind;
    if k != NK_ARRAYLIT && k != NK_STRUCTLIT { return 0; }
    if cg_has_fill(nid) { return 0; }
    var pi: i64 = 0;
    while pi < g_cg_tf_prep_lits.len {
        if g_cg_tf_prep_lits[pi].lit_nid == nid { return 0; }
        pi += 1;
    }
    if !cg_contains_task_await(nid) { return 0; }
    let vmark = g_cg_tf_prep_vals.len;
    g_cg_tf_prep_lits.push(CgTfLitScope { lit_nid: nid, vals_mark: vmark });
    let nb = g_cg_b_u32.len;
    let tb = g_cg_b_u32_2.len;
    cg_literal_inputs(nid, g_cg_b_u32, g_cg_b_u32_2);
    let cnt = g_cg_b_u32.len - nb;
    var last: i64 = -1;
    var i:    i64 = cnt - 1;
    while i >= 0 {
        if cg_contains_task_await(g_cg_b_u32[nb + i]) { last = i; break; }
        i -= 1;
    }
    i = 0;
    while i <= last {
        let val_nid = g_cg_b_u32[nb + i];
        let val_ty = g_cg_b_u32_2[tb + i];
        var nm = CgStr {};
        if cg_task_operand_type(val_nid) != NO_ID {
            let op_nm = cg_task_op_begin(val_nid);
            nm = cg_task_op_end(val_nid, op_nm, cg_gen_xd(val_nid, val_ty));
        } else {
            nm = cg_snapshot(val_ty, cg_gen_xd(val_nid, val_ty));
        }
        cg_set_fill(val_nid, CgLoc { s: nm, t: val_ty, val: true });
        g_cg_tf_prep_vals.push(val_nid);
        i += 1;
    }
    g_cg_b_u32.pop_n(cnt);
    g_cg_b_u32_2.pop_n(cnt);
    return 1;
}

recursive fn cg_has_inline_task_array(tid: u32) -> bool {
    if tid == NO_ID { return false; }
    let t = g_ast_types[tid as i64];
    if t.kind == TY_ARRAY {
        return t.akind == AK_LIMITED || cg_has_inline_task_array(t.sub);
    }
    if t.kind == TY_STRUCT {
        let inst = g_tc_sinsts[cg_si(tid) as i64];
        var i: u32 = 0;
        while i < inst.ftypes_len {
            let ft = g_tc_type_ids[(inst.ftypes_off + i) as i64];
            if ft != NO_ID && cg_has_inline_task_array(ft) { return true; }
            i += 1;
        }
        return false;
    }
    if t.kind == TY_VARIANT {
        let ei = cg_ei_var(tid);
        let vr = g_tc_vruns[(g_tc_einsts[ei as i64].vft_off + t.variant_idx) as i64];
        var i: u32 = 0;
        while i < vr.fields_len {
            let ft = g_tc_type_ids[(vr.ftypes_off + i) as i64];
            if ft != NO_ID && cg_has_inline_task_array(ft) { return true; }
            i += 1;
        }
        return false;
    }
    if t.kind == TY_ENUM {
        let ein = g_tc_einsts[cg_ei_of(tid) as i64];
        var vi: u32 = 0;
        while vi < ein.vft_len {
            let vr = g_tc_vruns[(ein.vft_off + vi) as i64];
            var i: u32 = 0;
            while i < vr.fields_len {
                let ft = g_tc_type_ids[(vr.ftypes_off + i) as i64];
                if ft != NO_ID && cg_has_inline_task_array(ft) { return true; }
                i += 1;
            }
            vi += 1;
        }
        return false;
    }
    return false;
}

fn cg_task_holder_write(tid: u32) -> bool {
    return g_tc_has_task_holder_loans && tid != NO_ID && tc_holds_plain_ref(tid);
}

fn cg_check_task_array_shrink(lv: CgLoc, fileidx: i32, line: u32, when: CgStr) {
    if !g_tc_has_task_loans { return; }
    let t = g_ast_types[lv.t as i64];
    if cg_is_resz(lv.t) {
        cg_b_ind();
        if when.len > 0 { cg_b_s("if ("); cg_b_str(when); cg_b_s(") "); }
        cg_b_s("k_task_check_shrink(");
        cg_b_str(lv.stk);
        cg_b_s(", NULL, 0, ");
        cg_b_str(cg_loc_args(fileidx, line));
        cg_b_s(");\n");
    } else if t.kind == TY_ARRAY && t.akind == AK_LIMITED {
        let base = if lv.val { cg_cat_s_str_s("&(", lv.s, ")") } else { lv.s };
        cg_b_ind();
        if when.len > 0 { cg_b_s("if ("); cg_b_str(when); cg_b_s(") "); }
        cg_b_s("k_task_check_shrink(NULL, ");
        cg_b_str(base);
        cg_b_s(", 1, ");
        cg_b_str(cg_loc_args(fileidx, line));
        cg_b_s(");\n");
    }
}

fn cg_check_task_fixed_replacement(lv: CgLoc, fileidx: i32, line: u32) {
    cg_b_ind();
    cg_b_s("k_task_check_shrink(NULL, &(");
    cg_b_str(lv.s);
    cg_b_s("), ");
    cg_b_i64(cg_fixed_size(lv.t));
    cg_b_s(", ");
    cg_b_str(cg_loc_args(fileidx, line));
    cg_b_s(");\n");
}

fn cg_check_task_holder_write(addr: CgStr, bytes: CgStr, fileidx: i32, line: u32) {
    cg_b_ind();
    cg_b_s("k_task_check_holder_write(");
    cg_b_str(addr);
    cg_b_s(", ");
    cg_b_str(bytes);
    cg_b_s(", ");
    cg_b_str(cg_loc_args(fileidx, line));
    cg_b_s(");\n");
}

fn cg_check_task_holder_write_loc(lv: CgLoc, fileidx: i32, line: u32) {
    cg_check_task_holder_write(cg_cat_s_str_s("&(", lv.s, ")"), cg_str_i64(cg_fixed_size(lv.t)), fileidx, line);
}

fn cg_slot_same_source(a: TcTaskSlotLoan, b: TcTaskSlotLoan) -> bool {
    return a.field == b.field && a.local == b.local && a.operand == b.operand;
}

fn cg_task_loan_count(owners_off: u32, owners_len: u32, slots_off: u32, slots_len: u32) -> i64 {
    var count: i64 = owners_len;
    var i:     u32 = 0;
    while i < owners_len {
        let vid = g_tc_task_loans[(owners_off + i) as i64];
        let vt = g_tc_vars[vid as i64].type_id;
        if cg_is_frame_obj(vt) && (cg_has_inline_task_array(vt) || cg_task_holder_write(vt)) {
            count += 1;
        }
        i += 1;
    }
    var j: u32 = 0;
    while j < slots_len {
        let cur = g_tc_task_slots[(slots_off + j) as i64];
        if j == 0 || !cg_slot_same_source(cur, g_tc_task_slots[(slots_off + j - 1) as i64]) {
            count += 1;
        }
        j += 1;
    }
    return count;
}

fn cg_task_resize_loan_count(owners_off: u32, owners_len: u32) -> i64 {
    var count: i64 = owners_len;
    var i:     u32 = 0;
    while i < owners_len {
        let vid = g_tc_task_res_owners[(owners_off + i) as i64];
        let vt = g_tc_vars[vid as i64].type_id;
        if cg_is_frame_obj(vt) && (cg_has_inline_task_array(vt) || cg_task_holder_write(vt)) {
            count += 1;
        }
        i += 1;
    }
    return count;
}

fn cg_emit_task_loan_open(slots_str: CgStr, idx: i64&, stack_s: CgStr, base_s: CgStr,
                          bytes_s: CgStr, task_s: CgStr, has_resize: bool, r_fi: i32, r_ln: u32) {
    if has_resize {
        cg_b_ind();
        cg_b_s("k_task_check_resize_loan(");
        cg_b_str(stack_s);
        cg_b_s(", ");
        cg_b_str(base_s);
        cg_b_s(", ");
        cg_b_str(bytes_s);
        cg_b_s(", ");
        cg_b_str(cg_loc_args(r_fi, r_ln));
        cg_b_s(");\n");
    }
    cg_b_ind();
    cg_b_s("k_task_loan_open(&");
    cg_b_str(slots_str);
    cg_b_c('[');
    cg_b_i64(idx);
    cg_b_s("], ");
    cg_b_str(stack_s);
    cg_b_s(", ");
    cg_b_str(base_s);
    cg_b_s(", ");
    cg_b_str(bytes_s);
    cg_b_s(", ");
    cg_b_str(task_s);
    cg_b_s(if has_resize { ", true);\n" } else { ", false);\n" });
    idx += 1;
}

recursive fn cg_emit_task_loans(owners_off: u32, owners_len: u32, from_resize_pool: bool,
                                slots_str: CgStr, task_str: CgStr, has_resize: bool,
                                r_fi:      i32, r_ln: u32, start_idx: i64,
                                slots_off: u32, slots_len: u32) {
    var idx = start_idx;
    let null_s = cg_str_add("NULL");
    let zero_s = cg_str_add("0");
    var i: u32 = 0;
    while i < owners_len {
        let owner = if from_resize_pool {
            g_tc_task_res_owners[(owners_off + i) as i64]
        } else {
            g_tc_task_loans[(owners_off + i) as i64]
        };
        let lv = cg_var_loc(owner);
        let t = lv.t;
        if !cg_is_resz(t) {
            let base = if lv.val { cg_cat_s_str_s("&(", lv.s, ")") } else { lv.s };
            var exact = false;
            var sj: u32 = 0;
            while sj < slots_len {
                if g_tc_task_slots[(slots_off + sj) as i64].owner == owner {
                    exact = true;
                    break;
                }
                sj += 1;
            }
            var extent = if exact { cg_str_add("1") } else { cg_size_x(t, base) };
            if (g_tc_vars[owner as i64].flags & VF_ISGLOBAL) != 0 && !lv.val && !cg_is_fix(t) {
                let off = cg_str_begin();
                cg_str_push_c('(');
                cg_str_push_str(base);
                cg_str_push_s(" ? ");
                cg_str_push_str(extent);
                cg_str_push_s(" : 0)");
                extent = cg_str_end(off);
            }
            cg_emit_task_loan_open(slots_str, idx, null_s, base, extent, task_str, has_resize, r_fi, r_ln);
            i += 1;
            continue;
        }
        if !cg_has_inline_task_array(t) && !cg_task_holder_write(t) {
            cg_emit_task_loan_open(slots_str, idx, lv.stk, null_s, zero_s, task_str, has_resize, r_fi, r_ln);
            i += 1;
            continue;
        }
        var base = lv.s;
        if cg_is_frame_obj(t) {
            cg_emit_task_loan_open(slots_str, idx, null_s,
                                   cg_cat_s_str_s("&(", lv.s, ")"),
                                   cg_cat_s_str_s("sizeof(", lv.s, ")"),
                                   task_str, has_resize, r_fi, r_ln);
            base = cg_cat_sc(cg_fo_tail_hdr(t, lv.s), ".base");
        }
        let off = cg_str_begin();
        cg_str_push_s("(uintptr_t)");
        cg_str_push_str(cg_top(lv.stk));
        cg_str_push_s(" - (uintptr_t)(");
        cg_str_push_str(base);
        cg_str_push_c(')');
        cg_emit_task_loan_open(slots_str, idx, lv.stk, base, cg_str_end(off), task_str, has_resize, r_fi, r_ln);
        i += 1;
    }
}

fn cg_nest_indent(depth: i32) {
    var k: i32 = 0;
    while k < depth {
        cg_nest_s("    ");
        k += 1;
    }
}

recursive fn cg_thv_visit_nest(part: u32, expr: CgStr, depth: i32, next_idx: i32&) {
    if part == NO_ID || !cg_task_holder_write(part) || tc_runtime_callable_type(part) == part {
        return;
    }
    let t = g_ast_types[part as i64];
    if t.kind == TY_REF {
        let target = t.sub;
        if !cg_is_fix(target) { return; }
        let vis = if (t.flags & TYF_CONST) != 0 && cg_task_holder_write(target) {
            cg_task_holder_visitor(target)
        } else {
            cg_str_add("NULL")
        };
        cg_nest_indent(depth);
        cg_nest_s("k_task_holder_add(graph, ");
        cg_nest_str(expr);
        cg_nest_s(", ");
        cg_nest_i64(cg_fixed_size(target));
        cg_nest_s(", ");
        cg_nest_str(vis);
        cg_nest_s(");\n");
        return;
    }
    if t.kind == TY_SLICE {
        if cg_is_fix(t.sub) {
            cg_nest_indent(depth);
            cg_nest_s("k_task_holder_add(graph, ");
            cg_nest_str(expr);
            cg_nest_s(".data, (size_t)");
            cg_nest_str(expr);
            cg_nest_s(".len * ");
            cg_nest_i64(cg_fixed_size(t.sub));
            cg_nest_s(", NULL);\n");
        }
        return;
    }
    if t.kind == TY_ARRAY {
        let idx = cg_cat_si("i", next_idx);
        next_idx += 1;
        let cnt = if t.akind == AK_LIMITED { cg_cat_sc(expr, ".len") } else { cg_str_i64(cg_arr_size(part)) };
        cg_nest_indent(depth);
        cg_nest_s("for (int64_t ");
        cg_nest_str(idx);
        cg_nest_s(" = 0; ");
        cg_nest_str(idx);
        cg_nest_s(" < ");
        cg_nest_str(cnt);
        cg_nest_s("; ++");
        cg_nest_str(idx);
        cg_nest_s(") {\n");
        cg_thv_visit_nest(t.sub, cg_cat_sc(cg_cat_str_s_str(expr, ".e[", idx), "]"), depth + 1, next_idx);
        cg_nest_indent(depth);
        cg_nest_s("}\n");
        return;
    }
    if t.kind == TY_ENUM {
        let ei = cg_ei_of(part);
        let ein = g_tc_einsts[ei as i64];
        let en = g_ast_enums[ein.en_id as i64];
        var vi: u32 = 0;
        while vi < ein.vft_len {
            let vt = cg_variant_type(part, vi);
            if cg_task_holder_write(vt) {
                cg_nest_indent(depth);
                cg_nest_s("if (");
                cg_nest_str(expr);
                cg_nest_s(".tag == ");
                cg_nest_str(cg_tag_const(ei, vi));
                cg_nest_s(") {\n");
                let vnm = cg_sanitize_ast(g_ast_variants[(en.vars_off + vi) as i64].name);
                cg_thv_visit_nest(vt, cg_cat_str_s_str(expr, ".u.v_", vnm), depth + 1, next_idx);
                cg_nest_indent(depth);
                cg_nest_s("}\n");
            }
            vi += 1;
        }
        return;
    }
    if t.kind == TY_STRUCT {
        let si = cg_si(part);
        let inst = g_tc_sinsts[si as i64];
        let st = g_ast_structs[inst.st_id as i64];
        var fi: u32 = 0;
        while fi < inst.ftypes_len {
            let ft = g_tc_type_ids[(inst.ftypes_off + fi) as i64];
            if ft != NO_ID {
                let fnm = cg_sanitize_ast(g_ast_fields[(st.fields_off + fi) as i64].name);
                cg_thv_visit_nest(ft, cg_cat_str_s_str(expr, ".", fnm), depth, next_idx);
            }
            fi += 1;
        }
        return;
    }
    if t.kind == TY_VARIANT {
        let ei = cg_ei_var(part);
        let vr = g_tc_vruns[(g_tc_einsts[ei as i64].vft_off + t.variant_idx) as i64];
        var fi: u32 = 0;
        while fi < vr.fields_len {
            let ft = g_tc_type_ids[(vr.ftypes_off + fi) as i64];
            if ft != NO_ID {
                let fnm = cg_sanitize_ast(g_ast_fields[(vr.fields_off + fi) as i64].name);
                cg_thv_visit_nest(ft, cg_cat_str_s_str(expr, ".", fnm), depth, next_idx);
            }
            fi += 1;
        }
    }
}

recursive fn cg_task_holder_visitor(tid: u32) -> CgStr {
    let ct = cg_ct0(tid);
    let ok, existing = cg_strmap_get(g_cg_thv_tbl[..], ct);
    if ok { return existing; }
    let name = cg_unique_s("k_task_visit_holder");
    let _ = cg_strmap_put(g_cg_thv_tbl, g_cg_thv_cnt, ct, name);
    cg_out_s(g_cg_protos, "static void ");
    cg_out_str(g_cg_protos, name);
    cg_out_s(g_cg_protos, "(k_task_holder_graph *, const void *);\n");
    let mark = cg_nest_mark();
    cg_nest_s("static void ");
    cg_nest_str(name);
    cg_nest_s("(k_task_holder_graph *graph, const void *address) {\n    const ");
    cg_nest_str(ct);
    cg_nest_s(" *value = (const ");
    cg_nest_str(ct);
    cg_nest_s(" *)address;\n");
    var next_idx: i32 = 0;
    cg_thv_visit_nest(tid, cg_str_add("(*value)"), 1, next_idx);
    cg_nest_s("}\n\n");
    cg_nest_flush(g_cg_task_holder_code, mark);
    return name;
}

recursive fn cg_emit_shared_task_loans(owners_off: u32, owners_len: u32,
                                       slots_off:  u32, slots_len: u32,
                                       loans_str:  CgStr, task_str: CgStr,
                                       initial_ty: u32, initial_str: CgStr,
                                       suspension_nid: u32) {
    cg_emit_task_loans(owners_off, owners_len, false, loans_str, task_str, false, 0, 0, 0, slots_off, slots_len);
    if slots_len == 0 { return; }
    let frame = CgLoc { s: initial_str, t: initial_ty, val: true };
    var idx = cg_task_loan_count(owners_off, owners_len, 0, 0);
    var j: u32 = 0;
    while j < slots_len {
        let slot = g_tc_task_slots[(slots_off + j) as i64];
        if j > 0 && cg_slot_same_source(slot, g_tc_task_slots[(slots_off + j - 1) as i64]) {
            j += 1;
            continue;
        }
        var ref_loc = CgLoc {};
        if slot.operand >= 0 {
            let ci = g_tc_calls[g_tc_naux[suspension_nid as i64] as i64];
            let op_rec = g_tc_task_ops[(ci.task_ops_off + (slot.operand as u32)) as i64];
            let si = cg_tf_find_site(suspension_nid);
            let off = cg_str_begin();
            cg_str_push_s("f->wait.s");
            cg_str_push_i64(si);
            cg_str_push_s(".operand");
            cg_str_push_i64(slot.operand);
            ref_loc = CgLoc { s: cg_str_end(off), t: op_rec.type_id, val: true };
        } else if slot.local != NO_ID {
            ref_loc = cg_var_loc(slot.local);
        } else {
            ref_loc = cg_field_loc_at(frame, slot.field);
        }
        if slot.graph {
            let byref = g_ast_types[ref_loc.t as i64].kind == TY_REF;
            let holder = if byref { g_ast_types[ref_loc.t as i64].sub } else { ref_loc.t };
            let root = if byref { ref_loc.s } else { cg_cat_s_str_s("&(", ref_loc.s, ")") };
            let vis = cg_task_holder_visitor(holder);
            cg_b_ind();
            cg_b_s("k_task_holder_open(&");
            cg_b_str(loans_str);
            cg_b_c('[');
            cg_b_i64(idx);
            cg_b_s("], ");
            cg_b_str(task_str);
            cg_b_s(", ");
            cg_b_str(root);
            cg_b_s(", ");
            cg_b_i64(if byref { cg_fixed_size(holder) } else { 0 });
            cg_b_s(", ");
            cg_b_str(vis);
            cg_b_s(");\n");
            idx += 1;
            j += 1;
            continue;
        }
        let sub = g_ast_types[ref_loc.t as i64].sub;
        cg_b_ind();
        cg_b_s("k_task_loan_open(&");
        cg_b_str(loans_str);
        cg_b_c('[');
        cg_b_i64(idx);
        cg_b_s("], NULL, ");
        cg_b_str(ref_loc.s);
        cg_b_s(", (");
        cg_b_str(ref_loc.s);
        cg_b_s(" ? ");
        cg_b_i64(cg_fixed_size(sub));
        cg_b_s(" : 0), ");
        cg_b_str(task_str);
        cg_b_s(", false);\n");
        idx += 1;
        j += 1;
    }
}

fn cg_emit_task_result_close_l(sp_id: u32, access: CgStr) {
    let sp = g_tc_specs[sp_id as i64];
    var ri: u32 = 0;
    while ri < sp.rets_len {
        let rt = g_tc_type_ids[(sp.rets_off + ri) as i64];
        if cg_is_bytes_t(rt) {
            cg_b_ind();
            cg_b_s("k_task_stack_close(&");
            cg_b_str(access);
            cg_b_str(cg_task_result_stk_field(ri));
            cg_b_s(");\n");
        }
        ri += 1;
    }
}

fn cg_move_result_stack(dst: CgStr, src: CgStr) {
    cg_b_ind(); cg_b_str(dst); cg_b_s(" = "); cg_b_str(src); cg_b_s(";\n");
    cg_b_ind(); cg_b_str(src); cg_b_s(" = NULL;\n");
}

fn cg_release_result_stack(stk: CgStr, base: CgStr, spare: CgStr) {
    if spare.len == 0 {
        cg_b_ind(); cg_b_s("k_task_stack_close(&"); cg_b_str(stk); cg_b_s(");\n");
        return;
    }
    // The copy now owns the value. Only an empty stack may be passed
    // on, never a pointer into the previous child's payload.
    cg_b_ind(); cg_b_str(stk); cg_b_s("->top = "); cg_b_str(base); cg_b_s(";\n");
    cg_move_result_stack(spare, stk);
}

recursive fn cg_emit_task_result_take(sp_id: u32, access: CgStr, d0: CgDst,
                                      dst_base: i64, dst_len: i64, out_rets: CgStr[>..<]&, spare: CgStr = CgStr {}) {
    let sp = g_tc_specs[sp_id as i64];
    var i: u32 = 0;
    while i < sp.rets_len {
        let rt = g_tc_type_ids[(sp.rets_off + i) as i64];
        let dd = if i < dst_len { g_cg_b_dst[dst_base + i] }
                 else if i == 0 { d0 }
                 else { CgDst {} };
        let res = cg_cat2(access, cg_task_result_field(i));
        if cg_is_resz(rt) {
            let src_stk = cg_cat2(access, cg_task_result_stk_field(i));
            let src_base = if cg_is_frame_obj(rt) { cg_cat_sc(cg_fo_tail_hdr(rt, res), ".base") }
                           else { cg_cat_sc(res, ".base") };
            var dst_stk = CgStr {};
            var dst_len = CgStr {};
            var rx = CgStr {};
            if dd.k == DK_STACK && dd.lenlv.len > 0 {
                dst_stk = dd.s;
                dst_len = dd.lenlv;
            } else {
                let h, s = cg_rz_temp(rt);
                dst_stk = s;
                dst_len = cg_rz_len_lv(rt, h);
                rx = h;
            }
            let nb = cg_t();
            cg_b_ind();
            cg_b_s("size_t ");
            cg_b_str(nb);
            cg_b_s(" = (size_t)(");
            cg_b_str(src_stk);
            cg_b_s("->top - ");
            cg_b_str(src_base);
            cg_b_s(");\n");
            cg_room(dst_stk, nb);
            let top = cg_top(dst_stk);
            if cg_is_frame_obj(rt) {
                let dst_base = cg_t();
                cg_b_ind();
                cg_b_s("uint8_t *");
                cg_b_str(dst_base);
                cg_b_s(" = ");
                cg_b_str(top);
                cg_b_s(";\n");
                cg_b_ind();
                cg_b_s("if (");
                cg_b_str(nb);
                cg_b_s(") K_MEMCPY(");
                cg_b_str(dst_base);
                cg_b_s(", ");
                cg_b_str(src_base);
                cg_b_s(", ");
                cg_b_str(nb);
                cg_b_s(");\n");
                cg_bump(dst_stk, nb);
                cg_b_ind();
                cg_b_str(dst_len);
                cg_b_s(" = ");
                cg_b_str(res);
                cg_b_s(";\n");
                cg_b_ind();
                cg_b_str(cg_fo_tail_hdr(rt, dst_len));
                cg_b_s(".base = ");
                cg_b_str(dst_base);
                cg_b_s(";\n");
            } else {
                cg_b_ind();
                cg_b_s("if (");
                cg_b_str(nb);
                cg_b_s(") K_MEMCPY(");
                cg_b_str(top);
                cg_b_s(", ");
                cg_b_str(src_base);
                cg_b_s(", ");
                cg_b_str(nb);
                cg_b_s(");\n");
                cg_bump(dst_stk, nb);
                cg_b_ind();
                cg_b_str(dst_len);
                cg_b_s(" = ");
                cg_b_str(res);
                cg_b_s(".len;\n");
            }
            cg_release_result_stack(src_stk, src_base, spare);
            out_rets.push(rx);
        } else if cg_is_bytes_t(rt) {
            let src_stk = cg_cat2(access, cg_task_result_stk_field(i));
            let base, dst_stk = cg_bytes_result_base(dd);
            let nb = cg_t();
            cg_b_ind();
            cg_b_s("size_t ");
            cg_b_str(nb);
            cg_b_s(" = (size_t)(");
            cg_b_str(src_stk);
            cg_b_s("->top - ");
            cg_b_str(res);
            cg_b_s(");\n");
            cg_room(dst_stk, nb);
            let top = cg_top(dst_stk);
            cg_b_ind();
            cg_b_s("if (");
            cg_b_str(nb);
            cg_b_s(") K_MEMCPY(");
            cg_b_str(top);
            cg_b_s(", ");
            cg_b_str(res);
            cg_b_s(", ");
            cg_b_str(nb);
            cg_b_s(");\n");
            cg_bump(dst_stk, nb);
            cg_release_result_stack(src_stk, res, spare);
            if i == 0 && dd.k == DK_STACK && dd.lenlv.len > 0 &&
               g_ast_types[rt as i64].kind == TY_ARRAY && g_ast_types[rt as i64].akind == AK_VAR {
                cg_emit_slide_prefix(base, cg_len_store(rt), dd.s, dd.lenlv);
                out_rets.push(CgStr {});
            } else if i == 0 && cg_needs_reprefix(dd, rt) {
                cg_emit_reprefix(sp_id, dd, base, CgStr {});
                out_rets.push(base);
            } else {
                out_rets.push(base);
            }
        } else {
            out_rets.push(res);
        }
        i += 1;
    }
}

fn cg_direct_await_stage(kind: u8, ci: TcCallInfo) -> u32 {
    return if kind == TAW_CHILD { cg_task_direct_stage(ci.spec_id, ci) } else { NO_ID };
}

recursive fn cg_emit_task_flow_await(call_nid: u32, d0: CgDst, dst_base: i64, dst_len: i64, out_rets: CgStr[>..<]&) {
    let n = g_ast_nodes[call_nid as i64];
    let cd = g_ast_calls[n.b as i64];
    let ci = g_tc_calls[g_tc_naux[call_nid as i64] as i64];
    let stage = cg_direct_await_stage(cd.task_await, ci);
    if stage != NO_ID {
        // The child returns in this poll. Normal call emission passes the
        // caller's output stacks to the stage and handles result layout.
        cg_emit_spec_call(call_nid, stage, d0, dst_base, dst_len, out_rets);
        return;
    }
    let site_i = cg_tf_find_site(call_nid);
    let state = cg_cat_sc(cg_cat_si("f->wait.s", site_i), ".");
    let resume = g_cg_tf_sites[site_i].resume;
    let child = if cd.task_await == TAW_CHILD { ci.spec_id } else { NO_ID };
    let spare = if child != NO_ID && g_cg_taskcode[child as i64].reuse_result {
        cg_cat_s_str_s("f->stacks[", cg_str_i64(g_cg_tf_storage.len), "]")
    } else { CgStr {} };
    if child != NO_ID || cd.args_len > 0 {
        cg_push_sc(CG_SC_STMT);
        if child != NO_ID {
            let dot_obj = g_ast_nodes[n.a as i64].a;
            let it0 = g_tc_type_ids[g_tc_specs[child as i64].argtypes_off as i64];
            cg_gen_any(dot_obj, cg_fresh_lv(cg_cat_sc(state, "child.initial"), it0));
        } else {
            let rt0 = g_tc_type_ids[ci.rettypes_off as i64];
            cg_gen_any(g_ast_node_ids[cd.args_off as i64], cg_fresh_lv(cg_cat_sc(state, "value"), rt0));
        }
        cg_pop_sc();
    }

    // A synchronous stage needs no suspension record or child-owned result.
    let dd = if dst_len > 0 { g_cg_b_dst[dst_base] } else { d0 };
    if child != NO_ID && ci.task_loans_len == 0 && ci.task_slots_len == 0 &&
       ci.task_ops_len == 0 && (ci.flags & CF_DECO_AWAIT) == 0 &&
       dd.k == DK_STACK && dd.lenlv.len > 0 && g_cg_stknext > 0 &&
       cg_str_eq(dd.s, cg_sp_idx(g_cg_stknext - 1)) {
        let direct = g_cg_taskcode[child as i64].direct_stage;
        if direct != NO_ID {
            let stage = g_tc_specs[direct as i64];
            let info = g_cg_sinfo[direct as i64];
            cg_b_ind(); cg_b_str(resume); cg_b_s(":;\n");
            // This site never sets suspended. Reject any attempt to resume it.
            cg_l1("if (cancelling || f->suspended) return K_TASK_POLL_ERROR;");
            cg_mark_flush_all();
            cg_b_ind(); cg_b_str(info.cname); cg_b_c('(');
            if cg_ptr_abi(g_tc_type_ids[stage.argtypes_off as i64]) { cg_b_c('&'); }
            cg_b_str(state); cg_b_s("child.initial, ");
            cg_b_str(dd.s); cg_b_s(", &"); cg_b_str(dd.lenlv);
            if info.needssp { cg_b_s(", "); cg_b_str(cg_sp_top()); }
            cg_b_s(");\n");
            cg_note_stack_call(direct, n.fileidx, n.line);
            cg_mark_reload_all();
            out_rets.push(CgStr {});
            return;
        }
    }

    let rel_base = g_cg_b_save.len;
    var sc_i = g_cg_cscopes.len - 1;
    while sc_i >= 0 {
        if g_cg_cscopes[sc_i].task_controller != NO_ID {
            cg_fail(n.fileidx, n.line, "a task scope cannot stay live across a structured await");
        }
        let slo = g_cg_cscopes[sc_i].saves_base as i64;
        let shi = cg_scope_saves_end(sc_i) as i64;
        var sj = shi - 1;
        while sj >= slo {
            let sv = g_cg_scope_saves[sj];
            var dead = false;
            if sv.owner != NO_ID {
                var di: u32 = 0;
                while di < ci.task_deads_len {
                    if g_tc_task_deads[(ci.task_deads_off + di) as i64] == sv.owner {
                        dead = true;
                        break;
                    }
                    di += 1;
                }
            }
            if sv.task_owned {
                if dead { cg_restore_stack(sv); }
            } else {
                if !dead && !sv.initializing {
                    cg_fail(n.fileidx, n.line, "data stack storage cannot stay live across a structured await");
                }
                g_cg_b_save.push(sv);
            }
            sj -= 1;
        }
        sc_i -= 1;
    }
    let rel_end = g_cg_b_save.len;

    let loc_j_base = g_cg_b_u32.len;
    let loc_n_base = g_cg_b_str2.len;
    var j: u32 = 0;
    while j < ci.task_vals_len {
        let vid = g_tc_task_vals[(ci.task_vals_off + j) as i64];
        let vfl = g_tc_vars[vid as i64].flags;
        if (vfl & (VF_TASK_STORAGE | VF_TASK_PINNED)) == 0 {
            let local = cg_var_loc(vid);
            g_cg_b_u32.push(j);
            g_cg_b_str2.push(local.s);
            cg_b_ind();
            cg_b_str(state);
            cg_b_c('v');
            cg_b_i64(j);
            cg_b_s(" = ");
            cg_b_str(local.s);
            cg_b_s(";\n");
        }
        j += 1;
    }
    let loc_cnt = g_cg_b_u32.len - loc_j_base;

    j = 0;
    while j < ci.task_ops_len {
        let op = g_tc_task_ops[(ci.task_ops_off + j) as i64];
        cg_b_ind();
        cg_b_str(state);
        cg_b_s("operand");
        cg_b_i64(j);
        cg_b_s(" = ");
        cg_b_str(cg_tf_get_op_name(op.nid));
        cg_b_s(";\n");
        j += 1;
    }

    var ri = rel_base;
    while ri < rel_end {
        cg_restore_stack(g_cg_b_save[ri]);
        ri += 1;
    }

    let init_ty = if child != NO_ID { g_tc_type_ids[g_tc_specs[child as i64].argtypes_off as i64] } else { NO_ID };
    cg_emit_shared_task_loans(ci.task_loans_off, ci.task_loans_len,
                              ci.task_slots_off, ci.task_slots_len,
                              cg_str_add("f->loans"), cg_str_add("NULL"),
                              init_ty, cg_cat_sc(state, "child.initial"), call_nid);

    cg_b_ind();
    cg_b_s("f->suspended = ");
    cg_b_i64(site_i + 1);
    cg_b_s(";\n");

    if child != NO_ID {
        let em = g_cg_taskcode[child as i64];
        if em.suspends {
            cg_b_ind(); cg_b_str(state); cg_b_s("child.suspended = 0;\n");
        }
        if em.has_child {
            cg_b_ind(); cg_b_str(state); cg_b_s("child.child = (k_task_embedded){0};\n");
        }
        if em.pending_input_cleanup {
            cg_b_ind(); cg_b_str(state); cg_b_s("child.forwarded = false;\n");
        }
        if em.has_storage {
            cg_b_ind();
            cg_b_s("K_MEMZERO(");
            cg_b_str(state);
            cg_b_s("child.stacks, sizeof(");
            cg_b_str(state);
            cg_b_s("child.stacks));\n");
        }
        let csp = g_tc_specs[child as i64];
        var cri: u32 = 0;
        while cri < csp.rets_len {
            if cg_is_bytes_t(g_tc_type_ids[(csp.rets_off + cri) as i64]) {
                cg_b_ind();
                cg_b_str(state);
                cg_b_s("child.");
                cg_b_str(cg_task_result_stk_field(cri));
                cg_b_s(" = NULL;\n");
            }
            cri += 1;
        }
        if g_cg_sinfo[child as i64].located {
            let at = cg_caller_loc(n.fileidx, n.line);
            cg_b_ind();
            cg_b_str(state);
            cg_b_s("child.at = ");
            cg_b_str(at);
            cg_b_s(";\n");
        }
        cg_b_ind();
        cg_b_s("if (!k_task_embedded_init(&f->child, &");
        cg_b_str(state);
        cg_b_s("child, &");
        cg_b_str(em.ops);
        cg_b_s(")) return K_TASK_POLL_ERROR;\n");
        if spare.len > 0 {
            let result = cg_cat2(cg_cat_sc(state, "child."), cg_task_result_stk_field(0));
            cg_move_result_stack(result, spare);
        }
        if (ci.flags & CF_DECO_AWAIT) != 0 && g_cg_tf_pending_input_cleanup {
            cg_l1("f->forwarded = true;");
        }
    } else {
        cg_l1("return K_TASK_POLL_PENDING;");
    }

    cg_b_ind();
    cg_b_str(resume);
    cg_b_s(":;\n");

    ri = rel_base;
    while ri < rel_end {
        let sv = g_cg_b_save[ri];
        let top = cg_top(sv.stack);
        cg_b_ind();
        cg_b_str(sv.base);
        cg_b_s(" = ");
        cg_b_str(top);
        cg_b_s(";\n");
        if sv.initializing && sv.init_base.len > 0 {
            cg_b_ind();
            cg_b_str(sv.init_base);
            cg_b_s(" = ");
            cg_b_str(sv.base);
            cg_b_s(";\n");
        }
        ri += 1;
    }
    g_cg_b_save.pop_n(rel_end - rel_base);

    var li: i64 = 0;
    while li < loc_cnt {
        cg_b_ind();
        cg_b_str(g_cg_b_str2[loc_n_base + li]);
        cg_b_s(" = ");
        cg_b_str(state);
        cg_b_c('v');
        cg_b_i64(g_cg_b_u32[loc_j_base + li]);
        cg_b_s(";\n");
        li += 1;
    }
    g_cg_b_u32.pop_n(loc_cnt);
    g_cg_b_str2.pop_n(loc_cnt);

    let loan_count = cg_task_loan_count(ci.task_loans_off, ci.task_loans_len,
                                        ci.task_slots_off, ci.task_slots_len);
    cg_l1("if (cancelling) {");
    g_cg_ind += 1;
    cg_emit_exit_restores(0, false, false);
    j = 0;
    while j < ci.task_vals_len {
        let vid = g_tc_task_vals[(ci.task_vals_off + j) as i64];
        let vd = g_tc_vars[vid as i64];
        if (vd.flags & (VF_TASK_STORAGE | VF_TASK_PINNED)) == 0 && tc_is_erased_task_type(vd.type_id) {
            let local = cg_var_loc(vid);
            let sp_top = cg_sp_top();
            let loc = cg_caller_loc(n.fileidx, n.line);
            let tok = cg_sanitize("token");
            cg_b_ind();
            cg_b_s("k_erased_task_cancel(");
            cg_b_str(local.s);
            cg_b_c('.');
            cg_b_str(tok);
            cg_b_s(", ");
            cg_b_str(sp_top);
            cg_b_s(", ");
            cg_b_str(loc);
            cg_b_s(");\n");
            cg_b_ind();
            cg_b_str(local.s);
            cg_b_c('.');
            cg_b_str(tok);
            cg_b_s(" = 0;\n");
        }
        j += 1;
    }
    if loan_count > 0 {
        cg_b_ind();
        cg_b_s("k_task_loans_close(f->loans, ");
        cg_b_i64(loan_count);
        cg_b_s(");\n");
    }
    cg_mark_flush_all();
    cg_l1("return K_TASK_POLL_ERROR;");
    g_cg_ind -= 1;
    cg_l1("}");

    if child != NO_ID {
        if g_cg_sinfo[child as i64].needssp {
            cg_b_ind();
            cg_b_str(state);
            cg_b_s("child.sp = k_sp;\n");
        }
        let step = cg_t();
        cg_b_ind();
        cg_b_s("k_task_poll ");
        cg_b_str(step);
        cg_b_s(" = k_task_embedded_poll(&f->child);\n");
        cg_b_ind();
        cg_b_s("if (");
        cg_b_str(step);
        cg_b_s(" != K_TASK_POLL_READY) return ");
        cg_b_str(step);
        cg_b_s(";\n");
        // Local stacks were released: offset 0
        let sc_slot = cg_stk_slot(g_cg_curspec);
        let sc_id = g_cg_stk_calls.len as u32;
        g_cg_stk_calls.push(CgStackCall {
            callee:  child,
            offset:  0,
            fileidx: n.fileidx,
            line:    n.line,
            next:    g_cg_stk_call_head[sc_slot],
        });
        g_cg_stk_call_head[sc_slot] = sc_id;
    }
    if loan_count > 0 {
        cg_b_ind();
        cg_b_s("k_task_loans_close(f->loans, ");
        cg_b_i64(loan_count);
        cg_b_s(");\n");
    }
    j = 0;
    while j < ci.task_ops_len {
        let op = g_tc_task_ops[(ci.task_ops_off + j) as i64];
        cg_b_ind();
        cg_b_str(cg_tf_get_op_name(op.nid));
        cg_b_s(" = ");
        cg_b_str(state);
        cg_b_s("operand");
        cg_b_i64(j);
        cg_b_s(";\n");
        j += 1;
    }
    cg_l1("f->suspended = 0;");
    if ci.rettypes_len == 0 { return; }
    if child == NO_ID {
        out_rets.push(cg_cat_sc(state, "value"));
        return;
    }
    cg_emit_task_result_take(child, cg_cat_sc(state, "child."), d0, dst_base, dst_len, out_rets, spare);
}

fn cg_find_task_scope(ctrl_vid: u32) -> i64 {
    var i = g_cg_taskscopes.len - 1;
    while i >= 0 {
        if g_cg_taskscopes[i].active && g_cg_taskscopes[i].ctrl_vid == ctrl_vid {
            return i;
        }
        i -= 1;
    }
    return -1;
}

recursive fn cg_emit_task_scope_begin(call_nid: u32) {
    g_cg_usestasks = true;
    let n = g_ast_nodes[call_nid as i64];
    let cd = g_ast_calls[n.b as i64];
    let ci = g_tc_calls[g_tc_naux[call_nid as i64] as i64];
    let sname = cg_t();
    let t_off = g_cg_taskscope_tasks.len as u32;
    cg_b_ind();
    cg_b_s("k_task_scope ");
    cg_b_str(sname);
    cg_b_s(" = {0};\n");
    var i: u32 = 0;
    while i < ci.scope_tasks_len {
        let spec = g_tc_spec_ids[(ci.scope_tasks_off + i) as i64];
        let frame = cg_t();
        let task = cg_t();
        let gen = g_cg_taskcode[spec as i64];
        cg_b_ind();
        cg_b_str(gen.frame);
        cg_b_c(' ');
        cg_b_str(frame);
        cg_b_s(" = {0};\n");
        cg_b_ind();
        cg_b_s("k_task ");
        cg_b_str(task);
        cg_b_s(" = {0};\n");
        let arg_nid = g_ast_node_ids[(cd.args_off + i) as i64];
        let it0 = g_tc_type_ids[g_tc_specs[spec as i64].argtypes_off as i64];
        cg_gen_any(arg_nid, CgDst { k: DK_LVALUE, s: cg_cat_sc(frame, ".initial"), t: it0 });
        if g_cg_termjump {
            g_cg_taskscope_tasks.pop_n(g_cg_taskscope_tasks.len - t_off);
            return;
        }
        let an = g_ast_nodes[arg_nid as i64];
        if g_cg_sinfo[spec as i64].located {
            cg_b_ind();
            cg_b_str(frame);
            cg_b_s(".at = ");
            cg_b_str(cg_caller_loc(an.fileidx, an.line));
            cg_b_s(";\n");
        }
        var o_off: u32 = 0;
        var o_len: u32 = 0;
        if i < ci.scope_loans_len {
            let lr = g_tc_scope_loan_runs[(ci.scope_loans_off + i) as i64];
            o_off = lr.off;
            o_len = lr.len;
        }
        var w_off: u32 = 0;
        var w_len: u32 = 0;
        if i < ci.scope_res_len {
            let rr = g_tc_scope_res_runs[(ci.scope_res_off + i) as i64];
            w_off = rr.off;
            w_len = rr.len;
        }
        var s_off: u32 = 0;
        var s_len: u32 = 0;
        if i < ci.scope_slots_len {
            let sr = g_tc_scope_slot_runs[(ci.scope_slots_off + i) as i64];
            s_off = sr.off;
            s_len = sr.len;
        }
        let shared_cnt = cg_task_loan_count(o_off, o_len, s_off, s_len);
        let loan_cnt = shared_cnt + cg_task_resize_loan_count(w_off, w_len);
        var loans = CgStr {};
        if loan_cnt > 0 {
            loans = cg_t();
            cg_b_ind();
            cg_b_s("k_task_loan ");
            cg_b_str(loans);
            cg_b_c('[');
            cg_b_i64(loan_cnt);
            cg_b_s("];\n");
            let task_ptr = cg_cat_ss("&", task);
            cg_emit_shared_task_loans(o_off, o_len, s_off, s_len, loans, task_ptr,
                                      it0, cg_cat_sc(frame, ".initial"), NO_ID);
            cg_emit_task_loans(w_off, w_len, true, loans, task_ptr, true,
                               an.fileidx, an.line, shared_cnt, 0, 0);
        }
        g_cg_taskscope_tasks.push(CgTaskScopeTask {
            spec:       spec,
            task:       task,
            frame:      frame,
            loans:      loans,
            loan_count: loan_cnt,
        });
        i += 1;
    }
    let t_len = (g_cg_taskscope_tasks.len as u32) - t_off;
    cg_b_ind();
    cg_b_s("if (!k_task_scope_init(&");
    cg_b_str(sname);
    cg_b_s(", ");
    cg_b_i64(t_len);
    cg_b_s(")) k_abort(K_E_TAG, ");
    cg_b_str(cg_loc_args(n.fileidx, n.line));
    cg_b_s(");\n");
    cg_b_ind();
    cg_b_s("k_task_scope_hosted(&");
    cg_b_str(sname);
    cg_b_s(");\n");
    var ti: u32 = 0;
    while ti < t_len {
        let tk = g_cg_taskscope_tasks[(t_off + ti) as i64];
        cg_b_ind();
        cg_b_s("if (!k_task_init(&");
        cg_b_str(tk.task);
        cg_b_s(", &");
        cg_b_str(tk.frame);
        cg_b_s(", &");
        cg_b_str(g_cg_taskcode[tk.spec as i64].ops);
        cg_b_s(") || !k_task_scope_submit(&");
        cg_b_str(sname);
        cg_b_s(", &");
        cg_b_str(tk.task);
        cg_b_s(")) k_abort(K_E_TAG, ");
        cg_b_str(cg_loc_args(n.fileidx, n.line));
        cg_b_s(");\n");
        ti += 1;
    }
    let ctrl = if ci.scope_ctrl != NO_ID { ci.scope_ctrl } else { g_tc_var_ids[ci.fv_params_off as i64] };
    g_cg_taskscopes.push(CgTaskScopeRec {
        ctrl_vid:  ctrl,
        name:      sname,
        fileidx:   n.fileidx,
        line:      n.line,
        tasks_off: t_off,
        tasks_len: t_len,
        active:    true,
    });
    g_cg_cscopes[g_cg_cscopes.len - 1].task_controller = ctrl;
}

recursive fn cg_task_scope_poll_effects(sc_idx: i64, fileidx: i32, line: u32, out_eff: i32[>..<]&) {
    let sc = g_cg_taskscopes[sc_idx];
    cg_b_ind();
    cg_b_str(sc.name);
    cg_b_s(".cur_sp = ");
    cg_b_str(cg_sp_top());
    cg_b_s(";\n");
    var ti: u32 = 0;
    while ti < sc.tasks_len {
        let tk = g_cg_taskscope_tasks[(sc.tasks_off + ti) as i64];
        if g_cg_sinfo[tk.spec as i64].needssp {
            cg_no_stack_across_cycle_call(tk.spec, fileidx, line);
            cg_note_stack_call(tk.spec, fileidx, line);
            cg_b_ind();
            cg_b_str(tk.frame);
            cg_b_s(".sp = ");
            cg_b_str(cg_sp_top());
            cg_b_s(";\n");
        }
        let reach = cg_sync_reach(tk.spec, 0, 0, 0, 0);
        cg_mark_flush(reach);
        out_eff.push(reach);
        ti += 1;
    }
    if sc.dyn_sp != NO_ID {
        cg_no_stack_across_cycle_call(sc.dyn_sp, fileidx, line);
        cg_note_stack_call(sc.dyn_sp, fileidx, line);
        let reach = cg_sync_reach(sc.dyn_sp, 0, 0, 0, 0);
        cg_mark_flush(reach);
        out_eff.push(reach);
    }
}

recursive fn cg_emit_task_scope_close(ctrl_vid: u32) {
    let sc_idx = cg_find_task_scope(ctrl_vid);
    if sc_idx < 0 { return; }
    let sc = g_cg_taskscopes[sc_idx];
    let eb = g_cg_b_i32.len;
    cg_task_scope_poll_effects(sc_idx, sc.fileidx, sc.line, g_cg_b_i32);
    let ee = g_cg_b_i32.len;
    cg_b_ind();
    cg_b_s("k_task_scope_shutdown(&");
    cg_b_str(sc.name);
    cg_b_s(");\n");
    cg_b_ind();
    cg_b_s("while (");
    cg_b_str(sc.name);
    cg_b_s(".count) k_task_scope_wait_step(&");
    cg_b_str(sc.name);
    cg_b_s(");\n");
    cg_b_ind();
    cg_b_s("k_task_scope_release(&");
    cg_b_str(sc.name);
    cg_b_s(");\n");
    var ti: u32 = 0;
    while ti < sc.tasks_len {
        let tk = g_cg_taskscope_tasks[(sc.tasks_off + ti) as i64];
        cg_emit_task_result_close_l(tk.spec, cg_cat_sc(tk.frame, "."));
        if tk.loan_count > 0 {
            cg_b_ind();
            cg_b_s("k_task_loans_close(");
            cg_b_str(tk.loans);
            cg_b_s(", ");
            cg_b_i64(tk.loan_count);
            cg_b_s(");\n");
        }
        ti += 1;
    }
    var ei = eb;
    while ei < ee {
        cg_mark_reload(g_cg_b_i32[ei]);
        ei += 1;
    }
    g_cg_b_i32.pop_n(ee - eb);
}

recursive fn cg_emit_task_scope_operation(call_nid: u32, d0: CgDst, dst_base: i64, dst_len: i64, out_rets: CgStr[>..<]&) {
    let n = g_ast_nodes[call_nid as i64];
    let cd = g_ast_calls[n.b as i64];
    let ci = g_tc_calls[g_tc_naux[call_nid as i64] as i64];
    let sc_idx = cg_find_task_scope(ci.scope_ctrl);
    let sc = g_cg_taskscopes[sc_idx];
    if (ci.flags & CF_SCOPE_ACTIVE) != 0 {
        let cnt = cg_t();
        cg_b_ind();
        cg_b_str(cg_ct0(g_tc_prim_ints[IS_I64 as i64]));
        cg_b_c(' ');
        cg_b_str(cnt);
        cg_b_s(" = (int64_t)");
        cg_b_str(sc.name);
        cg_b_s(".count;\n");
        out_rets.push(cnt);
        return;
    }
    if (ci.flags & CF_SCOPE_FINISHED) != 0 {
        let done = cg_t();
        let tk = g_cg_taskscope_tasks[(sc.tasks_off + ci.scope_slot) as i64];
        cg_b_ind();
        cg_b_str(cg_ct0(g_tc_prim_bool));
        cg_b_c(' ');
        cg_b_str(done);
        cg_b_s(" = k_task_terminal(");
        cg_b_str(tk.task);
        cg_b_s(".state);\n");
        out_rets.push(done);
        return;
    }
    if (ci.flags & CF_SCOPE_SPAWN) != 0 {
        let tval = cg_gen_x(g_ast_node_ids[cd.args_off as i64]);
        var lim = CgStr {};
        if cd.args_len >= 2 {
            let i64t = g_tc_prim_ints[IS_I64 as i64];
            lim = cg_snapshot(i64t, cg_gen_xd(g_ast_node_ids[(cd.args_off + 1) as i64], i64t));
        }
        if ci.spec_id != NO_ID { g_cg_taskscopes[sc_idx].dyn_sp = ci.spec_id; }
        let eb = g_cg_b_i32.len;
        cg_task_scope_poll_effects(sc_idx, n.fileidx, n.line, g_cg_b_i32);
        let ee = g_cg_b_i32.len;
        let ok = cg_t();
        let tok = cg_sanitize("token");
        cg_b_ind();
        cg_b_str(cg_ct0(g_tc_prim_bool));
        cg_b_c(' ');
        cg_b_str(ok);
        cg_b_s(" = k_task_scope_spawn(&");
        cg_b_str(sc.name);
        cg_b_s(", ");
        cg_b_str(tval);
        cg_b_c('.');
        cg_b_str(tok);
        cg_b_s(", ");
        cg_b_str(cg_sp_top());
        cg_b_s(", ");
        cg_b_str(cg_caller_loc(n.fileidx, n.line));
        cg_b_s(", ");
        if cd.args_len >= 2 { cg_b_str(lim); } else { cg_b_s("0"); }
        cg_b_s(");\n");
        out_rets.push(ok);
        var ei = eb;
        while ei < ee { cg_mark_reload(g_cg_b_i32[ei]); ei += 1; }
        g_cg_b_i32.pop_n(ee - eb);
        return;
    }
    if (ci.flags & CF_SCOPE_JOIN_ALL) != 0 {
        let eb = g_cg_b_i32.len;
        cg_task_scope_poll_effects(sc_idx, n.fileidx, n.line, g_cg_b_i32);
        let ee = g_cg_b_i32.len;
        cg_b_ind();
        cg_b_s("while (");
        cg_b_str(sc.name);
        cg_b_s(".count) k_task_scope_wait_step(&");
        cg_b_str(sc.name);
        cg_b_s(");\n");
        var ei = eb;
        while ei < ee { cg_mark_reload(g_cg_b_i32[ei]); ei += 1; }
        g_cg_b_i32.pop_n(ee - eb);
        return;
    }
    var dur = CgStr {};
    if (ci.flags & CF_SCOPE_WAITFOR) != 0 {
        let i64t = g_tc_prim_ints[IS_I64 as i64];
        dur = cg_snapshot(i64t, cg_gen_xd(g_ast_node_ids[cd.args_off as i64], i64t));
    }
    let eb = g_cg_b_i32.len;
    cg_task_scope_poll_effects(sc_idx, n.fileidx, n.line, g_cg_b_i32);
    let ee = g_cg_b_i32.len;
    if (ci.flags & (CF_SCOPE_STEP | CF_SCOPE_WAIT | CF_SCOPE_WAITFOR)) != 0 {
        cg_b_ind();
        if (ci.flags & CF_SCOPE_STEP) != 0 {
            cg_b_s("k_task_scope_step(&");
            cg_b_str(sc.name);
            cg_b_s(");\n");
        } else if (ci.flags & CF_SCOPE_WAIT) != 0 {
            cg_b_s("k_task_scope_wait_step(&");
            cg_b_str(sc.name);
            cg_b_s(");\n");
        } else {
            cg_b_s("k_task_scope_wait_for(&");
            cg_b_str(sc.name);
            cg_b_s(", ");
            cg_b_str(dur);
            cg_b_s(");\n");
        }
        let rem = cg_t();
        cg_b_ind();
        cg_b_str(cg_ct0(g_tc_prim_bool));
        cg_b_c(' ');
        cg_b_str(rem);
        cg_b_s(" = ");
        cg_b_str(sc.name);
        cg_b_s(".count != 0;\n");
        out_rets.push(rem);
        var ei = eb;
        while ei < ee { cg_mark_reload(g_cg_b_i32[ei]); ei += 1; }
        g_cg_b_i32.pop_n(ee - eb);
        return;
    }
    let target = g_cg_taskscope_tasks[(sc.tasks_off + ci.scope_slot) as i64];
    if (ci.flags & CF_SCOPE_CANCEL) != 0 {
        cg_b_ind();
        cg_b_s("k_task_cancel(&");
        cg_b_str(target.task);
        cg_b_s(");\n");
    }
    cg_b_ind();
    cg_b_s("while (!k_task_terminal(");
    cg_b_str(target.task);
    cg_b_s(".state)) k_task_scope_wait_step(&");
    cg_b_str(sc.name);
    cg_b_s(");\n");
    if (ci.flags & CF_SCOPE_JOIN) != 0 {
        cg_b_ind();
        cg_b_s("if (");
        cg_b_str(target.task);
        cg_b_s(".state != K_TASK_SUCCEEDED) k_abort(K_E_TAG, ");
        cg_b_str(cg_loc_args(n.fileidx, n.line));
        cg_b_s(");\n");
    }
    var ei = eb;
    while ei < ee { cg_mark_reload(g_cg_b_i32[ei]); ei += 1; }
    g_cg_b_i32.pop_n(ee - eb);
    if (ci.flags & CF_SCOPE_JOIN) != 0 {
        cg_emit_task_result_take(target.spec, cg_cat_sc(target.frame, "."), d0, dst_base, dst_len, out_rets);
    }
}

fn cg_emit_box_task(child_sp: u32, erased_sp: u32, init_val: CgStr) -> CgStr {
    g_cg_usestasks = true;
    var bname = CgStr {};
    var i: i64 = 0;
    while i < g_cg_task_boxes.len {
        if g_cg_task_boxes[i].child_sp == child_sp && g_cg_task_boxes[i].erased_sp == erased_sp {
            bname = g_cg_task_boxes[i].cname;
            break;
        }
        i += 1;
    }
    let rct = cg_ct0(g_tc_type_ids[g_tc_specs[erased_sp as i64].argtypes_off as i64]);
    let tmp = cg_t();
    cg_b_ind();
    cg_b_str(rct);
    cg_b_c(' ');
    cg_b_str(tmp);
    cg_b_s(" = ");
    cg_b_str(bname);
    cg_b_c('(');
    cg_b_str(init_val);
    cg_b_s(");\n");
    return tmp;
}

// ============================================================================
// Part 6: SyncReach, Calls, Callables, Externs, Dispatch & Function Values
//         (`src/codegen_frames.h:28-140`, `src/codegen_calls.h`,
//          `src/codegen_stmts.h:1319-1374`)
// ============================================================================

recursive fn cg_handed_stacks(nid: u32) -> CgStr {
    var c = nid;
    var comp_fi: i32 = -1;
    if c != NO_ID && g_ast_nodes[c as i64].kind == NK_UNARY && g_ast_nodes[c as i64].op == TK_BITAND {
        c = g_ast_nodes[c as i64].a;
    }
    while c != NO_ID && g_ast_nodes[c as i64].kind == NK_DOT {
        let dn = g_ast_nodes[c as i64];
        if g_tc_nbi[c as i64] != B_NONE || (g_tc_nflags[c as i64] & TCNF_VARIANT_CONST) != 0 {
            return CgStr {};
        }
        comp_fi = g_tc_naux[c as i64] as i32;
        c = dn.a;
        if c != NO_ID && g_ast_nodes[c as i64].kind != NK_IDENT {
            let ct = tc_get_node_ty(c);
            if ct != NO_ID && g_ast_types[ct as i64].kind == TY_REF { return CgStr {}; }
        }
    }
    if c == NO_ID || g_ast_nodes[c as i64].kind != NK_IDENT { return CgStr {}; }
    var v = g_tc_nsym[c as i64];
    if v != NO_ID && comp_fi >= 0 && cg_is_root(g_tc_vars[v as i64].type_id) {
        let vd = g_tc_vars[v as i64];
        if (comp_fi as u32) < vd.comps_len {
            v = g_tc_var_ids[(vd.comps_off + (comp_fi as u32)) as i64];
        }
    }
    while v != NO_ID && v < g_cg_refalias_ep.len && g_cg_refalias_ep[v as i64] == g_cg_fn_ep {
        v = g_cg_refalias[v as i64];
    }
    if v == NO_ID { return CgStr {}; }
    let vd = g_tc_vars[v as i64];
    if vd.type_id == NO_ID { return CgStr {}; }
    if !cg_is_resz(vd.type_id) && (!cg_is_fat_ref(vd.type_id) || (vd.flags & VF_ISVAR) != 0) {
        return CgStr {};
    }
    if (vd.flags & VF_ISGLOBAL) == 0 && !(v < g_cg_vname_ep.len && g_cg_vname_ep[v as i64] == g_cg_fn_ep) {
        return CgStr {};
    }
    var lv = cg_var_loc(v);
    if g_ast_types[lv.t as i64].kind == TY_REF { cg_deref_loc(lv); }
    if lv.stk.len == 0 { return CgStr {}; }
    let off = cg_str_begin();
    cg_str_push_str(lv.stk);
    cg_str_push_c(1);
    cg_str_push_str(lv.flstk);
    cg_str_push_c(1);
    return cg_str_end(off);
}

fn cg_fo_tail_step(x: u32) -> u32 {
    if !cg_is_frame_obj(x) { return NO_ID; }
    let inst = g_tc_sinsts[cg_si(x) as i64];
    let st = g_ast_structs[inst.st_id as i64];
    let lr = tc_last_real_field(st.fields_off, st.fields_len);
    if lr < 0 { return NO_ID; }
    return g_tc_type_ids[(inst.ftypes_off + (lr as u32)) as i64];
}

recursive fn cg_sr_global_may_alias(t: u32, c_base: i64, c_end: i64) -> bool {
    if t == NO_ID || cg_holds_fat_ref(t) { return true; }
    let at = g_ast_types[t as i64];
    if at.kind == TY_ARRAY && !cg_is_bytes_t(at.sub) && !cg_holds_fat_ref(at.sub) {
        var ci = c_base;
        while ci < c_end {
            let pt0 = g_cg_b_u32_3[ci];
            var a = t;
            while a != NO_ID {
                var b = pt0;
                while b != NO_ID {
                    if cg_teq(b, a) { return true; }
                    b = cg_fo_tail_step(b);
                }
                a = cg_fo_tail_step(a);
            }
            ci += 1;
        }
        return false;
    }
    if cg_is_root(t) {
        let inst = g_tc_sinsts[cg_si(t) as i64];
        var fi: u32 = 0;
        while fi < inst.ftypes_len {
            let ft = g_tc_type_ids[(inst.ftypes_off + fi) as i64];
            if ft != NO_ID && (cg_is_bytes_t(ft) || cg_holds_fat_ref(ft)) &&
               cg_sr_global_may_alias(ft, c_base, c_end) {
                return true;
            }
            fi += 1;
        }
        return false;
    }
    return true;
}

// Compute the SyncReach record ID (-1 = "*", >=0 = index in g_cg_fn_reaches)
// from args[args_off..args_off+args_len] in g_cg_b_str2 and an[an_off..an_off+an_len] in g_cg_b_u32.
recursive fn cg_sync_reach(callee: u32, args_off: i64, args_len: i64, an_off: i64, an_len: i64) -> i32 {
    let ki = g_cg_sinfo[callee as i64];
    if !g_cg_cachetops || ki.readsalltops || ki.glb_has_fat { return -1; }
    var fi: u32 = 0;
    while fi < ki.fv_len {
        let fv = g_cg_sinfo_fvs[(ki.fv_off + fi) as i64];
        let fvd = g_tc_vars[fv as i64];
        if fvd.ru_mode != RU_NONE || (fvd.type_id != NO_ID && cg_holds_fat_ref(fvd.type_id)) {
            return -1;
        }
        fi += 1;
    }
    let csp = g_tc_specs[callee as i64];
    let hmark = cg_nest_mark();
    var i: u32 = 0;
    while i < csp.argtypes_len {
        let pt = g_tc_type_ids[(csp.argtypes_off + i) as i64];
        if !cg_is_pool_param(callee, i) && !cg_holds_fat_ref(pt) {
            i += 1;
            continue;
        }
        if i >= an_len || g_ast_types[pt as i64].kind != TY_REF ||
           cg_holds_fat_ref(g_ast_types[pt as i64].sub) {
            cg_nest_pop(hmark);
            return -1;
        }
        let st = cg_handed_stacks(g_cg_b_u32[an_off + i]);
        if st.len == 0 {
            cg_nest_pop(hmark);
            return -1;
        }
        cg_nest_str(st);
        i += 1;
    }
    if (g_cg_reftops || g_cg_topdst || g_cg_topcap) && ki.hasrf {
        cg_nest_pop(hmark);
        return -1;
    }
    if (g_cg_reftops || g_cg_topdst) && ki.glb_len > 0 {
        if g_cg_curspec == NO_ID {
            cg_nest_pop(hmark);
            return -1;
        }
        let cur = g_tc_specs[g_cg_curspec as i64];
        let cbase = g_cg_b_u32_3.len;
        if g_cg_reftops {
            var pi: u32 = 0;
            while pi < cur.argtypes_len {
                let pt = g_tc_type_ids[(cur.argtypes_off + pi) as i64];
                if cg_is_fat_ref(pt) {
                    g_cg_b_u32_3.push(g_ast_types[pt as i64].sub);
                } else if g_ast_types[pt as i64].kind == TY_REF && cg_is_root(g_ast_types[pt as i64].sub) {
                    let inst = g_tc_sinsts[cg_si(g_ast_types[pt as i64].sub) as i64];
                    var k: u32 = 0;
                    while k < inst.ftypes_len {
                        let ft = g_tc_type_ids[(inst.ftypes_off + k) as i64];
                        if ft != NO_ID && cg_is_resz(ft) { g_cg_b_u32_3.push(ft); }
                        k += 1;
                    }
                }
                pi += 1;
            }
        }
        if g_cg_topdst {
            var ri: u32 = 0;
            while ri < cur.rets_len {
                let rt = g_tc_type_ids[(cur.rets_off + ri) as i64];
                if cg_is_bytes_t(rt) { g_cg_b_u32_3.push(rt); }
                ri += 1;
            }
        }
        let cend = g_cg_b_u32_3.len;
        var aliased = false;
        var gi: u32 = 0;
        while gi < ki.glb_len {
            let d = g_cg_sinfo_glbs[(ki.glb_off + gi) as i64];
            if d == NO_ID || cg_sr_global_may_alias(g_tc_vars[d as i64].type_id, cbase, cend) {
                aliased = true;
                break;
            }
            gi += 1;
        }
        g_cg_b_u32_3.pop_n(cend - cbase);
        if aliased {
            cg_nest_pop(hmark);
            return -1;
        }
    }
    var ai: i64 = 0;
    while ai < args_len {
        cg_nest_str(g_cg_b_str2[args_off + ai]);
        cg_nest_c(1);
        ai += 1;
    }
    let extra = cg_reach_from_nest(hmark);
    let coff = g_cg_fn_reach_callees.len as u32;
    var clen: u32 = 0;
    if ki.glb_len > 0 && g_cg_cs_glb_words > 0 && callee < g_cg_cs_sp_lidx.len {
        let eli = g_cg_cs_sp_lidx[callee as i64];
        if eli >= 0 {
            g_cg_fn_reach_callees.push(eli);
            clen = 1;
        }
    }
    let rid = g_cg_fn_reaches.len as i32;
    g_cg_fn_reaches.push(CgReachRec { extra: extra, callees_off: coff, callees_len: clen });
    return rid;
}

fn cg_spec_needs_target(callee: u32, target: u32) -> bool {
    if callee == NO_ID || target == NO_ID { return false; }
    var i: i64 = 0;
    while i < g_tc_needs.len {
        let nd = g_tc_needs[i];
        if nd.spec_id == callee && nd.target_spec == target { return true; }
        i += 1;
    }
    return false;
}

fn cg_call_ret_count(call_nid: u32) -> u32 {
    if call_nid == NO_ID { return 0; }
    if bce_has_cinfo(call_nid) {
        return g_tc_calls[g_tc_naux[call_nid as i64] as i64].rettypes_len;
    }
    let bi = g_tc_nbi[call_nid as i64];
    if bi != B_NONE {
        if bi == B_QPOLL || bi == B_FROM_BYTES { return 2; }
        if bi == B_QGET {
            let cd = g_ast_calls[g_ast_nodes[call_nid as i64].b as i64];
            return if cd.args_len > 0 { 2 } else { 1 };
        }
        let ct = tc_get_node_ty(call_nid);
        return if cg_is_void_t(ct) { 0 } else { 1 };
    }
    let sp = g_tc_nsym[call_nid as i64];
    if sp != NO_ID && sp < g_tc_specs.len { return g_tc_specs[sp as i64].rets_len; }
    let ct = tc_get_node_ty(call_nid);
    return if cg_is_void_t(ct) { 0 } else { 1 };
}

fn cg_call_ret_type(call_nid: u32, idx: u32) -> u32 {
    if call_nid == NO_ID { return NO_ID; }
    let bi_top = g_tc_nbi[call_nid as i64];
    if bi_top == B_STR && idx == 0 { return cg_grow_u8(); }
    if bi_top == B_TO_BYTES && idx == 0 {
        let cn_tb = g_ast_nodes[call_nid as i64];
        let has_r_tb = cn_tb.a != NO_ID && g_ast_nodes[cn_tb.a as i64].kind == NK_DOT && g_ast_nodes[cn_tb.a as i64].a != NO_ID;
        let tot_tb = g_ast_calls[cn_tb.b as i64].args_len + (if has_r_tb { 1 } else { 0 });
        if tot_tb == 1 { return cg_grow_u8(); }
    }
    if bce_has_cinfo(call_nid) {
        let ci = g_tc_calls[g_tc_naux[call_nid as i64] as i64];
        if ci.rettypes_len > 0 && idx < ci.rettypes_len {
            return g_tc_type_ids[(ci.rettypes_off + idx) as i64];
        }
        if ci.dispatch_len > 0 {
            let dsp0 = g_tc_spec_ids[ci.dispatch_off as i64];
            if dsp0 != NO_ID && dsp0 < g_tc_specs.len && idx < g_tc_specs[dsp0 as i64].rets_len {
                return g_tc_type_ids[(g_tc_specs[dsp0 as i64].rets_off + idx) as i64];
            }
        }
        if ci.spec_id != NO_ID && ci.spec_id < g_tc_specs.len && idx < g_tc_specs[ci.spec_id as i64].rets_len {
            return g_tc_type_ids[(g_tc_specs[ci.spec_id as i64].rets_off + idx) as i64];
        }
    }
    let bi = g_tc_nbi[call_nid as i64];
    if bi != B_NONE {
        if idx == 0 && (bi == B_PUSH || bi == B_ALLOC_REF || bi == B_POP) {
            let cn_b = g_ast_nodes[call_nid as i64];
            let recv_n = if cn_b.a != NO_ID && g_ast_nodes[cn_b.a as i64].kind == NK_DOT { g_ast_nodes[cn_b.a as i64].a }
                         else if g_ast_calls[cn_b.b as i64].args_len > 0 { g_ast_node_ids[g_ast_calls[cn_b.b as i64].args_off as i64] }
                         else { NO_ID };
            if recv_n != NO_ID {
                let rnt = tc_get_node_ty(recv_n);
                let arr_t = if rnt != NO_ID && tc_is_plain_ref(rnt) { g_ast_types[rnt as i64].sub } else { rnt };
                if arr_t != NO_ID && g_ast_types[arr_t as i64].kind == TY_ARRAY && g_ast_types[arr_t as i64].sub != NO_ID {
                    let elem_t = g_ast_types[arr_t as i64].sub;
                    if bi == B_POP { return tc_load_type(elem_t); }
                    return tc_ref_to(elem_t, cn_b.fileidx, cn_b.line, cn_b.col, false, false);
                }
            }
        }
        if idx == 0 { return tc_get_node_ty(call_nid); }
        if idx == 1 && (bi == B_QPOLL || bi == B_FROM_BYTES || bi == B_QGET) {
            return g_tc_prim_bool;
        }
        return NO_ID;
    }
    let sp = g_tc_nsym[call_nid as i64];
    if sp != NO_ID && sp < g_tc_specs.len {
        let s = g_tc_specs[sp as i64];
        if idx < s.rets_len { return g_tc_type_ids[(s.rets_off + idx) as i64]; }
    }
    if idx == 0 { return tc_get_node_ty(call_nid); }
    return NO_ID;
}

fn cg_emit_slide_prefix(base: CgStr, ls: i8, stk: CgStr, lenlv: CgStr) {
    var metasz = CgStr {};
    var count = CgStr {};
    if ls == IS_VARINT {
        metasz = cg_cat_s_str_s("K_ULEB_SIZE(", base, ")");
        count = cg_cat_s_str_s("K_ULEB_READ(", base, ")");
    } else {
        metasz = cg_str_i64(cg_int_size(ls));
        let off = cg_str_begin();
        cg_str_push_s("(int64_t)*(");
        cg_str_push_s(cg_int_ct(ls, true));
        cg_str_push_s(" *)");
        cg_str_push_str(base);
        count = cg_str_end(off);
    }
    let ms = cg_t();
    cg_b_ind();
    cg_b_s("int64_t ");
    cg_b_str(ms);
    cg_b_s(" = ");
    cg_b_str(metasz);
    cg_b_s(";\n");
    cg_b_ind();
    cg_b_str(lenlv);
    cg_b_s(" = ");
    cg_b_str(count);
    cg_b_s(";\n");
    cg_b_ind();
    cg_b_s("k_memmove(");
    cg_b_str(base);
    cg_b_s(", ");
    cg_b_str(base);
    cg_b_s(" + ");
    cg_b_str(ms);
    cg_b_s(", (size_t)(");
    cg_b_str(cg_top(stk));
    cg_b_s(" - ");
    cg_b_str(base);
    cg_b_s(" - ");
    cg_b_str(ms);
    cg_b_s("));\n");
    cg_b_ind();
    cg_b_str(cg_top_w(stk));
    cg_b_s(" -= ");
    cg_b_str(ms);
    cg_b_s(";\n");
}

fn cg_callable_thunk(target: u32, owning: bool) -> CgStr {
    let key = cg_cat_si(if owning { "1:" } else { "0:" }, target);
    let ok, existing = cg_strmap_get(g_cg_cthk_tbl[..], key);
    if ok { return existing; }
    let name = cg_unique_s("k_callable_call");
    let _ = cg_strmap_put(g_cg_cthk_tbl, g_cg_cthk_cnt, key, name);
    let sp = g_tc_specs[target as i64];
    let sf = g_ast_fns[sp.fn_id as i64];
    let info = g_cg_sinfo[target as i64];
    cg_out_s(g_cg_callable_code, "static void ");
    cg_out_str(g_cg_callable_code, name);
    cg_out_s(g_cg_callable_code, "(const void *environment, void *const *inputs, void *const *results, int64_t sp, const k_loc *at) {\n");
    let abase = g_cg_b_str2.len;
    var stack_copy = false;
    let hidden: u32 = if sf.closure_body != NO_ID { 1 } else { 0 };
    var i: u32 = 0;
    while i < sp.argtypes_len {
        let ty = g_tc_type_ids[(sp.argtypes_off + i) as i64];
        let ct = cg_ct0(ty);
        let env_arg = i < hidden;
        let addr = if env_arg { cg_str_add("environment") }
                   else { cg_cat_sc(cg_cat_si("inputs[", (i - hidden)), "]") };
        let poff = cg_str_begin();
        cg_str_push_s("((");
        if env_arg { cg_str_push_s("const "); }
        cg_str_push_str(ct);
        cg_str_push_s(" *)");
        cg_str_push_str(addr);
        cg_str_push_c(')');
        var pointer = cg_str_end(poff);
        if env_arg && (owning || cg_ptr_abi(ty)) {
            let empty = g_ast_structs[g_tc_sinsts[cg_si(ty) as i64].st_id as i64].fields_len == 0;
            if cg_is_large_fixed(ty) {
                stack_copy = true;
                cg_out_s(g_cg_callable_code, "    k_stack *stack = K_STACK(sp);\n    uint8_t *base = stack->top;\n    ");
                cg_out_str(g_cg_callable_code, ct);
                cg_out_s(g_cg_callable_code, " *copy = (");
                cg_out_str(g_cg_callable_code, ct);
                cg_out_s(g_cg_callable_code, " *)base;\n");
                if g_cg_opts.checked_data_stacks {
                    cg_out_s(g_cg_callable_code, "    k_stack_check(base, sizeof(*copy));\n");
                }
                cg_out_s(g_cg_callable_code, "    stack->top = base + sizeof(*copy);\n");
                if owning {
                    cg_out_s(g_cg_callable_code, "    K_MEMCPY(copy, environment, sizeof(*copy));\n");
                } else {
                    cg_out_s(g_cg_callable_code, "    *copy = *");
                    cg_out_str(g_cg_callable_code, pointer);
                    cg_out_s(g_cg_callable_code, ";\n");
                }
                pointer = cg_str_add("copy");
            } else {
                if !owning {
                    cg_out_s(g_cg_callable_code, "    ");
                    cg_out_str(g_cg_callable_code, ct);
                    cg_out_s(g_cg_callable_code, " copy = *");
                    cg_out_str(g_cg_callable_code, pointer);
                    cg_out_s(g_cg_callable_code, ";\n");
                } else if empty {
                    cg_out_s(g_cg_callable_code, "    ");
                    cg_out_str(g_cg_callable_code, ct);
                    cg_out_s(g_cg_callable_code, " copy = {0};\n");
                } else {
                    cg_out_s(g_cg_callable_code, "    ");
                    cg_out_str(g_cg_callable_code, ct);
                    cg_out_s(g_cg_callable_code, " copy;\n    K_MEMCPY(&copy, environment, sizeof(copy));\n");
                }
                pointer = cg_str_add("(&copy)");
            }
        }
        if cg_ptr_abi(ty) {
            g_cg_b_str2.push(pointer);
            i += 1;
            continue;
        }
        let nfields = cg_param_field_count(ty, false);
        if nfields == 0 {
            g_cg_b_str2.push(cg_cat_ss("*", pointer));
        } else {
            var fi: i64 = 0;
            while fi < nfields {
                g_cg_b_str2.push(cg_cat_str_s_str(pointer, "->", cg_str_add(cg_param_field_mem(ty, false, fi))));
                fi += 1;
            }
        }
        i += 1;
    }
    i = 0;
    while i < sp.rets_len {
        if (i as i32) != info.cret {
            let off = cg_str_begin();
            cg_str_push_c('(');
            cg_str_push_str(cg_ct0(g_tc_type_ids[(sp.rets_off + i) as i64]));
            cg_str_push_s(" *)results[");
            cg_str_push_i64(i);
            cg_str_push_c(']');
            g_cg_b_str2.push(cg_str_end(off));
        }
        i += 1;
    }
    if info.needssp { g_cg_b_str2.push(cg_str_add(if stack_copy { "sp + 1" } else { "sp" })); }
    if info.located { g_cg_b_str2.push(cg_str_add("at")); }
    cg_out_s(g_cg_callable_code, "    ");
    if info.cret >= 0 {
        cg_out_s(g_cg_callable_code, "*(");
        cg_out_str(g_cg_callable_code, cg_ct0(g_tc_type_ids[(sp.rets_off + (info.cret as u32)) as i64]));
        cg_out_s(g_cg_callable_code, " *)results[");
        cg_out_i64(g_cg_callable_code, info.cret);
        cg_out_s(g_cg_callable_code, "] = ");
    }
    cg_out_str(g_cg_callable_code, info.cname);
    cg_out_c(g_cg_callable_code, '(');
    let aend = g_cg_b_str2.len;
    var ai = abase;
    while ai < aend {
        if ai > abase { cg_out_s(g_cg_callable_code, ", "); }
        cg_out_str(g_cg_callable_code, g_cg_b_str2[ai]);
        ai += 1;
    }
    g_cg_b_str2.pop_n(aend - abase);
    cg_out_s(g_cg_callable_code, ");\n");
    if stack_copy { cg_out_s(g_cg_callable_code, "    stack->top = base;\n"); }
    cg_out_s(g_cg_callable_code, "}\n\n");
    return name;
}

recursive fn cg_copy_callable_capture(tid: u32, src: CgStr, dst: CgStr) {
    let sz = cg_fixed_size(tid);
    if sz == 0 { return; }
    if cg_bitwise_eq(tid) {
        cg_b_ind();
        cg_b_s("K_MEMCPY(");
        cg_b_str(dst);
        cg_b_s(", &(");
        cg_b_str(src);
        cg_b_s("), ");
        cg_b_i64(sz);
        cg_b_s(");\n");
        return;
    }
    let t = g_ast_types[tid as i64];
    if t.kind == TY_STRUCT || t.kind == TY_VARIANT {
        var foff:       u32 = 0;
        var flen:       u32 = 0;
        var ftypes_off: u32 = 0;
        var lo = CgLayout {};
        if t.kind == TY_STRUCT {
            let si = cg_si(tid);
            let inst = g_tc_sinsts[si as i64];
            let st = g_ast_structs[inst.st_id as i64];
            foff = st.fields_off;
            flen = st.fields_len;
            ftypes_off = inst.ftypes_off;
            lo = cg_struct_layout(si);
        } else {
            let ei = cg_ei_var(tid);
            let vr = g_tc_vruns[(g_tc_einsts[ei as i64].vft_off + t.variant_idx) as i64];
            foff = vr.fields_off;
            flen = vr.fields_len;
            ftypes_off = vr.ftypes_off;
            lo = cg_variant_layout(ei, t.variant_idx);
        }
        var i: u32 = 0;
        while i < flen {
            let f = g_ast_fields[(foff + i) as i64];
            if !f.is_pad {
                let ft = g_tc_type_ids[(ftypes_off + i) as i64];
                let fsrc = cg_cat_str_s_str(src, ".", cg_sanitize_ast(f.name));
                let fdst = cg_cat_str_s_i(cg_parens(dst), " + ", g_cg_lo_offs[(lo.offs_off + i) as i64]);
                cg_copy_callable_capture(ft, fsrc, fdst);
            }
            i += 1;
        }
        return;
    }
    if t.kind == TY_ENUM {
        let ei = cg_ei_of(tid);
        let ein = g_tc_einsts[ei as i64];
        let en = g_ast_enums[ein.en_id as i64];
        let tag = cg_cat_sc(src, ".tag");
        let width = cg_tag_size(ein.en_id);
        cg_b_ind();
        cg_b_s("K_MEMCPY(");
        cg_b_str(dst);
        cg_b_s(", &(");
        cg_b_str(tag);
        cg_b_s("), ");
        cg_b_i64(width);
        cg_b_s(");\n");
        cg_b_ind();
        cg_b_s("switch (");
        cg_b_str(tag);
        cg_b_s(") {\n");
        g_cg_ind += 1;
        var vi: u32 = 0;
        while vi < en.vars_len {
            let vdecl = g_ast_variants[(en.vars_off + vi) as i64];
            if !cg_empty_layout(vdecl.fields_off, vdecl.fields_len) {
                cg_b_ind();
                cg_b_s("case ");
                cg_b_str(cg_tag_const(ei, vi));
                cg_b_s(": {\n");
                g_cg_ind += 1;
                let vnm = cg_sanitize_ast(vdecl.name);
                cg_copy_callable_capture(cg_variant_type(tid, vi),
                                         cg_cat_str_s_str(src, ".u.v_", vnm),
                                         cg_cat_str_s_i(cg_parens(dst), " + ", width));
                cg_l1("break;");
                g_cg_ind -= 1;
                cg_l1("}");
            }
            vi += 1;
        }
        cg_l1("default: break;");
        g_cg_ind -= 1;
        cg_l1("}");
        return;
    }
    if t.kind == TY_ARRAY {
        var length = cg_str_i64(cg_arr_size(tid));
        var prefix: i64 = 0;
        if t.akind == AK_LIMITED {
            prefix = cg_int_size(cg_len_store(tid));
            length = cg_cat_sc(src, ".len");
            cg_b_ind();
            cg_b_s("K_MEMCPY(");
            cg_b_str(dst);
            cg_b_s(", &(");
            cg_b_str(length);
            cg_b_s("), ");
            cg_b_i64(prefix);
            cg_b_s(");\n");
        }
        let stride = cg_fixed_size(t.sub);
        if cg_bitwise_eq(t.sub) {
            cg_b_ind();
            cg_b_s("K_MEMCPY((");
            cg_b_str(dst);
            cg_b_s(") + ");
            cg_b_i64(prefix);
            cg_b_s(", ");
            cg_b_str(src);
            cg_b_s(".e, (size_t)(");
            cg_b_str(length);
            cg_b_s(") * ");
            cg_b_i64(stride);
            cg_b_s(");\n");
            return;
        }
        let iv = cg_t();
        cg_b_ind();
        cg_b_s("for (int64_t ");
        cg_b_str(iv);
        cg_b_s(" = 0; ");
        cg_b_str(iv);
        cg_b_s(" < ");
        cg_b_str(length);
        cg_b_s("; ++");
        cg_b_str(iv);
        cg_b_s(") {\n");
        g_cg_ind += 1;
        let off = cg_str_begin();
        cg_str_push_c('(');
        cg_str_push_str(dst);
        cg_str_push_s(") + ");
        cg_str_push_i64(prefix);
        cg_str_push_s(" + ");
        cg_str_push_str(iv);
        cg_str_push_s(" * ");
        cg_str_push_i64(stride);
        cg_copy_callable_capture(t.sub, cg_cat_sc(cg_cat_str_s_str(src, ".e[", iv), "]"), cg_str_end(off));
        g_cg_ind -= 1;
        cg_l1("}");
        return;
    }
    cg_b_ind();
    cg_b_s("K_MEMCPY(");
    cg_b_str(dst);
    cg_b_s(", &(");
    cg_b_str(src);
    cg_b_s("), ");
    cg_b_i64(sz);
    cg_b_s(");\n");
}

recursive fn cg_emit_callable_conversion(call_nid: u32) -> CgStr {
    let n = g_ast_nodes[call_nid as i64];
    let cd = g_ast_calls[n.b as i64];
    let ci = g_tc_calls[g_tc_naux[call_nid as i64] as i64];
    let ty = g_tc_type_ids[ci.rettypes_off as i64];
    let target = ci.callable_target;
    let is_in, cap = cg_callable_cap(ty);
    let thunk = cg_callable_thunk(target, is_in);
    let result = cg_fixed_local(ty, cg_t(), CgStr {}, false, NO_ID);
    let tsp = g_tc_specs[target as i64];
    let tsf = g_ast_fns[tsp.fn_id as i64];
    if is_in {
        if cap > 0 {
            cg_b_ind();
            cg_b_s("K_MEMZERO(");
            cg_b_str(result);
            cg_b_s(".storage_g, sizeof(");
            cg_b_str(result);
            cg_b_s(".storage_g));\n");
        }
        if tsf.closure_body != NO_ID {
            let envty = g_tc_type_ids[tsp.argtypes_off as i64];
            cg_push_sc(CG_SC_STMT);
            let source = cg_fixed_local(envty, cg_t(), CgStr {}, false, NO_ID);
            cg_gen_any(g_ast_node_ids[cd.args_off as i64], cg_fresh_lv(source, envty));
            if g_ast_structs[g_tc_sinsts[cg_si(envty) as i64].st_id as i64].fields_len > 0 {
                cg_b_ind();
                cg_b_s("(void)sizeof(char[sizeof(");
                cg_b_str(source);
                cg_b_s(") <= sizeof(");
                cg_b_str(result);
                cg_b_s(".storage_g) ? 1 : -1]);\n");
                cg_copy_callable_capture(envty, source, cg_cat_sc(result, ".storage_g"));
            }
            cg_pop_sc();
        }
    } else {
        var env = cg_str_add("NULL");
        if tsf.closure_body != NO_ID {
            let a0 = g_ast_node_ids[cd.args_off as i64];
            let a0_t = tc_get_node_ty(a0);
            if a0_t != NO_ID && g_ast_types[a0_t as i64].kind == TY_REF {
                env = cg_gen_x(a0);
            } else {
                env = cg_gen_ref_val(a0, n.fileidx, n.line);
            }
        }
        cg_b_ind();
        cg_b_str(result);
        cg_b_s(".environment_g = ");
        cg_b_str(env);
        cg_b_s(";\n");
    }
    cg_b_ind();
    cg_b_str(result);
    cg_b_s(".invoke_g = ");
    cg_b_str(thunk);
    cg_b_s(";\n");
    return result;
}

fn cg_emit_void_ptr_array(base: i64, cnt: i64) -> CgStr {
    if cnt == 0 { return cg_str_add("NULL"); }
    let nm = cg_t();
    cg_b_ind();
    cg_b_s("void *");
    cg_b_str(nm);
    cg_b_s("[] = { ");
    var i: i64 = 0;
    while i < cnt {
        if i > 0 { cg_b_s(", "); }
        cg_b_s("&(");
        cg_b_str(g_cg_b_str2[base + i]);
        cg_b_c(')');
        i += 1;
    }
    cg_b_s(" };\n");
    return nm;
}

recursive fn cg_emit_runtime_call(call_nid: u32, out_rets: CgStr[>..<]&) {
    let n = g_ast_nodes[call_nid as i64];
    let cd = g_ast_calls[n.b as i64];
    let ci = g_tc_calls[g_tc_naux[call_nid as i64] as i64];
    let ty = ci.callable_ty;
    let val = cg_gen_xd(n.a, ty);
    let callable = cg_snapshot(ty, val);
    let ct_node = g_ast_types[ty as i64];
    let in_base = g_cg_b_str2.len;
    var i: u32 = 0;
    while i < cd.args_len {
        let pt = g_ast_type_ids[(ct_node.args_off + i) as i64];
        let arg = cg_fixed_local(pt, cg_t(), CgStr {}, false, NO_ID);
        cg_gen_any(g_ast_node_ids[(cd.args_off + i) as i64], cg_fresh_lv(arg, pt));
        g_cg_b_str2.push(arg);
        i += 1;
    }
    let in_cnt = g_cg_b_str2.len - in_base;
    let res_base = g_cg_b_str2.len;
    i = 0;
    while i < ci.rettypes_len {
        let rt = g_tc_type_ids[(ci.rettypes_off + i) as i64];
        let r = cg_fixed_local(rt, cg_t(), CgStr {}, false, NO_ID);
        g_cg_b_str2.push(r);
        i += 1;
    }
    let res_cnt = g_cg_b_str2.len - res_base;
    let in_arr = cg_emit_void_ptr_array(in_base, in_cnt);
    let out_arr = cg_emit_void_ptr_array(res_base, res_cnt);

    let ok_t, head = cg_smap_get_str(g_cg_ctgt_tbl[..], cg_mangle(ty));
    if ok_t {
        var cur = head;
        while cur != NO_ID {
            let tsp_id = g_cg_ctgt_spec[cur as i64];
            let tsp = g_tc_specs[tsp_id as i64];
            let tsf = g_ast_fns[tsp.fn_id as i64];
            var copy: i32 = 0;
            if tsf.closure_body != NO_ID && tsp.argtypes_len > 0 {
                let env0 = g_tc_type_ids[tsp.argtypes_off as i64];
                if cg_is_large_fixed(env0) && cg_ptr_abi(env0) {
                    copy = 1;
                    if g_cg_stknext + 1 > g_cg_stkmax { g_cg_stkmax = g_cg_stknext + 1; }
                }
            }
            if g_cg_sinfo[tsp_id as i64].needssp {
                let slot = cg_stk_slot(g_cg_curspec);
                let sc_id = g_cg_stk_calls.len as u32;
                g_cg_stk_calls.push(CgStackCall {
                    callee:  tsp_id,
                    offset:  g_cg_stknext + copy,
                    fileidx: n.fileidx,
                    line:    n.line,
                    next:    g_cg_stk_call_head[slot],
                });
                g_cg_stk_call_head[slot] = sc_id;
            }
            cur = g_cg_ctgt_next[cur as i64];
        }
    }
    let at = cg_caller_loc(n.fileidx, n.line);
    let is_in, cap = cg_callable_cap(ty);
    let env = if is_in {
        if cap > 0 { cg_cat_sc(callable, ".storage_g") } else { cg_str_add("NULL") }
    } else {
        cg_cat_sc(callable, ".environment_g")
    };
    cg_mark_flush_all();
    cg_b_ind();
    cg_b_str(callable);
    cg_b_s(".invoke_g(");
    cg_b_str(env);
    cg_b_s(", ");
    cg_b_str(in_arr);
    cg_b_s(", ");
    cg_b_str(out_arr);
    cg_b_s(", ");
    cg_b_str(cg_sp_top());
    cg_b_s(", ");
    cg_b_str(at);
    cg_b_s(");\n");
    cg_mark_reload_all();
    var ri: i64 = 0;
    while ri < res_cnt {
        out_rets.push(g_cg_b_str2[res_base + ri]);
        ri += 1;
    }
    g_cg_b_str2.pop_n(in_cnt + res_cnt);
}

recursive fn cg_emit_call_into(call_nid: u32, dst_base: i64, dst_len: i64) {
    let rb = g_cg_b_str.len;
    let d0 = if dst_len > 0 { g_cg_b_dst[dst_base] } else { CgDst {} };
    cg_emit_call_ex(call_nid, d0, dst_base, dst_len, g_cg_b_str);
    let rcnt = g_cg_b_str.len - rb;
    let n = g_ast_nodes[call_nid as i64];
    var i: i64 = 0;
    while i < dst_len && i < rcnt {
        let dd = g_cg_b_dst[dst_base + i];
        let rv = g_cg_b_str[rb + i];
        if dd.k == DK_LVALUE && rv.len > 0 {
            let rt = cg_call_ret_type(call_nid, i as u32);
            if cg_needs_deref(rt, dd.t) {
                let lv = CgLoc { s: rv, t: rt, val: true };
                let loaded = cg_load_loc(lv, dd.t, n.fileidx, n.line);
                cg_b_ind();
                cg_b_str(dd.s);
                cg_b_s(" = ");
                cg_b_str(loaded);
                cg_b_s(";\n");
            } else if !cg_str_eq(rv, dd.s) {
                cg_b_ind();
                cg_b_str(dd.s);
                cg_b_s(" = ");
                cg_b_str(rv);
                cg_b_s(";\n");
            }
        }
        i += 1;
    }
    g_cg_b_str.pop_n(rcnt);
}

fn cg_runtime_token_field(tid: u32) -> CgStr {
    if tid == NO_ID || g_ast_types[tid as i64].kind != TY_STRUCT { return CgStr {}; }
    let inst = g_tc_sinsts[cg_si(tid) as i64];
    if inst.ftypes_len != 1 { return CgStr {}; }
    let ft0 = g_tc_type_ids[inst.ftypes_off as i64];
    if ft0 == NO_ID { return CgStr {}; }
    let ftt = g_ast_types[ft0 as i64];
    if ftt.kind != TY_INT || ftt.storage != IS_U64 || cg_is_index_t(ft0) { return CgStr {}; }
    let st = g_ast_structs[inst.st_id as i64];
    return cg_sanitize_ast(g_ast_fields[st.fields_off as i64].name);
}

fn cg_is_runtime_extern(fn_id: u32, cname: AstSpan) -> bool {
    if g_cg_runtime_ext_text.len == 0 || cname.len == 0 { return false; }
    let fi = fn_id as i64;
    if fi < g_cg_rt_ext_cache.len {
        let cv = g_cg_rt_ext_cache[fi];
        if cv != 0 { return cv == 2; }
    } else {
        while g_cg_rt_ext_cache.len <= fi { g_cg_rt_ext_cache.push(0); }
    }
    let off = cg_str_begin();
    cg_str_push_c(' ');
    cg_str_push_ast(cname);
    cg_str_push_c('(');
    let pat = cg_str_end(off);
    let found = sh_find_sub(g_cg_runtime_ext_text[..], 0, cg_str(pat)) >= 0;
    g_cg_rt_ext_cache[fi] = if found { 2 } else { 1 };
    return found;
}

var g_cg_align_ptr: CgStr[>..] = [];
var g_cg_align_tmp: CgStr[>..] = [];
var g_cg_align_opt: bool[>..]  = [];

recursive fn cg_emit_extern_call(call_nid: u32, sp_id: u32, out_rets: CgStr[>..<]&) {
    var seen = false;
    var ui: i64 = 0;
    while ui < g_cg_usedexterns.len {
        if g_cg_usedexterns[ui] == sp_id { seen = true; break; }
        ui += 1;
    }
    if !seen { g_cg_usedexterns.push(sp_id); }

    let n = g_ast_nodes[call_nid as i64];
    let sp = g_tc_specs[sp_id as i64];
    let sf = g_ast_fns[sp.fn_id as i64];
    let is_ptr_ext = (sf.flags2 & FNF2_EXTERN_PTR) != 0;
    let callee = if is_ptr_ext { cg_fptr_call(sp_id) }
                 else if sf.dylib.len == 0 { cg_str_from_ast(sf.cname) }
                 else { cg_dl_call(sp_id) };
    let is_rt_ext = !is_ptr_ext && sf.dylib.len == 0 && cg_is_runtime_extern(sp.fn_id, sf.cname);
    if is_rt_ext && cg_str_eq_s(callee, "k_ffi_thread_spawn_raw") { g_cg_usesthreads = true; }

    let ab = g_cg_b_u32.len;
    cg_call_arg_nodes(call_nid, sp.argtypes_len, g_cg_b_u32);
    let acnt = g_cg_b_u32.len - ab;

    // Marshal T& multi-byte scalar extern args through naturally-aligned C locals
    // so packed-struct fields and K_ALIGN1 locals never cause C11 alignment UB.
    let align_base = g_cg_align_ptr.len;

    let arg_mark = cg_nest_mark();
    var grows = (sf.flags2 & FNF2_READS_ALL_TOPS) != 0 || is_ptr_ext || (g_cg_has_raw_export && !is_rt_ext);
    var i: u32 = 0;
    while i < acnt {
        let an_i = g_cg_b_u32[ab + i];
        let pt = g_tc_type_ids[(sp.argtypes_off + i) as i64];
        let pt_t = g_ast_types[pt as i64];
        if i > 0 { cg_nest_s(", "); }
        var expr = CgStr {};
        if cg_task_operand_type(an_i) != NO_ID {
            let op_nm = cg_task_op_begin(an_i);
            let v = if pt_t.kind == TY_REF { cg_gen_x(an_i) } else { cg_gen_xd(an_i, pt) };
            expr = cg_task_op_end(an_i, op_nm, v);
        } else {
            let v = if pt_t.kind == TY_REF { cg_gen_x(an_i) } else { cg_gen_xd(an_i, pt) };
            expr = cg_snapshot(pt, v);
        }
        var marshaled = false;
        if pt_t.kind == TY_REF && pt_t.sub != NO_ID {
            let subt = g_ast_types[pt_t.sub as i64];
            let is_mb_scalar = subt.kind == TY_FLT ||
                               (subt.kind == TY_INT && subt.storage != IS_VARINT && cg_int_size(subt.storage) > 1);
            if is_mb_scalar {
                let p_nm = cg_t();
                let t_nm = cg_t();
                let is_opt = (pt_t.flags & TYF_OPTIONAL) != 0;
                let is_mut = (pt_t.flags & TYF_CONST) == 0;
                cg_b_ind();
                cg_b_str(cg_ct0(pt));
                cg_b_c(' ');
                cg_b_str(p_nm);
                cg_b_s(" = ");
                cg_b_str(expr);
                cg_b_s(";\n");
                cg_b_ind();
                cg_b_str(cg_ct(pt_t.sub, false));
                cg_b_c(' ');
                cg_b_str(t_nm);
                if is_opt {
                    cg_b_s(" = ");
                    cg_b_str(p_nm);
                    cg_b_s(" ? *");
                    cg_b_str(p_nm);
                    cg_b_s(" : 0;\n");
                    cg_nest_c('(');
                    cg_nest_str(p_nm);
                    cg_nest_s(" ? &");
                    cg_nest_str(t_nm);
                    cg_nest_s(" : NULL)");
                } else {
                    cg_b_s(" = *");
                    cg_b_str(p_nm);
                    cg_b_s(";\n");
                    cg_nest_c('&');
                    cg_nest_str(t_nm);
                }
                if is_mut {
                    g_cg_align_ptr.push(p_nm);
                    g_cg_align_tmp.push(t_nm);
                    g_cg_align_opt.push(is_opt);
                }
                marshaled = true;
            }
        }
        if !marshaled {
            let owns_or_borrows = (pt_t.flags & TYF_OWNS) != 0 ||
                                  (i < sf.params_len && g_ast_params[(sf.params_off + i) as i64].borrows);
            var tokf = CgStr {};
            if is_rt_ext && owns_or_borrows { tokf = cg_runtime_token_field(pt); }
            if tokf.len > 0 {
                cg_nest_c('(');
                cg_nest_str(expr);
                cg_nest_s(").");
                cg_nest_str(tokf);
            } else {
                cg_nest_str(expr);
            }
        }
        if cg_holds_fat_ref(pt) { grows = true; }
        i += 1;
    }
    if (sf.flags2 & FNF2_TAKES_LOC) != 0 {
        if acnt > 0 { cg_nest_s(", "); }
        cg_nest_str(cg_caller_loc(n.fileidx, n.line));
    }
    let argstr = cg_nest_to_str(arg_mark);
    g_cg_b_u32.pop_n(acnt);

    if grows { cg_mark_flush_all(); }
    if sp.rets_len == 0 {
        cg_b_ind();
        cg_b_str(callee);
        cg_b_c('(');
        cg_b_str(argstr);
        cg_b_s(");\n");
    } else {
        let r0 = cg_t();
        let rt = g_tc_type_ids[sp.rets_off as i64];
        var tokf = CgStr {};
        if is_rt_ext && (g_ast_types[rt as i64].flags & TYF_OWNS) != 0 {
            tokf = cg_runtime_token_field(rt);
        }
        cg_b_ind();
        cg_b_str(cg_ct0(rt));
        cg_b_c(' ');
        cg_b_str(r0);
        if tokf.len > 0 {
            cg_b_s(" = { ");
            cg_b_str(callee);
            cg_b_c('(');
            cg_b_str(argstr);
            cg_b_s(") };\n");
        } else {
            cg_b_s(" = ");
            cg_b_str(callee);
            cg_b_c('(');
            cg_b_str(argstr);
            cg_b_s(");\n");
        }
        out_rets.push(r0);
    }
    var ai_b = align_base;
    while ai_b < g_cg_align_ptr.len {
        cg_b_ind();
        if g_cg_align_opt[ai_b] {
            cg_b_s("if (");
            cg_b_str(g_cg_align_ptr[ai_b]);
            cg_b_s(") ");
        }
        cg_b_c('*');
        cg_b_str(g_cg_align_ptr[ai_b]);
        cg_b_s(" = ");
        cg_b_str(g_cg_align_tmp[ai_b]);
        cg_b_s(";\n");
        ai_b += 1;
    }
    let align_added = g_cg_align_ptr.len - align_base;
    if align_added > 0 {
        g_cg_align_ptr.pop_n(align_added);
        g_cg_align_tmp.pop_n(align_added);
        g_cg_align_opt.pop_n(align_added);
    }
    if grows { cg_mark_reload_all(); }
}

fn cg_extern_proto(sp_id: u32, out: u8[>..]&) {
    let sp = g_tc_specs[sp_id as i64];
    let sf = g_ast_fns[sp.fn_id as i64];
    let ret = if sp.rets_len == 0 { cg_str_add("void") } else { cg_ct0(g_tc_type_ids[sp.rets_off as i64]) };
    if (sf.flags2 & FNF2_EXTERN_PTR) != 0 {
        cg_out_s(out, "static ");
        cg_out_str(out, ret);
        cg_out_c(out, ' ');
        cg_out_str(out, cg_fptr_call(sp_id));
        cg_out_c(out, '(');
        var i: u32 = 0;
        while i < sp.argtypes_len {
            if i > 0 { cg_out_s(out, ", "); }
            cg_out_str(out, cg_ct0(g_tc_type_ids[(sp.argtypes_off + i) as i64]));
            cg_out_s(out, " a");
            cg_out_i64(out, i);
            i += 1;
        }
        cg_out_s(out, ") { if (!a0) k_panic(\"null C function pointer call\"); ");
        if sp.rets_len > 0 { cg_out_s(out, "return "); }
        cg_out_s(out, "((");
        cg_out_str(out, ret);
        cg_out_s(out, " (*)(");
        if sp.argtypes_len <= 1 {
            cg_out_s(out, "void");
        } else {
            i = 1;
            while i < sp.argtypes_len {
                if i > 1 { cg_out_s(out, ", "); }
                let tid = g_tc_type_ids[(sp.argtypes_off + i) as i64];
                if cg_const_byte_ref(tid) {
                    cg_out_s(out, "const uint8_t *");
                } else {
                    cg_out_str(out, cg_ct0(tid));
                }
                i += 1;
            }
        }
        cg_out_s(out, "))(uintptr_t)a0)(");
        i = 1;
        while i < sp.argtypes_len {
            if i > 1 { cg_out_s(out, ", "); }
            cg_out_c(out, 'a');
            cg_out_i64(out, i);
            i += 1;
        }
        cg_out_s(out, "); }\n");
        return;
    }
    let dynamic = sf.dylib.len > 0;
    if dynamic { cg_out_s(out, "static "); }
    cg_out_str(out, ret);
    if dynamic {
        cg_out_s(out, " (*");
        cg_out_str(out, cg_dl_slot(sp_id));
        cg_out_s(out, ")(");
    } else {
        cg_out_c(out, ' ');
        cg_out_ast(out, sf.cname);
        cg_out_c(out, '(');
    }
    var i: u32 = 0;
    while i < sp.argtypes_len {
        if i > 0 { cg_out_s(out, ", "); }
        cg_out_str(out, cg_ct0(g_tc_type_ids[(sp.argtypes_off + i) as i64]));
        i += 1;
    }
    if sp.argtypes_len == 0 { cg_out_s(out, "void"); }
    cg_out_s(out, ");\n");
    if dynamic {
        cg_out_s(out, "static K_DL_CALL ");
        cg_out_str(out, ret);
        cg_out_c(out, ' ');
        cg_out_str(out, cg_dl_call(sp_id));
        cg_out_c(out, '(');
        if sp.argtypes_len == 0 {
            cg_out_s(out, "void");
        } else {
            i = 0;
            while i < sp.argtypes_len {
                if i > 0 { cg_out_s(out, ", "); }
                cg_out_str(out, cg_ct0(g_tc_type_ids[(sp.argtypes_off + i) as i64]));
                cg_out_s(out, " a");
                cg_out_i64(out, i);
                i += 1;
            }
        }
        cg_out_s(out, ") { ");
        if sp.rets_len > 0 { cg_out_s(out, "return "); }
        cg_out_str(out, cg_dl_slot(sp_id));
        cg_out_c(out, '(');
        i = 0;
        while i < sp.argtypes_len {
            if i > 0 { cg_out_s(out, ", "); }
            cg_out_c(out, 'a');
            cg_out_i64(out, i);
            i += 1;
        }
        cg_out_s(out, "); }\n");
    }
}

recursive fn cg_emit_arg(sp_id: u32, node: u32, i: u32, args: CgStr[>..<]&, later: bool) -> bool {
    let sp = g_tc_specs[sp_id as i64];
    let pt = g_tc_type_ids[(sp.argtypes_off + i) as i64];
    if cg_task_operand_type(node) != NO_ID {
        let op_nm = cg_task_op_begin(node);
        let value = cg_task_op_end(node, op_nm, cg_gen_xd(node, pt));
        if cg_ptr_abi(pt) { args.push(cg_cat_ss("&", value)); }
        else { cg_push_arg(args, pt, false, value); }
        return false;
    }
    let lit_act = cg_task_lit_enter(node);
    defer { cg_task_lit_exit(lit_act); }
    if cg_is_pool_param(sp_id, i) {
        cg_push_arg(args, pt, true, cg_gen_pref_val(node));
        return false;
    }
    if cg_is_resz(pt) {
        let h, stk = cg_rz_temp(pt);
        cg_gen_construct(node, stk, pt, cg_rz_len_lv(pt, h));
        args.push(h);
        args.push(stk);
        return false;
    }
    if cg_is_bytes_t(pt) {
        let base, stk = cg_bytes_temp();
        cg_gen_construct(node, stk, pt, CgStr {});
        args.push(base);
        return false;
    }
    if tc_is_rel_ref(pt) {
        let tv = cg_t();
        let nn = g_ast_nodes[node as i64];
        cg_b_ind();
        cg_b_str(cg_ct0(pt));
        cg_b_c(' ');
        cg_b_str(tv);
        cg_b_s(";\n");
        cg_emit_rel_store_at(cg_cat_ss("(uint8_t *)&", tv), pt, cg_gen_x(node),
                             nn.fileidx, nn.line, true, cg_rel_value(node));
        args.push(tv);
        return false;
    }
    if cg_ptr_abi(pt) && cg_movable_arg(sp_id, node, pt) {
        args.push(cg_cat_ss("&", cg_gen_x(node)));
        return false;
    }
    if !later && cg_ptr_abi(pt) && cg_param_unwritten(sp_id, i) &&
       !cg_builds_at_location(sp_id) && cg_stable_arg(node, pt) {
        args.push(cg_cat_ss("&", cg_gen_x(node)));
        return true;
    }
    if cg_dies_at_call(node, pt) {
        let tv = cg_fixed_local(pt, cg_t(), CgStr {}, false, NO_ID);
        cg_gen_any(node, cg_fresh_lv(tv, pt));
        args.push(cg_cat_ss("&", tv));
        return false;
    }
    let x = cg_gen_xd(node, pt);
    let pv = g_tc_var_ids[(sp.params_off + i) as i64];
    let is_sr = pv < g_cg_splitroot.len && g_cg_splitroot[pv as i64] != 0;
    let named = is_sr && cg_named_root_desc(x).len > 0;
    let value = if !named && (later || cg_ptr_abi(pt) || (cg_has_stmts(node) && !cg_is_c_name_str(x))) {
        cg_snapshot(pt, x)
    } else {
        x
    };
    if cg_ptr_abi(pt) {
        args.push(cg_cat_ss("&", value));
    } else if is_sr {
        cg_push_root_members(args, pt, value);
    } else {
        cg_push_arg(args, pt, false, value);
    }
    return false;
}

fn cg_emit_fv_arg(fv: u32, args: CgStr[>..<]&) {
    let vd = g_tc_vars[fv as i64];
    let name = cg_vname(fv);
    let ours = vd.owner_spec == g_cg_curspec;
    let is_fvptr = fv < g_cg_fvptr_ep.len && g_cg_fvptr_ep[fv as i64] == g_cg_fn_ep;
    if vd.ru_mode != RU_NONE {
        if ours {
            let tv = cg_t();
            cg_b_ind();
            cg_b_s("k_pref ");
            cg_b_str(tv);
            cg_b_s(" = { &");
            cg_b_str(name);
            cg_b_s(", ");
            cg_b_str(cg_vstk_of(fv));
            cg_b_s(", &");
            cg_b_str(g_cg_vpool_fl[fv as i64]);
            cg_b_s(", ");
            cg_b_str(g_cg_vpool_flstk[fv as i64]);
            cg_b_s(" };\n");
            cg_push_arg(args, vd.type_id, true, tv);
        } else {
            cg_push_arg(args, vd.type_id, true, name);
        }
        return;
    }
    if cg_is_resz(vd.type_id) {
        args.push(if is_fvptr { name } else { cg_cat_ss("&", name) });
        args.push(if ours { cg_vstk_of(fv) } else { cg_cat_sc(name, "_stk") });
        return;
    }
    if cg_is_bytes_t(vd.type_id) {
        args.push(name);
        return;
    }
    args.push(if is_fvptr { name } else { cg_cat_ss("&", name) });
}

fn cg_bytes_result_base(dd: CgDst) -> CgStr, CgStr {
    var stk = CgStr {};
    if dd.k == DK_STACK {
        stk = dd.s;
    } else {
        let _, s = cg_bytes_temp();
        stk = s;
    }
    let base = cg_t();
    let top = cg_top(stk);
    cg_b_ind();
    cg_b_s("uint8_t *");
    cg_b_str(base);
    cg_b_s(" = ");
    cg_b_str(top);
    cg_b_s(";\n");
    return base, stk;
}

fn cg_needs_reprefix(d: CgDst, rt: u32) -> bool {
    if d.k != DK_STACK || d.lenlv.len > 0 || d.t == NO_ID { return false; }
    let dt = g_ast_types[d.t as i64];
    let r = g_ast_types[rt as i64];
    return dt.kind == TY_ARRAY && dt.akind == AK_VAR &&
           r.kind == TY_ARRAY && r.akind == AK_VAR &&
           cg_len_store(d.t) != cg_len_store(rt);
}

fn cg_emit_reprefix(sp_id: u32, dd: CgDst, base: CgStr, cnt: CgStr) {
    let ls = cg_len_store(dd.t);
    if cnt.len > 0 {
        cg_emit_prefix_patch(base, ls, dd.s, cnt, cg_cat_str_s_i(base, " + ", cg_prefix_bytes(ls)));
        return;
    }
    let srcls = cg_len_store(g_tc_type_ids[g_tc_specs[sp_id as i64].rets_off as i64]);
    let count = cg_t();
    let oms = cg_t();
    if srcls == IS_VARINT {
        cg_b_ind(); cg_b_s("int64_t "); cg_b_str(count); cg_b_s(" = K_ULEB_READ("); cg_b_str(base); cg_b_s(");\n");
        cg_b_ind(); cg_b_s("int64_t "); cg_b_str(oms); cg_b_s(" = K_ULEB_SIZE("); cg_b_str(base); cg_b_s(");\n");
    } else {
        let ict = cg_int_ct(srcls, true);
        cg_b_ind(); cg_b_s("int64_t "); cg_b_str(count); cg_b_s(" = (int64_t)*("); cg_b_s(ict); cg_b_s(" *)"); cg_b_str(base); cg_b_s(";\n");
        cg_b_ind(); cg_b_s("int64_t "); cg_b_str(oms); cg_b_s(" = "); cg_b_i64(cg_int_size(srcls)); cg_b_s(";\n");
    }
    let ms = cg_t();
    cg_emit_len_check(ls, count);
    var tmp_uleb = CgStr {};
    if ls == IS_VARINT {
        tmp_uleb = cg_t();
        cg_b_ind(); cg_b_s("uint8_t "); cg_b_str(tmp_uleb); cg_b_s("[10];\n");
        cg_b_ind(); cg_b_s("int64_t "); cg_b_str(ms); cg_b_s(" = k_uleb_write("); cg_b_str(tmp_uleb);
        cg_b_s(", (uint64_t)"); cg_b_str(count); cg_b_s(");\n");
    } else {
        cg_b_ind(); cg_b_s("int64_t "); cg_b_str(ms); cg_b_s(" = "); cg_b_i64(cg_int_size(ls)); cg_b_s(";\n");
    }
    let roff = cg_str_begin();
    cg_str_push_c('(');
    cg_str_push_str(ms);
    cg_str_push_s(" > ");
    cg_str_push_str(oms);
    cg_str_push_s(" ? ");
    cg_str_push_str(ms);
    cg_str_push_s(" - ");
    cg_str_push_str(oms);
    cg_str_push_s(" : 0)");
    cg_room(dd.s, cg_str_end(roff));
    cg_b_ind();
    cg_b_s("k_memmove(");
    cg_b_str(base);
    cg_b_s(" + ");
    cg_b_str(ms);
    cg_b_s(", ");
    cg_b_str(base);
    cg_b_s(" + ");
    cg_b_str(oms);
    cg_b_s(", (size_t)(");
    cg_b_str(cg_top(dd.s));
    cg_b_s(" - ");
    cg_b_str(base);
    cg_b_s(" - ");
    cg_b_str(oms);
    cg_b_s("));\n");
    if ls == IS_VARINT {
        cg_b_ind();
        cg_b_s("K_MEMCPY(");
        cg_b_str(base);
        cg_b_s(", ");
        cg_b_str(tmp_uleb);
        cg_b_s(", (size_t)");
        cg_b_str(ms);
        cg_b_s(");\n");
    } else {
        let ict = cg_int_ct(ls, true);
        cg_b_ind();
        cg_b_s("*(");
        cg_b_s(ict);
        cg_b_s(" *)");
        cg_b_str(base);
        cg_b_s(" = (");
        cg_b_s(ict);
        cg_b_s(")");
        cg_b_str(count);
        cg_b_s(";\n");
    }
    cg_b_ind();
    cg_b_str(cg_top_w(dd.s));
    cg_b_s(" += ");
    cg_b_str(ms);
    cg_b_s(" - ");
    cg_b_str(oms);
    cg_b_s(";\n");
}

fn cg_ret_is_nonnull_ptr(sp_id: u32) -> bool {
    if sp_id == NO_ID || sp_id >= g_tc_specs.len { return false; }
    let ki = g_cg_sinfo[sp_id as i64];
    if ki.cret < 0 { return false; }
    let sp = g_tc_specs[sp_id as i64];
    let sf = g_ast_fns[sp.fn_id as i64];
    if (sf.flags & FNF_EXTERN) != 0 { return false; }
    if (sf.flags2 & (FNF2_TASK_FLOW | FNF2_TASK_JOIN | FNF2_TASK_STAGE | FNF2_TASK_ERASED)) != 0 { return false; }
    let rt = g_tc_type_ids[(sp.rets_off + (ki.cret as u32)) as i64];
    if rt == NO_ID { return false; }
    let t = g_ast_types[rt as i64];
    return t.kind == TY_REF && (t.flags & TYF_OPTIONAL) == 0 &&
           t.storage < 0 && !cg_is_resz(t.sub) && !cg_is_root(t.sub);
}

recursive fn cg_emit_rf_check(callee: u32, sentinel: CgStr = CgStr {}) {
    if g_cg_opts.norfcheck { return; }
    if sentinel.len > 0 {
        cg_b_ind();
        cg_b_s("if (K_UNLIKELY(!");
        cg_b_str(sentinel);
        cg_b_s(")) {\n");
    } else {
        cg_l1("if (K_UNLIKELY(k_rf)) {");
    }
    g_cg_ind += 1;
    let caught = g_cg_curspec != NO_ID && cg_spec_needs_target(callee, g_cg_curspec);
    if caught {
        let tid = g_cg_fromid[g_cg_curspec as i64];
        cg_ensure_from_channels(g_cg_curspec);
        cg_b_ind();
        cg_b_s("if (k_rf == ");
        cg_b_i64(tid);
        cg_b_s(") {\n");
        g_cg_ind += 1;
        cg_l1("k_rf = 0;");
        var retv = CgStr {};
        let csp = g_tc_specs[g_cg_curspec as i64];
        let cinfo = g_cg_sinfo[g_cg_curspec as i64];
        var i: u32 = 0;
        while i < csp.rets_len {
            let rt = g_tc_type_ids[(csp.rets_off + i) as i64];
            if cg_needs_result_location(rt) { i += 1; continue; }
            let loff = cg_str_begin();
            cg_str_push_s("k_lret_");
            cg_str_push_i64(tid);
            cg_str_push_c('_');
            cg_str_push_i64(i);
            let lret = cg_str_end(loff);
            if cg_is_bytes_t(rt) {
                let foff = cg_str_begin();
                cg_str_push_s("k_fval_");
                cg_str_push_i64(tid);
                cg_str_push_c('_');
                cg_str_push_i64(i);
                cg_land_value(cg_cat_si("k_dst", i), cg_dst_top0(i), cg_str_end(foff), rt, lret);
            }
            if cg_is_resz(rt) {
                cg_b_ind();
                cg_b_s("*k_rl");
                cg_b_i64(i);
                cg_b_s(" = ");
                cg_b_str(lret);
                cg_b_s(";\n");
                i += 1;
                continue;
            }
            if cg_is_bytes_t(rt) { i += 1; continue; }
            if (i as i32) == cinfo.cret {
                retv = lret;
            } else {
                cg_b_ind();
                cg_b_s("*k_r");
                cg_b_i64(i);
                cg_b_s(" = ");
                cg_b_str(lret);
                cg_b_s(";\n");
            }
            i += 1;
        }
        cg_epilogue(retv, false, true, true);
        g_cg_ind -= 1;
        cg_l1("} else {");
        g_cg_ind += 1;
        if g_cg_curspec != NO_ID && g_cg_sinfo[g_cg_curspec as i64].hasrf {
            cg_propagate_return(CgStr {});
        } else {
            cg_l1("k_panic(\"unexpected long-distance return\");");
        }
        g_cg_ind -= 1;
        cg_l1("}");
    } else if g_cg_curspec != NO_ID && g_cg_sinfo[g_cg_curspec as i64].hasrf {
        cg_propagate_return(CgStr {});
    } else {
        cg_l1("k_panic(\"unexpected long-distance return\");");
    }
    g_cg_ind -= 1;
    cg_l1("}");
    g_cg_termjump = false;
}

recursive fn cg_emit_spec_call(call_nid: u32, sp_id: u32, d0: CgDst,
                               dst_base: i64, dst_len: i64, out_rets: CgStr[>..<]&) {
    let is_tail_rf = g_cg_tailrf;
    g_cg_tailrf = false;
    let n = g_ast_nodes[call_nid as i64];
    let sp = g_tc_specs[sp_id as i64];
    let ki = g_cg_sinfo[sp_id as i64];

    let an_off = g_cg_b_u32.len;
    cg_call_arg_nodes(call_nid, sp.params_len, g_cg_b_u32);
    let an_len = g_cg_b_u32.len - an_off;

    var ername = CgStr {};
    var slidebase = CgStr {};
    var slide = CgDst {};
    var reprefixbase = CgStr {};
    var reprefixcnt = CgStr {};
    var reprefix = CgDst {};

    let later_off = g_cg_b_u8.len;
    var k: i64 = 0;
    while k <= an_len { g_cg_b_u8.push(0); k += 1; }
    k = an_len - 1;
    while k >= 0 {
        let hs = g_cg_b_u8[later_off + k + 1] != 0 || cg_has_stmts(g_cg_b_u32[an_off + k]);
        g_cg_b_u8[later_off + k] = if hs { 1 } else { 0 };
        k -= 1;
    }

    let args_off = g_cg_b_str2.len;
    var lent = false;
    var initial = CgStr {};
    var initial_ty = NO_ID;
    let has_ci = bce_has_cinfo(call_nid);
    let ci = if has_ci { g_tc_calls[g_tc_naux[call_nid as i64] as i64] } else { TcCallInfo {} };

    if has_ci && ci.task_slots_len > 0 {
        initial_ty = g_tc_type_ids[sp.argtypes_off as i64];
        initial = cg_fixed_local(initial_ty, cg_t(), CgStr {}, false, NO_ID);
        cg_gen_any(g_cg_b_u32[an_off], cg_fresh_lv(initial, initial_ty));
        let pv = if cg_ptr_abi(initial_ty) { cg_cat_ss("&", initial) } else { initial };
        cg_push_arg(g_cg_b_str2, initial_ty, false, pv);
    } else {
        var i: u32 = 0;
        while i < an_len {
            let l_i = g_cg_b_u8[later_off + i + 1] != 0;
            if cg_emit_arg(sp_id, g_cg_b_u32[an_off + i], i, g_cg_b_str2, l_i) {
                lent = true;
            }
            i += 1;
        }
    }
    g_cg_b_u8.pop_n(an_len + 1);

    let loan_cnt = if has_ci {
        cg_task_loan_count(ci.task_loans_off, ci.task_loans_len, ci.task_slots_off, ci.task_slots_len)
    } else { 0 };
    var loans = CgStr {};
    if loan_cnt > 0 {
        loans = cg_t();
        cg_b_ind();
        cg_b_s("k_task_loan ");
        cg_b_str(loans);
        cg_b_c('[');
        cg_b_i64(loan_cnt);
        cg_b_s("];\n");
        cg_emit_shared_task_loans(ci.task_loans_off, ci.task_loans_len,
                                  ci.task_slots_off, ci.task_slots_len,
                                  loans, cg_str_add("NULL"), initial_ty, initial, NO_ID);
    }

    var fi: u32 = 0;
    while fi < ki.fv_len {
        let fv = cg_free_var_arg(call_nid, g_cg_sinfo_fvs[(ki.fv_off + fi) as i64]);
        cg_emit_fv_arg(fv, g_cg_b_str2);
        fi += 1;
    }

    let rb = out_rets.len;
    var ri: u32 = 0;
    while ri < sp.rets_len { out_rets.push(CgStr {}); ri += 1; }
    ri = 0;
    while ri < sp.rets_len {
        let rt = g_tc_type_ids[(sp.rets_off + ri) as i64];
        let dd = if ri < dst_len { g_cg_b_dst[dst_base + ri] }
                 else if ri == 0 { d0 }
                 else { CgDst {} };
        if cg_is_resz(rt) {
            var stk = CgStr {};
            var lenlv = CgStr {};
            if dd.k == DK_STACK && dd.lenlv.len > 0 {
                stk = dd.s;
                lenlv = dd.lenlv;
                out_rets[rb + ri] = CgStr {};
            } else {
                let h, s = cg_rz_temp(rt);
                stk = s;
                lenlv = cg_rz_len_lv(rt, h);
                out_rets[rb + ri] = h;
            }
            g_cg_b_str2.push(stk);
            g_cg_b_str2.push(cg_cat_ss("&", lenlv));
        } else if ri == 0 && dd.k == DK_STACK && dd.lenlv.len > 0 &&
                  g_ast_types[rt as i64].kind == TY_ARRAY && g_ast_types[rt as i64].akind == AK_VAR {
            let er = cg_ensure_er(sp_id);
            if er.len > 0 {
                ername = er;
                g_cg_b_str2.push(dd.s);
                g_cg_b_str2.push(cg_cat_ss("&", dd.lenlv));
                out_rets[rb] = CgStr {};
            } else {
                slide = dd;
                slidebase = cg_t();
                cg_b_ind();
                cg_b_s("uint8_t *");
                cg_b_str(slidebase);
                cg_b_s(" = ");
                cg_b_str(cg_top(dd.s));
                cg_b_s(";\n");
                g_cg_b_str2.push(dd.s);
                out_rets[rb] = CgStr {};
            }
        } else if ri == 0 && cg_needs_reprefix(dd, rt) {
            reprefix = dd;
            reprefixbase = cg_t();
            cg_b_ind();
            cg_b_s("uint8_t *");
            cg_b_str(reprefixbase);
            cg_b_s(" = ");
            cg_b_str(cg_top(dd.s));
            cg_b_s(";\n");
            let er = cg_ensure_er(sp_id);
            if er.len > 0 {
                ername = er;
                reprefixcnt = cg_t();
                cg_b_ind();
                cg_b_s("int64_t ");
                cg_b_str(reprefixcnt);
                cg_b_s(" = 0;\n");
                cg_bump(dd.s, cg_str_i64(cg_prefix_bytes(cg_len_store(dd.t))));
                g_cg_b_str2.push(dd.s);
                g_cg_b_str2.push(cg_cat_ss("&", reprefixcnt));
            } else {
                g_cg_b_str2.push(dd.s);
            }
            out_rets[rb] = reprefixbase;
        } else if cg_is_bytes_t(rt) {
            let base, stk = cg_bytes_result_base(dd);
            out_rets[rb + ri] = base;
            g_cg_b_str2.push(stk);
        } else if (ri as i32) != ki.cret {
            let ptrabi = cg_ptr_abi(rt) && !cg_needs_result_location(rt);
            let direct_ok = dd.k == DK_LVALUE && !cg_needs_deref(rt, dd.t) &&
                (if ptrabi || (lent && !cg_needs_result_location(rt)) {
                dd.fresh && dd.t != NO_ID && cg_teq(rt, dd.t)
            } else {
                !cg_needs_result_location(rt) || (dd.t != NO_ID && cg_teq(rt, dd.t))
            });
            if direct_ok {
                out_rets[rb + ri] = dd.s;
                g_cg_b_str2.push(cg_cat_ss("&", dd.s));
            } else {
                let tv = cg_fixed_local(rt, cg_t(), CgStr {}, false, NO_ID);
                out_rets[rb + ri] = tv;
                g_cg_b_str2.push(cg_cat_ss("&", tv));
            }
        }
        ri += 1;
    }

    if ki.needssp {
        cg_no_stack_across_cycle_call(sp_id, n.fileidx, n.line);
        cg_note_stack_call(sp_id, n.fileidx, n.line);
        g_cg_b_str2.push(cg_sp_top());
    }
    if ki.located {
        g_cg_b_str2.push(cg_caller_loc(n.fileidx, n.line));
    }

    let args_len = g_cg_b_str2.len - args_off;
    let callee = if ername.len == 0 { ki.cname } else { ername };
    let reach = cg_sync_reach(sp_id, args_off, args_len, an_off, an_len);
    cg_mark_flush(reach);
    if ki.cret >= 0 {
        let r0 = cg_t();
        cg_b_ind();
        cg_b_str(cg_ct0(g_tc_type_ids[(sp.rets_off + (ki.cret as u32)) as i64]));
        cg_b_c(' ');
        cg_b_str(r0);
        cg_b_s(" = ");
        cg_b_str(callee);
        cg_b_c('(');
        var ai: i64 = 0;
        while ai < args_len {
            if ai > 0 { cg_b_s(", "); }
            cg_b_str(g_cg_b_str2[args_off + ai]);
            ai += 1;
        }
        cg_b_s(");\n");
        out_rets[rb + ki.cret] = r0;
    } else {
        cg_b_ind();
        cg_b_str(callee);
        cg_b_c('(');
        var ai: i64 = 0;
        while ai < args_len {
            if ai > 0 { cg_b_s(", "); }
            cg_b_str(g_cg_b_str2[args_off + ai]);
            ai += 1;
        }
        cg_b_s(");\n");
    }
    g_cg_b_str2.pop_n(args_len);
    g_cg_b_u32.pop_n(an_len);

    let sf = g_ast_fns[sp.fn_id as i64];
    let skip_rf = is_tail_rf && g_tc_nbi[call_nid as i64] == B_NONE &&
                  !(has_ci && ci.fv_body != NO_ID) && (sf.flags & FNF_EXTERN) == 0 &&
                  cg_call_ret_count(call_nid) == 1 && g_cg_curspec != NO_ID &&
                  g_tc_specs[g_cg_curspec as i64].rets_len > 0 &&
                  cg_teq(cg_call_ret_type(call_nid, 0), g_tc_type_ids[g_tc_specs[g_cg_curspec as i64].rets_off as i64]) &&
                  reprefixbase.len == 0 && slidebase.len == 0 && loan_cnt == 0 &&
                  !cg_spec_needs_target(sp_id, g_cg_curspec);
    if skip_rf && reach < 0 {
        g_cg_tailrf_flushed = true;
    } else {
        cg_mark_reload(reach);
    }
    if loan_cnt > 0 {
        cg_b_ind();
        cg_b_s("k_task_loans_close(");
        cg_b_str(loans);
        cg_b_s(", ");
        cg_b_i64(loan_cnt);
        cg_b_s(");\n");
    }
    if ki.hasrf && !skip_rf {
        let rf_sent = if ki.cret >= 0 && cg_ret_is_nonnull_ptr(sp_id) { out_rets[rb + ki.cret] } else { CgStr {} };
        cg_emit_rf_check(sp_id, rf_sent);
    }
    if reprefixbase.len > 0 { cg_emit_reprefix(sp_id, reprefix, reprefixbase, reprefixcnt); }
    if slidebase.len > 0 {
        cg_emit_slide_prefix(slidebase, cg_len_store(g_tc_type_ids[sp.rets_off as i64]), slide.s, slide.lenlv);
    }
}

recursive fn cg_emit_fv_call(call_nid: u32, d0: CgDst, out_rets: CgStr[>..<]&) {
    let n = g_ast_nodes[call_nid as i64];
    let cd = g_ast_calls[n.b as i64];
    let ci = g_tc_calls[g_tc_naux[call_nid as i64] as i64];
    let fvb = ci.fv_body;
    let et = tc_get_node_ty(fvb);
    let call_et = tc_get_node_ty(call_nid);
    let wantsval = !cg_is_void_t(et);
    let want = if d0.t != NO_ID { d0.t } else { call_et };
    let wk = if want != NO_ID { g_ast_types[want as i64].kind } else { TY_VOID };
    let adapt = wantsval && (wk == TY_ARRAY || wk == TY_SLICE) &&
                !cg_teq(want, et) && (cg_is_fix(want) || d0.k == DK_STACK);
    var rv = CgStr {};
    var stk = CgStr {};
    var d = d0;
    if wantsval && cg_is_fix(et) && (adapt || d0.k != DK_LVALUE || (d0.t != NO_ID && !cg_teq(et, d0.t))) {
        rv = cg_fixed_local(et, cg_t(), CgStr {}, false, NO_ID);
        d = CgDst { k: DK_LVALUE, s: rv, t: et };
    } else if wantsval && cg_is_resz(et) && (adapt || d0.k != DK_STACK) {
        let h, s = cg_rz_temp(et);
        rv = h;
        stk = s;
        d = CgDst { k: DK_STACK, s: stk, t: et, lenlv: cg_rz_len_lv(et, rv) };
    } else if wantsval && cg_is_bytes_t(et) && (adapt || d0.k != DK_STACK) {
        let b, s = cg_bytes_temp();
        rv = b;
        stk = s;
        d = CgDst { k: DK_STACK, s: stk, t: et };
    } else if wantsval && d0.k == DK_LVALUE {
        rv = d0.s;
    }

    cg_push_sc(CG_SC_PLAIN);
    cg_l1("{");
    g_cg_ind += 1;
    let is_ts = (ci.flags & CF_TASK_SCOPE) != 0;
    if is_ts {
        cg_emit_task_scope_begin(call_nid);
        if g_cg_termjump {
            cg_pop_sc();
            g_cg_ind -= 1;
            cg_l1("}");
            return;
        }
        cg_push_sc(CG_SC_PLAIN);
    } else {
        var i: u32 = 0;
        while i < ci.fv_params_len {
            let pv = g_tc_var_ids[(ci.fv_params_off + i) as i64];
            if pv != NO_ID && pv < g_tc_vars.len && g_tc_vars[pv as i64].type_id != NO_ID &&
               g_ast_types[g_tc_vars[pv as i64].type_id as i64].kind != TY_FN {
                let init = if i < cd.args_len { g_ast_node_ids[(cd.args_off + i) as i64] } else { NO_ID };
                cg_bind_local(pv, init, true);
            }
            i += 1;
        }
    }
    let bn = g_ast_nodes[fvb as i64];
    if bn.kind != NK_BLOCK {
        if wantsval { cg_gen_any(fvb, d); }
        else { cg_gen_any(fvb, CgDst {}); }
    } else {
        var si: u32 = 0;
        while si < bn.b {
            cg_gen_stmt(g_ast_node_ids[(bn.a + si) as i64]);
            si += 1;
        }
        if bn.c != NO_ID {
            if wantsval { cg_gen_any(bn.c, d); }
            else { cg_gen_any(bn.c, CgDst {}); }
        }
    }
    cg_pop_sc();
    if is_ts {
        cg_pop_sc();
        let ctrl = if ci.scope_ctrl != NO_ID { ci.scope_ctrl } else { g_tc_var_ids[ci.fv_params_off as i64] };
        let ts_idx = cg_find_task_scope(ctrl);
        if ts_idx >= 0 { g_cg_taskscopes[ts_idx].active = false; }
    }
    g_cg_ind -= 1;
    cg_l1("}");
    g_cg_termjump = false;
    if !wantsval { return; }
    if adapt {
        var lv = CgLoc {};
        if cg_is_resz(et) {
            lv = cg_rz_temp_loc(et, rv, stk);
        } else if cg_is_bytes_t(et) {
            lv = cg_bytes_loc(rv, et, CgLoc {});
        } else {
            lv = CgLoc { s: rv, t: et, val: true };
        }
        if d0.k == DK_STACK {
            if cg_is_fix(want) { cg_emit_val_store(d0.s, want, cg_load_loc(lv, want, n.fileidx, n.line)); }
            else { cg_construct_from_loc(lv, want, d0.s, d0.lenlv, n.fileidx, n.line); }
            return;
        }
        rv = cg_load_loc(lv, want, n.fileidx, n.line);
        if d0.k == DK_LVALUE {
            cg_b_ind();
            cg_b_str(d0.s);
            cg_b_s(" = ");
            cg_b_str(rv);
            cg_b_s(";\n");
            rv = d0.s;
        }
    } else if d0.k != DK_STACK && et != NO_ID && want != NO_ID && !cg_teq(et, want) &&
              cg_is_fix(et) && cg_is_fix(want) {
        rv = cg_load_loc(CgLoc { s: rv, t: et, val: true }, want, n.fileidx, n.line);
        if d0.k == DK_LVALUE {
            cg_b_ind();
            cg_b_str(d0.s);
            cg_b_s(" = ");
            cg_b_str(rv);
            cg_b_s(";\n");
            rv = d0.s;
        }
    }
    if rv.len > 0 { out_rets.push(rv); }
}

fn cg_find_disp_entry(disp_off: u32, disp_len: u32) -> i64 {
    var i: i64 = 0;
    while i < g_cg_disp_entries.len {
        let e = g_cg_disp_entries[i];
        if e.specs_len == disp_len {
            var eq = true;
            var j: u32 = 0;
            while j < disp_len {
                if g_cg_disp_specs[(e.specs_off + j) as i64] != g_tc_spec_ids[(disp_off + j) as i64] {
                    eq = false;
                    break;
                }
                j += 1;
            }
            if eq { return i; }
        }
        i += 1;
    }
    return -1;
}

recursive fn cg_emit_dispatch(call_nid: u32, d0: CgDst, dst_base: i64, dst_len: i64, out_rets: CgStr[>..<]&) {
    let is_tail_rf = g_cg_tailrf;
    g_cg_tailrf = false;
    let n = g_ast_nodes[call_nid as i64];
    let ci = g_tc_calls[g_tc_naux[call_nid as i64] as i64];
    let sp0_id = g_tc_spec_ids[ci.dispatch_off as i64];
    let sp0 = g_tc_specs[sp0_id as i64];
    let sf0 = g_ast_fns[sp0.fn_id as i64];

    let an_off = g_cg_b_u32.len;
    cg_call_arg_nodes(call_nid, sp0.params_len, g_cg_b_u32);
    let an_len = g_cg_b_u32.len - an_off;
    let pos = ci.dispatch_arg;
    let sn = g_cg_b_u32[an_off + pos];
    let st = tc_get_node_ty(sn);
    var enumtype = NO_ID;
    var isref = false;
    if g_ast_types[st as i64].kind == TY_REF && g_ast_types[g_ast_types[st as i64].sub as i64].kind == TY_ENUM {
        enumtype = g_ast_types[st as i64].sub;
        isref = true;
    } else {
        enumtype = st;
    }
    let varmode = (g_ast_types[enumtype as i64].flags & TYF_VARMODE) != 0;
    let ei = cg_ei_of(enumtype);
    let ein = g_tc_einsts[ei as i64];
    let en = g_ast_enums[ein.en_id as i64];
    let ts = cg_tag_size(ein.en_id);

    // Shared dispatcher wrapper for single-argument pointer-based recursive tag dispatch
    if varmode && isref && an_len == 1 && ci.fv_body == NO_ID && (sf0.flags & FNF_EXTERN) == 0 &&
       ci.rettypes_len <= 1 &&
       (sp0.rets_len == 0 || (cg_is_fix(g_tc_type_ids[sp0.rets_off as i64]) &&
                              !cg_needs_result_location(g_tc_type_ids[sp0.rets_off as i64]))) {
           var shared_ok = true;
           var any_rec = false;
           var any_rf = false;
           var any_caught = false;
           var rf_sp = NO_ID;
           var vi: u32 = 0;
           while vi < en.vars_len {
               let sp_i = g_tc_spec_ids[(ci.dispatch_off + vi) as i64];
               let s_i = g_tc_specs[sp_i as i64];
               let sf_i = g_ast_fns[s_i.fn_id as i64];
               let ki = g_cg_sinfo[sp_i as i64];
               let pt_p = g_tc_type_ids[(s_i.argtypes_off + (pos as u32)) as i64];
               if g_ast_types[pt_p as i64].kind != TY_REF || cg_is_fat_ref(pt_p) ||
                  cg_is_pool_param(sp_i, pos as u32) || ki.needssp || ki.located || ki.fv_len > 0 {
                   shared_ok = false;
                   break;
               }
               if (sf_i.flags & FNF_REC) != 0 || (s_i.flags & SPF_INCYCLE) != 0 { any_rec = true; }
               if ki.hasrf {
                   any_rf = true;
                   let caught = g_cg_curspec != NO_ID && cg_spec_needs_target(sp_i, g_cg_curspec);
                   if rf_sp == NO_ID || (caught && !any_caught) { rf_sp = sp_i; }
                   if caught { any_caught = true; }
               }
               vi += 1;
           }
           if shared_ok && any_rec {
               let ret = if sp0.rets_len == 0 { cg_str_add("void") } else { cg_ct0(g_tc_type_ids[sp0.rets_off as i64]) };
               let de_idx = cg_find_disp_entry(ci.dispatch_off, ci.dispatch_len);
               var dname = CgStr {};
               if de_idx >= 0 {
                   dname = g_cg_disp_entries[de_idx].cname;
               } else {
                   dname = cg_unique_s("k_disp");
                   let soff = g_cg_disp_specs.len as u32;
                   var si_d: u32 = 0;
                   while si_d < ci.dispatch_len {
                       g_cg_disp_specs.push(g_tc_spec_ids[(ci.dispatch_off + si_d) as i64]);
                       si_d += 1;
                   }
                   g_cg_disp_entries.push(CgDispEntry { specs_off: soff, specs_len: ci.dispatch_len, cname: dname });
                   let pt_ct = cg_ct0(st);
                   cg_out_s(g_cg_protos, "static ");
                   cg_out_str(g_cg_protos, ret);
                   cg_out_c(g_cg_protos, ' ');
                   cg_out_str(g_cg_protos, dname);
                   cg_out_c(g_cg_protos, '(');
                   cg_out_str(g_cg_protos, pt_ct);
                   cg_out_s(g_cg_protos, " p);\n");

                   cg_out_s(g_cg_dispcode, "static ");
                   cg_out_str(g_cg_dispcode, ret);
                   cg_out_c(g_cg_dispcode, ' ');
                   cg_out_str(g_cg_dispcode, dname);
                   cg_out_c(g_cg_dispcode, '(');
                   cg_out_str(g_cg_dispcode, pt_ct);
                   cg_out_s(g_cg_dispcode, " p) {\n    switch (*(");
                   cg_out_s(g_cg_dispcode, cg_int_ct(cg_tag_store(ein.en_id), true));
                   cg_out_s(g_cg_dispcode, " *)p) {\n");
                   vi = 0;
                   while vi < en.vars_len {
                       let sp_i = g_tc_spec_ids[(ci.dispatch_off + vi) as i64];
                       let ki = g_cg_sinfo[sp_i as i64];
                       let vt = cg_variant_type(enumtype, vi);
                       cg_out_s(g_cg_dispcode, "    case ");
                       cg_out_str(g_cg_dispcode, cg_tag_const(ei, vi));
                       cg_out_s(g_cg_dispcode, ": ");
                       if !cg_str_eq_s(ret, "void") { cg_out_s(g_cg_dispcode, "return "); }
                       cg_out_str(g_cg_dispcode, ki.cname);
                       if cg_is_bytes_t(vt) {
                           cg_out_s(g_cg_dispcode, "(((uint8_t *)p + ");
                           cg_out_i64(g_cg_dispcode, ts);
                           cg_out_s(g_cg_dispcode, "))");
                       } else {
                           cg_out_s(g_cg_dispcode, "((");
                           cg_out_str(g_cg_dispcode, cg_ct0(vt));
                           cg_out_s(g_cg_dispcode, " *)((uint8_t *)p + ");
                           cg_out_i64(g_cg_dispcode, ts);
                           cg_out_s(g_cg_dispcode, "))");
                       }
                       if cg_str_eq_s(ret, "void") { cg_out_s(g_cg_dispcode, "; return;\n"); }
                       else { cg_out_s(g_cg_dispcode, ";\n"); }
                       vi += 1;
                   }
                   cg_out_s(g_cg_dispcode, "    default: K_UNREACHABLE(");
                   cg_out_str(g_cg_dispcode, cg_loc_args(n.fileidx, n.line));
                   cg_out_s(g_cg_dispcode, ");\n    }\n}\n\n");
               }
               let pval = cg_gen_x(sn);
               let p_ao = g_cg_b_str2.len;
               g_cg_b_str2.push(pval);
               let rmark = cg_nest_mark();
               let cbase = g_cg_b_i32.len;
               var star = false;
               vi = 0;
               while vi < en.vars_len {
                   let r = cg_sync_reach(g_tc_spec_ids[(ci.dispatch_off + vi) as i64], p_ao, 1, an_off, an_len);
                   if r < 0 { star = true; break; }
                   let rec = g_cg_fn_reaches[r as i64];
                   if rec.extra.len > 0 {
                       cg_nest_s(cg_reach_str(rec.extra));
                       cg_nest_c(1);
                   }
                   var ci_r: u32 = 0;
                   while ci_r < rec.callees_len {
                       g_cg_b_i32.push(g_cg_fn_reach_callees[(rec.callees_off + ci_r) as i64]);
                       ci_r += 1;
                   }
                   vi += 1;
               }
               var reach: i32 = -1;
               if star {
                   cg_nest_pop(rmark);
               } else {
                   let extra = cg_reach_from_nest(rmark);
                   let coff = g_cg_fn_reach_callees.len as u32;
                   var cj = cbase;
                   while cj < g_cg_b_i32.len {
                       g_cg_fn_reach_callees.push(g_cg_b_i32[cj]);
                       cj += 1;
                   }
                   reach = g_cg_fn_reaches.len as i32;
                   g_cg_fn_reaches.push(CgReachRec {
                       extra:       extra,
                       callees_off: coff,
                       callees_len: (g_cg_fn_reach_callees.len as u32) - coff,
                   });
               }
               g_cg_b_i32.pop_n(g_cg_b_i32.len - cbase);
               g_cg_b_str2.pop_n(1);
               g_cg_b_u32.pop_n(an_len);
               cg_mark_flush(reach);
               var disp_tv = CgStr {};
               if cg_str_eq_s(ret, "void") {
                   cg_b_ind();
                   cg_b_str(dname);
                   cg_b_c('(');
                   cg_b_str(pval);
                   cg_b_s(");\n");
               } else {
                   let tv = cg_fixed_local(g_tc_type_ids[sp0.rets_off as i64], cg_t(), CgStr {}, false, NO_ID);
                   disp_tv = tv;
                   out_rets.push(tv);
                   cg_b_ind();
                   cg_b_str(tv);
                   cg_b_s(" = ");
                   cg_b_str(dname);
                   cg_b_c('(');
                   cg_b_str(pval);
                   cg_b_s(");\n");
               }
               cg_mark_reload(reach);
               let skip_rf = is_tail_rf && ci.fv_body == NO_ID && !any_caught &&
                             ci.rettypes_len == 1 && g_cg_curspec != NO_ID &&
                             g_tc_specs[g_cg_curspec as i64].rets_len > 0 &&
                             cg_teq(g_tc_type_ids[ci.rettypes_off as i64],
                                    g_tc_type_ids[g_tc_specs[g_cg_curspec as i64].rets_off as i64]);
               if any_rf && !skip_rf {
                   var all_nonnull = disp_tv.len > 0;
                   var dvi: u32 = 0;
                   while all_nonnull && dvi < en.vars_len {
                       if !cg_ret_is_nonnull_ptr(g_tc_spec_ids[(ci.dispatch_off + dvi) as i64]) {
                           all_nonnull = false;
                       }
                       dvi += 1;
                   }
                   cg_emit_rf_check(rf_sp, if all_nonnull { disp_tv } else { CgStr {} });
               }
               return;
           }
       }

    var p = CgStr {};
    var copied = CgStr {};
    var sv = CgStr {};
    var tag = CgStr {};
    let snap_base = g_cg_b_str3.len;
    var vi: u32 = 0;
    while vi < en.vars_len { g_cg_b_str3.push(CgStr {}); vi += 1; }

    // Evaluate all arguments in source order (shared[i] stored as slices in g_cg_b_str2)
    let sh_off_base = g_cg_b_i32.len;
    let sh_len_base = g_cg_b_u32_2.len;
    let sh_str_base = g_cg_b_str2.len;
    var ai: i64 = 0;
    while ai < an_len {
        let cur_so = g_cg_b_str2.len as i32;
        g_cg_b_i32.push(cur_so);
        if ai == pos {
            if varmode {
                if isref {
                    let x = cg_gen_x(sn);
                    p = cg_t();
                    cg_b_ind();
                    cg_b_str(cg_ct0(st));
                    cg_b_c(' ');
                    cg_b_str(p);
                    cg_b_s(" = ");
                    cg_b_str(x);
                    cg_b_s(";\n");
                } else {
                    p = cg_gen_ptr(sn);
                }
                let toff = cg_str_begin();
                cg_str_push_s("*(");
                cg_str_push_s(cg_int_ct(cg_tag_store(ein.en_id), true));
                cg_str_push_s(" *)");
                cg_str_push_str(p);
                tag = cg_str_end(toff);

                var wholecopy = false;
                vi = 0;
                while vi < en.vars_len {
                    let sp_i = g_tc_spec_ids[(ci.dispatch_off + vi) as i64];
                    let pt_p = g_tc_type_ids[(g_tc_specs[sp_i as i64].argtypes_off + (pos as u32)) as i64];
                    if g_ast_types[pt_p as i64].kind != TY_REF && cg_is_bytes_t(cg_variant_type(enumtype, vi)) {
                        wholecopy = true;
                        break;
                    }
                    vi += 1;
                }
                if wholecopy {
                    let c_ptr, stk = cg_bytes_temp();
                    copied = c_ptr;
                    let sz = cg_t();
                    cg_b_ind();
                    cg_b_s("int64_t ");
                    cg_b_str(sz);
                    cg_b_s(" = ");
                    cg_b_str(cg_size_x(enumtype, p));
                    cg_b_s(";\n");
                    cg_room(stk, sz);
                    cg_b_ind();
                    cg_b_s("K_MEMCPY(");
                    cg_b_str(cg_top(stk));
                    cg_b_s(", ");
                    cg_b_str(p);
                    cg_b_s(", (size_t)");
                    cg_b_str(sz);
                    cg_b_s(");\n");
                    cg_bump(stk, sz);
                } else {
                    vi = 0;
                    while vi < en.vars_len {
                        let sp_i = g_tc_spec_ids[(ci.dispatch_off + vi) as i64];
                        let pt_p = g_tc_type_ids[(g_tc_specs[sp_i as i64].argtypes_off + (pos as u32)) as i64];
                        let vdecl = g_ast_variants[(en.vars_off + vi) as i64];
                        if g_ast_types[pt_p as i64].kind != TY_REF && !cg_empty_layout(vdecl.fields_off, vdecl.fields_len) {
                            let vt = cg_variant_type(enumtype, vi);
                            let snv = cg_fixed_local(vt, cg_t(), cg_str_add("{0}"), false, NO_ID);
                            g_cg_b_str3[snap_base + vi] = snv;
                            cg_b_ind();
                            cg_b_s("if (");
                            cg_b_str(tag);
                            cg_b_s(" == ");
                            cg_b_str(cg_tag_const(ei, vi));
                            cg_b_s(") ");
                            cg_b_str(snv);
                            cg_b_s(" = *(");
                            cg_b_str(cg_ct0(vt));
                            cg_b_s(" *)(");
                            cg_b_str(p);
                            cg_b_s(" + ");
                            cg_b_i64(ts);
                            cg_b_s(");\n");
                        }
                        vi += 1;
                    }
                }
            } else {
                let value = cg_gen_xd(sn, enumtype);
                sv = cg_fixed_local(enumtype, cg_t(), value, false, NO_ID);
                tag = cg_cat_sc(sv, ".tag");
            }
            g_cg_b_u32_2.push(0);
        } else {
            let _ = cg_emit_arg(sp0_id, g_cg_b_u32[an_off + ai], ai as u32, g_cg_b_str2, true);
            g_cg_b_u32_2.push((g_cg_b_str2.len as u32) - (cur_so as u32));
        }
        ai += 1;
    }

    // Shared return channels
    let rb = out_rets.len;
    let dststk_base = g_cg_b_str3.len;
    let dstlen_base = dststk_base + sp0.rets_len;
    var ri: u32 = 0;
    while ri < sp0.rets_len {
        out_rets.push(CgStr {});
        g_cg_b_str3.push(CgStr {});
        g_cg_b_str3.push(CgStr {});
        ri += 1;
    }
    var reprefix = CgDst {};
    ri = 0;
    while ri < sp0.rets_len {
        let rt = g_tc_type_ids[(sp0.rets_off + ri) as i64];
        let dd = if ri < dst_len { g_cg_b_dst[dst_base + ri] }
                 else if ri == 0 { d0 }
                 else { CgDst {} };
        if cg_is_resz(rt) {
            if dd.k == DK_STACK && dd.lenlv.len > 0 {
                g_cg_b_str3[dststk_base + ri] = dd.s;
                g_cg_b_str3[dstlen_base + ri] = dd.lenlv;
            } else {
                let h, s = cg_rz_temp(rt);
                g_cg_b_str3[dststk_base + ri] = s;
                g_cg_b_str3[dstlen_base + ri] = cg_rz_len_lv(rt, h);
                out_rets[rb + ri] = h;
            }
        } else if cg_is_bytes_t(rt) {
            let base, stk = cg_bytes_result_base(dd);
            out_rets[rb + ri] = base;
            g_cg_b_str3[dststk_base + ri] = stk;
            if ri == 0 && cg_needs_reprefix(dd, rt) { reprefix = dd; }
        } else if cg_needs_result_location(rt) && dd.k == DK_LVALUE && dd.t != NO_ID && cg_teq(rt, dd.t) {
            out_rets[rb + ri] = dd.s;
        } else {
            out_rets[rb + ri] = cg_fixed_local(rt, cg_t(), CgStr {}, false, NO_ID);
        }
        ri += 1;
    }

    cg_b_ind();
    cg_b_s("switch (");
    cg_b_str(tag);
    cg_b_s(") {\n");
    vi = 0;
    while vi < en.vars_len {
        let sp_i = g_tc_spec_ids[(ci.dispatch_off + vi) as i64];
        let s_i = g_tc_specs[sp_i as i64];
        let sf_i = g_ast_fns[s_i.fn_id as i64];
        let ki = g_cg_sinfo[sp_i as i64];
        cg_b_ind();
        cg_b_s("case ");
        cg_b_str(cg_tag_const(ei, vi));
        cg_b_s(": {\n");
        g_cg_ind += 1;
        cg_push_sc(CG_SC_PLAIN);
        let vt = cg_variant_type(enumtype, vi);
        let pt_pos = g_tc_type_ids[(s_i.argtypes_off + (pos as u32)) as i64];
        let byref = g_ast_types[pt_pos as i64].kind == TY_REF;
        var varg = CgStr {};
        var payload = CgStr {};
        if varmode {
            let off = cg_str_begin();
            cg_str_push_c('(');
            cg_str_push_str(if byref { p } else { copied });
            cg_str_push_s(" + ");
            cg_str_push_i64(ts);
            cg_str_push_c(')');
            payload = cg_str_end(off);
        }
        let vdecl = g_ast_variants[(en.vars_off + vi) as i64];
        let snap_vi = g_cg_b_str3[snap_base + vi];
        if byref {
            if cg_is_bytes_t(vt) {
                varg = payload;
            } else {
                let tv = cg_t();
                let vct = cg_ct0(vt);
                cg_b_ind();
                cg_b_str(vct);
                cg_b_s(" *");
                cg_b_str(tv);
                cg_b_s(" = (");
                cg_b_str(vct);
                cg_b_s(" *)(");
                cg_b_str(payload);
                cg_b_s(");\n");
                varg = tv;
            }
        } else if cg_is_bytes_t(vt) {
            varg = payload;
        } else if cg_empty_layout(vdecl.fields_off, vdecl.fields_len) {
            varg = cg_fixed_local(vt, cg_t(), cg_str_add("{0}"), false, NO_ID);
        } else if snap_vi.len > 0 {
            varg = snap_vi;
        } else if payload.len > 0 {
            let off = cg_str_begin();
            cg_str_push_s("*(");
            cg_str_push_str(cg_ct0(vt));
            cg_str_push_s(" *)(");
            cg_str_push_str(payload);
            cg_str_push_c(')');
            varg = cg_fixed_local(vt, cg_t(), cg_str_end(off), false, NO_ID);
        } else {
            let vnm = cg_sanitize_ast(vdecl.name);
            varg = cg_fixed_local(vt, cg_t(), cg_cat_str_s_str(sv, ".u.v_", vnm), false, NO_ID);
        }

        let arm_ao = g_cg_b_str2.len;
        ai = 0;
        while ai < an_len {
            if ai != pos {
                let so = g_cg_b_i32[sh_off_base + ai] as i64;
                let sl = g_cg_b_u32_2[sh_len_base + ai] as i64;
                var si_a: i64 = 0;
                while si_a < sl {
                    g_cg_b_str2.push(g_cg_b_str2[so + si_a]);
                    si_a += 1;
                }
            } else {
                if cg_is_resz(pt_pos) {
                    cg_fail(n.fileidx, n.line, "resizable by-value dispatch payloads are unsupported");
                }
                if cg_ptr_abi(pt_pos) { g_cg_b_str2.push(cg_cat_ss("&", varg)); }
                else { cg_push_arg(g_cg_b_str2, pt_pos, cg_is_pool_param(sp_i, ai as u32), varg); }
            }
            ai += 1;
        }
        var fi: u32 = 0;
        while fi < ki.fv_len {
            let fv = cg_free_var_arg(call_nid, g_cg_sinfo_fvs[(ki.fv_off + fi) as i64]);
            cg_emit_fv_arg(fv, g_cg_b_str2);
            fi += 1;
        }
        ri = 0;
        while ri < s_i.rets_len {
            let rt = g_tc_type_ids[(s_i.rets_off + ri) as i64];
            if cg_is_resz(rt) {
                g_cg_b_str2.push(g_cg_b_str3[dststk_base + ri]);
                g_cg_b_str2.push(cg_cat_ss("&", g_cg_b_str3[dstlen_base + ri]));
            } else if cg_is_bytes_t(rt) {
                g_cg_b_str2.push(g_cg_b_str3[dststk_base + ri]);
            } else if (ri as i32) != ki.cret {
                g_cg_b_str2.push(cg_cat_ss("&", out_rets[rb + ri]));
            }
            ri += 1;
        }
        if ki.needssp {
            cg_no_stack_across_cycle_call(sp_i, n.fileidx, n.line);
            cg_note_stack_call(sp_i, n.fileidx, n.line);
            g_cg_b_str2.push(cg_sp_top());
        }
        if ki.located {
            g_cg_b_str2.push(cg_caller_loc(n.fileidx, n.line));
        }
        let arm_al = g_cg_b_str2.len - arm_ao;
        let reach = cg_sync_reach(sp_i, arm_ao, arm_al, an_off, an_len);
        cg_mark_flush(reach);
        cg_b_ind();
        if ki.cret >= 0 {
            cg_b_str(out_rets[rb + ki.cret]);
            cg_b_s(" = ");
        }
        cg_b_str(ki.cname);
        cg_b_c('(');
        var j_a: i64 = 0;
        while j_a < arm_al {
            if j_a > 0 { cg_b_s(", "); }
            cg_b_str(g_cg_b_str2[arm_ao + j_a]);
            j_a += 1;
        }
        cg_b_s(");\n");
        g_cg_b_str2.pop_n(arm_al);
        cg_mark_reload(reach);
        let skip_rf = is_tail_rf && g_tc_nbi[call_nid as i64] == B_NONE &&
                      ci.fv_body == NO_ID && (sf_i.flags & FNF_EXTERN) == 0 &&
                      ci.rettypes_len == 1 && g_cg_curspec != NO_ID &&
                      g_tc_specs[g_cg_curspec as i64].rets_len > 0 &&
                      cg_teq(g_tc_type_ids[ci.rettypes_off as i64],
                             g_tc_type_ids[g_tc_specs[g_cg_curspec as i64].rets_off as i64]) &&
                      reprefix.t == NO_ID && !cg_spec_needs_target(sp_i, g_cg_curspec);
        if ki.hasrf && !skip_rf {
            let rf_sent = if ki.cret >= 0 && cg_ret_is_nonnull_ptr(sp_i) { out_rets[rb + ki.cret] } else { CgStr {} };
            cg_emit_rf_check(sp_i, rf_sent);
        }
        cg_pop_sc();
        g_cg_ind -= 1;
        cg_l1("} break;");
        vi += 1;
    }
    cg_b_ind();
    cg_b_s("default: K_UNREACHABLE(");
    cg_b_str(cg_loc_args(n.fileidx, n.line));
    cg_b_s(");\n");
    cg_l1("}");
    if reprefix.t != NO_ID {
        cg_emit_reprefix(sp0_id, reprefix, out_rets[rb], CgStr {});
    }
    g_cg_b_str3.pop_n(en.vars_len + 2 * (sp0.rets_len as i64));
    g_cg_b_str2.pop_n(g_cg_b_str2.len - sh_str_base);
    g_cg_b_u32_2.pop_n(an_len);
    g_cg_b_i32.pop_n(an_len);
    g_cg_b_u32.pop_n(an_len);
}

recursive fn cg_emit_call_ex(call_nid: u32, d0: CgDst, dst_base: i64, dst_len: i64, out_rets: CgStr[>..<]&) {
    let n = g_ast_nodes[call_nid as i64];
    let cd = g_ast_calls[n.b as i64];
    if cd.task_await != TAW_NONE {
        cg_emit_task_flow_await(call_nid, d0, dst_base, dst_len, out_rets);
        return;
    }
    let has_ci = bce_has_cinfo(call_nid);
    let ci = if has_ci { g_tc_calls[g_tc_naux[call_nid as i64] as i64] } else { TcCallInfo {} };
    if has_ci && ci.callable_target != NO_ID {
        out_rets.push(cg_emit_callable_conversion(call_nid));
        return;
    }
    if has_ci && ci.callable_ty != NO_ID {
        cg_emit_runtime_call(call_nid, out_rets);
        return;
    }
    let bi = g_tc_nbi[call_nid as i64];
    if !has_ci && bi == B_NONE && g_tc_nsym[call_nid as i64] == NO_ID &&
       n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_IDENT &&
       ast_span_eq_str(g_ast_nodes[n.a as i64].text, "decorator_metadata") {
        out_rets.push(cg_gen_x(g_tc_naux[call_nid as i64]));
        return;
    }
    if d0.k == DK_STACK && d0.lenlv.len > 0 && d0.t != NO_ID &&
       g_ast_types[d0.t as i64].kind == TY_ARRAY && g_ast_types[d0.t as i64].akind == AK_VAR {
        var vt = if bi != B_NONE { d0.t } else { NO_ID };
        if has_ci && ci.dispatch_len > 0 {
            let sp0 = g_tc_specs[g_tc_spec_ids[ci.dispatch_off as i64] as i64];
            if sp0.rets_len > 0 {
                let rt0 = g_tc_type_ids[sp0.rets_off as i64];
                if g_ast_types[rt0 as i64].kind == TY_ARRAY && g_ast_types[rt0 as i64].akind == AK_VAR {
                    vt = rt0;
                }
            }
        }
        if vt != NO_ID {
            let base = cg_t();
            cg_b_ind();
            cg_b_s("uint8_t *");
            cg_b_str(base);
            cg_b_s(" = ");
            cg_b_str(cg_top(d0.s));
            cg_b_s(";\n");
            if bi != B_NONE {
                cg_emit_builtin(call_nid, CgDst { k: DK_STACK, s: d0.s, t: vt }, out_rets);
            } else {
                cg_emit_dispatch(call_nid, CgDst { k: DK_STACK, s: d0.s, t: vt }, dst_base, dst_len, out_rets);
            }
            cg_emit_slide_prefix(base, cg_len_store(vt), d0.s, d0.lenlv);
            return;
        }
    }
    if has_ci && (ci.flags & CF_SCOPE_OP) != 0 {
        cg_emit_task_scope_operation(call_nid, d0, dst_base, dst_len, out_rets);
        return;
    }
    if has_ci && (ci.flags & CF_OWN_TASK) != 0 {
        let val = cg_gen_x(g_ast_node_ids[cd.args_off as i64]);
        if ci.task_box_child != NO_ID {
            out_rets.push(cg_emit_box_task(ci.task_box_child, ci.task_box_erased, val));
        } else {
            out_rets.push(val);
        }
        return;
    }
    if has_ci && (ci.flags & CF_TASK_CANCEL) != 0 {
        g_cg_usestasks = true;
        let obj = g_ast_nodes[n.a as i64].a;
        let sp_top = cg_sp_top();
        let loc = cg_caller_loc(n.fileidx, n.line);
        let tok = cg_sanitize("token");
        if g_ast_nodes[obj as i64].kind == NK_IDENT && g_tc_nsym[obj as i64] != NO_ID {
            let lv = cg_var_loc(g_tc_nsym[obj as i64]);
            cg_b_ind();
            cg_b_s("k_erased_task_cancel(");
            cg_b_str(lv.s);
            cg_b_c('.');
            cg_b_str(tok);
            cg_b_s(", ");
            cg_b_str(sp_top);
            cg_b_s(", ");
            cg_b_str(loc);
            cg_b_s(");\n");
            cg_b_ind();
            cg_b_str(lv.s);
            cg_b_c('.');
            cg_b_str(tok);
            cg_b_s(" = 0;\n");
        } else {
            let val = cg_gen_x(obj);
            cg_b_ind();
            cg_b_s("k_erased_task_cancel((");
            cg_b_str(val);
            cg_b_s(").");
            cg_b_str(tok);
            cg_b_s(", ");
            cg_b_str(sp_top);
            cg_b_s(", ");
            cg_b_str(loc);
            cg_b_s(");\n");
        }
        return;
    }
    if has_ci && (ci.flags & CF_NATIVE_TASK) != 0 {
        let opnd = g_ast_node_ids[cd.args_off as i64];
        let op_ty = tc_get_node_ty(opnd);
        let st = g_ast_structs[g_ast_types[op_ty as i64].sub as i64];
        let tok_f = cg_sanitize_ast(g_ast_fields[st.fields_off as i64].name);
        let val = cg_gen_x(opnd);
        let rt0 = g_tc_type_ids[ci.rettypes_off as i64];
        let task = cg_fixed_local(rt0, cg_t(), CgStr {}, false, NO_ID);
        cg_b_ind();
        cg_b_str(task);
        cg_b_c('.');
        cg_b_str(cg_sanitize("token"));
        cg_b_s(" = (");
        cg_b_str(val);
        cg_b_s(").");
        cg_b_str(tok_f);
        cg_b_s(";\n");
        out_rets.push(task);
        return;
    }
    if has_ci && (ci.flags & CF_TASK_COMB) != 0 {
        let vb = g_cg_b_str2.len;
        var ai: u32 = 0;
        while ai < cd.args_len {
            g_cg_b_str2.push(cg_gen_x(g_ast_node_ids[(cd.args_off + ai) as i64]));
            ai += 1;
        }
        let rt0 = g_tc_type_ids[ci.rettypes_off as i64];
        let task = cg_fixed_local(rt0, cg_t(), CgStr {}, false, NO_ID);
        ai = 0;
        while ai < cd.args_len {
            let cf = cg_sanitize(cg_str(cg_cat_si("c", ai)));
            cg_b_ind();
            cg_b_str(task);
            cg_b_c('.');
            cg_b_str(cf);
            cg_b_s(" = ");
            cg_b_str(g_cg_b_str2[vb + ai]);
            cg_b_s(";\n");
            ai += 1;
        }
        g_cg_b_str2.pop_n(cd.args_len as i64);
        out_rets.push(task);
        return;
    }
    if bi != B_NONE {
        cg_emit_builtin(call_nid, d0, out_rets);
        return;
    }
    if has_ci && ci.fv_body != NO_ID {
        cg_emit_fv_call(call_nid, d0, out_rets);
        return;
    }
    if has_ci && ci.dispatch_len > 0 {
        cg_emit_dispatch(call_nid, d0, dst_base, dst_len, out_rets);
        return;
    }
    let sp_id = if has_ci && ci.spec_id != NO_ID { ci.spec_id } else { g_tc_nsym[call_nid as i64] };
    let sf = g_ast_fns[g_tc_specs[sp_id as i64].fn_id as i64];
    if (sf.flags & FNF_EXTERN) != 0 {
        cg_emit_extern_call(call_nid, sp_id, out_rets);
        return;
    }
    let stage = cg_task_direct_stage(sp_id, ci);
    cg_emit_spec_call(call_nid, if stage != NO_ID { stage } else { sp_id }, d0, dst_base, dst_len, out_rets);
}

recursive fn cg_emit_call(call_nid: u32, d0: CgDst, out_rets: CgStr[>..<]&) {
    cg_emit_call_ex(call_nid, d0, 0, 0, out_rets);
}

fn cg_call_res_loc(call_nid: u32, r0: CgStr) -> CgLoc {
    let rt = cg_call_ret_type(call_nid, 0);
    if tc_is_plain_ref(rt) {
        let sub = g_ast_types[rt as i64].sub;
        if cg_is_resz(sub) { return cg_fat_ref_loc(r0, sub); }
        if cg_is_bytes_t(sub) { return cg_bytes_loc(r0, sub, CgLoc {}); }
        return CgLoc { s: cg_pointee_lv(r0, sub), t: sub, val: true };
    }
    if cg_is_resz(rt) { return cg_rz_temp_loc(rt, r0, CgStr {}); }
    if cg_is_bytes_t(rt) { return cg_bytes_loc(r0, rt, CgLoc {}); }
    return CgLoc { s: r0, t: rt, val: true };
}

recursive fn cg_call_val0(call_nid: u32, r0: CgStr, want: u32) -> CgStr {
    let rt = cg_call_ret_type(call_nid, 0);
    let et = if want != NO_ID { want } else { tc_get_node_ty(call_nid) };
    let n = g_ast_nodes[call_nid as i64];
    if g_tc_nbi[call_nid as i64] == B_COPY { return r0; }
    if bce_has_cinfo(call_nid) && g_tc_calls[g_tc_naux[call_nid as i64] as i64].fv_body != NO_ID { return r0; }
    if rt != NO_ID && et != NO_ID && cg_is_static_limited(et) {
        let st = if tc_is_plain_ref(rt) { g_ast_types[rt as i64].sub } else { rt };
        let sk = g_ast_types[st as i64].kind;
        if (sk == TY_ARRAY || sk == TY_SLICE) && !cg_teq(st, et) {
            return cg_adapt_to_fixed(cg_call_res_loc(call_nid, r0), et, n.fileidx, n.line);
        }
    }
    let st = if rt != NO_ID && tc_is_plain_ref(rt) { g_ast_types[rt as i64].sub } else { rt };
    if st != NO_ID && g_ast_types[st as i64].kind == TY_ARRAY &&
       et != NO_ID && g_ast_types[et as i64].kind == TY_SLICE {
        var lv = cg_call_res_loc(call_nid, r0);
        if lv.val && st == rt {
            lv.s = cg_fixed_local(rt, cg_t(), r0, false, NO_ID);
        }
        return cg_load_loc(lv, et, n.fileidx, n.line);
    }
    if rt != NO_ID && g_ast_types[rt as i64].kind == TY_REF && g_ast_types[rt as i64].storage < 0 &&
       et != NO_ID && g_ast_types[et as i64].kind != TY_REF && g_ast_types[et as i64].kind != TY_VOID {
        let sub = g_ast_types[rt as i64].sub;
        if cg_is_varint_t(sub) { return cg_cat_s_str_s("k_zig_read(", r0, ")"); }
        if cg_is_resz(sub) || cg_is_bytes_t(sub) { return r0; }
        return cg_pointee_lv(r0, sub);
    }
    return r0;
}

// ============================================================================
// Part 7: Scopes, Restores, Loops, Divisors, Exits, Locals & Returns
//         (`src/codegen_frames.h:1175-1244`, `src/codegen_stmts.h`)
// ============================================================================

recursive fn cg_ns_push_var(vid: u32) {
    if vid == NO_ID { return; }
    cg_ensure_var_tables();
    g_cg_ns_snaps.push(CgNameScopeSnap {
        vid:       vid,
        vname_ep:  g_cg_vname_ep[vid as i64],
        vname:     g_cg_vname[vid as i64],
        vstk_ep:   g_cg_vstk_ep[vid as i64],
        vstk:      g_cg_vstk[vid as i64],
        vpool_ep:  g_cg_vpool_ep[vid as i64],
        vpool_fl:  g_cg_vpool_fl[vid as i64],
        vpool_stk: g_cg_vpool_flstk[vid as i64],
    });
    let vd = g_tc_vars[vid as i64];
    var ci: u32 = 0;
    while ci < vd.comps_len {
        let cv = g_tc_var_ids[(vd.comps_off + ci) as i64];
        if cv != NO_ID { cg_ns_push_var(cv); }
        ci += 1;
    }
}

recursive fn cg_ns_collect(nid: u32) {
    if nid == NO_ID { return; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_VARDECL {
        if (n.flags & NF_FLAG6) != 0 { return; }
        let cnt = bce_vardecl_def_count(nid);
        var i: u32 = 0;
        while i < cnt {
            cg_ns_push_var(bce_vardecl_def_at(nid, i));
            i += 1;
        }
    } else if k == NK_FORLOOP {
        cg_ns_push_var(g_tc_nsym[nid as i64]);
        if n.b < g_tc_for_idx.len { cg_ns_push_var(g_tc_for_idx[n.b as i64]); }
    } else if k == NK_MATCHEXPR {
        var ai: u32 = 0;
        while ai < n.c {
            let idx = (n.b + ai) as i64;
            if idx < g_tc_arm_binder.len { cg_ns_push_var(g_tc_arm_binder[idx]); }
            ai += 1;
        }
    } else if k == NK_CALL && bce_has_cinfo(nid) {
        let ci = g_tc_calls[g_tc_naux[nid as i64] as i64];
        var i: u32 = 0;
        while i < ci.fv_params_len {
            cg_ns_push_var(g_tc_var_ids[(ci.fv_params_off + i) as i64]);
            i += 1;
        }
    }
    let cb = g_cg_b_u32.len;
    cg_push_run_children(nid, g_cg_b_u32);
    let ce = g_cg_b_u32.len;
    var i = cb;
    while i < ce {
        cg_ns_collect(g_cg_b_u32[i]);
        i += 1;
    }
    g_cg_b_u32.pop_n(ce - cb);
}

fn cg_name_scope_begin(body_nid: u32, extra1: u32 = NO_ID, extra2: u32 = NO_ID) -> i64 {
    let mark = g_cg_ns_snaps.len;
    cg_ns_push_var(extra1);
    cg_ns_push_var(extra2);
    cg_ns_collect(body_nid);
    return mark;
}

fn cg_name_scope_end(mark: i64) {
    while g_cg_ns_snaps.len > mark {
        let s = g_cg_ns_snaps.pop();
        let i = s.vid as i64;
        g_cg_vname_ep[i] = s.vname_ep;
        g_cg_vname[i] = s.vname;
        g_cg_vstk_ep[i] = s.vstk_ep;
        g_cg_vstk[i] = s.vstk;
        g_cg_vpool_ep[i] = s.vpool_ep;
        g_cg_vpool_fl[i] = s.vpool_fl;
        g_cg_vpool_flstk[i] = s.vpool_stk;
    }
}

recursive fn cg_loop_mentions_var(nid: u32, target_vid: u32) -> bool {
    if nid == NO_ID || nid >= g_ast_nodes.len { return false; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_IDENT { return g_tc_nsym[nid as i64] == target_vid; }
    if k == NK_BLOCK {
        var i: u32 = 0;
        while i < n.b {
            if cg_loop_mentions_var(g_ast_node_ids[(n.a + i) as i64], target_vid) { return true; }
            i += 1;
        }
        return cg_loop_mentions_var(n.c, target_vid);
    }
    if k == NK_IFEXPR || k == NK_SLICEEXPR {
        return cg_loop_mentions_var(n.a, target_vid) ||
               cg_loop_mentions_var(n.b, target_vid) ||
               cg_loop_mentions_var(n.c, target_vid);
    }
    if k == NK_WHILE || k == NK_BINARY || k == NK_ASSIGN || k == NK_INDEX || k == NK_RANGEEXPR {
        return cg_loop_mentions_var(n.a, target_vid) || cg_loop_mentions_var(n.b, target_vid);
    }
    if k == NK_INLINEBLOCK { return cg_loop_mentions_var(n.c, target_vid); }
    if k == NK_LOOPEXPR || k == NK_EARLYBLOCK || k == NK_DEFER || k == NK_UNARY ||
       k == NK_DOT || k == NK_ASCAST || k == NK_INCDEC || k == NK_BREAK {
        return cg_loop_mentions_var(n.a, target_vid);
    }
    if k == NK_FORLOOP {
        let fd = g_ast_fors[n.b as i64];
        return cg_loop_mentions_var(fd.iter, target_vid) || cg_loop_mentions_var(fd.body, target_vid);
    }
    if k == NK_MATCHEXPR {
        if cg_loop_mentions_var(n.a, target_vid) { return true; }
        var i: u32 = 0;
        while i < n.c {
            if cg_loop_mentions_var(g_ast_arms[(n.b + i) as i64].body, target_vid) { return true; }
            i += 1;
        }
        return false;
    }
    if k == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        var i: u32 = 0;
        while i < vd.inits_len {
            if cg_loop_mentions_var(g_ast_node_ids[(vd.inits_off + i) as i64], target_vid) { return true; }
            i += 1;
        }
        return false;
    }
    if k == NK_CALL {
        if cg_loop_mentions_var(n.a, target_vid) { return true; }
        let cd = g_ast_calls[n.b as i64];
        var i: u32 = 0;
        while i < cd.args_len {
            if cg_loop_mentions_var(g_ast_node_ids[(cd.args_off + i) as i64], target_vid) { return true; }
            i += 1;
        }
        return false;
    }
    if k == NK_RETURN {
        var i: u32 = 0;
        while i < n.b {
            if cg_loop_mentions_var(g_ast_node_ids[(n.a + i) as i64], target_vid) { return true; }
            i += 1;
        }
        return false;
    }
    return false;
}

fn cg_view_can_restrict(loop_nid: u32, lh: BceLoopHoist, ri: u32) -> bool {
    if g_cg_opts.norestrict { return false; }
    let vid = g_bce_hoist_refs[(lh.href_off + ri) as i64];
    if vid >= g_cg_refalias_ep.len { return false; }
    if g_cg_refalias_ep[vid as i64] != g_cg_fn_ep { return false; }
    let r = g_cg_refalias[vid as i64];
    if r == NO_ID || g_cg_aliaspath[vid as i64] != NO_ID { return false; }
    let rvd = g_tc_vars[r as i64];
    if rvd.owner_spec != g_cg_curspec || rvd.global_idx >= 0 { return false; }
    // Ensure no other hoisted ref in this loop aliases the same local root or has an unknown root.
    var rj: u32 = 0;
    while rj < lh.href_len {
        if rj != ri {
            let v2 = g_bce_hoist_refs[(lh.href_off + rj) as i64];
            if v2 >= g_cg_refalias_ep.len || g_cg_refalias_ep[v2 as i64] != g_cg_fn_ep { return false; }
            let r2 = g_cg_refalias[v2 as i64];
            if r2 == NO_ID || r2 == r { return false; }
        }
        rj += 1;
    }
    return !cg_loop_mentions_var(loop_nid, r);
}

recursive fn cg_view_scope_enter(loop_nid: u32) -> CgViewScopeMark {
    let m = CgViewScopeMark { refs_mark: g_cg_vs_refs.len, fields_mark: g_cg_vs_fields.len };
    var i: i64 = 0;
    while i < g_bce_loop_hoists.len {
        let lh = g_bce_loop_hoists[i];
        if lh.loop_nid == loop_nid {
            var ri: u32 = 0;
            while ri < lh.href_len {
                let vid = g_bce_hoist_refs[(lh.href_off + ri) as i64];
                let use_r = cg_view_can_restrict(loop_nid, lh, ri);
                if cg_add_view(vid, use_r) { g_cg_vs_refs.push(vid); }
                ri += 1;
            }
            var fi: u32 = 0;
            while fi < lh.hfld_len {
                let hf = g_bce_hoist_fields[(lh.hfld_off + fi) as i64];
                let idx = cg_add_field_view(hf.rootv,
                    g_bce_hoist_fpaths[(hf.path_off as i64)..((hf.path_off + hf.path_len) as i64)]);
                if idx >= 0 { g_cg_vs_fields.push(idx); }
                fi += 1;
            }
            break;
        }
        i += 1;
    }
    return m;
}

fn cg_view_scope_exit(m: CgViewScopeMark) {
    while g_cg_vs_refs.len > m.refs_mark {
        let vid = g_cg_vs_refs.pop();
        g_cg_view_ep[vid as i64] = 0;
    }
    while g_cg_vs_fields.len > m.fields_mark {
        let idx = g_cg_vs_fields.pop();
        g_cg_fieldviews[idx].active = false;
    }
}

recursive fn cg_emit_defer_body(defer_nid: u32) {
    let tj = g_cg_termjump;
    let body = g_ast_nodes[defer_nid as i64].a;
    let ns_mark = cg_name_scope_begin(body, NO_ID, NO_ID);
    cg_push_sc(CG_SC_PLAIN);
    cg_l1("{");
    g_cg_ind += 1;
    let bn = g_ast_nodes[body as i64];
    var i: u32 = 0;
    while i < bn.b {
        cg_gen_stmt(g_ast_node_ids[(bn.a + i) as i64]);
        i += 1;
    }
    if bn.c != NO_ID { cg_gen_stmt(bn.c); }
    cg_pop_sc();
    g_cg_ind -= 1;
    cg_l1("}");
    cg_name_scope_end(ns_mark);
    g_cg_termjump = tj;
}

recursive fn cg_emit_restores(si: i64, suspending: bool = false, on_error: bool = false) {
    let sc = g_cg_cscopes[si];
    if sc.task_controller != NO_ID { cg_emit_task_scope_close(sc.task_controller); }
    let s_lo = sc.saves_base as i64;
    let s_hi = cg_scope_saves_end(si) as i64;
    let d_lo = sc.defers_base as i64;
    let d_hi = cg_scope_defers_end(si) as i64;
    if d_hi <= d_lo {
        var i = s_hi - 1;
        while i >= s_lo {
            cg_restore_stack(g_cg_scope_saves[i]);
            i -= 1;
        }
        return;
    }
    // Snapshot saves and defers because emitting a defer opens nested scopes
    let sb = g_cg_b_save.len;
    var i = s_lo;
    while i < s_hi { g_cg_b_save.push(g_cg_scope_saves[i]); i += 1; }
    let scnt = s_hi - s_lo;
    let db = g_cg_b_defer.len;
    i = d_lo;
    while i < d_hi { g_cg_b_defer.push(g_cg_scope_defers[i]); i += 1; }
    let dcnt = d_hi - d_lo;

    var di = dcnt - 1;
    var k = scnt;
    while k >= 0 {
        while di >= 0 && (g_cg_b_defer[db + di].save_idx) == k {
            let dnid = g_cg_b_defer[db + di].defer_nid;
            let erronly = (g_ast_nodes[dnid as i64].flags & NF_FLAG0) != 0;
            if !erronly || on_error {
                cg_emit_defer_body(dnid);
            }
            di -= 1;
        }
        if k > 0 { cg_restore_stack(g_cg_b_save[sb + k - 1]); }
        k -= 1;
    }
    g_cg_b_save.pop_n(scnt);
    g_cg_b_defer.pop_n(dcnt);
}

fn cg_clear_top_scope_cleanups() {
    let si = g_cg_cscopes.len - 1;
    let sc = g_cg_cscopes[si];
    if g_cg_scope_saves.len > sc.saves_base {
        g_cg_scope_saves.pop_n(g_cg_scope_saves.len - sc.saves_base);
    }
    if g_cg_scope_defers.len > sc.defers_base {
        g_cg_scope_defers.pop_n(g_cg_scope_defers.len - sc.defers_base);
    }
}

recursive fn cg_pop_sc() {
    let si = g_cg_cscopes.len - 1;
    cg_emit_restores(si, false, false);
    let sc = g_cg_cscopes[si];
    g_cg_stknext = sc.stkbase;
    if g_cg_scope_saves.len > sc.saves_base {
        g_cg_scope_saves.pop_n(g_cg_scope_saves.len - sc.saves_base);
    }
    if g_cg_scope_defers.len > sc.defers_base {
        g_cg_scope_defers.pop_n(g_cg_scope_defers.len - sc.defers_base);
    }
    let _ = g_cg_cscopes.pop();
}

recursive fn cg_emit_exit_restores(to: i32, suspending: bool = false, on_error: bool = false) {
    var i = g_cg_cscopes.len - 1;
    while i >= to {
        cg_emit_restores(i, suspending, on_error);
        i -= 1;
    }
}

// ---- Blocks & Statements ---------------------------------------------------

recursive fn cg_gen_block_inner(block_nid: u32, d: CgDst, first: u32 = 0, exitscope: i32 = -1) {
    let region = cg_mark_block_begin();
    let bn = g_ast_nodes[block_nid as i64];
    if bn.kind != NK_BLOCK {
        cg_emit_line(bn.fileidx, bn.line);
        if !cg_is_void_t(tc_get_node_ty(block_nid)) && d.k != DK_DISCARD {
            if exitscope >= 0 { cg_gen_exit_value(block_nid, exitscope); }
            else { cg_gen_any(block_nid, d); }
        } else {
            cg_gen_any(block_nid, CgDst {});
        }
        cg_mark_loop_end(region);
        return;
    }
    var i = first;
    while i < bn.b {
        cg_gen_stmt(g_ast_node_ids[(bn.a + i) as i64]);
        i += 1;
    }
    if bn.c != NO_ID {
        let tn = g_ast_nodes[bn.c as i64];
        cg_emit_line(tn.fileidx, tn.line);
        if !cg_is_void_t(tc_get_node_ty(bn.c)) && d.k != DK_DISCARD {
            if exitscope >= 0 { cg_gen_exit_value(bn.c, exitscope); }
            else { cg_gen_any(bn.c, d); }
        } else {
            cg_gen_any(bn.c, CgDst {});
        }
    }
    cg_mark_loop_end(region);
}

recursive fn cg_gen_inline_args(block_nid: u32) -> u32 {
    let bn = g_ast_nodes[block_nid as i64];
    var n: u32 = 0;
    while n < bn.b {
        let st = g_ast_node_ids[(bn.a + n) as i64];
        if g_ast_nodes[st as i64].kind != NK_VARDECL ||
           (g_tc_nflags[st as i64] & TCNF_INLINE_ARG) == 0 {
            break;
        }
        cg_gen_stmt2(st);
        n += 1;
    }
    return n;
}

fn cg_private_i64(id: u32) -> bool {
    if id == NO_ID || g_ast_nodes[id as i64].kind != NK_IDENT { return false; }
    let vid = g_tc_nsym[id as i64];
    if !opt_ls_private_scalar(vid) { return false; }
    let vd = g_tc_vars[vid as i64];
    let t = g_ast_types[vd.type_id as i64];
    return t.kind == TY_INT && t.storage == IS_I64 && (t.flags & TYF_HAS_IX) == 0 &&
           (vd.flags & (VF_ISPARAM | VF_SLOTREF)) == 0 && g_cg_refalias_ep[vid as i64] != g_cg_fn_ep;
}

fn cg_only_statement(body: u32) -> u32 {
    let b = g_ast_nodes[body as i64];
    if b.kind == NK_BLOCK && b.b == 0 { return b.c; }
    if b.kind != NK_BLOCK || b.b != 1 || b.c != NO_ID { return NO_ID; }
    return g_ast_node_ids[b.a as i64];
}

// For n = 2^k, every low bit is set in half the masks 0..n-1.
// With x = high + low, the sum for one element is:
//   XOR: n * high + n/2 * (n-1)
//   AND: n/2 * low
//   OR:  n/2 * (x + high) + n/2 * (n-1)
// Factor the common multipliers out of the scan. Only wrapping i64
// addition permits this reordering, so keep the scalar debug loop.
recursive fn cg_mask_sum(nid: u32) -> bool {
    if g_cg_tf_active || g_cg_opts.noelide || g_cg_opts.checked_data_stacks ||
       g_tc_naux[nid as i64] != IK_COUNT { return false; }
    let outer = g_ast_fors[g_ast_nodes[nid as i64].b as i64];
    let count = g_ast_nodes[outer.iter as i64];
    if count.kind != NK_INTLIT || (count.flags & NF_FLAG0) != 0 { return false; }
    let n = g_ast_i64s[count.a as i64];
    if n < 2 || (n & (n - 1)) != 0 { return false; }
    let mask = g_tc_nsym[nid as i64];
    if mask == NO_ID || !cg_teq(g_tc_vars[mask as i64].type_id, g_tc_prim_ints[IS_I64 as i64]) { return false; }
    let loop_id = cg_only_statement(outer.body);
    if loop_id == NO_ID || g_ast_nodes[loop_id as i64].kind != NK_FORLOOP { return false; }
    let kind = g_tc_naux[loop_id as i64];
    if kind != IK_ARRAY && kind != IK_SLICE { return false; }
    let inner = g_ast_fors[g_ast_nodes[loop_id as i64].b as i64];
    if g_ast_nodes[inner.iter as i64].kind != NK_IDENT { return false; }
    let src = g_tc_nsym[inner.iter as i64];
    if src == NO_ID || src >= g_tc_vars.len { return false; }
    let source_type = g_tc_vars[src as i64].type_id;
    if source_type == NO_ID { return false; }
    let at = g_ast_types[source_type as i64];
    if (at.kind != TY_ARRAY && at.kind != TY_SLICE) || at.sub == NO_ID { return false; }
    let et = g_ast_types[at.sub as i64];
    if et.kind != TY_INT || et.storage < IS_I8 || et.storage >= IS_U64 || (et.flags & TYF_HAS_IX) != 0 { return false; }
    let elem = g_tc_nsym[loop_id as i64];
    if elem == NO_ID || !cg_teq(g_tc_vars[elem as i64].type_id, at.sub) { return false; }
    let st = cg_only_statement(inner.body);
    if st == NO_ID { return false; }
    let add = g_ast_nodes[st as i64];
    if add.kind != NK_ASSIGN || add.op != TK_PLUSEQ || !cg_private_i64(add.a) ||
       (g_tc_nflags[st as i64] & TCNF_ASSIGN_POINTEE) != 0 { return false; }
    let op = g_ast_nodes[add.b as i64];
    if op.kind != NK_BINARY || (op.op != TK_XOR && op.op != TK_BITAND && op.op != TK_BITOR) ||
       !cg_teq(tc_get_node_ty(add.b), g_tc_prim_ints[IS_I64 as i64]) { return false; }
    if !(opt_ls_is_var_ref(op.a, elem) && opt_ls_is_var_ref(op.b, mask)) &&
       !(opt_ls_is_var_ref(op.b, elem) && opt_ls_is_var_ref(op.a, mask)) { return false; }

    cg_l1("if (!K_DEBUG) {");
    g_cg_ind += 1;
    let view = cg_array_view(cg_gen_loc(inner.iter));
    let dst = cg_gen_loc(add.a).s;
    let i = cg_t();
    let x = cg_t();
    let sum = cg_t();
    cg_l3("uint64_t ", sum, " = 0;");
    cg_b_ind(); cg_b_s("for (int64_t "); cg_b_str(i); cg_b_s(" = 0; ");
    cg_b_str(i); cg_b_s(" < ("); cg_b_str(view.len); cg_b_s("); ++"); cg_b_str(i); cg_b_s(") {\n");
    g_cg_ind += 1;
    cg_b_ind(); cg_b_s("uint64_t "); cg_b_str(x); cg_b_s(" = (uint64_t)((const ");
    cg_b_str(cg_ct0(at.sub)); cg_b_s(" *)("); cg_b_str(view.elems); cg_b_s("))[");
    cg_b_str(i); cg_b_s("];\n");
    cg_b_ind(); cg_b_str(sum); cg_b_s(" += ");
    if op.op == TK_BITOR { cg_b_str(x); cg_b_s(" + "); }
    cg_b_c('('); cg_b_str(x); cg_b_s(if op.op == TK_BITAND { " & " } else { " & ~" });
    cg_b_i64(n - 1); cg_b_s("ULL);\n");
    g_cg_ind -= 1;
    cg_l1("}");
    cg_b_ind(); cg_b_str(dst); cg_b_s(" = (int64_t)((uint64_t)"); cg_b_str(dst);
    cg_b_s(" + "); cg_b_str(sum); cg_b_s(" * "); cg_b_i64(if op.op == TK_XOR { n } else { n / 2 });
    cg_b_s("ULL");
    if op.op != TK_BITAND {
        cg_b_s(" + (uint64_t)("); cg_b_str(view.len); cg_b_s(") * ");
        cg_b_i64(n / 2); cg_b_s("ULL * "); cg_b_i64(n - 1); cg_b_s("ULL");
    }
    cg_b_s(");\n");
    g_cg_ind -= 1;
    cg_l1("} else {");
    g_cg_ind += 1;
    return true;
}

recursive fn cg_gen_stmt(nid: u32) {
    cg_push_sc(CG_SC_STMT);
    g_cg_termjump = false;
    let n = g_ast_nodes[nid as i64];
    cg_emit_line(n.fileidx, n.line);
    // The fallback must still be generated when the native compiler
    // selects K_DEBUG after K code generation.
    let folded = g_opt_aggressive && n.kind == NK_FORLOOP && cg_mask_sum(nid);
    cg_gen_stmt2(nid);
    if folded {
        g_cg_ind -= 1;
        cg_l1("}");
    }
    if g_cg_termjump {
        cg_clear_top_scope_cleanups();
    }
    cg_pop_sc();
    g_cg_termjump = false;
}

// ---- Loop Divisor Hoisting -------------------------------------------------

recursive fn cg_divisor_value(nid: u32, ok: CgStr&) -> CgStr {
    let n = g_ast_nodes[nid as i64];
    if n.kind != NK_ASCAST { return cg_gen_x(nid); }
    let tt = tc_get_node_ty(nid);
    if cg_is_index_t(tt) { return cg_gen_x(nid); }
    let x = cg_divisor_value(n.a, ok);
    let st = tc_get_node_ty(n.a);
    let sto = g_ast_types[tt as i64].storage;
    var cond = CgStr {};
    if (n.flags & NF_FLAG0) == 0 && !cg_teq(st, tt) {
        let lo, hi = bce_int_range(sto);
        let sst = g_ast_types[st as i64].storage;
        if sst == IS_U64 {
            if sto != IS_U64 {
                let off = cg_str_begin();
                cg_str_push_s("(uint64_t)(");
                cg_str_push_str(x);
                cg_str_push_s(") <= ");
                cg_str_push_u64(hi as u64);
                cg_str_push_s("ULL");
                cond = cg_str_end(off);
            }
        } else {
            let slo, shi = bce_int_range(sst);
            let off = cg_str_begin();
            var any = false;
            if slo < lo {
                cg_str_push_s("(int64_t)(");
                cg_str_push_str(x);
                cg_str_push_s(") >= ");
                cg_str_push_str(cg_int_str(lo));
                any = true;
            }
            if shi > hi {
                if any { cg_str_push_s(" && "); }
                cg_str_push_s("(int64_t)(");
                cg_str_push_str(x);
                cg_str_push_s(") <= ");
                cg_str_push_str(cg_int_str(hi));
                any = true;
            }
            if any { cond = cg_str_end(off); }
        }
    }
    if cond.len > 0 {
        if cg_str_eq_s(ok, "1") { ok = cond; }
        else { ok = cg_cat_str_s_str(ok, " && ", cond); }
    }
    let off = cg_str_begin();
    cg_str_push_c('(');
    cg_str_push_s(cg_int_ct(sto, true));
    cg_str_push_s(")(");
    cg_str_push_str(x);
    cg_str_push_c(')');
    return cg_str_end(off);
}

var g_cg_hd_ep:   u32       = 0;
var g_cg_hd_mark: u32[>..<] = [];

fn cg_hd_next_ep() -> u32 {
    cg_ensure_var_tables();
    while g_cg_hd_mark.len < g_tc_vars.len { g_cg_hd_mark.push(0); }
    g_cg_hd_ep += 1;
    if g_cg_hd_ep == 0 {
        var i: i64 = 0;
        while i < g_cg_hd_mark.len { g_cg_hd_mark[i] = 0; i += 1; }
        g_cg_hd_ep = 1;
    }
    return g_cg_hd_ep;
}

fn cg_hd_mark_var(vid: u32, ep: u32) {
    if vid != NO_ID && vid < g_cg_hd_mark.len { g_cg_hd_mark[vid as i64] = ep; }
}

recursive fn cg_hd_mark_all(nid: u32, ep: u32) {
    if nid == NO_ID { return; }
    let n = g_ast_nodes[nid as i64];
    if n.kind == NK_IDENT { cg_hd_mark_var(g_tc_nsym[nid as i64], ep); }
    let cb = g_cg_b_u32.len;
    cg_push_run_children(nid, g_cg_b_u32);
    let ce = g_cg_b_u32.len;
    var i = cb;
    while i < ce { cg_hd_mark_all(g_cg_b_u32[i], ep); i += 1; }
    g_cg_b_u32.pop_n(ce - cb);
}

recursive fn cg_hd_mark_written(nid_in: u32, ep: u32) {
    var nid = nid_in;
    while nid != NO_ID {
        let n = g_ast_nodes[nid as i64];
        if n.kind == NK_IDENT { cg_hd_mark_var(g_tc_nsym[nid as i64], ep); return; }
        if n.kind == NK_DOT || n.kind == NK_INDEX || n.kind == NK_SLICEEXPR || n.kind == NK_UNARY {
            nid = n.a;
        } else {
            cg_hd_mark_all(nid, ep);
            return;
        }
    }
}

recursive fn cg_hd_walk(nid: u32, ep: u32) {
    if nid == NO_ID { return; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_FNDECL || k == NK_FUNVAL { return; }
    if k == NK_VARDECL {
        if (n.flags & NF_FLAG6) != 0 { return; }
        let cnt = bce_vardecl_def_count(nid);
        var i: u32 = 0;
        while i < cnt { cg_hd_mark_var(bce_vardecl_def_at(nid, i), ep); i += 1; }
    } else if k == NK_ASSIGN || k == NK_INCDEC {
        cg_hd_mark_written(n.a, ep);
    } else if k == NK_FORLOOP {
        cg_hd_mark_var(g_tc_nsym[nid as i64], ep);
        if n.b < g_tc_for_idx.len { cg_hd_mark_var(g_tc_for_idx[n.b as i64], ep); }
    } else if k == NK_MATCHEXPR {
        var ai: u32 = 0;
        while ai < n.c {
            let idx = (n.b + ai) as i64;
            if idx < g_tc_arm_binder.len { cg_hd_mark_var(g_tc_arm_binder[idx], ep); }
            ai += 1;
        }
    } else if k == NK_CALL {
        if bce_has_cinfo(nid) {
            let ci = g_tc_calls[g_tc_naux[nid as i64] as i64];
            var i: u32 = 0;
            while i < ci.fv_params_len { cg_hd_mark_var(g_tc_var_ids[(ci.fv_params_off + i) as i64], ep); i += 1; }
        }
        let bi = g_tc_nbi[nid as i64];
        if bi != B_NONE && (comp_builtin_meta(bi).flags & BF_WRITE) != 0 {
            cg_hd_mark_written(cg_call_first_arg(nid), ep);
        }
    }
    let ok_dv, dv = cg_as_division(nid);
    if ok_dv && cg_loop_divisible(dv) { g_cg_hoist_divs.push(dv); }
    let cb = g_cg_b_u32.len;
    cg_push_run_children(nid, g_cg_b_u32);
    let ce = g_cg_b_u32.len;
    var i = cb;
    while i < ce { cg_hd_walk(g_cg_b_u32[i], ep); i += 1; }
    g_cg_b_u32.pop_n(ce - cb);
}

recursive fn cg_hoist_divisors(loopbody: u32, cond: u32, b1: u32, b2: u32) -> i64 {
    let added_mark = g_cg_div_added.len;
    let ep = cg_hd_next_ep();
    cg_hd_mark_var(b1, ep);
    cg_hd_mark_var(b2, ep);
    let dbase = g_cg_hoist_divs.len;
    cg_hd_walk(loopbody, ep);
    cg_hd_walk(cond, ep);
    let dend = g_cg_hoist_divs.len;
    var i = dbase;
    while i < dend {
        let dv = g_cg_hoist_divs[i];
        let key, root, path = cg_division_key(dv);
        if key.len == 0 || root == NO_ID { i += 1; continue; }
        let ok_ex, ex_idx = cg_smap_get_str(g_cg_divmagic_tbl[..], key);
        if ok_ex && ex_idx != NO_ID { i += 1; continue; }
        if g_cg_hd_mark[root as i64] == ep { i += 1; continue; }
        let rvd = g_tc_vars[root as i64];
        if (rvd.flags & VF_CAPTURED) != 0 || rvd.ref_write != NO_ID || g_cg_nrvo[root as i64].ep == g_cg_fn_ep {
            i += 1;
            continue;
        }
        let is_glb = (rvd.flags & VF_ISGLOBAL) != 0;
        if is_glb || g_cg_curspec == NO_ID {
            let named = if is_glb { g_cg_gnames[root as i64].len > 0 }
                        else { g_cg_vname_ep[root as i64] == g_cg_fn_ep };
            if path || (rvd.flags & VF_ISVAR) != 0 || !named { i += 1; continue; }
        } else {
            if g_cg_vname_ep[root as i64] != g_cg_fn_ep || cg_is_refd_local(root) {
                i += 1;
                continue;
            }
        }
        var ok = cg_str_add("1");
        let x = cg_divisor_value(dv.divisor, ok);
        let v = cg_t();
        let m = cg_t();
        let more = cg_t();
        let narrow = cg_narrow_division(dv);
        let w = if narrow { "uint32_t" } else { "uint64_t" };
        let gen = if narrow { "k_divu32_gen(" } else { "k_divu_gen(" };
        cg_b_ind(); cg_b_s("uint8_t "); cg_b_str(more); cg_b_s(";\n");
        cg_b_ind(); cg_b_s(w); cg_b_c(' '); cg_b_str(v); cg_b_s(" = ("); cg_b_s(w); cg_b_s(")("); cg_b_str(x); cg_b_s(");\n");
        let is_one = cg_str_eq_s(ok, "1");
        cg_b_ind(); cg_b_s(w); cg_b_c(' '); cg_b_str(m); cg_b_s(" = ");
        if is_one {
            cg_b_s(gen); cg_b_str(v); cg_b_s(", &"); cg_b_str(more); cg_b_s(");\n");
        } else {
            cg_b_c('('); cg_b_str(ok); cg_b_s(") ? "); cg_b_s(gen); cg_b_str(v); cg_b_s(", &");
            cg_b_str(more); cg_b_s(") : ("); cg_b_str(more); cg_b_s(" = K_DIVU_NONE, 0);\n");
        }
        let val_idx = g_cg_divmagic_vals.len as u32;
        g_cg_divmagic_vals.push(CgDivMagic {
            val:      v,
            magic:    m,
            more:     more,
            narrow:   narrow,
            zeronone: narrow && is_one,
        });
        let _ = cg_smap_put(g_cg_divmagic_tbl, g_cg_divmagic_cnt, key, val_idx);
        g_cg_div_added.push(key);
        i += 1;
    }
    g_cg_hoist_divs.pop_n(dend - dbase);
    return added_mark;
}

// ---- Loops & Blocked Loops -------------------------------------------------

fn cg_enter_dst(si: i64, d: CgDst) {
    g_cg_cscopes[si].dst = d;
    if d.k != DK_STACK { return; }
    g_cg_cscopes[si].open0 = cg_openat_count(d.s) as i32;
    g_cg_cscopes[si].topat = g_cg_body.len;
    g_cg_cscopes[si].topind = g_cg_ind;
}

fn cg_declare_top0(at: i64, indent: i32, name: CgStr, stk: CgStr) {
    let top = cg_top(stk);
    let mark = cg_nest_mark();
    var k: i32 = 0;
    while k < indent { cg_nest_s("    "); k += 1; }
    cg_nest_s("uint8_t *");
    cg_nest_str(name);
    cg_nest_s(" = ");
    cg_nest_str(top);
    cg_nest_s(";\n");
    let ins_len = g_cg_nest.len - mark;
    let old_len = g_cg_body.len;
    var j: i64 = 0;
    while j < ins_len { g_cg_body.push(0); j += 1; }
    var p = old_len - 1;
    while p >= at {
        g_cg_body[p + ins_len] = g_cg_body[p];
        p -= 1;
    }
    j = 0;
    while j < ins_len {
        g_cg_body[at + j] = g_cg_nest[mark + j];
        j += 1;
    }
    cg_nest_pop(mark);
    var si: i64 = 0;
    while si < g_cg_cscopes.len {
        if g_cg_cscopes[si].topat > at { g_cg_cscopes[si].topat += ins_len; }
        si += 1;
    }
    if g_cg_lastlinepos >= at { g_cg_lastlinepos += ins_len; }
}

fn cg_scope_top0(si: i64) -> CgStr {
    if g_cg_cscopes[si].top0.len == 0 {
        let nm = cg_t();
        g_cg_cscopes[si].top0 = nm;
        cg_declare_top0(g_cg_cscopes[si].topat, g_cg_cscopes[si].topind, nm, g_cg_cscopes[si].dst.s);
    }
    return g_cg_cscopes[si].top0;
}

fn cg_dst_top0(i: i64) -> CgStr {
    while g_cg_dsttop0.len <= i { g_cg_dsttop0.push(CgStr {}); }
    if g_cg_dsttop0[i].len == 0 {
        let nm = cg_t();
        g_cg_dsttop0[i] = nm;
        cg_declare_top0(0, 1, nm, cg_cat_si("k_dst", i));
    }
    return g_cg_dsttop0[i];
}

recursive fn cg_open_loop(bodyb: u32, cond: u32, b1: u32, b2: u32, d: CgDst) -> CgOpenedLoop {
    let div_mark = if !g_cg_tf_active { cg_hoist_divisors(bodyb, cond, b1, b2) } else { g_cg_div_added.len };
    cg_push_sc(CG_SC_LOOP);
    let si = (g_cg_cscopes.len - 1) as i32;
    g_cg_cscopes[si as i64].brklbl = cg_lbl();
    g_cg_cscopes[si as i64].cntlbl = cg_lbl();
    cg_enter_dst(si, d);
    let loopid = cg_mark_loop_begin();
    return CgOpenedLoop { si: si, loopid: loopid, div_mark: div_mark };
}

recursive fn cg_close_loop(lp: CgOpenedLoop) {
    let usedbrk = g_cg_cscopes[lp.si as i64].usedbrk;
    let brklbl = g_cg_cscopes[lp.si as i64].brklbl;
    cg_clear_top_scope_cleanups();
    cg_pop_sc();
    if usedbrk {
        cg_b_ind();
        cg_b_str(brklbl);
        cg_b_s(":;\n");
    }
    cg_mark_loop_end(lp.loopid);
    while g_cg_div_added.len > lp.div_mark {
        let key = g_cg_div_added.pop();
        let _ = cg_smap_put(g_cg_divmagic_tbl, g_cg_divmagic_cnt, key, NO_ID);
    }
    g_cg_termjump = false;
}

recursive fn cg_gen_body_copy(bodyb: u32, si: i64, first: u32 = 0, profile: CgScanProfile = CgScanProfile {}) {
    let bn = g_ast_nodes[bodyb as i64];
    var i = first;
    while i < bn.b {
        let id = g_ast_node_ids[(bn.a + i) as i64];
        if id == profile.site { cg_decimal_step(id, profile); }
        else { cg_gen_stmt(id); }
        i += 1;
    }
    if bn.c != NO_ID { cg_gen_stmt(bn.c); }
    cg_emit_restores(si, false, false);
    if g_cg_cscopes[si].usedcnt {
        cg_b_ind();
        cg_b_str(g_cg_cscopes[si].cntlbl);
        cg_b_s(":;\n");
    }
}

fn cg_begin_loop_header(bodyb: u32, forhead: CgStr) {
    let _ = bodyb;
    if forhead.len == 0 { cg_l1("for (;;) {"); }
    else { cg_l1_str(forhead); }
    g_cg_ind += 1;
}

recursive fn cg_finish_loop_body(lp: CgOpenedLoop, bodyb: u32, cond: u32, first: u32 = 0, profile: CgScanProfile = CgScanProfile {}) {
    g_cg_cscopes[lp.si as i64].straight = cg_straight_code(bodyb) && (cond == NO_ID || cg_straight_code(cond));
    cg_gen_body_copy(bodyb, lp.si, first, profile);
    g_cg_ind -= 1;
    cg_l1("}");
    cg_close_loop(lp);
}

recursive fn cg_gen_break_path(val: u32) {
    var si: i64 = -1;
    var i = g_cg_cscopes.len - 1;
    while i >= 0 {
        let k = g_cg_cscopes[i].kind;
        if k == CG_SC_LOOP || k == CG_SC_BLOCK { si = i; break; }
        if k == CG_SC_FN { break; }
        i -= 1;
    }
    if si < 0 { return; }
    if val != NO_ID { cg_gen_exit_value(val, si as i32); }
    cg_emit_exit_restores(si as i32, false, false);
    g_cg_cscopes[si].usedbrk = true;
    cg_b_ind();
    cg_b_s("goto ");
    cg_b_str(g_cg_cscopes[si].brklbl);
    cg_b_s(";\n");
    g_cg_termjump = true;
}

fn cg_dup_local(vid: u32) -> bool {
    if vid == NO_ID { return true; }
    let vd = g_tc_vars[vid as i64];
    return vd.type_id != NO_ID && cg_is_fix(vd.type_id) && !cg_is_large_fixed(vd.type_id) &&
           (vd.flags & VF_CAPTURED) == 0 && vd.ru_mode == RU_NONE &&
           g_cg_nrvo[vid as i64].ep != g_cg_fn_ep;
}

recursive fn cg_dupable(nid: u32) -> bool {
    if nid == NO_ID { return true; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_FUNVAL || k == NK_FNDECL { return false; }
    let path = k == NK_IDENT || k == NK_DOT || k == NK_INDEX;
    let t = tc_get_node_ty(nid);
    if !path && t != NO_ID && g_ast_types[t as i64].kind != TY_VOID &&
       (g_ast_types[t as i64].kind == TY_FN || !cg_is_fix(t) || cg_is_large_fixed(t)) {
        return false;
    }
    if k == NK_VARDECL {
        if (n.flags & NF_FLAG6) != 0 { return true; }
        let cnt = bce_vardecl_def_count(nid);
        var i: u32 = 0;
        while i < cnt {
            if !cg_dup_local(bce_vardecl_def_at(nid, i)) { return false; }
            i += 1;
        }
    } else if k == NK_FORLOOP {
        if !cg_dup_local(g_tc_nsym[nid as i64]) { return false; }
        if n.b < g_tc_for_idx.len && !cg_dup_local(g_tc_for_idx[n.b as i64]) { return false; }
    } else if k == NK_MATCHEXPR {
        var ai: u32 = 0;
        while ai < n.c {
            let idx = (n.b + ai) as i64;
            if idx < g_tc_arm_binder.len && !cg_dup_local(g_tc_arm_binder[idx]) { return false; }
            ai += 1;
        }
    } else if k == NK_CALL && bce_has_cinfo(nid) {
        let ci = g_tc_calls[g_tc_naux[nid as i64] as i64];
        var i: u32 = 0;
        while i < ci.fv_params_len {
            if !cg_dup_local(g_tc_var_ids[(ci.fv_params_off + i) as i64]) { return false; }
            i += 1;
        }
    }
    let cb = g_cg_b_u32.len;
    cg_push_run_children(nid, g_cg_b_u32);
    let ce = g_cg_b_u32.len;
    var ok = true;
    var i = cb;
    while i < ce {
        if !cg_dupable(g_cg_b_u32[i]) { ok = false; break; }
        i += 1;
    }
    g_cg_b_u32.pop_n(ce - cb);
    return ok;
}

// Consume a decimal prefix before a scalar scan. Match the inlined
// predicate by its body, never by its spelling or the caller's name.
fn cg_decimal_test(id: u32) -> u32 {
    let ib = g_ast_nodes[id as i64];
    if ib.kind != NK_INLINEBLOCK || ib.c == NO_ID { return NO_ID; }
    let predicate = g_ast_nodes[ib.c as i64];
    if predicate.kind != NK_BLOCK || predicate.b != 1 || predicate.c == NO_ID { return NO_ID; }
    let bind = g_ast_node_ids[predicate.a as i64];
    let decl = g_ast_nodes[bind as i64];
    if decl.kind != NK_VARDECL { return NO_ID; }
    let vd = g_ast_vardecls[decl.b as i64];
    let arg = g_tc_nsym[bind as i64];
    if vd.inits_len != 1 || vd.names_len != 1 || arg == NO_ID || !cg_is_u8(g_tc_vars[arg as i64].type_id) { return NO_ID; }
    let both = g_ast_nodes[predicate.c as i64];
    if both.kind != NK_BINARY || both.op != TK_ANDAND { return NO_ID; }
    let lo = g_ast_nodes[both.a as i64];
    let hi = g_ast_nodes[both.b as i64];
    if lo.kind != NK_BINARY || lo.op != TK_GTEQ || !opt_ls_is_var_ref(lo.a, arg) ||
       hi.kind != NK_BINARY || hi.op != TK_LTEQ || !opt_ls_is_var_ref(hi.a, arg) ||
       !opt_ls_is_int_const(lo.b, 48) || !opt_ls_is_int_const(hi.b, 57) { return NO_ID; }
    return g_ast_node_ids[vd.inits_off as i64];
}

recursive fn cg_decimal_prefix(cond: u32, body: u32, emit: bool) -> bool {
    if cond == NO_ID || g_cg_opts.noelide || g_cg_opts.checked_data_stacks || g_cg_tf_active { return false; }
    let test = g_ast_nodes[cond as i64];
    if test.kind != NK_BINARY || test.op != TK_ANDAND { return false; }
    let bound = g_ast_nodes[test.a as i64];
    if bound.kind != NK_BINARY || bound.op != TK_LT || !cg_private_i64(bound.a) { return false; }
    let index = cg_decimal_test(test.b);
    if index == NO_ID { return false; }
    let at = g_ast_nodes[index as i64];
    if at.kind != NK_INDEX || !cg_same_path(at.b, bound.a) || g_ast_nodes[at.a as i64].kind != NK_IDENT ||
       !cg_bulk_lenof(bound.b, at.a) { return false; }
    let tid = tc_get_node_ty(at.a);
    if tid == NO_ID || g_ast_types[tid as i64].kind != TY_SLICE || !cg_is_u8(g_ast_types[tid as i64].sub) { return false; }
    let bn = g_ast_nodes[body as i64];
    if bn.kind != NK_BLOCK || bn.c != NO_ID || (bn.b != 2 && bn.b != 3) { return false; }
    let add = g_ast_nodes[g_ast_node_ids[(bn.a + bn.b - 2) as i64] as i64];
    let step = g_ast_nodes[g_ast_node_ids[(bn.a + bn.b - 1) as i64] as i64];
    if step.kind != NK_INCDEC || step.op != TK_INC || !cg_same_path(step.a, bound.a) ||
       add.kind != NK_ASSIGN || add.op != TK_ASSIGN || !cg_private_i64(add.a) ||
       cg_same_path(add.a, bound.a) { return false; }
    let sum = g_ast_nodes[add.b as i64];
    if sum.kind != NK_BINARY || sum.op != TK_PLUS { return false; }
    let scale = g_ast_nodes[sum.a as i64];
    let digit = g_ast_nodes[sum.b as i64];
    if scale.kind != NK_BINARY || scale.op != TK_MUL || !cg_same_path(scale.a, add.a) ||
       !opt_ls_is_int_const(scale.b, 10) || digit.kind != NK_BINARY || digit.op != TK_MINUS ||
       !opt_ls_is_int_const(digit.b, 48) { return false; }
    let sub = g_ast_nodes[digit.a as i64];
    if sub.kind != NK_INDEX || !cg_same_path(sub.a, at.a) || !cg_same_path(sub.b, bound.a) { return false; }

    // Optional early exit at a fixed width. Only peel from the start,
    // where none of the first four iterations can reach that exit.
    var start = NO_ID;
    if bn.b == 3 {
        let early = g_ast_nodes[g_ast_node_ids[bn.a as i64] as i64];
        if early.kind != NK_IFEXPR || early.c != NO_ID { return false; }
        let eq = g_ast_nodes[early.a as i64];
        if eq.kind != NK_BINARY || eq.op != TK_EQ { return false; }
        let limit = g_ast_nodes[eq.b as i64];
        if limit.kind != NK_INTLIT || (limit.flags & NF_FLAG0) != 0 || g_ast_i64s[limit.a as i64] < 4 { return false; }
        let diff = g_ast_nodes[eq.a as i64];
        if diff.kind != NK_BINARY || diff.op != TK_MINUS || !cg_same_path(diff.a, bound.a) ||
           !cg_private_i64(diff.b) || cg_same_path(diff.b, add.a) || cg_same_path(diff.b, bound.a) { return false; }
        start = diff.b;
    }

    if !emit { return true; }
    // Only a plain slice can be read ahead without evaluating an
    // additional expression or invoking a user-defined accessor.
    let view = cg_array_view(cg_gen_loc(at.a));
    let pos = cg_gen_loc(bound.a).s;
    let acc = cg_gen_loc(add.a).s;
    cg_b_ind(); cg_b_s("if (!K_DEBUG && "); cg_b_str(pos); cg_b_s(" >= 0 && ");
    cg_b_str(view.len); cg_b_s(" - "); cg_b_str(pos); cg_b_s(" >= 4");
    if start != NO_ID { cg_b_s(" && "); cg_b_str(pos); cg_b_s(" == "); cg_b_str(cg_gen_loc(start).s); }
    cg_b_s(") {\n");
    g_cg_ind += 1;
    var ds: CgStr[4] = [CgStr {}; 4];
    for i in 4 {
        ds[i] = cg_t();
        cg_b_ind(); cg_b_s("uint8_t "); cg_b_str(ds[i]); cg_b_s(" = (uint8_t)(");
        cg_b_str(view.elems); cg_b_s("["); cg_b_str(pos); cg_b_s(" + "); cg_b_i64(i); cg_b_s("] - 48);\n");
    }
    cg_b_ind(); cg_b_s("if ("); cg_b_str(ds[0]); cg_b_s(" <= 9 && "); cg_b_str(ds[1]);
    cg_b_s(" <= 9 && "); cg_b_str(ds[2]); cg_b_s(" <= 9) {\n");
    g_cg_ind += 1;
    let prefix = cg_t();
    cg_b_ind(); cg_b_s("uint64_t "); cg_b_str(prefix); cg_b_s(" = (uint64_t)");
    cg_b_str(acc); cg_b_s(" * 1000 + "); cg_b_str(ds[0]); cg_b_s(" * 100 + ");
    cg_b_str(ds[1]); cg_b_s(" * 10 + "); cg_b_str(ds[2]); cg_b_s(";\n");
    cg_b_ind(); cg_b_str(acc); cg_b_s(" = (int64_t)("); cg_b_str(ds[3]); cg_b_s(" <= 9 ? ");
    cg_b_str(prefix); cg_b_s(" * 10 + "); cg_b_str(ds[3]); cg_b_s(" : "); cg_b_str(prefix); cg_b_s(");\n");
    cg_b_ind(); cg_b_str(pos); cg_b_s(" += "); cg_b_str(ds[3]); cg_b_s(" <= 9 ? 4 : 3;\n");
    g_cg_ind -= 1;
    cg_l1("}");
    g_cg_ind -= 1;
    cg_l1("}");
    return true;
}

// Return the one direct child scan eligible for loop versioning.
// Refuse nested versions, expensive bodies and values we cannot duplicate.
recursive fn cg_decimal_site(cond: u32, body: u32) -> u32 {
    if !g_opt_aggressive || g_cg_tf_active || g_cg_opts.noelide ||
       g_cg_opts.checked_data_stacks || cond == NO_ID { return NO_ID; }
    let outer = g_ast_nodes[cond as i64];
    if outer.kind != NK_BINARY || outer.op != TK_LT { return NO_ID; }
    let bn = g_ast_nodes[body as i64];
    if bn.kind != NK_BLOCK || bn.b > 32 { return NO_ID; }
    var site = NO_ID;
    var i: u32 = 0;
    while i < bn.b {
        let id = g_ast_node_ids[(bn.a + i) as i64];
        let child = g_ast_nodes[id as i64];
        if child.kind == NK_WHILE {
            if site != NO_ID || !cg_decimal_prefix(child.a, child.b, false) { return NO_ID; }
            let bound = g_ast_nodes[g_ast_nodes[child.a as i64].a as i64];
            if !cg_same_path(outer.a, bound.a) || !cg_bulk_lenof(outer.b, g_ast_nodes[bound.b as i64].a) { return NO_ID; }
            site = id;
        }
        i += 1;
    }
    if site == NO_ID || opt_count_nodes(body) > 256 || !cg_dupable(body) { return NO_ID; }

    // Declarations may be hoisted to function scope. Only duplicate scalar
    // bindings, and allocate fresh names in each copy. Outer locals retain
    // their existing names and values across the dispatch.
    var todo: u32[>..<] = [];
    todo.push(body);
    while todo.len > 0 {
        let id = todo.pop();
        if id == NO_ID { continue; }
        let k = g_ast_nodes[id as i64].kind;
        if (k == NK_WHILE && id != site) || k == NK_FORLOOP || k == NK_LOOPEXPR ||
           k == NK_MATCHEXPR || k == NK_DEFER || k == NK_CALL || k == NK_CONSTFOR { return NO_ID; }
        if k == NK_VARDECL {
            let count = bce_vardecl_def_count(id);
            var j: u32 = 0;
            while j < count {
                let vid = bce_vardecl_def_at(id, j);
                if vid == NO_ID { return NO_ID; }
                let vd = g_tc_vars[vid as i64];
                let kind = g_ast_types[vd.type_id as i64].kind;
                if (kind != TY_INT && kind != TY_BOOL) || vd.comp_owner != NO_ID { return NO_ID; }
                g_cg_b_u32.push(vid);
                j += 1;
            }
        }
        cg_push_run_children(id, todo);
    }
    return site;
}

struct CgScanProfile {
    site:    u32   = NO_ID,
    samples: CgStr = CgStr {},
    three:   CgStr = CgStr {},
    four:    CgStr = CgStr {},
    batch:   bool  = false,
}

recursive fn cg_decimal_step(id: u32, profile: CgScanProfile) {
    let child = g_ast_nodes[id as i64];
    if profile.batch {
        let _ = cg_decimal_prefix(child.a, child.b, true);
        cg_gen_stmt(id);
        return;
    }
    let bound = g_ast_nodes[g_ast_nodes[child.a as i64].a as i64];
    let pos = cg_gen_loc(bound.a).s;
    let before = cg_t();
    cg_b_ind(); cg_b_s("uint64_t "); cg_b_str(before); cg_b_s(" = (uint64_t)"); cg_b_str(pos); cg_b_s(";\n");
    cg_gen_stmt(id);
    cg_b_ind(); cg_b_str(profile.three); cg_b_s(" += (uint64_t)"); cg_b_str(pos);
    cg_b_s(" - "); cg_b_str(before); cg_b_s(" == 3;\n");
    cg_b_ind(); cg_b_str(profile.four); cg_b_s(" += (uint64_t)"); cg_b_str(pos);
    cg_b_s(" - "); cg_b_str(before); cg_b_s(" == 4;\n");
}

recursive fn cg_emit_while_loop(cond: u32, body: u32, profile: CgScanProfile) {
    let lp = cg_open_loop(body, cond, NO_ID, NO_ID, CgDst {});
    cg_begin_loop_header(body, CgStr {});
    if profile.samples.len > 0 {
        // Count entries before testing the condition. Only entry 33 can
        // select another version, even if iteration 32 explicitly breaks.
        cg_l3("if (++", profile.samples, " == 33) break;");
    }
    let cn = g_ast_nodes[cond as i64];
    cg_emit_line(cn.fileidx, cn.line);
    cg_gen_branch(cond, false, g_cg_cscopes[lp.si as i64].brklbl, -1);
    g_cg_cscopes[lp.si as i64].usedbrk = true;
    cg_finish_loop_body(lp, body, cond, 0, profile);
}

recursive fn cg_version_decimal_loop(cond: u32, body: u32) {
    let local_base = g_cg_b_u32.len;
    defer { g_cg_b_u32.pop_n(g_cg_b_u32.len - local_base); }
    let site = cg_decimal_site(cond, body);
    let local_end = g_cg_b_u32.len;
    if site == NO_ID {
        cg_emit_while_loop(cond, body, CgScanProfile {});
        return;
    }
    let samples = cg_t();
    let three = cg_t();
    let four = cg_t();
    cg_l3("unsigned ", samples, " = 0;");
    cg_l3("unsigned ", three, " = 0;");
    cg_l3("unsigned ", four, " = 0;");
    cg_emit_while_loop(cond, body, CgScanProfile { site: site, samples: samples, three: three, four: four });
    cg_l3("if (", samples, " == 33) {");
    g_cg_ind += 1;
    cg_b_ind(); cg_b_s("if (!K_DEBUG && "); cg_b_str(three); cg_b_s(" >= 8 && ");
    cg_b_str(four); cg_b_s(" >= 8 && "); cg_b_str(three); cg_b_s(" + ");
    cg_b_str(four); cg_b_s(" >= 24) {\n");
    g_cg_ind += 1;
    for i in local_base..local_end { g_cg_vname_ep[g_cg_b_u32[i] as i64] = 0; }
    cg_emit_while_loop(cond, body, CgScanProfile { site: site, batch: true });
    g_cg_ind -= 1;
    cg_l1("} else {");
    g_cg_ind += 1;
    for i in local_base..local_end { g_cg_vname_ep[g_cg_b_u32[i] as i64] = 0; }
    cg_emit_while_loop(cond, body, CgScanProfile {});
    g_cg_ind -= 1;
    cg_l1("}");
    g_cg_ind -= 1;
    cg_l1("}");
}

// 256 * 255 fits in u16. With nonnegative terms, checked addition
// overflows in exactly the same block as the original scalar loop.
recursive fn cg_byte_sum(body: u32, v: CgArrView, elem: u32) -> bool {
    if elem == NO_ID || g_cg_opts.noelide || g_cg_opts.checked_data_stacks { return false; }
    let bn = g_ast_nodes[body as i64];
    if bn.kind != NK_BLOCK || bn.b > 1 || (bn.b == 1 && bn.c != NO_ID) { return false; }
    let st = if bn.b == 1 { g_ast_node_ids[bn.a as i64] } else { bn.c };
    if st == NO_ID { return false; }
    let an = g_ast_nodes[st as i64];
    if an.kind != NK_ASSIGN || an.op != TK_PLUSEQ || (g_tc_nflags[st as i64] & TCNF_ASSIGN_POINTEE) != 0 ||
       an.a == NO_ID || g_ast_nodes[an.a as i64].kind != NK_IDENT || !opt_ls_is_var_ref(an.b, elem) { return false; }
    let acc = g_tc_nsym[an.a as i64];
    if acc == elem || !opt_ls_private_scalar(acc) ||
       (g_tc_vars[acc as i64].flags & (VF_SLOTREF | VF_ISPARAM)) != 0 ||
       g_cg_refalias_ep[acc as i64] == g_cg_fn_ep { return false; }
    let typ = g_ast_types[g_tc_vars[acc as i64].type_id as i64];
    if typ.kind != TY_INT || (typ.storage != IS_I64 && typ.storage != IS_U64) || (typ.flags & TYF_HAS_IX) != 0 { return false; }
    let dst = cg_var_loc(acc).s;
    let pos = cg_t();
    let end = cg_t();
    let part = cg_t();
    cg_b_ind(); cg_b_s("for (int64_t "); cg_b_str(pos); cg_b_s(" = 0; ");
    cg_b_str(pos); cg_b_s(" < ("); cg_b_str(v.len); cg_b_s(");) {\n");
    g_cg_ind += 1;
    // Preserve the exact operands reported by checked arithmetic.
    cg_b_ind(); cg_b_s("int64_t "); cg_b_str(end); cg_b_s(" = K_DEBUG ? ");
    cg_b_str(pos); cg_b_s(" + 1 : ("); cg_b_str(v.len);
    cg_b_s(") - "); cg_b_str(pos); cg_b_s(" > 256 ? "); cg_b_str(pos);
    cg_b_s(" + 256 : ("); cg_b_str(v.len); cg_b_s(");\n");
    cg_b_ind(); cg_b_s("uint16_t "); cg_b_str(part); cg_b_s(" = 0;\n");
    cg_b_ind(); cg_b_s("for (; "); cg_b_str(pos); cg_b_s(" < "); cg_b_str(end);
    cg_b_s("; ++"); cg_b_str(pos); cg_b_s(") "); cg_b_str(part);
    cg_b_s(" += ((const uint8_t *)("); cg_b_str(v.elems); cg_b_s("))["); cg_b_str(pos); cg_b_s("];\n");
    if typ.storage == IS_U64 {
        cg_b_ind(); cg_b_str(dst); cg_b_s(" += "); cg_b_str(part); cg_b_s(";\n");
    } else {
        cg_b_ind(); cg_b_str(dst); cg_b_s(" = k_add_i64("); cg_b_str(dst); cg_b_s(", ");
        cg_b_str(part); cg_b_s(", "); cg_b_str(cg_loc_args(an.fileidx, an.line)); cg_b_s(");\n");
    }
    g_cg_ind -= 1;
    cg_l1("}");
    return true;
}

fn cg_block_size(for_nid: u32) -> i32 {
    let stripk = if for_nid < g_opt_stripk.len { g_opt_stripk[for_nid as i64] } else { 0 };
    let sumred = if for_nid < g_opt_sumred.len { g_opt_sumred[for_nid as i64] != 0 } else { false };
    if stripk == 0 && !sumred { return 0; }
    let n = g_ast_nodes[for_nid as i64];
    let fd = g_ast_fors[n.b as i64];
    let vdef = g_tc_nsym[for_nid as i64];
    let idxdef = if n.b < g_tc_for_idx.len { g_tc_for_idx[n.b as i64] } else { NO_ID };
    if !cg_dup_local(vdef) || !cg_dup_local(idxdef) || !cg_dupable(fd.body) { return 0; }
    return if stripk != 0 { stripk } else { CG_SUMBLOCK };
}

fn cg_at_least_left(ct: u32, hi: CgStr, ctr: CgStr, k: i32, fromzero: bool) -> CgStr {
    let sto = g_ast_types[ct as i64].storage;
    let off = cg_str_begin();
    if cg_int_bits(sto) < 64 {
        cg_str_push_s("(int64_t)");
        cg_str_push_str(hi);
        cg_str_push_s(" - (int64_t)");
        cg_str_push_str(ctr);
        cg_str_push_s(" >= ");
        cg_str_push_i64(k);
    } else if ast_int_is_unsigned(sto) {
        cg_str_push_str(ctr);
        cg_str_push_s(" < ");
        cg_str_push_str(hi);
        cg_str_push_s(" && ");
        cg_str_push_str(hi);
        cg_str_push_s(" - ");
        cg_str_push_str(ctr);
        cg_str_push_s(" >= ");
        cg_str_push_i64(k);
    } else if fromzero {
        cg_str_push_str(hi);
        cg_str_push_s(" - ");
        cg_str_push_str(ctr);
        cg_str_push_s(" >= ");
        cg_str_push_i64(k);
    } else {
        cg_str_push_str(ctr);
        cg_str_push_s(" < ");
        cg_str_push_str(hi);
        cg_str_push_s(" && (uint64_t)");
        cg_str_push_str(hi);
        cg_str_push_s(" - (uint64_t)");
        cg_str_push_str(ctr);
        cg_str_push_s(" >= ");
        cg_str_push_i64(k);
    }
    return cg_str_end(off);
}

// ---- Exits Delivering a Value ----------------------------------------------

fn cg_nrvo_bound_at(val: u32, stk: CgStr, lenlv: CgStr) -> u32 {
    if val == NO_ID || g_ast_nodes[val as i64].kind != NK_IDENT { return NO_ID; }
    let vid = g_tc_nsym[val as i64];
    if vid == NO_ID || vid >= g_cg_nrvo.len { return NO_ID; }
    let nd = g_cg_nrvo[vid as i64];
    if nd.ep != g_cg_fn_ep || !nd.inlined || !cg_str_eq(nd.stk, stk) || !cg_str_eq(nd.lenlv, lenlv) {
        return NO_ID;
    }
    return vid;
}

fn cg_exit_start(val: u32, stk: CgStr, lenlv: CgStr, open0: i32) -> CgStr {
    if (cg_openat_count(stk) as i32) <= open0 || cg_nrvo_bound_at(val, stk, lenlv) != NO_ID { return CgStr {}; }
    let start = cg_t();
    let top = cg_top(stk);
    cg_b_ind();
    cg_b_s("uint8_t *");
    cg_b_str(start);
    cg_b_s(" = ");
    cg_b_str(top);
    cg_b_s(";\n");
    return start;
}

fn cg_land_value(stk: CgStr, top0: CgStr, start: CgStr, tid: u32, lenlv: CgStr) {
    cg_b_ind();
    cg_b_s("if (");
    cg_b_str(start);
    cg_b_s(" != ");
    cg_b_str(top0);
    cg_b_s(") {\n");
    g_cg_ind += 1;
    let nv = cg_t();
    cg_b_ind();
    cg_b_s("int64_t ");
    cg_b_str(nv);
    cg_b_s(" = (int64_t)(");
    cg_b_str(cg_top(stk));
    cg_b_s(" - ");
    cg_b_str(start);
    cg_b_s(");\n");
    cg_b_ind();
    cg_b_s("k_memmove(");
    cg_b_str(top0);
    cg_b_s(", ");
    cg_b_str(start);
    cg_b_s(", (size_t)");
    cg_b_str(nv);
    cg_b_s(");\n");
    cg_b_ind();
    cg_b_str(cg_top_w(stk));
    cg_b_s(" = ");
    cg_b_str(top0);
    cg_b_s(" + ");
    cg_b_str(nv);
    cg_b_s(";\n");
    if tid != NO_ID && cg_is_frame_obj(tid) {
        let th = cg_fo_tail_hdr(tid, lenlv);
        cg_b_ind();
        cg_b_str(th);
        cg_b_s(".base = ");
        cg_b_str(top0);
        cg_b_s(" + (");
        cg_b_str(th);
        cg_b_s(".base - ");
        cg_b_str(start);
        cg_b_s(");\n");
    }
    g_cg_ind -= 1;
    cg_l1("}");
}

recursive fn cg_gen_exit_value(val: u32, si: i32) {
    let d = g_cg_cscopes[si as i64].dst;
    if d.k == DK_BRANCH {
        cg_gen_branch(val, d.when, d.s, d.exitscope);
        return;
    }
    if d.k != DK_STACK || cg_nrvo_bound_at(val, d.s, d.lenlv) == NO_ID { cg_no_self_rel_copy(val); }
    let start = if d.k == DK_STACK { cg_exit_start(val, d.s, d.lenlv, g_cg_cscopes[si as i64].open0) } else { CgStr {} };
    cg_gen_any(val, d);
    if start.len > 0 {
        let vt = if d.t != NO_ID { d.t } else { tc_get_node_ty(val) };
        cg_land_value(d.s, cg_scope_top0(si), start, vt, d.lenlv);
    }
}

// ---- Declarations, Locals & Assignment -------------------------------------

recursive fn cg_gen_ref_val_of_var(vid: u32, fileidx: i32, line: u32) -> CgStr {
    let vd = g_tc_vars[vid as i64];
    if cg_is_resz(vd.type_id) {
        let stk = cg_vstk_of(vid);
        let t = cg_t();
        cg_b_ind();
        cg_b_s("k_rref ");
        cg_b_str(t);
        cg_b_s(" = { (k_rhdr *)&");
        cg_b_str(cg_hdr_lv(vid));
        cg_b_s(", ");
        cg_b_str(stk);
        cg_b_s(" };\n");
        return t;
    }
    let lv = cg_var_loc(vid);
    if g_ast_types[lv.t as i64].kind == TY_REF {
        if g_ast_types[lv.t as i64].storage >= 0 { return cg_load_loc(lv, lv.t, fileidx, line); }
        return lv.s;
    }
    if !lv.val { return lv.s; }
    return cg_cat_ss("&", lv.s);
}

fn cg_decl_stack_local(vid: u32, forlocal: bool) -> CgDst {
    let name = cg_local_name(vid);
    let vd = g_tc_vars[vid as i64];
    let t = vd.type_id;
    let resz = cg_is_resz(t);
    if resz { cg_emit_core_types(); }
    if (vd.flags & VF_TASK_STORAGE) != 0 {
        let slot = cg_tf_find_storage(vid);
        let stk = cg_cat_s_str_s("f->stacks[", cg_str_i64(slot), "]");
        let hdr = cg_cat_si("f->local", slot);
        cg_b_ind(); cg_b_s("k_task_stack_open(&"); cg_b_str(stk); cg_b_s(");\n");
        cg_save_base(forlocal, stk, CgStr {}, vid, true);
        g_cg_vname_ep[vid as i64] = g_cg_fn_ep;
        g_cg_vname[vid as i64] = hdr;
        g_cg_vstk_ep[vid as i64] = g_cg_fn_ep;
        g_cg_vstk[vid as i64] = stk;
        let top = cg_top(stk);
        if !resz {
            cg_b_ind(); cg_b_str(hdr); cg_b_s(" = "); cg_b_str(top); cg_b_s(";\n");
            return CgDst { k: DK_STACK, s: stk, t: t };
        }
        if cg_is_frame_obj(t) {
            cg_b_ind(); cg_b_str(cg_fo_tail_hdr(t, hdr)); cg_b_s(".base = "); cg_b_str(top); cg_b_s(";\n");
            return CgDst { k: DK_STACK, s: stk, t: t, lenlv: hdr };
        }
        cg_b_ind(); cg_b_str(hdr); cg_b_s(" = (k_rhdr){ "); cg_b_str(top); cg_b_s(", 0 };\n");
        if vd.ru_mode != RU_NONE {
            let fslot = cg_tf_find_freelist(vid);
            let flstk = cg_cat_s_str_s("f->stacks[", cg_str_i64(fslot), "]");
            let fl = cg_cat_si("f->local", fslot);
            cg_b_ind(); cg_b_s("k_task_stack_open(&"); cg_b_str(flstk); cg_b_s(");\n");
            cg_save_base(forlocal, flstk, CgStr {}, vid, true);
            cg_b_ind(); cg_b_str(fl); cg_b_s(" = (k_rhdr){ "); cg_b_str(cg_top(flstk)); cg_b_s(", 0 };\n");
            g_cg_vpool_ep[vid as i64] = g_cg_fn_ep;
            g_cg_vpool_fl[vid as i64] = fl;
            g_cg_vpool_flstk[vid as i64] = flstk;
        }
        return CgDst { k: DK_STACK, s: stk, t: t, lenlv: cg_cat_sc(hdr, ".len") };
    }
    var stk = CgStr {};
    let has_nrvo = g_cg_nrvo[vid as i64].ep == g_cg_fn_ep;
    if has_nrvo {
        stk = g_cg_nrvo[vid as i64].stk;
        if resz {
            if g_cg_nrvo[vid as i64].prefix {
                let pf = cg_t();
                g_cg_nrvo[vid as i64].pref = pf;
                cg_b_ind();
                cg_b_s("uint8_t *");
                cg_b_str(pf);
                cg_b_s(" = ");
                cg_b_str(cg_top(stk));
                cg_b_s(";\n");
                cg_bump(stk, cg_str_i64(cg_prefix_bytes(g_cg_nrvo[vid as i64].ls)));
            }
            g_cg_nrvo[vid as i64].hdr = name;
        }
        if !g_cg_nrvo[vid as i64].inlined { cg_openat_enter(stk); }
    } else {
        stk = cg_alloc_stk(forlocal);
    }
    g_cg_vstk_ep[vid as i64] = g_cg_fn_ep;
    g_cg_vstk[vid as i64] = stk;
    let own = !has_nrvo;
    if !resz {
        cg_b_ind();
        cg_b_s("uint8_t *");
        cg_b_str(name);
        cg_b_s(" = ");
        cg_b_str(cg_top(stk));
        cg_b_s(";\n");
        if own { cg_save_base(forlocal, stk, name, vid, false); }
        return CgDst { k: DK_STACK, s: stk, t: t };
    }
    if cg_is_frame_obj(t) {
        cg_b_ind();
        cg_b_str(cg_ct0(t));
        cg_b_c(' ');
        cg_b_str(name);
        cg_b_s(";\n");
        if own {
            let base = cg_cat_sc(cg_fo_tail_hdr(t, name), ".base");
            cg_b_ind();
            cg_b_str(base);
            cg_b_s(" = ");
            cg_b_str(cg_top(stk));
            cg_b_s(";\n");
            cg_save_base(forlocal, stk, base, vid, false);
        }
        return CgDst { k: DK_STACK, s: stk, t: t, lenlv: name };
    }
    cg_b_ind();
    cg_b_s("k_rhdr ");
    cg_b_str(name);
    cg_b_s(" = { ");
    cg_b_str(cg_top(stk));
    cg_b_s(", 0 };\n");
    if own { cg_save_base(forlocal, stk, cg_cat_sc(name, ".base"), vid, false); }
    if vd.ru_mode != RU_NONE {
        let flstk = cg_alloc_stk(forlocal);
        let fln = cg_unique2(cg_cat_sc(name, "_fl"));
        cg_b_ind();
        cg_b_s("k_rhdr ");
        cg_b_str(fln);
        cg_b_s(" = { ");
        cg_b_str(cg_top(flstk));
        cg_b_s(", 0 };\n");
        cg_save_base(forlocal, flstk, cg_cat_sc(fln, ".base"), vid, false);
        g_cg_vpool_ep[vid as i64] = g_cg_fn_ep;
        g_cg_vpool_fl[vid as i64] = fln;
        g_cg_vpool_flstk[vid as i64] = flstk;
    }
    return CgDst { k: DK_STACK, s: stk, t: t, lenlv: cg_cat_sc(name, ".len") };
}

recursive fn cg_bind_local(vid: u32, init: u32, forlocal: bool = true) {
    cg_ensure_var_tables();
    if g_cg_refalias_ep[vid as i64] == g_cg_fn_ep {
        g_cg_aliasbound_ep[vid as i64] = g_cg_fn_ep;
        return;
    }
    if g_cg_ibfixed_ep[vid as i64] == g_cg_fn_ep {
        let nm = g_cg_ibfixed[vid as i64];
        g_cg_vname_ep[vid as i64] = g_cg_fn_ep;
        g_cg_vname[vid as i64] = nm;
        if init != NO_ID { cg_gen_any(init, cg_fresh_lv(nm, g_tc_vars[vid as i64].type_id)); }
        return;
    }
    var name = cg_local_name(vid);
    let vd = g_tc_vars[vid as i64];
    let t = vd.type_id;
    let lit_act = cg_task_lit_enter(init);
    defer { cg_task_lit_exit(lit_act); }
    if cg_is_root(t) {
        let in_n = g_ast_nodes[init as i64];
        let si = cg_si(t);
        let st = g_ast_structs[g_tc_sinsts[si as i64].st_id as i64];
        if (vd.flags & VF_TASK_PINNED) != 0 {
            name = cg_bind_pinned_task_local(vid, forlocal);
            cg_b_ind();
            cg_b_str(name);
            cg_b_s(" = (");
            cg_b_str(cg_ct0(t));
            cg_b_s("){0};\n");
        } else {
            cg_b_ind();
            cg_b_str(cg_ct0(t));
            cg_b_c(' ');
            cg_b_str(name);
            cg_b_s(" = { 0 };\n");
        }
        var ci: u32 = 0;
        while ci < vd.comps_len {
            let cv = g_tc_var_ids[(vd.comps_off + ci) as i64];
            if cv != NO_ID {
                let cinit = cg_structlit_init_for(init, st.fields_off, st.fields_len, ci);
                cg_bind_local(cv, cinit, forlocal);
                let ref_s = if g_ast_types[g_tc_vars[cv as i64].type_id as i64].kind == TY_REF {
                    cg_cat_ss("&", cg_var_loc(cv).s)
                } else {
                    cg_gen_ref_val_of_var(cv, in_n.fileidx, in_n.line)
                };
                cg_b_ind();
                cg_b_str(name);
                cg_b_c('.');
                cg_b_str(cg_sanitize_ast(g_ast_fields[(st.fields_off + ci) as i64].name));
                cg_b_s(" = ");
                cg_b_str(ref_s);
                cg_b_s(";\n");
            }
            ci += 1;
        }
        return;
    }
    if (vd.flags & VF_TASK_PINNED) != 0 {
        let slot = cg_bind_pinned_task_local(vid, forlocal);
        if init != NO_ID { cg_gen_any(init, cg_fresh_lv(slot, t)); }
        return;
    }
    if cg_is_resz(t) || cg_is_bytes_t(t) {
        let dst = cg_decl_stack_local(vid, forlocal);
        cg_set_initializing_saves(vid, true);
        cg_gen_construct(init, dst.s, dst.t, dst.lenlv);
        cg_set_initializing_saves(vid, false);
        return;
    }
    if cg_large_fixed_on_stack(t) {
        name = cg_fixed_local(t, name, CgStr {}, forlocal, vid);
        g_cg_vname_ep[vid as i64] = g_cg_fn_ep;
        g_cg_vname[vid as i64] = name;
        if init != NO_ID { cg_gen_any(init, cg_fresh_lv(name, t)); }
        return;
    }
    if init == NO_ID {
        cg_b_ind();
        cg_b_str(cg_var_ct(vid));
        cg_b_c(' ');
        cg_b_str(name);
        cg_b_s(";\n");
        return;
    }
    if cg_pref_var(vid) {
        let pv = cg_gen_pref_val(init);
        cg_b_ind();
        cg_b_s("k_pref ");
        cg_b_str(name);
        cg_b_s(" = ");
        cg_b_str(pv);
        cg_b_s(";\n");
        return;
    }
    if tc_is_rel_ref(t) {
        let in_n = g_ast_nodes[init as i64];
        cg_b_ind();
        cg_b_str(cg_ct0(t));
        cg_b_c(' ');
        cg_b_str(name);
        cg_b_s(";\n");
        cg_emit_rel_store_at(cg_cat_ss("(uint8_t *)&", name), t, cg_gen_x(init),
                             in_n.fileidx, in_n.line, true, cg_rel_value(init));
        return;
    }
    let ik = g_ast_nodes[init as i64].kind;
    if cg_is_ctl(init) || ik == NK_CALL ||
       (ik == NK_SLICEEXPR && g_ast_types[t as i64].kind == TY_SLICE) ||
       ((ik == NK_STRUCTLIT || ik == NK_ARRAYLIT) && cg_has_rel_ref(t)) {
        cg_b_ind();
        cg_b_str(cg_ct0(t));
        cg_b_c(' ');
        cg_b_str(name);
        cg_b_s(";\n");
        cg_gen_any(init, cg_fresh_lv(name, t));
        return;
    }
    if cg_is_static_limited(t) {
        cg_b_ind();
        cg_b_str(cg_ct0(t));
        cg_b_c(' ');
        cg_b_str(name);
        cg_b_s(";\n");
        if cg_gen_into_limited(init, t, name, false) { return; }
        let x = cg_gen_xd(init, t);
        cg_b_ind();
        cg_b_str(name);
        cg_b_s(" = ");
        cg_b_str(x);
        cg_b_s(";\n");
        return;
    }
    let ct = cg_ct0(t);
    let x = cg_gen_xd(init, t);
    cg_b_ind();
    cg_b_str(ct);
    cg_b_c(' ');
    cg_b_str(name);
    cg_b_s(" = ");
    cg_b_str(x);
    cg_b_s(";\n");
}

recursive fn cg_gen_pref_val(nid: u32) -> CgStr {
    let n = g_ast_nodes[nid as i64];
    if cg_is_ctl(nid) {
        let t = cg_t();
        cg_b_ind();
        cg_b_s("k_pref ");
        cg_b_str(t);
        cg_b_s(";\n");
        cg_gen_any(nid, CgDst { k: DK_LVALUE, s: t, t: tc_get_node_ty(nid), pool: true });
        return t;
    }
    let is_addr = (n.kind == NK_UNARY && n.op == TK_BITAND);
    let is_autoref = (g_tc_nflags[nid as i64] & TCNF_AUTOREF) != 0;
    if is_addr || is_autoref {
        let child = if is_addr { n.a } else { nid };
        let cn = g_ast_nodes[child as i64];
        if cn.kind == NK_IDENT {
            let vid = g_tc_nsym[child as i64];
            if vid != NO_ID && g_tc_vars[vid as i64].ru_mode != RU_NONE {
                let has_vp = g_cg_vpool_ep[vid as i64] == g_cg_fn_ep;
                let has_gp = g_cg_gpool_fl[vid as i64].len > 0;
                if !has_vp && !has_gp { return cg_vname(vid); }
                let fl = if has_vp { g_cg_vpool_fl[vid as i64] } else { g_cg_gpool_fl[vid as i64] };
                let flstk = if has_vp { g_cg_vpool_flstk[vid as i64] } else { g_cg_gpool_flstk[vid as i64] };
                let t = cg_t();
                cg_b_ind();
                cg_b_s("k_pref ");
                cg_b_str(t);
                cg_b_s(" = { &");
                cg_b_str(cg_hdr_lv(vid));
                cg_b_s(", ");
                cg_b_str(cg_vstk_of(vid));
                cg_b_s(", &");
                cg_b_str(fl);
                cg_b_s(", ");
                cg_b_str(flstk);
                cg_b_s(" };\n");
                return t;
            }
        }
        let lv = cg_gen_loc(child);
        if g_ast_types[lv.t as i64].kind != TY_REF || !lv.ispref {
            cg_fail(n.fileidx, n.line, "cannot form a reusable pool reference here");
            return CgStr {};
        }
        return lv.s;
    }
    if n.kind == NK_IDENT {
        let vid = g_tc_nsym[nid as i64];
        if vid != NO_ID && cg_pref_var(vid) {
            if g_cg_fvptr_ep[vid as i64] == g_cg_fn_ep { return cg_deref_expr(cg_vname(vid)); }
            return cg_vname(vid);
        }
    }
    cg_fail(n.fileidx, n.line, "cannot form a reusable pool reference from this expression");
    return CgStr {};
}

recursive fn cg_gen_rel_assign(lv: CgLoc, lval: u32, rhs: u32, fileidx: i32, line: u32) {
    let rv = cg_gen_x(rhs);
    var f = cg_rel_value(rhs);
    let ln = g_ast_nodes[lval as i64];
    if ln.kind == NK_DOT && g_tc_nbi[lval as i64] == B_NONE && (g_tc_nflags[lval as i64] & TCNF_VARIANT_CONST) == 0 {
        var ht = tc_get_node_ty(ln.a);
        if ht != NO_ID && g_ast_types[ht as i64].kind == TY_REF { ht = g_ast_types[ht as i64].sub; }
        if ht != NO_ID && g_ast_types[ht as i64].kind == TY_STRUCT && cg_is_fix(ht) {
            let lo = cg_struct_layout(cg_si(ht));
            f.apart = cg_rel_slot_apart(lv.t, ht, g_cg_lo_offs[(lo.offs_off + g_tc_naux[lval as i64]) as i64]);
        }
    }
    cg_emit_rel_store_at(cg_bytes_addr_of(lv), lv.t, rv, fileidx, line, true, f);
}

recursive fn cg_gen_rebind(a_nid: u32, lv: CgLoc) {
    let an = g_ast_nodes[a_nid as i64];
    if tc_is_rel_ref(lv.t) {
        cg_gen_rel_assign(lv, an.a, an.b, an.fileidx, an.line);
        return;
    }
    let guarded = cg_task_holder_write(lv.t);
    if g_ast_nodes[an.b as i64].kind == NK_NULLLIT {
        if guarded { cg_check_task_holder_write_loc(lv, an.fileidx, an.line); }
        if cg_is_resz(g_ast_types[lv.t as i64].sub) {
            cg_b_ind();
            cg_b_s("K_MEMZERO(&");
            cg_b_str(lv.s);
            cg_b_s(", sizeof(");
            cg_b_str(lv.s);
            cg_b_s("));\n");
        } else {
            cg_b_ind();
            cg_b_str(lv.s);
            cg_b_s(" = NULL;\n");
        }
        return;
    }
    let value = if lv.ispref { cg_gen_pref_val(an.b) } else { cg_gen_x(an.b) };
    if guarded { cg_check_task_holder_write_loc(lv, an.fileidx, an.line); }
    cg_b_ind();
    cg_b_str(lv.s);
    cg_b_s(" = ");
    cg_b_str(value);
    cg_b_s(";\n");
}

// ---- Returns: Normal, Forwarding, NRVO, Epilogue & Long-Distance -----------

fn cg_emit_prefix_patch(pref: CgStr, ls: i8, stk: CgStr, count: CgStr, elems: CgStr) {
    if ls != IS_VARINT {
        cg_emit_len_check(ls, count);
        let ict = cg_int_ct(ls, true);
        cg_b_ind();
        cg_b_s("*(");
        cg_b_s(ict);
        cg_b_s(" *)");
        cg_b_str(pref);
        cg_b_s(" = (");
        cg_b_s(ict);
        cg_b_s(")(");
        cg_b_str(count);
        cg_b_s(");\n");
        return;
    }
    cg_b_ind();
    cg_b_s("if ((");
    cg_b_str(count);
    cg_b_s(") < 128) {\n");
    g_cg_ind += 1;
    cg_b_ind();
    cg_b_c('*');
    cg_b_str(pref);
    cg_b_s(" = (uint8_t)(");
    cg_b_str(count);
    cg_b_s(");\n");
    g_cg_ind -= 1;
    cg_l1("} else {");
    g_cg_ind += 1;
    let tmp = cg_t();
    let ms = cg_t();
    cg_b_ind(); cg_b_s("uint8_t "); cg_b_str(tmp); cg_b_s("[10];\n");
    cg_b_ind(); cg_b_s("int64_t "); cg_b_str(ms); cg_b_s(" = k_uleb_write("); cg_b_str(tmp);
    cg_b_s(", (uint64_t)("); cg_b_str(count); cg_b_s("));\n");
    cg_room(stk, cg_cat_sc(ms, " - 1"));
    cg_b_ind();
    cg_b_s("k_memmove((");
    cg_b_str(elems);
    cg_b_s(") + ");
    cg_b_str(ms);
    cg_b_s(" - 1, ");
    cg_b_str(elems);
    cg_b_s(", (size_t)(");
    cg_b_str(cg_top(stk));
    cg_b_s(" - (");
    cg_b_str(elems);
    cg_b_s(")));\n");
    cg_b_ind();
    cg_b_s("K_MEMCPY(");
    cg_b_str(pref);
    cg_b_s(", ");
    cg_b_str(tmp);
    cg_b_s(", (size_t)");
    cg_b_str(ms);
    cg_b_s(");\n");
    cg_b_ind();
    cg_b_str(cg_top_w(stk));
    cg_b_s(" += ");
    cg_b_str(ms);
    cg_b_s(" - 1;\n");
    g_cg_ind -= 1;
    cg_l1("}");
}

fn cg_emit_nrvo_finish(nd: CgNrvoDest) {
    if nd.hdr.len == 0 { return; }
    if nd.fo {
        cg_b_ind(); cg_b_str(nd.lenlv); cg_b_s(" = "); cg_b_str(nd.hdr); cg_b_s(";\n");
        return;
    }
    if !nd.prefix {
        cg_b_ind(); cg_b_str(nd.lenlv); cg_b_s(" = "); cg_b_str(nd.hdr); cg_b_s(".len;\n");
        return;
    }
    cg_emit_prefix_patch(nd.pref, nd.ls, nd.stk, cg_cat_sc(nd.hdr, ".len"), cg_cat_sc(nd.hdr, ".base"));
}

recursive fn cg_epilogue(retv: CgStr, suspending: bool = false, flush: bool = true, on_error: bool = false) {
    cg_emit_exit_restores(0, suspending, on_error);
    if flush { cg_mark_flush_all(); }
    var i: i64 = 0;
    while i < g_cg_fdstsaves.len {
        cg_l3("", g_cg_fdstsaves[i], ";");
        i += 1;
    }
    if retv.len == 0 {
        cg_l1("return;");
    } else {
        cg_b_ind();
        cg_b_s("return ");
        cg_b_str(retv);
        cg_b_s(";\n");
    }
    g_cg_termjump = true;
}

recursive fn cg_propagate_return(rfval: CgStr) {
    cg_emit_exit_restores(0, false, true);
    cg_mark_flush_all();
    var i: i64 = 0;
    while i < g_cg_fdstsaves.len {
        cg_l3("", g_cg_fdstsaves[i], ";");
        i += 1;
    }
    if rfval.len > 0 {
        cg_b_ind();
        cg_b_s("k_rf = ");
        cg_b_str(rfval);
        cg_b_s(";\n");
    }
    let cret = g_cg_sinfo[g_cg_curspec as i64].cret;
    if cret >= 0 {
        let d = cg_t();
        let rt = g_tc_type_ids[(g_tc_specs[g_cg_curspec as i64].rets_off + (cret as u32)) as i64];
        cg_b_ind();
        cg_b_str(cg_ct0(rt));
        cg_b_c(' ');
        cg_b_str(d);
        cg_b_s(" = {0};\n");
        cg_b_ind();
        cg_b_s("return ");
        cg_b_str(d);
        cg_b_s(";\n");
    } else {
        cg_l1("return;");
    }
    g_cg_termjump = true;
}

// Forward a multi-value call's results into `chans[0..rets_len]` and push fixed
// result expressions into `out_vals`.
recursive fn cg_gen_forward(call_nid: u32, rets_off: u32, rets_len: u32,
                            chans_base: i64, out_vals: CgStr[>..<]&) {
    let cn = g_ast_nodes[call_nid as i64];
    let dst_base = g_cg_b_dst.len;
    let arr_base = g_cg_b_loc.len;
    let open_base = g_cg_b_str3.len;
    var i: u32 = 0;
    while i < rets_len {
        let rt = g_tc_type_ids[(rets_off + i) as i64];
        let ct = cg_call_ret_type(call_nid, i);
        let ch = g_cg_b_dst[chans_base + i];
        if cg_teq(ct, rt) {
            var d = ch;
            if d.k == DK_DISCARD {
                let tv = cg_fixed_local(rt, cg_t(), CgStr {}, false, NO_ID);
                d = CgDst { k: DK_LVALUE, s: tv };
            }
            g_cg_b_dst.push(d);
            g_cg_b_loc.push(CgLoc {});
        } else if ct != NO_ID && g_ast_types[ct as i64].kind == TY_VARIANT && cg_is_bytes_t(ct) {
            cg_openat_enter(ch.s);
            g_cg_b_str3.push(ch.s);
            g_cg_b_dst.push(cg_variant_behind_tag(ct, rt, ch));
            g_cg_b_loc.push(CgLoc {});
        } else if cg_is_resz(ct) {
            let h, stk = cg_rz_temp(ct);
            g_cg_b_loc.push(cg_rz_temp_loc(ct, h, stk));
            g_cg_b_dst.push(CgDst { k: DK_STACK, s: stk, t: ct, lenlv: cg_rz_len_lv(ct, h) });
        } else if cg_is_bytes_t(ct) {
            let base, stk = cg_bytes_temp();
            g_cg_b_loc.push(CgLoc { s: base, t: ct, stk: stk });
            g_cg_b_dst.push(CgDst { k: DK_STACK, s: stk, t: ct });
        } else {
            let tv = cg_fixed_local(ct, cg_t(), CgStr {}, false, NO_ID);
            g_cg_b_loc.push(CgLoc { s: tv, t: ct, val: true });
            g_cg_b_dst.push(CgDst { k: DK_LVALUE, s: tv, t: ct });
        }
        i += 1;
    }

    let rb = g_cg_b_str.len;
    let d0 = g_cg_b_dst[dst_base];
    cg_emit_call_ex(call_nid, d0, dst_base, rets_len, g_cg_b_str);
    let rcnt = g_cg_b_str.len - rb;
    while g_cg_b_str3.len > open_base {
        cg_openat_exit(g_cg_b_str3.pop());
    }

    i = 0;
    while i < rets_len {
        let rt = g_tc_type_ids[(rets_off + i) as i64];
        let r = if i < rcnt { g_cg_b_str[rb + i] } else { CgStr {} };
        var lv = g_cg_b_loc[arr_base + i];
        if lv.t != NO_ID {
            if !cg_is_resz(lv.t) && r.len > 0 { lv.s = r; }
            if cg_is_bytes_t(rt) {
                let ch = g_cg_b_dst[chans_base + i];
                cg_construct_from_loc(lv, rt, ch.s, ch.lenlv, cn.fileidx, cn.line);
                out_vals.push(CgStr {});
            } else {
                out_vals.push(cg_load_loc(lv, rt, cn.fileidx, cn.line));
            }
        } else if !cg_is_bytes_t(rt) {
            out_vals.push(if r.len > 0 { r } else { g_cg_b_dst[dst_base + i].s });
        } else {
            out_vals.push(CgStr {});
        }
        i += 1;
    }
    g_cg_b_str.pop_n(rcnt);
    g_cg_b_loc.pop_n(rets_len as i64);
    g_cg_b_dst.pop_n(rets_len as i64);
}

fn cg_open_task_ret_dst(sp_id: u32, ri: u32) -> CgDst {
    let rt = g_tc_type_ids[(g_tc_specs[sp_id as i64].rets_off + ri) as i64];
    let res = cg_cat_ss("f->", cg_task_result_field(ri));
    if cg_is_resz(rt) {
        cg_emit_core_types();
        let stk = cg_cat_ss("f->", cg_task_result_stk_field(ri));
        cg_b_ind(); cg_b_s("if (!"); cg_b_str(stk); cg_b_s(") k_task_stack_open(&"); cg_b_str(stk); cg_b_s(");\n");
        let top = cg_top(stk);
        if cg_is_frame_obj(rt) {
            cg_b_ind(); cg_b_str(res); cg_b_s(" = ("); cg_b_str(cg_ct0(rt)); cg_b_s("){0};\n");
            cg_b_ind(); cg_b_str(cg_fo_tail_hdr(rt, res)); cg_b_s(".base = "); cg_b_str(top); cg_b_s(";\n");
            return CgDst { k: DK_STACK, s: stk, t: rt, lenlv: res };
        }
        cg_b_ind(); cg_b_str(res); cg_b_s(" = (k_rhdr){ "); cg_b_str(top); cg_b_s(", 0 };\n");
        return CgDst { k: DK_STACK, s: stk, t: rt, lenlv: cg_cat_sc(res, ".len") };
    }
    if cg_is_bytes_t(rt) {
        let stk = cg_cat_ss("f->", cg_task_result_stk_field(ri));
        cg_b_ind(); cg_b_s("if (!"); cg_b_str(stk); cg_b_s(") k_task_stack_open(&"); cg_b_str(stk); cg_b_s(");\n");
        let top = cg_top(stk);
        cg_b_ind(); cg_b_str(res); cg_b_s(" = "); cg_b_str(top); cg_b_s(";\n");
        return CgDst { k: DK_STACK, s: stk, t: rt };
    }
    return cg_fresh_lv(res, rt);
}

// A materialized variable-size value already has its final byte layout.
fn cg_copy_task_result(nid: u32, ri: u32, result_type: u32) -> bool {
    if cg_cls(result_type) != SC_VARIABLE || cg_has_fill(nid) { return false; }
    let expr = g_ast_nodes[nid as i64];
    let value = if expr.kind == NK_CALL && g_tc_nbi[nid as i64] == B_COPY {
        cg_call_first_arg(nid)
    } else {
        nid
    };
    if g_ast_nodes[value as i64].kind != NK_IDENT || cg_has_fill(value) ||
       !cg_teq(tc_get_node_ty(value), result_type) { return false; }
    let loc = cg_gen_loc(value);
    if !cg_teq(loc.t, result_type) { return false; }
    let size = cg_size_x(result_type, loc.s);
    cg_b_ind();
    cg_b_s("f->");
    cg_b_str(cg_task_result_field(ri));
    cg_b_s(" = k_task_copy_result(&f->");
    cg_b_str(cg_task_result_stk_field(ri));
    cg_b_s(", ");
    cg_b_str(loc.s);
    cg_b_s(", ");
    cg_b_str(size);
    cg_b_s(");\n");
    return true;
}

recursive fn cg_gen_normal_return(vals_off: u32, vals_len: u32, on_error: bool = false) {
    let sp_id = g_cg_curspec;
    let sp = g_tc_specs[sp_id as i64];
    if g_cg_tf_active {
        if vals_len == 1 && sp.rets_len > 1 {
            let v0 = g_ast_node_ids[vals_off as i64];
            if g_ast_nodes[v0 as i64].kind == NK_CALL && cg_call_ret_count(v0) == sp.rets_len {
                let cb = g_cg_b_dst.len;
                var i: u32 = 0;
                while i < sp.rets_len { g_cg_b_dst.push(cg_open_task_ret_dst(sp_id, i)); i += 1; }
                let fb = g_cg_b_str2.len;
                cg_gen_forward(v0, sp.rets_off, sp.rets_len, cb, g_cg_b_str2);
                i = 0;
                while i < sp.rets_len {
                    let rt = g_tc_type_ids[(sp.rets_off + i) as i64];
                    let fv = g_cg_b_str2[fb + i];
                    let ch = g_cg_b_dst[cb + i];
                    if !cg_is_bytes_t(rt) && !cg_str_eq(fv, ch.s) {
                        cg_b_ind(); cg_b_str(ch.s); cg_b_s(" = "); cg_b_str(fv); cg_b_s(";\n");
                    }
                    i += 1;
                }
                g_cg_b_str2.pop_n(sp.rets_len as i64);
                g_cg_b_dst.pop_n(sp.rets_len as i64);
            } else {
                let vn = g_ast_nodes[v0 as i64];
                cg_fail(vn.fileidx, vn.line, "internal: invalid multi-value async return");
            }
        } else {
            var i: u32 = 0;
            while i < vals_len {
                let vi = g_ast_node_ids[(vals_off + i) as i64];
                let rt = g_tc_type_ids[(sp.rets_off + i) as i64];
                if !cg_copy_task_result(vi, i, rt) {
                    let dst = cg_open_task_ret_dst(sp_id, i);
                    if cg_is_bytes_t(rt) { cg_gen_construct(vi, dst.s, dst.t, dst.lenlv); }
                    else { cg_gen_any(vi, dst); }
                }
                i += 1;
            }
        }
        cg_emit_exit_restores(0, false, on_error);
        cg_mark_flush_all();
        cg_l1("return K_TASK_POLL_READY;");
        g_cg_termjump = true;
        return;
    }

    let si = g_cg_sinfo[sp_id as i64];
    var retv = CgStr {};
    if vals_len == 1 && sp.rets_len > 1 {
        let v0 = g_ast_node_ids[vals_off as i64];
        if g_ast_nodes[v0 as i64].kind == NK_CALL && cg_call_ret_count(v0) == sp.rets_len {
            let cb = g_cg_b_dst.len;
            let sb = g_cg_b_str3.len;
            var i: u32 = 0;
            while i < sp.rets_len {
                let rt = g_tc_type_ids[(sp.rets_off + i) as i64];
                let dst = cg_cat_si("k_dst", i);
                var ch = CgDst {};
                if cg_is_resz(rt) {
                    ch = CgDst { k: DK_STACK, s: dst, t: rt, lenlv: cg_cat_sc(cg_cat_si("(*k_rl", i), ")") };
                } else if cg_is_bytes_t(rt) {
                    ch = CgDst { k: DK_STACK, s: dst, t: rt };
                } else if cg_needs_result_location(rt) {
                    ch = CgDst { k: DK_LVALUE, s: cg_cat_sc(cg_cat_si("(*k_r", i), ")"), t: rt };
                } else if cg_ptr_abi(rt) {
                    ch = cg_fresh_lv(cg_cat_sc(cg_cat_si("(*k_r", i), ")"), rt);
                }
                g_cg_b_dst.push(ch);
                g_cg_b_str3.push(if cg_is_bytes_t(rt) { cg_exit_start(v0, dst, CgStr {}, 0) } else { CgStr {} });
                i += 1;
            }
            let fb = g_cg_b_str2.len;
            cg_gen_forward(v0, sp.rets_off, sp.rets_len, cb, g_cg_b_str2);
            i = 0;
            while i < sp.rets_len {
                let rt = g_tc_type_ids[(sp.rets_off + i) as i64];
                if !cg_is_bytes_t(rt) {
                    let fv = g_cg_b_str2[fb + i];
                    if (i as i32) == si.cret {
                        retv = fv;
                    } else if !cg_needs_result_location(rt) && !cg_str_eq(fv, g_cg_b_dst[cb + i].s) {
                        cg_b_ind(); cg_b_s("*k_r"); cg_b_i64(i); cg_b_s(" = "); cg_b_str(fv); cg_b_s(";\n");
                    }
                }
                i += 1;
            }
            i = 0;
            while i < sp.rets_len {
                let st_s = g_cg_b_str3[sb + i];
                if st_s.len > 0 {
                    cg_land_value(cg_cat_si("k_dst", i), cg_dst_top0(i), st_s,
                                  g_tc_type_ids[(sp.rets_off + i) as i64],
                                  cg_cat_sc(cg_cat_si("(*k_rl", i), ")"));
                }
                i += 1;
            }
            g_cg_b_str2.pop_n(sp.rets_len as i64);
            g_cg_b_str3.pop_n(sp.rets_len as i64);
            g_cg_b_dst.pop_n(sp.rets_len as i64);
            cg_epilogue(retv, false, true, on_error);
            return;
        }
    }

    var i: u32 = 0;
    while i < vals_len {
        let vi = g_ast_node_ids[(vals_off + i) as i64];
        let rt = g_tc_type_ids[(sp.rets_off + i) as i64];
        let dst = cg_cat_si("k_dst", i);
        var id_vid = NO_ID;
        var direct = false;
        if g_ast_nodes[vi as i64].kind == NK_IDENT {
            id_vid = g_tc_nsym[vi as i64];
            if id_vid != NO_ID && id_vid < g_cg_nrvo.len {
                let nd = g_cg_nrvo[id_vid as i64];
                if nd.ep == g_cg_fn_ep && !nd.inlined && cg_str_eq(nd.stk, dst) { direct = true; }
            }
        }
        if cg_is_resz(rt) || (g_cg_emiter && i == 0) {
            if direct {
                cg_b_ind();
                cg_b_s("*k_rl");
                cg_b_i64(i);
                cg_b_s(" = ");
                cg_b_str(cg_hdr_lv(id_vid));
                if !cg_is_frame_obj(rt) { cg_b_s(".len"); }
                cg_b_s(";\n");
                i += 1;
                continue;
            }
            cg_no_self_rel_copy(vi);
            let lenlv = cg_cat_sc(cg_cat_si("(*k_rl", i), ")");
            let start = cg_exit_start(vi, dst, lenlv, 0);
            cg_gen_construct(vi, dst, rt, lenlv);
            if start.len > 0 { cg_land_value(dst, cg_dst_top0(i), start, rt, lenlv); }
        } else if cg_is_bytes_t(rt) {
            if direct {
                if cg_is_resz(g_tc_vars[id_vid as i64].type_id) {
                    cg_emit_nrvo_finish(g_cg_nrvo[id_vid as i64]);
                }
                i += 1;
                continue;
            }
            cg_no_self_rel_copy(vi);
            let start = cg_exit_start(vi, dst, CgStr {}, 0);
            cg_gen_construct(vi, dst, rt, CgStr {});
            if start.len > 0 { cg_land_value(dst, cg_dst_top0(i), start, rt, CgStr {}); }
        } else if cg_needs_result_location(rt) {
            cg_gen_any(vi, CgDst { k: DK_LVALUE, s: cg_cat_sc(cg_cat_si("(*k_r", i), ")"), t: rt });
        } else if (i as i32) == si.cret {
            retv = cg_t();
            cg_b_ind();
            cg_b_str(cg_ct0(rt));
            cg_b_c(' ');
            cg_b_str(retv);
            cg_b_s(";\n");
            let can_tail_rf = vals_len == 1 && sp.rets_len == 1 && cg_is_fix(rt) &&
                              !cg_needs_result_location(rt) && !cg_has_exit_restores(0, true) &&
                              g_cg_fdstsaves.len == 0;
            if can_tail_rf && g_ast_nodes[vi as i64].kind == NK_CALL &&
               g_tc_nbi[vi as i64] == B_NONE &&
               !(bce_has_cinfo(vi) && g_tc_calls[g_tc_naux[vi as i64] as i64].fv_body != NO_ID) &&
               cg_call_ret_count(vi) == 1 && cg_teq(cg_call_ret_type(vi, 0), rt) {
                g_cg_tailrf = true;
                g_cg_tailrf_flushed = false;
            }
            cg_gen_any(vi, CgDst { k: DK_LVALUE, s: retv, t: rt });
            g_cg_tailrf = false;
        } else if cg_ptr_abi(rt) {
            cg_gen_any(vi, cg_fresh_lv(cg_cat_sc(cg_cat_si("(*k_r", i), ")"), rt));
        } else {
            let tv = cg_fixed_local(rt, cg_t(), CgStr {}, false, NO_ID);
            cg_gen_any(vi, CgDst { k: DK_LVALUE, s: tv, t: rt });
            cg_b_ind();
            cg_b_s("*k_r");
            cg_b_i64(i);
            cg_b_s(" = ");
            cg_b_str(tv);
            cg_b_s(";\n");
        }
        i += 1;
    }
    let flush = !g_cg_tailrf_flushed;
    g_cg_tailrf_flushed = false;
    cg_epilogue(retv, false, flush, on_error);
}

fn cg_from_chan_name(prefix: const u8[:], tid: i32, i: u32) -> CgStr {
    let off = cg_str_begin();
    cg_str_push_s(prefix);
    cg_str_push_i64(tid);
    cg_str_push_c('_');
    cg_str_push_i64(i);
    return cg_str_end(off);
}

recursive fn cg_gen_from_return(ret_nid: u32) {
    let rn = g_ast_nodes[ret_nid as i64];
    let t_sp = g_tc_nsym[ret_nid as i64];
    let tid = g_cg_fromid[t_sp as i64];
    cg_ensure_from_channels(t_sp);
    let tsp = g_tc_specs[t_sp as i64];
    var i: u32 = 0;
    while i < tsp.rets_len {
        let rt = g_tc_type_ids[(tsp.rets_off + i) as i64];
        if cg_is_bytes_t(rt) {
            cg_b_ind();
            cg_b_str(cg_from_chan_name("k_fval_", tid, i));
            cg_b_s(" = ");
            cg_b_str(cg_top(cg_from_chan_name("k_fdst_", tid, i)));
            cg_b_s(";\n");
        }
        i += 1;
    }
    if rn.b == tsp.rets_len {
        i = 0;
        while i < tsp.rets_len {
            let rt = g_tc_type_ids[(tsp.rets_off + i) as i64];
            let vi = g_ast_node_ids[(rn.a + i) as i64];
            if cg_is_resz(rt) {
                cg_gen_construct(vi, cg_from_chan_name("k_fdst_", tid, i), rt, cg_from_chan_name("k_lret_", tid, i));
            } else if cg_is_bytes_t(rt) {
                cg_gen_construct(vi, cg_from_chan_name("k_fdst_", tid, i), rt, CgStr {});
            } else {
                var dst = cg_from_chan_name("k_lret_", tid, i);
                if cg_needs_result_location(rt) { dst = cg_deref_expr(dst); }
                cg_gen_any(vi, CgDst { k: DK_LVALUE, s: dst, t: rt });
            }
            i += 1;
        }
    } else {
        let cb = g_cg_b_dst.len;
        i = 0;
        while i < tsp.rets_len {
            let rt = g_tc_type_ids[(tsp.rets_off + i) as i64];
            let stk = cg_from_chan_name("k_fdst_", tid, i);
            var lret = cg_from_chan_name("k_lret_", tid, i);
            if cg_needs_result_location(rt) { lret = cg_deref_expr(lret); }
            if cg_is_resz(rt) {
                g_cg_b_dst.push(CgDst { k: DK_STACK, s: stk, t: rt, lenlv: lret });
            } else if cg_is_bytes_t(rt) {
                g_cg_b_dst.push(CgDst { k: DK_STACK, s: stk, t: rt });
            } else {
                g_cg_b_dst.push(CgDst { k: DK_LVALUE, s: lret, t: rt });
            }
            i += 1;
        }
        let fb = g_cg_b_str2.len;
        cg_gen_forward(g_ast_node_ids[rn.a as i64], tsp.rets_off, tsp.rets_len, cb, g_cg_b_str2);
        i = 0;
        while i < tsp.rets_len {
            let fv = g_cg_b_str2[fb + i];
            let ch = g_cg_b_dst[cb + i];
            if fv.len > 0 && !cg_str_eq(fv, ch.s) {
                cg_b_ind(); cg_b_str(ch.s); cg_b_s(" = "); cg_b_str(fv); cg_b_s(";\n");
            }
            i += 1;
        }
        g_cg_b_str2.pop_n(tsp.rets_len as i64);
        g_cg_b_dst.pop_n(tsp.rets_len as i64);
    }
    cg_propagate_return(cg_str_i64(tid));
}

recursive fn cg_emit_inline_block_body(ib_nid: u32, d: CgDst) {
    let n = g_ast_nodes[ib_nid as i64];
    let named = cg_open_ib_nrvo(ib_nid, d);
    let fixednamed = if named == NO_ID { cg_open_ib_fixed(ib_nid, d) } else { NO_ID };
    if named != NO_ID { cg_openat_enter(d.s); }
    let first = cg_gen_inline_args(n.c);
    cg_push_sc(CG_SC_IB);
    let si = (g_cg_cscopes.len - 1) as i32;
    g_cg_cscopes[si as i64].ibsf = n.a;
    g_cg_cscopes[si as i64].brklbl = cg_lbl();
    cg_push_sc(CG_SC_PLAIN);
    cg_l1("{");
    g_cg_ind += 1;
    cg_enter_dst(si, d);
    if named != NO_ID { g_cg_cscopes[si as i64].open0 -= 1; }
    cg_gen_block_inner(n.c, d, first, si);
    cg_pop_sc();
    g_cg_ind -= 1;
    cg_l1("}");
    let brk = g_cg_cscopes[si as i64].usedbrk;
    let lbl = g_cg_cscopes[si as i64].brklbl;
    cg_pop_sc();
    if brk {
        cg_b_ind();
        cg_b_str(lbl);
        cg_b_s(":;\n");
    }
    if named != NO_ID {
        g_cg_nrvo[named as i64].ep = 0;
        cg_openat_exit(d.s);
    }
    if fixednamed != NO_ID {
        g_cg_ibfixed_ep[fixednamed as i64] = 0;
        g_cg_vname_ep[fixednamed as i64] = 0;
    }
    g_cg_termjump = false;
}

// ============================================================================
// Part 8: Per-Node Codegen Dispatchers (`src/codegen_nodes.h`)
// ============================================================================

fn cg_for_bind_elem(vdef: u32, idxdef: u32, iv: CgStr&, ix: CgStr, gi: CgStr,
                    lv: CgLoc, v: CgArrView, moves: bool, at: CgStr,
                    typedix: bool, held: bool, esz: i64, nbinds: i32&) {
    if nbinds > 0 && vdef != NO_ID {
        iv = cg_unique2(cg_sanitize_ast(g_tc_vars[vdef as i64].name));
        g_cg_vname_ep[vdef as i64] = g_cg_fn_ep;
        g_cg_vname[vdef as i64] = iv;
    }
    nbinds += 1;
    if typedix && idxdef != NO_ID {
        let ict = cg_ct0(g_tc_vars[idxdef as i64].type_id);
        cg_b_ind();
        cg_b_str(ict);
        cg_b_c(' ');
        cg_b_str(ix);
        cg_b_s(" = (");
        cg_b_str(ict);
        cg_b_c(')');
        cg_b_str(gi);
        cg_b_s(";\n");
    }
    if vdef == NO_ID { return; }
    let et = g_tc_vars[vdef as i64].type_id;
    let copybind = (g_tc_vars[vdef as i64].flags & VF_COPYBIND) != 0;
    let elems = if moves { cg_array_view(lv, false).elems } else { v.elems };
    var elem = CgStr {};
    if at.len > 0 {
        if v.typedelems {
            elem = cg_deref_expr(at);
        } else {
            let off = cg_str_begin();
            cg_str_push_s("(*(");
            cg_str_push_str(cg_ct0(v.elem));
            cg_str_push_s(" *)");
            cg_str_push_str(at);
            cg_str_push_c(')');
            elem = cg_str_end(off);
        }
    } else if v.typedelems {
        elem = cg_cat_sc(cg_cat_str_s_str(elems, "[", gi), "]");
    } else {
        let off = cg_str_begin();
        cg_str_push_s("(*(");
        cg_str_push_str(cg_ct0(v.elem));
        cg_str_push_s(" *)((");
        cg_str_push_str(elems);
        cg_str_push_s(") + ");
        cg_str_push_str(gi);
        cg_str_push_s(" * ");
        cg_str_push_i64(esz);
        cg_str_push_s("))");
        elem = cg_str_end(off);
    }
    if !copybind && !held {
        cg_b_ind();
        cg_b_str(cg_ct0(et));
        cg_b_c(' ');
        cg_b_str(iv);
        cg_b_s(" = &");
        cg_b_str(elem);
        cg_b_s(";\n");
    } else if tc_is_rel_ref(v.elem) {
        let fa = cg_t();
        cg_b_ind(); cg_b_s("uint8_t *"); cg_b_str(fa); cg_b_s(" = (uint8_t *)&"); cg_b_str(elem); cg_b_s(";\n");
        let off = cg_t();
        cg_b_ind(); cg_b_s("int64_t "); cg_b_str(off); cg_b_s(" = (int64_t)*(");
        cg_b_s(cg_rel_ct_ty(v.elem)); cg_b_s(" *)("); cg_b_str(fa); cg_b_s(");\n");
        let toff = cg_str_begin();
        cg_str_push_c('(');
        cg_str_push_str(cg_ct0(et));
        cg_str_push_s(")(");
        cg_str_push_str(cg_rel_origin(v.elem, fa));
        cg_str_push_s(" + ");
        cg_str_push_str(off);
        cg_str_push_c(')');
        let target = cg_str_end(toff);
        cg_b_ind();
        cg_b_str(cg_ct0(et));
        cg_b_c(' ');
        cg_b_str(iv);
        cg_b_s(" = ");
        if (g_ast_types[v.elem as i64].flags & TYF_OPTIONAL) != 0 {
            cg_b_str(off); cg_b_s(" ? "); cg_b_str(target); cg_b_s(" : NULL;\n");
        } else {
            cg_b_str(target); cg_b_s(";\n");
        }
    } else {
        iv = cg_fixed_local(et, iv, elem, true, vdef);
        g_cg_vname_ep[vdef as i64] = g_cg_fn_ep;
        g_cg_vname[vdef as i64] = iv;
    }
}

// Mode 0 = range/count loop (`wide`, `ctr`), Mode 1 = array/slice fixed-elem loop
recursive fn cg_gen_blocked(for_nid: u32, k: i32, more: CgStr, step: CgStr, cond: CgStr, tail: bool,
                            mode:  u8, wide: bool, ctr: CgStr, vdef: u32, idxdef: u32,
                            iv_in: CgStr, ix: CgStr, gi: CgStr, lv: CgLoc, v: CgArrView,
                            moves: bool, at: CgStr, typedix: bool, held: bool, esz: i64) {
    let n = g_ast_nodes[for_nid as i64];
    let fd = g_ast_fors[n.b as i64];
    let bodyb = fd.body;
    let stripk = if for_nid < g_opt_stripk.len { g_opt_stripk[for_nid as i64] } else { 0 };
    let lp = cg_open_loop(bodyb, NO_ID, vdef, idxdef, CgDst {});
    let si = lp.si as i64;
    g_cg_cscopes[si].straight = cg_straight_code(bodyb);
    var iv = iv_in;
    var nbinds: i32 = 0;

    let ns_mark = cg_name_scope_begin(bodyb, vdef, idxdef);
    cg_b_ind();
    cg_b_s(if stripk != 0 { "/* loop shape: strip-mined by " } else { "/* loop shape: sum terms in blocks of " });
    cg_b_i64(k);
    cg_b_s(" */\n");
    cg_b_ind();
    cg_b_s("while (");
    cg_b_str(more);
    cg_b_s(") {\n");
    g_cg_ind += 1;
    let l = cg_t();
    let ioff = cg_str_begin();
    cg_str_push_s("for (int64_t ");
    cg_str_push_str(l);
    cg_str_push_s(" = 0; ");
    cg_str_push_str(l);
    cg_str_push_s(" < ");
    cg_str_push_i64(k);
    cg_str_push_s("; ");
    cg_str_push_str(l);
    cg_str_push_s("++, ");
    cg_str_push_str(step);
    cg_str_push_s(") {");
    let inner = cg_str_end(ioff);

    if stripk != 0 {
        cg_l1_str(inner);
        g_cg_ind += 1;
        if mode == 0 {
            if wide && vdef != NO_ID {
                let vct = cg_ct0(g_tc_vars[vdef as i64].type_id);
                cg_b_ind(); cg_b_str(vct); cg_b_c(' '); cg_b_str(iv);
                cg_b_s(" = ("); cg_b_str(vct); cg_b_c(')'); cg_b_str(ctr); cg_b_s(";\n");
            }
        } else {
            cg_for_bind_elem(vdef, idxdef, iv, ix, gi, lv, v, moves, at, typedix, held, esz, nbinds);
        }
        let moff = if for_nid < g_opt_lanemod_off.len { g_opt_lanemod_off[for_nid as i64] } else { 0 };
        let mlen = if for_nid < g_opt_lanemod_len.len { g_opt_lanemod_len[for_nid as i64] } else { 0 };
        var mi: u32 = 0;
        while mi < mlen {
            let mn = g_opt_lanemods[(moff + mi) as i64];
            let soff = cg_str_begin();
            cg_str_push_s("((");
            cg_str_push_str(cg_ct0(tc_get_node_ty(mn)));
            cg_str_push_c(')');
            cg_str_push_str(l);
            cg_str_push_c(')');
            cg_set_subst(mn, cg_str_end(soff));
            mi += 1;
        }
        cg_gen_body_copy(bodyb, si, 0);
        mi = 0;
        while mi < mlen {
            cg_clear_subst(g_opt_lanemods[(moff + mi) as i64]);
            mi += 1;
        }
        g_cg_ind -= 1;
        cg_l1("}");
    } else {
        let bn = g_ast_nodes[bodyb as i64];
        let a_nid = if bn.b == 0 { bn.c } else { g_ast_node_ids[bn.a as i64] };
        let an = g_ast_nodes[a_nid as i64];
        let sum = cg_gen_loc(an.a);
        let terms = cg_t();
        cg_b_ind();
        cg_b_str(cg_ct0(sum.t));
        cg_b_c(' ');
        cg_b_str(terms);
        cg_b_c('[');
        cg_b_i64(k);
        cg_b_s("];\n");
        cg_l1_str(inner);
        g_cg_ind += 1;
        if mode == 0 {
            if wide && vdef != NO_ID {
                let vct = cg_ct0(g_tc_vars[vdef as i64].type_id);
                cg_b_ind(); cg_b_str(vct); cg_b_c(' '); cg_b_str(iv);
                cg_b_s(" = ("); cg_b_str(vct); cg_b_c(')'); cg_b_str(ctr); cg_b_s(";\n");
            }
        } else {
            cg_for_bind_elem(vdef, idxdef, iv, ix, gi, lv, v, moves, at, typedix, held, esz, nbinds);
        }
        cg_push_sc(CG_SC_STMT);
        g_cg_termjump = false;
        let r = cg_gen_x(an.b);
        cg_b_ind();
        cg_b_str(terms);
        cg_b_c('[');
        cg_b_str(l);
        cg_b_s("] = ");
        cg_b_str(r);
        cg_b_s(";\n");
        cg_pop_sc();
        g_cg_termjump = false;
        cg_emit_restores(si, false, false);
        g_cg_ind -= 1;
        cg_l1("}");
        let l2 = cg_t();
        cg_b_ind();
        cg_b_s("for (int64_t ");
        cg_b_str(l2);
        cg_b_s(" = 0; ");
        cg_b_str(l2);
        cg_b_s(" < ");
        cg_b_i64(k);
        cg_b_s("; ");
        cg_b_str(l2);
        cg_b_s("++) ");
        cg_b_str(sum.s);
        cg_b_s(" = ");
        cg_b_str(sum.s);
        cg_b_s(" + ");
        cg_b_str(terms);
        cg_b_c('[');
        cg_b_str(l2);
        cg_b_s("];\n");
    }
    g_cg_ind -= 1;
    cg_l1("}");
    cg_name_scope_end(ns_mark);

    if tail {
        cg_clear_top_scope_cleanups();
        g_cg_cscopes[si].usedcnt = false;
        g_cg_cscopes[si].cntlbl = cg_lbl();
        cg_b_ind();
        cg_b_s("for (; ");
        cg_b_str(cond);
        cg_b_s("; ");
        cg_b_str(step);
        cg_b_s(") {\n");
        g_cg_ind += 1;
        if mode == 0 {
            if wide && vdef != NO_ID {
                let vct = cg_ct0(g_tc_vars[vdef as i64].type_id);
                cg_b_ind(); cg_b_str(vct); cg_b_c(' '); cg_b_str(iv);
                cg_b_s(" = ("); cg_b_str(vct); cg_b_c(')'); cg_b_str(ctr); cg_b_s(";\n");
            }
        } else {
            cg_for_bind_elem(vdef, idxdef, iv, ix, gi, lv, v, moves, at, typedix, held, esz, nbinds);
        }
        cg_gen_body_copy(bodyb, si, 0);
        g_cg_ind -= 1;
        cg_l1("}");
    }
    cg_close_loop(lp);
}

// ---- cg_gen_x & cg_node_x --------------------------------------------------

recursive fn cg_ref_identity_side(nid: u32, fileidx: i32, line: u32) -> CgStr {
    let n = g_ast_nodes[nid as i64];
    if n.kind == NK_NULLLIT { return cg_str_add("NULL"); }
    var x = CgStr {};
    var t = tc_get_node_ty(nid);
    if n.kind == NK_IDENT && g_tc_nsym[nid as i64] != NO_ID &&
       g_ast_types[g_tc_vars[g_tc_nsym[nid as i64] as i64].type_id as i64].kind == TY_REF {
        let vid = g_tc_nsym[nid as i64];
        t = g_tc_vars[vid as i64].type_id;
        let lv = cg_var_loc(vid);
        x = if g_ast_types[t as i64].storage >= 0 { cg_load_loc(lv, t, fileidx, line) } else { lv.s };
    } else if t != NO_ID && g_ast_types[t as i64].kind != TY_REF {
        let addr = cg_gen_ref_val(nid, fileidx, line);
        return if cg_is_resz(t) { cg_cat_sc(addr, ".hdr") } else { addr };
    } else {
        x = cg_gen_x(nid);
    }
    if t != NO_ID && g_ast_types[t as i64].kind == TY_REF && cg_is_resz(g_ast_types[t as i64].sub) {
        return cg_cat_sc(x, ".hdr");
    }
    return x;
}

recursive fn cg_self_rel_eq_val(nid: u32, fix: bool) -> CgStr {
    let n = g_ast_nodes[nid as i64];
    if n.kind == NK_INLINEBLOCK && n.b != NO_ID {
        let sp = g_tc_specs[n.b as i64];
        if sp.rets_len == 1 {
            let rt = g_tc_type_ids[sp.rets_off as i64];
            if tc_is_plain_ref(rt) {
                let p = cg_fixed_local(rt, cg_t(), CgStr {}, false, NO_ID);
                cg_gen_any(nid, CgDst { k: DK_LVALUE, s: p, t: rt });
                return if fix { cg_deref_expr(p) } else { cg_cat_s_str_s("((uint8_t *)", p, ")") };
            }
        }
    }
    if !fix && n.kind == NK_CALL && cg_call_ret_count(nid) == 1 && tc_is_plain_ref(cg_call_ret_type(nid, 0)) {
        return cg_cat_s_str_s("((uint8_t *)", cg_gen_x(nid), ")");
    }
    return if fix { cg_gen_val(nid) } else { cg_gen_pure_val(nid) };
}

// Arithmetic trees recurse through both operands. Do not reserve the
// temporaries for every other expression kind at each level.
recursive fn cg_node_x(nid: u32) -> CgStr {
    if g_ast_nodes[nid as i64].kind == NK_BINARY { return cg_binary_x(nid); }
    return cg_nonbinary_x(nid);
}

recursive fn cg_binary_x(nid: u32) -> CgStr {
    let n = g_ast_nodes[nid as i64];
    let et = tc_get_node_ty(nid);
    let op = n.op;
    if op == TK_DOTEQ || op == TK_DOTNEQ {
        let lx = cg_ref_identity_side(n.a, n.fileidx, n.line);
        let l = cg_t();
        cg_b_ind(); cg_b_s("void *"); cg_b_str(l); cg_b_s(" = (void *)("); cg_b_str(lx); cg_b_s(");\n");
        let r = cg_ref_identity_side(n.b, n.fileidx, n.line);
        let off = cg_str_begin();
        cg_str_push_s("(uint8_t)((void *)(");
        cg_str_push_str(l);
        cg_str_push_s(if op == TK_DOTEQ { ") == (void *)(" } else { ") != (void *)(" });
        cg_str_push_str(r);
        cg_str_push_s("))");
        return cg_str_end(off);
    }
    if op == TK_QQUESTION {
        let lx, lt = cg_gen_opt_ref(n.a);
        let lp = cg_t();
        cg_b_ind(); cg_b_str(cg_ct0(lt)); cg_b_c(' '); cg_b_str(lp); cg_b_s(" = "); cg_b_str(lx); cg_b_s(";\n");
        let res = cg_fixed_local(et, cg_t(), CgStr {}, false, NO_ID);
        let coal_deref = (g_tc_nflags[nid as i64] & TCNF_COALESCE_DEREF) != 0;
        cg_b_ind(); cg_b_s("if ("); cg_b_str(cg_opt_ptr(lp, lt)); cg_b_s(" != NULL) {\n");
        g_cg_ind += 1;
        if coal_deref {
            let sub = g_ast_types[lt as i64].sub;
            cg_b_ind(); cg_b_str(res); cg_b_s(" = "); cg_b_str(cg_pointee_lv(lp, sub)); cg_b_s(";\n");
        } else {
            cg_b_ind(); cg_b_str(res); cg_b_s(" = "); cg_b_str(lp); cg_b_s(";\n");
        }
        g_cg_ind -= 1;
        cg_l1("} else {");
        g_cg_ind += 1;
        cg_push_sc(CG_SC_PLAIN);
        let rx = if coal_deref { cg_gen_xd(n.b, et) } else { cg_gen_x(n.b) };
        if g_ast_types[et as i64].kind == TY_REF && cg_is_resz(g_ast_types[et as i64].sub) &&
           g_ast_nodes[n.b as i64].kind == NK_NULLLIT {
            cg_b_ind(); cg_b_str(res); cg_b_s(" = (k_rref){ 0, 0 };\n");
        } else {
            cg_b_ind(); cg_b_str(res); cg_b_s(" = "); cg_b_str(rx); cg_b_s(";\n");
        }
        cg_pop_sc();
        g_cg_ind -= 1;
        cg_l1("}");
        return res;
    }
    // For nonnegative i64 positions, len - pos < n means the last
    // required index is outside the slice. The unsigned sum fits even
    // when pos and n both equal INT64_MAX.
    if op == TK_LT && cg_node_nonneg(nid) && g_ast_nodes[n.b as i64].kind == NK_INTLIT {
        let sub = g_ast_nodes[n.a as i64];
        let amount = g_ast_i64s[g_ast_nodes[n.b as i64].a as i64];
        if sub.kind == NK_BINARY && sub.op == TK_MINUS && amount > 0 {
            let length = cg_gen_val(sub.a);
            let pos = cg_gen_val(sub.b);
            let off = cg_str_begin();
            cg_str_push_s("((uint64_t)("); cg_str_push_str(pos);
            cg_str_push_s(") + "); cg_str_push_i64(amount - 1);
            cg_str_push_s("ULL >= (uint64_t)("); cg_str_push_str(length);
            cg_str_push_s("))");
            return cg_str_end(off);
        }
    }
    if op == TK_ANDAND || op == TK_OROR {
        let l = cg_gen_truth(n.a);
        let tv = cg_t();
        cg_b_ind(); cg_b_s("uint8_t "); cg_b_str(tv); cg_b_s(" = (uint8_t)("); cg_b_str(l); cg_b_s(" != 0);\n");
        if cg_speculative_form(nid) {
            let r = cg_gen_truth(n.b);
            let off = cg_str_begin();
            cg_str_push_s("(uint8_t)(");
            cg_str_push_str(tv);
            cg_str_push_s(if op == TK_ANDAND { " & " } else { " | " });
            cg_str_push_s("(uint8_t)(");
            cg_str_push_str(r);
            cg_str_push_s(" != 0))");
            return cg_str_end(off);
        }
        cg_b_ind();
        cg_b_s(if op == TK_ANDAND { "if (" } else { "if (!" });
        cg_b_str(tv);
        cg_b_s(") {\n");
        g_cg_ind += 1;
        cg_push_sc(CG_SC_PLAIN);
        let r = cg_gen_truth(n.b);
        cg_b_ind(); cg_b_str(tv); cg_b_s(" = (uint8_t)("); cg_b_str(r); cg_b_s(" != 0);\n");
        cg_pop_sc();
        g_cg_ind -= 1;
        cg_l1("}");
        return tv;
    }
    let lt = cg_operand_t(tc_get_node_ty(n.a));
    if op == TK_EQ || op == TK_NEQ {
        let lnull = g_ast_nodes[n.a as i64].kind == NK_NULLLIT;
        let rnull = g_ast_nodes[n.b as i64].kind == NK_NULLLIT;
        if lnull || rnull {
            if lnull && rnull { return cg_str_add(if op == TK_EQ { "1" } else { "0" }); }
            let other = if lnull { n.b } else { n.a };
            let on = g_ast_nodes[other as i64];
            var x = CgStr {};
            var ot = tc_get_node_ty(other);
            if on.kind == NK_IDENT && g_tc_nsym[other as i64] != NO_ID &&
               cg_is_optional(g_tc_vars[g_tc_nsym[other as i64] as i64].type_id) {
                let vid = g_tc_nsym[other as i64];
                let lv = cg_var_loc(vid);
                ot = g_tc_vars[vid as i64].type_id;
                if g_ast_types[ot as i64].storage >= 0 {
                    let _, off = cg_rel_parts(lv);
                    return cg_cat_s_str_s("(", off, if op == TK_EQ { " == 0)" } else { " != 0)" });
                }
                x = lv.s;
            } else {
                x = cg_gen_x(other);
            }
            let addr = if g_ast_types[ot as i64].kind == TY_REF && cg_is_resz(g_ast_types[ot as i64].sub) {
                cg_cat_sc(x, ".hdr")
            } else { x };
            return cg_cat_s_str_s("(", addr, if op == TK_EQ { " == NULL)" } else { " != NULL)" });
        }
        if cg_is_resz(lt) {
            if g_ast_types[tc_get_node_ty(n.a) as i64].kind != g_ast_types[tc_get_node_ty(n.b) as i64].kind ||
               g_ast_types[lt as i64].kind != TY_ARRAY {
                cg_fail(n.fileidx, n.line, "comparing resizable structs is unsupported");
                return cg_str_add("0");
            }
            var la = cg_gen_loc(n.a);
            if g_ast_types[la.t as i64].kind == TY_REF { cg_deref_loc(la); }
            var lvw = cg_array_view(la, false);
            let le = cg_t();
            let ln = cg_t();
            cg_b_ind();
            cg_b_str(if lvw.typedelems { cg_ct0(lvw.elem) } else { cg_str_add("uint8_t") });
            cg_b_s(" *");
            cg_b_str(le);
            cg_b_s(" = ");
            cg_b_str(lvw.elems);
            cg_b_s(";\n");
            cg_b_ind(); cg_b_s("int64_t "); cg_b_str(ln); cg_b_s(" = "); cg_b_str(lvw.len); cg_b_s(";\n");
            lvw.elems = le;
            lvw.len = ln;
            var ra = cg_gen_loc(n.b);
            if g_ast_types[ra.t as i64].kind == TY_REF { cg_deref_loc(ra); }
            let rvw = cg_array_view(ra, false);
            let eq = cg_gen_range_eq(lvw.elem, lvw.elems, lvw.len, rvw.elems, rvw.len);
            return if op == TK_EQ { eq } else { cg_cat_s_str_s("(uint8_t)(!", eq, ")") };
        }
    }
    var l = CgStr {};
    var r = CgStr {};
    if (op == TK_EQ || op == TK_NEQ) && cg_has_self_rel_ref(lt) {
        let fix = cg_is_fix(lt);
        let x = cg_self_rel_eq_val(n.a, fix);
        let p = cg_t();
        if fix {
            cg_b_ind(); cg_b_s("const "); cg_b_str(cg_ct0(lt)); cg_b_s(" *");
            cg_b_str(p); cg_b_s(" = &("); cg_b_str(x); cg_b_s(");\n");
            l = cg_deref_expr(p);
        } else {
            cg_b_ind(); cg_b_s("uint8_t *"); cg_b_str(p); cg_b_s(" = "); cg_b_str(x); cg_b_s(";\n");
            l = p;
        }
        r = cg_self_rel_eq_val(n.b, fix);
    } else {
        l = cg_gen_operand_val(n.a, cg_has_stmts(n.b));
        r = cg_gen_val(n.b);
    }
    if et != NO_ID && (g_ast_types[et as i64].kind == TY_STRUCT || g_ast_types[et as i64].kind == TY_ARRAY) {
        return cg_gen_elemwise(nid, l, r);
    }
    var opty = lt;
    let is_shift_op = op == TK_SHL || op == TK_SHR;
    if !is_shift_op {
        let rt_op = cg_operand_t(tc_get_node_ty(n.b));
        if lt != NO_ID && rt_op != NO_ID {
            let ltk = g_ast_types[lt as i64].kind;
            let rtk = g_ast_types[rt_op as i64].kind;
            if ltk == TY_FLT || rtk == TY_FLT {
                opty = if (ltk == TY_FLT && g_ast_types[lt as i64].storage == FS_F64) ||
                          (rtk == TY_FLT && g_ast_types[rt_op as i64].storage == FS_F64) {
                    g_tc_prim_f64
                } else {
                    g_tc_prim_f32
                };
            } else if ltk == TY_INT && rtk == TY_INT &&
                      g_ast_types[lt as i64].storage != IS_VARINT &&
                      g_ast_types[rt_op as i64].storage != IS_VARINT {
                let ls_b = g_ast_types[lt as i64].storage;
                let rs_b = g_ast_types[rt_op as i64].storage;
                if ls_b != rs_b {
                    if tc_implicit_int(ls_b, rs_b) { opty = rt_op; }
                    else if tc_implicit_int(rs_b, ls_b) { opty = lt; }
                    else if cg_int_size(rs_b) > cg_int_size(ls_b) { opty = rt_op; }
                }
            }
        }
    }
    let ltt = g_ast_types[opty as i64];
    let isint = ltt.kind == TY_INT && ltt.storage != IS_VARINT;
    let isflt = ltt.kind == TY_FLT;
    let ct = if isint || isflt { cg_ct0(opty) } else { CgStr {} };
    let lc = if isint || isflt { cg_cast_expr(ct, l) } else { l };
    let rc = if isint || isflt { cg_cast_expr(ct, r) } else { r };
    if op == TK_PLUS || op == TK_MINUS || op == TK_MUL || op == TK_DIV || op == TK_MOD {
        if !isint && !isflt { return cg_gen_elemwise(nid, l, r); }
        let ok_dv, dv = cg_as_division(nid);
        if ok_dv {
            let ok_mg, mg_idx = cg_divmagic_lookup(dv);
            if ok_mg {
                let plain = if g_cg_divmagic_vals[mg_idx].zeronone { CgStr {} }
                            else { cg_arith_x(op, opty, l, r, n.fileidx, n.line, cg_node_nonneg(nid)) };
                return cg_fixed_div_emit(dv, mg_idx, l, plain, n.fileidx, n.line);
            }
        }
        return cg_arith_x(op, opty, l, r, n.fileidx, n.line, cg_node_nonneg(nid));
    }
    if op == TK_LT || op == TK_GT || op == TK_LTEQ || op == TK_GTEQ {
        let os = if op == TK_LT { " < " } else if op == TK_GT { " > " }
                 else if op == TK_LTEQ { " <= " } else { " >= " };
        let off = cg_str_begin();
        cg_str_push_s("(uint8_t)(");
        cg_str_push_str(lc);
        cg_str_push_s(os);
        cg_str_push_str(rc);
        cg_str_push_c(')');
        return cg_str_end(off);
    }
    if op == TK_EQ || op == TK_NEQ {
        if isint || isflt {
            let off = cg_str_begin();
            cg_str_push_s(if op == TK_EQ { "(uint8_t)(" } else { "(uint8_t)(!(" });
            cg_str_push_str(lc);
            cg_str_push_s(" == ");
            cg_str_push_str(rc);
            cg_str_push_s(if op == TK_EQ { ")" } else { "))" });
            return cg_str_end(off);
        }
        let eq = cg_gen_equality(lt, l, r);
        return if op == TK_EQ { eq } else { cg_cat_s_str_s("(uint8_t)(!", eq, ")") };
    }
    return cg_arith_x(op, opty, l, r, n.fileidx, n.line, cg_node_nonneg(nid));
}

recursive fn cg_nonbinary_x(nid: u32) -> CgStr {
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    let et = tc_get_node_ty(nid);

    if k == NK_INTLIT {
        let v = g_ast_i64s[n.a as i64];
        if v < 0 && et != NO_ID && g_ast_types[et as i64].kind == TY_INT && g_ast_types[et as i64].storage == IS_U64 {
            let off = cg_str_begin();
            cg_str_push_u64(v as u64);
            cg_str_push_s("ULL");
            return cg_str_end(off);
        }
        return cg_int_str(v);
    }
    if k == NK_FLTLIT {
        let v = g_ast_f64s[n.a as i64];
        let is32 = et != NO_ID && g_ast_types[et as i64].kind == TY_FLT && g_ast_types[et as i64].storage == FS_F32;
        return cg_flt_str(v, is32);
    }
    if k == NK_BOOLLIT {
        return cg_str_add(if (n.flags & NF_FLAG0) != 0 { "1" } else { "0" });
    }
    if k == NK_NULLLIT {
        if et != NO_ID && g_ast_types[et as i64].kind == TY_REF && cg_is_resz(g_ast_types[et as i64].sub) {
            let t = cg_t();
            cg_b_ind(); cg_b_s("k_rref "); cg_b_str(t); cg_b_s(" = { 0, 0 };\n");
            return t;
        }
        return cg_str_add("NULL");
    }
    if k == NK_STRLIT {
        let s = ast_str(n.text);
        let raw = cg_str_raw(s);
        if g_ast_types[et as i64].kind == TY_SLICE {
            let t = cg_t();
            cg_b_ind();
            cg_b_str(cg_ct0(et));
            cg_b_c(' ');
            cg_b_str(t);
            cg_b_s(" = { ");
            cg_b_str(raw);
            cg_b_s(", ");
            cg_b_i64(s.len);
            cg_b_s(" };\n");
            return t;
        }
        let is_lim = g_ast_types[et as i64].akind == AK_LIMITED;
        let t = cg_fixed_local(et, cg_t(), if is_lim { cg_str_add("{0}") } else { CgStr {} }, false, NO_ID);
        if is_lim {
            cg_b_ind(); cg_b_str(t); cg_b_s(".len = "); cg_b_i64(s.len); cg_b_s(";\n");
        }
        if s.len > 0 {
            cg_b_ind(); cg_b_s("K_MEMCPY("); cg_b_str(t); cg_b_s(".e, ");
            cg_b_str(raw); cg_b_s(", "); cg_b_i64(s.len); cg_b_s(");\n");
        }
        return t;
    }
    if k == NK_IDENT {
        let vid = g_tc_nsym[nid as i64];
        let x = cg_load_loc(cg_var_loc(vid), et, n.fileidx, n.line);
        let vd = g_tc_vars[vid as i64];
        if (vd.flags & (VF_UNSIZED | VF_CONSTLIT)) != 0 && et != NO_ID && vd.type_id != NO_ID {
            let ett = g_ast_types[et as i64];
            let vtt = g_ast_types[vd.type_id as i64];
            let narrower = (ett.kind == TY_INT && vtt.kind == TY_INT && ett.storage != IS_VARINT && ett.storage != vtt.storage) ||
                           (ett.kind == TY_FLT && vtt.kind == TY_FLT && ett.storage != vtt.storage);
            if narrower {
                let off = cg_str_begin();
                cg_str_push_s("((");
                cg_str_push_str(cg_ct0(et));
                cg_str_push_c(')');
                cg_str_push_str(x);
                cg_str_push_c(')');
                return cg_str_end(off);
            }
        }
        return x;
    }
    if k == NK_UNARY {
        if n.op == TK_BITAND {
            if et != NO_ID && g_ast_types[et as i64].kind != TY_REF {
                return cg_load_loc(cg_gen_loc(n.a), et, n.fileidx, n.line);
            }
            return cg_gen_ref_val(n.a, n.fileidx, n.line);
        }
        if n.op == TK_MINUS && et != NO_ID &&
           (g_ast_types[et as i64].kind == TY_STRUCT || g_ast_types[et as i64].kind == TY_ARRAY) {
            let x = cg_gen_val(n.a);
            let tv = cg_fixed_local(et, cg_t(), CgStr {}, false, NO_ID);
            cg_gen_elemwise_neg_into(et, n.fileidx, n.line, x, tv);
            return tv;
        }
        let x = cg_gen_x(n.a);
        let ct = tc_get_node_ty(n.a);
        if n.op == TK_MINUS {
            if g_ast_types[ct as i64].kind == TY_FLT { return cg_cat_s_str_s("(-", x, ")"); }
            let sto = g_ast_types[ct as i64].storage;
            let off = cg_str_begin();
            cg_str_push_s("k_neg_");
            cg_str_push_s(cg_int_sfx(sto));
            cg_str_push_c('(');
            cg_str_push_str(x);
            cg_str_push_str(cg_ovf_loc_args(sto, n.fileidx, n.line));
            cg_str_push_c(')');
            return cg_str_end(off);
        }
        if n.op == TK_NOT {
            if g_ast_types[ct as i64].kind == TY_REF && cg_is_resz(g_ast_types[ct as i64].sub) {
                return cg_cat_s_str_s("(", x, ".hdr == 0)");
            }
            return cg_cat_s_str_s("(uint8_t)(!", x, ")");
        }
        if n.op == TK_BITNOT {
            let ot = cg_operand_t(ct);
            let off = cg_str_begin();
            cg_str_push_c('(');
            cg_str_push_s(cg_int_ct(g_ast_types[ot as i64].storage, true));
            cg_str_push_s(")(~(");
            cg_str_push_str(x);
            cg_str_push_s("))");
            return cg_str_end(off);
        }
        return x;
    }
    if k == NK_DOT {
        if (n.flags & NF_FLAG0) != 0 {
            let ox, ot = cg_gen_opt_ref(n.a);
            let ptr = cg_t();
            cg_b_ind(); cg_b_str(cg_ct0(ot)); cg_b_c(' '); cg_b_str(ptr); cg_b_s(" = "); cg_b_str(ox); cg_b_s(";\n");
            let et_sub = g_ast_types[et as i64].sub;
            let res_resz = cg_is_resz(et_sub);
            let res = cg_fixed_local(et, cg_t(), if res_resz { CgStr {} } else { cg_str_add("NULL") }, false, NO_ID);
            if res_resz { cg_b_ind(); cg_b_str(res); cg_b_s(" = (k_rref){ 0, 0 };\n"); }
            let oc_tmp = (g_tc_nflags[nid as i64] & TCNF_OPTCHAIN_TEMP) != 0;
            var tmp = CgStr {};
            if oc_tmp { tmp = cg_fixed_local(et_sub, cg_t(), CgStr {}, false, NO_ID); }
            cg_b_ind(); cg_b_s("if ("); cg_b_str(cg_opt_ptr(ptr, ot)); cg_b_s(" != NULL) {\n");
            g_cg_ind += 1;
            cg_push_sc(CG_SC_PLAIN);
            var base = CgLoc {};
            if g_ast_types[ot as i64].kind == TY_REF && cg_is_resz(g_ast_types[ot as i64].sub) {
                base = cg_fat_ref_loc(ptr, g_ast_types[ot as i64].sub);
            } else {
                base = CgLoc { s: ptr, t: ot, val: true };
                cg_deref_loc(base);
            }
            let mem = g_tc_nbi[nid as i64];
            if mem != B_NONE {
                let val = if g_ast_types[base.t as i64].kind == TY_ARRAY && mem == B_CAP {
                    cg_limited_cap(base)
                } else {
                    cg_parens(cg_array_view(base, false).len)
                };
                cg_b_ind(); cg_b_str(tmp); cg_b_s(" = "); cg_b_str(val); cg_b_s(";\n");
                cg_b_ind(); cg_b_str(res); cg_b_s(" = &"); cg_b_str(tmp); cg_b_s(";\n");
            } else {
                let fl = cg_field_loc_at(base, g_tc_naux[nid as i64] as i32);
                if oc_tmp {
                    let lv_s = cg_load_loc(fl, et_sub, n.fileidx, n.line);
                    cg_b_ind(); cg_b_str(tmp); cg_b_s(" = "); cg_b_str(lv_s); cg_b_s(";\n");
                    cg_b_ind(); cg_b_str(res); cg_b_s(" = &"); cg_b_str(tmp); cg_b_s(";\n");
                } else if g_ast_types[fl.t as i64].kind == TY_REF {
                    let lv_s = cg_load_loc(fl, et, n.fileidx, n.line);
                    cg_b_ind(); cg_b_str(res); cg_b_s(" = "); cg_b_str(lv_s); cg_b_s(";\n");
                } else if cg_is_resz(fl.t) {
                    if fl.hdr.len == 0 || fl.stk.len == 0 {
                        cg_fail(n.fileidx, n.line, "a reference to a resizable value nested in a variable-size prefix or an ADT payload is unsupported; reference the owning variable");
                    } else {
                        cg_b_ind(); cg_b_str(res); cg_b_s(" = (k_rref){ (k_rhdr *)&");
                        cg_b_str(fl.hdr); cg_b_s(", "); cg_b_str(fl.stk); cg_b_s(" };\n");
                    }
                } else {
                    cg_b_ind(); cg_b_str(res); cg_b_s(" = ");
                    if fl.val { cg_b_s("&("); cg_b_str(fl.s); cg_b_s(");\n"); }
                    else { cg_b_c('('); cg_b_str(cg_ct0(et)); cg_b_s(")("); cg_b_str(fl.s); cg_b_s(");\n"); }
                }
            }
            cg_pop_sc();
            g_cg_ind -= 1;
            cg_l1("}");
            return res;
        }
        if (g_tc_nflags[nid as i64] & TCNF_VARIANT_CONST) != 0 {
            let ei = g_tc_nsym[nid as i64];
            let vi = g_tc_naux[nid as i64];
            if g_ast_types[et as i64].kind == TY_ENUM && (g_ast_types[et as i64].flags & TYF_VARMODE) == 0 {
                let tv = cg_fixed_local(et, cg_t(), if cg_has_uninit_slots(et) { cg_str_add("{0}") } else { CgStr {} }, false, NO_ID);
                cg_b_ind(); cg_b_str(tv); cg_b_s(".tag = "); cg_b_str(cg_tag_const(ei, vi)); cg_b_s(";\n");
                return tv;
            }
            cg_fail(n.fileidx, n.line, "variant constant in a non-fixed context reached GenX");
            return CgStr {};
        }
        let mem = g_tc_nbi[nid as i64];
        if mem != B_NONE {
            var lv = cg_gen_loc(n.a);
            if g_ast_types[lv.t as i64].kind == TY_REF { cg_deref_loc(lv); }
            if g_ast_types[lv.t as i64].kind == TY_ARRAY && mem == B_CAP {
                return cg_limited_cap(lv);
            }
            return cg_parens(cg_array_view(lv, false).len);
        }
        let lv = cg_gen_loc(nid);
        return cg_load_loc(lv, et, n.fileidx, n.line);
    }
    if k == NK_INDEX {
        let lv = cg_gen_loc_now(nid);
        return cg_load_loc(lv, et, n.fileidx, n.line);
    }
    if k == NK_SLICEEXPR {
        let s = cg_gen_slice(nid, CgStr {});
        if !cg_is_static_limited(et) { return s; }
        let sl_ty = tc_slice_of(g_ast_types[et as i64].sub, n.fileidx, n.line, n.col, false);
        return cg_adapt_to_fixed(CgLoc { s: s, t: sl_ty, val: true }, et, n.fileidx, n.line);
    }
    if k == NK_ASCAST {
        let tt = et;
        let x = if cg_is_index_t(tt) && !cg_node_nobc(nid) {
            cg_index_type_check(cg_gen_pure(n.a), tt, n.fileidx, n.line)
        } else {
            cg_gen_x(n.a)
        };
        let st = tc_get_node_ty(n.a);
        let stt = g_ast_types[st as i64];
        let ttt = g_ast_types[tt as i64];
        let unchk = (n.flags & NF_FLAG0) != 0;
        let su64 = stt.kind == TY_INT && stt.storage == IS_U64;
        if ttt.kind == TY_INT {
            let sto = ttt.storage;
            let tct = cg_int_ct(sto, true);
            if stt.kind == TY_FLT {
                if unchk {
                    let off = cg_str_begin();
                    cg_str_push_c('('); cg_str_push_s(tct); cg_str_push_s(")k_f2iwrap(");
                    cg_str_push_str(x); cg_str_push_c(')');
                    return cg_str_end(off);
                }
                let f32s = if cg_is_f32(st) { "1" } else { "0" };
                if sto == IS_U64 {
                    let off = cg_str_begin();
                    cg_str_push_s("(uint64_t)K_F2U(");
                    cg_str_push_str(x); cg_str_push_s(", "); cg_str_push_s(f32s);
                    cg_str_push_s(", "); cg_str_push_str(cg_loc_args(n.fileidx, n.line));
                    cg_str_push_c(')');
                    return cg_str_end(off);
                }
                let lo, hi = bce_int_range(sto);
                let off = cg_str_begin();
                cg_str_push_c('('); cg_str_push_s(tct); cg_str_push_s(")K_F2I(");
                cg_str_push_str(x); cg_str_push_s(", "); cg_str_push_s(f32s);
                cg_str_push_s(", "); cg_str_push_str(cg_int_str(lo));
                cg_str_push_s(", "); cg_str_push_str(cg_int_str(hi));
                cg_str_push_s(", \""); cg_str_push_s(ast_int_storage_name(sto));
                cg_str_push_s("\", "); cg_str_push_str(cg_loc_args(n.fileidx, n.line));
                cg_str_push_c(')');
                return cg_str_end(off);
            }
            if unchk || cg_teq(st, tt) {
                let off = cg_str_begin();
                cg_str_push_c('('); cg_str_push_s(tct); cg_str_push_s(")(");
                cg_str_push_str(x); cg_str_push_c(')');
                return cg_str_end(off);
            }
            if su64 {
                if sto == IS_U64 { return cg_parens(x); }
                let _, hi = bce_int_range(sto);
                let off = cg_str_begin();
                cg_str_push_c('('); cg_str_push_s(tct); cg_str_push_s(")K_RANGE_U(");
                cg_str_push_str(x); cg_str_push_s(", "); cg_str_push_u64(hi as u64);
                cg_str_push_s("ULL, \""); cg_str_push_s(ast_int_storage_name(sto));
                cg_str_push_s("\", "); cg_str_push_str(cg_loc_args(n.fileidx, n.line));
                cg_str_push_c(')');
                return cg_str_end(off);
            }
            let slo, shi = bce_int_range(stt.storage);
            let lo, hi = bce_int_range(sto);
            if slo >= lo && shi <= hi {
                let off = cg_str_begin();
                cg_str_push_c('('); cg_str_push_s(tct); cg_str_push_s(")(");
                cg_str_push_str(x); cg_str_push_c(')');
                return cg_str_end(off);
            }
            let off = cg_str_begin();
            cg_str_push_c('('); cg_str_push_s(tct); cg_str_push_s(")K_RANGE((int64_t)(");
            cg_str_push_str(x); cg_str_push_s("), "); cg_str_push_str(cg_int_str(lo));
            cg_str_push_s(", "); cg_str_push_str(cg_int_str(hi));
            cg_str_push_s(", \""); cg_str_push_s(ast_int_storage_name(sto));
            cg_str_push_s("\", "); cg_str_push_str(cg_loc_args(n.fileidx, n.line));
            cg_str_push_c(')');
            return cg_str_end(off);
        }
        if ttt.storage == FS_F32 { return cg_cat_s_str_s("(float)(", x, ")"); }
        return cg_cat_s_str_s("(double)(", x, ")");
    }
    if k == NK_CALL {
        if n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_DOT && (g_ast_nodes[n.a as i64].flags & NF_FLAG0) != 0 {
            let dn = g_ast_nodes[n.a as i64];
            let ox, ot = cg_gen_opt_ref(dn.a);
            let ptr = cg_t();
            cg_b_ind(); cg_b_str(cg_ct0(ot)); cg_b_c(' '); cg_b_str(ptr); cg_b_s(" = "); cg_b_str(ox); cg_b_s(";\n");
            let bound_op = g_cg_tf_active && cg_task_operand_type(dn.a) != NO_ID;
            if bound_op { cg_tf_set_op_name(dn.a, ptr); }
            let isvoid = cg_is_void_t(et);
            let oc_tmp = (g_tc_nflags[nid as i64] & TCNF_OPTCHAIN_TEMP) != 0;
            var res = CgStr {};
            var tmp = CgStr {};
            if !isvoid {
                let et_sub = g_ast_types[et as i64].sub;
                let res_resz = cg_is_resz(et_sub);
                res = cg_fixed_local(et, cg_t(), if res_resz { CgStr {} } else { cg_str_add("NULL") }, false, NO_ID);
                if res_resz { cg_b_ind(); cg_b_str(res); cg_b_s(" = (k_rref){ 0, 0 };\n"); }
                if oc_tmp { tmp = cg_fixed_local(et_sub, cg_t(), CgStr {}, false, NO_ID); }
            }
            cg_b_ind(); cg_b_s("if ("); cg_b_str(cg_opt_ptr(ptr, ot)); cg_b_s(" != NULL) {\n");
            g_cg_ind += 1;
            cg_push_sc(CG_SC_PLAIN);
            let non_opt = tc_ref_to(g_ast_types[ot as i64].sub, dn.fileidx, dn.line, dn.col, false,
                                    (g_ast_types[ot as i64].flags & TYF_CONST) != 0);
            let rec_vid = g_tc_vars.len as u32;
            let opt_sp = ast_text_add("optrecv");
            g_tc_vars.push(TcVar { name: opt_sp, type_id: non_opt });
            cg_ensure_var_tables();
            g_cg_vname_ep[rec_vid as i64] = g_cg_fn_ep;
            g_cg_vname[rec_vid as i64] = ptr;
            let rec_nid = ast_new_node(AstNode {
                kind:    NK_IDENT,
                fileidx: dn.fileidx,
                line:    dn.line,
                col:     dn.col,
                text:    opt_sp,
            });
            tc_ensure_node_tables();
            cg_ensure_node_tables();
            g_tc_nsym[rec_nid as i64] = rec_vid;
            tc_set_node_ty(rec_nid, non_opt);

            let saved_obj = dn.a;
            let saved_et = et;
            let has_ci = bce_has_cinfo(nid);
            var saved_rt0 = NO_ID;
            var rt0_idx: i64 = -1;
            if has_ci {
                let ci = g_tc_calls[g_tc_naux[nid as i64] as i64];
                if ci.rettypes_len > 0 {
                    rt0_idx = ci.rettypes_off;
                    saved_rt0 = g_tc_type_ids[rt0_idx];
                }
            }
            g_ast_nodes[n.a as i64].a = rec_nid;
            g_ast_nodes[n.a as i64].flags = g_ast_nodes[n.a as i64].flags & (~NF_FLAG0);
            if !isvoid && oc_tmp {
                let sub = g_ast_types[et as i64].sub;
                g_tc_nty[nid as i64] = sub;
                if rt0_idx >= 0 { g_tc_type_ids[rt0_idx] = sub; }
            }
            if isvoid {
                cg_gen_any(nid, CgDst {});
            } else if oc_tmp {
                let val = cg_node_x(nid);
                cg_b_ind(); cg_b_str(tmp); cg_b_s(" = "); cg_b_str(val); cg_b_s(";\n");
                cg_b_ind(); cg_b_str(res); cg_b_s(" = &"); cg_b_str(tmp); cg_b_s(";\n");
            } else {
                let val = cg_node_x(nid);
                cg_b_ind(); cg_b_str(res); cg_b_s(" = "); cg_b_str(val); cg_b_s(";\n");
            }
            g_ast_nodes[n.a as i64].a = saved_obj;
            g_ast_nodes[n.a as i64].flags = g_ast_nodes[n.a as i64].flags | NF_FLAG0;
            g_tc_nty[nid as i64] = saved_et;
            if rt0_idx >= 0 { g_tc_type_ids[rt0_idx] = saved_rt0; }
            g_cg_vname_ep[rec_vid as i64] = 0;
            if bound_op { cg_tf_clear_op_name(saved_obj); }
            cg_pop_sc();
            g_cg_ind -= 1;
            cg_l1("}");
            return res;
        }
        if cg_adt_from(nid) != NO_ID { return cg_ctl_val_x(nid); }
        let rb = g_cg_b_str.len;
        cg_emit_call(nid, CgDst {}, g_cg_b_str);
        let cnt = g_cg_b_str.len - rb;
        if cnt == 0 { return CgStr {}; }
        let r0 = g_cg_b_str[rb];
        g_cg_b_str.pop_n(cnt);
        return cg_call_val0(nid, r0, NO_ID);
    }
    if k == NK_STRUCTLIT {
        let lit_act = cg_task_lit_enter(nid);
        defer { cg_task_lit_exit(lit_act); }
        let tv = cg_fixed_local(et, cg_t(), if cg_has_uninit_slots(et) { cg_str_add("{0}") } else { CgStr {} }, false, NO_ID);
        cg_struct_lit_at(nid, tv, false);
        return tv;
    }
    if k == NK_ARRAYLIT { return cg_gen_fixed_array_lit(nid); }
    if k == NK_BLOCK || k == NK_IFEXPR || k == NK_MATCHEXPR || k == NK_EARLYBLOCK ||
       k == NK_LOOPEXPR || k == NK_INLINEBLOCK {
        return cg_ctl_val_x(nid);
    }
    cg_fail(n.fileidx, n.line, "internal: statement or decl reached GenX");
    return CgStr {};
}

recursive fn cg_gen_x(nid: u32) -> CgStr {
    if cg_has_subst(nid) { return cg_get_subst(nid); }
    let n = g_ast_nodes[nid as i64];
    if cg_has_fill(nid) {
        let fl = cg_get_fill(nid);
        return cg_load_loc(fl, fl.t, n.fileidx, n.line);
    }
    // Auto-ref (`let r .= x`, `let r = nonfixed`, `arr.index_of(elem)`, ref call args)
    if nid < g_tc_nflags.len && (g_tc_nflags[nid as i64] & TCNF_AUTOREF) != 0 {
        let saved_ty = g_tc_nty[nid as i64];
        g_tc_nflags[nid as i64] = g_tc_nflags[nid as i64] & (~TCNF_AUTOREF);
        if saved_ty != NO_ID && g_ast_types[saved_ty as i64].kind == TY_REF {
            g_tc_nty[nid as i64] = g_ast_types[saved_ty as i64].sub;
        }
        let rv = cg_gen_ref_val(nid, n.fileidx, n.line);
        g_tc_nty[nid as i64] = saved_ty;
        g_tc_nflags[nid as i64] = g_tc_nflags[nid as i64] | TCNF_AUTOREF;
        return rv;
    }
    let tb_child, tb_erased = cg_task_box_of(nid);
    let is_own_call = n.kind == NK_CALL && bce_has_cinfo(nid) &&
                      (g_tc_calls[g_tc_naux[nid as i64] as i64].flags & CF_OWN_TASK) != 0;
    var x = CgStr {};
    if tb_child != NO_ID && !is_own_call {
        let saved = g_tc_nty[nid as i64];
        g_tc_nty[nid as i64] = g_tc_type_ids[g_tc_specs[tb_child as i64].argtypes_off as i64];
        x = cg_node_x(nid);
        g_tc_nty[nid as i64] = saved;
        x = cg_emit_box_task(tb_child, tb_erased, x);
    } else {
        x = cg_node_x(nid);
    }
    if cg_spills(nid) && !cg_is_c_name_str(x) {
        return cg_snapshot(tc_get_node_ty(nid), x);
    }
    return x;
}

// ---- cg_gen_any ------------------------------------------------------------

recursive fn cg_gen_any(nid: u32, d: CgDst) {
    let n = g_ast_nodes[nid as i64];
    let tb_child, _ = cg_task_box_of(nid);
    let is_own_call = n.kind == NK_CALL && bce_has_cinfo(nid) &&
                      (g_tc_calls[g_tc_naux[nid as i64] as i64].flags & CF_OWN_TASK) != 0;
    if cg_has_fill(nid) || (tb_child != NO_ID && !is_own_call) {
        cg_leaf_any(nid, d);
        return;
    }
    let k = n.kind;
    let et = tc_get_node_ty(nid);

    if k == NK_BLOCK {
        if (n.flags & NF_FLAG6) != 0 { return; }
        let first = cg_gen_inline_args(nid);
        cg_push_sc(CG_SC_PLAIN);
        cg_l1("{");
        g_cg_ind += 1;
        cg_gen_block_inner(nid, d, first, -1);
        cg_pop_sc();
        g_cg_ind -= 1;
        cg_l1("}");
        return;
    }
    if k == NK_IFEXPR {
        let flat = (n.flags & NF_FLAG0) != 0;
        let ta = if !flat && n.c != NO_ID { cg_leading_check(n.b) } else { NO_ID };
        let ea = if ta != NO_ID { cg_leading_check(n.c) } else { NO_ID };
        let hoist = ea != NO_ID && cg_same_check(ta, ea);
        var lbl = CgStr {};
        if !hoist && cg_branch_chain(n.a) {
            lbl = cg_lbl();
            cg_gen_branch(n.a, flat, lbl, -1);
        }
        var c = if lbl.len == 0 { cg_gen_truth(n.a) } else { CgStr {} };
        if flat {
            if lbl.len == 0 { cg_b_ind(); cg_b_s("if (!("); cg_b_str(c); cg_b_s(")) {\n"); }
            else { cg_l1("{"); }
            g_cg_ind += 1;
            cg_push_sc(CG_SC_PLAIN);
            if n.c != NO_ID {
                if g_ast_nodes[n.c as i64].kind == NK_BLOCK { cg_gen_block_inner(n.c, d, 0, -1); }
                else { cg_gen_any(n.c, d); }
            }
            cg_clear_top_scope_cleanups();
            cg_pop_sc();
            g_cg_ind -= 1;
            cg_l1("}");
            if lbl.len > 0 { cg_b_ind(); cg_b_str(lbl); cg_b_s(":;\n"); }
            cg_push_sc(CG_SC_PLAIN);
            cg_gen_block_inner(n.b, d, 0, -1);
            cg_pop_sc();
            g_cg_termjump = false;
            return;
        }
        var old_ta: u8 = 0;
        var old_ea: u8 = 0;
        if hoist {
            let ct = cg_t();
            cg_b_ind(); cg_b_s("uint8_t "); cg_b_str(ct); cg_b_s(" = (uint8_t)("); cg_b_str(c); cg_b_s(");\n");
            c = ct;
            cg_emit_hoisted_check(ta, ea, c);
            while g_bce_nobc.len <= ta || g_bce_nobc.len <= ea { g_bce_nobc.push(0); }
            old_ta = g_bce_nobc[ta as i64];
            old_ea = g_bce_nobc[ea as i64];
            g_bce_nobc[ta as i64] = 1;
            g_bce_nobc[ea as i64] = 1;
        }
        if lbl.len == 0 { cg_b_ind(); cg_b_s("if ("); cg_b_str(c); cg_b_s(") {\n"); }
        else { cg_l1("{"); }
        g_cg_ind += 1;
        cg_push_sc(CG_SC_PLAIN);
        cg_gen_block_inner(n.b, d, 0, -1);
        cg_pop_sc();
        g_cg_ind -= 1;
        if n.c != NO_ID {
            var endlbl = CgStr {};
            if lbl.len == 0 {
                cg_l1("} else {");
            } else {
                endlbl = cg_lbl();
                cg_l1("}");
                cg_b_ind(); cg_b_s("goto "); cg_b_str(endlbl); cg_b_s(";\n");
                cg_b_ind(); cg_b_str(lbl); cg_b_s(":;\n");
                cg_l1("{");
            }
            g_cg_ind += 1;
            cg_push_sc(CG_SC_PLAIN);
            if g_ast_nodes[n.c as i64].kind == NK_BLOCK { cg_gen_block_inner(n.c, d, 0, -1); }
            else { cg_gen_any(n.c, d); }
            cg_pop_sc();
            g_cg_ind -= 1;
            cg_l1("}");
            if endlbl.len > 0 { cg_b_ind(); cg_b_str(endlbl); cg_b_s(":;\n"); }
        } else {
            cg_l1("}");
            if lbl.len > 0 { cg_b_ind(); cg_b_str(lbl); cg_b_s(":;\n"); }
        }
        g_cg_termjump = false;
        if hoist {
            g_bce_nobc[ta as i64] = old_ta;
            g_bce_nobc[ea as i64] = old_ea;
        }
        return;
    }
    if k == NK_MATCHEXPR {
        let st = tc_get_node_ty(n.a);
        var enumtype = NO_ID;
        var isref = false;
        if g_ast_types[st as i64].kind == TY_REF && g_ast_types[g_ast_types[st as i64].sub as i64].kind == TY_ENUM {
            enumtype = g_ast_types[st as i64].sub;
            isref = true;
        } else if g_ast_types[st as i64].kind == TY_ENUM {
            enumtype = st;
        }
        if enumtype == NO_ID {
            let vt_m = tc_load_type(cg_operand_t(st));
            let x_raw = if st != vt_m { cg_snapshot(vt_m, cg_gen_xd(n.a, vt_m)) } else { cg_gen_pure(n.a) };
            let sct = cg_ct0(vt_m);
            let xs = cg_cast_expr(sct, x_raw);
            var first = true;
            var ai: u32 = 0;
            while ai < n.c {
                let arm_idx = n.b + ai;
                let arm = g_ast_arms[arm_idx as i64];
                if arm.is_wildcard {
                    cg_l1(if first { "{" } else { "} else {" });
                } else {
                    let roff = g_tc_arm_rng_off[arm_idx as i64];
                    let rlen = g_tc_arm_rng_len[arm_idx as i64];
                    let sev = rlen > 1;
                    cg_b_ind();
                    if !first { cg_b_s("} else "); }
                    cg_b_s("if (");
                    var ri: u32 = 0;
                    while ri < rlen {
                        let mr = g_tc_arm_ranges[(roff + ri) as i64];
                        if ri > 0 { cg_b_s(" || "); }
                        if mr.hi == mr.lo {
                            cg_b_str(xs); cg_b_s(" == ("); cg_b_str(sct); cg_b_c(')'); cg_b_str(cg_int_str(mr.lo));
                        } else {
                            if sev { cg_b_c('('); }
                            cg_b_str(xs); cg_b_s(" >= ("); cg_b_str(sct); cg_b_c(')'); cg_b_str(cg_int_str(mr.lo));
                            cg_b_s(" && ");
                            cg_b_str(xs); cg_b_s(" <= ("); cg_b_str(sct); cg_b_c(')'); cg_b_str(cg_int_str(mr.hi));
                            if sev { cg_b_c(')'); }
                        }
                        ri += 1;
                    }
                    cg_b_s(") {\n");
                }
                first = false;
                g_cg_ind += 1;
                cg_push_sc(CG_SC_PLAIN);
                cg_gen_any(arm.body, d);
                cg_pop_sc();
                g_cg_ind -= 1;
                ai += 1;
            }
            cg_l1("}");
            g_cg_termjump = false;
            return;
        }
        let varmode = (g_ast_types[enumtype as i64].flags & TYF_VARMODE) != 0;
        let ei = cg_ei_of(enumtype);
        let ein = g_tc_einsts[ei as i64];
        let en = g_ast_enums[ein.en_id as i64];
        let ts = cg_tag_size(ein.en_id);
        var p = CgStr {};
        var sv = CgStr {};
        var tag = CgStr {};
        if varmode || isref {
            if cg_is_resz(enumtype) {
                var lv = cg_gen_loc(n.a);
                if g_ast_types[lv.t as i64].kind == TY_REF { cg_deref_loc(lv); }
                p = lv.s;
            } else if isref {
                let x = cg_gen_pure(n.a);
                p = if varmode { x } else { cg_cat_s_str_s("((uint8_t *)", x, ")") };
            } else {
                p = cg_gen_ptr(n.a);
            }
            if varmode {
                let off = cg_str_begin();
                cg_str_push_s("*(");
                cg_str_push_s(cg_int_ct(cg_tag_store(ein.en_id), true));
                cg_str_push_s(" *)");
                cg_str_push_str(p);
                tag = cg_str_end(off);
            } else {
                let off = cg_str_begin();
                cg_str_push_s("((");
                cg_str_push_str(cg_ct0(enumtype));
                cg_str_push_s(" *)");
                cg_str_push_str(p);
                cg_str_push_s(")->tag");
                tag = cg_str_end(off);
            }
        } else {
            sv = cg_gen_x(n.a);
            if !cg_is_c_name_str(sv) { sv = cg_snapshot(st, sv); }
            tag = cg_cat_sc(sv, ".tag");
        }
        cg_b_ind(); cg_b_s("switch ("); cg_b_str(tag); cg_b_s(") {\n");
        var haswild = false;
        var ai: u32 = 0;
        while ai < n.c {
            let arm_idx = n.b + ai;
            let arm = g_ast_arms[arm_idx as i64];
            if arm.is_wildcard {
                haswild = true;
                cg_l1("default: {");
            } else {
                cg_b_ind();
                var j: u32 = 0;
                while j < arm.items_len {
                    let pi = g_ast_patitems[(arm.items_off + j) as i64];
                    let vi = g_tc_naux[pi.lo as i64];
                    cg_b_s("case ");
                    cg_b_str(cg_tag_const(ei, vi));
                    cg_b_s(": ");
                    j += 1;
                }
                cg_b_s("{\n");
            }
            g_cg_ind += 1;
            cg_push_sc(CG_SC_PLAIN);
            let binder = if arm_idx < g_tc_arm_binder.len { g_tc_arm_binder[arm_idx as i64] } else { NO_ID };
            if binder != NO_ID {
                let vi = g_tc_naux[g_ast_patitems[arm.items_off as i64].lo as i64];
                let vdecl = g_ast_variants[(en.vars_off + vi) as i64];
                let vt = cg_variant_type(enumtype, vi);
                var bn = cg_local_name(binder);
                var payload = CgStr {};
                if varmode {
                    payload = cg_cat_sc(cg_cat_str_s_i(cg_cat_ss("(", p), " + ", ts), ")");
                } else if isref {
                    let off = cg_str_begin();
                    cg_str_push_s("((uint8_t *)&((");
                    cg_str_push_str(cg_ct0(enumtype));
                    cg_str_push_s(" *)");
                    cg_str_push_str(p);
                    cg_str_push_s(")->u.v_");
                    cg_str_push_str(cg_sanitize_ast(vdecl.name));
                    cg_str_push_c(')');
                    payload = cg_str_end(off);
                }
                if arm.byref {
                    if cg_is_bytes_t(vt) {
                        cg_b_ind(); cg_b_s("uint8_t *"); cg_b_str(bn); cg_b_s(" = "); cg_b_str(payload); cg_b_s(";\n");
                    } else {
                        // The storage cache strips varmode, but comparisons use the binder's payload type.
                        var pt = vt;
                        if varmode {
                            let bound = g_ast_types[g_tc_vars[binder as i64].type_id as i64];
                            if bound.kind == TY_REF {
                                let bt = g_ast_types[bound.sub as i64];
                                if bt.kind == TY_VARIANT && bt.variant_idx == vi && cg_ei_var(bound.sub) == ei &&
                                   !cg_is_bytes_t(bound.sub) {
                                    pt = bound.sub;
                                }
                            }
                        }
                        let vct = cg_ct0(pt);
                        cg_b_ind(); cg_b_str(vct); cg_b_s(" *"); cg_b_str(bn);
                        cg_b_s(" = ("); cg_b_str(vct); cg_b_s(" *)("); cg_b_str(payload); cg_b_s(");\n");
                    }
                } else if cg_is_bytes_t(vt) {
                    let stk = cg_alloc_stk(true);
                    cg_b_ind(); cg_b_s("uint8_t *"); cg_b_str(bn); cg_b_s(" = "); cg_b_str(cg_top(stk)); cg_b_s(";\n");
                    cg_save_base(true, stk, bn, binder, false);
                    g_cg_vstk_ep[binder as i64] = g_cg_fn_ep;
                    g_cg_vstk[binder as i64] = stk;
                    let sz = cg_t();
                    cg_b_ind(); cg_b_s("int64_t "); cg_b_str(sz); cg_b_s(" = "); cg_b_str(cg_size_x(vt, payload)); cg_b_s(";\n");
                    cg_room(stk, sz);
                    cg_b_ind(); cg_b_s("K_MEMCPY("); cg_b_str(cg_top(stk)); cg_b_s(", ");
                    cg_b_str(payload); cg_b_s(", (size_t)"); cg_b_str(sz); cg_b_s(");\n");
                    cg_bump(stk, sz);
                } else if cg_empty_layout(vdecl.fields_off, vdecl.fields_len) {
                    bn = cg_fixed_local(vt, bn, cg_str_add("{0}"), false, binder);
                } else if payload.len > 0 {
                    bn = cg_fixed_local(vt, bn, CgStr {}, true, binder);
                    cg_b_ind(); cg_b_s("K_MEMCPY(&"); cg_b_str(bn); cg_b_s(", ");
                    cg_b_str(payload); cg_b_s(", sizeof("); cg_b_str(bn); cg_b_s("));\n");
                } else {
                    bn = cg_fixed_local(vt, bn, cg_cat_str_s_str(sv, ".u.v_", cg_sanitize_ast(vdecl.name)), true, binder);
                }
                g_cg_vname_ep[binder as i64] = g_cg_fn_ep;
                g_cg_vname[binder as i64] = bn;
            }
            cg_gen_any(arm.body, d);
            cg_pop_sc();
            g_cg_ind -= 1;
            cg_l1("} break;");
            ai += 1;
        }
        if !haswild {
            cg_b_ind(); cg_b_s("default: K_UNREACHABLE("); cg_b_str(cg_loc_args(n.fileidx, n.line)); cg_b_s(");\n");
        }
        cg_l1("}");
        g_cg_termjump = false;
        return;
    }
    if k == NK_EARLYBLOCK {
        cg_push_sc(CG_SC_BLOCK);
        let si = g_cg_cscopes.len - 1;
        g_cg_cscopes[si].brklbl = cg_lbl();
        cg_l1("{");
        g_cg_ind += 1;
        cg_enter_dst(si, d);
        cg_gen_block_inner(n.a, d, 0, -1);
        let brk = g_cg_cscopes[si].usedbrk;
        let lbl = g_cg_cscopes[si].brklbl;
        cg_pop_sc();
        g_cg_ind -= 1;
        cg_l1("}");
        if brk { cg_b_ind(); cg_b_str(lbl); cg_b_s(":;\n"); }
        g_cg_termjump = false;
        return;
    }
    if k == NK_LOOPEXPR {
        let vm = cg_view_scope_enter(nid);
        let lp = cg_open_loop(n.a, NO_ID, NO_ID, NO_ID, d);
        cg_begin_loop_header(n.a, CgStr {});
        cg_finish_loop_body(lp, n.a, NO_ID, 0);
        cg_view_scope_exit(vm);
        return;
    }
    if k == NK_INLINEBLOCK {
        let from = cg_adt_from(nid);
        if from != NO_ID {
            cg_gen_adt_adapted(from, et, d, n.fileidx, n.line, nid, 1);
            return;
        }
        var rt = NO_ID;
        if n.b != NO_ID && g_tc_specs[n.b as i64].rets_len == 1 {
            rt = g_tc_type_ids[g_tc_specs[n.b as i64].rets_off as i64];
        }
        let want = if d.t != NO_ID { d.t } else { et };
        let ib_need_adapt = d.k != DK_DISCARD && rt != NO_ID && g_ast_types[rt as i64].kind == TY_ARRAY &&
                            want != NO_ID &&
                            (g_ast_types[want as i64].kind == TY_SLICE ||
                             (g_ast_types[want as i64].kind == TY_ARRAY && !cg_teq(rt, want) &&
                              (cg_is_fix(rt) || cg_is_fix(want))));
        if ib_need_adapt {
            var lv = CgLoc {};
            if cg_is_resz(rt) {
                let h, stk = cg_rz_temp(rt);
                cg_emit_inline_block_body(nid, CgDst { k: DK_STACK, s: stk, t: rt, lenlv: cg_rz_len_lv(rt, h) });
                lv = cg_rz_temp_loc(rt, h, stk);
            } else if cg_is_bytes_t(rt) {
                let base, stk = cg_bytes_temp();
                cg_emit_inline_block_body(nid, CgDst { k: DK_STACK, s: stk, t: rt });
                lv = cg_bytes_loc(base, rt, CgLoc {});
            } else {
                let tv = cg_fixed_local(rt, cg_t(), CgStr {}, false, NO_ID);
                cg_emit_inline_block_body(nid, CgDst { k: DK_LVALUE, s: tv, t: rt });
                lv = CgLoc { s: tv, t: rt, val: true };
            }
            if d.k == DK_STACK && cg_is_bytes_t(want) {
                cg_construct_from_loc(lv, want, d.s, d.lenlv, n.fileidx, n.line);
            } else {
                let x = cg_load_loc(lv, want, n.fileidx, n.line);
                if d.k == DK_LVALUE {
                    cg_b_ind(); cg_b_str(d.s); cg_b_s(" = "); cg_b_str(x); cg_b_s(";\n");
                } else {
                    cg_emit_val_store(d.s, want, x);
                }
            }
            return;
        }
        cg_emit_inline_block_body(nid, d);
        return;
    }
    if k == NK_CALL {
        if n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_DOT && (g_ast_nodes[n.a as i64].flags & NF_FLAG0) != 0 {
            if cg_is_void_t(et) { let _ = cg_node_x(nid); return; }
            cg_leaf_any(nid, d);
            return;
        }
        if d.k == DK_STACK {
            cg_gen_construct(nid, d.s, d.t, d.lenlv);
            return;
        }
        let from = cg_adt_from(nid);
        if from != NO_ID {
            cg_gen_adt_adapted(from, et, d, n.fileidx, n.line, nid, 0);
            return;
        }
        if d.k == DK_LVALUE && !d.pool && cg_gen_into_limited(nid, d.t, d.s, true) { return; }
        if d.k == DK_LVALUE && cg_adapts_to_limited(nid, d.t) {
            cg_leaf_any(nid, d);
            return;
        }
        let rb = g_cg_b_str.len;
        cg_emit_call(nid, d, g_cg_b_str);
        let rcnt = g_cg_b_str.len - rb;
        if rcnt > 0 {
            let ret0 = g_cg_b_str[rb];
            g_cg_b_str.pop_n(rcnt);
            if !cg_is_void_t(et) && (!cg_is_bytes_t(et) || cg_is_varint_t(et) || g_ast_types[et as i64].kind == TY_REF) {
                let r0 = cg_call_val0(nid, ret0, d.t);
                if d.k == DK_LVALUE && d.t != NO_ID && tc_is_rel_ref(d.t) {
                    cg_emit_rel_store_at(cg_cat_ss("(uint8_t *)&", d.s), d.t, r0, n.fileidx, n.line, false, CgRelFacts {});
                } else if d.k == DK_LVALUE && !cg_str_eq(r0, d.s) {
                    cg_b_ind(); cg_b_str(d.s); cg_b_s(" = "); cg_b_str(r0); cg_b_s(";\n");
                }
            }
        }
        return;
    }
    if k == NK_UNARY {
        if d.k == DK_LVALUE && n.op == TK_MINUS && et != NO_ID &&
           (g_ast_types[et as i64].kind == TY_STRUCT || g_ast_types[et as i64].kind == TY_ARRAY) {
            cg_gen_elemwise_neg_into(et, n.fileidx, n.line, cg_gen_val(n.a), d.s);
            return;
        }
        cg_leaf_any(nid, d);
        return;
    }
    if k == NK_BINARY {
        if n.op != TK_QQUESTION && d.k == DK_LVALUE && et != NO_ID &&
           (g_ast_types[et as i64].kind == TY_STRUCT || g_ast_types[et as i64].kind == TY_ARRAY) {
            let l, r = cg_elemwise_operands(nid);
            let ek = g_ast_types[et as i64].kind;
            cg_gen_elemwise_into(et, n.op, n.fileidx, n.line, l, r, d.s,
                                 g_ast_types[cg_operand_t(tc_get_node_ty(n.a)) as i64].kind != ek,
                                 g_ast_types[cg_operand_t(tc_get_node_ty(n.b)) as i64].kind != ek);
            return;
        }
        cg_leaf_any(nid, d);
        return;
    }
    if k == NK_SLICEEXPR {
        if d.k == DK_LVALUE && !d.pool && d.t != NO_ID &&
           g_ast_types[d.t as i64].kind == TY_SLICE && g_ast_types[et as i64].kind == TY_SLICE {
            if cg_str_eq(cg_ct0(d.t), cg_ct0(et)) && cg_is_c_name_str(d.s) {
                let _ = cg_gen_slice(nid, d.s);
                return;
            }
        }
        cg_leaf_any(nid, d);
        return;
    }
    if k == NK_INTLIT || k == NK_FLTLIT || k == NK_BOOLLIT || k == NK_STRLIT || k == NK_NULLLIT ||
       k == NK_IDENT || k == NK_ARRAYLIT || k == NK_STRUCTLIT || k == NK_DOT || k == NK_INDEX ||
       k == NK_ASCAST || k == NK_RANGEEXPR {
        cg_leaf_any(nid, d);
        return;
    }
    if k == NK_WHILE || k == NK_FORLOOP || k == NK_RETURN || k == NK_BREAK || k == NK_CONTINUE ||
       k == NK_DEFER || k == NK_VARDECL || k == NK_ASSIGN || k == NK_INCDEC || k == NK_FNDECL {
        cg_gen_stmt2(nid);
        return;
    }
    cg_fail(n.fileidx, n.line, "internal: unexpected node in GenAny");
}

// ---- cg_gen_stmt2 ----------------------------------------------------------

recursive fn cg_gen_stmt2(nid: u32) {
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;

    if k == NK_VARDECL {
        if (n.flags & NF_FLAG6) != 0 { return; }
        let vd = g_ast_vardecls[n.b as i64];
        let byref = (n.flags & NF_FLAG0) != 0;
        let inline_arg = (g_tc_nflags[nid as i64] & TCNF_INLINE_ARG) != 0;
        if vd.destruct_len > 0 {
            let voff = g_tc_naux[nid as i64];
            var need_addr = byref;
            var i: u32 = 0;
            while i < vd.destruct_len {
                let dvid = g_tc_var_ids[(voff + i) as i64];
                let dty = g_tc_vars[dvid as i64].type_id;
                if g_ast_types[dty as i64].kind == TY_REF && (byref || !cg_is_fix(g_ast_types[dty as i64].sub)) {
                    need_addr = true;
                }
                i += 1;
            }
            let init0 = g_ast_node_ids[vd.inits_off as i64];
            var st = tc_get_node_ty(init0);
            let init_is_ref = g_ast_types[st as i64].kind == TY_REF;
            if init_is_ref { st = g_ast_types[st as i64].sub; }
            var base = CgLoc {};
            if need_addr || !cg_is_fix(st) {
                base = cg_gen_loc(init0);
                if g_ast_types[base.t as i64].kind == TY_REF { cg_deref_loc(base); }
                if base.val {
                    let p = cg_t();
                    cg_b_ind(); cg_b_str(cg_ct0(base.t)); cg_b_s(" *"); cg_b_str(p);
                    cg_b_s(" = &("); cg_b_str(base.s); cg_b_s(");\n");
                    base.s = cg_deref_expr(p);
                } else if !cg_is_resz(base.t) {
                    cg_pin_loc(base);
                }
            } else if init_is_ref {
                let rp = cg_t();
                let rv = cg_gen_x(init0);
                cg_b_ind(); cg_b_str(cg_ct0(tc_get_node_ty(init0))); cg_b_c(' ');
                cg_b_str(rp); cg_b_s(" = "); cg_b_str(rv); cg_b_s(";\n");
                base = CgLoc { s: cg_deref_expr(rp), t: st, val: true };
            } else {
                let tmp = cg_fixed_local(st, cg_t(), CgStr {}, false, NO_ID);
                cg_gen_any(init0, CgDst { k: DK_LVALUE, s: tmp, t: st });
                base = CgLoc { s: tmp, t: st, val: true };
            }
            let st_sub = g_ast_types[st as i64].sub;
            i = 0;
            while i < vd.destruct_len {
                let dvid = g_tc_var_ids[(voff + i) as i64];
                let dty = g_tc_vars[dvid as i64].type_id;
                var name = cg_local_name(dvid);
                g_cg_vname_ep[dvid as i64] = g_cg_fn_ep;
                g_cg_vname[dvid as i64] = name;
                let fname_sp = g_ast_spans[(vd.destruct_off + i) as i64];
                var fi: i32 = -1;
                let st_d = g_ast_structs[st_sub as i64];
                var f_j: u32 = 0;
                while f_j < st_d.fields_len {
                    let f = g_ast_fields[(st_d.fields_off + f_j) as i64];
                    if !f.is_pad && ast_span_eq(f.name, fname_sp) { fi = f_j as i32; break; }
                    f_j += 1;
                }
                let fl = cg_field_loc_at(base, fi);
                if g_ast_types[dty as i64].kind == TY_REF && (byref || g_ast_types[fl.t as i64].kind != TY_REF) {
                    var rval = CgStr {};
                    if g_ast_types[fl.t as i64].kind == TY_REF {
                        rval = if fl.val { cg_cat_s_str_s("&(", fl.s, ")") } else { fl.s };
                    } else if cg_is_resz(fl.t) {
                        if fl.hdr.len == 0 || fl.stk.len == 0 {
                            cg_fail(n.fileidx, n.line, "a reference to a resizable value nested in a variable-size prefix or an ADT payload is unsupported; reference the owning variable");
                        } else {
                            let off = cg_str_begin();
                            cg_str_push_s("((k_rref){ (k_rhdr *)&");
                            cg_str_push_str(fl.hdr); cg_str_push_s(", ");
                            cg_str_push_str(fl.stk); cg_str_push_s(" })");
                            rval = cg_str_end(off);
                        }
                    } else {
                        rval = if fl.val { cg_cat_s_str_s("&(", fl.s, ")") } else { fl.s };
                    }
                    cg_b_ind(); cg_b_str(cg_var_ct(dvid)); cg_b_c(' '); cg_b_str(name);
                    cg_b_s(" = "); cg_b_str(rval); cg_b_s(";\n");
                } else {
                    name = cg_fixed_local(dty, name, cg_load_loc(fl, dty, n.fileidx, n.line), true, dvid);
                    g_cg_vname_ep[dvid as i64] = g_cg_fn_ep;
                    g_cg_vname[dvid as i64] = name;
                }
                i += 1;
            }
            return;
        }
        if vd.names_len > 1 && vd.inits_len == 1 {
            let c_nid = g_ast_node_ids[vd.inits_off as i64];
            let voff = g_tc_naux[nid as i64];
            let db = g_cg_b_dst.len;
            var i: u32 = 0;
            while i < vd.names_len {
                let dvid = g_tc_var_ids[(voff + i) as i64];
                let dvd = g_tc_vars[dvid as i64];
                if (dvd.flags & VF_TASK_PINNED) != 0 {
                    g_cg_b_dst.push(cg_fresh_lv(cg_bind_pinned_task_local(dvid, true), dvd.type_id));
                } else if cg_is_resz(dvd.type_id) || cg_is_bytes_t(dvd.type_id) {
                    g_cg_b_dst.push(cg_decl_stack_local(dvid, true));
                } else {
                    let nm = cg_fixed_local(dvd.type_id, cg_local_name(dvid), CgStr {}, true, dvid);
                    g_cg_vname_ep[dvid as i64] = g_cg_fn_ep;
                    g_cg_vname[dvid as i64] = nm;
                    g_cg_b_dst.push(CgDst { k: DK_LVALUE, s: nm, t: dvd.type_id });
                }
                i += 1;
            }
            i = 0;
            while i < vd.names_len { cg_set_initializing_saves(g_tc_var_ids[(voff + i) as i64], true); i += 1; }
            cg_emit_call_into(c_nid, db, vd.names_len);
            i = 0;
            while i < vd.names_len { cg_set_initializing_saves(g_tc_var_ids[(voff + i) as i64], false); i += 1; }
            g_cg_b_dst.pop_n(vd.names_len as i64);
            return;
        }
        let dcnt = bce_vardecl_def_count(nid);
        var i: u32 = 0;
        while i < dcnt {
            let dvid = bce_vardecl_def_at(nid, i);
            let init = if i < vd.inits_len { g_ast_node_ids[(vd.inits_off + i) as i64] } else { NO_ID };
            cg_bind_local(dvid, init, !inline_arg);
            i += 1;
        }
        return;
    }
    if k == NK_ASSIGN {
        let pointee = (g_tc_nflags[nid as i64] & TCNF_ASSIGN_POINTEE) != 0;
        let tp = (g_tc_nflags[nid as i64] & TCNF_TASK_PLACE) != 0;
        let quiet = n.op == TK_ASSIGN && !pointee && cg_quiet_value(n.b) && !cg_has_stmts(n.a);
        var lv = if !tp && (quiet || !cg_stable_dest(n.a)) { cg_gen_loc_now(n.a) } else { cg_gen_loc(n.a) };
        if pointee { cg_deref_loc(lv); }
        if lv.val {
            if !tp && !quiet && (lv.viaref || lv.ispref || !cg_stable_dest(n.a)) {
                let p = cg_t();
                let pct = if lv.ispref { cg_str_add("k_pref") } else { cg_ct0(lv.t) };
                cg_b_ind(); cg_b_str(pct); cg_b_s(" *"); cg_b_str(p); cg_b_s(" = &("); cg_b_str(lv.s); cg_b_s(");\n");
                lv.s = cg_deref_expr(p);
            }
        } else if !cg_is_resz(lv.t) {
            let p = cg_t();
            cg_b_ind(); cg_b_s("uint8_t *"); cg_b_str(p); cg_b_s(" = "); cg_b_str(lv.s); cg_b_s(";\n");
            lv.s = p;
        } else if lv.viaref && lv.lenlv.len > 0 {
            let p = cg_t();
            cg_b_ind(); cg_b_s("k_i64 *"); cg_b_str(p); cg_b_s(" = &("); cg_b_str(lv.lenlv); cg_b_s(");\n");
            lv.lenlv = cg_deref_expr(p);
        }
        if lv.viaref && cg_is_resz(lv.t) && lv.stk.len > 0 && !cg_cacheable_stk(lv.stk) {
            let s = cg_t();
            cg_b_ind(); cg_b_s("k_stack *"); cg_b_str(s); cg_b_s(" = "); cg_b_str(lv.stk); cg_b_s(";\n");
            lv.stk = s;
        }
        if n.op == TK_DOTASSIGN { cg_gen_rebind(nid, lv); return; }
        if n.op != TK_ASSIGN {
            let old = if cg_task_operand_type(n.a) != NO_ID { cg_save_task_operand(n.a, lv.s) }
                      else if cg_has_stmts(n.b) { cg_snapshot(lv.t, lv.s) }
                      else { lv.s };
            let ltk = g_ast_types[lv.t as i64].kind;
            if ltk == TY_STRUCT || ltk == TY_ARRAY {
                let r = cg_gen_pure_val(n.b);
                cg_gen_elemwise_into(lv.t, n.op, n.fileidx, n.line, old, r, lv.s, false,
                                     g_ast_types[cg_operand_t(tc_get_node_ty(n.b)) as i64].kind != ltk);
                return;
            }
            let r = cg_gen_x(n.b);
            let ok_dv, dv = cg_as_division(nid);
            var expr = CgStr {};
            if ok_dv {
                let ok_mg, mg_idx = cg_divmagic_lookup(dv);
                if ok_mg {
                    let plain = if g_cg_divmagic_vals[mg_idx].zeronone { CgStr {} }
                                else { cg_arith_x(n.op, lv.t, old, r, n.fileidx, n.line, false, old, cg_parens(r)) };
                    expr = cg_fixed_div_emit(dv, mg_idx, old, plain, n.fileidx, n.line);
                } else {
                    expr = cg_arith_x(n.op, lv.t, old, r, n.fileidx, n.line, false, old, cg_parens(r));
                }
            } else {
                expr = cg_arith_x(n.op, lv.t, old, r, n.fileidx, n.line, false, old, cg_parens(r));
            }
            cg_b_ind(); cg_b_str(lv.s); cg_b_s(" = "); cg_b_str(expr); cg_b_s(";\n");
            return;
        }
        let t = lv.t;
        if tc_is_rel_ref(t) { cg_gen_rel_assign(lv, n.a, n.b, n.fileidx, n.line); return; }
        if cg_is_resz(t) {
            cg_check_task_array_shrink(lv, n.fileidx, n.line, CgStr {});
            if cg_is_frame_obj(t) && lv.val {
                cg_b_ind(); cg_b_str(cg_top_w(lv.stk)); cg_b_s(" = ");
                cg_b_str(cg_fo_tail_hdr(t, lv.s)); cg_b_s(".base;\n");
                cg_gen_construct(n.b, lv.stk, lv.t, lv.s);
                return;
            }
            cg_b_ind(); cg_b_str(cg_top_w(lv.stk)); cg_b_s(" = "); cg_b_str(lv.s); cg_b_s(";\n");
            if cg_is_frame_obj(t) { cg_gen_fo_as_bytes(n.b, lv.stk, t, lv.lenlv); }
            else { cg_gen_construct(n.b, lv.stk, lv.t, lv.lenlv); }
            return;
        }
        if !lv.val {
            let src, _ = cg_gen_ptr_stk(n.b);
            let nn = cg_t();
            cg_b_ind(); cg_b_s("int64_t "); cg_b_str(nn); cg_b_s(" = (int64_t)*(k_u32 *)(");
            cg_b_str(src); cg_b_s(" + 4);\n");
            cg_b_ind(); cg_b_s("if ("); cg_b_str(nn); cg_b_s(" > "); cg_b_str(cg_limited_cap(lv));
            cg_b_s(") k_abort(K_E_CAPACITY, "); cg_b_str(cg_loc_args(n.fileidx, n.line)); cg_b_s(");\n");
            cg_check_task_array_shrink(lv, n.fileidx, n.line, CgStr {});
            cg_b_ind(); cg_b_s("*(k_u32 *)(("); cg_b_str(lv.s); cg_b_s(") + 4) = (uint32_t)");
            cg_b_str(nn); cg_b_s(";\n");
            cg_b_ind(); cg_b_s("K_MEMCPY(("); cg_b_str(lv.s); cg_b_s(") + 8, ");
            cg_b_str(src); cg_b_s(" + 8, (size_t)("); cg_b_str(nn); cg_b_s(" * ");
            cg_b_i64(cg_fixed_size(g_ast_types[t as i64].sub)); cg_b_s("));\n");
            return;
        }
        if g_tc_has_task_loans && cg_has_inline_task_array(t) {
            if cg_has_rel_ref(t) {
                cg_check_task_fixed_replacement(lv, n.fileidx, n.line);
                cg_gen_any(n.b, CgDst { k: DK_LVALUE, s: lv.s, t: t });
            } else {
                let val = cg_gen_xd(n.b, t);
                cg_check_task_fixed_replacement(lv, n.fileidx, n.line);
                cg_b_ind(); cg_b_str(lv.s); cg_b_s(" = "); cg_b_str(val); cg_b_s(";\n");
            }
            return;
        }
        if cg_task_holder_write(t) && !cg_has_rel_ref(t) {
            let val = cg_snapshot(t, cg_gen_xd(n.b, t));
            cg_check_task_holder_write_loc(lv, n.fileidx, n.line);
            cg_b_ind(); cg_b_str(lv.s); cg_b_s(" = "); cg_b_str(val); cg_b_s(";\n");
            return;
        }
        if g_ast_nodes[n.b as i64].kind == NK_IDENT && !lv.ispref && cg_whole_store(t) &&
           (g_ast_types[t as i64].kind != TY_ARRAY || g_ast_types[t as i64].akind == AK_FIXED) {
            let x = cg_gen_xd(n.b, t);
            if cg_is_c_name_str(x) { cg_store_whole(cg_cat_ss("&", lv.s), t, x); }
            else { cg_b_ind(); cg_b_str(lv.s); cg_b_s(" = "); cg_b_str(x); cg_b_s(";\n"); }
            return;
        }
        cg_gen_any(n.b, CgDst { k: DK_LVALUE, s: lv.s, t: lv.t });
        return;
    }
    if k == NK_INCDEC {
        var lv = cg_gen_loc(n.a);
        if g_ast_types[lv.t as i64].kind == TY_REF { cg_deref_loc(lv); }
        if !cg_stable_dest(n.a) {
            let p = cg_t();
            cg_b_ind(); cg_b_str(cg_ct0(lv.t)); cg_b_s(" *"); cg_b_str(p);
            cg_b_s(" = &("); cg_b_str(lv.s); cg_b_s(");\n");
            lv.s = cg_deref_expr(p);
        }
        let op = if n.op == TK_INC { TK_PLUS } else { TK_MINUS };
        let expr = cg_arith_x(op, lv.t, lv.s, cg_str_add("1"), n.fileidx, n.line, false);
        cg_b_ind(); cg_b_str(lv.s); cg_b_s(" = "); cg_b_str(expr); cg_b_s(";\n");
        return;
    }
    if k == NK_FNDECL || k == NK_STRUCTDECL || k == NK_ENUMDECL || k == NK_ALIASDECL {
        return;
    }
    if k == NK_WHILE {
        let vm = cg_view_scope_enter(nid);
        let countdown = nid < g_opt_countdown.len && g_opt_countdown[nid as i64] != 0;
        if countdown {
            let cn = g_ast_nodes[n.a as i64];
            let varn = if cn.op == TK_GT { cn.a } else { cn.b };
            let lv = cg_gen_loc(varn);
            let ct = cg_ct0(g_tc_vars[g_tc_nsym[varn as i64] as i64].type_id);
            let nv = cg_t();
            let jv = cg_t();
            cg_l1("/* loop shape: countdown counted up */");
            cg_b_ind(); cg_b_str(ct); cg_b_c(' '); cg_b_str(nv); cg_b_s(" = "); cg_b_str(lv.s); cg_b_s(";\n");
            let fh = cg_str_begin();
            cg_str_push_s("for ("); cg_str_push_str(ct); cg_str_push_c(' '); cg_str_push_str(jv);
            cg_str_push_s(" = 0; "); cg_str_push_str(jv); cg_str_push_s(" < "); cg_str_push_str(nv);
            cg_str_push_s("; "); cg_str_push_str(jv); cg_str_push_s("++) {");
            let lp = cg_open_loop(n.b, NO_ID, NO_ID, NO_ID, CgDst {});
            cg_begin_loop_header(n.b, cg_str_end(fh));
            cg_b_ind(); cg_b_str(lv.s); cg_b_s(" = ("); cg_b_str(ct); cg_b_s(")(");
            cg_b_str(nv); cg_b_s(" - 1 - "); cg_b_str(jv); cg_b_s(");\n");
            cg_finish_loop_body(lp, n.b, NO_ID, 1);
            cg_view_scope_exit(vm);
            return;
        }
        if g_opt_aggressive { cg_version_decimal_loop(n.a, n.b); }
        else { cg_emit_while_loop(n.a, n.b, CgScanProfile {}); }
        cg_view_scope_exit(vm);
        return;
    }
    if k == NK_FORLOOP {
        if cg_bulk_default_loop(nid) { return; }
        let vm = cg_view_scope_enter(nid);
        let fd = g_ast_fors[n.b as i64];
        let vdef = g_tc_nsym[nid as i64];
        let idxdef = if n.b < g_tc_for_idx.len { g_tc_for_idx[n.b as i64] } else { NO_ID };
        let ik = g_tc_naux[nid as i64] as u8;
        let task_resumable = (g_tc_nflags[nid as i64] & TCNF_FOR_TASK_RESUMABLE) != 0;
        let task_seq = (g_tc_nflags[nid as i64] & TCNF_FOR_TASK_SEQ) != 0;
        var iv = if vdef != NO_ID { cg_local_name(vdef) } else { cg_t() };
        var ix = if idxdef != NO_ID { cg_local_name(idxdef) } else { CgStr {} };
        let frame = if task_resumable {
            cg_cat_sc(cg_cat_si("f->loop", cg_tf_find_loop(nid)), ".")
        } else { CgStr {} };

        if ik == IK_RANGE || ik == IK_COUNT {
            if frame.len > 0 && idxdef != NO_ID {
                ix = cg_cat_sc(frame, "index");
                g_cg_vname_ep[idxdef as i64] = g_cg_fn_ep;
                g_cg_vname[idxdef as i64] = ix;
            }
            let is_rng = g_ast_nodes[fd.iter as i64].kind == NK_RANGEEXPR;
            let raw_ct = tc_get_node_ty(fd.iter);
            let ct = tc_load_type(cg_operand_t(raw_ct));
            let ict = cg_ct0(ct);
            var lov = cg_str_add("0");
            if is_rng {
                let rlo = g_ast_nodes[fd.iter as i64].a;
                if cg_task_operand_type(rlo) != NO_ID {
                    let op_nm = cg_task_op_begin(rlo);
                    lov = cg_task_op_end(rlo, op_nm, cg_gen_xd(rlo, ct));
                } else {
                    let lo = cg_gen_xd(rlo, ct);
                    lov = cg_t();
                    cg_b_ind(); cg_b_str(ict); cg_b_c(' '); cg_b_str(lov); cg_b_s(" = "); cg_b_str(lo); cg_b_s(";\n");
                }
            }
            let hi_nid = if is_rng { g_ast_nodes[fd.iter as i64].b } else { fd.iter };
            let hi = cg_gen_xd(hi_nid, ct);
            let hiv = if frame.len == 0 { cg_t() } else { cg_cat_sc(frame, "end") };
            cg_b_ind();
            if frame.len == 0 { cg_b_str(ict); cg_b_c(' '); }
            cg_b_str(hiv); cg_b_s(" = "); cg_b_str(hi); cg_b_s(";\n");
            if ix.len > 0 {
                cg_b_ind();
                if frame.len == 0 { cg_b_s("int64_t "); }
                cg_b_str(ix); cg_b_s(" = 0;\n");
            }
            let wide = vdef != NO_ID && g_ast_types[ct as i64].storage != g_ast_types[g_tc_vars[vdef as i64].type_id as i64].storage;
            let ctr = if frame.len == 0 { if wide { cg_t() } else { iv } } else { cg_cat_sc(frame, "counter") };
            if frame.len > 0 && !wide && vdef != NO_ID {
                g_cg_vname_ep[vdef as i64] = g_cg_fn_ep;
                g_cg_vname[vdef as i64] = ctr;
            }
            let step = if ix.len == 0 { cg_cat_sc(ctr, "++") } else { cg_cat_sc(cg_cat_str_s_str(ctr, "++, ", ix), "++") };
            let bk = cg_block_size(nid);
            if bk != 0 {
                var fromzero = !is_rng;
                if is_rng {
                    let rlo_n = g_ast_nodes[g_ast_nodes[fd.iter as i64].a as i64];
                    if rlo_n.kind == NK_INTLIT && (rlo_n.flags & NF_FLAG0) == 0 && g_ast_i64s[rlo_n.a as i64] == 0 {
                        fromzero = true;
                    }
                }
                let hin = g_ast_nodes[hi_nid as i64];
                let whole = fromzero && hin.kind == NK_INTLIT && (hin.flags & NF_FLAG0) == 0 &&
                            (g_ast_i64s[hin.a as i64] % bk) == 0;
                cg_b_ind(); cg_b_str(ict); cg_b_c(' '); cg_b_str(ctr); cg_b_s(" = "); cg_b_str(lov); cg_b_s(";\n");
                cg_gen_blocked(nid, bk, cg_at_least_left(ct, hiv, ctr, bk, fromzero), step,
                               cg_cat_str_s_str(ctr, " < ", hiv), !whole,
                               0, wide, ctr, vdef, idxdef, iv, ix, CgStr {}, CgLoc {}, CgArrView {},
                               false, CgStr {}, false, false, 0);
                cg_view_scope_exit(vm);
                return;
            }
            let fh = cg_str_begin();
            cg_str_push_s("for (");
            if frame.len == 0 { cg_str_push_str(ict); cg_str_push_c(' '); }
            cg_str_push_str(ctr); cg_str_push_s(" = "); cg_str_push_str(lov);
            cg_str_push_s("; "); cg_str_push_str(ctr); cg_str_push_s(" < "); cg_str_push_str(hiv);
            cg_str_push_s("; "); cg_str_push_str(step); cg_str_push_s(") {");
            let lp = cg_open_loop(fd.body, NO_ID, vdef, idxdef, CgDst {});
            if (n.flags & NF_FLAG6) != 0 {
                cg_b_s("#if defined(_OPENMP)\n#pragma omp parallel for schedule(static)\n#elif defined(__clang__)\n#pragma clang loop vectorize(enable) interleave(enable)\n#elif defined(__GNUC__)\n#pragma GCC ivdep\n#endif\n");
            }
            cg_begin_loop_header(fd.body, cg_str_end(fh));
            if wide && vdef != NO_ID {
                let vct = cg_ct0(g_tc_vars[vdef as i64].type_id);
                cg_b_ind(); cg_b_str(vct); cg_b_c(' '); cg_b_str(iv);
                cg_b_s(" = ("); cg_b_str(vct); cg_b_c(')'); cg_b_str(ctr); cg_b_s(";\n");
            }
            cg_finish_loop_body(lp, fd.body, NO_ID, 0);
            cg_view_scope_exit(vm);
            return;
        }

        // Arrays and slices
        let slice_nid = if frame.len > 0 && g_ast_nodes[fd.iter as i64].kind == NK_SLICEEXPR { fd.iter } else { NO_ID };
        let sampled_ref = slice_nid != NO_ID && g_ast_types[tc_get_node_ty(g_ast_nodes[slice_nid as i64].a) as i64].kind == TY_REF;
        var lv = CgLoc {};
        if sampled_ref {
            let vnm = cg_cat_sc(frame, "view");
            let _ = cg_gen_slice(slice_nid, vnm);
            lv = CgLoc { s: vnm, t: tc_get_node_ty(fd.iter), val: true };
        } else {
            lv = cg_gen_loc(if slice_nid != NO_ID { g_ast_nodes[slice_nid as i64].a } else { fd.iter });
            if g_ast_types[lv.t as i64].kind == TY_REF { cg_deref_loc(lv); }
        }
        var v = cg_array_view(lv, frame.len > 0);
        if sampled_ref {
            v.elems = cg_cat_s_str_s("(uint8_t *)(", v.elems, ")");
            v.typedelems = false;
        } else if slice_nid != NO_ID && task_seq {
            cg_b_ind(); cg_b_str(frame); cg_b_s("count = "); cg_b_str(v.len); cg_b_s(";\n");
            v.len = cg_cat_sc(frame, "count");
        } else if slice_nid != NO_ID {
            let length = cg_snapshot(g_tc_prim_ints[IS_I64 as i64], v.len);
            let first_s, end_s = cg_gen_slice_bounds(slice_nid, length);
            cg_b_ind(); cg_b_str(frame); cg_b_s("first = "); cg_b_str(first_s); cg_b_s(";\n");
            cg_b_ind(); cg_b_str(frame); cg_b_s("count = "); cg_b_str(end_s); cg_b_s(" - "); cg_b_str(first_s); cg_b_s(";\n");
            let off = cg_str_begin();
            cg_str_push_s("((uint8_t *)(");
            cg_str_push_str(v.elems);
            cg_str_push_s(") + ");
            cg_str_push_str(frame);
            cg_str_push_s("first * ");
            cg_str_push_i64(cg_fixed_size(v.elem));
            cg_str_push_c(')');
            v.elems = cg_str_end(off);
            v.typedelems = false;
            v.len = cg_cat_sc(frame, "count");
        }

        let fixedlen = cg_for_fixedlen(n.b);
        let lenbound = cg_for_lenbound(n.b);
        let lenexact = cg_for_lenexact(n.b);
        let vlen_s = cg_str(v.len);
        let memlen = sh_find_sub(vlen_s, 0, "*") >= 0 || sh_find_sub(vlen_s, 0, "->") >= 0;
        if frame.len == 0 && fixedlen && memlen {
            let nv = cg_t();
            cg_b_ind(); cg_b_s("int64_t "); cg_b_str(nv); cg_b_s(" = "); cg_b_str(v.len); cg_b_s(";\n");
            let bv = cg_t();
            cg_b_ind();
            if v.typedelems {
                cg_b_str(cg_ct0(v.elem)); cg_b_s(" *"); cg_b_str(bv); cg_b_s(" = "); cg_b_str(v.elems); cg_b_s(";\n");
            } else {
                cg_b_s("uint8_t *"); cg_b_str(bv); cg_b_s(" = (uint8_t *)("); cg_b_str(v.elems); cg_b_s(");\n");
            }
            v.len = nv;
            v.elems = bv;
        }
        let moves = !sampled_ref && !fixedlen && (g_ast_types[lv.t as i64].kind == TY_SLICE || lv.viaref);
        let typedix = idxdef != NO_ID && g_ast_types[g_tc_vars[idxdef as i64].type_id as i64].storage != IS_I64;
        let gi = if frame.len > 0 { cg_cat_sc(frame, "counter") }
                 else if ix.len == 0 || typedix { cg_t() }
                 else { ix };
        if frame.len > 0 && idxdef != NO_ID && !typedix {
            g_cg_vname_ep[idxdef as i64] = g_cg_fn_ep;
            g_cg_vname[idxdef as i64] = gi;
        }
        let held = g_ast_types[v.elem as i64].kind == TY_REF;
        let fixedarr = g_ast_types[lv.t as i64].kind == TY_ARRAY && g_ast_types[lv.t as i64].akind == AK_FIXED;
        var bound = cg_parens(v.len);
        var exitlen = false;
        if !task_seq && !fixedarr && lenbound >= 0 && !lenexact && lenbound <= CG_MAXTRIPBOUND &&
           opt_count_nodes(fd.body) <= CG_MAXTRIPBODY {
            bound = cg_str_i64(lenbound);
            exitlen = true;
        }

        if task_seq {
            let offset = cg_cat_sc(frame, "offset");
            let identity = cg_cat_sc(frame, "base");
            let iter_n = g_ast_nodes[fd.iter as i64];
            let rebind = iter_n.kind == NK_IDENT && (g_tc_vars[g_tc_nsym[fd.iter as i64] as i64].flags & VF_ISVAR) != 0 &&
                         (ik == IK_SLICE || g_ast_types[tc_get_node_ty(fd.iter) as i64].kind == TY_REF);
            cg_b_ind(); cg_b_str(offset); cg_b_s(" = 0;\n");
            if rebind { cg_b_ind(); cg_b_str(identity); cg_b_s(" = 0;\n"); }
            let fh = cg_str_begin();
            cg_str_push_s("for ("); cg_str_push_str(gi); cg_str_push_s(" = 0; ");
            cg_str_push_str(gi); cg_str_push_s(" < "); cg_str_push_str(bound);
            cg_str_push_s("; "); cg_str_push_str(gi); cg_str_push_s("++) {");
            let lp = cg_open_loop(fd.body, NO_ID, vdef, idxdef, CgDst {});
            cg_begin_loop_header(fd.body, cg_str_end(fh));
            let base = cg_t();
            cg_b_ind(); cg_b_s("uint8_t *"); cg_b_str(base); cg_b_s(" = (uint8_t *)("); cg_b_str(v.elems); cg_b_s(");\n");
            if rebind {
                cg_b_ind(); cg_b_s("if ("); cg_b_str(identity); cg_b_s(" != (uintptr_t)"); cg_b_str(base); cg_b_s(") {\n");
                g_cg_ind += 1;
                cg_b_ind(); cg_b_str(identity); cg_b_s(" = (uintptr_t)"); cg_b_str(base); cg_b_s(";\n");
                cg_b_ind(); cg_b_str(offset); cg_b_s(" = 0;\n");
                let kv = cg_t();
                cg_b_ind(); cg_b_s("for (int64_t "); cg_b_str(kv); cg_b_s(" = 0; "); cg_b_str(kv);
                cg_b_s(" < "); cg_b_str(gi); cg_b_s("; "); cg_b_str(kv); cg_b_s("++) ");
                cg_b_str(offset); cg_b_s(" += ");
                cg_b_str(cg_size_x(v.elem, cg_cat_str_s_str(base, " + ", offset))); cg_b_s(";\n");
                g_cg_ind -= 1;
                cg_l1("}");
            }
            if typedix && idxdef != NO_ID {
                let ict = cg_ct0(g_tc_vars[idxdef as i64].type_id);
                cg_b_ind(); cg_b_str(ict); cg_b_c(' '); cg_b_str(ix);
                cg_b_s(" = ("); cg_b_str(ict); cg_b_c(')'); cg_b_str(gi); cg_b_s(";\n");
            }
            cg_b_ind(); cg_b_s("uint8_t *"); cg_b_str(iv); cg_b_s(" = ");
            cg_b_str(base); cg_b_s(" + "); cg_b_str(offset); cg_b_s(";\n");
            cg_b_ind(); cg_b_str(offset); cg_b_s(" += "); cg_b_str(cg_size_x(v.elem, iv)); cg_b_s(";\n");
            cg_finish_loop_body(lp, fd.body, NO_ID, 0);
            cg_view_scope_exit(vm);
            return;
        }

        if !cg_is_fix(v.elem) {
            let p = cg_t();
            cg_b_ind(); cg_b_s("uint8_t *"); cg_b_str(p); cg_b_s(" = (uint8_t *)("); cg_b_str(v.elems); cg_b_s(");\n");
            var at = CgStr {};
            if moves {
                at = cg_t();
                cg_b_ind(); cg_b_s("uint8_t *"); cg_b_str(at); cg_b_s(" = "); cg_b_str(p); cg_b_s(";\n");
            }
            if exitlen {
                cg_b_ind(); cg_b_s("/* loop shape: trip count bounded by "); cg_b_i64(lenbound); cg_b_s(" */\n");
            }
            let fh = cg_str_begin();
            cg_str_push_s("for (int64_t "); cg_str_push_str(gi); cg_str_push_s(" = 0; ");
            cg_str_push_str(gi); cg_str_push_s(" < "); cg_str_push_str(bound);
            cg_str_push_s("; "); cg_str_push_str(gi); cg_str_push_s("++, ");
            cg_str_push_str(p); cg_str_push_s(" += "); cg_str_push_str(cg_size_x(v.elem, p)); cg_str_push_s(") {");
            let lp = cg_open_loop(fd.body, NO_ID, vdef, idxdef, CgDst {});
            cg_begin_loop_header(fd.body, cg_str_end(fh));
            if exitlen {
                cg_b_ind(); cg_b_s("if ("); cg_b_str(gi); cg_b_s(" >= ("); cg_b_str(v.len);
                cg_b_s(")) goto "); cg_b_str(g_cg_cscopes[lp.si as i64].brklbl); cg_b_s(";\n");
                g_cg_cscopes[lp.si as i64].usedbrk = true;
            }
            if moves {
                let e = cg_t();
                cg_b_ind(); cg_b_s("uint8_t *"); cg_b_str(e); cg_b_s(" = (uint8_t *)(");
                cg_b_str(cg_array_view(lv, false).elems); cg_b_s(");\n");
                cg_b_ind(); cg_b_s("if ("); cg_b_str(e); cg_b_s(" != "); cg_b_str(at); cg_b_s(") {\n");
                g_cg_ind += 1;
                cg_b_ind(); cg_b_str(at); cg_b_s(" = "); cg_b_str(e); cg_b_s(";\n");
                cg_b_ind(); cg_b_str(p); cg_b_s(" = "); cg_b_str(e); cg_b_s(";\n");
                let kv = cg_t();
                cg_b_ind(); cg_b_s("for (int64_t "); cg_b_str(kv); cg_b_s(" = 0; "); cg_b_str(kv);
                cg_b_s(" < "); cg_b_str(gi); cg_b_s("; "); cg_b_str(kv); cg_b_s("++) ");
                cg_b_str(p); cg_b_s(" += "); cg_b_str(cg_size_x(v.elem, p)); cg_b_s(";\n");
                g_cg_ind -= 1;
                cg_l1("}");
            }
            if typedix && idxdef != NO_ID {
                let ict = cg_ct0(g_tc_vars[idxdef as i64].type_id);
                cg_b_ind(); cg_b_str(ict); cg_b_c(' '); cg_b_str(ix);
                cg_b_s(" = ("); cg_b_str(ict); cg_b_c(')'); cg_b_str(gi); cg_b_s(";\n");
            }
            if vdef != NO_ID {
                let et = g_tc_vars[vdef as i64].type_id;
                if held {
                    let val = cg_load_loc(CgLoc { s: p, t: v.elem }, et, n.fileidx, n.line);
                    cg_b_ind(); cg_b_str(cg_ct0(et)); cg_b_c(' '); cg_b_str(iv); cg_b_s(" = "); cg_b_str(val); cg_b_s(";\n");
                } else if (g_tc_vars[vdef as i64].flags & VF_COPYBIND) == 0 {
                    cg_b_ind(); cg_b_s("uint8_t *"); cg_b_str(iv); cg_b_s(" = "); cg_b_str(p); cg_b_s(";\n");
                }
            }
            cg_finish_loop_body(lp, fd.body, NO_ID, 0);
            cg_view_scope_exit(vm);
            return;
        }

        if !moves && !fixedarr && !exitlen && frame.len == 0 &&
           idxdef == NO_ID && cg_is_u8(v.elem) && cg_byte_sum(fd.body, v, vdef) {
            cg_view_scope_exit(vm);
            return;
        }
        let esz = cg_fixed_size(v.elem);
        if !moves && (fixedlen || fixedarr) {
            let bk = cg_block_size(nid);
            if bk != 0 && (lenbound < 0 || lenbound >= 2 * (bk as i64)) {
                cg_b_ind(); cg_b_s("int64_t "); cg_b_str(gi); cg_b_s(" = 0;\n");
                let moff = cg_str_begin();
                cg_str_push_c('('); cg_str_push_str(v.len); cg_str_push_s(") - ");
                cg_str_push_str(gi); cg_str_push_s(" >= "); cg_str_push_i64(bk);
                let more_s = cg_str_end(moff);
                let coff = cg_str_begin();
                cg_str_push_str(gi); cg_str_push_s(" < ("); cg_str_push_str(v.len); cg_str_push_c(')');
                let cond_s = cg_str_end(coff);
                let need_tail = !fixedarr || (cg_arr_size(lv.t) % bk) != 0;
                cg_gen_blocked(nid, bk, more_s, cg_cat_sc(gi, "++"), cond_s, need_tail,
                               1, false, CgStr {}, vdef, idxdef, iv, ix, gi, lv, v,
                               moves, CgStr {}, typedix, held, esz);
                cg_view_scope_exit(vm);
                return;
            }
        }
        if exitlen {
            cg_b_ind(); cg_b_s("/* loop shape: trip count bounded by "); cg_b_i64(lenbound); cg_b_s(" */\n");
        }
        var nbinds: i32 = 0;
        if frame.len == 0 && idxdef == NO_ID && fixedlen && !fixedarr && !exitlen && cg_calls_recursive(fd.body) {
            if !memlen {
                let nv = cg_t();
                cg_b_ind(); cg_b_s("int64_t "); cg_b_str(nv); cg_b_s(" = "); cg_b_str(v.len); cg_b_s(";\n");
                let bv = cg_t();
                cg_b_ind();
                if v.typedelems {
                    cg_b_str(cg_ct0(v.elem)); cg_b_s(" *"); cg_b_str(bv); cg_b_s(" = "); cg_b_str(v.elems); cg_b_s(";\n");
                } else {
                    cg_b_s("uint8_t *"); cg_b_str(bv); cg_b_s(" = (uint8_t *)("); cg_b_str(v.elems); cg_b_s(");\n");
                }
                v.len = nv;
                v.elems = bv;
            }
            let at = v.elems;
            let endp = cg_t();
            cg_b_ind(); cg_b_s("if ("); cg_b_str(v.len); cg_b_s(" > 0) {\n");
            g_cg_ind += 1;
            let fh = cg_str_begin();
            if v.typedelems {
                cg_str_push_s("for ("); cg_str_push_str(cg_ct0(v.elem)); cg_str_push_s(" *");
                cg_str_push_str(endp); cg_str_push_s(" = "); cg_str_push_str(at); cg_str_push_s(" + ");
                cg_str_push_str(v.len); cg_str_push_s("; "); cg_str_push_str(at); cg_str_push_s(" < ");
                cg_str_push_str(endp); cg_str_push_s("; "); cg_str_push_str(at); cg_str_push_s("++) {");
            } else {
                cg_str_push_s("for (uint8_t *"); cg_str_push_str(endp); cg_str_push_s(" = ");
                cg_str_push_str(at); cg_str_push_s(" + "); cg_str_push_str(v.len); cg_str_push_s(" * ");
                cg_str_push_i64(esz); cg_str_push_s("; "); cg_str_push_str(at); cg_str_push_s(" < ");
                cg_str_push_str(endp); cg_str_push_s("; "); cg_str_push_str(at); cg_str_push_s(" += ");
                cg_str_push_i64(esz); cg_str_push_s(") {");
            }
            let lp = cg_open_loop(fd.body, NO_ID, vdef, idxdef, CgDst {});
            cg_begin_loop_header(fd.body, cg_str_end(fh));
            cg_for_bind_elem(vdef, idxdef, iv, ix, gi, lv, v, moves, at, typedix, held, esz, nbinds);
            cg_finish_loop_body(lp, fd.body, NO_ID, 0);
            g_cg_ind -= 1;
            cg_l1("}");
            cg_view_scope_exit(vm);
            return;
        }
        let fh = cg_str_begin();
        cg_str_push_s("for (");
        if frame.len == 0 { cg_str_push_s("int64_t "); }
        cg_str_push_str(gi); cg_str_push_s(" = 0; ");
        cg_str_push_str(gi); cg_str_push_s(" < "); cg_str_push_str(bound);
        cg_str_push_s("; "); cg_str_push_str(gi); cg_str_push_s("++) {");
        let lp = cg_open_loop(fd.body, NO_ID, vdef, idxdef, CgDst {});
        cg_begin_loop_header(fd.body, cg_str_end(fh));
        if exitlen {
            cg_b_ind(); cg_b_s("if ("); cg_b_str(gi); cg_b_s(" >= ("); cg_b_str(v.len);
            cg_b_s(")) goto "); cg_b_str(g_cg_cscopes[lp.si as i64].brklbl); cg_b_s(";\n");
            g_cg_cscopes[lp.si as i64].usedbrk = true;
        }
        cg_for_bind_elem(vdef, idxdef, iv, ix, gi, lv, v, moves, CgStr {}, typedix, held, esz, nbinds);
        cg_finish_loop_body(lp, fd.body, NO_ID, 0);
        cg_view_scope_exit(vm);
        return;
    }
    if k == NK_RETURN {
        let target_fn = g_tc_naux[nid as i64];
        let is_from = n.text.len > 0;
        var si = g_cg_cscopes.len - 1;
        while si >= 0 {
            if g_cg_cscopes[si].kind == CG_SC_IB && g_cg_cscopes[si].ibsf == target_fn {
                if n.b > 0 { cg_gen_exit_value(g_ast_node_ids[n.a as i64], si as i32); }
                cg_emit_exit_restores(si as i32, false, is_from);
                g_cg_cscopes[si].usedbrk = true;
                cg_b_ind(); cg_b_s("goto "); cg_b_str(g_cg_cscopes[si].brklbl); cg_b_s(";\n");
                g_cg_termjump = true;
                return;
            }
            if g_cg_cscopes[si].kind == CG_SC_FN { break; }
            si -= 1;
        }
        if g_cg_curspec != NO_ID && target_fn == g_tc_specs[g_cg_curspec as i64].fn_id {
            cg_gen_normal_return(n.a, n.b, is_from);
            return;
        }
        cg_gen_from_return(nid);
        return;
    }
    if k == NK_BREAK { cg_gen_break_path(n.a); return; }
    if k == NK_DEFER { cg_register_defer(nid); return; }
    if k == NK_CONTINUE {
        var si: i64 = -1;
        var i = g_cg_cscopes.len - 1;
        while i >= 0 {
            if g_cg_cscopes[i].kind == CG_SC_LOOP { si = i; break; }
            if g_cg_cscopes[i].kind == CG_SC_FN { break; }
            i -= 1;
        }
        if si < 0 { return; }
        cg_emit_exit_restores(si as i32, false, false);
        g_cg_cscopes[si].usedcnt = true;
        cg_b_ind(); cg_b_s("goto "); cg_b_str(g_cg_cscopes[si].cntlbl); cg_b_s(";\n");
        g_cg_termjump = true;
        return;
    }
    if k == NK_FUNVAL || k == NK_SELFREF || k == NK_CONSTFOR || k == NK_CONSTIF || k == NK_CONSTQUERY {
        cg_fail(n.fileidx, n.line, "internal: unexpected compile-time node in GenStmt2");
        return;
    }
    cg_gen_any(nid, CgDst {});
}
