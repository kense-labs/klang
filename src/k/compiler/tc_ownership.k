// Pure-K self-hosted compiler — ownership resource flow & pure function
// verification passes (port of `src/typecheck_ownership.h`).
//
// Performance & §7.8 safety design:
// - Fast-path skip when a program has no owned/async or no pure functions.
// - Flat global pools (`g_rf_*`) replace C++ std::map/std::set; linear scans
//   over typical 1-4 live owned values are cache-resident and allocation-free.
// - Zero local resizable arrays in recursive functions.

import strutil;
import .token;
import .ast;
import .builtins;
import .program;
import .tc_state;
import .tc_types;
import .tc_safety;
import .tc_shrink;
import .tc_task_liveness;

// ============================================================================
// ResourceFlow (Ownership & Linear Resource Transfer Verification)
// ============================================================================

struct TcRfOwner {
    vid:         u32  = NO_ID,
    scope:       i32  = 0,
    cleanup:     i32  = 0,
    err_cleanup: i32  = 0,
    moved:       bool = false,
}

struct TcRfTaskOwner {
    ctrl:        u32  = NO_ID,
    slot:        u32  = 0,
    scope:       i32  = 0,
    cleanup:     i32  = 0,
    err_cleanup: i32  = 0,
    moved:       bool = false,
}

struct TcRfSlot {
    ctrl: u32 = NO_ID,
    slot: u32 = 0,
}

struct TcRfFlow {
    live:      bool = true,
    cont_used: bool = false,
    own_off:   u32  = 0,
    own_len:   u32  = 0,
    task_off:  u32  = 0,
    task_len:  u32  = 0,
    cons_off:  u32  = 0,
    cons_len:  u32  = 0,
    res_off:   u32  = 0,
    res_len:   u32  = 0,
}

struct TcRfJump {
    scope:        i32      = 0,
    is_loop:      bool     = false,
    moves_result: bool     = false,
    entry:        TcRfFlow = TcRfFlow {},
    exits:        TcRfFlow = TcRfFlow { live: false },
}

var g_rf_owners:        TcRfOwner[>..<]     = [];
var g_rf_tasks:         TcRfTaskOwner[>..<] = [];
var g_rf_cons:          TcRfSlot[>..<]      = [];
var g_rf_res:           TcRfSlot[>..<]      = [];
var g_rf_active_defers: u32[>..<]           = [];
var g_rf_jumps:         TcRfJump[>..<]      = [];
var g_rf_dreads:        u32[>..<]           = [];
var g_rf_dread_base:    i64[>..<]           = [];
var g_rf_ctrl_vids:     u32[>..<]           = [];
var g_rf_ctrl_lvls:     i32[>..<]           = [];
var g_rf_borrows:       u32[>..<]           = [];

var g_rf_spec:          u32      = NO_ID;
var g_rf_flow:          TcRfFlow = TcRfFlow {};
var g_rf_scope:         i32      = 1;
var g_rf_pending:       i32      = 0;
var g_rf_in_cleanup:    bool     = false;
var g_rf_in_normal_ret: bool     = false;

fn rf_reset_state() {
    g_rf_owners.clear();
    g_rf_tasks.clear();
    g_rf_cons.clear();
    g_rf_res.clear();
    g_rf_active_defers.clear();
    g_rf_jumps.clear();
    g_rf_dreads.clear();
    g_rf_dread_base.clear();
    g_rf_ctrl_vids.clear();
    g_rf_ctrl_lvls.clear();
    g_rf_borrows.clear();
    g_rf_spec = NO_ID;
    g_rf_flow = TcRfFlow { live: true };
    g_rf_scope = 1;
    g_rf_pending = 0;
    g_rf_in_cleanup = false;
}

fn rf_clone_flow(src: TcRfFlow) -> TcRfFlow {
    var out = TcRfFlow {
        live:      src.live,
        cont_used: src.cont_used,
        own_off:   g_rf_owners.len as u32,
        own_len:   src.own_len,
        task_off:  g_rf_tasks.len as u32,
        task_len:  src.task_len,
        cons_off:  g_rf_cons.len as u32,
        cons_len:  src.cons_len,
        res_off:   g_rf_res.len as u32,
        res_len:   src.res_len,
    };
    var i: u32 = 0;
    while i < src.own_len {
        g_rf_owners.push(g_rf_owners[(src.own_off + i) as i64]);
        i += 1;
    }
    i = 0;
    while i < src.task_len {
        g_rf_tasks.push(g_rf_tasks[(src.task_off + i) as i64]);
        i += 1;
    }
    i = 0;
    while i < src.cons_len {
        g_rf_cons.push(g_rf_cons[(src.cons_off + i) as i64]);
        i += 1;
    }
    i = 0;
    while i < src.res_len {
        g_rf_res.push(g_rf_res[(src.res_off + i) as i64]);
        i += 1;
    }
    return out;
}

fn rf_find_owner(fl: TcRfFlow, vid: u32) -> i64 {
    var i: u32 = 0;
    while i < fl.own_len {
        let idx = (fl.own_off + i) as i64;
        if g_rf_owners[idx].vid == vid { return idx; }
        i += 1;
    }
    return -1;
}

fn rf_find_task(fl: TcRfFlow, ctrl: u32, slot: u32) -> i64 {
    var i: u32 = 0;
    while i < fl.task_len {
        let idx = (fl.task_off + i) as i64;
        if g_rf_tasks[idx].ctrl == ctrl && g_rf_tasks[idx].slot == slot { return idx; }
        i += 1;
    }
    return -1;
}

fn rf_has_cons(fl: TcRfFlow, ctrl: u32, slot: u32) -> bool {
    var i: u32 = 0;
    while i < fl.cons_len {
        let c = g_rf_cons[(fl.cons_off + i) as i64];
        if c.ctrl == ctrl && c.slot == slot { return true; }
        i += 1;
    }
    return false;
}

fn rf_add_owner(vid: u32, sc: i32) {
    let idx = rf_find_owner(g_rf_flow, vid);
    if idx >= 0 { return; }
    // Ensure current flow owns the tail of g_rf_owners before appending
    if g_rf_flow.own_off + g_rf_flow.own_len != (g_rf_owners.len as u32) {
        g_rf_flow = rf_clone_flow(g_rf_flow);
    }
    g_rf_owners.push(TcRfOwner { vid: vid, scope: sc });
    g_rf_flow.own_len += 1;
}

fn rf_add_task(ctrl: u32, slot: u32, sc: i32) {
    let idx = rf_find_task(g_rf_flow, ctrl, slot);
    if idx >= 0 { return; }
    if g_rf_flow.task_off + g_rf_flow.task_len != (g_rf_tasks.len as u32) {
        g_rf_flow = rf_clone_flow(g_rf_flow);
    }
    g_rf_tasks.push(TcRfTaskOwner { ctrl: ctrl, slot: slot, scope: sc });
    g_rf_flow.task_len += 1;
}

fn rf_add_cons(ctrl: u32, slot: u32) -> bool {
    if rf_has_cons(g_rf_flow, ctrl, slot) { return false; }
    if g_rf_flow.cons_off + g_rf_flow.cons_len != (g_rf_cons.len as u32) {
        g_rf_flow = rf_clone_flow(g_rf_flow);
    }
    g_rf_cons.push(TcRfSlot { ctrl: ctrl, slot: slot });
    g_rf_flow.cons_len += 1;
    return true;
}

fn rf_has_res(fl: TcRfFlow, ctrl: u32, slot: u32) -> bool {
    var i: u32 = 0;
    while i < fl.res_len {
        let r = g_rf_res[(fl.res_off + i) as i64];
        if r.ctrl == ctrl && r.slot == slot { return true; }
        i += 1;
    }
    return false;
}

fn rf_add_res(ctrl: u32, slot: u32) {
    if rf_has_res(g_rf_flow, ctrl, slot) { return; }
    if g_rf_flow.res_off + g_rf_flow.res_len != (g_rf_res.len as u32) {
        g_rf_flow = rf_clone_flow(g_rf_flow);
    }
    g_rf_res.push(TcRfSlot { ctrl: ctrl, slot: slot });
    g_rf_flow.res_len += 1;
}

fn rf_remove_res(ctrl: u32, slot: u32) {
    if !rf_has_res(g_rf_flow, ctrl, slot) { return; }
    let noff = g_rf_res.len as u32;
    var i: u32 = 0;
    while i < g_rf_flow.res_len {
        let r = g_rf_res[(g_rf_flow.res_off + i) as i64];
        if !(r.ctrl == ctrl && r.slot == slot) { g_rf_res.push(r); }
        i += 1;
    }
    g_rf_flow.res_off = noff;
    g_rf_flow.res_len = (g_rf_res.len as u32) - noff;
}

fn rf_check_scoped_roots(at: u32, roots: TcRoots) {
    if g_rf_flow.res_len == 0 || tc_stopped() { return; }
    var ri: u32 = 0;
    while ri < g_rf_flow.res_len && !tc_stopped() {
        let slot_e = g_rf_res[(g_rf_flow.res_off + ri) as i64];
        if slot_e.ctrl < (g_tc_vars.len as u32) {
            let snid = g_tc_vars[slot_e.ctrl as i64].task_scope;
            if snid != NO_ID && (g_tc_nflags[snid as i64] & TCNF_HAS_CINFO) != 0 {
                let sci = g_tc_calls[g_tc_naux[snid as i64] as i64];
                if slot_e.slot < sci.scope_res_len {
                    let run = g_tc_scope_res_runs[(sci.scope_res_off + slot_e.slot) as i64];
                    var oi: u32 = 0;
                    while oi < run.len && !tc_stopped() {
                        let owner = g_tc_task_res_owners[(run.off + oi) as i64];
                        if tc_task_resize_overlaps(owner, roots) {
                            g_tc_msg.clear();
                            g_tc_msg.append(ast_str(g_tc_vars[owner as i64].name));
                            g_tc_msg.append(" is exclusively borrowed by a scoped task");
                            tc_error_node(at, g_tc_msg[..]);
                            return;
                        }
                        oi += 1;
                    }
                }
            }
        }
        ri += 1;
    }
}

fn rf_check_scoped_var(at: u32, vid: u32) {
    if g_rf_flow.res_len == 0 || vid == NO_ID || vid >= (g_tc_vars.len as u32) || tc_stopped() { return; }
    let vd = g_tc_vars[vid as i64];
    rf_check_scoped_roots(at, tc_roots_single(vid, true));
    if tc_stopped() || vd.type_id == NO_ID { return; }
    if tc_is_ref_or_slice(vd.type_id) && (vd.flags & VF_REFROOTKNOWN) != 0 {
        rf_check_scoped_roots(at, vd.ref_prov.roots);
    } else if tc_holds_plain_ref(vd.type_id) {
        rf_check_scoped_roots(at, vd.contents);
    }
}

fn rf_check_scoped_callee(at: u32, sp_id: u32) {
    if g_rf_flow.res_len == 0 || sp_id == NO_ID || sp_id >= (g_tc_specs.len as u32) || tc_stopped() { return; }
    let sbase = g_sh_bu_seen.len;
    let _ = tc_named_outside(sp_id, sbase);
    var i = sbase;
    while i < g_sh_bu_seen.len && !tc_stopped() {
        rf_check_scoped_var(at, g_sh_bu_seen[i]);
        i += 1;
    }
    if g_sh_bu_seen.len > sbase { g_sh_bu_seen.pop_n(g_sh_bu_seen.len - sbase); }
}

fn rf_ctrl_level(ctrl: u32) -> i32 {
    var i = g_rf_ctrl_vids.len - 1;
    while i >= 0 {
        if g_rf_ctrl_vids[i] == ctrl { return g_rf_ctrl_lvls[i]; }
        i -= 1;
    }
    return 0;
}

fn rf_set_ctrl_level(ctrl: u32, lvl: i32) {
    var i = g_rf_ctrl_vids.len - 1;
    while i >= 0 {
        if g_rf_ctrl_vids[i] == ctrl { g_rf_ctrl_lvls[i] = lvl; return; }
        i -= 1;
    }
    g_rf_ctrl_vids.push(ctrl);
    g_rf_ctrl_lvls.push(lvl);
}

fn rf_node_owns(nid: u32) -> bool {
    if nid == NO_ID { return false; }
    let n = g_ast_nodes[nid as i64];
    if n.kind == NK_IDENT {
        let vid = g_tc_nsym[nid as i64];
        if vid != NO_ID { return tc_has_ownership(g_tc_vars[vid as i64].type_id); }
    }
    return tc_has_ownership(tc_get_node_ty(nid));
}

fn rf_require_held(nid: u32) -> i64 {
    let vid = g_tc_nsym[nid as i64];
    let idx = rf_find_owner(g_rf_flow, vid);
    if idx < 0 {
        g_tc_msg.clear();
        g_tc_msg.append("owned resource ");
        g_tc_msg.append(ast_str(g_ast_nodes[nid as i64].text));
        g_tc_msg.append(" must be used in its owning scope");
        tc_error_node(nid, g_tc_msg[..]);
        return -1;
    }
    if g_rf_owners[idx].moved {
        g_tc_msg.clear();
        g_tc_msg.append("owned resource ");
        g_tc_msg.append(ast_str(g_ast_nodes[nid as i64].text));
        g_tc_msg.append(" has already moved");
        tc_error_node(nid, g_tc_msg[..]);
        return -1;
    }
    return idx;
}

fn rf_compare(a: TcRfFlow, b: TcRfFlow, at: u32) {
    if !a.live || !b.live || tc_stopped() { return; }
    var diff = a.own_len != b.own_len;
    var i: u32 = 0;
    while i < a.own_len {
        let oa = g_rf_owners[(a.own_off + i) as i64];
        let bi = rf_find_owner(b, oa.vid);
        if bi < 0 || g_rf_owners[bi].scope != oa.scope ||
           g_rf_owners[bi].cleanup != oa.cleanup ||
           g_rf_owners[bi].err_cleanup != oa.err_cleanup ||
           g_rf_owners[bi].moved != oa.moved {
            g_tc_msg.clear();
            g_tc_msg.append("ownership of ");
            g_tc_msg.append(ast_str(g_tc_vars[oa.vid as i64].name));
            g_tc_msg.append(" differs between control-flow paths");
            tc_error_node(at, g_tc_msg[..]);
            return;
        }
        i += 1;
    }
    if diff {
        tc_error_node(at, "ownership differs between control-flow paths");
        return;
    }
    var tdiff = a.task_len != b.task_len;
    i = 0;
    while i < a.task_len && !tdiff {
        let ta = g_rf_tasks[(a.task_off + i) as i64];
        let bi = rf_find_task(b, ta.ctrl, ta.slot);
        if bi < 0 || g_rf_tasks[bi].scope != ta.scope ||
           g_rf_tasks[bi].cleanup != ta.cleanup ||
           g_rf_tasks[bi].err_cleanup != ta.err_cleanup ||
           g_rf_tasks[bi].moved != ta.moved {
            tdiff = true;
        }
        i += 1;
    }
    if tdiff {
        tc_error_node(at, "ownership of a scoped task result differs between control-flow paths");
    }
}

