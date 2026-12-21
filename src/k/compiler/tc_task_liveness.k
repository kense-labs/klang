// Pure-K self-hosted compiler — backward task liveness & await-position checker
// (`src/typecheck_task_liveness.h`).
//
// Performance & §7.8 safety design:
// - Uses flat global arenas (`g_tl_steps`, `g_tl_u32s`, `g_tl_susp_cache`, ...)
//   instead of per-step std::set / unordered_map allocations.
// - Runs only on synthesized `FNF2_TASK_FLOW` / `FNF2_TASK_JOIN` specializations.

import strutil;
import .token;
import .ast;
import .builtins;
import .tc_state;
import .tc_types;
import .tc_safety;
import .tc_shrink;

struct TlGtrEdge {
    owner:   u32  = NO_ID,
    follows: bool = false,
    next:    i32  = -1,
}

struct TlSavedBorrow {
    type_id: u32     = NO_ID,
    roots:   TcRoots = TcRoots {},
    field:   i32     = -1,
    local:   u32     = NO_ID,
    operand: i32     = -1,
}

struct TlSlotSrc {
    type_id:  u32     = NO_ID,
    direct:   TcRoots = TcRoots {},
    indirect: TcRoots = TcRoots {},
    field:    i32     = -1,
    local:    u32     = NO_ID,
    operand:  i32     = -1,
    holder:   bool    = false,
    graph:    bool    = false,
}

struct TlU32 {
    val:  u32 = NO_ID,
    next: u32 = NO_ID,
}

struct TlStep {
    read_head:  u32 = NO_ID,
    write_head: u32 = NO_ID,
    live_head:  u32 = NO_ID,
    next_head:  u32 = NO_ID,
    pred_head:  u32 = NO_ID,
}

struct TlJump {
    on_break:    u32  = 0,
    on_continue: u32  = 0,
    defers:      i64  = 0,
    is_loop:     bool = false,
}

struct TlSusp {
    call_nid: u32 = NO_ID,
    point:    u32 = 0,
}

struct TlOp {
    nid: u32 = NO_ID,
    tid: u32 = NO_ID,
}

var g_tl_spec:          u32                 = NO_ID;
var g_tl_steps:         TlStep[>..<]        = [];
var g_tl_u32s:          TlU32[>..<]         = [];
var g_tl_jumps:         TlJump[>..<]        = [];
var g_tl_defers:        u32[>..<]           = []; // read-list heads per active defer
var g_tl_susps:         TlSusp[>..<]        = [];
var g_tl_ops:           TlOp[>..<]          = [];
var g_tl_local_decls:   u32[>..<]           = [];
var g_tl_susp_cache:    i8[>..<]            = [];
var g_tl_queue:         u32[>..<]           = [];
var g_tl_queued:        u8[>..<]            = [];
var g_tl_tmp_nodes:     u32[>..<]           = [];
var g_tl_tmp_types:     u32[>..<]           = [];
var g_tl_tmp_loan:      u8[>..<]            = [];
var g_tl_hvis:          u32[>..<]           = [];
var g_tl_work:          u32[>..<]           = [];
var g_tl_loans:         u32[>..<]           = [];
var g_tl_seq_loans:     u32[>..<]           = [];
var g_tl_op_loan_nid:   u32[>..<]           = [];
var g_tl_op_loan_roots: TcRoots[>..<]       = [];
var g_tl_gtr_inited:    bool                = false;
var g_tl_gtr_storage:   u32[>..<]           = [];
var g_tl_gtr_head:      i32[>..<]           = [];
var g_tl_gtr_edges:     TlGtrEdge[>..<]     = [];
var g_tl_ps_arrays:     u32[>..<]           = [];
var g_tl_ps_sources:    TlSlotSrc[>..<]     = [];
var g_tl_ps_pending:    u32[>..<]           = [];
var g_tl_ps_seen:       u32[>..<]           = [];
var g_tl_ps_vis:        u32[>..<]           = [];
var g_tl_whole_loans:   u32[>..<]           = [];
var g_tl_saved:         TlSavedBorrow[>..<] = [];
var g_tl_rf_owners:     u32[>..<]           = [];

fn tl_global_reset() {
    g_tl_gtr_inited = false;
    g_tl_gtr_storage.clear();
    g_tl_gtr_head.clear();
    g_tl_gtr_edges.clear();
    g_tl_ps_arrays.clear();
    g_tl_ps_sources.clear();
    g_tl_ps_pending.clear();
    g_tl_ps_seen.clear();
    g_tl_ps_vis.clear();
    g_tl_whole_loans.clear();
    g_tl_saved.clear();
    g_tl_rf_owners.clear();
}

fn tl_reset(spec_id: u32) {
    g_tl_spec = spec_id;
    g_tl_steps.clear();
    g_tl_u32s.clear();
    g_tl_jumps.clear();
    g_tl_defers.clear();
    g_tl_susps.clear();
    g_tl_ops.clear();
    g_tl_local_decls.clear();
    g_tl_susp_cache.clear();
    g_tl_queue.clear();
    g_tl_queued.clear();
    g_tl_tmp_nodes.clear();
    g_tl_tmp_types.clear();
    g_tl_tmp_loan.clear();
    g_tl_work.clear();
    g_tl_loans.clear();
    g_tl_seq_loans.clear();
    g_tl_op_loan_nid.clear();
    g_tl_op_loan_roots.clear();
    var i: i64 = 0;
    while i < g_ast_nodes.len { g_tl_susp_cache.push(-1); i += 1; }
    // Point 0 exits the task.
    g_tl_steps.push(TlStep {});
}

// ============================================================================
// Task Storage Predicates (`src/typecheck_types.h:399-484`)
// ============================================================================

recursive fn tc_task_resident_rec(tid: u32) -> bool {
    if tid == NO_ID { return false; }
    let t = g_ast_types[tid as i64];
    if (t.flags & TYF_OWNS) != 0 || t.kind == TY_SLICE { return false; }
    if t.kind == TY_REF { return t.storage >= 0 && t.name.len == 0; }
    if t.kind == TY_ARRAY { return tc_task_resident_rec(t.sub); }
    if t.kind == TY_STRUCT {
        let st = g_ast_structs[t.sub as i64];
        if st.is_root || st.task_join != NO_ID { return false; }
        var vi: i64 = 0;
        while vi < g_tc_tmp_vis.len {
            if g_tc_tmp_vis[vi] == tid { return true; }
            vi += 1;
        }
        g_tc_tmp_vis.push(tid);
        let si = tc_get_struct_inst(tid);
        if si == NO_ID || tc_stopped() { return false; }
        let inst = g_tc_sinsts[si as i64];
        var fi: u32 = 0;
        while fi < inst.ftypes_len {
            let ft = g_tc_type_ids[(inst.ftypes_off + fi) as i64];
            if ft != NO_ID && !tc_task_resident_rec(ft) { return false; }
            fi += 1;
        }
        return true;
    }
    if t.kind == TY_ENUM {
        var vi: i64 = 0;
        while vi < g_tc_tmp_vis.len {
            if g_tc_tmp_vis[vi] == tid { return true; }
            vi += 1;
        }
        g_tc_tmp_vis.push(tid);
        let ei = tc_get_enum_inst(tid);
        if ei == NO_ID || tc_stopped() { return false; }
        let ein = g_tc_einsts[ei as i64];
        var vii: u32 = 0;
        while vii < ein.vft_len {
            let run = g_tc_vruns[(ein.vft_off + vii) as i64];
            var fi: u32 = 0;
            while fi < run.fields_len {
                let ft = g_tc_type_ids[(run.ftypes_off + fi) as i64];
                if ft != NO_ID && !tc_task_resident_rec(ft) { return false; }
                fi += 1;
            }
            vii += 1;
        }
        return true;
    }
    if t.kind == TY_VARIANT {
        let ei = tc_get_enum_inst(t.sub);
        if ei == NO_ID || tc_stopped() { return false; }
        let run = g_tc_vruns[(g_tc_einsts[ei as i64].vft_off + t.variant_idx) as i64];
        var fi: u32 = 0;
        while fi < run.fields_len {
            let ft = g_tc_type_ids[(run.ftypes_off + fi) as i64];
            if ft != NO_ID && !tc_task_resident_rec(ft) { return false; }
            fi += 1;
        }
        return true;
    }
    return true;
}

fn tc_task_resident_storage(tid: u32) -> bool {
    let vbase = g_tc_tmp_vis.len;
    let ok = tc_task_resident_rec(tid);
    if g_tc_tmp_vis.len > vbase { g_tc_tmp_vis.pop_n(g_tc_tmp_vis.len - vbase); }
    return ok;
}

recursive fn tc_task_unstable_walk(tid: u32) -> bool {
    if tid == NO_ID || tc_stopped() { return false; }
    let t = g_ast_types[tid as i64];
    if t.kind == TY_ARRAY {
        if t.akind != AK_FIXED && t.akind != AK_VAR { return true; }
        return tc_task_unstable_walk(t.sub);
    }
    if t.kind == TY_ENUM || t.kind == TY_VARIANT { return true; }
    if t.kind == TY_REF || t.kind == TY_SLICE {
        return tc_task_unstable_walk(t.sub);
    }
    if t.kind == TY_STRUCT {
        var vi: i64 = 0;
        while vi < g_tc_tmp_vis.len {
            if g_tc_tmp_vis[vi] == tid { return false; }
            vi += 1;
        }
        g_tc_tmp_vis.push(tid);
        let si = tc_get_struct_inst(tid);
        if si == NO_ID || tc_stopped() { return false; }
        let inst = g_tc_sinsts[si as i64];
        var fi: u32 = 0;
        while fi < inst.ftypes_len {
            let ft = g_tc_type_ids[(inst.ftypes_off + fi) as i64];
            if ft != NO_ID && tc_task_unstable_walk(ft) { return true; }
            fi += 1;
        }
    }
    return false;
}

fn tc_task_stable_layout(tid: u32) -> bool {
    let vbase = g_tc_tmp_vis.len;
    let unst = tc_task_unstable_walk(tid);
    if g_tc_tmp_vis.len > vbase { g_tc_tmp_vis.pop_n(g_tc_tmp_vis.len - vbase); }
    return !unst;
}

fn tc_task_resize_input(tid: u32) -> bool {
    if tid == NO_ID { return false; }
    let t = g_ast_types[tid as i64];
    if t.kind != TY_REF || (t.flags & TYF_CONST) != 0 || tc_is_rel_ref(tid) { return false; }
    if t.sub == NO_ID { return false; }
    let sub = g_ast_types[t.sub as i64];
    if sub.kind != TY_ARRAY { return false; }
    return sub.akind == AK_GROW || sub.akind == AK_GROWSHRINK || sub.akind == AK_LIMITED;
}

fn tc_task_holder_layout(tid: u32) -> bool {
    return tid != NO_ID && !tc_is_ref_or_slice(tid) &&
           tc_holds_plain_ref(tid) && tc_class_of(tid) == SC_FIXED &&
           !tc_holds_limited_array(tid);
}

recursive fn tc_task_holder_fields_rec(part: u32) -> bool {
    if part == NO_ID || tc_stopped() { return false; }
    let t = g_ast_types[part as i64];
    if (t.flags & TYF_OWNS) != 0 { return false; }
    if tc_runtime_callable_type(part) == part { return true; }
    if tc_is_ref_or_slice(part) {
        if tc_is_rel_ref(part) || tc_task_resize_input(part) { return false; }
        let target = t.sub;
        if tc_task_resident_storage(target) {
            if t.kind == TY_REF && target != NO_ID && g_ast_types[target as i64].kind == TY_ARRAY {
                return tc_task_stable_layout(g_ast_types[target as i64].sub);
            }
            return tc_task_stable_layout(target);
        }
        return t.kind == TY_REF && (t.flags & TYF_CONST) != 0 &&
               tc_task_holder_layout(target) && tc_task_holder_fields_rec(target);
    }
    var vi: i64 = 0;
    while vi < g_tl_hvis.len {
        if tc_type_eq(part, g_tl_hvis[vi]) { return true; }
        vi += 1;
    }
    g_tl_hvis.push(part);
    if t.kind == TY_ARRAY { return tc_task_holder_fields_rec(t.sub); }
    if t.kind == TY_STRUCT {
        let si = tc_get_struct_inst(part);
        if si == NO_ID || tc_stopped() { return false; }
        let inst = g_tc_sinsts[si as i64];
        var fi: u32 = 0;
        while fi < inst.ftypes_len {
            let ft = g_tc_type_ids[(inst.ftypes_off + fi) as i64];
            if ft != NO_ID && !tc_task_holder_fields_rec(ft) { return false; }
            fi += 1;
        }
        return true;
    }
    if t.kind == TY_ENUM {
        let ei = tc_get_enum_inst(part);
        if ei == NO_ID || tc_stopped() { return false; }
        let ein = g_tc_einsts[ei as i64];
        var vii: u32 = 0;
        while vii < ein.vft_len {
            let run = g_tc_vruns[(ein.vft_off + vii) as i64];
            var fi: u32 = 0;
            while fi < run.fields_len {
                let ft = g_tc_type_ids[(run.ftypes_off + fi) as i64];
                if ft != NO_ID && !tc_task_holder_fields_rec(ft) { return false; }
                fi += 1;
            }
            vii += 1;
        }
        return true;
    }
    if t.kind == TY_VARIANT {
        let ei = tc_get_enum_inst(t.sub);
        if ei == NO_ID || tc_stopped() { return false; }
        let run = g_tc_vruns[(g_tc_einsts[ei as i64].vft_off + t.variant_idx) as i64];
        var fi: u32 = 0;
        while fi < run.fields_len {
            let ft = g_tc_type_ids[(run.ftypes_off + fi) as i64];
            if ft != NO_ID && !tc_task_holder_fields_rec(ft) { return false; }
            fi += 1;
        }
        return true;
    }
    return true;
}

