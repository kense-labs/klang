// Pure-K self-hosted compiler — control-flow state, definite assignment,
// strict `let` reassignment, optional narrowing & rebind propagation, and
// outer-environment read/exit tracking (`src/typecheck_flow.h`, `src/typecheck_calls.h`).

import .ast;
import .tc_state;
import .tc_types;
import .tc_scope;

fn tc_flow_set_narrowed(vid: u32, nty: u32) {
    if vid == NO_ID || vid >= g_tc_vars.len { return; }
    g_tc_vars[vid as i64].narrowed = nty;
    if nty != NO_ID && (g_tc_vars[vid as i64].flags & VF_ISGLOBAL) != 0 {
        var i: i64 = 0;
        while i < g_tc_narrowed_glbs.len {
            if g_tc_narrowed_glbs[i] == vid { return; }
            i += 1;
        }
        g_tc_narrowed_glbs.push(vid);
    }
}

fn tc_flow_save() -> TcFlowSnap {
    let loff = g_tc_flow_locs.len as u32;
    let goff = g_tc_flow_glbs.len as u32;
    let koff = g_tc_flow_kills.len as u32;
    if g_tc_frames.len > 0 {
        // Collect all frames reachable lexically AND through active FunVal bindings
        // (mirrors C++ `NamedFrames`, `src/typecheck_flow.h:923-942`).
        var chain: i32[64] = [0; 64];
        var cn:    i64     = 0;
        let top_fi = (g_tc_frames.len - 1) as i32;
        chain[0] = top_fi;
        cn = 1;
        var bi_f: i64 = 0;
        while bi_f < g_tc_blk_fnvals.len && cn < 64 {
            let bf_fr = g_tc_blk_fnvals[bi_f].lex_frame;
            if bf_fr >= 0 && bf_fr < (g_tc_frames.len as i32) {
                var dup = false;
                var ci_d: i64 = 0;
                while ci_d < cn { if chain[ci_d] == bf_fr { dup = true; break; } ci_d += 1; }
                if !dup { chain[cn] = bf_fr; cn += 1; }
            }
            bi_f += 1;
        }
        var cur_c: i64 = 0;
        while cur_c < cn {
            let k = chain[cur_c];
            let fr_k = g_tc_frames[k as i64];
            if fr_k.lex_frame >= 0 && fr_k.lex_frame < (g_tc_frames.len as i32) && cn < 64 {
                var dup = false;
                var ci_d: i64 = 0;
                while ci_d < cn { if chain[ci_d] == fr_k.lex_frame { dup = true; break; } ci_d += 1; }
                if !dup { chain[cn] = fr_k.lex_frame; cn += 1; }
            }
            let sp_k = fr_k.spec_id;
            if sp_k != NO_ID && sp_k < (g_tc_specs.len as u32) {
                let sp = g_tc_specs[sp_k as i64];
                var fvi: u32 = 0;
                while fvi < sp.fnvals_len && cn < 64 {
                    let ffr = g_tc_fnvals[(sp.fnvals_off + fvi) as i64].lex_frame;
                    if ffr >= 0 && ffr < (g_tc_frames.len as i32) {
                        var dup = false;
                        var ci_d: i64 = 0;
                        while ci_d < cn { if chain[ci_d] == ffr { dup = true; break; } ci_d += 1; }
                        if !dup { chain[cn] = ffr; cn += 1; }
                    }
                    fvi += 1;
                }
            }
            cur_c += 1;
        }
        var ci: i64 = 0;
        while ci < cn {
            let fi = chain[ci];
            let fr = g_tc_frames[fi as i64];
            let lim = if fi == top_fi {
                g_tc_scope_vars.len as i32
            } else {
                g_tc_frames[(fi + 1) as i64].var_base
            };
            var i = fr.var_base;
            while i < lim {
                let vid = g_tc_scope_vars[i as i64];
                let vd = g_tc_vars[vid as i64];
                var fl: u8 = 0;
                if (vd.flags & VF_ASSIGNED) != 0 { fl = fl | 1; }
                if (vd.flags & VF_MAYBEASSIGNED) != 0 { fl = fl | 2; }
                g_tc_flow_locs.push(TcFlowEntry {
                    vid:      vid,
                    flags:    fl,
                    narrowed: vd.narrowed,
                });
                i += 1;
            }
            ci += 1;
        }
    }
    var gi: i64 = 0;
    while gi < g_tc_narrowed_glbs.len {
        let gvid = g_tc_narrowed_glbs[gi];
        let gnar = g_tc_vars[gvid as i64].narrowed;
        if gnar != NO_ID {
            g_tc_flow_glbs.push(TcFlowEntry {
                vid:      gvid,
                flags:    3,
                narrowed: gnar,
            });
        }
        gi += 1;
    }
    var ki = g_tc_kills_base;
    while ki < g_tc_kills.len {
        g_tc_flow_kills.push(g_tc_kills[ki]);
        ki += 1;
    }
    return TcFlowSnap {
        loc_off:   loff,
        loc_len:   (g_tc_flow_locs.len as u32) - loff,
        glb_off:   goff,
        glb_len:   (g_tc_flow_glbs.len as u32) - goff,
        kill_off:  koff,
        kill_len:  (g_tc_flow_kills.len as u32) - koff,
        reachable: g_tc_reachable,
    };
}