fn rf_join(a: TcRfFlow, b: TcRfFlow, at: u32) -> TcRfFlow {
    rf_compare(a, b, at);
    if !a.live { return b; }
    if !b.live { return a; }
    var res = rf_clone_flow(a);
    res.cont_used = res.cont_used || b.cont_used;
    var i: u32 = 0;
    while i < b.cons_len {
        let c = g_rf_cons[(b.cons_off + i) as i64];
        if !rf_has_cons(res, c.ctrl, c.slot) {
            g_rf_cons.push(c);
            res.cons_len += 1;
        }
        i += 1;
    }
    i = 0;
    while i < b.res_len {
        let r = g_rf_res[(b.res_off + i) as i64];
        if !rf_has_res(res, r.ctrl, r.slot) {
            g_rf_res.push(r);
            res.res_len += 1;
        }
        i += 1;
    }
    return res;
}

fn rf_backedge(entry: TcRfFlow, exit: TcRfFlow, at: u32) {
    rf_compare(entry, exit, at);
    if !entry.live || !exit.live || tc_stopped() { return; }
    var cdiff = entry.cons_len != exit.cons_len;
    var i: u32 = 0;
    while i < exit.cons_len && !cdiff {
        let c = g_rf_cons[(exit.cons_off + i) as i64];
        if !rf_has_cons(entry, c.ctrl, c.slot) { cdiff = true; }
        i += 1;
    }
    if cdiff {
        tc_error_node(at, "a loop can consume the same scoped task more than once");
        return;
    }
    if entry.cont_used != exit.cont_used {
        tc_error_node(at, "a loop can consume the same async decorator continuation more than once");
    }
}

fn rf_check_pending(at: u32) {
    if g_rf_pending > 0 {
        tc_error_node(at, "control flow can leave an owned argument or capture before transfer");
    }
}

fn rf_leave(remaining: i32, at: u32) {
    if !g_rf_flow.live || tc_stopped() { return; }
    // Rebuild filtered entries at the tail of the flat pools
    let new_own_off = g_rf_owners.len as u32;
    let new_task_off = g_rf_tasks.len as u32;
    let new_cons_off = g_rf_cons.len as u32;
    let new_res_off = g_rf_res.len as u32;

    var i: u32 = 0;
    while i < g_rf_flow.cons_len {
        let c = g_rf_cons[(g_rf_flow.cons_off + i) as i64];
        if rf_ctrl_level(c.ctrl) <= remaining {
            g_rf_cons.push(c);
        }
        i += 1;
    }
    i = 0;
    while i < g_rf_flow.res_len {
        let r = g_rf_res[(g_rf_flow.res_off + i) as i64];
        if rf_ctrl_level(r.ctrl) <= remaining {
            g_rf_res.push(r);
        }
        i += 1;
    }
    i = 0;
    while i < g_rf_flow.task_len {
        var t = g_rf_tasks[(g_rf_flow.task_off + i) as i64];
        if t.cleanup > remaining {
            t.moved = true;
            t.cleanup = 0;
        }
        if t.err_cleanup > remaining { t.err_cleanup = 0; }
        if t.scope <= remaining {
            g_rf_tasks.push(t);
        } else if !t.moved {
            tc_error_node(at, "scoped task returning an owned result must be joined before leaving task_scope");
            return;
        }
        i += 1;
    }
    i = 0;
    while i < g_rf_flow.own_len {
        var o = g_rf_owners[(g_rf_flow.own_off + i) as i64];
        if o.cleanup > remaining {
            o.moved = true;
            o.cleanup = 0;
        }
        if o.err_cleanup > remaining { o.err_cleanup = 0; }
        if o.scope <= remaining {
            g_rf_owners.push(o);
        } else if !o.moved && !(g_rf_in_cleanup && tc_is_erased_task_type(g_tc_vars[o.vid as i64].type_id)) {
            g_tc_msg.clear();
            g_tc_msg.append("owned resource ");
            g_tc_msg.append(ast_str(g_tc_vars[o.vid as i64].name));
            g_tc_msg.append(" is still held at scope exit; move it, return it, or release it with defer");
            tc_error_node(at, g_tc_msg[..]);
            return;
        }
        i += 1;
    }
    g_rf_flow.own_off = new_own_off;
    g_rf_flow.own_len = (g_rf_owners.len as u32) - new_own_off;
    g_rf_flow.task_off = new_task_off;
    g_rf_flow.task_len = (g_rf_tasks.len as u32) - new_task_off;
    g_rf_flow.cons_off = new_cons_off;
    g_rf_flow.cons_len = (g_rf_cons.len as u32) - new_cons_off;
    g_rf_flow.res_off = new_res_off;
    g_rf_flow.res_len = (g_rf_res.len as u32) - new_res_off;
}

fn rf_is_closure_env_dot(nid: u32) -> bool {
    if nid == NO_ID || g_ast_nodes[nid as i64].kind != NK_DOT { return false; }
    let obj = g_ast_nodes[nid as i64].a;
    return obj != NO_ID && g_ast_nodes[obj as i64].kind == NK_IDENT &&
           ast_span_eq_str(g_ast_nodes[obj as i64].text, "closure#env");
}

fn rf_has_borrowed_task_inputs(sp_id: u32) -> bool {
    if sp_id == NO_ID { return false; }
    let sp = g_tc_specs[sp_id as i64];
    var i: u32 = 0;
    while i < sp.argtypes_len {
        let t = g_tc_type_ids[(sp.argtypes_off + i) as i64];
        if t != NO_ID && (tc_is_ref_or_slice(t) || !tc_is_flat(t)) && !tc_has_ownership(t) {
            return true;
        }
        i += 1;
    }
    return false;
}

recursive fn rf_visit_block(nid: u32, move_result: bool) {
    if nid == NO_ID || !g_rf_flow.live || tc_stopped() { return; }
    let n = g_ast_nodes[nid as i64];
    let ad_mark = g_rf_active_defers.len;
    let saved_nr = g_rf_in_normal_ret;
    g_rf_in_normal_ret = false;
    g_rf_scope += 1;
    var i: u32 = 0;
    while i < n.b && g_rf_flow.live && !tc_stopped() {
        rf_visit(g_ast_node_ids[(n.a + i) as i64], false);
        i += 1;
    }
    if g_rf_flow.live && !tc_stopped() && n.c != NO_ID {
        if move_result && (saved_nr || g_rf_scope == 2) { g_rf_in_normal_ret = true; }
        rf_visit(n.c, move_result);
    }
    g_rf_in_normal_ret = saved_nr;
    g_rf_scope -= 1;
    if g_rf_active_defers.len > ad_mark { g_rf_active_defers.pop_n(g_rf_active_defers.len - ad_mark); }
    rf_leave(g_rf_scope, nid);
}

recursive fn rf_visit_vardecl(nid: u32) {
    let n = g_ast_nodes[nid as i64];
    let vd = g_ast_vardecls[n.b as i64];
    let is_var = (n.flags & NF_FLAG1) != 0;
    let is_byref = (n.flags & NF_FLAG0) != 0;

    // Collect declared VarIds from g_tc_nsym / g_tc_naux
    var any_owns = false;
    var single_vid = NO_ID;
    if vd.destruct_len > 0 || vd.names_len > 1 {
        let voff = g_tc_naux[nid as i64];
        let vcnt = if vd.destruct_len > 0 { vd.destruct_len } else { vd.names_len };
        var i: u32 = 0;
        while i < vcnt {
            let vid = g_tc_var_ids[(voff + i) as i64];
            if vid != NO_ID && tc_has_ownership(g_tc_vars[vid as i64].type_id) { any_owns = true; }
            i += 1;
        }
    } else {
        single_vid = g_tc_nsym[nid as i64];
        if single_vid != NO_ID && tc_has_ownership(g_tc_vars[single_vid as i64].type_id) {
            any_owns = true;
        }
    }

    if vd.destruct_len > 0 && any_owns {
        tc_error_node(nid, "destructuring owned resources is not supported");
        return;
    }
    if !any_owns {
        var i: u32 = 0;
        while i < vd.inits_len && g_rf_flow.live && !tc_stopped() {
            rf_visit(g_ast_node_ids[(vd.inits_off + i) as i64], false);
            i += 1;
        }
        return;
    }
    if is_var || vd.names_len != 1 || vd.inits_len != 1 || is_byref {
        tc_error_node(nid, "bind an owned resource with a single initialized let");
        return;
    }
    let init = g_ast_node_ids[vd.inits_off as i64];
    if !rf_is_closure_env_dot(init) {
        rf_visit(init, true);
    }
    if g_rf_flow.live && !tc_stopped() && single_vid != NO_ID {
        rf_add_owner(single_vid, g_rf_scope);
    }
}

recursive fn rf_visit_defer(nid: u32) {
    let n = g_ast_nodes[nid as i64];
    let erronly = (n.flags & NF_FLAG0) != 0;
    let saved = rf_clone_flow(g_rf_flow);
    let rbase = g_rf_dreads.len;
    g_rf_dread_base.push(rbase);
    rf_visit_block(n.a, false);
    g_rf_dread_base.pop();
    let after = g_rf_flow;
    g_rf_flow = saved;
    if tc_stopped() {
        if g_rf_dreads.len > rbase { g_rf_dreads.pop_n(g_rf_dreads.len - rbase); }
        return;
    }

    if erronly {
        var i: u32 = 0;
        while i < g_rf_flow.own_len {
            let idx = (g_rf_flow.own_off + i) as i64;
            let o = g_rf_owners[idx];
            let aidx = rf_find_owner(after, o.vid);
            let released = after.live && !o.moved && aidx >= 0 && g_rf_owners[aidx].moved;
            var read_it = false;
            var ri = rbase;
            while ri < g_rf_dreads.len {
                if g_rf_dreads[ri] == o.vid { read_it = true; break; }
                ri += 1;
            }
            if read_it && !released {
                g_tc_msg.clear();
                g_tc_msg.append("errdefer borrows ");
                g_tc_msg.append(ast_str(g_tc_vars[o.vid as i64].name));
                g_tc_msg.append(" without taking responsibility for its release");
                tc_error_node(nid, g_tc_msg[..]);
                break;
            }
            if released {
                if o.cleanup > 0 || o.err_cleanup > 0 {
                    g_tc_msg.clear();
                    g_tc_msg.append("owned resource ");
                    g_tc_msg.append(ast_str(g_tc_vars[o.vid as i64].name));
                    g_tc_msg.append(" is already claimed by defer");
                    tc_error_node(nid, g_tc_msg[..]);
                    break;
                }
                g_rf_owners[idx].err_cleanup = g_rf_scope;
            }
            i += 1;
        }
        i = 0;
        while i < g_rf_flow.task_len && !tc_stopped() {
            let idx = (g_rf_flow.task_off + i) as i64;
            let t = g_rf_tasks[idx];
            let aidx = rf_find_task(after, t.ctrl, t.slot);
            let released = after.live && !t.moved && aidx >= 0 && g_rf_tasks[aidx].moved;
            if released {
                if t.cleanup > 0 || t.err_cleanup > 0 {
                    tc_error_node(nid, "scoped task result is already claimed by defer");
                    break;
                }
                g_rf_tasks[idx].err_cleanup = g_rf_scope;
            }
            i += 1;
        }
        if g_rf_dreads.len > rbase { g_rf_dreads.pop_n(g_rf_dreads.len - rbase); }
        return;
    }

    if after.live {
        var ci: u32 = 0;
        while ci < after.cons_len {
            let c = g_rf_cons[(after.cons_off + ci) as i64];
            let _ = rf_add_cons(c.ctrl, c.slot);
            ci += 1;
        }
    }
    var i: u32 = 0;
    while i < g_rf_flow.own_len {
        let idx = (g_rf_flow.own_off + i) as i64;
        let o = g_rf_owners[idx];
        let aidx = rf_find_owner(after, o.vid);
        let released = after.live && !o.moved && aidx >= 0 && g_rf_owners[aidx].moved;
        var read_it = false;
        var ri = rbase;
        while ri < g_rf_dreads.len {
            if g_rf_dreads[ri] == o.vid { read_it = true; break; }
            ri += 1;
        }
        if read_it && !released {
            g_tc_msg.clear();
            g_tc_msg.append("defer borrows ");
            g_tc_msg.append(ast_str(g_tc_vars[o.vid as i64].name));
            g_tc_msg.append(" without taking responsibility for its release");
            tc_error_node(nid, g_tc_msg[..]);
            break;
        }
        if released {
            if o.cleanup > 0 || o.err_cleanup > 0 {
                g_tc_msg.clear();
                g_tc_msg.append("owned resource ");
                g_tc_msg.append(ast_str(g_tc_vars[o.vid as i64].name));
                g_tc_msg.append(" is already claimed by defer");
                tc_error_node(nid, g_tc_msg[..]);
                break;
            }
            g_rf_owners[idx].cleanup = g_rf_scope;
        }
        i += 1;
    }
    i = 0;
    while i < g_rf_flow.task_len {
        let idx = (g_rf_flow.task_off + i) as i64;
        let t = g_rf_tasks[idx];
        let aidx = rf_find_task(after, t.ctrl, t.slot);
        let released = after.live && !t.moved && aidx >= 0 && g_rf_tasks[aidx].moved;
        if released {
            if t.cleanup > 0 || t.err_cleanup > 0 {
                tc_error_node(nid, "scoped task result is already claimed by defer");
                break;
            }
            g_rf_tasks[idx].cleanup = g_rf_scope;
        }
        i += 1;
    }
    if g_rf_dreads.len > rbase { g_rf_dreads.pop_n(g_rf_dreads.len - rbase); }
    g_rf_active_defers.push(nid);
}