fn tc_task_holder_fields(tid: u32) -> bool {
    let base = g_tl_hvis.len;
    let ok = tc_task_holder_fields_rec(tid);
    if g_tl_hvis.len > base { g_tl_hvis.pop_n(g_tl_hvis.len - base); }
    return ok;
}

fn tc_task_sealed_holder(tid: u32) -> bool {
    return tid != NO_ID && tc_task_holder_layout(tid) && tc_task_holder_fields(tid);
}

fn tc_task_input_holder_ref(tid: u32) -> bool {
    if tid == NO_ID { return false; }
    let t = g_ast_types[tid as i64];
    return t.kind == TY_REF && (t.flags & TYF_CONST) != 0 &&
           !tc_is_rel_ref(tid) && tc_task_sealed_holder(t.sub);
}

fn tc_task_holder_storage(tid: u32) -> bool {
    return tid != NO_ID && !tc_is_ref_or_slice(tid) &&
           tc_holds_plain_ref(tid) && tc_class_of(tid) != SC_ROOT &&
           tc_task_holder_fields(tid);
}

fn tc_task_input_holder(tid: u32) -> bool {
    return tc_task_holder_storage(tid) && tc_class_of(tid) == SC_FIXED;
}

// Pure-value fixed-layout check for read-only `const T&` task parameters:
// permits scalars, fixed arrays (`T[N]`), inline limited arrays (`T[..N]`),
// and flat structs thereof (no dynamic/growable arrays, enums, refs, slices, or owned handles).
recursive fn tc_task_readonly_value_walk(tid: u32) -> bool {
    if tid == NO_ID || tc_stopped() { return false; }
    let t = g_ast_types[tid as i64];
    if (t.flags & TYF_OWNS) != 0 { return false; }
    if t.kind == TY_REF || t.kind == TY_SLICE || t.kind == TY_ENUM || t.kind == TY_VARIANT { return false; }
    if t.kind == TY_ARRAY {
        if t.akind != AK_FIXED && t.akind != AK_LIMITED { return false; }
        return tc_task_readonly_value_walk(t.sub);
    }
    if t.kind == TY_STRUCT {
        let st = g_ast_structs[t.sub as i64];
        if st.is_root || st.task_join != NO_ID { return false; }
        var vi: i64 = 0;
        while vi < g_tc_tmp_vis.len {
            if g_tc_tmp_vis[vi] == tid { return true; }
            vi += 1;
        }
        g_tc_tmp_vis.push(tid);
        let si = tc_get_struct_inst(tid);
        if si == NO_ID || tc_stopped() { return false; }
        let inst = g_tc_sinsts[si as i64];
        var fi: u32 = 0;
        while fi < inst.ftypes_len {
            let ft = g_tc_type_ids[(inst.ftypes_off + fi) as i64];
            if ft != NO_ID && !tc_task_readonly_value_walk(ft) { return false; }
            fi += 1;
        }
        return true;
    }
    return true;
}

fn tc_task_readonly_value_layout(tid: u32) -> bool {
    let vbase = g_tc_tmp_vis.len;
    let ok = tc_task_readonly_value_walk(tid);
    if g_tc_tmp_vis.len > vbase { g_tc_tmp_vis.pop_n(g_tc_tmp_vis.len - vbase); }
    return ok;
}

fn tc_task_input_borrow(tid: u32) -> bool {
    if !tc_is_ref_or_slice(tid) || tc_is_rel_ref(tid) { return false; }
    let t = g_ast_types[tid as i64];
    let payload = t.sub;
    if !tc_task_resident_storage(payload) { return tc_task_input_holder_ref(tid); }
    if t.kind == TY_REF && (t.flags & TYF_CONST) != 0 && payload != NO_ID &&
       tc_class_of(payload) == SC_FIXED && tc_is_flat(payload) &&
       tc_task_readonly_value_layout(payload) {
        return true;
    }
    if t.kind == TY_REF && payload != NO_ID && g_ast_types[payload as i64].kind == TY_ARRAY {
        return tc_task_stable_layout(g_ast_types[payload as i64].sub);
    }
    return tc_task_stable_layout(payload);
}

// ============================================================================
// Intrusive Set / List Helpers
// ============================================================================

fn tl_list_has(head: u32, val: u32) -> bool {
    var cur = head;
    while cur != NO_ID {
        if g_tl_u32s[cur as i64].val == val { return true; }
        cur = g_tl_u32s[cur as i64].next;
    }
    return false;
}

fn tl_list_add(head: u32, val: u32) -> u32 {
    if tl_list_has(head, val) { return head; }
    let idx = g_tl_u32s.len as u32;
    g_tl_u32s.push(TlU32 { val: val, next: head });
    return idx;
}

fn tl_list_union(dst: u32, src: u32) -> u32 {
    var out = dst;
    var cur = src;
    while cur != NO_ID {
        out = tl_list_add(out, g_tl_u32s[cur as i64].val);
        cur = g_tl_u32s[cur as i64].next;
    }
    return out;
}

fn tl_read_var(head: u32, vid: u32) -> u32 {
    if vid == NO_ID || vid >= g_tc_vars.len { return head; }
    let vd = g_tc_vars[vid as i64];
    if vd.owner_spec == g_tl_spec && (vd.flags & VF_ISGLOBAL) == 0 {
        return tl_list_add(head, vid);
    }
    return head;
}

fn tl_is_local_decl(vid: u32) -> bool {
    var i: i64 = 0;
    while i < g_tl_local_decls.len {
        if g_tl_local_decls[i] == vid { return true; }
        i += 1;
    }
    return false;
}

fn tl_add_local_decl(vid: u32) {
    if vid == NO_ID || vid >= g_tc_vars.len { return; }
    let vd = g_tc_vars[vid as i64];
    if vd.owner_spec == g_tl_spec && (vd.flags & VF_ISGLOBAL) == 0 && !tl_is_local_decl(vid) {
        g_tl_local_decls.push(vid);
    }
}

fn tl_add_step(next_h: u32, read_h: u32, write_h: u32) -> u32 {
    let pt = g_tl_steps.len as u32;
    g_tl_steps.push(TlStep {
        read_head:  read_h,
        write_head: write_h,
        live_head:  NO_ID,
        next_head:  next_h,
        pred_head:  NO_ID,
    });
    return pt;
}

fn tl_transfer(after: u32, read_h: u32, write_h: u32) -> u32 {
    if read_h == NO_ID && write_h == NO_ID { return after; }
    return tl_add_step(tl_list_add(NO_ID, after), read_h, write_h);
}

fn tl_cleanup(after: u32, keep: i64) -> u32 {
    var reads = NO_ID;
    var i = keep;
    while i < g_tl_defers.len {
        reads = tl_list_union(reads, g_tl_defers[i]);
        i += 1;
    }
    return tl_transfer(after, reads, NO_ID);
}

fn tl_root_component(nid: u32) -> u32 {
    if nid == NO_ID { return NO_ID; }
    let n = g_ast_nodes[nid as i64];
    if n.kind != NK_DOT || n.a == NO_ID { return NO_ID; }
    if (g_tc_nflags[nid as i64] & TCNF_VARIANT_CONST) != 0 { return NO_ID; }
    if g_ast_nodes[n.a as i64].kind != NK_IDENT { return NO_ID; }
    let vid = g_tc_nsym[n.a as i64];
    if vid == NO_ID || vid >= g_tc_vars.len { return NO_ID; }
    let vd = g_tc_vars[vid as i64];
    if vd.type_id == NO_ID || tc_class_of(vd.type_id) != SC_ROOT { return NO_ID; }
    let fi = g_tc_naux[nid as i64];
    if fi < vd.comps_len { return g_tc_var_ids[(vd.comps_off + fi) as i64]; }
    return NO_ID;
}

// ============================================================================
// Suspension & Tree Read Queries
// ============================================================================

recursive fn tl_suspends(nid: u32) -> bool {
    if nid == NO_ID || nid >= g_tl_susp_cache.len { return false; }
    let c = g_tl_susp_cache[nid as i64];
    if c >= 0 { return c != 0; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    var found = false;
    if k == NK_CALL {
        let cd = g_ast_calls[n.b as i64];
        if cd.task_await != TAW_NONE {
            found = true;
        } else {
            if tl_suspends(n.a) { found = true; }
            var i: u32 = 0;
            while !found && i < cd.args_len {
                if tl_suspends(g_ast_node_ids[(cd.args_off + i) as i64]) { found = true; }
                i += 1;
            }
            if !found && (g_tc_nflags[nid as i64] & TCNF_HAS_CINFO) != 0 {
                let ci = g_tc_calls[g_tc_naux[nid as i64] as i64];
                if ci.fv_body != NO_ID && tl_suspends(ci.fv_body) { found = true; }
            }
        }
    } else if k == NK_BLOCK {
        var i: u32 = 0;
        while !found && i < n.b {
            if tl_suspends(g_ast_node_ids[(n.a + i) as i64]) { found = true; }
            i += 1;
        }
        if !found && tl_suspends(n.c) { found = true; }
    } else if k == NK_IFEXPR {
        found = tl_suspends(n.a) || tl_suspends(n.b) || tl_suspends(n.c);
    } else if k == NK_MATCHEXPR {
        if tl_suspends(n.a) { found = true; }
        var i: u32 = 0;
        while !found && i < n.c {
            if tl_suspends(g_ast_arms[(n.b + i) as i64].body) { found = true; }
            i += 1;
        }
    } else if k == NK_WHILE || k == NK_ASSIGN || k == NK_BINARY || k == NK_INDEX || k == NK_RANGEEXPR {
        found = tl_suspends(n.a) || tl_suspends(n.b);
    } else if k == NK_SLICEEXPR {
        found = tl_suspends(n.a) || tl_suspends(n.b) || tl_suspends(n.c);
    } else if k == NK_FORLOOP {
        let fd = g_ast_fors[n.b as i64];
        found = tl_suspends(fd.iter) || tl_suspends(fd.body);
    } else if k == NK_LOOPEXPR || k == NK_EARLYBLOCK || k == NK_UNARY || k == NK_ASCAST ||
              k == NK_DOT || k == NK_BREAK || k == NK_INCDEC {
        found = tl_suspends(n.a);
    } else if k == NK_RETURN {
        var i: u32 = 0;
        while !found && i < n.b {
            if tl_suspends(g_ast_node_ids[(n.a + i) as i64]) { found = true; }
            i += 1;
        }
    } else if k == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        var i: u32 = 0;
        while !found && i < vd.inits_len {
            if tl_suspends(g_ast_node_ids[(vd.inits_off + i) as i64]) { found = true; }
            i += 1;
        }
    } else if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG1) != 0 {
            found = tl_suspends(n.c);
        } else if (n.flags & NF_FLAG0) != 0 {
            found = tl_suspends(n.a) || tl_suspends(n.b);
        } else {
            var i: u32 = 0;
            while !found && i < n.b {
                if tl_suspends(g_ast_node_ids[(n.a + i) as i64]) { found = true; }
                i += 1;
            }
            if !found && n.c != NO_ID { found = tl_suspends(n.c); }
        }
    } else if k == NK_STRUCTLIT {
        let sd = g_ast_slits[n.b as i64];
        if tl_suspends(sd.spread) { found = true; }
        var i: u32 = 0;
        while !found && i < sd.inits_len {
            if tl_suspends(g_ast_inits[(sd.inits_off + i) as i64].val) { found = true; }
            i += 1;
        }
    } else if k == NK_CONSTFOR || k == NK_CONSTIF {
        found = tl_suspends(g_tc_naux[nid as i64]);
    }
    g_tl_susp_cache[nid as i64] = if found { 1 } else { 0 };
    return found;
}