fn tc_flow_restore(snap: TcFlowSnap) {
    var i: u32 = 0;
    while i < snap.loc_len {
        let e = g_tc_flow_locs[(snap.loc_off + i) as i64];
        if e.vid < g_tc_vars.len {
            var vfl = g_tc_vars[e.vid as i64].flags & (~(VF_ASSIGNED | VF_MAYBEASSIGNED));
            if (e.flags & 1) != 0 { vfl = vfl | VF_ASSIGNED; }
            if (e.flags & 2) != 0 { vfl = vfl | VF_MAYBEASSIGNED; }
            g_tc_vars[e.vid as i64].flags = vfl;
            g_tc_vars[e.vid as i64].narrowed = e.narrowed;
        }
        i += 1;
    }
    var gi: i64 = 0;
    while gi < g_tc_narrowed_glbs.len {
        g_tc_vars[g_tc_narrowed_glbs[gi] as i64].narrowed = NO_ID;
        gi += 1;
    }
    var j: u32 = 0;
    while j < snap.glb_len {
        let g = g_tc_flow_glbs[(snap.glb_off + j) as i64];
        if g.vid < g_tc_vars.len {
            g_tc_vars[g.vid as i64].narrowed = g.narrowed;
        }
        j += 1;
    }
    if g_tc_kills.len > g_tc_kills_base {
        g_tc_kills.pop_n(g_tc_kills.len - g_tc_kills_base);
    }
    var ki: u32 = 0;
    while ki < snap.kill_len {
        g_tc_kills.push(g_tc_flow_kills[(snap.kill_off + ki) as i64]);
        ki += 1;
    }
    g_tc_reachable = snap.reachable;
}

fn tc_flow_find_loc(snap: TcFlowSnap, vid: u32) -> i64 {
    var i: u32 = 0;
    while i < snap.loc_len {
        if g_tc_flow_locs[(snap.loc_off + i) as i64].vid == vid {
            return snap.loc_off + i;
        }
        i += 1;
    }
    return -1;
}

fn tc_flow_join(a: TcFlowSnap, b: TcFlowSnap) -> TcFlowSnap {
    let base = tc_flow_save();
    // Project a & b onto currently live locals in `base`
    var i: u32 = 0;
    while i < base.loc_len {
        let idx = (base.loc_off + i) as i64;
        let vid = g_tc_flow_locs[idx].vid;
        let ai = if i < a.loc_len && g_tc_flow_locs[(a.loc_off + i) as i64].vid == vid {
            (a.loc_off + i) as i64
        } else {
            tc_flow_find_loc(a, vid)
        };
        let bi = if i < b.loc_len && g_tc_flow_locs[(b.loc_off + i) as i64].vid == vid {
            (b.loc_off + i) as i64
        } else {
            tc_flow_find_loc(b, vid)
        };
        let a_ass = if ai >= 0 { (g_tc_flow_locs[ai].flags & 1) != 0 } else { false };
        let a_may = if ai >= 0 { (g_tc_flow_locs[ai].flags & 2) != 0 } else { false };
        let a_nar = if ai >= 0 { g_tc_flow_locs[ai].narrowed } else { NO_ID };
        let b_ass = if bi >= 0 { (g_tc_flow_locs[bi].flags & 1) != 0 } else { false };
        let b_may = if bi >= 0 { (g_tc_flow_locs[bi].flags & 2) != 0 } else { false };
        let b_nar = if bi >= 0 { g_tc_flow_locs[bi].narrowed } else { NO_ID };
        let r_ass = (!a.reachable || a_ass) && (!b.reachable || b_ass);
        let r_may = (a.reachable && a_may) || (b.reachable && b_may);
        let r_nar = if !a.reachable { b_nar }
                    else if !b.reachable { a_nar }
                    else if a_nar != NO_ID && b_nar != NO_ID { a_nar }
                    else { NO_ID };
        var fl: u8 = 0;
        if r_ass { fl = fl | 1; }
        if r_may { fl = fl | 2; }
        g_tc_flow_locs[idx].flags = fl;
        g_tc_flow_locs[idx].narrowed = r_nar;
        i += 1;
    }
    // Re-build narrowed globals intersection
    if g_tc_flow_glbs.len > base.glb_off {
        g_tc_flow_glbs.pop_n(g_tc_flow_glbs.len - base.glb_off);
    }
    let goff = g_tc_flow_glbs.len as u32;
    if !a.reachable {
        var j: u32 = 0;
        while j < b.glb_len {
            g_tc_flow_glbs.push(g_tc_flow_glbs[(b.glb_off + j) as i64]);
            j += 1;
        }
    } else if !b.reachable {
        var j: u32 = 0;
        while j < a.glb_len {
            g_tc_flow_glbs.push(g_tc_flow_glbs[(a.glb_off + j) as i64]);
            j += 1;
        }
    } else {
        var ja: u32 = 0;
        while ja < a.glb_len {
            let ga = g_tc_flow_glbs[(a.glb_off + ja) as i64];
            var jb: u32 = 0;
            while jb < b.glb_len {
                if g_tc_flow_glbs[(b.glb_off + jb) as i64].vid == ga.vid {
                    g_tc_flow_glbs.push(ga);
                    break;
                }
                jb += 1;
            }
            ja += 1;
        }
    }
    if g_tc_flow_kills.len > base.kill_off {
        g_tc_flow_kills.pop_n(g_tc_flow_kills.len - base.kill_off);
    }
    let koff = g_tc_flow_kills.len as u32;
    if !a.reachable {
        var j: u32 = 0;
        while j < b.kill_len {
            g_tc_flow_kills.push(g_tc_flow_kills[(b.kill_off + j) as i64]);
            j += 1;
        }
    } else if !b.reachable {
        var j: u32 = 0;
        while j < a.kill_len {
            g_tc_flow_kills.push(g_tc_flow_kills[(a.kill_off + j) as i64]);
            j += 1;
        }
    } else {
        var ka: u32 = 0;
        while ka < a.kill_len {
            let ea = g_tc_flow_kills[(a.kill_off + ka) as i64];
            var kb: u32 = 0;
            while kb < b.kill_len {
                let eb = g_tc_flow_kills[(b.kill_off + kb) as i64];
                if ea.container == eb.container && ea.base == eb.base && ast_span_eq(ea.path, eb.path) {
                    let min_at = if ea.at < eb.at { ea.at } else { eb.at };
                    g_tc_flow_kills.push(TcKill { container: ea.container, base: ea.base, path: ea.path, at: min_at });
                    break;
                }
                kb += 1;
            }
            ka += 1;
        }
    }
    return TcFlowSnap {
        loc_off:   base.loc_off,
        loc_len:   base.loc_len,
        glb_off:   goff,
        glb_len:   (g_tc_flow_glbs.len as u32) - goff,
        kill_off:  koff,
        kill_len:  (g_tc_flow_kills.len as u32) - koff,
        reachable: a.reachable || b.reachable,
    };
}