recursive fn rf_visit_call(nid: u32, move_result: bool) {
    let n = g_ast_nodes[nid as i64];
    let cd = g_ast_calls[n.b as i64];
    let cinfo_id = g_tc_naux[nid as i64];
    let has_cinfo = cinfo_id < (g_tc_calls.len as u32) && (g_tc_nflags[nid as i64] & TCNF_HAS_CINFO) != 0;
    let ci = if has_cinfo { g_tc_calls[cinfo_id as i64] } else { TcCallInfo {} };
    let sp_id = if has_cinfo { ci.spec_id } else { g_tc_nsym[nid as i64] };
    let has_spec = sp_id != NO_ID && sp_id < g_tc_specs.len;

    if has_spec && (g_ast_fns[g_tc_specs[sp_id as i64].fn_id as i64].flags & FNF_ASYNC) != 0 &&
       (ci.flags & CF_TASK_BORROW_CONSUMED) == 0 && rf_has_borrowed_task_inputs(sp_id) {
        tc_error_node(nid, "a task with borrowed arguments needs direct await, join, or task_scope");
        return;
    }

    let old_pending = g_rf_pending;
    if (ci.flags & CF_CALLABLE_CALL) != 0 {
        rf_visit(n.a, false);
        let cty = ci.callable_ty;
        if cty != NO_ID && g_ast_types[cty as i64].kind == TY_CALLABLE {
            let ct = g_ast_types[cty as i64];
            var ai: u32 = 0;
            while ai < cd.args_len && g_rf_flow.live && !tc_stopped() {
                let moves = ai < ct.args_len && tc_has_ownership(g_ast_type_ids[(ct.args_off + ai) as i64]);
                rf_visit(g_ast_node_ids[(cd.args_off + ai) as i64], moves);
                if moves { g_rf_pending += 1; }
                ai += 1;
            }
        }
        g_rf_pending = old_pending;
        return;
    }

    let is_ts = (ci.flags & CF_TASK_SCOPE) != 0;
    let is_nt = (ci.flags & CF_NATIVE_TASK) != 0;
    let is_ot = (ci.flags & CF_OWN_TASK) != 0;
    let is_tc = (ci.flags & CF_TASK_CANCEL) != 0;
    let is_cb = (ci.flags & CF_TASK_COMB) != 0;
    let is_aw = cd.task_await != TAW_NONE || (ci.flags & CF_TASK_AWAIT) != 0;

    let ctrl_vid = if is_ts { ci.scope_ctrl } else { NO_ID };
    if ctrl_vid != NO_ID { rf_set_ctrl_level(ctrl_vid, g_rf_scope + 1); }

    let bbase = g_rf_borrows.len;
    let callee_n = g_ast_nodes[n.a as i64];
    let has_recv = callee_n.kind == NK_DOT && callee_n.a != NO_ID;
    let use_val_args = has_cinfo && ci.val_args_len > 0 && !is_ts && !is_cb;
    let total_args: u32 = if use_val_args { ci.val_args_len } else { cd.args_len + (if has_recv { 1 } else { 0 }) };

    var ai: u32 = 0;
    while ai < total_args && g_rf_flow.live && !tc_stopped() {
        let an = if use_val_args {
            g_tc_call_args[(ci.val_args_off + ai) as i64]
        } else if has_recv && ai == 0 {
            callee_n.a
        } else {
            let idx = if has_recv { ai - 1 } else { ai };
            g_ast_node_ids[(cd.args_off + idx) as i64]
        };
        if has_spec {
            let sf = g_ast_fns[g_tc_specs[sp_id as i64].fn_id as i64];
            if ai < sf.params_len && g_ast_params[(sf.params_off + ai) as i64].borrows {
                let is_id = g_ast_nodes[an as i64].kind == NK_IDENT;
                let avid = if is_id { g_tc_nsym[an as i64] } else { NO_ID };
                if !is_id || avid == NO_ID ||
                   ((g_ast_types[g_tc_vars[avid as i64].type_id as i64].flags & TYF_OWNS) == 0 &&
                    (g_tc_vars[avid as i64].flags & VF_BORROWS) == 0) {
                       tc_error_node(an, "a foreign borrow requires the name of a live owned handle");
                       break;
                   }
                if (g_ast_types[g_tc_vars[avid as i64].type_id as i64].flags & TYF_OWNS) != 0 {
                    let _ = rf_require_held(an);
                    g_rf_borrows.push(an);
                    if g_rf_dread_base.len > 0 { g_rf_dreads.push(avid); }
                } else if g_tc_vars[avid as i64].owner_spec != g_rf_spec {
                    g_tc_msg.clear();
                    g_tc_msg.append("borrowed handle ");
                    g_tc_msg.append(ast_str(g_ast_nodes[an as i64].text));
                    g_tc_msg.append(" cannot be captured or used outside its function");
                    tc_error_node(an, g_tc_msg[..]);
                    break;
                }
                ai += 1;
                continue;
            }
        }
        var moves = is_ts || is_nt || is_tc || is_cb || (is_ot && rf_node_owns(an));
        if !moves && has_spec {
            let sp = g_tc_specs[sp_id as i64];
            if ai < sp.argtypes_len && tc_has_ownership(g_tc_type_ids[(sp.argtypes_off + ai) as i64]) {
                moves = true;
            }
        }
        if !moves && is_aw && has_recv && ai == 0 && rf_node_owns(an) {
            moves = true;
        }
        rf_visit(an, moves);
        if moves { g_rf_pending += 1; }
        if is_ts && ctrl_vid != NO_ID && ai < ci.scope_res_len {
            if g_tc_scope_res_runs[(ci.scope_res_off + ai) as i64].len > 0 {
                rf_add_res(ctrl_vid, ai);
            }
        }
        ai += 1;
    }
    g_rf_pending = old_pending;
    if !g_rf_flow.live || tc_stopped() {
        if g_rf_borrows.len > bbase { g_rf_borrows.pop_n(g_rf_borrows.len - bbase); }
        return;
    }

    if is_ts && has_cinfo {
        let new_l_off = g_tc_scope_loan_runs.len as u32;
        let new_s_off = g_tc_scope_slot_runs.len as u32;
        var si_t: u32 = 0;
        while si_t < cd.args_len && !tc_stopped() {
            let task_n = g_ast_node_ids[(cd.args_off + si_t) as i64];
            let obase = g_tl_rf_owners.len;
            if si_t < ci.scope_loans_len {
                let run = g_tc_scope_loan_runs[(ci.scope_loans_off + si_t) as i64];
                var li: u32 = 0;
                while li < run.len {
                    g_tl_rf_owners.push(g_tc_task_loans[(run.off + li) as i64]);
                    li += 1;
                }
            }
            tc_add_global_task_referents(task_n, g_tl_rf_owners, obase);
            let loff = g_tc_task_loans.len as u32;
            var oi = obase;
            while oi < g_tl_rf_owners.len { g_tc_task_loans.push(g_tl_rf_owners[oi]); oi += 1; }
            g_tc_scope_loan_runs.push(TcIdRun { off: loff, len: (g_tl_rf_owners.len - obase) as u32 });
            let sl_off, sl_len = tc_precise_task_slots(task_n, g_tl_rf_owners[obase..], g_tl_rf_owners[0..0], NO_ID, 0, 0);
            if g_tl_rf_owners.len > obase { g_tl_rf_owners.pop_n(g_tl_rf_owners.len - obase); }
            g_tc_scope_slot_runs.push(TcIdRun { off: sl_off, len: sl_len });
            si_t += 1;
        }
        g_tc_calls[cinfo_id as i64].scope_loans_off = new_l_off;
        g_tc_calls[cinfo_id as i64].scope_loans_len = (g_tc_scope_loan_runs.len as u32) - new_l_off;
        g_tc_calls[cinfo_id as i64].scope_slots_off = new_s_off;
        g_tc_calls[cinfo_id as i64].scope_slots_len = (g_tc_scope_slot_runs.len as u32) - new_s_off;
    } else if has_cinfo && cd.task_await == TAW_NONE && has_spec &&
              (g_ast_fns[g_tc_specs[sp_id as i64].fn_id as i64].flags2 & FNF2_TASK_JOIN) != 0 &&
              has_recv {
        let task_n = callee_n.a;
        let obase = g_tl_rf_owners.len;
        var li: u32 = 0;
        while li < ci.task_loans_len {
            g_tl_rf_owners.push(g_tc_task_loans[(ci.task_loans_off + li) as i64]);
            li += 1;
        }
        tc_add_global_task_referents(task_n, g_tl_rf_owners, obase);
        let loff = g_tc_task_loans.len as u32;
        var oi = obase;
        while oi < g_tl_rf_owners.len { g_tc_task_loans.push(g_tl_rf_owners[oi]); oi += 1; }
        g_tc_calls[cinfo_id as i64].task_loans_off = loff;
        g_tc_calls[cinfo_id as i64].task_loans_len = (g_tl_rf_owners.len - obase) as u32;
        let sl_off, sl_len = tc_precise_task_slots(task_n, g_tl_rf_owners[obase..], g_tl_rf_owners[0..0], NO_ID, 0, 0);
        if g_tl_rf_owners.len > obase { g_tl_rf_owners.pop_n(g_tl_rf_owners.len - obase); }
        g_tc_calls[cinfo_id as i64].task_slots_off = sl_off;
        g_tc_calls[cinfo_id as i64].task_slots_len = sl_len;
    }
    if tc_stopped() {
        if g_rf_borrows.len > bbase { g_rf_borrows.pop_n(g_rf_borrows.len - bbase); }
        return;
    }

    if is_ts && ctrl_vid != NO_ID {
        var ti: u32 = 0;
        while ti < ci.scope_tasks_len {
            let tsp = g_tc_spec_ids[(ci.scope_tasks_off + ti) as i64];
            if tsp != NO_ID && g_tc_specs[tsp as i64].rets_len > 0 &&
               tc_has_ownership(g_tc_type_ids[g_tc_specs[tsp as i64].rets_off as i64]) {
                rf_add_task(ctrl_vid, ti, g_rf_scope + 1);
            }
            ti += 1;
        }
    }

    var bi = bbase;
    while bi < g_rf_borrows.len && !tc_stopped() {
        let _ = rf_require_held(g_rf_borrows[bi]);
        bi += 1;
    }
    if g_rf_borrows.len > bbase { g_rf_borrows.pop_n(g_rf_borrows.len - bbase); }
    if tc_stopped() { return; }

    if has_spec { rf_check_scoped_callee(nid, sp_id); }
    if has_cinfo {
        var di_s: u32 = 0;
        while di_s < ci.dispatch_len && !tc_stopped() {
            rf_check_scoped_callee(nid, g_tc_spec_ids[(ci.dispatch_off + di_s) as i64]);
            di_s += 1;
        }
        var fi_s: u32 = 0;
        while fi_s < ci.fmtspecs_len && !tc_stopped() {
            rf_check_scoped_callee(nid, g_tc_spec_ids[(ci.fmtspecs_off + fi_s) as i64]);
            fi_s += 1;
        }
        var ti_s: u32 = 0;
        while ti_s < ci.scope_tasks_len && !tc_stopped() {
            rf_check_scoped_callee(nid, g_tc_spec_ids[(ci.scope_tasks_off + ti_s) as i64]);
            ti_s += 1;
        }
    }
    if tc_stopped() { return; }

    if is_aw {
        if cd.decorator_await || (ci.flags & CF_DECO_AWAIT) != 0 {
            if g_rf_flow.cont_used {
                tc_error_node(nid, "the async decorator continuation has already been consumed");
                return;
            }
            g_rf_flow.cont_used = true;
        }
        rf_check_pending(nid);
        if tc_stopped() { return; }
        var adi: i64 = 0;
        while adi < g_rf_active_defers.len {
            let dnid = g_rf_active_defers[adi];
            if (g_tc_nflags[dnid as i64] & TCNF_DEFER_EXT_EFFECT) != 0 {
                tc_error_node(dnid, "defer across await cannot resize external K storage or replace external references");
                return;
            }
            adi += 1;
        }
        var oi: u32 = 0;
        while oi < g_rf_flow.own_len {
            let o = g_rf_owners[(g_rf_flow.own_off + oi) as i64];
            if !o.moved && o.cleanup == 0 && !tc_is_erased_task_type(g_tc_vars[o.vid as i64].type_id) {
                g_tc_msg.clear();
                g_tc_msg.append("owned value ");
                g_tc_msg.append(ast_str(g_tc_vars[o.vid as i64].name));
                g_tc_msg.append(" needs a defer to release it on cancellation");
                tc_error_node(nid, g_tc_msg[..]);
                return;
            }
            oi += 1;
        }
        var ti: u32 = 0;
        while ti < g_rf_flow.task_len {
            let t = g_rf_tasks[(g_rf_flow.task_off + ti) as i64];
            if !t.moved && t.cleanup == 0 {
                tc_error_node(nid, "scoped task returning an owned result needs a defer before await");
                return;
            }
            ti += 1;
        }
    }

    if has_spec && (g_tc_specs[sp_id as i64].flags & SPF_LONG_RETURN) != 0 {
        rf_check_pending(nid);
        if tc_stopped() { return; }
        let saved_u = rf_clone_flow(g_rf_flow);
        rf_leave(0, nid);
        g_rf_flow = saved_u;
        if tc_stopped() { return; }
    }

    if ci.fv_body != NO_ID {
        var pi: u32 = 0;
        while pi < ci.fv_params_len {
            let pvid = g_tc_var_ids[(ci.fv_params_off + pi) as i64];
            if pvid != NO_ID && tc_has_ownership(g_tc_vars[pvid as i64].type_id) {
                tc_error_node(nid, "pass owned arguments through a concrete callable");
                return;
            }
            pi += 1;
        }
        rf_visit_block(ci.fv_body, move_result);
    } else if !has_spec && move_result && !is_nt && !is_ot && !is_cb && !is_aw && !is_ts {
        tc_error_node(nid, "an owned result requires a direct owning call");
        return;
    }

    if has_spec && (g_tc_specs[sp_id as i64].flags & SPF_NEVER_RETURNS) != 0 {
        g_rf_flow.live = false;
    }
}

recursive fn rf_visit_loop(nid: u32, body: u32, cond: u32, may_skip: bool, move_result: bool) {
    let entry = rf_clone_flow(g_rf_flow);
    if cond != NO_ID { rf_visit(cond, false); }
    if !g_rf_flow.live || tc_stopped() { return; }
    rf_compare(entry, g_rf_flow, nid);
    if tc_stopped() { return; }
    let skipped = rf_clone_flow(g_rf_flow);
    let jidx = g_rf_jumps.len;
    g_rf_jumps.push(TcRfJump {
        scope:        g_rf_scope,
        is_loop:      true,
        moves_result: move_result,
        entry:        entry,
        exits:        TcRfFlow { live: false },
    });
    rf_visit_block(body, false);
    rf_backedge(entry, g_rf_flow, nid);
    let exits = g_rf_jumps[jidx].exits;
    g_rf_jumps.pop();
    if tc_stopped() { return; }
    g_rf_flow = if may_skip { rf_join(skipped, exits, nid) } else { exits };
}