recursive fn tl_read_tree(nid: u32, reads: u32) -> u32 {
    if nid == NO_ID { return reads; }
    let comp = tl_root_component(nid);
    if comp != NO_ID { return tl_read_var(reads, comp); }
    var out = reads;
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_IDENT {
        return tl_read_var(out, g_tc_nsym[nid as i64]);
    }
    if k == NK_CALL {
        // Include any outer variables read by callee specs (captures of nested fns)
        if g_tc_nbi[nid as i64] == B_NONE {
            let sp = g_tc_nsym[nid as i64];
            if sp != NO_ID && sp < g_tc_specs.len {
                var er = g_tc_specs[sp as i64].env_read_head;
                while er != NO_ID {
                    out = tl_read_var(out, g_tc_env_reads[er as i64].vid);
                    er = g_tc_env_reads[er as i64].next;
                }
            }
        }
        out = tl_read_tree(n.a, out);
        let cd = g_ast_calls[n.b as i64];
        var i: u32 = 0;
        while i < cd.args_len {
            out = tl_read_tree(g_ast_node_ids[(cd.args_off + i) as i64], out);
            i += 1;
        }
        if (g_tc_nflags[nid as i64] & TCNF_HAS_CINFO) != 0 {
            let ci = g_tc_calls[g_tc_naux[nid as i64] as i64];
            if ci.fv_body != NO_ID { out = tl_read_tree(ci.fv_body, out); }
        }
        return out;
    }
    if k == NK_BLOCK {
        var i: u32 = 0;
        while i < n.b {
            out = tl_read_tree(g_ast_node_ids[(n.a + i) as i64], out);
            i += 1;
        }
        return tl_read_tree(n.c, out);
    }
    if k == NK_IFEXPR || k == NK_SLICEEXPR {
        out = tl_read_tree(n.a, out);
        out = tl_read_tree(n.b, out);
        return tl_read_tree(n.c, out);
    }
    if k == NK_MATCHEXPR {
        out = tl_read_tree(n.a, out);
        var i: u32 = 0;
        while i < n.c {
            out = tl_read_tree(g_ast_arms[(n.b + i) as i64].body, out);
            i += 1;
        }
        return out;
    }
    if k == NK_WHILE || k == NK_ASSIGN || k == NK_BINARY || k == NK_INDEX || k == NK_RANGEEXPR {
        out = tl_read_tree(n.a, out);
        return tl_read_tree(n.b, out);
    }
    if k == NK_FORLOOP {
        let fd = g_ast_fors[n.b as i64];
        out = tl_read_tree(fd.iter, out);
        return tl_read_tree(fd.body, out);
    }
    if k == NK_LOOPEXPR || k == NK_EARLYBLOCK || k == NK_DEFER || k == NK_UNARY ||
       k == NK_ASCAST || k == NK_DOT || k == NK_BREAK || k == NK_INCDEC {
        return tl_read_tree(n.a, out);
    }
    if k == NK_RETURN {
        var i: u32 = 0;
        while i < n.b {
            out = tl_read_tree(g_ast_node_ids[(n.a + i) as i64], out);
            i += 1;
        }
        return out;
    }
    if k == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        var i: u32 = 0;
        while i < vd.inits_len {
            out = tl_read_tree(g_ast_node_ids[(vd.inits_off + i) as i64], out);
            i += 1;
        }
        return out;
    }
    if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG1) != 0 { return tl_read_tree(n.c, out); }
        if (n.flags & NF_FLAG0) != 0 {
            out = tl_read_tree(n.a, out);
            return tl_read_tree(n.b, out);
        }
        var i: u32 = 0;
        while i < n.b {
            out = tl_read_tree(g_ast_node_ids[(n.a + i) as i64], out);
            i += 1;
        }
        if n.c != NO_ID { out = tl_read_tree(n.c, out); }
        return out;
    }
    if k == NK_STRUCTLIT {
        let sd = g_ast_slits[n.b as i64];
        out = tl_read_tree(sd.spread, out);
        var i: u32 = 0;
        while i < sd.inits_len {
            out = tl_read_tree(g_ast_inits[(sd.inits_off + i) as i64].val, out);
            i += 1;
        }
        return out;
    }
    if k == NK_CONSTFOR || k == NK_CONSTIF {
        return tl_read_tree(g_tc_naux[nid as i64], out);
    }
    return out;
}

// ============================================================================
// CFG Builder (`TaskLiveness::Entry`)
// ============================================================================

recursive fn tl_fixed_place(nid: u32, root_out: u32&) -> bool {
    if nid == NO_ID { return false; }
    let t = tc_get_node_ty(nid);
    if t == NO_ID || tc_class_of(t) != SC_FIXED || !tc_is_flat(t) { return false; }
    let comp = tl_root_component(nid);
    if comp != NO_ID {
        root_out = comp;
        return true;
    }
    let n = g_ast_nodes[nid as i64];
    if n.kind == NK_IDENT {
        let vid = g_tc_nsym[nid as i64];
        if vid == NO_ID || vid >= g_tc_vars.len { return false; }
        let vt = g_tc_vars[vid as i64].type_id;
        if vt == NO_ID || tc_class_of(vt) != SC_FIXED || !tc_is_flat(vt) { return false; }
        root_out = vid;
        return true;
    }
    if n.kind == NK_DOT && n.a != NO_ID && (g_tc_nflags[nid as i64] & TCNF_VARIANT_CONST) == 0 &&
       g_tc_nbi[nid as i64] == B_NONE {
        return tl_fixed_place(n.a, root_out);
    }
    if n.kind == NK_INDEX {
        let aty = tc_get_node_ty(n.a);
        if aty == NO_ID { return false; }
        let at = g_ast_types[aty as i64];
        let is_slice = at.kind == TY_SLICE;
        let is_farr = at.kind == TY_ARRAY && at.akind == AK_FIXED && tl_fixed_place(n.a, root_out);
        if !is_slice && !is_farr { return false; }
        if is_slice {
            g_tl_tmp_nodes.push(n.a);
            g_tl_tmp_types.push(aty);
            g_tl_tmp_loan.push(1);
        }
        g_tl_tmp_nodes.push(n.b);
        g_tl_tmp_types.push(g_tc_prim_ints[IS_I64 as i64]);
        g_tl_tmp_loan.push(0);
        g_tc_nflags[nid as i64] = g_tc_nflags[nid as i64] | TCNF_TASK_PLACE;
        return true;
    }
    return false;
}

recursive fn tl_operands_entry(base: i64, cnt: i64, after: u32, resolved: u32) -> u32 {
    var saved: i64 = 0;
    var i = cnt - 1;
    while i >= 0 {
        if tl_suspends(g_tl_tmp_nodes[base + i]) {
            saved = i;
            break;
        }
        i -= 1;
    }
    i = 0;
    while i < saved {
        let on = g_tl_tmp_nodes[base + i];
        let ot = g_tl_tmp_types[base + i];
        let is_loan = g_tl_tmp_loan[base + i] != 0;
        if ot == NO_ID || tc_class_of(ot) != SC_FIXED || (!tc_is_flat(ot) && !is_loan) {
            tc_error_node(on, "an operand saved across await needs a fixed-size type without references");
            return after;
        }
        g_tl_ops.push(TlOp { nid: on, tid: ot });
        i += 1;
    }
    var cur = after;
    i = cnt - 1;
    while i >= 0 {
        if i < saved { g_tl_ops.pop(); }
        let on = g_tl_tmp_nodes[base + i];
        if on != resolved { cur = tl_entry(on, cur); }
        if tc_stopped() { return cur; }
        i -= 1;
    }
    return cur;
}

recursive fn tl_place_entry(place: u32, rhs: u32, compound: bool, after: u32) -> u32 {
    let base = g_tl_tmp_nodes.len;
    defer {
        if g_tl_tmp_nodes.len > base {
            g_tl_tmp_nodes.pop_n(g_tl_tmp_nodes.len - base);
            g_tl_tmp_types.pop_n(g_tl_tmp_types.len - base);
            g_tl_tmp_loan.pop_n(g_tl_tmp_loan.len - base);
        }
    }
    var root = NO_ID;
    if !tl_fixed_place(place, root) {
        tc_error_node(place, "an indexed or field location across await needs named fixed storage or a stable slice");
        return after;
    }
    if compound {
        g_tl_tmp_nodes.push(place);
        g_tl_tmp_types.push(tc_get_node_ty(place));
        g_tl_tmp_loan.push(0);
    }
    if rhs != NO_ID {
        g_tl_tmp_nodes.push(rhs);
        g_tl_tmp_types.push(tc_get_node_ty(rhs));
        g_tl_tmp_loan.push(0);
    }
    let reads = tl_read_var(NO_ID, root);
    let cnt = g_tl_tmp_nodes.len - base;
    return tl_operands_entry(base, cnt, tl_transfer(after, reads, NO_ID), place);
}

recursive fn tl_literal_entry(nid: u32, after: u32) -> u32 {
    let t = tc_get_node_ty(nid);
    if t == NO_ID || !tc_is_flat(t) ||
       (g_ast_types[t as i64].kind == TY_STRUCT && g_ast_structs[g_ast_types[t as i64].sub as i64].is_root) {
        tc_error_node(nid, "a literal containing await needs a type without references or root ownership");
        return after;
    }
    let base = g_tl_tmp_nodes.len;
    defer {
        if g_tl_tmp_nodes.len > base {
            g_tl_tmp_nodes.pop_n(g_tl_tmp_nodes.len - base);
            g_tl_tmp_types.pop_n(g_tl_tmp_types.len - base);
            g_tl_tmp_loan.pop_n(g_tl_tmp_loan.len - base);
        }
    }
    let n = g_ast_nodes[nid as i64];
    if n.kind == NK_STRUCTLIT {
        let sd = g_ast_slits[n.b as i64];
        if sd.spread != NO_ID {
            g_tl_tmp_nodes.push(sd.spread);
            g_tl_tmp_types.push(t);
            g_tl_tmp_loan.push(0);
        }
        var i: u32 = 0;
        while i < sd.inits_len {
            let fn_id = g_ast_inits[(sd.inits_off + i) as i64].val;
            g_tl_tmp_nodes.push(fn_id);
            g_tl_tmp_types.push(tc_get_node_ty(fn_id));
            g_tl_tmp_loan.push(0);
            i += 1;
        }
    } else if n.kind == NK_ARRAYLIT {
        let elem = if g_ast_types[t as i64].kind == TY_ARRAY || g_ast_types[t as i64].kind == TY_SLICE {
            g_ast_types[t as i64].sub
        } else {
            NO_ID
        };
        if (n.flags & NF_FLAG0) != 0 {
            g_tl_tmp_nodes.push(n.a);
            g_tl_tmp_types.push(elem);
            g_tl_tmp_loan.push(0);
        } else if (n.flags & NF_FLAG1) != 0 {
            g_tl_tmp_nodes.push(n.c);
            g_tl_tmp_types.push(tc_get_node_ty(n.c));
            g_tl_tmp_loan.push(0);
        } else {
            var i: u32 = 0;
            while i < n.b {
                let en = g_ast_node_ids[(n.a + i) as i64];
                g_tl_tmp_nodes.push(en);
                g_tl_tmp_types.push(elem);
                g_tl_tmp_loan.push(0);
                i += 1;
            }
        }
    }
    let cnt = g_tl_tmp_nodes.len - base;
    var last_s: i64 = cnt - 1;
    while last_s >= 0 && !tl_suspends(g_tl_tmp_nodes[base + last_s]) { last_s -= 1; }
    if last_s >= 0 {
        let lt = g_tl_tmp_types[base + last_s];
        if lt == NO_ID || tc_class_of(lt) != SC_FIXED || !tc_is_flat(lt) {
            tc_error_node(g_tl_tmp_nodes[base + last_s], "a suspended literal initializer needs a fixed-size type without references");
            return after;
        }
    }
    return tl_operands_entry(base, cnt, after, NO_ID);
}

recursive fn tl_loop_entry(body: u32, cond: u32, after: u32, can_skip: bool, binders: u32) -> u32 {
    let head = tl_add_step(NO_ID, NO_ID, NO_ID);
    g_tl_jumps.push(TlJump {
        on_break:    after,
        on_continue: head,
        defers:      g_tl_defers.len,
        is_loop:     true,
    });
    var iter_pt = tl_entry(body, head);
    g_tl_jumps.pop();
    if tc_stopped() { return head; }
    iter_pt = tl_transfer(iter_pt, NO_ID, binders);
    let test = if can_skip {
        var nh = tl_list_add(NO_ID, after);
        nh = tl_list_add(nh, iter_pt);
        tl_add_step(nh, NO_ID, NO_ID)
    } else {
        iter_pt
    };
    let cond_entry = tl_entry(cond, test);
    g_tl_steps[head as i64].next_head = tl_list_add(NO_ID, cond_entry);
    return head;
}