fn tc_flow_same(a: TcFlowSnap, b: TcFlowSnap) -> bool {
    if a.reachable != b.reachable || a.loc_len != b.loc_len ||
       a.glb_len != b.glb_len || a.kill_len != b.kill_len {
        return false;
    }
    var i: u32 = 0;
    while i < a.loc_len {
        let ea = g_tc_flow_locs[(a.loc_off + i) as i64];
        let eb = g_tc_flow_locs[(b.loc_off + i) as i64];
        if ea.vid != eb.vid || ea.flags != eb.flags || (ea.narrowed != NO_ID) != (eb.narrowed != NO_ID) {
            return false;
        }
        i += 1;
    }
    var j: u32 = 0;
    while j < a.glb_len {
        let ga = g_tc_flow_glbs[(a.glb_off + j) as i64];
        var found = false;
        var k: u32 = 0;
        while k < b.glb_len {
            if g_tc_flow_glbs[(b.glb_off + k) as i64].vid == ga.vid { found = true; break; }
            k += 1;
        }
        if !found { return false; }
        j += 1;
    }
    var ka: u32 = 0;
    while ka < a.kill_len {
        let ea = g_tc_flow_kills[(a.kill_off + ka) as i64];
        var found = false;
        var kb: u32 = 0;
        while kb < b.kill_len {
            let eb = g_tc_flow_kills[(b.kill_off + kb) as i64];
            if ea.container == eb.container && ea.base == eb.base && ast_span_eq(ea.path, eb.path) {
                found = true;
                break;
            }
            kb += 1;
        }
        if !found { return false; }
        ka += 1;
    }
    return true;
}

fn tc_flow_pop(loc_mark: i64, glb_mark: i64, kill_mark: i64 = -1) {
    let llim = if loc_mark > g_tc_flow_pin_loc { loc_mark } else { g_tc_flow_pin_loc };
    let glim = if glb_mark > g_tc_flow_pin_glb { glb_mark } else { g_tc_flow_pin_glb };
    let klim = if kill_mark > g_tc_flow_pin_kill { kill_mark } else { g_tc_flow_pin_kill };
    if g_tc_flow_locs.len > llim { g_tc_flow_locs.pop_n(g_tc_flow_locs.len - llim); }
    if g_tc_flow_glbs.len > glim { g_tc_flow_glbs.pop_n(g_tc_flow_glbs.len - glim); }
    if kill_mark >= 0 && g_tc_flow_kills.len > klim { g_tc_flow_kills.pop_n(g_tc_flow_kills.len - klim); }
}

fn tc_flow_pin() {
    if g_tc_flow_locs.len > g_tc_flow_pin_loc { g_tc_flow_pin_loc = g_tc_flow_locs.len; }
    if g_tc_flow_glbs.len > g_tc_flow_pin_glb { g_tc_flow_pin_glb = g_tc_flow_glbs.len; }
    if g_tc_flow_kills.len > g_tc_flow_pin_kill { g_tc_flow_pin_kill = g_tc_flow_kills.len; }
}

fn tc_flow_merge_break(si: i64) {
    let cur = tc_flow_save();
    if !g_tc_scopes[si].has_break_flow {
        g_tc_scopes[si].break_flow = cur;
        g_tc_scopes[si].has_break_flow = true;
    } else {
        g_tc_scopes[si].break_flow = tc_flow_join(g_tc_scopes[si].break_flow, cur);
    }
    tc_flow_pin();
}