recursive fn rf_visit_jump(nid: u32, again: bool, val_n: u32) {
    var i = g_rf_jumps.len - 1;
    while again && i >= 0 && !g_rf_jumps[i].is_loop { i -= 1; }
    if i < 0 {
        tc_error_node(nid, "resource flow cannot resolve this jump");
        return;
    }
    if val_n != NO_ID { rf_visit(val_n, g_rf_jumps[i].moves_result); }
    if !g_rf_flow.live || tc_stopped() { return; }
    rf_check_pending(nid);
    if tc_stopped() { return; }
    rf_leave(g_rf_jumps[i].scope, nid);
    if tc_stopped() { return; }
    if again {
        rf_backedge(g_rf_jumps[i].entry, g_rf_flow, nid);
    } else {
        g_rf_jumps[i].exits = rf_join(g_rf_jumps[i].exits, g_rf_flow, nid);
    }
    g_rf_flow.live = false;
}

recursive fn rf_visit_children(nid: u32) {
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_UNARY || k == NK_ASCAST || k == NK_INCDEC {
        rf_visit(n.a, false);
        return;
    }
    if k == NK_BINARY || k == NK_INDEX || k == NK_RANGEEXPR || k == NK_ASSIGN {
        rf_visit(n.a, false);
        rf_visit(n.b, false);
        return;
    }
    if k == NK_SLICEEXPR {
        rf_visit(n.a, false);
        rf_visit(n.b, false);
        rf_visit(n.c, false);
        return;
    }
    if k == NK_DOT {
        rf_visit(n.a, false);
        return;
    }
    if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG1) != 0 {
            rf_visit(n.c, false);
        } else if (n.flags & NF_FLAG0) != 0 {
            rf_visit(n.a, false);
            rf_visit(n.b, false);
        } else {
            var i: u32 = 0;
            while i < n.b && g_rf_flow.live && !tc_stopped() {
                rf_visit(g_ast_node_ids[(n.a + i) as i64], false);
                i += 1;
            }
        }
        return;
    }
    if k == NK_STRUCTLIT {
        let sd = g_ast_slits[n.b as i64];
        if sd.spread != NO_ID && g_rf_flow.live && !tc_stopped() {
            rf_visit(sd.spread, false);
        }
        var i: u32 = 0;
        while i < sd.inits_len && g_rf_flow.live && !tc_stopped() {
            rf_visit(g_ast_inits[(sd.inits_off + i) as i64].val, false);
            i += 1;
        }
        return;
    }
    if k == NK_CONSTFOR || k == NK_CONSTIF {
        let blk = g_tc_naux[nid as i64];
        if blk != NO_ID { rf_visit_block(blk, false); }
    }
}