recursive fn tl_entry(nid: u32, after: u32) -> u32 {
    if nid == NO_ID || tc_stopped() { return after; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_CONSTFOR || k == NK_CONSTIF {
        return tl_entry(g_tc_naux[nid as i64], after);
    }
    if k == NK_BLOCK {
        let first = g_tl_defers.len;
        var i: u32 = 0;
        while i < n.b {
            let st_id = g_ast_node_ids[(n.a + i) as i64];
            if g_ast_nodes[st_id as i64].kind == NK_DEFER {
                let d_reads = tl_read_tree(g_ast_nodes[st_id as i64].a, NO_ID);
                g_tl_defers.push(d_reads);
            }
            i += 1;
        }
        var pt = tl_entry(n.c, tl_cleanup(after, first));
        var ri: i64 = (n.b as i64) - 1;
        while ri >= 0 && !tc_stopped() {
            let st_id = g_ast_node_ids[n.a + ri];
            if g_ast_nodes[st_id as i64].kind == NK_DEFER {
                g_tl_defers.pop();
            } else {
                pt = tl_entry(st_id, pt);
            }
            ri -= 1;
        }
        return pt;
    }
    if k == NK_CALL {
        let cd = g_ast_calls[n.b as i64];
        let has_recv = g_ast_nodes[n.a as i64].kind == NK_DOT && g_ast_nodes[n.a as i64].a != NO_ID;
        if cd.task_await != TAW_NONE {
            var nh = tl_list_add(NO_ID, tl_cleanup(0, 0));
            nh = tl_list_add(nh, after);
            let pt = tl_add_step(nh, NO_ID, NO_ID);
            if (g_tc_nflags[nid as i64] & TCNF_HAS_CINFO) != 0 {
                let cid = g_tc_naux[nid as i64];
                let ooff = g_tc_task_ops.len as u32;
                var oi: i64 = 0;
                while oi < g_tl_ops.len {
                    g_tc_task_ops.push(TcTaskOperand { nid: g_tl_ops[oi].nid, type_id: g_tl_ops[oi].tid });
                    oi += 1;
                }
                g_tc_calls[cid as i64].task_ops_off = ooff;
                g_tc_calls[cid as i64].task_ops_len = (g_tc_task_ops.len as u32) - ooff;
                if g_tl_seq_loans.len > 0 {
                    let prev_off = g_tc_calls[cid as i64].task_loans_off;
                    let prev_len = g_tc_calls[cid as i64].task_loans_len;
                    let loff = g_tc_task_loans.len as u32;
                    var pi_l: u32 = 0;
                    while pi_l < prev_len {
                        tl_loans_add_to(g_tc_task_loans, loff, g_tc_task_loans[(prev_off + pi_l) as i64]);
                        pi_l += 1;
                    }
                    var si_l: i64 = 0;
                    while si_l < g_tl_seq_loans.len {
                        tl_loans_add_to(g_tc_task_loans, loff, g_tl_seq_loans[si_l]);
                        si_l += 1;
                    }
                    g_tc_calls[cid as i64].task_loans_off = loff;
                    g_tc_calls[cid as i64].task_loans_len = (g_tc_task_loans.len as u32) - loff;
                }
            }
            g_tl_susps.push(TlSusp { call_nid: nid, point: pt });
            let op_n = if has_recv { g_ast_nodes[n.a as i64].a }
                       else if cd.args_len > 0 { g_ast_node_ids[cd.args_off as i64] }
                       else { NO_ID };
            return tl_entry(op_n, pt);
        }
        if tl_suspends(nid) {
            let bi = g_tc_nbi[nid as i64];
            let tot = cd.args_len + (if has_recv { 1 } else { 0 });
            if bi == B_ASSERT || bi == B_EXIT || (bi == B_PRINT && tot == 1) {
                let a0 = if has_recv { g_ast_nodes[n.a as i64].a } else { g_ast_node_ids[cd.args_off as i64] };
                return tl_entry(a0, after);
            }
            let has_ci = (g_tc_nflags[nid as i64] & TCNF_HAS_CINFO) != 0;
            let sp = g_tc_nsym[nid as i64];
            var bad_call = sp == NO_ID || sp >= g_tc_specs.len || bi != B_NONE;
            if !bad_call && has_ci {
                let ci = g_tc_calls[g_tc_naux[nid as i64] as i64];
                if ci.fv_body != NO_ID || (ci.flags & (CF_NATIVE_TASK | CF_TASK_SCOPE | CF_SCOPE_OP | CF_DISPATCH)) != 0 {
                    bad_call = true;
                }
            }
            if !bad_call && g_ast_nodes[n.a as i64].kind != NK_DOT && tl_suspends(n.a) {
                bad_call = true;
            }
            if bad_call {
                tc_error_node(nid, "await in an argument needs a direct function call");
                return after;
            }
            let base = g_tl_tmp_nodes.len;
            defer {
                if g_tl_tmp_nodes.len > base {
                    g_tl_tmp_nodes.pop_n(g_tl_tmp_nodes.len - base);
                    g_tl_tmp_types.pop_n(g_tl_tmp_types.len - base);
                    g_tl_tmp_loan.pop_n(g_tl_tmp_loan.len - base);
                }
            }
            let spec = g_tc_specs[sp as i64];
            if has_ci {
                let ci_tl = g_tc_calls[g_tc_naux[nid as i64] as i64];
                var ti_l: u32 = 0;
                while ti_l < ci_tl.task_args_len {
                    let tar = g_tc_task_arg_roots[(ci_tl.task_args_off + ti_l) as i64];
                    if tar.arg_node != NO_ID {
                        g_tl_op_loan_nid.push(tar.arg_node);
                        g_tl_op_loan_roots.push(tar.roots);
                    }
                    ti_l += 1;
                }
            }
            if has_ci && g_tc_calls[g_tc_naux[nid as i64] as i64].val_args_len > 0 {
                let ci_v = g_tc_calls[g_tc_naux[nid as i64] as i64];
                var vi: u32 = 0;
                while vi < ci_v.val_args_len && vi < spec.argtypes_len {
                    let an = g_tc_call_args[(ci_v.val_args_off + vi) as i64];
                    var at = g_tc_type_ids[(spec.argtypes_off + vi) as i64];
                    if vi == 0 && has_recv && (g_ast_nodes[n.a as i64].flags & NF_FLAG0) != 0 {
                        let rnt = tc_get_node_ty(g_ast_nodes[n.a as i64].a);
                        if rnt != NO_ID { at = rnt; }
                    }
                    g_tl_tmp_nodes.push(an);
                    g_tl_tmp_types.push(at);
                    g_tl_tmp_loan.push(if tc_is_ref_or_slice(at) || tc_task_holder_storage(at) { 1 } else { 0 });
                    vi += 1;
                }
            } else {
                var pi: u32 = 0;
                if has_recv {
                    let rn = g_ast_nodes[n.a as i64].a;
                    let rt = if pi < spec.argtypes_len { g_tc_type_ids[(spec.argtypes_off + pi) as i64] } else { tc_get_node_ty(rn) };
                    g_tl_tmp_nodes.push(rn);
                    g_tl_tmp_types.push(rt);
                    g_tl_tmp_loan.push(if tc_is_ref_or_slice(rt) || tc_task_holder_storage(rt) { 1 } else { 0 });
                    pi += 1;
                }
                var j: u32 = 0;
                while j < cd.args_len && pi < spec.argtypes_len {
                    let an = g_ast_node_ids[(cd.args_off + j) as i64];
                    let at = g_tc_type_ids[(spec.argtypes_off + pi) as i64];
                    g_tl_tmp_nodes.push(an);
                    g_tl_tmp_types.push(at);
                    g_tl_tmp_loan.push(if tc_is_ref_or_slice(at) || tc_task_holder_storage(at) { 1 } else { 0 });
                    j += 1;
                    pi += 1;
                }
            }
            let cnt = g_tl_tmp_nodes.len - base;
            let op_pt = tl_operands_entry(base, cnt, after, NO_ID);
            if has_recv && (g_ast_nodes[n.a as i64].flags & NF_FLAG0) != 0 {
                var nh_oc = tl_list_add(NO_ID, after);
                nh_oc = tl_list_add(nh_oc, op_pt);
                return tl_add_step(nh_oc, NO_ID, NO_ID);
            }
            return op_pt;
        }
        var pt = after;
        if (g_tc_nflags[nid as i64] & TCNF_HAS_CINFO) != 0 {
            let ci = g_tc_calls[g_tc_naux[nid as i64] as i64];
            if ci.fv_body != NO_ID {
                var fv_pt = tl_entry(ci.fv_body, pt);
                var pwr = NO_ID;
                var pk: u32 = 0;
                while pk < ci.fv_params_len {
                    pwr = tl_read_var(pwr, g_tc_var_ids[(ci.fv_params_off + pk) as i64]);
                    pk += 1;
                }
                fv_pt = tl_transfer(fv_pt, NO_ID, pwr);
                var nh_fv = tl_list_add(NO_ID, pt);
                nh_fv = tl_list_add(nh_fv, fv_pt);
                pt = tl_add_step(nh_fv, NO_ID, NO_ID);
            }
        }
        // Callee captured outer reads
        var creads = NO_ID;
        if g_tc_nbi[nid as i64] == B_NONE {
            let sp = g_tc_nsym[nid as i64];
            if sp != NO_ID && sp < g_tc_specs.len {
                var er = g_tc_specs[sp as i64].env_read_head;
                while er != NO_ID {
                    creads = tl_read_var(creads, g_tc_env_reads[er as i64].vid);
                    er = g_tc_env_reads[er as i64].next;
                }
            }
        }
        pt = tl_transfer(pt, creads, NO_ID);
        var aj: i64 = (cd.args_len as i64) - 1;
        while aj >= 0 {
            pt = tl_entry(g_ast_node_ids[cd.args_off + aj], pt);
            aj -= 1;
        }
        if has_recv {
            if (g_ast_nodes[n.a as i64].flags & NF_FLAG0) != 0 {
                var nh_opt = tl_list_add(NO_ID, after);
                nh_opt = tl_list_add(nh_opt, pt);
                pt = tl_add_step(nh_opt, NO_ID, NO_ID);
            }
            pt = tl_entry(g_ast_nodes[n.a as i64].a, pt);
        }
        else if n.a != NO_ID && (g_ast_nodes[n.a as i64].kind != NK_IDENT || g_tc_nsym[n.a as i64] != NO_ID) {
            pt = tl_entry(n.a, pt);
        }
        return pt;
    }
    if k == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        var written = NO_ID;
        if vd.names_len == 1 && vd.destruct_len == 0 {
            let vid = g_tc_nsym[nid as i64];
            if vid != NO_ID && vid < g_tc_vars.len {
                written = tl_read_var(written, vid);
                if vd.inits_len > 0 || tc_class_of(g_tc_vars[vid as i64].type_id) == SC_FIXED {
                    tl_add_local_decl(vid);
                }
                let v = g_tc_vars[vid as i64];
                var ci: u32 = 0;
                while ci < v.comps_len {
                    let cvid = g_tc_var_ids[(v.comps_off + ci) as i64];
                    written = tl_read_var(written, cvid);
                    tl_add_local_decl(cvid);
                    ci += 1;
                }
            }
        } else {
            let voff = g_tc_naux[nid as i64];
            var vi: u32 = 0;
            while vi < vd.names_len && (voff + vi) < g_tc_var_ids.len {
                let vid = g_tc_var_ids[(voff + vi) as i64];
                written = tl_read_var(written, vid);
                tl_add_local_decl(vid);
                vi += 1;
            }
        }
        var pt = tl_transfer(after, NO_ID, written);
        var ii: i64 = (vd.inits_len as i64) - 1;
        while ii >= 0 {
            pt = tl_entry(g_ast_node_ids[vd.inits_off + ii], pt);
            ii -= 1;
        }
        return pt;
    }
    if k == NK_ASSIGN {
        if g_ast_nodes[n.a as i64].kind == NK_IDENT {
            let vid = g_tc_nsym[n.a as i64];
            if vid != NO_ID && vid < g_tc_vars.len {
                let vt = g_tc_vars[vid as i64].type_id;
                let is_pointee = n.op != TK_DOTASSIGN && vt != NO_ID && g_ast_types[vt as i64].kind == TY_REF;
                if !is_pointee && vt != NO_ID {
                    let vtt = g_ast_types[vt as i64];
                    if (n.op == TK_DOTASSIGN && vtt.kind == TY_REF && !tc_is_rel_ref(vt)) ||
                       (n.op == TK_ASSIGN && vtt.kind == TY_SLICE) {
                        if tl_suspends(n.b) {
                            g_tc_nflags[nid as i64] = g_tc_nflags[nid as i64] | TCNF_TASK_PLACE;
                        }
                        let wr = tl_read_var(NO_ID, vid);
                        return tl_entry(n.b, tl_transfer(after, NO_ID, wr));
                    }
                    if vtt.kind == TY_BOOL || vtt.kind == TY_FLT ||
                       (vtt.kind == TY_INT && vtt.storage != IS_VARINT && (vtt.flags & TYF_HAS_IX) == 0) {
                        if n.op == TK_ASSIGN || tl_suspends(n.b) {
                            let wr = tl_read_var(NO_ID, vid);
                            let store = tl_transfer(after, NO_ID, wr);
                            if n.op == TK_ASSIGN { return tl_entry(n.b, store); }
                            let base = g_tl_tmp_nodes.len;
                            g_tl_tmp_nodes.push(n.a); g_tl_tmp_types.push(vt); g_tl_tmp_loan.push(0);
                            g_tl_tmp_nodes.push(n.b); g_tl_tmp_types.push(vt); g_tl_tmp_loan.push(0);
                            let res = tl_operands_entry(base, 2, store, NO_ID);
                            g_tl_tmp_nodes.pop_n(2); g_tl_tmp_types.pop_n(2); g_tl_tmp_loan.pop_n(2);
                            return res;
                        }
                    }
                }
            }
        }
    }
    if k == NK_IFEXPR {
        let yes = tl_entry(n.b, after);
        let no = tl_entry(n.c, after);
        var nh = tl_list_add(NO_ID, no);
        nh = tl_list_add(nh, yes);
        return tl_entry(n.a, tl_add_step(nh, NO_ID, NO_ID));
    }
    if k == NK_MATCHEXPR {
        var nh = NO_ID;
        var i: u32 = 0;
        while i < n.c {
            let aidx = (n.b + i) as i64;
            let body_pt = tl_entry(g_ast_arms[aidx].body, after);
            let bvid = if aidx < g_tc_arm_binder.len { g_tc_arm_binder[aidx] } else { NO_ID };
            let arm_pt = tl_transfer(body_pt, NO_ID, tl_read_var(NO_ID, bvid));
            nh = tl_list_add(nh, arm_pt);
            i += 1;
        }
        return tl_entry(n.a, tl_add_step(nh, NO_ID, NO_ID));
    }
    if k == NK_WHILE {
        return tl_loop_entry(n.b, n.a, after, true, NO_ID);
    }
    if k == NK_LOOPEXPR {
        return tl_loop_entry(n.a, NO_ID, after, false, NO_ID);
    }
    if k == NK_FORLOOP {
        let fd = g_ast_fors[n.b as i64];
        if tl_suspends(fd.body) {
            g_tc_nflags[nid as i64] = g_tc_nflags[nid as i64] | TCNF_FOR_TASK_RESUMABLE;
            let ik_f = g_tc_naux[nid as i64];
            if ik_f == IK_ARRAY || ik_f == IK_SLICE {
                var it_ty = tc_get_node_ty(fd.iter);
                if it_ty != NO_ID && g_ast_types[it_ty as i64].kind == TY_REF { it_ty = g_ast_types[it_ty as i64].sub; }
                if it_ty != NO_ID && (g_ast_types[it_ty as i64].kind == TY_ARRAY || g_ast_types[it_ty as i64].kind == TY_SLICE) &&
                   tc_class_of(g_ast_types[it_ty as i64].sub) != SC_FIXED {
                    g_tc_nflags[nid as i64] = g_tc_nflags[nid as i64] | TCNF_FOR_TASK_SEQ;
                }
            }
        }
        var bnd = tl_read_var(NO_ID, g_tc_nsym[nid as i64]);
        let idx_v = if n.b < g_tc_for_idx.len { g_tc_for_idx[n.b as i64] } else { NO_ID };
        bnd = tl_read_var(bnd, idx_v);
        let seq_owner = if n.b < g_tc_for_task_owner.len { g_tc_for_task_owner[n.b as i64] } else { NO_ID };
        if seq_owner != NO_ID { g_tl_seq_loans.push(seq_owner); }
        let head = tl_loop_entry(fd.body, NO_ID, after, true, bnd);
        if seq_owner != NO_ID { g_tl_seq_loans.pop(); }
        let ik = g_tc_naux[nid as i64];
        if ik == IK_ARRAY || ik == IK_SLICE {
            let is_res = (g_tc_nflags[nid as i64] & TCNF_FOR_TASK_RESUMABLE) != 0;
            let rng_n = if is_res && g_ast_nodes[fd.iter as i64].kind == NK_SLICEEXPR { fd.iter } else { NO_ID };
            var skip_rd = false;
            if rng_n != NO_ID {
                let robj = g_ast_nodes[rng_n as i64].a;
                let rty = tc_get_node_ty(robj);
                if rty != NO_ID && g_ast_types[rty as i64].kind == TY_REF { skip_rd = true; }
            }
            if !skip_rd {
                let rd_src = if rng_n != NO_ID { g_ast_nodes[rng_n as i64].a } else { fd.iter };
                g_tl_steps[head as i64].read_head = tl_read_tree(rd_src, g_tl_steps[head as i64].read_head);
            }
        }
        return tl_entry(fd.iter, head);
    }
    if k == NK_EARLYBLOCK {
        g_tl_jumps.push(TlJump {
            on_break:    after,
            on_continue: 0,
            defers:      g_tl_defers.len,
            is_loop:     false,
        });
        let pt = tl_entry(n.a, after);
        g_tl_jumps.pop();
        return pt;
    }
    if k == NK_RETURN {
        var pt = tl_cleanup(0, 0);
        var ri: i64 = (n.b as i64) - 1;
        while ri >= 0 {
            pt = tl_entry(g_ast_node_ids[n.a + ri], pt);
            ri -= 1;
        }
        return pt;
    }
    if k == NK_BREAK || k == NK_CONTINUE {
        let again = k == NK_CONTINUE;
        var ji = g_tl_jumps.len - 1;
        while ji >= 0 {
            if !again || g_tl_jumps[ji].is_loop {
                let tgt = if again { g_tl_jumps[ji].on_continue } else { g_tl_jumps[ji].on_break };
                let c_pt = tl_cleanup(tgt, g_tl_jumps[ji].defers);
                return if !again { tl_entry(n.a, c_pt) } else { c_pt };
            }
            ji -= 1;
        }
        return after;
    }
    if k == NK_BINARY && (n.op == TK_ANDAND || n.op == TK_OROR || n.op == TK_QQUESTION) {
        let rhs = tl_entry(n.b, after);
        var nh = tl_list_add(NO_ID, after);
        nh = tl_list_add(nh, rhs);
        return tl_entry(n.a, tl_add_step(nh, NO_ID, NO_ID));
    }
    if tl_suspends(nid) {
        if k == NK_ASSIGN && n.op != TK_DOTASSIGN {
            let is_pt = g_ast_nodes[n.a as i64].kind == NK_IDENT && g_tc_nsym[n.a as i64] != NO_ID &&
                        g_tc_vars[g_tc_nsym[n.a as i64] as i64].type_id != NO_ID &&
                        g_ast_types[g_tc_vars[g_tc_nsym[n.a as i64] as i64].type_id as i64].kind == TY_REF;
            if !is_pt {
                if tl_suspends(n.b) {
                    g_tc_nflags[nid as i64] = g_tc_nflags[nid as i64] | TCNF_TASK_PLACE;
                }
                return tl_place_entry(n.a, n.b, n.op != TK_ASSIGN, after);
            }
        }
        if k == NK_INCDEC {
            return tl_place_entry(n.a, NO_ID, false, after);
        }
        if k == NK_INDEX {
            if tl_suspends(n.b) { return tl_place_entry(nid, NO_ID, false, after); }
            return tl_entry(n.a, tl_entry(n.b, after));
        }
        if k == NK_STRUCTLIT || k == NK_ARRAYLIT {
            return tl_literal_entry(nid, after);
        }
        if k == NK_BINARY {
            var lt = tc_get_node_ty(n.a);
            let is_id = n.op == TK_DOTEQ || n.op == TK_DOTNEQ;
            if !is_id && lt != NO_ID && g_ast_types[lt as i64].kind == TY_REF &&
               (g_ast_types[lt as i64].flags & TYF_OPTIONAL) == 0 {
                lt = g_ast_types[lt as i64].sub;
            }
            if !is_id && g_ast_nodes[n.a as i64].kind == NK_NULLLIT {
                return tl_entry(n.b, after);
            }
            let base = g_tl_tmp_nodes.len;
            g_tl_tmp_nodes.push(n.a); g_tl_tmp_types.push(lt); g_tl_tmp_loan.push(0);
            g_tl_tmp_nodes.push(n.b); g_tl_tmp_types.push(tc_get_node_ty(n.b)); g_tl_tmp_loan.push(0);
            let res = tl_operands_entry(base, 2, after, NO_ID);
            g_tl_tmp_nodes.pop_n(2); g_tl_tmp_types.pop_n(2); g_tl_tmp_loan.pop_n(2);
            return res;
        }
        if k == NK_RANGEEXPR {
            let base = g_tl_tmp_nodes.len;
            g_tl_tmp_nodes.push(n.a); g_tl_tmp_types.push(tc_get_node_ty(n.a)); g_tl_tmp_loan.push(0);
            g_tl_tmp_nodes.push(n.b); g_tl_tmp_types.push(tc_get_node_ty(n.b)); g_tl_tmp_loan.push(0);
            let res = tl_operands_entry(base, 2, after, NO_ID);
            g_tl_tmp_nodes.pop_n(2); g_tl_tmp_types.pop_n(2); g_tl_tmp_loan.pop_n(2);
            return res;
        }
        if k == NK_UNARY && n.op != TK_BITAND { return tl_entry(n.a, after); }
        if k == NK_ASCAST { return tl_entry(n.a, after); }
        if k == NK_DOT { return if n.a != NO_ID { tl_entry(n.a, after) } else { after }; }
        tc_error_node(nid, "await is not supported in this expression position");
        return after;
    }
    return tl_transfer(after, tl_read_tree(nid, NO_ID), NO_ID);
}