fn tc_flow_merge_back(si: i64) {
    let cur = tc_flow_save();
    if !g_tc_scopes[si].has_back_flow {
        g_tc_scopes[si].back_flow = cur;
        g_tc_scopes[si].has_back_flow = true;
    } else {
        g_tc_scopes[si].back_flow = tc_flow_join(g_tc_scopes[si].back_flow, cur);
    }
    tc_flow_pin();
}

fn tc_flow_join_break(sc: TcScope, own_exit: bool) {
    if !sc.has_break_flow { return; }
    if own_exit {
        let cur = tc_flow_save();
        tc_flow_restore(tc_flow_join(cur, sc.break_flow));
    } else {
        tc_flow_restore(sc.break_flow);
    }
}

// ============================================================================
// Outer-Environment Read/Exit & Optional Rebind Tracking (per FnSpec)
// ============================================================================

fn tc_trackable_env_var(vd: TcVar) -> bool {
    if (vd.flags & VF_ISGLOBAL) == 0 { return true; }
    if (vd.flags & VF_ASSIGNED) == 0 || (vd.flags & VF_MAYBEASSIGNED) == 0 { return true; }
    if vd.narrowed != NO_ID { return true; }
    if vd.type_id != NO_ID {
        let vt = g_ast_types[vd.type_id as i64];
        if vt.kind == TY_REF && (vt.flags & TYF_OPTIONAL) != 0 { return true; }
    }
    return false;
}

fn tc_note_env_read_spec(spec_id: u32, vid: u32) {
    if spec_id == NO_ID || vid == NO_ID || vid >= g_tc_vars.len { return; }
    let vd = g_tc_vars[vid as i64];
    if !tc_trackable_env_var(vd) { return; }
    if vd.owner_spec == spec_id && (vd.flags & VF_ISGLOBAL) == 0 { return; }
    var cur = g_tc_specs[spec_id as i64].env_read_head;
    while cur != NO_ID {
        if g_tc_env_reads[cur as i64].vid == vid { return; }
        cur = g_tc_env_reads[cur as i64].next;
    }
    let idx = g_tc_env_reads.len as u32;
    let is_ass = (vd.flags & VF_ASSIGNED) != 0;
    let is_may = (vd.flags & VF_MAYBEASSIGNED) != 0;
    let is_rrk = (vd.flags & VF_REFROOTKNOWN) != 0;
    let is_cbv = (vd.flags & VF_CONTENTBYTEVIEW) != 0;
    let is_sr = (vd.flags & VF_SLOTREF) != 0;
    g_tc_env_reads.push(TcEnvRead {
        vid:                  vid,
        assigned:             is_ass,
        maybeassigned:        is_may,
        narrowed:             vd.narrowed,
        refrootknown:         is_rrk,
        ref_prov:             vd.ref_prov,
        contents:             vd.contents,
        contentbyteview:      is_cbv,
        slotref:              is_sr,
        exit_assigned:        is_ass,
        exit_maybe:           is_may,
        exit_refrootknown:    is_rrk,
        exit_ref_prov:        vd.ref_prov,
        exit_contents:        vd.contents,
        exit_contentbyteview: is_cbv,
        exit_slotref:         is_sr,
        next:                 g_tc_specs[spec_id as i64].env_read_head,
    });
    g_tc_specs[spec_id as i64].env_read_head = idx;
}

fn tc_note_callee_env_reads(callee_id: u32) {
    let caller = tc_cur_spec();
    if caller == NO_ID || callee_id == NO_ID || caller == callee_id { return; }
    var cur = g_tc_specs[callee_id as i64].env_read_head;
    while cur != NO_ID {
        let r = g_tc_env_reads[cur as i64];
        if r.vid < g_tc_vars.len {
            let vd = g_tc_vars[r.vid as i64];
            if vd.owner_spec != caller || (vd.flags & VF_ISGLOBAL) != 0 {
                var known = false;
                var sc = g_tc_specs[caller as i64].env_read_head;
                while sc != NO_ID {
                    if g_tc_env_reads[sc as i64].vid == r.vid { known = true; break; }
                    sc = g_tc_env_reads[sc as i64].next;
                }
                if !known {
                    let idx = g_tc_env_reads.len as u32;
                    var cp = r;
                    cp.next = g_tc_specs[caller as i64].env_read_head;
                    g_tc_env_reads.push(cp);
                    g_tc_specs[caller as i64].env_read_head = idx;
                }
            }
        }
        cur = r.next;
    }
}

fn tc_share_cycle_env_reads(head_id: u32) {
    if head_id == NO_ID { return; }
    var m = g_tc_specs[head_id as i64].cycle_members;
    while m != NO_ID {
        var r = g_tc_specs[m as i64].env_read_head;
        while r != NO_ID {
            let er = g_tc_env_reads[r as i64];
            var dst = g_tc_specs[head_id as i64].cycle_members;
            while dst != NO_ID {
                if dst != m && er.vid < g_tc_vars.len {
                    let vd = g_tc_vars[er.vid as i64];
                    if vd.owner_spec != dst || (vd.flags & VF_ISGLOBAL) != 0 {
                        var has = false;
                        var dc = g_tc_specs[dst as i64].env_read_head;
                        while dc != NO_ID {
                            if g_tc_env_reads[dc as i64].vid == er.vid { has = true; break; }
                            dc = g_tc_env_reads[dc as i64].next;
                        }
                        if !has {
                            let idx = g_tc_env_reads.len as u32;
                            var cp = er;
                            cp.next = g_tc_specs[dst as i64].env_read_head;
                            g_tc_env_reads.push(cp);
                            g_tc_specs[dst as i64].env_read_head = idx;
                        }
                    }
                }
                dst = g_tc_specs[dst as i64].cycle_next;
            }
            r = er.next;
        }
        m = g_tc_specs[m as i64].cycle_next;
    }
}