recursive fn rf_visit(nid: u32, move: bool) {
    if nid == NO_ID || !g_rf_flow.live || tc_stopped() { return; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;

    if k == NK_CALL {
        let has_cinfo = (g_tc_nflags[nid as i64] & TCNF_HAS_CINFO) != 0 &&
                        g_tc_naux[nid as i64] < (g_tc_calls.len as u32);
        if has_cinfo && (g_tc_calls[g_tc_naux[nid as i64] as i64].flags & CF_SCOPE_OP) != 0 {
            let ci = g_tc_calls[g_tc_naux[nid as i64] as i64];
            let owns_n = rf_node_owns(nid);
            if owns_n != move {
                tc_error_node(nid, if move { "an ownership transfer requires an owned value" }
                                   else { "an owned value must be moved or passed to a foreign borrow" });
                return;
            }
            if (ci.flags & (CF_SCOPE_WAIT | CF_SCOPE_WAITFOR)) != 0 {
                let cd = g_ast_calls[n.b as i64];
                if cd.args_len > 0 { rf_visit(g_ast_node_ids[cd.args_off as i64], false); }
            }
            if (ci.flags & CF_SCOPE_SPAWN) != 0 {
                let cd = g_ast_calls[n.b as i64];
                if cd.args_len > 0 { rf_visit(g_ast_node_ids[cd.args_off as i64], true); }
                if cd.args_len > 1 { rf_visit(g_ast_node_ids[(cd.args_off + 1) as i64], false); }
            }
            if (ci.flags & (CF_SCOPE_JOIN | CF_SCOPE_CANCEL)) != 0 {
                let ctrl = ci.scope_ctrl;
                let slot = ci.scope_slot;
                let tidx = rf_find_task(g_rf_flow, ctrl, slot);
                if (ci.flags & CF_SCOPE_CANCEL) != 0 && tidx >= 0 {
                    tc_error_node(nid, "a scoped task returning an owned result must be joined to take ownership");
                    return;
                }
                if !rf_add_cons(ctrl, slot) {
                    tc_error_node(nid, "this scoped task may already have been consumed");
                    return;
                }
                if tidx >= 0 {
                    if g_rf_tasks[tidx].cleanup > 0 || (g_rf_tasks[tidx].err_cleanup > 0 && !g_rf_in_normal_ret) {
                        tc_error_node(nid, if g_rf_tasks[tidx].cleanup > 0 {
                            "scoped task result is already claimed by defer"
                        } else {
                            "scoped task result is already claimed by errdefer"
                        });
                        return;
                    }
                    g_rf_tasks[tidx].moved = true;
                }
                rf_remove_res(ctrl, slot);
            }
            return;
        }
    }

    if k == NK_DOT && rf_is_closure_env_dot(nid) {
        let obj = n.a;
        let ovid = g_tc_nsym[obj as i64];
        if ovid != NO_ID {
            let ot = g_ast_types[g_tc_vars[ovid as i64].type_id as i64];
            if ot.kind == TY_STRUCT && g_ast_structs[ot.sub as i64].task_frame { return; }
        }
    }

    if k == NK_BLOCK { rf_visit_block(nid, move); return; }
    if k == NK_VARDECL {
        let saved_nr = g_rf_in_normal_ret;
        g_rf_in_normal_ret = false;
        rf_visit_vardecl(nid);
        g_rf_in_normal_ret = saved_nr;
        return;
    }
    if k == NK_DEFER { rf_visit_defer(nid); return; }
    if k == NK_RETURN {
        let tsp = g_tc_nsym[nid as i64];
        let has_t = tsp != NO_ID && tsp < g_tc_specs.len;
        let saved_nr = g_rf_in_normal_ret;
        var i: u32 = 0;
        while i < n.b && g_rf_flow.live && !tc_stopped() {
            let moves = has_t && i < g_tc_specs[tsp as i64].rets_len &&
                        tc_has_ownership(g_tc_type_ids[(g_tc_specs[tsp as i64].rets_off + i) as i64]);
            g_rf_in_normal_ret = moves && tsp == g_rf_spec && n.text.len == 0 && i + 1 == n.b;
            rf_visit(g_ast_node_ids[(n.a + i) as i64], moves);
            i += 1;
        }
        g_rf_in_normal_ret = saved_nr;
        if !tc_stopped() {
            rf_check_pending(nid);
            rf_leave(0, nid);
            g_rf_flow.live = false;
        }
        return;
    }
    if k == NK_IFEXPR {
        let saved_nr = g_rf_in_normal_ret;
        g_rf_in_normal_ret = false;
        rf_visit(n.a, false);
        g_rf_in_normal_ret = saved_nr;
        if !g_rf_flow.live || tc_stopped() { return; }
        let entry = rf_clone_flow(g_rf_flow);
        rf_visit(n.b, move);
        let yes = g_rf_flow;
        g_rf_flow = entry;
        if n.c != NO_ID { rf_visit(n.c, move); }
        g_rf_flow = rf_join(yes, g_rf_flow, nid);
        return;
    }
    if k == NK_MATCHEXPR {
        let saved_nr = g_rf_in_normal_ret;
        g_rf_in_normal_ret = false;
        rf_visit(n.a, false);
        g_rf_in_normal_ret = saved_nr;
        if !g_rf_flow.live || tc_stopped() { return; }
        let entry = rf_clone_flow(g_rf_flow);
        var exits = TcRfFlow { live: false };
        var i: u32 = 0;
        while i < n.c && !tc_stopped() {
            g_rf_flow = rf_clone_flow(entry);
            rf_visit(g_ast_arms[(n.b + i) as i64].body, move);
            exits = rf_join(exits, g_rf_flow, nid);
            i += 1;
        }
        g_rf_flow = exits;
        return;
    }
    if k == NK_WHILE { rf_visit_loop(nid, n.b, n.a, true, false); return; }
    if k == NK_FORLOOP {
        let fd = g_ast_fors[n.b as i64];
        rf_visit(fd.iter, false);
        rf_visit_loop(nid, fd.body, NO_ID, true, false);
        return;
    }
    if k == NK_LOOPEXPR { rf_visit_loop(nid, n.a, NO_ID, false, move); return; }
    if k == NK_EARLYBLOCK {
        let jidx = g_rf_jumps.len;
        g_rf_jumps.push(TcRfJump {
            scope:        g_rf_scope,
            is_loop:      false,
            moves_result: move,
            entry:        rf_clone_flow(g_rf_flow),
            exits:        TcRfFlow { live: false },
        });
        rf_visit_block(n.a, move);
        let exits = g_rf_jumps[jidx].exits;
        g_rf_jumps.pop();
        g_rf_flow = rf_join(g_rf_flow, exits, nid);
        return;
    }
    if k == NK_BREAK { rf_visit_jump(nid, false, n.a); return; }
    if k == NK_CONTINUE { rf_visit_jump(nid, true, NO_ID); return; }
    if k == NK_BINARY && (n.op == TK_ANDAND || n.op == TK_OROR || n.op == TK_QQUESTION) {
        rf_visit(n.a, false);
        if !g_rf_flow.live || tc_stopped() { return; }
        let skip = rf_clone_flow(g_rf_flow);
        rf_visit(n.b, false);
        g_rf_flow = rf_join(skip, g_rf_flow, nid);
        return;
    }
    if k == NK_FNDECL || k == NK_STRUCTDECL || k == NK_ENUMDECL || k == NK_ALIASDECL || k == NK_FUNVAL {
        return;
    }

    if k == NK_DOT && g_rf_flow.res_len > 0 && n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_IDENT {
        let base_vid = g_tc_nsym[n.a as i64];
        if base_vid != NO_ID && base_vid < (g_tc_vars.len as u32) {
            let bvd = g_tc_vars[base_vid as i64];
            if bvd.type_id != NO_ID && tc_class_of(bvd.type_id) == SC_ROOT {
                let fi_r = g_tc_naux[nid as i64];
                if fi_r < bvd.comps_len {
                    rf_check_scoped_var(nid, g_tc_var_ids[(bvd.comps_off + fi_r) as i64]);
                    return;
                }
            }
        }
    }

    if k == NK_IDENT {
        let vid = g_tc_nsym[nid as i64];
        if vid != NO_ID && g_rf_flow.res_len > 0 {
            rf_check_scoped_var(nid, vid);
            if tc_stopped() { return; }
        }
        if vid != NO_ID && (g_tc_vars[vid as i64].flags & VF_BORROWS) != 0 {
            g_tc_msg.clear();
            g_tc_msg.append("borrowed handle ");
            g_tc_msg.append(ast_str(n.text));
            g_tc_msg.append(" can only be passed to a borrow parameter");
            tc_error_node(nid, g_tc_msg[..]);
            return;
        }
    }

    let owns_n = rf_node_owns(nid);
    if owns_n != move {
        tc_error_node(nid, if move { "an ownership transfer requires an owned value" }
                           else { "an owned value must be moved or passed to a foreign borrow" });
        return;
    }

    if k == NK_IDENT && move {
        let oidx = rf_require_held(nid);
        if oidx >= 0 {
            if g_rf_owners[oidx].cleanup > 0 || (g_rf_owners[oidx].err_cleanup > 0 && !g_rf_in_normal_ret) {
                g_tc_msg.clear();
                g_tc_msg.append("owned resource ");
                g_tc_msg.append(ast_str(n.text));
                g_tc_msg.append(if g_rf_owners[oidx].cleanup > 0 { " is already claimed by defer" } else { " is already claimed by errdefer" });
                tc_error_node(nid, g_tc_msg[..]);
                return;
            }
            g_rf_owners[oidx].moved = true;
        }
        return;
    }
    if k == NK_CALL {
        let saved_nr = g_rf_in_normal_ret;
        g_rf_in_normal_ret = false;
        rf_visit_call(nid, move);
        g_rf_in_normal_ret = saved_nr;
        return;
    }
    if k == NK_STRUCTLIT && move {
        let saved_nr = g_rf_in_normal_ret;
        g_rf_in_normal_ret = false;
        let old_p = g_rf_pending;
        let ty = tc_get_node_ty(nid);
        let st_ok = ty != NO_ID && g_ast_types[ty as i64].kind == TY_STRUCT &&
                    (g_ast_structs[g_ast_types[ty as i64].sub as i64].closure_fn != NO_ID ||
                     g_ast_structs[g_ast_types[ty as i64].sub as i64].task_join != NO_ID);
        if !st_ok {
            g_rf_in_normal_ret = saved_nr;
            tc_error_node(nid, "an owned handle must come from an owning producer");
            return;
        }
        let sd = g_ast_slits[n.b as i64];
        if sd.spread != NO_ID && g_rf_flow.live && !tc_stopped() {
            rf_visit(sd.spread, false);
        }
        let si = tc_get_struct_inst(ty);
        if si != NO_ID {
            let inst = g_tc_sinsts[si as i64];
            let st_id = g_ast_types[ty as i64].sub;
            var i: u32 = 0;
            while i < sd.inits_len && g_rf_flow.live && !tc_stopped() {
                let ini = g_ast_inits[(sd.inits_off + i) as i64];
                var fi: i32 = i as i32;
                if ini.name.len > 0 { fi = tc_find_struct_field(st_id, ini.name); }
                let ft = if fi >= 0 && (fi as u32) < inst.ftypes_len {
                    g_tc_type_ids[(inst.ftypes_off + (fi as u32)) as i64]
                } else {
                    NO_ID
                };
                let moves = tc_has_ownership(ft);
                rf_visit(ini.val, moves);
                if moves { g_rf_pending += 1; }
                i += 1;
            }
        }
        g_rf_pending = old_p;
        g_rf_in_normal_ret = saved_nr;
        return;
    }
    if move {
        tc_error_node(nid, "this expression cannot transfer ownership");
        return;
    }
    let saved_nr = g_rf_in_normal_ret;
    g_rf_in_normal_ret = false;
    rf_visit_children(nid);
    g_rf_in_normal_ret = saved_nr;
}

fn rf_check_spec(spec_id: u32) {
    let sp = g_tc_specs[spec_id as i64];
    let sf = g_ast_fns[sp.fn_id as i64];
    if (sf.flags2 & (FNF2_TASK_FOREIGN | FNF2_TASK_ERASED)) != 0 || sf.task_comb != 0 { return; }

    rf_reset_state();
    g_rf_spec = spec_id;
    let fnm = ast_str(sf.name);
    g_rf_in_cleanup = (sf.flags2 & FNF2_TASK_STAGE) != 0 && fnm.len >= 8 &&
                      fnm[(fnm.len - 8)..fnm.len] == "#cleanup";

    if sp.rets_len > 1 {
        var ri: u32 = 0;
        while ri < sp.rets_len {
            if tc_has_ownership(g_tc_type_ids[(sp.rets_off + ri) as i64]) {
                tc_error_at(sf.fileidx, sf.line, sf.col, "return an owned value as the sole result");
                return;
            }
            ri += 1;
        }
    }
    if sp.body == NO_ID { return; }
    var pi: u32 = 0;
    while pi < sp.params_len {
        let pvid = g_tc_var_ids[(sp.params_off + pi) as i64];
        let p = g_tc_vars[pvid as i64];
        if tc_has_ownership(p.type_id) && !ast_span_eq_str(p.name, "closure#env") {
            if (p.flags & VF_ISVAR) != 0 || (sf.flags & (FNF_THREAD | FNF_EXPORT)) != 0 {
                tc_error_at(p.fileidx, p.line, p.col, "owned parameters require an immutable K parameter");
                return;
            }
            rf_add_owner(pvid, g_rf_scope);
        }
        pi += 1;
    }
    if (sf.flags & FNF_EXPORT) != 0 && sp.rets_len > 0 && tc_has_ownership(g_tc_type_ids[sp.rets_off as i64]) {
        tc_error_at(sf.fileidx, sf.line, sf.col, "an export cannot return an owned resource");
        return;
    }
    let ret_owns = sp.rets_len > 0 && tc_has_ownership(g_tc_type_ids[sp.rets_off as i64]);
    g_rf_in_normal_ret = false;
    rf_visit_block(sp.body, ret_owns);
    rf_leave(0, sp.body);
}

fn rf_check_global(nid: u32) {
    rf_reset_state();
    let n = g_ast_nodes[nid as i64];
    let vd = g_ast_vardecls[n.b as i64];
    if vd.destruct_len > 0 || vd.names_len > 1 {
        let voff = g_tc_naux[nid as i64];
        let vcnt = if vd.destruct_len > 0 { vd.destruct_len } else { vd.names_len };
        var i: u32 = 0;
        while i < vcnt {
            let vid = g_tc_var_ids[(voff + i) as i64];
            if vid != NO_ID && tc_has_ownership(g_tc_vars[vid as i64].type_id) {
                tc_error_node(nid, "globals cannot hold owned resources");
                return;
            }
            i += 1;
        }
    } else {
        let vid = g_tc_nsym[nid as i64];
        if vid != NO_ID && tc_has_ownership(g_tc_vars[vid as i64].type_id) {
            tc_error_node(nid, "globals cannot hold owned resources");
            return;
        }
    }
    var i: u32 = 0;
    while i < vd.inits_len && !tc_stopped() {
        rf_visit(g_ast_node_ids[(vd.inits_off + i) as i64], false);
        i += 1;
    }
}

fn tc_check_owned_program() {
    if tc_stopped() || !g_tc_has_ownership { return; }
    var gi: i64 = 0;
    while gi < g_tc_global_vds.len && !tc_stopped() {
        rf_check_global(g_tc_global_vds[gi]);
        gi += 1;
    }
    var si: i64 = 0;
    while si < g_tc_specs.len && !tc_stopped() {
        let sp = g_tc_specs[si];
        let sf = g_ast_fns[sp.fn_id as i64];
        if (sp.flags & SPF_FAILED) == 0 && (sf.flags & (FNF_BROKEN | FNF_BROKEN_SIG)) == 0 {
            rf_check_spec(si as u32);
        }
        si += 1;
    }
}

// ============================================================================
// PureChecker (`pure fn` Side-Effect Verification)
// ============================================================================

var g_pure_spec: u32 = NO_ID;

fn pure_root_var(nid: u32) -> u32 {
    var cur = nid;
    while cur != NO_ID {
        let n = g_ast_nodes[cur as i64];
        if n.kind == NK_IDENT { return g_tc_nsym[cur as i64]; }
        if n.kind == NK_DOT || n.kind == NK_INDEX || n.kind == NK_UNARY {
            cur = n.a;
            continue;
        }
        return NO_ID;
    }
    return NO_ID;
}

recursive fn pure_type_has_mut_ref_rec(tid: u32, vbase: i64) -> bool {
    if tid == NO_ID { return false; }
    var vi = vbase;
    while vi < g_tc_tmp_vis.len {
        if g_tc_tmp_vis[vi] == tid { return false; }
        vi += 1;
    }
    g_tc_tmp_vis.push(tid);
    let t = g_ast_types[tid as i64];
    if t.kind == TY_REF || t.kind == TY_SLICE {
        if (t.flags & TYF_CONST) == 0 { return true; }
        return pure_type_has_mut_ref_rec(t.sub, vbase);
    }
    if t.kind == TY_ARRAY || t.kind == TY_VARIANT {
        return pure_type_has_mut_ref_rec(t.sub, vbase);
    }
    if t.kind == TY_STRUCT {
        let si = tc_get_struct_inst(tid);
        if si != NO_ID {
            let inst = g_tc_sinsts[si as i64];
            var fi: u32 = 0;
            while fi < inst.ftypes_len {
                if pure_type_has_mut_ref_rec(g_tc_type_ids[(inst.ftypes_off + fi) as i64], vbase) { return true; }
                fi += 1;
            }
        }
    } else if t.kind == TY_ENUM {
        let ei = tc_get_enum_inst(tid);
        if ei != NO_ID {
            let einst = g_tc_einsts[ei as i64];
            var evi: u32 = 0;
            while evi < einst.vft_len {
                let vr = g_tc_vruns[(einst.vft_off + evi) as i64];
                var fi: u32 = 0;
                while fi < vr.fields_len {
                    if pure_type_has_mut_ref_rec(g_tc_type_ids[(vr.ftypes_off + fi) as i64], vbase) { return true; }
                    fi += 1;
                }
                evi += 1;
            }
        }
    }
    return false;
}

fn pure_type_has_mut_ref(tid: u32) -> bool {
    let vb = g_tc_tmp_vis.len;
    let res = pure_type_has_mut_ref_rec(tid, vb);
    if g_tc_tmp_vis.len > vb { g_tc_tmp_vis.pop_n(g_tc_tmp_vis.len - vb); }
    return res;
}

fn pure_check_write_target(target: u32, at: u32) {
    let vid = pure_root_var(target);
    if vid == NO_ID {
        tc_error_node(at, "pure fn cannot mutate external state");
        return;
    }
    let vd = g_tc_vars[vid as i64];
    if (vd.flags & VF_ISGLOBAL) != 0 {
        g_tc_msg.clear();
        g_tc_msg.append("pure fn cannot mutate global variable ");
        g_tc_msg.append(ast_str(vd.name));
        tc_error_node(at, g_tc_msg[..]);
        return;
    }
    if vd.owner_spec != g_pure_spec {
        g_tc_msg.clear();
        g_tc_msg.append("pure fn cannot mutate outer variable ");
        g_tc_msg.append(ast_str(vd.name));
        tc_error_node(at, g_tc_msg[..]);
        return;
    }
    if (vd.flags & VF_ISPARAM) != 0 && (tc_is_ref_or_slice(vd.type_id) || pure_type_has_mut_ref(vd.type_id)) {
        g_tc_msg.clear();
        g_tc_msg.append("pure fn cannot mutate through parameter ");
        g_tc_msg.append(ast_str(vd.name));
        tc_error_node(at, g_tc_msg[..]);
    }
}

fn pure_is_impure_builtin(bi: i8) -> bool {
    return bi == B_PRINT || bi == B_EXIT || bi == B_HARDWARE_THREADS ||
           bi == B_THREAD_SPAWN || bi == B_THREAD_SPAWN_CONTAINED || bi == B_THREAD_WAIT ||
           bi == B_QPUT || bi == B_QGET || bi == B_QPOLL || bi == B_QLIMIT;
}

recursive fn pure_visit(nid: u32) {
    if nid == NO_ID || tc_stopped() { return; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_FNDECL || k == NK_STRUCTDECL || k == NK_ENUMDECL || k == NK_ALIASDECL || k == NK_FUNVAL {
        return;
    }
    if k == NK_IDENT {
        let vid = g_tc_nsym[nid as i64];
        if vid != NO_ID {
            let vd = g_tc_vars[vid as i64];
            if (vd.flags & VF_ISGLOBAL) != 0 && ((vd.flags & VF_ISVAR) != 0 || pure_type_has_mut_ref(vd.type_id)) {
                g_tc_msg.clear();
                g_tc_msg.append("pure fn cannot read mutable global ");
                g_tc_msg.append(ast_str(vd.name));
                tc_error_node(nid, g_tc_msg[..]);
            } else if (vd.flags & VF_ISGLOBAL) == 0 && vd.owner_spec != NO_ID &&
                      vd.owner_spec != g_pure_spec && ((vd.flags & VF_ISVAR) != 0 || pure_type_has_mut_ref(vd.type_id)) {
                g_tc_msg.clear();
                g_tc_msg.append("pure fn cannot read outer mutable variable ");
                g_tc_msg.append(ast_str(vd.name));
                tc_error_node(nid, g_tc_msg[..]);
            }
        }
        return;
    }
    if k == NK_ASSIGN {
        pure_check_write_target(n.a, nid);
        pure_visit(n.a);
        pure_visit(n.b);
        return;
    }
    if k == NK_INCDEC {
        pure_check_write_target(n.a, nid);
        pure_visit(n.a);
        return;
    }
    if k == NK_CALL {
        let cd = g_ast_calls[n.b as i64];
        let has_cinfo = (g_tc_nflags[nid as i64] & TCNF_HAS_CINFO) != 0 &&
                        g_tc_naux[nid as i64] < (g_tc_calls.len as u32);
        let ci = if has_cinfo { g_tc_calls[g_tc_naux[nid as i64] as i64] } else { TcCallInfo {} };
        if (ci.flags & (CF_TASK_SCOPE | CF_NATIVE_TASK | CF_OWN_TASK | CF_TASK_CANCEL | CF_TASK_COMB | CF_TASK_AWAIT | CF_SCOPE_OP)) != 0 ||
           cd.task_await != TAW_NONE {
            tc_error_node(nid, "pure fn cannot start or await async tasks");
            return;
        }
        if (ci.flags & CF_CALLABLE_CALL) != 0 {
            tc_error_node(nid, "pure fn cannot invoke an unchecked runtime callable");
            return;
        }
        let bi = g_tc_nbi[nid as i64];
        if bi >= 0 {
            let meta = comp_builtin_meta(bi);
            if pure_is_impure_builtin(bi) {
                g_tc_msg.clear();
                g_tc_msg.append("pure fn cannot call impure builtin ");
                g_tc_msg.append(ast_str(g_ast_nodes[n.a as i64].text));
                tc_error_node(nid, g_tc_msg[..]);
                return;
            }
            let callee_n = g_ast_nodes[n.a as i64];
            let has_recv = callee_n.kind == NK_DOT && callee_n.a != NO_ID;
            let a0 = if has_recv { callee_n.a } else if cd.args_len > 0 { g_ast_node_ids[cd.args_off as i64] } else { NO_ID };
            if (meta.flags & BF_WRITE) != 0 && a0 != NO_ID {
                pure_check_write_target(a0, nid);
            }
            if bi == B_TO_BYTES {
                let out_arg = if has_recv && cd.args_len >= 1 { g_ast_node_ids[cd.args_off as i64] }
                              else if !has_recv && cd.args_len >= 2 { g_ast_node_ids[(cd.args_off + 1) as i64] }
                              else { NO_ID };
                if out_arg != NO_ID { pure_check_write_target(out_arg, nid); }
            }
            if has_cinfo && ci.fmtspecs_len > 0 {
                var fsi_p: u32 = 0;
                while fsi_p < ci.fmtspecs_len && !tc_stopped() {
                    let fsp_p = g_tc_spec_ids[(ci.fmtspecs_off + fsi_p) as i64];
                    if fsp_p != NO_ID {
                        let fsf_p = g_ast_fns[g_tc_specs[fsp_p as i64].fn_id as i64];
                        if (fsf_p.flags & FNF_PURE) == 0 {
                            g_tc_msg.clear();
                            g_tc_msg.append("pure fn cannot call impure render function ");
                            g_tc_msg.append(ast_str(fsf_p.qname));
                            tc_error_node(nid, g_tc_msg[..]);
                            return;
                        }
                    }
                    fsi_p += 1;
                }
            }
        } else if has_cinfo && ci.spec_id != NO_ID {
            let csf = g_ast_fns[g_tc_specs[ci.spec_id as i64].fn_id as i64];
            if (csf.flags & FNF_PURE) == 0 {
                g_tc_msg.clear();
                g_tc_msg.append("pure fn cannot call impure function ");
                g_tc_msg.append(ast_str(csf.qname));
                tc_error_node(nid, g_tc_msg[..]);
                return;
            }
        }
        if has_cinfo && ci.dispatch_len > 0 {
            var di: u32 = 0;
            while di < ci.dispatch_len {
                let dsp = g_tc_spec_ids[(ci.dispatch_off + di) as i64];
                if dsp != NO_ID {
                    let dsf = g_ast_fns[g_tc_specs[dsp as i64].fn_id as i64];
                    if (dsf.flags & FNF_PURE) == 0 {
                        g_tc_msg.clear();
                        g_tc_msg.append("pure fn cannot dispatch to impure function ");
                        g_tc_msg.append(ast_str(dsf.qname));
                        tc_error_node(nid, g_tc_msg[..]);
                        return;
                    }
                }
                di += 1;
            }
        }
        pure_visit(n.a);
        var ai: u32 = 0;
        while ai < cd.args_len && !tc_stopped() {
            pure_visit(g_ast_node_ids[(cd.args_off + ai) as i64]);
            ai += 1;
        }
        if has_cinfo && ci.fv_body != NO_ID { pure_visit(ci.fv_body); }
        return;
    }
    if k == NK_BLOCK {
        var i: u32 = 0;
        while i < n.b && !tc_stopped() {
            pure_visit(g_ast_node_ids[(n.a + i) as i64]);
            i += 1;
        }
        pure_visit(n.c);
        return;
    }
    if k == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        var i: u32 = 0;
        while i < vd.inits_len && !tc_stopped() {
            pure_visit(g_ast_node_ids[(vd.inits_off + i) as i64]);
            i += 1;
        }
        return;
    }
    if k == NK_IFEXPR || k == NK_SLICEEXPR {
        pure_visit(n.a);
        pure_visit(n.b);
        pure_visit(n.c);
        return;
    }
    if k == NK_MATCHEXPR {
        pure_visit(n.a);
        var i: u32 = 0;
        while i < n.c && !tc_stopped() {
            pure_visit(g_ast_arms[(n.b + i) as i64].body);
            i += 1;
        }
        return;
    }
    if k == NK_WHILE || k == NK_BINARY || k == NK_INDEX || k == NK_RANGEEXPR {
        pure_visit(n.a);
        pure_visit(n.b);
        return;
    }
    if k == NK_FORLOOP {
        let fd = g_ast_fors[n.b as i64];
        pure_visit(fd.iter);
        pure_visit(fd.body);
        return;
    }
    if k == NK_LOOPEXPR || k == NK_EARLYBLOCK || k == NK_DEFER || k == NK_UNARY || k == NK_ASCAST || k == NK_DOT || k == NK_BREAK {
        pure_visit(n.a);
        return;
    }
    if k == NK_RETURN {
        var i: u32 = 0;
        while i < n.b && !tc_stopped() {
            pure_visit(g_ast_node_ids[(n.a + i) as i64]);
            i += 1;
        }
        return;
    }
    if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG1) != 0 { pure_visit(n.c); }
        else if (n.flags & NF_FLAG0) != 0 { pure_visit(n.a); pure_visit(n.b); }
        else {
            var i: u32 = 0;
            while i < n.b && !tc_stopped() {
                pure_visit(g_ast_node_ids[(n.a + i) as i64]);
                i += 1;
            }
        }
        return;
    }
    if k == NK_STRUCTLIT {
        let sd = g_ast_slits[n.b as i64];
        if sd.spread != NO_ID && !tc_stopped() { pure_visit(sd.spread); }
        var i: u32 = 0;
        while i < sd.inits_len && !tc_stopped() {
            pure_visit(g_ast_inits[(sd.inits_off + i) as i64].val);
            i += 1;
        }
        return;
    }
    if k == NK_CONSTFOR || k == NK_CONSTIF {
        let blk = g_tc_naux[nid as i64];
        if blk != NO_ID { pure_visit(blk); }
    }
}