// ============================================================================
// Backward Liveness Solver & Suspension Validation
// ============================================================================

fn tl_solve() {
    let nsteps = g_tl_steps.len;
    g_tl_queue.clear();
    g_tl_queued.clear();
    var i: i64 = 0;
    while i < nsteps {
        var nx = g_tl_steps[i].next_head;
        while nx != NO_ID {
            let tgt = g_tl_u32s[nx as i64].val;
            g_tl_steps[tgt as i64].pred_head = tl_list_add(g_tl_steps[tgt as i64].pred_head, i as u32);
            nx = g_tl_u32s[nx as i64].next;
        }
        g_tl_queue.push(i as u32);
        g_tl_queued.push(1);
        i += 1;
    }
    var qh: i64 = 0;
    while qh < g_tl_queue.len {
        let pt = g_tl_queue[qh];
        qh += 1;
        g_tl_queued[pt as i64] = 0;
        let step = g_tl_steps[pt as i64];
        var changed = false;
        var live = step.live_head;
        // Union step.reads into live
        var r = step.read_head;
        while r != NO_ID {
            let v = g_tl_u32s[r as i64].val;
            if !tl_list_has(live, v) { live = tl_list_add(live, v); changed = true; }
            r = g_tl_u32s[r as i64].next;
        }
        // Union (next.live \ step.written) into live
        var nx = step.next_head;
        while nx != NO_ID {
            let tgt = g_tl_u32s[nx as i64].val;
            var nl = g_tl_steps[tgt as i64].live_head;
            while nl != NO_ID {
                let v = g_tl_u32s[nl as i64].val;
                if !tl_list_has(step.write_head, v) && !tl_list_has(live, v) {
                    live = tl_list_add(live, v);
                    changed = true;
                }
                nl = g_tl_u32s[nl as i64].next;
            }
            nx = g_tl_u32s[nx as i64].next;
        }
        if changed {
            g_tl_steps[pt as i64].live_head = live;
            var pr = step.pred_head;
            while pr != NO_ID {
                let p = g_tl_u32s[pr as i64].val;
                if g_tl_queued[p as i64] == 0 {
                    g_tl_queue.push(p);
                    g_tl_queued[p as i64] = 1;
                }
                pr = g_tl_u32s[pr as i64].next;
            }
        }
    }
}

fn tc_record_task_loan_slice(base: u32, owner: u32) {
    if owner == NO_ID { return; }
    var i = base as i64;
    while i < g_tc_task_loans.len {
        if g_tc_task_loans[i] == owner { return; }
        i += 1;
    }
    g_tc_task_loans.push(owner);
    g_tc_has_task_loans = true;
}

fn tc_task_borrow_owner(at: u32, origin: TcRootAlt, msg: const u8[:],
                        holder_ty: u32, holder_contents: bool) -> u32 {
    let v = origin.root;
    let is_ex = (origin.flags & RAF_EXACT) != 0;
    let has_v = v != NO_ID && v != ROOT_STATIC && v < (g_tc_vars.len as u32);
    let indirect = holder_contents && has_v && tc_task_holder_storage(g_tc_vars[v as i64].type_id);
    if indirect || (holder_ty != NO_ID && (has_v || !is_ex)) {
        if !is_ex || !has_v || tc_is_temp(v) || g_tc_vars[v as i64].ru_mode != RU_NONE ||
           !tc_task_holder_storage(g_tc_vars[v as i64].type_id) ||
           (holder_ty != NO_ID && !tc_can_contain(tc_plain_of(g_tc_vars[v as i64].type_id), tc_plain_of(holder_ty))) {
            tc_error_node(at, "a task holder reference needs its own stable storage owner");
            return NO_ID;
        }
        g_tc_has_task_loans = true;
        g_tc_has_task_holder_loans = true;
        return v;
    }
    if !is_ex {
        tc_error_node(at, msg);
        return NO_ID;
    }
    if !has_v { return NO_ID; }
    if tc_is_temp(v) {
        tc_error_node(at, msg);
        return NO_ID;
    }
    let vd = g_tc_vars[v as i64];
    let t = vd.type_id;
    if t != NO_ID && tc_class_of(t) == SC_ROOT { return v; }
    if t == NO_ID || tc_is_ref_or_slice(t) || !tc_task_resident_storage(t) {
        tc_error_node(at, msg);
        return NO_ID;
    }
    if (vd.flags & VF_ISGLOBAL) != 0 && !tc_task_shared_storage(t) {
        let fixed_ext = tc_class_of(t) == SC_FIXED ||
                        (g_ast_types[t as i64].kind == TY_ARRAY && g_ast_types[t as i64].akind == AK_VAR);
        if !fixed_ext || !tc_task_stable_layout(t) {
            tc_error_node(at, msg);
            return NO_ID;
        }
    }
    return v;
}

fn tl_loans_add_to(loans: u32[>..<]&, base: i64, owner: u32) {
    if owner == NO_ID { return; }
    var i = base;
    while i < loans.len {
        if loans[i] == owner { return; }
        i += 1;
    }
    loans.push(owner);
    g_tc_has_task_loans = true;
}

fn tl_loans_add(owner: u32) {
    tl_loans_add_to(g_tl_loans, 0, owner);
}

fn tl_gtr_consider(v: u32) {
    if v == NO_ID || v >= g_tc_vars.len { return; }
    let t = g_tc_vars[v as i64].type_id;
    if t == NO_ID || tc_class_of(t) == SC_ROOT || tc_is_ref_or_slice(t) { return; }
    if tc_task_shared_storage(t) || tc_holds_plain_ref(t) {
        var i: i64 = 0;
        while i < g_tl_gtr_storage.len {
            if g_tl_gtr_storage[i] == v { return; }
            i += 1;
        }
        g_tl_gtr_storage.push(v);
    }
}