fn tc_flow_restore_narrows_only(snap: TcFlowSnap) {
    var i: u32 = 0;
    while i < snap.loc_len {
        let e = g_tc_flow_locs[(snap.loc_off + i) as i64];
        if e.vid < g_tc_vars.len {
            g_tc_vars[e.vid as i64].narrowed = e.narrowed;
            if (e.flags & 1) != 0 {
                if (e.flags & 2) != 0 {
                    g_tc_vars[e.vid as i64].flags = g_tc_vars[e.vid as i64].flags | VF_MAYBEASSIGNED;
                } else {
                    g_tc_vars[e.vid as i64].flags = g_tc_vars[e.vid as i64].flags & (~VF_MAYBEASSIGNED);
                }
            }
        }
        i += 1;
    }
    var gi: i64 = 0;
    while gi < g_tc_narrowed_glbs.len {
        g_tc_vars[g_tc_narrowed_glbs[gi] as i64].narrowed = NO_ID;
        gi += 1;
    }
    var j: u32 = 0;
    while j < snap.glb_len {
        let g = g_tc_flow_glbs[(snap.glb_off + j) as i64];
        if g.vid < g_tc_vars.len {
            g_tc_vars[g.vid as i64].narrowed = g.narrowed;
        }
        j += 1;
    }
}

fn tc_note_env_read(vid: u32) {
    if vid == NO_ID || vid >= g_tc_vars.len || g_tc_frames.len == 0 { return; }
    let vd = g_tc_vars[vid as i64];
    if !tc_trackable_env_var(vd) { return; }
    let is_g = (vd.flags & VF_ISGLOBAL) != 0;
    var fi = g_tc_frames.len - 1;
    while fi >= 0 {
        let sp = g_tc_frames[fi].spec_id;
        if !is_g && sp == vd.owner_spec { break; }
        if sp != NO_ID {
            tc_note_env_read_spec(sp, vid);
        }
        fi -= 1;
    }
}

fn tc_env_unchanged(spec_id: u32) -> bool {
    var cur = g_tc_specs[spec_id as i64].env_read_head;
    while cur != NO_ID {
        let er = g_tc_env_reads[cur as i64];
        if er.vid < g_tc_vars.len {
            let vd = g_tc_vars[er.vid as i64];
            let cur_ass = (vd.flags & VF_ASSIGNED) != 0;
            let cur_may = (vd.flags & VF_MAYBEASSIGNED) != 0;
            if cur_ass != er.assigned { return false; }
            if (vd.flags & VF_ISVAR) == 0 && cur_may != er.maybeassigned { return false; }
            if (vd.narrowed != NO_ID) != (er.narrowed != NO_ID) { return false; }
            if (vd.flags & VF_ISGLOBAL) == 0 {
                if (vd.flags & VF_INSCOPE) == 0 { return false; }
                if ((vd.flags & VF_REFROOTKNOWN) != 0) != er.refrootknown { return false; }
                if !tc_prov_same(vd.ref_prov, er.ref_prov) { return false; }
                if !tc_roots_same(vd.contents, er.contents, RCMP_ALL) { return false; }
                if ((vd.flags & VF_CONTENTBYTEVIEW) != 0) != er.contentbyteview { return false; }
                if ((vd.flags & VF_SLOTREF) != 0) != er.slotref { return false; }
            }
        }
        cur = er.next;
    }
    return true;
}

fn tc_record_env_exits(spec_id: u32) {
    var cur = g_tc_specs[spec_id as i64].env_read_head;
    while cur != NO_ID {
        let vid = g_tc_env_reads[cur as i64].vid;
        if vid < g_tc_vars.len {
            let vd = g_tc_vars[vid as i64];
            g_tc_env_reads[cur as i64].exit_assigned = (vd.flags & VF_ASSIGNED) != 0;
            g_tc_env_reads[cur as i64].exit_maybe = (vd.flags & VF_MAYBEASSIGNED) != 0;
            g_tc_env_reads[cur as i64].exit_refrootknown = (vd.flags & VF_REFROOTKNOWN) != 0;
            g_tc_env_reads[cur as i64].exit_ref_prov = vd.ref_prov;
            g_tc_env_reads[cur as i64].exit_contents = vd.contents;
            g_tc_env_reads[cur as i64].exit_contentbyteview = (vd.flags & VF_CONTENTBYTEVIEW) != 0;
            g_tc_env_reads[cur as i64].exit_slotref = (vd.flags & VF_SLOTREF) != 0;
        }
        cur = g_tc_env_reads[cur as i64].next;
    }
}