// ============================================================================
// Blood-Inspired Static Typed Capabilities (`needs { ... }`, `provide { ... }`)
// ============================================================================

pure fn cap_subset(req: u32, avail: u32) -> bool {
    return (req & (~avail)) == 0;
}

pure fn cap_missing(req: u32, avail: u32) -> u32
    ensures disjoint: (result & avail) == 0
{
    let m: u32 = req & (~avail);
    ghost {
        prove(((req & (~avail)) & avail) == 0) by(bit_vector);
    }
    return m;
}

pure fn cap_union(a: u32, b: u32) -> u32
    ensures monotone: ((result & a) == a) && ((result & b) == b)
{
    let u: u32 = a | b;
    ghost {
        prove(((a | b) & a) == a) by(bit_vector);
        prove(((a | b) & b) == b) by(bit_vector);
    }
    return u;
}

pure fn cap_mask_valid(mask: u32) -> bool
    ensures result == (mask <= CAP_ALL)
{
    return mask <= CAP_ALL;
}

fn cap_of_builtin(bi: i8) -> u32 {
    if bi == B_PRINT { return CAP_CONSOLE; }
    if bi == B_EXIT { return CAP_PROC; }
    if bi == B_HARDWARE_THREADS || bi == B_THREAD_SPAWN || bi == B_THREAD_SPAWN_CONTAINED ||
       bi == B_THREAD_WAIT || bi == B_QPUT || bi == B_QGET || bi == B_QPOLL || bi == B_QLIMIT {
        return CAP_THREADS;
    }
    return 0;
}

fn cap_of_extern(f: AstFn) -> u32 {
    if (f.flags2 & FNF2_HAS_NEEDS) != 0 { return f.caps_mask; }
    if (f.flags & FNF_PURE) != 0 { return 0; }
    let cn = ast_str(f.cname);
    if sh_starts_with(cn, "k_provide_") { return 0; }
    if sh_starts_with(cn, "k_net_") || sh_starts_with(cn, "k_tls_") { return CAP_NET; }
    if sh_starts_with(cn, "k_os_time") || sh_starts_with(cn, "k_os_clock") ||
       sh_starts_with(cn, "k_os_sleep") || sh_starts_with(cn, "k_os_timer") {
        return CAP_CLOCK;
    }
    if sh_starts_with(cn, "k_os_random") || sh_starts_with(cn, "k_os_csprng") ||
       sh_starts_with(cn, "k_crypto_rand") {
        return CAP_RAND;
    }
    if sh_starts_with(cn, "k_os_getenv") || sh_starts_with(cn, "k_os_setenv") ||
       sh_starts_with(cn, "k_os_unsetenv") || sh_starts_with(cn, "k_os_arg") ||
       sh_starts_with(cn, "k_os_resource_dir") || sh_starts_with(cn, "k_os_uname") ||
       sh_starts_with(cn, "k_os_sysctl") {
        return CAP_ENV;
    }
    if sh_starts_with(cn, "k_os_spawn") || sh_starts_with(cn, "k_os_wait") ||
       sh_starts_with(cn, "k_os_child_") || sh_starts_with(cn, "k_os_proc_") {
        return CAP_PROC;
    }
    if sh_starts_with(cn, "k_os_write_stdout") || sh_starts_with(cn, "k_os_write_stderr") ||
       sh_starts_with(cn, "k_os_flush_") || sh_starts_with(cn, "k_os_read_line") ||
       sh_starts_with(cn, "k_os_read_stdin") || sh_starts_with(cn, "k_os_is_tty") ||
       sh_starts_with(cn, "k_os_tty_") || sh_starts_with(cn, "k_os_enable_vt") {
        return CAP_CONSOLE;
    }
    if sh_starts_with(cn, "k_os_") { return CAP_FS; }
    return CAP_FFI;
}

pure fn cap_propagate_mask(cur: u32, callee: u32, allow: u32) -> u32
    ensures exact: result == (cur | (callee & allow))
{
    let added: u32 = callee & allow;
    let u:     u32 = cur | added;
    ghost {
        prove(((cur | added) & cur) == cur) by(bit_vector);
        prove(((cur | added) & added) == added) by(bit_vector);
    }
    return u;
}

// Single-pass capability & call-edge collector for `caller_si`: returns direct capabilities
// masked by `~granted`, and pushes dynamic callee edges `(caller_si, callee_si, ~granted)`
// so the transitive fixed-point runs over integer edges without re-walking ASTs.
recursive fn cap_collect_node(nid: u32, granted: u32, caller_si: u32,
                              ecaller: u32[>..]&, ecallee: u32[>..]&, eallow: u32[>..]&) -> u32 {
    if nid == NO_ID || nid >= g_ast_nodes.len { return 0; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_FNDECL || k == NK_STRUCTDECL || k == NK_ENUMDECL || k == NK_ALIASDECL || k == NK_FUNVAL {
        return 0;
    }
    if k == NK_PROVIDE {
        return cap_collect_node(n.a, granted | n.flags, caller_si, ecaller, ecallee, eallow);
    }
    var mask: u32 = 0;
    if k == NK_CALL {
        let cd = g_ast_calls[n.b as i64];
        let has_cinfo = (g_tc_nflags[nid as i64] & TCNF_HAS_CINFO) != 0 &&
                        g_tc_naux[nid as i64] < (g_tc_calls.len as u32);
        let ci = if has_cinfo { g_tc_calls[g_tc_naux[nid as i64] as i64] } else { TcCallInfo {} };
        if (ci.flags & (CF_TASK_SCOPE | CF_NATIVE_TASK | CF_OWN_TASK | CF_TASK_CANCEL | CF_TASK_COMB | CF_TASK_AWAIT | CF_SCOPE_OP)) != 0 ||
           cd.task_await != TAW_NONE {
            mask = mask | CAP_ASYNC;
        }
        let bi = g_tc_nbi[nid as i64];
        if bi >= 0 {
            mask = mask | cap_of_builtin(bi);
        } else if has_cinfo && ci.spec_id != NO_ID && ci.spec_id < g_tc_specs.len {
            let csf = g_ast_fns[g_tc_specs[ci.spec_id as i64].fn_id as i64];
            if (csf.flags & FNF_EXTERN) != 0 {
                mask = mask | cap_of_extern(csf);
            } else if (csf.flags2 & FNF2_HAS_NEEDS) != 0 {
                mask = mask | csf.caps_mask;
            } else if ci.spec_id != caller_si {
                ecaller.push(caller_si);
                ecallee.push(ci.spec_id);
                eallow.push(~granted);
            }
        }
        if has_cinfo && ci.dispatch_len > 0 {
            var di: u32 = 0;
            while di < ci.dispatch_len {
                let dsp = g_tc_spec_ids[(ci.dispatch_off + di) as i64];
                if dsp != NO_ID && dsp < g_tc_specs.len && dsp != caller_si {
                    ecaller.push(caller_si);
                    ecallee.push(dsp);
                    eallow.push(~granted);
                }
                di += 1;
            }
        }
        mask = mask | cap_collect_node(n.a, granted, caller_si, ecaller, ecallee, eallow);
        var ai: u32 = 0;
        while ai < cd.args_len {
            mask = mask | cap_collect_node(g_ast_node_ids[(cd.args_off + ai) as i64], granted, caller_si, ecaller, ecallee, eallow);
            ai += 1;
        }
        if has_cinfo && ci.fv_body != NO_ID {
            mask = mask | cap_collect_node(ci.fv_body, granted, caller_si, ecaller, ecallee, eallow);
        }
        return mask & (~granted);
    }
    if k == NK_BLOCK {
        var i: u32 = 0;
        while i < n.b {
            mask = mask | cap_collect_node(g_ast_node_ids[(n.a + i) as i64], granted, caller_si, ecaller, ecallee, eallow);
            i += 1;
        }
        mask = mask | cap_collect_node(n.c, granted, caller_si, ecaller, ecallee, eallow);
        return mask & (~granted);
    }
    if k == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        var i: u32 = 0;
        while i < vd.inits_len {
            mask = mask | cap_collect_node(g_ast_node_ids[(vd.inits_off + i) as i64], granted, caller_si, ecaller, ecallee, eallow);
            i += 1;
        }
        return mask & (~granted);
    }
    if k == NK_IFEXPR || k == NK_SLICEEXPR {
        mask = cap_collect_node(n.a, granted, caller_si, ecaller, ecallee, eallow) |
               cap_collect_node(n.b, granted, caller_si, ecaller, ecallee, eallow) |
               cap_collect_node(n.c, granted, caller_si, ecaller, ecallee, eallow);
        return mask & (~granted);
    }
    if k == NK_MATCHEXPR {
        mask = cap_collect_node(n.a, granted, caller_si, ecaller, ecallee, eallow);
        var i: u32 = 0;
        while i < n.c {
            mask = mask | cap_collect_node(g_ast_arms[(n.b + i) as i64].body, granted, caller_si, ecaller, ecallee, eallow);
            i += 1;
        }
        return mask & (~granted);
    }
    if k == NK_WHILE || k == NK_BINARY || k == NK_INDEX || k == NK_RANGEEXPR || k == NK_ASSIGN {
        return (cap_collect_node(n.a, granted, caller_si, ecaller, ecallee, eallow) |
                cap_collect_node(n.b, granted, caller_si, ecaller, ecallee, eallow)) & (~granted);
    }
    if k == NK_FORLOOP {
        let fd = g_ast_fors[n.b as i64];
        return (cap_collect_node(fd.iter, granted, caller_si, ecaller, ecallee, eallow) |
                cap_collect_node(fd.body, granted, caller_si, ecaller, ecallee, eallow)) & (~granted);
    }
    if k == NK_RETURN {
        var i: u32 = 0;
        while i < n.b {
            mask = mask | cap_collect_node(g_ast_node_ids[(n.a + i) as i64], granted, caller_si, ecaller, ecallee, eallow);
            i += 1;
        }
        return mask & (~granted);
    }
    if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG1) != 0 { mask = cap_collect_node(n.c, granted, caller_si, ecaller, ecallee, eallow); }
        else if (n.flags & NF_FLAG0) != 0 {
            mask = cap_collect_node(n.a, granted, caller_si, ecaller, ecallee, eallow) |
                   cap_collect_node(n.b, granted, caller_si, ecaller, ecallee, eallow);
        } else {
            var i: u32 = 0;
            while i < n.b {
                mask = mask | cap_collect_node(g_ast_node_ids[(n.a + i) as i64], granted, caller_si, ecaller, ecallee, eallow);
                i += 1;
            }
        }
        return mask & (~granted);
    }
    if k == NK_STRUCTLIT {
        let sd = g_ast_slits[n.b as i64];
        if sd.spread != NO_ID { mask = mask | cap_collect_node(sd.spread, granted, caller_si, ecaller, ecallee, eallow); }
        var i: u32 = 0;
        while i < sd.inits_len {
            mask = mask | cap_collect_node(g_ast_inits[(sd.inits_off + i) as i64].val, granted, caller_si, ecaller, ecallee, eallow);
            i += 1;
        }
        return mask & (~granted);
    }
    if k == NK_CONSTFOR || k == NK_CONSTIF {
        let blk = g_tc_naux[nid as i64];
        if blk != NO_ID { return cap_collect_node(blk, granted, caller_si, ecaller, ecallee, eallow); }
        return 0;
    }
    if k == NK_LOOPEXPR || k == NK_EARLYBLOCK || k == NK_DEFER || k == NK_UNARY ||
       k == NK_ASCAST || k == NK_DOT || k == NK_BREAK || k == NK_INCDEC {
        return cap_collect_node(n.a, granted, caller_si, ecaller, ecallee, eallow);
    }
    return 0;
}

var g_cap_cur_fn_id: u32 = NO_ID;