fn tl_global_task_referents(holder: u32) -> i32 {
    if !g_tl_gtr_inited {
        g_tl_gtr_inited = true;
        g_tl_gtr_storage.clear();
        var gi: i64 = 0;
        while gi < g_tc_glob_vids.len {
            let gv = g_tc_glob_vids[gi];
            tl_gtr_consider(gv);
            if gv < g_tc_vars.len {
                let gvd = g_tc_vars[gv as i64];
                var ci_g: u32 = 0;
                while ci_g < gvd.comps_len {
                    tl_gtr_consider(g_tc_var_ids[(gvd.comps_off + ci_g) as i64]);
                    ci_g += 1;
                }
            }
            gi += 1;
        }
    }
    if holder == NO_ID || holder >= g_tc_vars.len { return -1; }
    while g_tl_gtr_head.len <= holder { g_tl_gtr_head.push(-1); }
    let cached = g_tl_gtr_head[holder as i64];
    if cached != -1 { return if cached == -2 { -1 } else { cached }; }

    var head: i32 = -1;
    let hty = g_tc_vars[holder as i64].type_id;
    if hty != NO_ID {
        let pbase = g_tc_tmp_types2.len;
        let vbase = g_tc_tmp_vis.len;
        tc_collect_ref_pointees(hty, pbase, vbase);
        if g_tc_tmp_vis.len > vbase { g_tc_tmp_vis.pop_n(g_tc_tmp_vis.len - vbase); }
        var oi: i64 = 0;
        while oi < g_tl_gtr_storage.len {
            let owner = g_tl_gtr_storage[oi];
            let storage = tc_load_type(g_tc_vars[owner as i64].type_id);
            let shared = tc_task_shared_storage(storage);
            var fits = false;
            var follows = false;
            var pi = pbase;
            while pi < g_tc_tmp_types2.len {
                let part = g_tc_tmp_types2[pi];
                if tc_can_contain(storage, part) {
                    fits = true;
                    if tc_task_sealed_holder(part) { follows = true; }
                } else if tc_is_u8(part) && tc_viewable(storage) {
                    fits = true;
                }
                pi += 1;
            }
            if fits && (shared || follows) {
                g_sh_greach_seen.clear();
                g_sh_greach_cls.clear();
                g_sh_greach_cex.clear();
                if tc_gr_holds(holder, owner, storage) {
                    let eidx = g_tl_gtr_edges.len as i32;
                    g_tl_gtr_edges.push(TlGtrEdge { owner: owner, follows: follows, next: head });
                    head = eidx;
                }
            }
            oi += 1;
        }
        if g_tc_tmp_types2.len > pbase { g_tc_tmp_types2.pop_n(g_tc_tmp_types2.len - pbase); }
    }
    g_tl_gtr_head[holder as i64] = if head < 0 { -2 } else { head };
    return head;
}

fn tc_record_global_task_loans(at_nid: u32, holder: u32, loans: u32[>..<]&, base: i64) {
    if holder == NO_ID || holder >= g_tc_vars.len || tc_stopped() { return; }
    let pbase = g_tl_ps_pending.len;
    let sbase = g_tl_ps_seen.len;
    g_tl_ps_pending.push(holder);
    g_tl_ps_seen.push(holder);
    tl_loans_add_to(loans, base, holder);
    var i = pbase;
    while i < g_tl_ps_pending.len && !tc_stopped() {
        let next = g_tl_ps_pending[i];
        let nvd = g_tc_vars[next as i64];
        if nvd.ru_mode != RU_NONE || !tc_task_holder_storage(nvd.type_id) {
            g_tc_msg.clear();
            g_tc_msg.append("a task holder link needs stable storage for ");
            g_tc_msg.append(ast_str(nvd.name));
            tc_error_node(at_nid, g_tc_msg[..]);
            break;
        }
        var cur = tl_global_task_referents(next);
        while cur >= 0 {
            let e = g_tl_gtr_edges[cur as i64];
            tl_loans_add_to(loans, base, e.owner);
            if e.follows {
                var dup = false;
                var si = sbase;
                while si < g_tl_ps_seen.len {
                    if g_tl_ps_seen[si] == e.owner { dup = true; break; }
                    si += 1;
                }
                if !dup {
                    g_tl_ps_seen.push(e.owner);
                    g_tl_ps_pending.push(e.owner);
                }
            }
            cur = e.next;
        }
        i += 1;
    }
    if g_tl_ps_pending.len > pbase { g_tl_ps_pending.pop_n(g_tl_ps_pending.len - pbase); }
    if g_tl_ps_seen.len > sbase { g_tl_ps_seen.pop_n(g_tl_ps_seen.len - sbase); }
}

fn tc_add_global_task_referents(ctor_nid: u32, loans: u32[>..<]&, base: i64) {
    if ctor_nid == NO_ID || tc_stopped() { return; }
    if g_ast_nodes[ctor_nid as i64].kind != NK_CALL { return; }
    if (g_tc_nflags[ctor_nid as i64] & TCNF_HAS_CINFO) == 0 { return; }
    let ci = g_tc_calls[g_tc_naux[ctor_nid as i64] as i64];
    if (ci.flags & CF_TASK_BORROW_CONSUMED) == 0 { return; }
    var i: u32 = 0;
    while i < ci.task_args_len && !tc_stopped() {
        let tar = g_tc_task_arg_roots[(ci.task_args_off + i) as i64];
        if tc_task_input_holder_ref(tar.type_id) || tc_task_input_holder(tar.type_id) {
            var ri: i64 = 0;
            while ri < tar.roots.len && !tc_stopped() {
                let origin = tc_roots_get(tar.roots, ri);
                if origin.root != ROOT_STATIC && origin.root != NO_ID && origin.root < g_tc_vars.len {
                    let rvd = g_tc_vars[origin.root as i64];
                    if (rvd.flags & VF_ISGLOBAL) != 0 && tc_task_holder_storage(rvd.type_id) {
                        tc_record_global_task_loans(tar.arg_node, origin.root, loans, base);
                    }
                }
                ri += 1;
            }
        }
        i += 1;
    }
}

fn tl_roots_has_owner(r: TcRoots, owner: u32) -> bool {
    var i: i64 = 0;
    while i < r.len {
        if tc_roots_get(r, i).root == owner { return true; }
        i += 1;
    }
    return false;
}

fn tl_roots_all_exact(r: TcRoots) -> bool {
    var i: i64 = 0;
    while i < r.len {
        if (tc_roots_get(r, i).flags & RAF_EXACT) == 0 { return false; }
        i += 1;
    }
    return true;
}

recursive fn tl_reaches_var_ref(tid: u32, owner_storage: u32, vbase: i64) -> bool {
    if tid == NO_ID { return false; }
    let t = g_ast_types[tid as i64];
    if tc_is_ref_or_slice(tid) && !tc_is_rel_ref(tid) {
        if t.sub != NO_ID && tc_class_of(t.sub) != SC_FIXED &&
           tc_can_contain(owner_storage, tc_pointee_of(tid)) {
            return true;
        }
    }
    if t.kind == TY_REF || t.kind == TY_SLICE || t.kind == TY_ARRAY {
        return tl_reaches_var_ref(t.sub, owner_storage, vbase);
    }
    if t.kind == TY_STRUCT {
        let si = tc_get_struct_inst(tid);
        if si == NO_ID { return false; }
        let key = (si << 2) | 1;
        var vi = vbase;
        while vi < g_tl_ps_vis.len { if g_tl_ps_vis[vi] == key { return false; } vi += 1; }
        g_tl_ps_vis.push(key);
        let inst = g_tc_sinsts[si as i64];
        var fi: u32 = 0;
        while fi < inst.ftypes_len {
            if tl_reaches_var_ref(g_tc_type_ids[(inst.ftypes_off + fi) as i64], owner_storage, vbase) { return true; }
            fi += 1;
        }
        return false;
    }
    if t.kind == TY_ENUM {
        let ei = tc_get_enum_inst(tid);
        if ei == NO_ID { return false; }
        let key = (ei << 2) | 2;
        var vi = vbase;
        while vi < g_tl_ps_vis.len { if g_tl_ps_vis[vi] == key { return false; } vi += 1; }
        g_tl_ps_vis.push(key);
        let ein = g_tc_einsts[ei as i64];
        var vi_e: u32 = 0;
        while vi_e < ein.vft_len {
            let run = g_tc_vruns[(ein.vft_off + vi_e) as i64];
            var fi: u32 = 0;
            while fi < run.fields_len {
                if tl_reaches_var_ref(g_tc_type_ids[(run.ftypes_off + fi) as i64], owner_storage, vbase) { return true; }
                fi += 1;
            }
            vi_e += 1;
        }
        return false;
    }
    if t.kind == TY_VARIANT {
        let ei = tc_get_enum_inst(t.sub);
        if ei == NO_ID { return false; }
        let key = (((ei << 16) | (t.variant_idx & 0xFFFF)) << 2) | 3;
        var vi = vbase;
        while vi < g_tl_ps_vis.len { if g_tl_ps_vis[vi] == key { return false; } vi += 1; }
        g_tl_ps_vis.push(key);
        let run = g_tc_vruns[(g_tc_einsts[ei as i64].vft_off + t.variant_idx) as i64];
        var fi: u32 = 0;
        while fi < run.fields_len {
            if tl_reaches_var_ref(g_tc_type_ids[(run.ftypes_off + fi) as i64], owner_storage, vbase) { return true; }
            fi += 1;
        }
        return false;
    }
    return false;
}

fn tl_ps_visit_holder(v: u32, sbase: i64) {
    if v == NO_ID || v == ROOT_STATIC || v >= g_tc_vars.len { return; }
    if !tc_task_holder_storage(g_tc_vars[v as i64].type_id) { return; }
    var si = sbase;
    while si < g_tl_ps_seen.len {
        if g_tl_ps_seen[si] == v { return; }
        si += 1;
    }
    g_tl_ps_seen.push(v);
    g_tl_ps_pending.push(v);
}

fn tl_ps_add_source(ty: u32, direct: TcRoots, extra: TcRoots, field: i32, local: u32, operand: i32,
                    has_site: bool, site_ci: TcCallInfo, arr_base: i64) {
    let is_ref = tc_task_input_holder_ref(ty);
    let is_val = tc_task_input_holder(ty);
    let sampled = field >= 0 || local != NO_ID || operand >= 0;
    var src = TlSlotSrc {
        type_id:  ty,
        direct:   direct,
        indirect: extra,
        field:    field,
        local:    local,
        operand:  operand,
        holder:   sampled && (is_ref || is_val),
        graph:    is_val,
    };
    let pbase = g_tl_ps_pending.len;
    let sbase = g_tl_ps_seen.len;
    if src.holder || tc_task_holder_storage(ty) {
        var ri: i64 = 0;
        while ri < direct.len {
            tl_ps_visit_holder(tc_roots_get(direct, ri).root, sbase);
            ri += 1;
        }
        ri = 0;
        while ri < extra.len {
            tl_ps_visit_holder(tc_roots_get(extra, ri).root, sbase);
            ri += 1;
        }
    }
    var pi = pbase;
    while pi < g_tl_ps_pending.len {
        let owner = g_tl_ps_pending[pi];
        if (g_tc_vars[owner as i64].flags & VF_ISGLOBAL) != 0 {
            var cur = tl_global_task_referents(owner);
            while cur >= 0 {
                let e = g_tl_gtr_edges[cur as i64];
                let _ = tc_roots_add_alt(src.indirect, TcRootAlt { root: e.owner, from: NO_ID, flags: RAF_EXACT });
                if e.follows { tl_ps_visit_holder(e.owner, sbase); }
                cur = e.next;
            }
        } else if has_site {
            let lr_idx = tl_find_loan_root(site_ci, owner);
            if lr_idx >= 0 {
                let snap = g_tc_task_loan_roots[lr_idx].roots;
                let _ = tc_roots_add(src.indirect, snap);
                var ri2: i64 = 0;
                while ri2 < snap.len {
                    tl_ps_visit_holder(tc_roots_get(snap, ri2).root, sbase);
                    ri2 += 1;
                }
            }
        }
        pi += 1;
    }
    if g_tl_ps_pending.len > pbase { g_tl_ps_pending.pop_n(g_tl_ps_pending.len - pbase); }
    if g_tl_ps_seen.len > sbase { g_tl_ps_seen.pop_n(g_tl_ps_seen.len - sbase); }
    if is_ref {
        var ai = arr_base;
        while ai < g_tl_ps_arrays.len {
            if tl_roots_has_owner(src.indirect, g_tl_ps_arrays[ai]) {
                src.graph = true;
                break;
            }
            ai += 1;
        }
    }
    g_tl_ps_sources.push(src);
}

fn tl_ps_samples(src: TlSlotSrc, owner: u32) -> bool {
    if !src.holder || (!tl_roots_has_owner(src.direct, owner) && !tl_roots_has_owner(src.indirect, owner)) {
        return false;
    }
    if src.direct.unknown || src.indirect.unknown ||
       !tl_roots_all_exact(src.direct) || !tl_roots_all_exact(src.indirect) {
        return false;
    }
    if !src.graph { return true; }
    let vbase = g_tl_ps_vis.len;
    let bad = tl_reaches_var_ref(src.type_id, tc_load_type(g_tc_vars[owner as i64].type_id), vbase);
    if g_tl_ps_vis.len > vbase { g_tl_ps_vis.pop_n(g_tl_ps_vis.len - vbase); }
    return !bad;
}