fn tc_replay_env_exits(spec_id: u32) {
    let caller = tc_cur_spec();
    var cur = g_tc_specs[spec_id as i64].env_read_head;
    while cur != NO_ID {
        let er = g_tc_env_reads[cur as i64];
        if er.vid < g_tc_vars.len {
            if caller != NO_ID { tc_note_env_read_spec(caller, er.vid); }
            let vd = g_tc_vars[er.vid as i64];
            var vfl = vd.flags;
            if er.exit_assigned { vfl = vfl | VF_ASSIGNED; }
            else { vfl = vfl & (~VF_ASSIGNED); }
            if er.exit_maybe { vfl = vfl | VF_MAYBEASSIGNED; }
            g_tc_vars[er.vid as i64].flags = vfl;
            if (vd.flags & VF_ISGLOBAL) == 0 {
                let same_prov = ((vd.flags & VF_REFROOTKNOWN) != 0) == er.exit_refrootknown &&
                                tc_prov_same(vd.ref_prov, er.exit_ref_prov) &&
                                tc_roots_same(vd.contents, er.exit_contents, RCMP_ALL) &&
                                ((vd.flags & VF_CONTENTBYTEVIEW) != 0) == er.exit_contentbyteview &&
                                ((vd.flags & VF_SLOTREF) != 0) == er.exit_slotref;
                if !same_prov {
                    if er.exit_refrootknown { vfl = vfl | VF_REFROOTKNOWN; }
                    else { vfl = vfl & (~VF_REFROOTKNOWN); }
                    if er.exit_contentbyteview { vfl = vfl | VF_CONTENTBYTEVIEW; }
                    else { vfl = vfl & (~VF_CONTENTBYTEVIEW); }
                    if er.exit_slotref { vfl = vfl | VF_SLOTREF; }
                    g_tc_vars[er.vid as i64].flags = vfl;
                    g_tc_vars[er.vid as i64].ref_prov = er.exit_ref_prov;
                    g_tc_vars[er.vid as i64].contents = er.exit_contents;
                    tc_note_loop_fact(er.vid);
                    if vd.owner_spec != caller { g_tc_cycle_changed = true; }
                }
            }
        }
        cur = er.next;
    }
}

// ============================================================================
// BodyExits & OuterExits (Long-Distance Return & Reused Callee Flow, §4.4/§7.9)
// ============================================================================

fn tc_push_frame_exits(spec_id: u32, fr_idx: i64) -> i64, i64 {
    let ex_mark = g_tc_frame_exits.len;
    let ev_mark = g_tc_fexit_vars.len;
    let voff = g_tc_fexit_vars.len as u32;
    if fr_idx > 0 && fr_idx < g_tc_frames.len {
        var chain: i32[64] = [0; 64];
        var cn:    i64     = 0;
        let fr0 = g_tc_frames[fr_idx];
        if fr0.lex_frame >= 0 && fr0.lex_frame < (fr_idx as i32) {
            chain[0] = fr0.lex_frame;
            cn = 1;
        }
        if spec_id != NO_ID && spec_id < (g_tc_specs.len as u32) {
            let sp0 = g_tc_specs[spec_id as i64];
            var fvi: u32 = 0;
            while fvi < sp0.fnvals_len && cn < 64 {
                let ffr = g_tc_fnvals[(sp0.fnvals_off + fvi) as i64].lex_frame;
                if ffr >= 0 && ffr < (fr_idx as i32) {
                    var dup = false;
                    var ci_d: i64 = 0;
                    while ci_d < cn { if chain[ci_d] == ffr { dup = true; break; } ci_d += 1; }
                    if !dup { chain[cn] = ffr; cn += 1; }
                }
                fvi += 1;
            }
        }
        var cur_c: i64 = 0;
        while cur_c < cn {
            let k = chain[cur_c];
            let fr_k = g_tc_frames[k as i64];
            if fr_k.lex_frame >= 0 && fr_k.lex_frame < (fr_idx as i32) && cn < 64 {
                var dup = false;
                var ci_d: i64 = 0;
                while ci_d < cn { if chain[ci_d] == fr_k.lex_frame { dup = true; break; } ci_d += 1; }
                if !dup { chain[cn] = fr_k.lex_frame; cn += 1; }
            }
            let sp_k = fr_k.spec_id;
            if sp_k != NO_ID && sp_k < (g_tc_specs.len as u32) {
                let sp = g_tc_specs[sp_k as i64];
                var fvi: u32 = 0;
                while fvi < sp.fnvals_len && cn < 64 {
                    let ffr = g_tc_fnvals[(sp.fnvals_off + fvi) as i64].lex_frame;
                    if ffr >= 0 && ffr < (fr_idx as i32) {
                        var dup = false;
                        var ci_d: i64 = 0;
                        while ci_d < cn { if chain[ci_d] == ffr { dup = true; break; } ci_d += 1; }
                        if !dup { chain[cn] = ffr; cn += 1; }
                    }
                    fvi += 1;
                }
            }
            cur_c += 1;
        }
        var ci: i64 = 0;
        while ci < cn {
            let fi = chain[ci];
            let fr = g_tc_frames[fi as i64];
            let lim = g_tc_frames[(fi + 1) as i64].var_base;
            var i = fr.var_base;
            while i < lim {
                let vid = g_tc_scope_vars[i as i64];
                let vd = g_tc_vars[vid as i64];
                if (vd.flags & VF_ASSIGNED) == 0 {
                    g_tc_fexit_vars.push(vid);
                    g_tc_fexit_flags.push(if (vd.flags & VF_MAYBEASSIGNED) != 0 { 4 } else { 0 });
                }
                i += 1;
            }
            ci += 1;
        }
    }
    let eidx = g_tc_frame_exits.len as i32;
    g_tc_frame_exits.push(TcFrameExit {
        vars_off: voff,
        vars_len: (g_tc_fexit_vars.len as u32) - voff,
        reached:  false,
    });
    g_tc_frames[fr_idx].exits_idx = eidx;
    return ex_mark, ev_mark;
}