fn cap_report_missing(nid: u32, caller_qname: AstSpan, callee_name: const u8[:], req: u32, avail: u32) {
    let miss = cap_missing(req, avail);
    var mbuf: u8[>..] = [];
    var abuf: u8[>..] = [];
    ast_append_caps_csv(mbuf, miss);
    ast_append_caps_csv(abuf, avail);
    g_tc_msg.clear();
    g_tc_msg.append("function ");
    g_tc_msg.append(ast_str(caller_qname));
    g_tc_msg.append(" needs capability { ");
    g_tc_msg.append(mbuf[..]);
    g_tc_msg.append(" } to call ");
    g_tc_msg.append(callee_name);
    g_tc_msg.append(" (declared needs { ");
    g_tc_msg.append(abuf[..]);
    g_tc_msg.append(" })");
    tc_error_node(nid, g_tc_msg[..]);
    if g_cap_cur_fn_id != NO_ID && g_cap_cur_fn_id < g_ast_fns.len {
        let cf = g_ast_fns[g_cap_cur_fn_id as i64];
        var title: u8[>..] = "Add missing capability { ";
        title.append(mbuf[..]);
        title.append(" } to needs clause");
        var repl: u8[>..] = [];
        if cf.needs_rbrace_ln > 0 {
            if cf.caps_mask == 0 { repl.append(" "); } else { repl.append(", "); }
            repl.append(mbuf[..]);
            repl.append(" ");
            ast_attach_last_diag_fix(title[..], cf.fileidx, cf.needs_rbrace_ln, cf.needs_rbrace_col,
                                     cf.needs_rbrace_ln, cf.needs_rbrace_col, repl[..]);
        } else if cf.body != NO_ID && cf.body < g_ast_nodes.len {
            let bn = g_ast_nodes[cf.body as i64];
            repl.append("needs { ");
            repl.append(mbuf[..]);
            repl.append(" } ");
            ast_attach_last_diag_fix(title[..], cf.fileidx, bn.line, bn.col, bn.line, bn.col, repl[..]);
        }
    }
}

recursive fn cap_check_node(nid: u32, caller_qname: AstSpan, avail: u32) {
    if nid == NO_ID || nid >= g_ast_nodes.len || tc_stopped() { return; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_FNDECL || k == NK_STRUCTDECL || k == NK_ENUMDECL || k == NK_ALIASDECL || k == NK_FUNVAL {
        return;
    }
    if k == NK_PROVIDE {
        cap_check_node(n.a, caller_qname, cap_union(avail, n.flags));
        return;
    }
    if k == NK_CALL {
        let cd = g_ast_calls[n.b as i64];
        let has_cinfo = (g_tc_nflags[nid as i64] & TCNF_HAS_CINFO) != 0 &&
                        g_tc_naux[nid as i64] < (g_tc_calls.len as u32);
        let ci = if has_cinfo { g_tc_calls[g_tc_naux[nid as i64] as i64] } else { TcCallInfo {} };
        if (ci.flags & (CF_TASK_SCOPE | CF_NATIVE_TASK | CF_OWN_TASK | CF_TASK_CANCEL | CF_TASK_COMB | CF_TASK_AWAIT | CF_SCOPE_OP)) != 0 ||
           cd.task_await != TAW_NONE {
            if !cap_subset(CAP_ASYNC, avail) {
                cap_report_missing(nid, caller_qname, "async task operation", CAP_ASYNC, avail);
                return;
            }
        }
        let bi = g_tc_nbi[nid as i64];
        if bi >= 0 {
            let breq = cap_of_builtin(bi);
            if !cap_subset(breq, avail) {
                cap_report_missing(nid, caller_qname, ast_str(g_ast_nodes[n.a as i64].text), breq, avail);
                return;
            }
        } else if has_cinfo && ci.spec_id != NO_ID && ci.spec_id < g_tc_specs.len {
            let csf = g_ast_fns[g_tc_specs[ci.spec_id as i64].fn_id as i64];
            var creq: u32 = 0;
            if (csf.flags & FNF_EXTERN) != 0 {
                creq = cap_of_extern(csf);
            } else if (csf.flags2 & FNF2_HAS_NEEDS) != 0 {
                creq = csf.caps_mask;
            } else if ci.spec_id < g_tc_spec_caps.len {
                creq = g_tc_spec_caps[ci.spec_id as i64];
            }
            if !cap_subset(creq, avail) {
                cap_report_missing(nid, caller_qname, ast_str(csf.qname), creq, avail);
                return;
            }
        }
        cap_check_node(n.a, caller_qname, avail);
        var ai: u32 = 0;
        while ai < cd.args_len && !tc_stopped() {
            cap_check_node(g_ast_node_ids[(cd.args_off + ai) as i64], caller_qname, avail);
            ai += 1;
        }
        if has_cinfo && ci.fv_body != NO_ID { cap_check_node(ci.fv_body, caller_qname, avail); }
        return;
    }
    if k == NK_BLOCK {
        var i: u32 = 0;
        while i < n.b && !tc_stopped() {
            cap_check_node(g_ast_node_ids[(n.a + i) as i64], caller_qname, avail);
            i += 1;
        }
        cap_check_node(n.c, caller_qname, avail);
        return;
    }
    if k == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        var i: u32 = 0;
        while i < vd.inits_len && !tc_stopped() {
            cap_check_node(g_ast_node_ids[(vd.inits_off + i) as i64], caller_qname, avail);
            i += 1;
        }
        return;
    }
    if k == NK_IFEXPR || k == NK_SLICEEXPR {
        cap_check_node(n.a, caller_qname, avail);
        cap_check_node(n.b, caller_qname, avail);
        cap_check_node(n.c, caller_qname, avail);
        return;
    }
    if k == NK_MATCHEXPR {
        cap_check_node(n.a, caller_qname, avail);
        var i: u32 = 0;
        while i < n.c && !tc_stopped() {
            cap_check_node(g_ast_arms[(n.b + i) as i64].body, caller_qname, avail);
            i += 1;
        }
        return;
    }
    if k == NK_WHILE || k == NK_BINARY || k == NK_INDEX || k == NK_RANGEEXPR || k == NK_ASSIGN {
        cap_check_node(n.a, caller_qname, avail);
        cap_check_node(n.b, caller_qname, avail);
        return;
    }
    if k == NK_FORLOOP {
        let fd = g_ast_fors[n.b as i64];
        cap_check_node(fd.iter, caller_qname, avail);
        cap_check_node(fd.body, caller_qname, avail);
        return;
    }
    if k == NK_RETURN {
        var i: u32 = 0;
        while i < n.b && !tc_stopped() {
            cap_check_node(g_ast_node_ids[(n.a + i) as i64], caller_qname, avail);
            i += 1;
        }
        return;
    }
    if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG1) != 0 { cap_check_node(n.c, caller_qname, avail); }
        else if (n.flags & NF_FLAG0) != 0 { cap_check_node(n.a, caller_qname, avail); cap_check_node(n.b, caller_qname, avail); }
        else {
            var i: u32 = 0;
            while i < n.b && !tc_stopped() {
                cap_check_node(g_ast_node_ids[(n.a + i) as i64], caller_qname, avail);
                i += 1;
            }
        }
        return;
    }
    if k == NK_STRUCTLIT {
        let sd = g_ast_slits[n.b as i64];
        if sd.spread != NO_ID { cap_check_node(sd.spread, caller_qname, avail); }
        var i: u32 = 0;
        while i < sd.inits_len && !tc_stopped() {
            cap_check_node(g_ast_inits[(sd.inits_off + i) as i64].val, caller_qname, avail);
            i += 1;
        }
        return;
    }
    if k == NK_CONSTFOR || k == NK_CONSTIF {
        let blk = g_tc_naux[nid as i64];
        if blk != NO_ID { cap_check_node(blk, caller_qname, avail); }
        return;
    }
    if k == NK_LOOPEXPR || k == NK_EARLYBLOCK || k == NK_DEFER || k == NK_UNARY ||
       k == NK_ASCAST || k == NK_DOT || k == NK_BREAK || k == NK_INCDEC {
        cap_check_node(n.a, caller_qname, avail);
    }
}

fn tc_unwrap_provide_nodes() {
    var ni: i64 = 0;
    while ni < g_ast_nodes.len {
        if g_ast_nodes[ni].kind == NK_PROVIDE {
            let inner = g_ast_nodes[ni].a;
            if inner != NO_ID && inner < g_ast_nodes.len {
                g_ast_nodes[ni] = g_ast_nodes[inner as i64];
                if ni < g_tc_nty.len && inner < g_tc_nty.len {
                    g_tc_nty[ni] = g_tc_nty[inner as i64];
                }
            }
        }
        ni += 1;
    }
}

fn tc_check_capabilities_program() {
    if tc_stopped() { return; }
    // 1. Compute transitive inferred capability masks for every specialization (fixed point)
    g_tc_spec_caps.clear();
    while g_tc_spec_caps.len < g_tc_specs.len { g_tc_spec_caps.push(0); }
    var si: i64 = 0;
    while si < g_tc_specs.len {
        let sf = g_ast_fns[g_tc_specs[si].fn_id as i64];
        if (sf.flags & FNF_EXTERN) != 0 {
            g_tc_spec_caps[si] = cap_of_extern(sf);
        } else if (sf.flags2 & FNF2_HAS_NEEDS) != 0 {
            g_tc_spec_caps[si] = sf.caps_mask;
        }
        si += 1;
    }
    // 1. Single AST walk collecting direct capabilities + dynamic callee edges, then integer fixed point
    var ecaller: u32[>..] = [];
    var ecallee: u32[>..] = [];
    var eallow:  u32[>..] = [];
    si = 0;
    while si < g_tc_specs.len {
        let sp = g_tc_specs[si];
        let sf = g_ast_fns[sp.fn_id as i64];
        if (sp.flags & SPF_FAILED) == 0 && (sf.flags & (FNF_EXTERN | FNF_BROKEN | FNF_BROKEN_SIG)) == 0 &&
           sp.body != NO_ID {
            let direct = cap_collect_node(sp.body, 0, si as u32, ecaller, ecallee, eallow);
            g_tc_spec_caps[si] = g_tc_spec_caps[si] | direct;
        }
        si += 1;
    }
    var changed = true;
    var rounds: i64 = 0;
    while changed && rounds < 32 {
        changed = false;
        rounds += 1;
        var ei: i64 = 0;
        while ei < ecaller.len {
            let cs = ecaller[ei] as i64;
            let ds = ecallee[ei] as i64;
            let next = cap_propagate_mask(g_tc_spec_caps[cs], g_tc_spec_caps[ds], eallow[ei]);
            if next != g_tc_spec_caps[cs] {
                g_tc_spec_caps[cs] = next;
                changed = true;
            }
            ei += 1;
        }
    }
    // 2. Enforce declared `needs { ... }` subsets (skip FNF_PURE so pure_visit emits exact v1.0 messages)
    if g_tc_has_caps {
        si = 0;
        while si < g_tc_specs.len && !tc_stopped() {
            let sp = g_tc_specs[si];
            let sf = g_ast_fns[sp.fn_id as i64];
            if (sp.flags & SPF_FAILED) == 0 && (sf.flags & (FNF_BROKEN | FNF_BROKEN_SIG | FNF_EXTERN | FNF_PURE)) == 0 &&
               (sf.flags2 & FNF2_HAS_NEEDS) != 0 && sp.body != NO_ID {
                g_cap_cur_fn_id = sp.fn_id;
                cap_check_node(sp.body, sf.qname, sf.caps_mask);
            }
            si += 1;
        }
    }
    // 2b. Enforce k.kcl `package { capabilities = "..." }` ceiling for root & dependencies
    var any_pkg_budget = false;
    var pki: i64 = 0;
    while pki < g_prog_pkgs.len {
        if g_prog_pkgs[pki].has_caps { any_pkg_budget = true; break; }
        pki += 1;
    }
    if any_pkg_budget {
        var reported_fn: u8[>..] = [];
        while reported_fn.len < g_ast_fns.len { reported_fn.push(0); }
        si = 0;
        while si < g_tc_specs.len && !tc_stopped() {
            let sp = g_tc_specs[si];
            let sf = g_ast_fns[sp.fn_id as i64];
            if (sp.flags & SPF_FAILED) == 0 && (sf.flags & (FNF_BROKEN | FNF_BROKEN_SIG | FNF_EXTERN)) == 0 &&
               sp.body != NO_ID && sf.fileidx >= 0 && sf.fileidx < g_prog_files.len &&
               sp.fn_id < reported_fn.len && reported_fn[sp.fn_id] == 0 {
                let pkg = g_prog_files[sf.fileidx as i64].pkg;
                if pkg >= 0 && pkg < g_prog_pkgs.len && g_prog_pkgs[pkg as i64].has_caps {
                    let allowed = g_prog_pkgs[pkg as i64].caps_mask;
                    let excess = cap_missing(g_tc_spec_caps[si], allowed);
                    if excess != 0 {
                        reported_fn[sp.fn_id] = 1;
                        g_tc_msg.clear();
                        g_tc_msg.append("package capability budget exceeded: function ");
                        g_tc_msg.append(ast_str(sf.qname));
                        g_tc_msg.append(" uses { ");
                        var cbuf: u8[>..] = [];
                        ast_append_caps_csv(cbuf, excess);
                        g_tc_msg.append(cbuf[..]);
                        g_tc_msg.append(" } outside k.kcl capabilities");
                        if allowed == 0 {
                            g_tc_msg.append(" (none)");
                        } else {
                            g_tc_msg.append(" { ");
                            cbuf.clear();
                            ast_append_caps_csv(cbuf, allowed);
                            g_tc_msg.append(cbuf[..]);
                            g_tc_msg.append(" }");
                        }
                        tc_error_at(sf.fileidx, sf.line, sf.col, g_tc_msg[..]);
                    }
                }
            }
            si += 1;
        }
    }
    // 3. Erase NK_PROVIDE wrappers into plain NK_BLOCKs so all downstream passes stay zero-cost
    tc_unwrap_provide_nodes();
}

fn tc_check_pure_program() {
    if tc_stopped() || !g_tc_has_pure { return; }
    var si: i64 = 0;
    while si < g_tc_specs.len && !tc_stopped() {
        let sp = g_tc_specs[si];
        let sf = g_ast_fns[sp.fn_id as i64];
        if (sp.flags & SPF_FAILED) == 0 && (sf.flags & (FNF_BROKEN | FNF_BROKEN_SIG)) == 0 &&
           (sf.flags & FNF_PURE) != 0 {
            g_pure_spec = si as u32;
            var pi: u32 = 0;
            while pi < sp.params_len && !tc_stopped() {
                let p = g_tc_vars[g_tc_var_ids[(sp.params_off + pi) as i64] as i64];
                if !ast_span_eq_str(p.name, "closure#env") {
                    if (p.flags & VF_BORROWS) != 0 {
                        g_tc_msg.clear();
                        g_tc_msg.append("pure fn parameter ");
                        g_tc_msg.append(ast_str(p.name));
                        g_tc_msg.append(" cannot borrow an owned handle");
                        tc_error_at(p.fileidx, p.line, p.col, g_tc_msg[..]);
                    } else if tc_has_ownership(p.type_id) {
                        g_tc_msg.clear();
                        g_tc_msg.append("pure fn parameter ");
                        g_tc_msg.append(ast_str(p.name));
                        g_tc_msg.append(" cannot take an owned resource");
                        tc_error_at(p.fileidx, p.line, p.col, g_tc_msg[..]);
                    } else if pure_type_has_mut_ref(p.type_id) {
                        g_tc_msg.clear();
                        g_tc_msg.append("pure fn parameter ");
                        g_tc_msg.append(ast_str(p.name));
                        g_tc_msg.append(" must be read-only (const) or passed by value");
                        tc_error_at(p.fileidx, p.line, p.col, g_tc_msg[..]);
                    }
                }
                pi += 1;
            }
            if !tc_stopped() && (sf.flags & FNF_EXTERN) == 0 && sp.body != NO_ID {
                pure_visit(sp.body);
            }
        }
        si += 1;
    }
}