fn tc_precise_task_slots(ctor_nid: u32, owners: const u32[:], whole_loans: const u32[:],
                         site_nid: u32, saved_base: i64, saved_len: i64) -> u32, u32 {
    let arr_base = g_tl_ps_arrays.len;
    var oi: i64 = 0;
    while oi < owners.len {
        let owner = owners[oi];
        if owner != NO_ID && owner < g_tc_vars.len {
            let ovd = g_tc_vars[owner as i64];
            if ovd.ru_mode == RU_NONE && ovd.type_id != NO_ID &&
               g_ast_types[ovd.type_id as i64].kind == TY_ARRAY &&
               g_ast_types[ovd.type_id as i64].akind == AK_LIMITED &&
               tc_task_holder_storage(ovd.type_id) {
                var in_whole = false;
                var wi: i64 = 0;
                while wi < whole_loans.len {
                    if whole_loans[wi] == owner { in_whole = true; break; }
                    wi += 1;
                }
                if !in_whole { g_tl_ps_arrays.push(owner); }
            }
        }
        oi += 1;
    }
    if g_tl_ps_arrays.len == arr_base { return 0, 0; }

    let has_site = site_nid != NO_ID && (g_tc_nflags[site_nid as i64] & TCNF_HAS_CINFO) != 0;
    let site_ci = if has_site { g_tc_calls[g_tc_naux[site_nid as i64] as i64] } else { TcCallInfo {} };
    let src_base = g_tl_ps_sources.len;

    if ctor_nid != NO_ID && g_ast_nodes[ctor_nid as i64].kind == NK_CALL &&
       (g_tc_nflags[ctor_nid as i64] & TCNF_HAS_CINFO) != 0 {
        let cci = g_tc_calls[g_tc_naux[ctor_nid as i64] as i64];
        if (cci.flags & CF_TASK_BORROW_CONSUMED) != 0 {
            var ai: u32 = 0;
            while ai < cci.task_args_len {
                let tar = g_tc_task_arg_roots[(cci.task_args_off + ai) as i64];
                if tar.field >= 0 {
                    var extra = TcRoots {};
                    var ej: u32 = 0;
                    while ej < cci.task_args_len {
                        let etar = g_tc_task_arg_roots[(cci.task_args_off + ej) as i64];
                        if etar.field < 0 && (-2 - etar.field) == tar.field {
                            extra = etar.roots;
                            break;
                        }
                        ej += 1;
                    }
                    tl_ps_add_source(tar.type_id, tar.roots, extra, tar.field, NO_ID, -1, has_site, site_ci, arr_base);
                }
                ai += 1;
            }
        }
    }
    var svi: i64 = 0;
    while svi < saved_len {
        let sb = g_tl_saved[saved_base + svi];
        tl_ps_add_source(sb.type_id, sb.roots, TcRoots {}, sb.field, sb.local, sb.operand, has_site, site_ci, arr_base);
        svi += 1;
    }
    var wli: i64 = 0;
    while wli < whole_loans.len {
        let owner = whole_loans[wli];
        if owner != NO_ID && owner < g_tc_vars.len && tc_task_holder_storage(g_tc_vars[owner as i64].type_id) {
            var rr = TcRoots {};
            tc_roots_set(rr, owner, true, NO_ID, false);
            tl_ps_add_source(g_tc_vars[owner as i64].type_id, rr, TcRoots {}, -1, NO_ID, -1, has_site, site_ci, arr_base);
        }
        wli += 1;
    }

    var write_ai = arr_base;
    var read_ai = arr_base;
    while read_ai < g_tl_ps_arrays.len {
        let owner = g_tl_ps_arrays[read_ai];
        var drop = false;
        var si = src_base;
        while si < g_tl_ps_sources.len {
            let src = g_tl_ps_sources[si];
            if (tc_task_resize_overlaps(owner, src.direct) || tc_task_resize_overlaps(owner, src.indirect)) &&
               !tl_ps_samples(src, owner) {
                drop = true;
                break;
            }
            si += 1;
        }
        if !drop {
            g_tl_ps_arrays[write_ai] = owner;
            write_ai += 1;
        }
        read_ai += 1;
    }
    if g_tl_ps_arrays.len > write_ai { g_tl_ps_arrays.pop_n(g_tl_ps_arrays.len - write_ai); }

    let out_off = g_tc_task_slots.len as u32;
    var si2 = src_base;
    while si2 < g_tl_ps_sources.len {
        let src = g_tl_ps_sources[si2];
        var ai2 = arr_base;
        while ai2 < g_tl_ps_arrays.len {
            let owner = g_tl_ps_arrays[ai2];
            if tl_ps_samples(src, owner) {
                g_tc_task_slots.push(TcTaskSlotLoan {
                    owner:   owner,
                    field:   src.field,
                    local:   src.local,
                    operand: src.operand,
                    type_id: src.type_id,
                    graph:   src.graph,
                });
            }
            ai2 += 1;
        }
        si2 += 1;
    }
    let out_len = (g_tc_task_slots.len as u32) - out_off;
    if g_tl_ps_sources.len > src_base { g_tl_ps_sources.pop_n(g_tl_ps_sources.len - src_base); }
    if g_tl_ps_arrays.len > arr_base { g_tl_ps_arrays.pop_n(g_tl_ps_arrays.len - arr_base); }
    return out_off, out_len;
}

fn tl_keep_local(v: u32, live_h: u32&) {
    if v == NO_ID { return; }
    if !tl_list_has(live_h, v) {
        live_h = tl_list_add(live_h, v);
        g_tl_work.push(v);
    }
}

fn tl_in_task_vals(ci: TcCallInfo, v: u32) -> bool {
    var i: u32 = 0;
    while i < ci.task_vals_len {
        if g_tc_task_vals[(ci.task_vals_off + i) as i64] == v { return true; }
        i += 1;
    }
    return false;
}

fn tl_find_loan_root(ci: TcCallInfo, v: u32) -> i64 {
    var i: u32 = 0;
    while i < ci.task_lroots_len {
        let idx = (ci.task_lroots_off + i) as i64;
        if g_tc_task_loan_roots[idx].vid == v { return idx; }
        i += 1;
    }
    return -1;
}

fn tl_keep_borrow_owner(call_nid: u32, ci: TcCallInfo, roots: TcRoots, ty: u32,
                        loan_kind: const u8[:], loan_name: const u8[:], live_h: u32&) {
    if ty == NO_ID || tc_stopped() { return; }
    g_tc_msg2.clear();
    g_tc_msg2.append(loan_kind);
    g_tc_msg2.append(loan_name);
    g_tc_msg2.append(" across await needs a stable storage owner");
    let msg_sp = ast_text_add(g_tc_msg2[..]);
    let is_opt = (g_ast_types[ty as i64].flags & TYF_OPTIONAL) != 0;
    if roots.unknown || (roots.len == 0 && tc_is_ref_or_slice(ty) && !is_opt) {
        tc_error_node(call_nid, ast_str(msg_sp));
        return;
    }
    let holder = if tc_task_input_holder_ref(ty) { tc_load_type(g_ast_types[ty as i64].sub) } else { NO_ID };
    let holder_contents = tc_task_holder_storage(ty);
    var ri: i64 = 0;
    while ri < roots.len && !tc_stopped() {
        let origin = tc_roots_get(roots, ri);
        if tc_task_input_lifetime(origin.root, g_tl_spec) { ri += 1; continue; }
        let owner = tc_task_borrow_owner(call_nid, origin, ast_str(msg_sp), holder, holder_contents);
        if tc_stopped() { return; }
        if owner == NO_ID { ri += 1; continue; }
        let ovd = g_tc_vars[owner as i64];
        let seal = holder != NO_ID || (holder_contents && tc_task_holder_storage(ovd.type_id));
        if (ovd.flags & VF_ISGLOBAL) != 0 {
            if seal {
                tc_record_global_task_loans(call_nid, owner, g_tl_loans, 0);
            } else if tc_task_shared_storage(ovd.type_id) {
                tl_loans_add(owner);
            }
            ri += 1;
            continue;
        }
        let loc_ok = tl_is_local_decl(owner) || (ovd.comp_owner != NO_ID && tl_is_local_decl(ovd.comp_owner));
        if !loc_ok || !tl_in_task_vals(ci, owner) {
            tc_error_node(call_nid, ast_str(msg_sp));
            return;
        }
        tl_keep_local(owner, live_h);
        if tc_class_of(ovd.type_id) == SC_FIXED {
            g_tc_vars[owner as i64].flags = g_tc_vars[owner as i64].flags | VF_TASK_PINNED;
        }
        if seal { tl_loans_add(owner); }
        ri += 1;
    }
}

fn tl_keep_root(call_nid: u32, owner: u32, live_h: u32&) {
    g_tc_vars[owner as i64].flags = g_tc_vars[owner as i64].flags | VF_TASK_PINNED;
    let vd = g_tc_vars[owner as i64];
    var ci: u32 = 0;
    while ci < vd.comps_len && !tc_stopped() {
        let comp = g_tc_var_ids[(vd.comps_off + ci) as i64];
        if comp != NO_ID && comp < g_tc_vars.len {
            let ct = g_tc_vars[comp as i64].type_id;
            if ct != NO_ID && !tc_task_resident_storage(ct) &&
               !(tc_is_ref_or_slice(ct) && !tc_is_rel_ref(ct)) &&
               !tc_task_holder_storage(ct) {
                g_tc_msg.clear();
                g_tc_msg.append("root component ");
                g_tc_msg.append(ast_str(g_tc_vars[comp as i64].name));
                g_tc_msg.append(" needs task-resident storage");
                tc_error_node(call_nid, g_tc_msg[..]);
                return;
            }
            tl_keep_local(comp, live_h);
            if ct != NO_ID && tc_class_of(ct) == SC_FIXED {
                g_tc_vars[comp as i64].flags = g_tc_vars[comp as i64].flags | VF_TASK_PINNED;
            }
        }
        ci += 1;
    }
}