fn tc_apply_and_pop_frame_exits(ex_mark: i64, ev_mark: i64) {
    if ex_mark < g_tc_frame_exits.len {
        let ex = g_tc_frame_exits[ex_mark];
        if ex.reached {
            var i: u32 = 0;
            while i < ex.vars_len {
                let slot = (ex.vars_off + i) as i64;
                let vid = g_tc_fexit_vars[slot];
                let fl = g_tc_fexit_flags[slot];
                if vid < g_tc_vars.len {
                    var vfl = g_tc_vars[vid as i64].flags & (~(VF_ASSIGNED | VF_MAYBEASSIGNED));
                    if (fl & 1) != 0 { vfl = vfl | VF_ASSIGNED; }
                    if (fl & 2) != 0 { vfl = vfl | VF_MAYBEASSIGNED; }
                    g_tc_vars[vid as i64].flags = vfl;
                }
                i += 1;
            }
        }
        g_tc_frame_exits.pop_n(g_tc_frame_exits.len - ex_mark);
    }
    if g_tc_fexit_vars.len > ev_mark { g_tc_fexit_vars.pop_n(g_tc_fexit_vars.len - ev_mark); }
    if g_tc_fexit_flags.len > ev_mark { g_tc_fexit_flags.pop_n(g_tc_fexit_flags.len - ev_mark); }
}

fn tc_note_exit(tf: i32, added_oe: u32) {
    if !g_tc_reachable || tf < 0 || tf >= (g_tc_frames.len as i32) { return; }
    let eidx = g_tc_frames[tf as i64].exits_idx;
    if eidx < 0 || eidx >= (g_tc_frame_exits.len as i32) { return; }
    let ex = g_tc_frame_exits[eidx as i64];
    var i: u32 = 0;
    while i < ex.vars_len {
        let slot = (ex.vars_off + i) as i64;
        let vid = g_tc_fexit_vars[slot];
        let vd = g_tc_vars[vid as i64];
        var is_ass = (vd.flags & VF_ASSIGNED) != 0;
        var is_may = (vd.flags & VF_MAYBEASSIGNED) != 0;
        if added_oe != NO_ID {
            let oe = g_tc_outer_exits[added_oe as i64];
            var oj: u32 = 0;
            while oj < oe.vars_len {
                if g_tc_oexit_vars[(oe.vars_off + oj) as i64] == vid {
                    let ofl = g_tc_oexit_flags[(oe.vars_off + oj) as i64];
                    if (ofl & 1) != 0 { is_ass = true; }
                    if (ofl & 2) != 0 { is_may = true; }
                    break;
                }
                oj += 1;
            }
        }
        let old_fl = g_tc_fexit_flags[slot];
        let new_ass = (!ex.reached || (old_fl & 1) != 0) && is_ass;
        let new_may = (ex.reached && (old_fl & 2) != 0) || is_may;
        var nfl: u8 = old_fl & 4;
        if new_ass { nfl = nfl | 1; }
        if new_may { nfl = nfl | 2; }
        g_tc_fexit_flags[slot] = nfl;
        i += 1;
    }
    g_tc_frame_exits[eidx as i64].reached = true;

    let target = g_tc_frames[tf as i64].spec_id;
    var k = (tf + 1) as i64;
    while k < g_tc_frames.len {
        let midx = g_tc_frames[k].exits_idx;
        let ksp = g_tc_frames[k].spec_id;
        if midx >= 0 && midx < (g_tc_frame_exits.len as i32) && ksp != NO_ID && !g_tc_frames[k].isfunval {
            let mine = g_tc_frame_exits[midx as i64];
            var cur_oe = g_tc_specs[ksp as i64].outer_exit_head;
            while cur_oe != NO_ID && g_tc_outer_exits[cur_oe as i64].target_spec != target {
                cur_oe = g_tc_outer_exits[cur_oe as i64].next;
            }
            let noff = g_tc_oexit_vars.len as u32;
            var mi: u32 = 0;
            while mi < mine.vars_len {
                let mv = g_tc_fexit_vars[(mine.vars_off + mi) as i64];
                let m_on_entry = (g_tc_fexit_flags[(mine.vars_off + mi) as i64] & 4) != 0;
                var in_ex = false;
                var ei: u32 = 0;
                while ei < ex.vars_len {
                    if g_tc_fexit_vars[(ex.vars_off + ei) as i64] == mv { in_ex = true; break; }
                    ei += 1;
                }
                if in_ex {
                    let vd = g_tc_vars[mv as i64];
                    var is_ass = (vd.flags & VF_ASSIGNED) != 0;
                    var is_may = (vd.flags & VF_MAYBEASSIGNED) != 0;
                    if added_oe != NO_ID {
                        let aoe = g_tc_outer_exits[added_oe as i64];
                        var oj: u32 = 0;
                        while oj < aoe.vars_len {
                            if g_tc_oexit_vars[(aoe.vars_off + oj) as i64] == mv {
                                let ofl = g_tc_oexit_flags[(aoe.vars_off + oj) as i64];
                                if (ofl & 1) != 0 { is_ass = true; }
                                if (ofl & 2) != 0 { is_may = true; }
                                break;
                            }
                            oj += 1;
                        }
                    }
                    var n_ofl: u8 = 0;
                    if cur_oe != NO_ID {
                        let exist = g_tc_outer_exits[cur_oe as i64];
                        var old_o_fl: u8  = 0;
                        var ej:       u32 = 0;
                        while ej < exist.vars_len {
                            if g_tc_oexit_vars[(exist.vars_off + ej) as i64] == mv {
                                old_o_fl = g_tc_oexit_flags[(exist.vars_off + ej) as i64];
                                break;
                            }
                            ej += 1;
                        }
                        if (old_o_fl & 1) != 0 && is_ass { n_ofl = n_ofl | 1; }
                        if (old_o_fl & 2) != 0 || (is_may && !m_on_entry) { n_ofl = n_ofl | 2; }
                    } else {
                        if is_ass { n_ofl = n_ofl | 1; }
                        if is_may && !m_on_entry { n_ofl = n_ofl | 2; }
                    }
                    if n_ofl != 0 {
                        g_tc_oexit_vars.push(mv);
                        g_tc_oexit_flags.push(n_ofl);
                    }
                }
                mi += 1;
            }
            if cur_oe != NO_ID {
                g_tc_outer_exits[cur_oe as i64].vars_off = noff;
                g_tc_outer_exits[cur_oe as i64].vars_len = (g_tc_oexit_vars.len as u32) - noff;
            } else {
                let oe_id = g_tc_outer_exits.len as u32;
                g_tc_outer_exits.push(TcOuterExit {
                    target_spec: target,
                    vars_off:    noff,
                    vars_len:    (g_tc_oexit_vars.len as u32) - noff,
                    next:        g_tc_specs[ksp as i64].outer_exit_head,
                });
                g_tc_specs[ksp as i64].outer_exit_head = oe_id;
            }
        }
        k += 1;
    }
}