fn tc_static_views_only(gvid: u32) -> bool {
    let gvd = g_tc_vars[gvid as i64];
    if (gvd.flags & VF_ISVAR) != 0 { return false; }
    let gty = gvd.type_id;
    if gty == NO_ID || tc_class_of(gty) == SC_ROOT { return false; }
    if tc_has_rel_ref(gty, true) { return false; }
    let r = if tc_is_ref_or_slice(gty) { gvd.ref_prov.roots } else { gvd.contents };
    if r.unknown { return false; }
    var ri: i64 = 0;
    while ri < r.len {
        let a = tc_roots_get(r, ri);
        if a.root != ROOT_STATIC || (a.flags & RAF_EXACT) == 0 { return false; }
        ri += 1;
    }
    return true;
}

recursive fn tc_thread_visit_spec(sp_id: u32, entry_fn: u32, seen: u8[>..]&) {
    if sp_id == NO_ID || sp_id >= seen.len || seen[sp_id as i64] != 0 || tc_stopped() { return; }
    seen[sp_id as i64] = 1;
    let sp = g_tc_specs[sp_id as i64];
    if sp.body != NO_ID { tc_thread_visit_node(sp.body, entry_fn, seen); }
}

recursive fn tc_thread_check_type(tid: u32, at_nid: u32, entry_fn: u32, vbase: i64) {
    if tid == NO_ID || tc_stopped() { return; }
    var vi = vbase;
    while vi < g_tc_tmp_vis.len {
        if g_tc_tmp_vis[vi] == tid { return; }
        vi += 1;
    }
    g_tc_tmp_vis.push(tid);
    let t = g_ast_types[tid as i64];
    if (t.kind == TY_INT && (t.flags & TYF_HAS_IX) != 0) || (t.kind == TY_REF && t.name.len > 0) {
        let pvid = tc_resolve_pool_var(tid);
        if pvid != NO_ID && pvid < g_tc_vars.len {
            let co = g_tc_vars[pvid as i64].comp_owner;
            if co != NO_ID && co < g_tc_vars.len && (g_tc_vars[co as i64].flags & VF_ISGLOBAL) != 0 {
                g_tc_msg.clear();
                g_tc_msg.append("thread programs cannot copy root global ");
                g_tc_msg.append(ast_str(g_tc_vars[co as i64].name));
                g_tc_msg.append(" (named by a type reached from thread_fn ");
                g_tc_msg.append(ast_str(g_ast_fns[entry_fn as i64].name));
                g_tc_msg.append("); construct worker-local state instead");
                tc_error_node(at_nid, g_tc_msg[..]);
                return;
            }
        }
    }
    if t.kind == TY_REF || t.kind == TY_SLICE || t.kind == TY_ARRAY || t.kind == TY_VARIANT {
        tc_thread_check_type(t.sub, at_nid, entry_fn, vbase);
    } else if t.kind == TY_STRUCT {
        let si = tc_get_struct_inst(tid);
        if si != NO_ID && !tc_stopped() {
            let inst = g_tc_sinsts[si as i64];
            var fi: u32 = 0;
            while fi < inst.ftypes_len && !tc_stopped() {
                tc_thread_check_type(g_tc_type_ids[(inst.ftypes_off + fi) as i64], at_nid, entry_fn, vbase);
                fi += 1;
            }
        }
    } else if t.kind == TY_ENUM {
        let ei = tc_get_enum_inst(tid);
        if ei != NO_ID && !tc_stopped() {
            let einst = g_tc_einsts[ei as i64];
            var evi: u32 = 0;
            while evi < einst.vft_len && !tc_stopped() {
                let vr = g_tc_vruns[(einst.vft_off + evi) as i64];
                var fi: u32 = 0;
                while fi < vr.fields_len && !tc_stopped() {
                    tc_thread_check_type(g_tc_type_ids[(vr.ftypes_off + fi) as i64], at_nid, entry_fn, vbase);
                    fi += 1;
                }
                evi += 1;
            }
        }
    }
}

fn tc_thread_check_main_only(cal_sp: u32, call_nid: u32, entry_fn: u32) {
    if cal_sp == NO_ID || cal_sp >= g_tc_specs.len || tc_stopped() { return; }
    let sf = g_ast_fns[g_tc_specs[cal_sp as i64].fn_id as i64];
    if (sf.flags & FNF_EXTERN) == 0 { return; }
    let fidx = sf.fileidx as i64;
    if fidx < 0 || fidx >= g_prog_files.len { return; }
    let pkg = g_prog_files[fidx].pkg as i64;
    if pkg >= 0 && pkg < g_prog_pkgs.len && g_prog_pkgs[pkg].main_thread_only {
        g_tc_msg.clear();
        g_tc_msg.append(prog_stem_of(ast_str(g_prog_files[fidx].path)));
        g_tc_msg.append(" runs on the main thread only: ");
        g_tc_msg.append(ast_str(sf.qname));
        g_tc_msg.append(" is reached from thread_fn ");
        g_tc_msg.append(ast_str(g_ast_fns[entry_fn as i64].name));
        tc_error_node(call_nid, g_tc_msg[..]);
    }
}

recursive fn tc_thread_visit_node(nid: u32, entry_fn: u32, seen: u8[>..]&) {
    if nid == NO_ID || tc_stopped() { return; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if nid < g_tc_nty.len && g_tc_nty[nid as i64] != NO_ID {
        let vb = g_tc_tmp_vis.len;
        tc_thread_check_type(g_tc_nty[nid as i64], nid, entry_fn, vb);
        if g_tc_tmp_vis.len > vb { g_tc_tmp_vis.pop_n(g_tc_tmp_vis.len - vb); }
        if tc_stopped() { return; }
    }
    if k == NK_IDENT {
        let gvid = if nid < g_tc_nsym.len { g_tc_nsym[nid as i64] } else { NO_ID };
        if gvid != NO_ID && gvid < g_tc_vars.len && (g_tc_vars[gvid as i64].flags & VF_ISGLOBAL) != 0 {
            let gty = g_tc_vars[gvid as i64].type_id;
            if gty != NO_ID {
                if tc_class_of(gty) == SC_ROOT {
                    g_tc_msg.clear();
                    g_tc_msg.append("thread programs cannot copy root global ");
                    g_tc_msg.append(ast_str(n.text));
                    g_tc_msg.append(" (reached from thread_fn ");
                    g_tc_msg.append(ast_str(g_ast_fns[entry_fn as i64].name));
                    g_tc_msg.append("); construct worker-local state instead");
                    tc_error_node(nid, g_tc_msg[..]);
                    return;
                }
                if !tc_is_flat(gty) && !tc_static_views_only(gvid) {
                    g_tc_msg.clear();
                    g_tc_msg.append("thread programs may access only flat globals, and `let` globals whose references lead only to static data (§11.2): ");
                    g_tc_msg.append(ast_str(n.text));
                    g_tc_msg.append(" holds references");
                    if (g_tc_vars[gvid as i64].flags & VF_ISVAR) != 0 {
                        g_tc_msg.append(" and is a var");
                    }
                    g_tc_msg.append(" (reached from thread_fn ");
                    g_tc_msg.append(ast_str(g_ast_fns[entry_fn as i64].name));
                    g_tc_msg.push(')');
                    tc_error_node(nid, g_tc_msg[..]);
                    return;
                }
            }
        }
        return;
    }
    if k == NK_CALL {
        let cd = g_ast_calls[n.b as i64];
        let has_cinfo = (g_tc_nflags[nid as i64] & TCNF_HAS_CINFO) != 0 &&
                        g_tc_naux[nid as i64] < (g_tc_calls.len as u32);
        if has_cinfo {
            let ci = g_tc_calls[g_tc_naux[nid as i64] as i64];
            if (ci.flags & CF_CALLABLE_CALL) != 0 {
                tc_error_node(nid, "thread_fn cannot invoke an unchecked runtime callable");
                return;
            }
            if ci.spec_id != NO_ID {
                tc_thread_check_main_only(ci.spec_id, nid, entry_fn);
                if tc_stopped() { return; }
                tc_thread_visit_spec(ci.spec_id, entry_fn, seen);
            }
            var di: u32 = 0;
            while di < ci.dispatch_len && !tc_stopped() {
                let dsp = g_tc_spec_ids[(ci.dispatch_off + di) as i64];
                tc_thread_check_main_only(dsp, nid, entry_fn);
                if tc_stopped() { return; }
                tc_thread_visit_spec(dsp, entry_fn, seen);
                di += 1;
            }
            var fi_m: u32 = 0;
            while fi_m < ci.fmtspecs_len && !tc_stopped() {
                let fsp = g_tc_spec_ids[(ci.fmtspecs_off + fi_m) as i64];
                tc_thread_check_main_only(fsp, nid, entry_fn);
                if tc_stopped() { return; }
                tc_thread_visit_spec(fsp, entry_fn, seen);
                fi_m += 1;
            }
            var ti_s: u32 = 0;
            while ti_s < ci.scope_tasks_len && !tc_stopped() {
                let tsp = g_tc_spec_ids[(ci.scope_tasks_off + ti_s) as i64];
                tc_thread_check_main_only(tsp, nid, entry_fn);
                if tc_stopped() { return; }
                tc_thread_visit_spec(tsp, entry_fn, seen);
                ti_s += 1;
            }
            if ci.fv_body != NO_ID { tc_thread_visit_node(ci.fv_body, entry_fn, seen); }
        } else if nid < g_tc_nsym.len && g_tc_nsym[nid as i64] != NO_ID && g_tc_nsym[nid as i64] < (g_tc_specs.len as u32) {
            let csp = g_tc_nsym[nid as i64];
            tc_thread_check_main_only(csp, nid, entry_fn);
            if tc_stopped() { return; }
            tc_thread_visit_spec(csp, entry_fn, seen);
        }
        tc_thread_visit_node(n.a, entry_fn, seen);
        var ai: u32 = 0;
        while ai < cd.args_len && !tc_stopped() {
            tc_thread_visit_node(g_ast_node_ids[(cd.args_off + ai) as i64], entry_fn, seen);
            ai += 1;
        }
        return;
    }
    if k == NK_BLOCK {
        var i: u32 = 0;
        while i < n.b && !tc_stopped() {
            tc_thread_visit_node(g_ast_node_ids[(n.a + i) as i64], entry_fn, seen);
            i += 1;
        }
        tc_thread_visit_node(n.c, entry_fn, seen);
        return;
    }
    if k == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        var i: u32 = 0;
        while i < vd.inits_len && !tc_stopped() {
            tc_thread_visit_node(g_ast_node_ids[(vd.inits_off + i) as i64], entry_fn, seen);
            i += 1;
        }
        return;
    }
    if k == NK_ASSIGN || k == NK_WHILE || k == NK_BINARY || k == NK_INDEX || k == NK_RANGEEXPR {
        tc_thread_visit_node(n.a, entry_fn, seen);
        tc_thread_visit_node(n.b, entry_fn, seen);
        return;
    }
    if k == NK_IFEXPR || k == NK_SLICEEXPR {
        tc_thread_visit_node(n.a, entry_fn, seen);
        tc_thread_visit_node(n.b, entry_fn, seen);
        tc_thread_visit_node(n.c, entry_fn, seen);
        return;
    }
    if k == NK_MATCHEXPR {
        tc_thread_visit_node(n.a, entry_fn, seen);
        var i: u32 = 0;
        while i < n.c && !tc_stopped() {
            tc_thread_visit_node(g_ast_arms[(n.b + i) as i64].body, entry_fn, seen);
            i += 1;
        }
        return;
    }
    if k == NK_FORLOOP {
        let fd = g_ast_fors[n.b as i64];
        tc_thread_visit_node(fd.iter, entry_fn, seen);
        tc_thread_visit_node(fd.body, entry_fn, seen);
        return;
    }
    if k == NK_LOOPEXPR || k == NK_EARLYBLOCK || k == NK_DEFER || k == NK_UNARY || k == NK_ASCAST || k == NK_DOT || k == NK_BREAK || k == NK_INCDEC {
        tc_thread_visit_node(n.a, entry_fn, seen);
        return;
    }
    if k == NK_RETURN {
        var i: u32 = 0;
        while i < n.b && !tc_stopped() {
            tc_thread_visit_node(g_ast_node_ids[(n.a + i) as i64], entry_fn, seen);
            i += 1;
        }
        return;
    }
    if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG1) != 0 { tc_thread_visit_node(n.c, entry_fn, seen); }
        else if (n.flags & NF_FLAG0) != 0 { tc_thread_visit_node(n.a, entry_fn, seen); tc_thread_visit_node(n.b, entry_fn, seen); }
        else {
            var i: u32 = 0;
            while i < n.b && !tc_stopped() {
                tc_thread_visit_node(g_ast_node_ids[(n.a + i) as i64], entry_fn, seen);
                i += 1;
            }
        }
        return;
    }
    if k == NK_STRUCTLIT {
        let sd = g_ast_slits[n.b as i64];
        if sd.spread != NO_ID && !tc_stopped() { tc_thread_visit_node(sd.spread, entry_fn, seen); }
        var i: u32 = 0;
        while i < sd.inits_len && !tc_stopped() {
            tc_thread_visit_node(g_ast_inits[(sd.inits_off + i) as i64].val, entry_fn, seen);
            i += 1;
        }
        return;
    }
    if k == NK_CONSTFOR || k == NK_CONSTIF {
        let blk = g_tc_naux[nid as i64];
        if blk != NO_ID { tc_thread_visit_node(blk, entry_fn, seen); }
    }
}

fn tc_check_thread_globals() {
    var seen: u8[>..] = [];
    seen.resize(g_tc_specs.len, 0);
    var si: i64 = 0;
    while si < g_tc_specs.len && !tc_stopped() {
        let sp = g_tc_specs[si];
        let sf = g_ast_fns[sp.fn_id as i64];
        if (sp.flags & SPF_FAILED) == 0 && (sf.flags & FNF_THREAD) != 0 {
            var ci: i64 = 0;
            while ci < seen.len { seen[ci] = 0; ci += 1; }
            tc_thread_visit_spec(si as u32, sp.fn_id, seen);
        }
        si += 1;
    }
}