fn tl_check_spec(spec_id: u32) {
    let sp = g_tc_specs[spec_id as i64];
    if sp.body == NO_ID || (sp.flags & SPF_FAILED) != 0 { return; }
    tl_reset(spec_id);
    let _ = tl_entry(sp.body, 0);
    if tc_stopped() { return; }
    if g_tl_susps.len == 0 { return; }
    tl_solve();
    var si: i64 = 0;
    while si < g_tl_susps.len && !tc_stopped() {
        let su = g_tl_susps[si];
        var live_h = g_tl_steps[su.point as i64].live_head;
        var retained_h = live_h;
        let has_ci = (g_tc_nflags[su.call_nid as i64] & TCNF_HAS_CINFO) != 0;
        let cid = if has_ci { g_tc_naux[su.call_nid as i64] } else { NO_ID };
        let ci = if has_ci { g_tc_calls[cid as i64] } else { TcCallInfo {} };

        g_tl_work.clear();
        g_tl_loans.clear();
        g_tl_whole_loans.clear();
        let saved_base = g_tl_saved.len;
        if has_ci {
            var li_0: u32 = 0;
            while li_0 < ci.task_loans_len {
                let lo = g_tc_task_loans[(ci.task_loans_off + li_0) as i64];
                tl_loans_add(lo);
                g_tl_whole_loans.push(lo);
                li_0 += 1;
            }
        }
        var cur = live_h;
        while cur != NO_ID {
            g_tl_work.push(g_tl_u32s[cur as i64].val);
            cur = g_tl_u32s[cur as i64].next;
        }

        // 1. Saved operand loans across suspension
        if has_ci {
            var oi: u32 = 0;
            while oi < ci.task_ops_len && !tc_stopped() {
                let op = g_tc_task_ops[(ci.task_ops_off + oi) as i64];
                var li_o: i64 = g_tl_op_loan_nid.len - 1;
                while li_o >= 0 {
                    if g_tl_op_loan_nid[li_o] == op.nid {
                        tl_keep_borrow_owner(su.call_nid, ci, g_tl_op_loan_roots[li_o], op.type_id, "argument loan", "", live_h);
                        g_tl_saved.push(TlSavedBorrow {
                            type_id: op.type_id,
                            roots:   g_tl_op_loan_roots[li_o],
                            operand: oi as i32,
                        });
                        break;
                    }
                    li_o -= 1;
                }
                oi += 1;
            }
        }

        // 2. Awaited child task borrowed arguments (`src/typecheck_task_liveness.h:498-501`)
        let cn = g_ast_nodes[su.call_nid as i64];
        let ccd = g_ast_calls[cn.b as i64];
        var ch_n = NO_ID;
        if ccd.task_await == TAW_CHILD && !tc_stopped() {
            let has_r = g_ast_nodes[cn.a as i64].kind == NK_DOT && g_ast_nodes[cn.a as i64].a != NO_ID;
            ch_n = if has_r { g_ast_nodes[cn.a as i64].a }
                   else if ccd.args_len > 0 { g_ast_node_ids[ccd.args_off as i64] }
                   else { NO_ID };
            if ch_n != NO_ID && g_ast_nodes[ch_n as i64].kind == NK_CALL &&
               (g_tc_nflags[ch_n as i64] & TCNF_HAS_CINFO) != 0 {
                let ch_ci = g_tc_calls[g_tc_naux[ch_n as i64] as i64];
                if (ch_ci.flags & CF_TASK_BORROW_CONSUMED) != 0 {
                    var ai: u32 = 0;
                    while ai < ch_ci.task_args_len && !tc_stopped() {
                        let tar = g_tc_task_arg_roots[(ch_ci.task_args_off + ai) as i64];
                        tl_keep_borrow_owner(su.call_nid, ci, tar.roots, tar.type_id, "child task argument", "", live_h);
                        ai += 1;
                    }
                }
            }
        }

        // 3. Transitive worklist over live locals, root components, saved refs/slices/holders
        var wi: i64 = 0;
        while wi < g_tl_work.len && !tc_stopped() {
            let v = g_tl_work[wi];
            wi += 1;
            if v == NO_ID || v >= g_tc_vars.len { continue; }
            let vd = g_tc_vars[v as i64];
            let t = vd.type_id;
            if t == NO_ID || ast_span_eq_str(vd.name, "closure#env") { continue; }
            if tc_class_of(t) == SC_ROOT && tl_is_local_decl(v) {
                tl_keep_root(su.call_nid, v, live_h);
                if tc_stopped() { break; }
                var rci: u32 = 0;
                while rci < vd.comps_len {
                    let comp = g_tc_var_ids[(vd.comps_off + rci) as i64];
                    if comp != NO_ID { retained_h = tl_list_add(retained_h, comp); }
                    rci += 1;
                }
            }
            let lr_idx = tl_find_loan_root(ci, v);
            if lr_idx >= 0 {
                let tk = g_ast_types[t as i64].kind;
                let lk = if tk == TY_SLICE { "slice " }
                         else if tk == TY_REF { "reference " }
                         else { "borrowed fields of " };
                tl_keep_borrow_owner(su.call_nid, ci, g_tc_task_loan_roots[lr_idx].roots, t,
                                     lk, ast_str(vd.name), live_h);
                if tc_stopped() { break; }
                if tk == TY_REF && !tc_is_rel_ref(t) {
                    g_tc_vars[v as i64].flags = g_tc_vars[v as i64].flags | VF_TASK_SAVED_REF;
                }
            }
        }

        // 4. Commit task_loans, compute precise slot loans, and filter task_values
        if !tc_stopped() && has_ci {
            var lri: u32 = 0;
            while lri < ci.task_lroots_len {
                let lr = g_tc_task_loan_roots[(ci.task_lroots_off + lri) as i64];
                if lr.vid != NO_ID && lr.vid < g_tc_vars.len && tl_list_has(retained_h, lr.vid) {
                    g_tl_saved.push(TlSavedBorrow {
                        type_id: g_tc_vars[lr.vid as i64].type_id,
                        roots:   lr.roots,
                        local:   lr.vid,
                    });
                }
                lri += 1;
            }
            let sl_off, sl_len = tc_precise_task_slots(ch_n, g_tl_loans[..], g_tl_whole_loans[..],
                                                       su.call_nid, saved_base, g_tl_saved.len - saved_base);
            g_tc_calls[cid as i64].task_slots_off = sl_off;
            g_tc_calls[cid as i64].task_slots_len = sl_len;

            let loff_out = g_tc_task_loans.len as u32;
            var li_w: i64 = 0;
            while li_w < g_tl_loans.len {
                g_tc_task_loans.push(g_tl_loans[li_w]);
                li_w += 1;
            }
            g_tc_calls[cid as i64].task_loans_off = loff_out;
            g_tc_calls[cid as i64].task_loans_len = (g_tc_task_loans.len as u32) - loff_out;

            let lv_off = g_tc_task_vals.len as u32;
            let dd_off = g_tc_task_deads.len as u32;
            var vi: u32 = 0;
            while vi < ci.task_vals_len && !tc_stopped() {
                let tv = g_tc_task_vals[(ci.task_vals_off + vi) as i64];
                if !tl_list_has(live_h, tv) {
                    g_tc_task_deads.push(tv);
                    vi += 1;
                    continue;
                }
                g_tc_task_vals.push(tv);
                if tv < g_tc_vars.len {
                    let tvd = g_tc_vars[tv as i64];
                    let tt = tvd.type_id;
                    if tt != NO_ID && !ast_span_eq_str(tvd.name, "closure#env") && (tvd.flags & VF_TASK_PINNED) == 0 {
                        let tsc = tc_class_of(tt);
                        let has_lr = tl_find_loan_root(ci, tv) >= 0;
                        let is_loc = tl_is_local_decl(tv) || (tvd.comp_owner != NO_ID && tl_is_local_decl(tvd.comp_owner));
                        if tsc != SC_FIXED && !tc_is_ref_or_slice(tt) && is_loc &&
                           (tc_task_resident_storage(tt) || (has_lr && tvd.ru_mode == RU_NONE)) {
                            g_tc_vars[tv as i64].flags = g_tc_vars[tv as i64].flags | VF_TASK_STORAGE;
                        } else if has_lr && tsc == SC_FIXED {
                            // Saved ref/slice/fixed holder verified above
                        } else {
                            let flat_handle = tc_is_erased_task_type(tt) ||
                                (g_ast_types[tt as i64].kind == TY_STRUCT &&
                                 (g_ast_structs[g_ast_types[tt as i64].sub as i64].task_frame ||
                                  ((g_ast_types[tt as i64].flags & TYF_OWNS) != 0 && tc_is_flat(tc_with_ownership(tt, false)))));
                            if tsc != SC_FIXED || (!tc_is_flat(tt) && !flat_handle) {
                                g_tc_msg.clear();
                                g_tc_msg.append("task frame value ");
                                g_tc_msg.append(ast_str(tvd.name));
                                g_tc_msg.append(" needs a fixed-size type without references");
                                tc_error_node(su.call_nid, g_tc_msg[..]);
                            }
                        }
                    }
                }
                vi += 1;
            }
            g_tc_calls[cid as i64].task_vals_off = lv_off;
            g_tc_calls[cid as i64].task_vals_len = (g_tc_task_vals.len as u32) - lv_off;
            g_tc_calls[cid as i64].task_deads_off = dd_off;
            g_tc_calls[cid as i64].task_deads_len = (g_tc_task_deads.len as u32) - dd_off;
        }
        if g_tl_saved.len > saved_base { g_tl_saved.pop_n(g_tl_saved.len - saved_base); }
        g_tl_steps[su.point as i64].live_head = live_h;
        si += 1;
    }
}

fn tc_check_task_liveness_program() {
    if tc_stopped() { return; }
    var si: i64 = 0;
    while si < g_tc_specs.len && !tc_stopped() {
        let sp = g_tc_specs[si];
        if (sp.flags & SPF_FAILED) == 0 {
            let f = g_ast_fns[sp.fn_id as i64];
            if (f.flags2 & FNF2_TASK_FLOW) != 0 {
                tl_check_spec(si as u32);
            }
            if !tc_stopped() && (f.flags2 & FNF2_TASK_JOIN) != 0 {
                // Validate task initial frame inputs (`src/typecheck_types.h:115-122`) and owned params
                if sp.argtypes_len >= 1 {
                    let init_ty = g_tc_type_ids[sp.argtypes_off as i64];
                    if init_ty != NO_ID && g_ast_types[init_ty as i64].kind == TY_STRUCT {
                        let st_id = g_ast_types[init_ty as i64].sub;
                        let st = g_ast_structs[st_id as i64];
                        let st_i = tc_get_struct_inst(init_ty);
                        if st_i != NO_ID && !tc_stopped() {
                            let inst = g_tc_sinsts[st_i as i64];
                            let is_comb = st.task_join != NO_ID && st.task_join < g_tc_fn_comb_len.len &&
                                          g_tc_fn_comb_len[st.task_join as i64] > 0;
                            let owning_frame = st.task_join != NO_ID;
                            var has_non_erased_own = false;
                            var fi: u32 = 0;
                            while fi < inst.ftypes_len && !tc_stopped() {
                                let ft = g_tc_type_ids[(inst.ftypes_off + fi) as i64];
                                if ft != NO_ID {
                                    if tc_has_ownership(ft) && !tc_is_erased_task_type(ft) {
                                        has_non_erased_own = true;
                                    }
                                    if st.task_frame {
                                        let fc = tc_class_of(ft);
                                        let ft_owns = (g_ast_types[ft as i64].flags & TYF_OWNS) != 0;
                                        let comb_child = is_comb && g_ast_types[ft as i64].kind == TY_STRUCT &&
                                                         g_ast_structs[g_ast_types[ft as i64].sub as i64].task_join != NO_ID;
                                        let bad_ft = fc != SC_FIXED ||
                                                     (!tc_is_flat(ft) && !(owning_frame && ft_owns) && !comb_child &&
                                                      !(st.task_join != NO_ID && (tc_task_input_borrow(ft) || tc_task_input_holder(ft))));
                                        if bad_ft {
                                            let fld = g_ast_fields[(st.fields_off + fi) as i64];
                                            g_tc_msg.clear();
                                            if st.task_join != NO_ID && tc_is_ref_or_slice(ft) && !tc_is_rel_ref(ft) {
                                                g_tc_msg.append("borrowed task input ");
                                                g_tc_msg.append(ast_str(fld.name));
                                                g_tc_msg.append(" needs a stable layout within one backing owner");
                                            } else {
                                                g_tc_msg.append("task frame value ");
                                                g_tc_msg.append(ast_str(fld.name));
                                                g_tc_msg.append(" needs a fixed-size type without references");
                                            }
                                            tc_error_at(st.fileidx, fld.line, fld.col, g_tc_msg[..]);
                                            break;
                                        }
                                    }
                                }
                                fi += 1;
                            }
                            if !tc_stopped() && has_non_erased_own && !is_comb &&
                               (f.flags2 & (FNF2_TASK_FOREIGN | FNF2_TASK_ERASED)) == 0 &&
                               f.task_cleanup == NO_ID {
                                tc_error_at(f.fileidx, f.line, f.col,
                                            "an owned async parameter needs a leading defer to release it before the first poll");
                            }
                        }
                    }
                }
                // Validate task_join return types (`src/typecheck_calls.h:4805-4816`)
                if !tc_stopped() {
                    let is_foreign = (f.flags2 & FNF2_TASK_FOREIGN) != 0;
                    var ri: u32 = 0;
                    while ri < sp.rets_len && !tc_stopped() {
                        let res = g_tc_type_ids[(sp.rets_off + ri) as i64];
                        if res != NO_ID && g_ast_types[res as i64].kind != TY_VOID {
                            let r_owns = (g_ast_types[res as i64].flags & TYF_OWNS) != 0;
                            let owned_handle = !is_foreign && r_owns && g_ast_types[res as i64].kind == TY_STRUCT &&
                                               tc_is_flat(tc_with_ownership(res, false));
                            let flat_value = !is_foreign && tc_class_of(res) != SC_ROOT && tc_is_flat(res);
                            let foreign_ok = is_foreign && tc_class_of(res) == SC_FIXED && tc_is_flat(res);
                            if !owned_handle && !flat_value && !foreign_ok {
                                tc_error_at(f.fileidx, f.line, f.col,
                                            "an async result needs a value without references or an owned handle");
                            }
                        }
                        ri += 1;
                    }
                }
            }
        }
        si += 1;
    }
    // Also validate all concrete task_frame structs (including unreached async fns)
    var sti: i64 = 0;
    while sti < g_ast_structs.len && !tc_stopped() {
        let st = g_ast_structs[sti];
        if st.task_frame && st.generics_len == 0 && sti < g_tc_st_insts.len {
            let inst_id = g_tc_st_insts[sti];
            if inst_id != NO_ID {
                let inst = g_tc_sinsts[inst_id as i64];
                let is_comb = st.task_join != NO_ID && st.task_join < g_tc_fn_comb_len.len &&
                              g_tc_fn_comb_len[st.task_join as i64] > 0;
                let owning_frame = st.task_join != NO_ID;
                var fi: u32 = 0;
                while fi < inst.ftypes_len && !tc_stopped() {
                    let ft = g_tc_type_ids[(inst.ftypes_off + fi) as i64];
                    if ft != NO_ID {
                        let fc = tc_class_of(ft);
                        let ft_owns = (g_ast_types[ft as i64].flags & TYF_OWNS) != 0;
                        let comb_child = is_comb && g_ast_types[ft as i64].kind == TY_STRUCT &&
                                         g_ast_structs[g_ast_types[ft as i64].sub as i64].task_join != NO_ID;
                        let bad_ft = fc != SC_FIXED ||
                                     (!tc_is_flat(ft) && !(owning_frame && ft_owns) && !comb_child &&
                                      !(st.task_join != NO_ID && (tc_task_input_borrow(ft) || tc_task_input_holder(ft))));
                        if bad_ft {
                            let fld = g_ast_fields[(st.fields_off + fi) as i64];
                            g_tc_msg.clear();
                            if st.task_join != NO_ID && tc_is_ref_or_slice(ft) && !tc_is_rel_ref(ft) {
                                g_tc_msg.append("borrowed task input ");
                                g_tc_msg.append(ast_str(fld.name));
                                g_tc_msg.append(" needs a stable layout within one backing owner");
                            } else {
                                g_tc_msg.append("task frame value ");
                                g_tc_msg.append(ast_str(fld.name));
                                g_tc_msg.append(" needs a fixed-size type without references");
                            }
                            tc_error_at(st.fileidx, fld.line, fld.col, g_tc_msg[..]);
                            break;
                        }
                    }
                    fi += 1;
                }
            }
        }
        sti += 1;
    }
    g_tl_susp_cache.clear();
}