fn tc_replay_outer_exits(spec_id: u32) {
    if spec_id == NO_ID || spec_id >= (g_tc_specs.len as u32) { return; }
    var cur = g_tc_specs[spec_id as i64].outer_exit_head;
    while cur != NO_ID {
        let tgt = g_tc_outer_exits[cur as i64].target_spec;
        var fi = g_tc_frames.len - 1;
        while fi >= 0 {
            if !g_tc_frames[fi].isfunval && g_tc_frames[fi].spec_id == tgt {
                tc_note_exit(fi as i32, cur);
                break;
            }
            fi -= 1;
        }
        cur = g_tc_outer_exits[cur as i64].next;
    }
}

fn tc_note_rebind_opt(vid: u32) {
    if vid == NO_ID || vid >= g_tc_vars.len { return; }
    let vd = g_tc_vars[vid as i64];
    if vd.type_id == NO_ID || g_ast_types[vd.type_id as i64].kind != TY_REF ||
       (g_ast_types[vd.type_id as i64].flags & TYF_OPTIONAL) == 0 {
        return;
    }
    let cur_sp = tc_cur_spec();
    if cur_sp == NO_ID { return; }
    if vd.owner_spec == cur_sp && (vd.flags & VF_ISGLOBAL) == 0 { return; }
    var cur = g_tc_specs[cur_sp as i64].rebind_head;
    while cur != NO_ID {
        if g_tc_rebinds[cur as i64].vid == vid { return; }
        cur = g_tc_rebinds[cur as i64].next;
    }
    let idx = g_tc_rebinds.len as u32;
    g_tc_rebinds.push(TcRebindNode {
        vid:  vid,
        next: g_tc_specs[cur_sp as i64].rebind_head,
    });
    g_tc_specs[cur_sp as i64].rebind_head = idx;
}

fn tc_apply_callee_rebinds(spec_id: u32) {
    if spec_id == NO_ID { return; }
    let sp = g_tc_specs[spec_id as i64];
    if (g_ast_fns[sp.fn_id as i64].flags2 & FNF2_TASK_ERASED) != 0 {
        var gi: i64 = 0;
        while gi < g_tc_glob_vids.len {
            let gd = g_tc_glob_vids[gi];
            if gd != NO_ID && gd < g_tc_vars.len && (g_tc_vars[gd as i64].flags & VF_ISVAR) != 0 {
                g_tc_vars[gd as i64].narrowed = NO_ID;
                tc_note_rebind_opt(gd);
            }
            gi += 1;
        }
        return;
    }
    var cur = if (sp.flags & (SPF_INPROGRESS | SPF_STALE)) != 0 {
        if sp.prev_rec != NO_ID { g_tc_prev_recs[sp.prev_rec as i64].rebind_head } else { NO_ID }
    } else {
        sp.rebind_head
    };
    while cur != NO_ID {
        let vid = g_tc_rebinds[cur as i64].vid;
        if vid < g_tc_vars.len {
            g_tc_vars[vid as i64].narrowed = NO_ID;
            tc_note_rebind_opt(vid);
        }
        cur = g_tc_rebinds[cur as i64].next;
    }
}
