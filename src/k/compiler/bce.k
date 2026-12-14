// Pure-K self-hosted compiler — Bounds Check Elimination (BCE) pass
// (`src/bce.h` walk, loop analyses, interprocedural summaries & driver).

import os;
import strutil;
import .token;
import .ast;
import .builtins;
import .program;
import .tc_state;
import .tc_types;
import .bce_domain;
import .bce_terms;

// ============================================================================
// Stack-Disciplined KillsScope & Scratch Pools (§7.8 safe)
// ============================================================================

struct BceKsSnap {
    flow:    BceFlowSnap = BceFlowSnap {},
    mode:    u8          = BM_JUDGE,
    anybump: bool        = false,
    active:  bool        = false,
    use_k:   bool        = false,
    use_sh:  bool        = false,
    use_rb:  bool        = false,
    use_vk:  bool        = false,
    k_ep:    u32         = 0,
    sh_ep:   u32         = 0,
    rb_ep:   u32         = 0,
    vk_ep:   u32         = 0,
    k_base:  i64         = 0,
    sh_base: i64         = 0,
    rb_base: i64         = 0,
    vk_base: i64         = 0,
}

fn bce_next_ks_ep() -> u32 {
    g_bce_ks_next_ep += 1;
    if g_bce_ks_next_ep == 0 {
        var i: i64 = 0;
        while i < g_bce_ks_k_mark.len { g_bce_ks_k_mark[i] = 0; i += 1; }
        i = 0;
        while i < g_bce_ks_sh_mark.len { g_bce_ks_sh_mark[i] = 0; i += 1; }
        i = 0;
        while i < g_bce_ks_rb_mark.len { g_bce_ks_rb_mark[i] = 0; i += 1; }
        i = 0;
        while i < g_bce_ks_vk_mark.len { g_bce_ks_vk_mark[i] = 0; i += 1; }
        g_bce_ks_next_ep = 1;
    }
    return g_bce_ks_next_ep;
}

fn bce_ks_enter(use_k: bool, use_sh: bool, use_rb: bool, use_vk: bool) -> BceKsSnap {
    let s = BceKsSnap {
        flow:    bce_flow_push(),
        mode:    g_bce_mode,
        anybump: g_bce_anybump,
        active:  g_bce_ks_active,
        use_k:   g_bce_ks_use_k,
        use_sh:  g_bce_ks_use_sh,
        use_rb:  g_bce_ks_use_rb,
        use_vk:  g_bce_ks_use_vk,
        k_ep:    g_bce_ks_k_ep,
        sh_ep:   g_bce_ks_sh_ep,
        rb_ep:   g_bce_ks_rb_ep,
        vk_ep:   g_bce_ks_vk_ep,
        k_base:  g_bce_ks_k_list.len,
        sh_base: g_bce_ks_sh_list.len,
        rb_base: g_bce_ks_rb_list.len,
        vk_base: g_bce_ks_vk_list.len,
    };
    g_bce_ks_active = use_k || use_sh || use_rb || use_vk;
    g_bce_ks_use_k = use_k;
    g_bce_ks_use_sh = use_sh;
    g_bce_ks_use_rb = use_rb;
    g_bce_ks_use_vk = use_vk;
    if use_k { g_bce_ks_k_ep = bce_next_ks_ep(); }
    if use_sh { g_bce_ks_sh_ep = bce_next_ks_ep(); }
    if use_rb { g_bce_ks_rb_ep = bce_next_ks_ep(); }
    if use_vk { g_bce_ks_vk_ep = bce_next_ks_ep(); }
    g_bce_anybump = false;
    g_bce_mode = BM_KILLS;
    return s;
}

fn bce_ks_exit(s: BceKsSnap) {
    bce_flow_restore_pop(s.flow);
    g_bce_mode = s.mode;
    g_bce_anybump = s.anybump;
    g_bce_ks_active = s.active;
    g_bce_ks_use_k = s.use_k;
    g_bce_ks_use_sh = s.use_sh;
    g_bce_ks_use_rb = s.use_rb;
    g_bce_ks_use_vk = s.use_vk;
    g_bce_ks_k_ep = s.k_ep;
    g_bce_ks_sh_ep = s.sh_ep;
    g_bce_ks_rb_ep = s.rb_ep;
    g_bce_ks_vk_ep = s.vk_ep;
    if g_bce_ks_k_list.len > s.k_base { g_bce_ks_k_list.pop_n(g_bce_ks_k_list.len - s.k_base); }
    if g_bce_ks_sh_list.len > s.sh_base { g_bce_ks_sh_list.pop_n(g_bce_ks_sh_list.len - s.sh_base); }
    if g_bce_ks_rb_list.len > s.rb_base { g_bce_ks_rb_list.pop_n(g_bce_ks_rb_list.len - s.rb_base); }
    if g_bce_ks_vk_list.len > s.vk_base { g_bce_ks_vk_list.pop_n(g_bce_ks_vk_list.len - s.vk_base); }
}

// Global scratch stacks used across recursive walks
var g_bce_call_an:    u32[>..<]     = [];
var g_bce_call_ints:  BceTerm[>..<] = [];
var g_bce_call_slens: BceTerm[>..<] = [];
var g_bce_call_agen:  i32[>..<]     = [];
var g_bce_eff_p_tmp:  i32[>..<]     = [];
var g_bce_eff_ip_tmp: i32[>..<]     = [];
var g_bce_eff_v_tmp:  u32[>..<]     = [];
var g_bce_eff_iv_tmp: u32[>..<]     = [];
var g_bce_site_terms: BceTerm[>..<] = [];
var g_bce_site_to:    BceBase[>..<] = [];
var g_bce_site_ys:    i64[>..<]     = [];
var g_bce_seed_bs:    BceBase[>..<] = [];
var g_bce_seed_ok:    u8[>..<]      = [];
var g_bce_step_w:     u32[>..<]     = [];
var g_bce_step_v:     u32[>..<]     = [];
var g_bce_step_c:     i64[>..<]     = [];
var g_bce_for_pushed: i32[>..<]     = [];
var g_bce_for_cnt_p:  i32[>..<]     = [];
var g_bce_for_cnt_k:  i64[>..<]     = [];
var g_bce_for_ob_ep:  u32[>..<]     = [];
var g_bce_for_ob_tag: u32           = 0;
var g_bce_for_ppid:   i32[>..<]     = [];
var g_bce_for_pk:     i64[>..<]     = [];
var g_bce_for_plen:   BceTerm[>..<] = [];

// LoopViewRefs scratch stacks
var g_bce_lv_vars:     u32[>..<]           = [];
var g_bce_lv_bfrom:    u32[>..<]           = [];
var g_bce_lv_bto:      u32[>..<]           = [];
var g_bce_lv_flds:     BceHoistField[>..<] = [];
var g_bce_lv_fpaths:   i32[>..<]           = [];
var g_bce_lv_nv:       u32[>..<]           = [];
var g_bce_lv_npid:     i32[>..<]           = [];
var g_bce_lv_nfidx:    i64[>..<]           = [];
var g_bce_lv_nfpid:    i32[>..<]           = [];
var g_bce_lv_kill_ep:  u32[>..<]           = [];
var g_bce_lv_kill_tag: u32                 = 0;

// ============================================================================
// Call Effects Application & Call Site Recording
// ============================================================================

fn bce_fv_remap(call_nid: u32, vid: u32) -> u32 {
    if !bce_has_cinfo(call_nid) { return vid; }
    let ci = g_tc_calls[g_tc_naux[call_nid as i64] as i64];
    var i: u32 = 0;
    while i < ci.fvremap_len {
        let rm = g_tc_fvremaps[(ci.fvremap_off + i) as i64];
        if rm.from_vid == vid { return rm.to_vid; }
        i += 1;
    }
    return vid;
}

fn bce_call_kills(call_nid: u32) {
    let sp = g_tc_nsym[call_nid as i64];
    let has_ci = bce_has_cinfo(call_nid);
    let dlen = if has_ci { g_tc_calls[g_tc_naux[call_nid as i64] as i64].dispatch_len } else { 0 };
    if sp == NO_ID && dlen == 0 {
        bce_kill_by_call();
        return;
    }
    let p_base = g_bce_eff_p_tmp.len;
    let ip_base = g_bce_eff_ip_tmp.len;
    let v_base = g_bce_eff_v_tmp.len;
    let iv_base = g_bce_eff_iv_tmp.len;
    var op = false;
    var iop = false;
    var known = true;

    if sp != NO_ID {
        if sp >= g_bce_effects.len { known = false; }
        else {
            let e = g_bce_effects[sp as i64];
            if e.opaque { op = true; }
            if e.intopaque { iop = true; }
            var i: u32 = 0;
            while i < e.p_len { bce_eff_add_i32_from(g_bce_eff_p_tmp, p_base, g_bce_eff_params[(e.p_off + i) as i64]); i += 1; }
            i = 0;
            while i < e.ip_len { bce_eff_add_i32_from(g_bce_eff_ip_tmp, ip_base, g_bce_eff_params[(e.ip_off + i) as i64]); i += 1; }
            i = 0;
            while i < e.v_len { bce_eff_add_u32_from(g_bce_eff_v_tmp, v_base, g_bce_eff_vars[(e.v_off + i) as i64]); i += 1; }
            i = 0;
            while i < e.iv_len { bce_eff_add_u32_from(g_bce_eff_iv_tmp, iv_base, g_bce_eff_vars[(e.iv_off + i) as i64]); i += 1; }
        }
    }
    if has_ci && dlen > 0 {
        let doff = g_tc_calls[g_tc_naux[call_nid as i64] as i64].dispatch_off;
        var di: u32 = 0;
        while di < dlen {
            let ds = g_tc_spec_ids[(doff + di) as i64];
            if ds == NO_ID || ds >= g_bce_effects.len { known = false; break; }
            let e = g_bce_effects[ds as i64];
            if e.opaque { op = true; }
            if e.intopaque { iop = true; }
            var i: u32 = 0;
            while i < e.p_len { bce_eff_add_i32_from(g_bce_eff_p_tmp, p_base, g_bce_eff_params[(e.p_off + i) as i64]); i += 1; }
            i = 0;
            while i < e.ip_len { bce_eff_add_i32_from(g_bce_eff_ip_tmp, ip_base, g_bce_eff_params[(e.ip_off + i) as i64]); i += 1; }
            i = 0;
            while i < e.v_len { bce_eff_add_u32_from(g_bce_eff_v_tmp, v_base, g_bce_eff_vars[(e.v_off + i) as i64]); i += 1; }
            i = 0;
            while i < e.iv_len { bce_eff_add_u32_from(g_bce_eff_iv_tmp, iv_base, g_bce_eff_vars[(e.iv_off + i) as i64]); i += 1; }
            di += 1;
        }
    }
    if !known {
        g_bce_eff_p_tmp.pop_n(g_bce_eff_p_tmp.len - p_base);
        g_bce_eff_ip_tmp.pop_n(g_bce_eff_ip_tmp.len - ip_base);
        g_bce_eff_v_tmp.pop_n(g_bce_eff_v_tmp.len - v_base);
        g_bce_eff_iv_tmp.pop_n(g_bce_eff_iv_tmp.len - iv_base);
        bce_kill_by_call();
        return;
    }
    if has_ci && g_tc_calls[g_tc_naux[call_nid as i64] as i64].fvremap_len > 0 {
        var vi = v_base;
        while vi < g_bce_eff_v_tmp.len {
            g_bce_eff_v_tmp[vi] = bce_fv_remap(call_nid, g_bce_eff_v_tmp[vi]);
            vi += 1;
        }
        vi = iv_base;
        while vi < g_bce_eff_iv_tmp.len {
            g_bce_eff_iv_tmp[vi] = bce_fv_remap(call_nid, g_bce_eff_iv_tmp[vi]);
            vi += 1;
        }
    }

    let an_base = g_bce_call_an.len;
    bce_call_push_argnodes(call_nid, g_bce_call_an);
    let an_len = g_bce_call_an.len - an_base;

    var done = false;
    if op {
        bce_kill_by_call();
        done = true;
    }
    if !done {
        var i = p_base;
        while i < g_bce_eff_p_tmp.len {
            let j = g_bce_eff_p_tmp[i] as i64;
            if j < 0 || j >= an_len { bce_kill_by_call(); done = true; break; }
            bce_kill_arg_storage(g_bce_call_an[an_base + j]);
            i += 1;
        }
    }
    if !done {
        var i = v_base;
        while i < g_bce_eff_v_tmp.len {
            let v = g_bce_eff_v_tmp[i];
            bce_storage_write_kill(UK_OWNED, v, v, NO_ID);
            i += 1;
        }
        if iop {
            bce_opaque_int_write_kill();
            done = true;
        }
    }
    if !done {
        var i = ip_base;
        while i < g_bce_eff_ip_tmp.len {
            let j = g_bce_eff_ip_tmp[i] as i64;
            if j < 0 || j >= an_len { bce_opaque_int_write_kill(); done = true; break; }
            bce_kill_arg_int(g_bce_call_an[an_base + j]);
            i += 1;
        }
    }
    if !done {
        var i = iv_base;
        while i < g_bce_eff_iv_tmp.len {
            let v = g_bce_eff_iv_tmp[i];
            bce_note_int(bce_owner_target(v));
            bce_bump_var(v, true);
            i += 1;
        }
    }

    g_bce_call_an.pop_n(an_len);
    g_bce_eff_p_tmp.pop_n(g_bce_eff_p_tmp.len - p_base);
    g_bce_eff_ip_tmp.pop_n(g_bce_eff_ip_tmp.len - ip_base);
    g_bce_eff_v_tmp.pop_n(g_bce_eff_v_tmp.len - v_base);
    g_bce_eff_iv_tmp.pop_n(g_bce_eff_iv_tmp.len - iv_base);
}

fn bce_eff_add_i32_from(arr: i32[>..<]&, base: i64, val: i32) {
    var i = base;
    while i < arr.len { if arr[i] == val { return; } i += 1; }
    arr.push(val);
}

fn bce_eff_add_u32_from(arr: u32[>..<]&, base: i64, val: u32) {
    var i = base;
    while i < arr.len { if arr[i] == val { return; } i += 1; }
    arr.push(val);
}

fn bce_ensure_iface(sp_id: u32) -> u32, u32 {
    let si = sp_id as i64;
    if g_bce_iface_built[si] != 0 { return g_bce_iface_off[si], g_bce_iface_len[si]; }
    let off = g_bce_iface_bases.len as u32;
    g_bce_iface_bases.push(BceIfaceBase { islen: false, param: -1 });
    let sp = g_tc_specs[si];
    var j: u32 = 0;
    while j < sp.params_len {
        let p = g_tc_var_ids[(sp.params_off + j) as i64];
        if bce_int_base_var(p) {
            g_bce_iface_bases.push(BceIfaceBase { islen: false, param: j as i32 });
        } else if p != NO_ID && bce_len_trackable(g_tc_vars[p as i64].type_id) {
            g_bce_iface_bases.push(BceIfaceBase { islen: true, param: j as i32 });
        }
        j += 1;
    }
    let len = (g_bce_iface_bases.len as u32) - off;
    g_bce_iface_built[si] = 1;
    g_bce_iface_off[si] = off;
    g_bce_iface_len[si] = len;
    return off, len;
}

fn bce_record_site_one(sp_id: u32, an: const u32[:], ints: const BceTerm[:],
                       slens: const BceTerm[:], moved: bool) {
    let si = sp_id as i64;
    g_bce_sites[si].seen += 1;
    if !g_bce_sites[si].viable { return; }
    let boff, blen = bce_ensure_iface(sp_id);
    let n = blen as i64;
    if n <= 1 || an.len < g_tc_specs[si].params_len {
        g_bce_sites[si].viable = false;
        return;
    }
    if g_bce_sites[si].c_len == 0 {
        let coff = g_bce_site_cells.len as u32;
        var k: i64 = 0;
        while k < n * n { g_bce_site_cells.push(BCE_MIN_I64); k += 1; }
        g_bce_sites[si].c_off = coff;
        g_bce_sites[si].c_len = (n * n) as u32;
    }
    let coff = g_bce_sites[si].c_off as i64;
    g_bce_site_terms.clear();
    g_bce_site_terms.push(BceTerm { ok: true, b: bce_zero(), off: 0 });
    var k: i64 = 1;
    while k < n {
        let ib = g_bce_iface_bases[boff + k];
        let j = ib.param as i64;
        if ib.islen {
            if moved || j >= an.len || j >= slens.len { g_bce_site_terms.push(BceTerm {}); }
            else { g_bce_site_terms.push(bce_arg_len_term(an[j], slens[j])); }
        } else {
            if j >= ints.len { g_bce_site_terms.push(BceTerm {}); }
            else { g_bce_site_terms.push(ints[j]); }
        }
        k += 1;
    }
    // Collect all valid site bases and check which rows still have finite cells to update
    g_bce_site_to.clear();
    k = 0;
    while k < n {
        if g_bce_site_terms[k].ok { g_bce_site_to.push(g_bce_site_terms[k].b); }
        k += 1;
    }
    var anyfinite = false;
    var need_graph = false;
    var x: i64 = 0;
    while x < n {
        if g_bce_site_terms[x].ok {
            var y: i64 = 0;
            while y < n {
                if y != x && g_bce_site_terms[y].ok && g_bce_site_cells[coff + x * n + y] != BCE_INF {
                    need_graph = true;
                    break;
                }
                y += 1;
            }
            if need_graph { break; }
        }
        x += 1;
    }
    // Build graph ONCE for all n interface bases instead of n times
    g_bce_site_ys.clear();
    if need_graph {
        let _ = bce_bf_build_graph(bce_zero(), g_bce_site_to[..], true, false);
        k = 0;
        while k < n {
            if g_bce_site_terms[k].ok {
                g_bce_site_ys.push(bce_bf_find_node(g_bce_site_terms[k].b));
            } else {
                g_bce_site_ys.push(-1);
            }
            k += 1;
        }
    }
    x = 0;
    while x < n {
        let tx = g_bce_site_terms[x];
        var row_need = false;
        if tx.ok && need_graph {
            var y: i64 = 0;
            while y < n {
                if y != x && g_bce_site_terms[y].ok && g_bce_site_cells[coff + x * n + y] != BCE_INF {
                    row_need = true;
                    break;
                }
                y += 1;
            }
        }
        if row_need {
            bce_bf_relax_from(g_bce_site_ys[x] as i32, false);
        }
        var y: i64 = 0;
        while y < n {
            if y != x {
                let cidx = coff + x * n + y;
                if g_bce_site_cells[cidx] != BCE_INF {
                    var cv = BCE_INF;
                    if row_need && g_bce_site_terms[y].ok {
                        let dv = bce_bf_dist_get(g_bce_site_ys[y] as i32);
                        if dv != BCE_INF { cv = bce_sat_add(dv, tx.off - g_bce_site_terms[y].off); }
                    }
                    if cv > g_bce_site_cells[cidx] { g_bce_site_cells[cidx] = cv; }
                    if g_bce_site_cells[cidx] != BCE_INF { anyfinite = true; }
                }
            }
            y += 1;
        }
        x += 1;
    }
    if !anyfinite { g_bce_sites[si].viable = false; }
}

fn bce_record_site(call_nid: u32, an: const u32[:], ints: const BceTerm[:],
                   slens: const BceTerm[:], moved: bool) {
    let sp = g_tc_nsym[call_nid as i64];
    if sp != NO_ID { bce_record_site_one(sp, an, ints, slens, moved); }
    if bce_has_cinfo(call_nid) {
        let ci = g_tc_calls[g_tc_naux[call_nid as i64] as i64];
        var i: u32 = 0;
        while i < ci.dispatch_len {
            let ds = g_tc_spec_ids[(ci.dispatch_off + i) as i64];
            if ds != NO_ID { bce_record_site_one(ds, an, ints, slens, moved); }
            i += 1;
        }
    }
}

fn bce_seed_entry_facts(sp_id: u32) {
    let si = sp_id as i64;
    if g_bce_opaque_sp[si] != 0 { return; }
    let s = g_bce_sites[si];
    if !s.viable || s.seen == 0 || s.seen != g_bce_nsites[si] { return; }
    let boff, blen = bce_ensure_iface(sp_id);
    let n = blen as i64;
    let sp = g_tc_specs[si];
    g_bce_seed_bs.clear();
    g_bce_seed_ok.clear();
    g_bce_seed_bs.push(bce_zero());
    g_bce_seed_ok.push(1);
    var k: i64 = 1;
    while k < n {
        let ib = g_bce_iface_bases[boff + k];
        let p = g_tc_var_ids[(sp.params_off + (ib.param as u32)) as i64];
        if ib.islen {
            let pid = bce_place_of_var(p);
            if pid >= 0 {
                g_bce_seed_bs.push(bce_len_base(pid));
                g_bce_seed_ok.push(1);
            } else {
                g_bce_seed_bs.push(bce_zero());
                g_bce_seed_ok.push(0);
            }
        } else {
            g_bce_seed_bs.push(bce_var_base(p));
            g_bce_seed_ok.push(1);
        }
        k += 1;
    }
    let coff = s.c_off as i64;
    var x: i64 = 0;
    while x < n {
        if g_bce_seed_ok[x] != 0 {
            var y: i64 = 0;
            while y < n {
                if x != y && g_bce_seed_ok[y] != 0 {
                    let cv = g_bce_site_cells[coff + x * n + y];
                    if cv != BCE_INF && cv != BCE_MIN_I64 {
                        bce_add_fact_b(g_bce_seed_bs[x], g_bce_seed_bs[y], cv);
                    }
                }
                y += 1;
            }
        }
        x += 1;
    }
}

// ============================================================================
// Loop Hoisting Helpers (`RefIndexed`, `BoundRefs`, `FieldIndexed`, `LoopViewRefs`)
// ============================================================================

recursive fn bce_ref_indexed(nid: u32, base: i64) {
    if nid == NO_ID { return; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_INDEX && n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_IDENT {
        let vid = g_tc_nsym[n.a as i64];
        if vid != NO_ID && vid < g_tc_vars.len {
            let t = g_tc_vars[vid as i64].type_id;
            if t != NO_ID && g_ast_types[t as i64].kind == TY_REF {
                let s = g_ast_types[t as i64].sub;
                if s != NO_ID && g_ast_types[s as i64].kind == TY_ARRAY && g_ast_types[s as i64].akind != AK_FIXED {
                    var dup = false;
                    var j = base;
                    while j < g_bce_lv_vars.len { if g_bce_lv_vars[j] == vid { dup = true; break; } j += 1; }
                    if !dup { g_bce_lv_vars.push(vid); }
                }
            }
        }
    }
    if k == NK_BLOCK {
        var i: u32 = 0;
        while i < n.b { bce_ref_indexed(g_ast_node_ids[(n.a + i) as i64], base); i += 1; }
        bce_ref_indexed(n.c, base);
    } else if k == NK_IFEXPR || k == NK_SLICEEXPR {
        bce_ref_indexed(n.a, base);
        bce_ref_indexed(n.b, base);
        bce_ref_indexed(n.c, base);
    } else if k == NK_WHILE || k == NK_BINARY || k == NK_ASSIGN || k == NK_INDEX || k == NK_RANGEEXPR {
        bce_ref_indexed(n.a, base);
        bce_ref_indexed(n.b, base);
    } else if k == NK_INLINEBLOCK {
        bce_ref_indexed(n.c, base);
    } else if k == NK_LOOPEXPR || k == NK_EARLYBLOCK || k == NK_DEFER {
        bce_ref_indexed(n.a, base);
    } else if k == NK_FORLOOP {
        let fd = g_ast_fors[n.b as i64];
        bce_ref_indexed(fd.iter, base);
        bce_ref_indexed(fd.body, base);
    } else if k == NK_MATCHEXPR {
        bce_ref_indexed(n.a, base);
        var i: u32 = 0;
        while i < n.c { bce_ref_indexed(g_ast_arms[(n.b + i) as i64].body, base); i += 1; }
    } else if k == NK_CALL {
        if bce_has_cinfo(nid) {
            let ci = g_tc_calls[g_tc_naux[nid as i64] as i64];
            if ci.val_args_len > 0 {
                if n.a != NO_ID && g_ast_nodes[n.a as i64].kind != NK_DOT { bce_ref_indexed(n.a, base); }
                var ai: u32 = 0;
                while ai < ci.val_args_len { bce_ref_indexed(g_tc_call_args[(ci.val_args_off + ai) as i64], base); ai += 1; }
            } else {
                bce_ref_indexed(n.a, base);
                let cd = g_ast_calls[n.b as i64];
                var ai: u32 = 0;
                while ai < cd.args_len { bce_ref_indexed(g_ast_node_ids[(cd.args_off + ai) as i64], base); ai += 1; }
            }
            bce_ref_indexed(ci.fv_body, base);
        } else {
            bce_ref_indexed(n.a, base);
            let cd = g_ast_calls[n.b as i64];
            var ai: u32 = 0;
            while ai < cd.args_len { bce_ref_indexed(g_ast_node_ids[(cd.args_off + ai) as i64], base); ai += 1; }
            bce_ref_indexed(bce_call_defaultinit(nid), base);
        }
    } else if k == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        var i: u32 = 0;
        while i < vd.inits_len { bce_ref_indexed(g_ast_node_ids[(vd.inits_off + i) as i64], base); i += 1; }
    } else if k == NK_RETURN {
        var i: u32 = 0;
        while i < n.b { bce_ref_indexed(g_ast_node_ids[(n.a + i) as i64], base); i += 1; }
    } else if k == NK_UNARY || k == NK_DOT || k == NK_ASCAST || k == NK_INCDEC || k == NK_BREAK {
        bce_ref_indexed(n.a, base);
    } else if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG1) != 0 { bce_ref_indexed(n.c, base); }
        else if (n.flags & NF_FLAG0) != 0 { bce_ref_indexed(n.a, base); bce_ref_indexed(n.b, base); }
        else {
            var i: u32 = 0;
            while i < n.b { bce_ref_indexed(g_ast_node_ids[(n.a + i) as i64], base); i += 1; }
        }
    } else if k == NK_STRUCTLIT {
        let sl = g_ast_slits[n.b as i64];
        var i: u32 = 0;
        while i < sl.inits_len { bce_ref_indexed(g_ast_inits[(sl.inits_off + i) as i64].val, base); i += 1; }
        bce_ref_indexed(sl.spread, base);
    }
}

recursive fn bce_bound_refs(nid: u32, bbase: i64) {
    if nid == NO_ID { return; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        if bce_vardecl_def_count(nid) == 1 && vd.inits_len == 1 {
            let d = bce_vardecl_def_at(nid, 0);
            var init = g_ast_node_ids[vd.inits_off as i64];
            if init != NO_ID && g_ast_nodes[init as i64].kind == NK_UNARY && g_ast_nodes[init as i64].op == TK_BITAND {
                init = g_ast_nodes[init as i64].a;
            }
            if d != NO_ID && init != NO_ID && g_ast_nodes[init as i64].kind == NK_IDENT {
                let rhs_v = g_tc_nsym[init as i64];
                let dvd = g_tc_vars[d as i64];
                if rhs_v != NO_ID && rhs_v != d && (dvd.flags & VF_ISVAR) == 0 &&
                   dvd.type_id != NO_ID && g_ast_types[dvd.type_id as i64].kind == TY_REF &&
                   (g_ast_types[dvd.type_id as i64].flags & TYF_OPTIONAL) == 0 {
                    let a = g_ast_types[dvd.type_id as i64].sub;
                    var b = g_tc_vars[rhs_v as i64].type_id;
                    if b != NO_ID && g_ast_types[b as i64].kind == TY_REF { b = g_ast_types[b as i64].sub; }
                    if a != NO_ID && b != NO_ID && g_ast_types[a as i64].kind == TY_STRUCT &&
                       g_ast_types[b as i64].kind == TY_STRUCT &&
                       g_ast_types[a as i64].sub == g_ast_types[b as i64].sub &&
                       g_tc_ty_inst[a as i64] == g_tc_ty_inst[b as i64] {
                        var found = false;
                        var j = bbase;
                        while j < g_bce_lv_bfrom.len {
                            if g_bce_lv_bfrom[j] == d { g_bce_lv_bto[j] = rhs_v; found = true; break; }
                            j += 1;
                        }
                        if !found {
                            g_bce_lv_bfrom.push(d);
                            g_bce_lv_bto.push(rhs_v);
                        }
                    }
                }
            }
        }
        var i: u32 = 0;
        while i < vd.inits_len { bce_bound_refs(g_ast_node_ids[(vd.inits_off + i) as i64], bbase); i += 1; }
        return;
    }
    if k == NK_BLOCK {
        var i: u32 = 0;
        while i < n.b { bce_bound_refs(g_ast_node_ids[(n.a + i) as i64], bbase); i += 1; }
        bce_bound_refs(n.c, bbase);
    } else if k == NK_IFEXPR || k == NK_SLICEEXPR {
        bce_bound_refs(n.a, bbase);
        bce_bound_refs(n.b, bbase);
        bce_bound_refs(n.c, bbase);
    } else if k == NK_WHILE || k == NK_BINARY || k == NK_ASSIGN || k == NK_INDEX || k == NK_RANGEEXPR {
        bce_bound_refs(n.a, bbase);
        bce_bound_refs(n.b, bbase);
    } else if k == NK_INLINEBLOCK {
        bce_bound_refs(n.c, bbase);
    } else if k == NK_LOOPEXPR || k == NK_EARLYBLOCK || k == NK_DEFER {
        bce_bound_refs(n.a, bbase);
    } else if k == NK_FORLOOP {
        let fd = g_ast_fors[n.b as i64];
        bce_bound_refs(fd.iter, bbase);
        bce_bound_refs(fd.body, bbase);
    } else if k == NK_MATCHEXPR {
        bce_bound_refs(n.a, bbase);
        var i: u32 = 0;
        while i < n.c { bce_bound_refs(g_ast_arms[(n.b + i) as i64].body, bbase); i += 1; }
    } else if k == NK_CALL {
        if bce_has_cinfo(nid) {
            let ci = g_tc_calls[g_tc_naux[nid as i64] as i64];
            if ci.val_args_len > 0 {
                if n.a != NO_ID && g_ast_nodes[n.a as i64].kind != NK_DOT { bce_bound_refs(n.a, bbase); }
                var ai: u32 = 0;
                while ai < ci.val_args_len { bce_bound_refs(g_tc_call_args[(ci.val_args_off + ai) as i64], bbase); ai += 1; }
            } else {
                bce_bound_refs(n.a, bbase);
                let cd = g_ast_calls[n.b as i64];
                var ai: u32 = 0;
                while ai < cd.args_len { bce_bound_refs(g_ast_node_ids[(cd.args_off + ai) as i64], bbase); ai += 1; }
            }
            bce_bound_refs(ci.fv_body, bbase);
        } else {
            bce_bound_refs(n.a, bbase);
            let cd = g_ast_calls[n.b as i64];
            var ai: u32 = 0;
            while ai < cd.args_len { bce_bound_refs(g_ast_node_ids[(cd.args_off + ai) as i64], bbase); ai += 1; }
            bce_bound_refs(bce_call_defaultinit(nid), bbase);
        }
    } else if k == NK_RETURN {
        var i: u32 = 0;
        while i < n.b { bce_bound_refs(g_ast_node_ids[(n.a + i) as i64], bbase); i += 1; }
    } else if k == NK_UNARY || k == NK_DOT || k == NK_ASCAST || k == NK_INCDEC || k == NK_BREAK {
        bce_bound_refs(n.a, bbase);
    } else if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG1) != 0 { bce_bound_refs(n.c, bbase); }
        else if (n.flags & NF_FLAG0) != 0 { bce_bound_refs(n.a, bbase); bce_bound_refs(n.b, bbase); }
        else {
            var i: u32 = 0;
            while i < n.b { bce_bound_refs(g_ast_node_ids[(n.a + i) as i64], bbase); i += 1; }
        }
    } else if k == NK_STRUCTLIT {
        let sl = g_ast_slits[n.b as i64];
        var i: u32 = 0;
        while i < sl.inits_len { bce_bound_refs(g_ast_inits[(sl.inits_off + i) as i64].val, bbase); i += 1; }
        bce_bound_refs(sl.spread, bbase);
    }
}

recursive fn bce_field_indexed(nid: u32, bbase: i64, fbase: i64) {
    if nid == NO_ID { return; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_INDEX && n.a != NO_ID && bce_dot_is_field(n.a) {
        let ft = bce_field_type_of(n.a);
        if ft != NO_ID && g_ast_types[ft as i64].kind == TY_ARRAY &&
           (g_ast_types[ft as i64].akind == AK_GROW || g_ast_types[ft as i64].akind == AK_GROWSHRINK) {
            let pbase = g_bce_tmp_path2.len;
            var cur = n.a;
            var ok = true;
            while cur != NO_ID && g_ast_nodes[cur as i64].kind == NK_DOT {
                let dn = g_ast_nodes[cur as i64];
                let ot = bce_node_ty(dn.a);
                if !bce_dot_is_field(cur) || bce_reads_stored_ref(cur) || ot == NO_ID { ok = false; break; }
                g_bce_tmp_path2.push(g_tc_naux[cur as i64] as i32);
                cur = dn.a;
                let otk = g_ast_types[ot as i64].kind;
                if otk == TY_REF {
                    if cur == NO_ID || g_ast_nodes[cur as i64].kind != NK_IDENT { ok = false; }
                    break;
                } else if otk != TY_STRUCT {
                    ok = false;
                    break;
                }
            }
            if ok && cur != NO_ID && g_ast_nodes[cur as i64].kind == NK_IDENT {
                var root = g_tc_nsym[cur as i64];
                if root != NO_ID {
                    var steps: i32 = 0;
                    while steps < 16 {
                        var moved = false;
                        var j = bbase;
                        while j < g_bce_lv_bfrom.len {
                            if g_bce_lv_bfrom[j] == root { root = g_bce_lv_bto[j]; moved = true; break; }
                            j += 1;
                        }
                        if !moved { break; }
                        steps += 1;
                    }
                    // Reverse path
                    var lo = pbase;
                    var hi = g_bce_tmp_path2.len - 1;
                    while lo < hi {
                        let tmp = g_bce_tmp_path2[lo];
                        g_bce_tmp_path2[lo] = g_bce_tmp_path2[hi];
                        g_bce_tmp_path2[hi] = tmp;
                        lo += 1;
                        hi -= 1;
                    }
                    let plen = (g_bce_tmp_path2.len - pbase) as u32;
                    var dup = false;
                    var fi = fbase;
                    while fi < g_bce_lv_flds.len {
                        let ex = g_bce_lv_flds[fi];
                        if ex.rootv == root && ex.path_len == plen {
                            var same = true;
                            var pi: u32 = 0;
                            while pi < plen {
                                if g_bce_lv_fpaths[(ex.path_off + pi) as i64] != g_bce_tmp_path2[pbase + pi] {
                                    same = false;
                                    break;
                                }
                                pi += 1;
                            }
                            if same { dup = true; break; }
                        }
                        fi += 1;
                    }
                    if !dup {
                        let poff = g_bce_lv_fpaths.len as u32;
                        var pi: u32 = 0;
                        while pi < plen { g_bce_lv_fpaths.push(g_bce_tmp_path2[pbase + pi]); pi += 1; }
                        g_bce_lv_flds.push(BceHoistField { rootv: root, path_off: poff, path_len: plen });
                    }
                }
            }
            g_bce_tmp_path2.pop_n(g_bce_tmp_path2.len - pbase);
        }
    }
    if k == NK_BLOCK {
        var i: u32 = 0;
        while i < n.b { bce_field_indexed(g_ast_node_ids[(n.a + i) as i64], bbase, fbase); i += 1; }
        bce_field_indexed(n.c, bbase, fbase);
    } else if k == NK_IFEXPR || k == NK_SLICEEXPR {
        bce_field_indexed(n.a, bbase, fbase);
        bce_field_indexed(n.b, bbase, fbase);
        bce_field_indexed(n.c, bbase, fbase);
    } else if k == NK_WHILE || k == NK_BINARY || k == NK_ASSIGN || k == NK_INDEX || k == NK_RANGEEXPR {
        bce_field_indexed(n.a, bbase, fbase);
        bce_field_indexed(n.b, bbase, fbase);
    } else if k == NK_INLINEBLOCK {
        bce_field_indexed(n.c, bbase, fbase);
    } else if k == NK_LOOPEXPR || k == NK_EARLYBLOCK || k == NK_DEFER {
        bce_field_indexed(n.a, bbase, fbase);
    } else if k == NK_FORLOOP {
        let fd = g_ast_fors[n.b as i64];
        bce_field_indexed(fd.iter, bbase, fbase);
        bce_field_indexed(fd.body, bbase, fbase);
    } else if k == NK_MATCHEXPR {
        bce_field_indexed(n.a, bbase, fbase);
        var i: u32 = 0;
        while i < n.c { bce_field_indexed(g_ast_arms[(n.b + i) as i64].body, bbase, fbase); i += 1; }
    } else if k == NK_CALL {
        if bce_has_cinfo(nid) {
            let ci = g_tc_calls[g_tc_naux[nid as i64] as i64];
            if ci.val_args_len > 0 {
                if n.a != NO_ID && g_ast_nodes[n.a as i64].kind != NK_DOT { bce_field_indexed(n.a, bbase, fbase); }
                var ai: u32 = 0;
                while ai < ci.val_args_len { bce_field_indexed(g_tc_call_args[(ci.val_args_off + ai) as i64], bbase, fbase); ai += 1; }
            } else {
                bce_field_indexed(n.a, bbase, fbase);
                let cd = g_ast_calls[n.b as i64];
                var ai: u32 = 0;
                while ai < cd.args_len { bce_field_indexed(g_ast_node_ids[(cd.args_off + ai) as i64], bbase, fbase); ai += 1; }
            }
            bce_field_indexed(ci.fv_body, bbase, fbase);
        } else {
            bce_field_indexed(n.a, bbase, fbase);
            let cd = g_ast_calls[n.b as i64];
            var ai: u32 = 0;
            while ai < cd.args_len { bce_field_indexed(g_ast_node_ids[(cd.args_off + ai) as i64], bbase, fbase); ai += 1; }
            bce_field_indexed(bce_call_defaultinit(nid), bbase, fbase);
        }
    } else if k == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        var i: u32 = 0;
        while i < vd.inits_len { bce_field_indexed(g_ast_node_ids[(vd.inits_off + i) as i64], bbase, fbase); i += 1; }
    } else if k == NK_RETURN {
        var i: u32 = 0;
        while i < n.b { bce_field_indexed(g_ast_node_ids[(n.a + i) as i64], bbase, fbase); i += 1; }
    } else if k == NK_UNARY || k == NK_DOT || k == NK_ASCAST || k == NK_INCDEC || k == NK_BREAK {
        bce_field_indexed(n.a, bbase, fbase);
    } else if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG1) != 0 { bce_field_indexed(n.c, bbase, fbase); }
        else if (n.flags & NF_FLAG0) != 0 { bce_field_indexed(n.a, bbase, fbase); bce_field_indexed(n.b, bbase, fbase); }
        else {
            var i: u32 = 0;
            while i < n.b { bce_field_indexed(g_ast_node_ids[(n.a + i) as i64], bbase, fbase); i += 1; }
        }
    } else if k == NK_STRUCTLIT {
        let sl = g_ast_slits[n.b as i64];
        var i: u32 = 0;
        while i < sl.inits_len { bce_field_indexed(g_ast_inits[(sl.inits_off + i) as i64].val, bbase, fbase); i += 1; }
        bce_field_indexed(sl.spread, bbase, fbase);
    }
}

// ============================================================================
// Core Flow-Sensitive Walk (`bce_walk`, `src/bce.h:4004-5144`)
// ============================================================================

recursive fn bce_has_kill_effects(nid: u32) -> bool {
    if nid == NO_ID { return false; }
    g_bce_fresh_next += 1;
    if g_bce_fresh_next == 0 {
        var i: i64 = 0;
        while i < g_bce_fresh_mark.len { g_bce_fresh_mark[i] = 0; i += 1; }
        g_bce_fresh_next = 1;
    }
    let my_ep = g_bce_fresh_next;
    bce_declared_in(nid, my_ep);
    let ks = bce_ks_enter(false, false, false, false);
    let saved_act = g_bce_fresh_active;
    let saved_ep = g_bce_fresh_cur_ep;
    g_bce_fresh_active = true;
    g_bce_fresh_cur_ep = my_ep;
    let _ = bce_walk(nid);
    let bump = g_bce_anybump;
    g_bce_fresh_active = saved_act;
    g_bce_fresh_cur_ep = saved_ep;
    bce_ks_exit(ks);
    return bump;
}

recursive fn bce_strip_kills(nid: u32) {
    let saved = g_bce_mode;
    g_bce_mode = BM_KILLS;
    let _ = bce_walk(nid);
    g_bce_mode = saved;
}

recursive fn bce_probe_right(bin_nid: u32) {
    let bn = g_ast_nodes[bin_nid as i64];
    var has_idx = false;
    if !bce_probe_shape(bn.b, has_idx) || !has_idx { return; }
    let saved_flow = bce_flow_push();
    let undo_base = g_bce_probe_undo.len;
    let saved_sl = g_bce_slicelen;
    g_bce_probing = true;
    g_bce_probefail = false;
    let _ = bce_walk(bn.b);
    let fail = g_bce_probefail;
    g_bce_probing = false;
    bce_flow_restore_pop(saved_flow);
    while g_bce_probe_undo.len > undo_base {
        let u = g_bce_probe_undo[g_bce_probe_undo.len - 1];
        g_bce_probe_undo.pop();
        let s = u.slot as i64;
        g_bce_der_nid[s] = u.nid;
        g_bce_der_ep[s] = u.ep;
        g_bce_der_gen[s] = u.gen;
        g_bce_der_term[s] = u.term;
    }
    g_bce_slicelen = saved_sl;
    g_bce_specidx[bin_nid as i64] = if fail || g_bce_specidx[bin_nid as i64] < 0 { -1 } else { 1 };
}

recursive fn bce_loop_view_refs(loop_nid: u32, body: u32, cond: u32) {
    if g_bce_mode != BM_JUDGE { return; }
    let vbase = g_bce_lv_vars.len;
    let bbase = g_bce_lv_bfrom.len;
    let fbase = g_bce_lv_flds.len;
    let fpbase = g_bce_lv_fpaths.len;
    let nvbase = g_bce_lv_nv.len;
    let nfbase = g_bce_lv_nfidx.len;

    bce_ref_indexed(body, vbase);
    bce_ref_indexed(cond, vbase);
    bce_bound_refs(body, bbase);
    bce_bound_refs(cond, bbase);
    bce_field_indexed(body, bbase, fbase);
    bce_field_indexed(cond, bbase, fbase);

    var i = vbase;
    while i < g_bce_lv_vars.len {
        let v = g_bce_lv_vars[i];
        let pid = bce_place_of_var(v);
        if pid >= 0 {
            g_bce_lv_nv.push(v);
            g_bce_lv_npid.push(pid);
        }
        i += 1;
    }
    i = fbase;
    while i < g_bce_lv_flds.len {
        let fp = g_bce_lv_flds[i];
        let rt = g_tc_vars[fp.rootv as i64].type_id;
        if rt != NO_ID {
            let pbase = g_bce_tmp_path2.len;
            if g_ast_types[rt as i64].kind == TY_REF { g_bce_tmp_path2.push(-1); }
            var k: u32 = 0;
            while k < fp.path_len { g_bce_tmp_path2.push(g_bce_lv_fpaths[(fp.path_off + k) as i64]); k += 1; }
            var st = if g_ast_types[rt as i64].kind == TY_REF { g_ast_types[rt as i64].sub } else { rt };
            var ft = NO_ID;
            k = 0;
            while k < fp.path_len {
                if st == NO_ID || g_ast_types[st as i64].kind != TY_STRUCT { ft = NO_ID; break; }
                let fidx = g_bce_lv_fpaths[(fp.path_off + k) as i64] as u32;
                let si = if st < g_tc_ty_inst.len { g_tc_ty_inst[st as i64] } else { NO_ID };
                if si != NO_ID && si < g_tc_sinsts.len {
                    ft = g_tc_type_ids[(g_tc_sinsts[si as i64].ftypes_off + fidx) as i64];
                } else {
                    ft = g_ast_fields[(g_ast_structs[g_ast_types[st as i64].sub as i64].fields_off + fidx) as i64].type_id;
                }
                st = ft;
                k += 1;
            }
            let pid = if ft != NO_ID { bce_place_for(fp.rootv, g_bce_tmp_path2[pbase..g_bce_tmp_path2.len], ft, false) } else { -1 };
            g_bce_tmp_path2.pop_n(g_bce_tmp_path2.len - pbase);
            if pid >= 0 {
                g_bce_lv_nfidx.push(i);
                g_bce_lv_nfpid.push(pid);
            }
        }
        i += 1;
    }

    if g_bce_lv_nv.len > nvbase || g_bce_lv_nfidx.len > nfbase {
        g_bce_lv_kill_tag += 1;
        if g_bce_lv_kill_tag == 0 {
            var z: i64 = 0;
            while z < g_bce_lv_kill_ep.len { g_bce_lv_kill_ep[z] = 0; z += 1; }
            g_bce_lv_kill_tag = 1;
        }
        let my_tag = g_bce_lv_kill_tag;
        let ks1 = bce_ks_enter(true, false, false, false);
        let _ = bce_walk(body);
        while g_bce_lv_kill_ep.len < g_bce_places.len { g_bce_lv_kill_ep.push(0); }
        var ki = ks1.k_base;
        while ki < g_bce_ks_k_list.len {
            g_bce_lv_kill_ep[g_bce_ks_k_list[ki] as i64] = my_tag;
            ki += 1;
        }
        bce_ks_exit(ks1);

        let ks2 = bce_ks_enter(true, false, false, false);
        let _ = bce_walk(cond);
        while g_bce_lv_kill_ep.len < g_bce_places.len { g_bce_lv_kill_ep.push(0); }
        ki = ks2.k_base;
        while ki < g_bce_ks_k_list.len {
            g_bce_lv_kill_ep[g_bce_ks_k_list[ki] as i64] = my_tag;
            ki += 1;
        }
        bce_ks_exit(ks2);

        let roff = g_bce_hoist_refs.len as u32;
        var ni = nvbase;
        while ni < g_bce_lv_nv.len {
            let pid = g_bce_lv_npid[ni];
            if pid >= g_bce_lv_kill_ep.len || g_bce_lv_kill_ep[pid as i64] != my_tag {
                g_bce_hoist_refs.push(g_bce_lv_nv[ni]);
            }
            ni += 1;
        }
        let rlen = (g_bce_hoist_refs.len as u32) - roff;

        let foff = g_bce_hoist_fields.len as u32;
        var nfi = nfbase;
        while nfi < g_bce_lv_nfidx.len {
            let pid = g_bce_lv_nfpid[nfi];
            if pid >= g_bce_lv_kill_ep.len || g_bce_lv_kill_ep[pid as i64] != my_tag {
                let fp = g_bce_lv_flds[g_bce_lv_nfidx[nfi]];
                let out_poff = g_bce_hoist_fpaths.len as u32;
                var pk: u32 = 0;
                while pk < fp.path_len {
                    g_bce_hoist_fpaths.push(g_bce_lv_fpaths[(fp.path_off + pk) as i64]);
                    pk += 1;
                }
                g_bce_hoist_fields.push(BceHoistField {
                    rootv:    fp.rootv,
                    path_off: out_poff,
                    path_len: fp.path_len,
                });
            }
            nfi += 1;
        }
        let flen = (g_bce_hoist_fields.len as u32) - foff;
        if rlen > 0 || flen > 0 {
            g_bce_loop_hoists.push(BceLoopHoist {
                loop_nid: loop_nid,
                href_off: roff,
                href_len: rlen,
                hfld_off: foff,
                hfld_len: flen,
            });
        }
    }

    if g_bce_lv_vars.len > vbase { g_bce_lv_vars.pop_n(g_bce_lv_vars.len - vbase); }
    if g_bce_lv_bfrom.len > bbase {
        g_bce_lv_bfrom.pop_n(g_bce_lv_bfrom.len - bbase);
        g_bce_lv_bto.pop_n(g_bce_lv_bto.len - bbase);
    }
    if g_bce_lv_flds.len > fbase { g_bce_lv_flds.pop_n(g_bce_lv_flds.len - fbase); }
    if g_bce_lv_fpaths.len > fpbase { g_bce_lv_fpaths.pop_n(g_bce_lv_fpaths.len - fpbase); }
    if g_bce_lv_nv.len > nvbase {
        g_bce_lv_nv.pop_n(g_bce_lv_nv.len - nvbase);
        g_bce_lv_npid.pop_n(g_bce_lv_npid.len - nvbase);
    }
    if g_bce_lv_nfidx.len > nfbase {
        g_bce_lv_nfidx.pop_n(g_bce_lv_nfidx.len - nfbase);
        g_bce_lv_nfpid.pop_n(g_bce_lv_nfpid.len - nfbase);
    }
}

recursive fn bce_walk_lval_parts(nid: u32) {
    if nid == NO_ID { return; }
    let n = g_ast_nodes[nid as i64];
    if n.kind == NK_IDENT { return; }
    if n.kind == NK_DOT {
        if n.a != NO_ID { let _ = bce_walk(n.a); }
        return;
    }
    if n.kind == NK_INDEX { let _ = bce_walk(nid); return; }
    let _ = bce_walk(nid);
}

recursive fn bce_walk_call_arg(a: u32, site: bool) {
    let _ = bce_walk(a);
    if !site { return; }
    let t = bce_node_ty(a);
    let isint = bce_machine_int(t);
    let it = if isint { bce_term_of(a) } else { BceTerm {} };
    if isint && bce_no_wrap(it, g_ast_types[t as i64].storage) {
        g_bce_call_ints.push(it);
    } else {
        g_bce_call_ints.push(BceTerm {});
    }
    if a != NO_ID && g_ast_nodes[a as i64].kind == NK_SLICEEXPR {
        g_bce_call_slens.push(g_bce_slicelen);
    } else {
        g_bce_call_slens.push(BceTerm {});
    }
}

recursive fn bce_walk_call(nid: u32) -> bool {
    let n = g_ast_nodes[nid as i64];
    let cd = g_ast_calls[n.b as i64];
    let bi = bce_call_builtin(nid);
    let has_ci = bce_has_cinfo(nid);
    let ci = if has_ci { g_tc_calls[g_tc_naux[nid as i64] as i64] } else { TcCallInfo {} };
    let has_dot = n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_DOT;
    let use_val_args = has_ci && ci.val_args_len > 0;

    if has_dot && (g_ast_nodes[n.a as i64].flags & NF_FLAG0) != 0 {
        let dobj = if use_val_args { g_tc_call_args[ci.val_args_off as i64] } else { g_ast_nodes[n.a as i64].a };
        let _ = bce_walk(dobj);
        let after = bce_flow_push();
        if use_val_args {
            var i: u32 = 1;
            while i < ci.val_args_len { let _ = bce_walk(g_tc_call_args[(ci.val_args_off + i) as i64]); i += 1; }
        } else {
            var i: u32 = 0;
            while i < cd.args_len { let _ = bce_walk(g_ast_node_ids[(cd.args_off + i) as i64]); i += 1; }
        }
        bce_call_kills(nid);
        bce_meet_with_cur(after, false, BcePhi {});
        bce_flow_pop(after);
        return true;
    }

    let sp = g_tc_nsym[nid as i64];
    let site = g_bce_mode == BM_JUDGE && bi == B_NONE && ci.fv_body == NO_ID && (sp != NO_ID || ci.dispatch_len > 0);
    let ints_base = g_bce_call_ints.len;
    let slens_base = g_bce_call_slens.len;
    let agen_base = g_bce_call_agen.len;
    let gen0 = g_bce_nextgen;
    let has_fmts = has_ci && ci.fmtspecs_len > 0;

    var recv: u32 = NO_ID;
    if has_dot {
        recv = if use_val_args { g_tc_call_args[ci.val_args_off as i64] } else { g_ast_nodes[n.a as i64].a };
        bce_walk_call_arg(recv, site);
        if has_fmts && bi != B_FORMAT { bce_kill_rendering(); }
    } else if n.a != NO_ID && g_ast_nodes[n.a as i64].kind != NK_IDENT {
        let _ = bce_walk(n.a);
    }

    let pinrecv = g_bce_mode != BM_KILLS &&
                  (bi == B_PUSH || bi == B_APPEND || bi == B_RESIZE || bi == B_POP_N);
    var recvpid: i32 = -1;
    var recvgen: i32 = 0;
    if pinrecv && recv != NO_ID {
        recvpid = bce_place_of(recv);
        if recvpid >= 0 { recvgen = bce_len_base(recvpid).gen; }
    }

    var arg_idx_0 = NO_ID;
    var arg_idx_1 = NO_ID;
    var nargs_walked: i64 = 0;
    if use_val_args {
        var i: u32 = if has_dot { 1 } else { 0 };
        while i < ci.val_args_len {
            let a = g_tc_call_args[(ci.val_args_off + i) as i64];
            if nargs_walked == 0 { arg_idx_0 = a; }
            else if nargs_walked == 1 { arg_idx_1 = a; }
            bce_walk_call_arg(a, site);
            if has_fmts { bce_kill_rendering(); }
            g_bce_call_agen.push(g_bce_nextgen);
            nargs_walked += 1;
            if pinrecv && recv == NO_ID && nargs_walked == 1 {
                recvpid = bce_place_of(a);
                if recvpid >= 0 { recvgen = bce_len_base(recvpid).gen; }
            }
            i += 1;
        }
    } else {
        var i: u32 = 0;
        while i < cd.args_len {
            let a = g_ast_node_ids[(cd.args_off + i) as i64];
            if nargs_walked == 0 { arg_idx_0 = a; }
            else if nargs_walked == 1 { arg_idx_1 = a; }
            bce_walk_call_arg(a, site);
            if has_fmts { bce_kill_rendering(); }
            g_bce_call_agen.push(g_bce_nextgen);
            nargs_walked += 1;
            if pinrecv && recv == NO_ID && nargs_walked == 1 {
                recvpid = bce_place_of(a);
                if recvpid >= 0 { recvgen = bce_len_base(recvpid).gen; }
            }
            i += 1;
        }
    }

    let recvmoved = recvpid >= 0 && bce_len_base(recvpid).gen != recvgen;
    let moved = site && g_bce_nextgen != gen0;
    if moved {
        var k = ints_base;
        while k < g_bce_call_ints.len { g_bce_call_ints[k] = BceTerm {}; k += 1; }
        k = slens_base;
        while k < g_bce_call_slens.len { g_bce_call_slens[k] = BceTerm {}; k += 1; }
    }

    var fell = true;
    if bi != B_NONE {
        let def_init = bce_call_defaultinit(nid);
        if def_init != NO_ID {
            let rty = bce_node_ty(nid);
            if bi != B_DEFAULT || (rty != NO_ID && g_ast_types[rty as i64].kind == TY_ARRAY) {
                if g_bce_mode != BM_KILLS {
                    let saved = bce_flow_push();
                    bce_flow_clear();
                    g_bce_loopdepth += 1;
                    let _ = bce_walk(def_init);
                    g_bce_loopdepth -= 1;
                    bce_flow_restore_pop(saved);
                }
                bce_strip_kills(def_init);
            } else {
                let _ = bce_walk(def_init);
            }
        }
        let rn = if recv != NO_ID { recv } else { arg_idx_0 };
        let arg0 = if recv != NO_ID { arg_idx_0 } else { arg_idx_1 };
        if bi == B_MOVE_FROM {
            if bce_has_kill_effects(arg0) { bce_storage_write_kill(UK_OPAQUE, NO_ID, NO_ID, NO_ID); }
            else { bce_kill_arg_storage(rn); }
        } else if bi == B_PUSH {
            if recvmoved { let _ = bce_grow_shrink_kill(rn, 0, BCE_MIN_I64, false); }
            else { let _ = bce_grow_shrink_kill(rn, 1, 1, false); }
        } else if bi == B_APPEND {
            let st = if arg0 != NO_ID { bce_len_term_of(arg0) } else { BceTerm {} };
            if recvmoved { let _ = bce_grow_shrink_kill(rn, 0, BCE_MIN_I64, false); }
            else {
                let ex = if st.ok && st.b.kind == BK_ZERO { st.off } else { BCE_MIN_I64 };
                let _ = bce_grow_shrink_kill(rn, 1, ex, false);
            }
        } else if bi == B_ALLOC_INDEX || bi == B_ALLOC_REF || bi == B_ALLOC_SLICE || bi == B_REALLOC_SLICE {
            let _ = bce_grow_shrink_kill(rn, 1, BCE_MIN_I64, true);
        } else if bi == B_FORMAT {
            let _ = bce_grow_shrink_kill(rn, 1, BCE_MIN_I64, false);
        } else if bi == B_TO_BYTES || bi == B_THREAD_WAIT {
            if arg0 != NO_ID { let _ = bce_grow_shrink_kill(arg0, 1, BCE_MIN_I64, false); }
        } else if bi == B_POP {
            let lt = if g_bce_mode == BM_KILLS || rn == NO_ID { BceTerm {} } else { bce_len_term_of(rn) };
            if g_bce_mode == BM_JUDGE && lt.ok && bce_query(bce_zero(), lt.b, bce_sat_sub(lt.off, 1)) {
                g_bce_nobc[nid as i64] = 1;
            }
            let _ = bce_grow_shrink_kill(rn, -1, -1, false);
            if lt.ok && lt.b.kind != BK_ZERO { bce_add_fact_b(bce_zero(), lt.b, lt.off - 1); }
        } else if bi == B_POP_N {
            let fresh = g_bce_mode != BM_KILLS && rn != NO_ID && !recvmoved;
            let lt = if fresh { bce_len_term_of(rn) } else { BceTerm {} };
            let nt = if fresh { bce_term_of(arg0) } else { BceTerm {} };
            let kv = if nt.ok && nt.b.kind == BK_ZERO && nt.off >= 0 { nt.off } else { -1 };
            let _ = bce_grow_shrink_kill(rn, -1, if kv >= 0 { -kv } else { BCE_MIN_I64 }, false);
            bce_checked_facts(nt, lt, 0);
        } else if bi == B_CLEAR {
            let pid = bce_grow_shrink_kill(rn, -1, BCE_MIN_I64, false);
            if pid >= 0 { bce_exact_len_is(pid, BceTerm { ok: true, b: bce_zero(), off: 0 }); }
        } else if bi == B_RESIZE {
            let ai: i64 = if recv != NO_ID { 0 } else { 1 };
            let countmoved = ai < nargs_walked && g_bce_call_agen[agen_base + ai] != g_bce_nextgen;
            let nt = if g_bce_mode == BM_KILLS || countmoved || recvmoved { BceTerm {} } else { bce_term_of(arg0) };
            let pid = bce_grow_shrink_kill(rn, 0, BCE_MIN_I64, false);
            if pid >= 0 { bce_exact_len_is(pid, nt); }
        } else if bi == B_ASSERT {
            let cond = bce_call_first_arg(nid);
            if g_bce_mode != BM_KILLS && !bce_has_kill_effects(cond) { bce_cond_facts(cond, true); }
            if cond != NO_ID && g_ast_nodes[cond as i64].kind == NK_BOOLLIT &&
               (g_ast_nodes[cond as i64].flags & NF_FLAG0) == 0 {
                fell = false;
            }
        } else if bi == B_ABORT || bi == B_EXIT {
            fell = false;
        }
    } else if ci.fv_body != NO_ID {
        if g_bce_mode != BM_KILLS {
            let saved = bce_flow_push();
            bce_flow_clear();
            g_bce_loopdepth += 1;
            var pi: u32 = 0;
            while pi < ci.fv_params_len {
                bce_bump_var(g_tc_var_ids[(ci.fv_params_off + pi) as i64], false);
                pi += 1;
            }
            let _ = bce_walk(ci.fv_body);
            g_bce_loopdepth -= 1;
            bce_flow_restore_pop(saved);
        }
        var pi: u32 = 0;
        while pi < ci.fv_params_len {
            bce_bump_var(g_tc_var_ids[(ci.fv_params_off + pi) as i64], false);
            pi += 1;
        }
        bce_strip_kills(ci.fv_body);
        if (ci.flags & CF_TASK_SCOPE) != 0 { bce_kill_by_call(); }
    } else {
        if site {
            let an_base = g_bce_call_an.len;
            bce_call_push_argnodes(nid, g_bce_call_an);
            bce_record_site(nid, g_bce_call_an[an_base..g_bce_call_an.len],
                            g_bce_call_ints[ints_base..g_bce_call_ints.len],
                            g_bce_call_slens[slens_base..g_bce_call_slens.len], moved);
            g_bce_call_an.pop_n(g_bce_call_an.len - an_base);
        }
        bce_call_kills(nid);
    }

    if g_bce_call_ints.len > ints_base { g_bce_call_ints.pop_n(g_bce_call_ints.len - ints_base); }
    if g_bce_call_slens.len > slens_base { g_bce_call_slens.pop_n(g_bce_call_slens.len - slens_base); }
    if g_bce_call_agen.len > agen_base { g_bce_call_agen.pop_n(g_bce_call_agen.len - agen_base); }
    return fell;
}

recursive fn bce_walk_for(nid: u32) -> bool {
    let n = g_ast_nodes[nid as i64];
    let fd = g_ast_fors[n.b as i64];
    let ik = g_tc_naux[nid as i64] as u8;
    let vdef = g_tc_nsym[nid as i64];
    let idxdef = if n.b < g_tc_for_idx.len { g_tc_for_idx[n.b as i64] } else { NO_ID };
    if g_bce_mode == BM_KILLS {
        let _ = bce_walk(fd.iter);
        g_bce_loopdepth += 1;
        if vdef != NO_ID { bce_bump_var(vdef, false); }
        if idxdef != NO_ID { bce_bump_var(idxdef, false); }
        let _ = bce_walk(fd.body);
        g_bce_loopdepth -= 1;
        return true;
    }

    var lot = BceTerm {};
    var hit = BceTerm {};
    if ik == IK_RANGE {
        if fd.iter != NO_ID && g_ast_nodes[fd.iter as i64].kind == NK_RANGEEXPR {
            let rn = g_ast_nodes[fd.iter as i64];
            let _ = bce_walk(rn.a);
            lot = bce_term_of(rn.a);
            if !bce_cmp_admissible(lot) { lot = BceTerm {}; }
            let gen = g_bce_nextgen;
            let _ = bce_walk(rn.b);
            hit = bce_term_of(rn.b);
            if !bce_cmp_admissible(hit) { hit = BceTerm {}; }
            if g_bce_nextgen != gen && lot.b.kind != BK_ZERO { lot = BceTerm {}; }
        }
    } else {
        let _ = bce_walk(fd.iter);
        if ik == IK_COUNT {
            lot = BceTerm { ok: true, b: bce_zero(), off: 0 };
            hit = bce_term_of(fd.iter);
            if !bce_cmp_admissible(hit) { hit = BceTerm {}; }
        }
    }

    let pp_base = g_bce_for_ppid.len;
    if (ik == IK_COUNT || ik == IK_RANGE) && fd.body != NO_ID && g_ast_nodes[fd.body as i64].kind == NK_BLOCK {
        let bn = g_ast_nodes[fd.body as i64];
        if bn.c == NO_ID && !bce_has_jumps(fd.body, true, true) {
            let ps_base = g_bce_for_pushed.len;
            let cnt_base = g_bce_for_cnt_p.len;
            var si: u32 = 0;
            while si < bn.b {
                let st = g_ast_node_ids[(bn.a + si) as i64];
                var pid: i32 = -1;
                if g_ast_nodes[st as i64].kind == NK_CALL && bce_call_builtin(st) == B_PUSH {
                    let ab = g_bce_call_an.len;
                    bce_call_push_argnodes(st, g_bce_call_an);
                    if g_bce_call_an.len - ab == 2 {
                        pid = bce_place_of(g_bce_call_an[ab]);
                        if pid >= 0 && bce_has_kill_effects(g_bce_call_an[ab + 1]) { pid = -1; }
                    }
                    g_bce_call_an.pop_n(g_bce_call_an.len - ab);
                }
                g_bce_for_pushed.push(pid);
                si += 1;
            }
            g_bce_for_ob_tag += 1;
            if g_bce_for_ob_tag == 0 {
                var z: i64 = 0;
                while z < g_bce_for_ob_ep.len { g_bce_for_ob_ep[z] = 0; z += 1; }
                g_bce_for_ob_tag = 1;
            }
            let ob_tag = g_bce_for_ob_tag;
            si = 0;
            while si < bn.b {
                let ks = bce_ks_enter(true, false, false, false);
                let _ = bce_walk(g_ast_node_ids[(bn.a + si) as i64]);
                while g_bce_for_ob_ep.len < g_bce_places.len { g_bce_for_ob_ep.push(0); }
                let pp = g_bce_for_pushed[ps_base + si];
                if pp >= 0 {
                    var found = false;
                    var ci = cnt_base;
                    while ci < g_bce_for_cnt_p.len {
                        if g_bce_for_cnt_p[ci] == pp { g_bce_for_cnt_k[ci] += 1; found = true; break; }
                        ci += 1;
                    }
                    if !found {
                        g_bce_for_cnt_p.push(pp);
                        g_bce_for_cnt_k.push(1);
                    }
                }
                var ki = ks.k_base;
                while ki < g_bce_ks_k_list.len {
                    let bp = g_bce_ks_k_list[ki];
                    if bp != pp { g_bce_for_ob_ep[bp as i64] = ob_tag; }
                    ki += 1;
                }
                bce_ks_exit(ks);
                si += 1;
            }
            var ci = cnt_base;
            while ci < g_bce_for_cnt_p.len {
                let pp = g_bce_for_cnt_p[ci];
                if pp >= g_bce_for_ob_ep.len || g_bce_for_ob_ep[pp as i64] != ob_tag {
                    g_bce_for_ppid.push(pp);
                    g_bce_for_pk.push(g_bce_for_cnt_k[ci]);
                    g_bce_for_plen.push(BceTerm { ok: true, b: bce_len_base(pp), off: 0 });
                }
                ci += 1;
            }
            g_bce_for_pushed.pop_n(g_bce_for_pushed.len - ps_base);
            g_bce_for_cnt_p.pop_n(g_bce_for_cnt_p.len - cnt_base);
            g_bce_for_cnt_k.pop_n(g_bce_for_cnt_k.len - cnt_base);
        }
    }

    if g_bce_mode == BM_JUDGE && (ik == IK_ARRAY || ik == IK_SLICE) {
        var pid = bce_place_of(fd.iter);
        if pid < 0 { pid = bce_elem_place_of(fd.iter); }
        if pid >= 0 {
            let ks = bce_ks_enter(true, false, false, false);
            let _ = bce_walk(fd.body);
            var killed = false;
            var ki = ks.k_base;
            while ki < g_bce_ks_k_list.len {
                if g_bce_ks_k_list[ki] == pid { killed = true; break; }
                ki += 1;
            }
            bce_ks_exit(ks);
            g_bce_for_fixedlen[n.b as i64] = if killed { 0 } else { 1 };
        }
    }

    let iv = if ik == IK_ARRAY || ik == IK_SLICE { idxdef } else { vdef };
    let st_base = g_bce_step_v.len;
    if iv != NO_ID && bce_int_base_var(iv) && (g_tc_vars[iv as i64].flags & VF_CAPTURED) == 0 && !bce_is_addrof(iv) {
        let start = if ik == IK_ARRAY || ik == IK_SLICE { BceTerm { ok: true, b: bce_zero(), off: 0 } } else { lot };
        if start.ok && bce_cmp_admissible(start) {
            let wbase = g_bce_step_w.len;
            bce_scan_written_vars(fd.body, g_bce_step_w, wbase);
            var wi = wbase;
            while wi < g_bce_step_w.len {
                let v = g_bce_step_w[wi];
                if bce_int_base_var(v) && (g_tc_vars[v as i64].flags & (VF_CAPTURED | VF_ISGLOBAL)) == 0 &&
                   !bce_is_addrof(v) && bce_steps_of(fd.body, v) <= 1 {
                    let c = bce_sat_sub(bce_dist(bce_var_base(v), start.b), start.off);
                    if bce_small_off(c) {
                        g_bce_step_v.push(v);
                        g_bce_step_c.push(c);
                    }
                }
                wi += 1;
            }
            g_bce_step_w.pop_n(g_bce_step_w.len - wbase);
        }
    }

    g_bce_loopdepth += 1;
    bce_loop_view_refs(nid, fd.body, fd.iter);
    bce_strip_kills(fd.body);
    if ik == IK_ARRAY || ik == IK_SLICE {
        lot = BceTerm { ok: true, b: bce_zero(), off: 0 };
        hit = bce_len_term_of(fd.iter);
        if g_bce_mode == BM_JUDGE {
            g_bce_for_lenbound[n.b as i64] = -1;
            g_bce_for_lenexact[n.b as i64] = 0;
            let up = if hit.ok { bce_dist(hit.b, bce_zero()) } else { BCE_INF };
            let ub = if up == BCE_INF { BCE_INF } else { bce_sat_add(up, hit.off) };
            if ub >= 0 && ub < BCE_LENMAX {
                g_bce_for_lenbound[n.b as i64] = ub;
                g_bce_for_lenexact[n.b as i64] = if bce_query(bce_zero(), hit.b, bce_sat_sub(hit.off, ub)) { 1 } else { 0 };
            }
        }
    }
    let exitf = bce_flow_push();
    if iv != NO_ID {
        let vb = bce_var_base(iv);
        if lot.ok { bce_add_fact_b(lot.b, vb, bce_sat_sub(0, lot.off)); }
        if hit.ok { bce_add_fact_b(vb, hit.b, bce_sat_sub(hit.off, 1)); }
        var si = st_base;
        while si < g_bce_step_v.len {
            bce_add_fact_b(bce_var_base(g_bce_step_v[si]), vb, g_bce_step_c[si]);
            si += 1;
        }
    }
    if (ik == IK_RANGE || ik == IK_COUNT) && idxdef != NO_ID {
        bce_add_fact_b(bce_zero(), bce_var_base(idxdef), 0);
    }
    let _ = bce_walk(fd.body);
    bce_flow_restore_pop(exitf);
    g_bce_loopdepth -= 1;

    if g_bce_for_ppid.len > pp_base {
        var iters = BceTerm {};
        if ik == IK_COUNT {
            iters = hit;
        } else if lot.ok && hit.ok {
            if bce_base_eq(lot.b, hit.b) {
                iters = BceTerm { ok: true, b: bce_zero(), off: bce_sat_sub(hit.off, lot.off) };
            } else if lot.b.kind == BK_ZERO {
                iters = BceTerm { ok: true, b: hit.b, off: bce_sat_sub(hit.off, lot.off) };
            }
        }
        if iters.ok && bce_cmp_admissible(iters) && bce_query(bce_zero(), iters.b, iters.off) {
            var pi = pp_base;
            while pi < g_bce_for_ppid.len {
                let pid = g_bce_for_ppid[pi];
                let kv = g_bce_for_pk[pi];
                let pre = g_bce_for_plen[pi];
                let post = bce_len_base(pid);
                if iters.b.kind == BK_ZERO {
                    var total = iters.off;
                    var m: i64 = 1;
                    while m < kv && total != BCE_INF { total = bce_sat_add(total, iters.off); m += 1; }
                    if total != BCE_INF {
                        bce_add_fact_b(post, pre.b, total);
                        bce_add_fact_b(pre.b, post, bce_sat_sub(0, total));
                    }
                } else if kv == 1 {
                    bce_add_fact_b(iters.b, post, bce_sat_sub(0, iters.off));
                    if bce_query(pre.b, bce_zero(), 0) {
                        bce_add_fact_b(post, iters.b, iters.off);
                    }
                }
                pi += 1;
            }
        }
    }

    if g_bce_step_v.len > st_base {
        g_bce_step_v.pop_n(g_bce_step_v.len - st_base);
        g_bce_step_c.pop_n(g_bce_step_c.len - st_base);
    }
    if g_bce_for_ppid.len > pp_base {
        g_bce_for_ppid.pop_n(g_bce_for_ppid.len - pp_base);
        g_bce_for_pk.pop_n(g_bce_for_pk.len - pp_base);
        g_bce_for_plen.pop_n(g_bce_for_plen.len - pp_base);
    }
    return true;
}

recursive fn bce_walk(nid: u32) -> bool {
    if nid == NO_ID { return true; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_FUNVAL { return true; }

    if k == NK_BINARY {
        if n.op == TK_QQUESTION && g_bce_mode != BM_KILLS {
            let _ = bce_walk(n.a);
            let after = bce_flow_push();
            let _ = bce_walk(n.b);
            bce_meet_with_cur(after, false, BcePhi {});
            bce_flow_pop(after);
            return true;
        }
        if (n.op == TK_ANDAND || n.op == TK_OROR) && g_bce_mode != BM_KILLS {
            let _ = bce_walk(n.a);
            let after = bce_flow_push();
            if g_bce_mode == BM_JUDGE && !g_bce_probing { bce_probe_right(nid); }
            if !g_bce_probing && !bce_has_kill_effects(n.a) {
                bce_cond_facts(n.a, n.op == TK_ANDAND);
            }
            let _ = bce_walk(n.b);
            bce_meet_with_cur(after, false, BcePhi {});
            bce_flow_pop(after);
            return true;
        }
        let _ = bce_walk(n.a);
        let gen = g_bce_nextgen;
        let _ = bce_walk(n.b);
        if g_bce_mode != BM_KILLS && g_bce_nextgen != gen { bce_mark_effectful(nid); }
        if n.op == TK_LT && g_bce_mode == BM_JUDGE && !g_bce_probing &&
           g_ast_nodes[n.b as i64].kind == NK_INTLIT && !bce_is_effectful(nid) {
            // The length and index must be simple reads. Do not use a
            // nonnegative fact from a speculative or effectful expression.
            let sub = g_ast_nodes[n.a as i64];
            if sub.kind == NK_BINARY && sub.op == TK_MINUS &&
               sub.a < g_tc_nbi.len && g_tc_nbi[sub.a as i64] == B_LEN &&
               g_ast_nodes[sub.a as i64].kind == NK_DOT &&
               g_ast_nodes[g_ast_nodes[sub.a as i64].a as i64].kind == NK_IDENT &&
               g_ast_nodes[sub.b as i64].kind == NK_IDENT &&
               bce_node_ty(sub.b) == g_tc_prim_ints[IS_I64 as i64] &&
               bce_node_ty(n.a) == g_tc_prim_ints[IS_I64 as i64] && bce_nonneg(sub.b) {
                g_bce_nonneg[nid as i64] = 1;
            }
        }
        if n.op == TK_DIV || n.op == TK_MOD || n.op == TK_SHR { bce_judge_unsigned(nid); }
        return true;
    }

    if k == NK_INDEX {
        let _ = bce_walk(n.a);
        var lent = if g_bce_mode == BM_KILLS { BceTerm {} } else { bce_len_term_of(n.a) };
        let _ = bce_walk(n.b);
        if lent.b.kind == BK_LEN && !bce_base_eq(lent.b, bce_len_base(lent.b.id)) {
            lent = BceTerm {};
        }
        bce_judge_index(nid, lent);
        return true;
    }

    if k == NK_ASCAST {
        let _ = bce_walk(n.a);
        if bce_is_index_t(bce_cast_totype(nid)) { bce_judge_index_cast(nid); }
        return true;
    }

    if k == NK_SLICEEXPR {
        let kills = g_bce_mode == BM_KILLS;
        let _ = bce_walk(n.a);
        let lent0 = if kills { BceTerm {} } else { bce_len_term_of(n.a) };
        g_bce_slicelen = BceTerm {};
        let _ = bce_walk(n.b);
        let lent1 = if !kills && lent0.ok && lent0.b.kind == BK_LEN && !bce_base_eq(lent0.b, bce_len_base(lent0.b.id)) {
            BceTerm {}
        } else { lent0 };
        var lot = if kills { BceTerm {} }
                  else { bce_slice_bound(n.b, (n.flags & NF_FLAG0) != 0, lent1, BceTerm { ok: true, b: bce_zero(), off: 0 }) };
        let gen = g_bce_nextgen;
        let _ = bce_walk(n.c);
        let lent = if !kills && lent1.ok && lent1.b.kind == BK_LEN && !bce_base_eq(lent1.b, bce_len_base(lent1.b.id)) {
            BceTerm {}
        } else { lent1 };
        let hit = if kills { BceTerm {} }
                  else { bce_slice_bound(n.c, (n.flags & NF_FLAG1) != 0, lent, lent) };
        if g_bce_nextgen != gen { lot = BceTerm {}; }
        if !kills { g_bce_slicelen = bce_slice_len_term(lot, hit); }
        if g_bce_mode == BM_JUDGE { bce_judge_slice(nid, lent, lot, hit); }
        if !kills {
            bce_checked_facts(lot, BceTerm {}, 0);
            bce_checked_facts(hit, lent, 0);
            if lot.ok && hit.ok { bce_add_fact_b(lot.b, hit.b, bce_sat_sub(hit.off, lot.off)); }
        }
        return true;
    }

    if k == NK_CALL { return bce_walk_call(nid); }

    if k == NK_BLOCK {
        var fell = true;
        var defers = false;
        let dbase = g_bf_defers.len;
        var i: u32 = 0;
        while i < n.b {
            let st = g_ast_node_ids[(n.a + i) as i64];
            fell = bce_walk(st);
            if !fell { break; }
            if g_ast_nodes[st as i64].kind == NK_DEFER {
                defers = true;
                if g_bce_mode != BM_KILLS { g_bf_defers.push(st); }
            }
            i += 1;
        }
        if fell { let _ = bce_walk(n.c); }
        if g_bf_defers.len > dbase { g_bf_defers.pop_n(g_bf_defers.len - dbase); }
        if fell && defers {
            i = 0;
            while i < n.b {
                let st = g_ast_node_ids[(n.a + i) as i64];
                if g_ast_nodes[st as i64].kind == NK_DEFER { bce_strip_kills(g_ast_nodes[st as i64].a); }
                i += 1;
            }
        }
        return fell;
    }

    if k == NK_IFEXPR {
        let _ = bce_walk(n.a);
        if g_bce_mode == BM_KILLS {
            let _ = bce_walk(n.b);
            let _ = bce_walk(n.c);
            return true;
        }
        let killfree = !bce_has_kill_effects(n.a);
        let base_s = bce_flow_push();
        if killfree { bce_cond_facts(n.a, true); }
        let fellthen = bce_walk(n.b);
        let then_s = bce_flow_push();
        bce_flow_load(base_s);
        if killfree { bce_cond_facts(n.a, false); }
        let fellelse = bce_walk(n.c);
        bce_derived_erase(nid);
        if fellthen && !fellelse {
            bce_flow_load(then_s);
            bce_flow_pop(base_s);
            return true;
        }
        if !fellthen && fellelse {
            bce_flow_pop(base_s);
            return true;
        }
        if !fellthen && !fellelse {
            bce_flow_pop(base_s);
            return false;
        }
        let else_s = bce_flow_push();
        var has_phi = false;
        var phi = BcePhi {};
        let ety = bce_node_ty(nid);
        if n.c != NO_ID && bce_machine_int(ety) {
            let et = bce_term_of(n.c);
            let e_adm = bce_cmp_admissible(et);
            bce_flow_load(then_s);
            let tt = bce_term_of(n.b);
            let t_adm = bce_cmp_admissible(tt);
            if t_adm && e_adm {
                let p = bce_index_type_term(ety);
                let pb = if p.ok { p.b } else { bce_tmp_base() };
                has_phi = true;
                phi = BcePhi { p: pb, ta: tt, tb: et };
            }
        }
        bce_meet_snaps(then_s, else_s, has_phi, phi);
        bce_flow_pop(base_s);
        if has_phi { bce_derived_store(nid, BceTerm { ok: true, b: phi.p, off: 0 }); }
        return true;
    }

    if k == NK_MATCHEXPR {
        let _ = bce_walk(n.a);
        if g_bce_mode == BM_KILLS {
            var i: u32 = 0;
            while i < n.c {
                let aidx = (n.b + i) as i64;
                let bv = if aidx < g_tc_arm_binder.len { g_tc_arm_binder[aidx] } else { NO_ID };
                if bv != NO_ID { bce_bump_var(bv, false); }
                let _ = bce_walk(g_ast_arms[aidx].body);
                i += 1;
            }
            return true;
        }
        let st = bce_term_of(n.a);
        let stt = bce_node_ty(n.a);
        let admissible = st.ok && bce_cmp_admissible(st) && stt != NO_ID &&
                         g_ast_types[stt as i64].kind == TY_INT && g_ast_types[stt as i64].storage != IS_U64;
        let base_s = bce_flow_push();
        var acc_s = BceFlowSnap {};
        var anyfell = false;
        var i: u32 = 0;
        while i < n.c {
            let aidx = (n.b + i) as i64;
            let arm = g_ast_arms[aidx];
            bce_flow_load(base_s);
            if admissible && !arm.is_wildcard && aidx < g_tc_arm_rng_len.len && g_tc_arm_rng_len[aidx] > 0 {
                let roff = g_tc_arm_rng_off[aidx];
                let rlen = g_tc_arm_rng_len[aidx];
                var lo = g_tc_arm_ranges[roff as i64].lo;
                var hi = g_tc_arm_ranges[roff as i64].hi;
                var ri: u32 = 1;
                while ri < rlen {
                    let rg = g_tc_arm_ranges[(roff + ri) as i64];
                    if rg.lo < lo { lo = rg.lo; }
                    if rg.hi > hi { hi = rg.hi; }
                    ri += 1;
                }
                bce_add_fact_b(bce_zero(), st.b, bce_sat_sub(st.off, lo));
                bce_add_fact_b(st.b, bce_zero(), bce_sat_sub(hi, st.off));
            }
            if bce_walk(arm.body) {
                if !anyfell {
                    acc_s = bce_flow_push();
                    anyfell = true;
                } else {
                    bce_meet_with_cur(acc_s, false, BcePhi {});
                    bce_flow_pop(acc_s);
                    acc_s = bce_flow_push();
                }
            }
            i += 1;
        }
        if !anyfell {
            bce_flow_restore_pop(base_s);
            return false;
        }
        bce_flow_load(acc_s);
        bce_flow_pop(base_s);
        return true;
    }

    if k == NK_EARLYBLOCK {
        if g_bce_mode == BM_KILLS { let _ = bce_walk(n.a); return true; }
        bce_brk_enter(false);
        if !bce_has_jumps(n.a, true, false) {
            let r = bce_walk(n.a);
            bce_brk_leave_nonloop();
            return r;
        }
        let entry = bce_flow_push();
        let _ = bce_walk(n.a);
        bce_brk_leave_nonloop();
        bce_flow_restore_pop(entry);
        bce_strip_kills(n.a);
        return true;
    }

    if k == NK_WHILE {
        let acc = bce_match_bounded_acc_loop(nid);
        g_bce_loopdepth += 1;
        if g_bce_mode == BM_KILLS {
            let _ = bce_walk(n.a);
            let _ = bce_walk(n.b);
            g_bce_loopdepth -= 1;
            return true;
        }
        bce_loop_view_refs(nid, n.b, n.a);
        bce_strip_kills(n.a);
        bce_strip_kills(n.b);
        let condbreaks = bce_has_jumps(n.a, true, false);
        let top = if condbreaks { bce_flow_push() } else { BceFlowSnap {} };
        let _ = bce_walk(n.a);
        let exitf = bce_flow_push();
        let killfree = !bce_has_kill_effects(n.a);
        if killfree { bce_cond_facts(n.a, true); }
        bce_brk_enter(false);
        let _ = bce_walk(n.b);
        bce_brk_leave_nonloop();
        if condbreaks {
            bce_flow_load(top);
            bce_flow_pop(top);
        } else {
            bce_flow_restore_pop(exitf);
            if bce_has_jumps(n.b, true, false) { bce_strip_kills(n.b); }
            else if killfree { bce_cond_facts(n.a, false); }
        }
        g_bce_loopdepth -= 1;
        if acc.ok {
            let ab = bce_var_base(acc.acc);
            bce_add_fact_b(bce_zero(), ab, 0);
            bce_add_fact_b(ab, bce_zero(), acc.hi);
        }
        return true;
    }

    if k == NK_LOOPEXPR {
        g_bce_loopdepth += 1;
        if g_bce_mode == BM_KILLS {
            let _ = bce_walk(n.a);
            g_bce_loopdepth -= 1;
            return true;
        }
        bce_loop_view_refs(nid, n.a, NO_ID);
        bce_strip_kills(n.a);
        let exitf = bce_flow_push();
        bce_brk_enter(true);
        let _ = bce_walk(n.a);
        bce_brk_leave(exitf);
        g_bce_loopdepth -= 1;
        return true;
    }

    if k == NK_FORLOOP {
        if g_bce_mode == BM_KILLS { return bce_walk_for(nid); }
        bce_brk_enter(false);
        let r = bce_walk_for(nid);
        bce_brk_leave_nonloop();
        return r;
    }

    if k == NK_INLINEBLOCK {
        if g_bce_mode == BM_KILLS { let _ = bce_walk(n.c); return true; }
        g_bce_inlined.push(nid);
        let bn = g_ast_nodes[n.c as i64];
        let last = if bn.b > 0 { g_ast_node_ids[(bn.a + bn.b - 1) as i64] } else { NO_ID };
        let lastret = last != NO_ID && g_ast_nodes[last as i64].kind == NK_RETURN && g_tc_naux[last as i64] == n.a;
        var early = false;
        var i: u32 = 0;
        while i + 1 < bn.b {
            if bce_returns_to(g_ast_node_ids[(bn.a + i) as i64], n.a) { early = true; break; }
            i += 1;
        }
        if !early && last != NO_ID {
            if lastret {
                let rn = g_ast_nodes[last as i64];
                var vi: u32 = 0;
                while vi < rn.b {
                    if bce_returns_to(g_ast_node_ids[(rn.a + vi) as i64], n.a) { early = true; break; }
                    vi += 1;
                }
            } else if bce_returns_to(last, n.a) {
                early = true;
            }
        }
        if !early && bn.c != NO_ID && bce_returns_to(bn.c, n.a) { early = true; }
        if !early {
            let _ = bce_walk(n.c);
        } else {
            let entry = bce_flow_push();
            let _ = bce_walk(n.c);
            bce_flow_restore_pop(entry);
            bce_strip_kills(n.c);
        }
        g_bce_inlined.pop();
        return true;
    }

    if k == NK_RETURN {
        var i: u32 = 0;
        while i < n.b { let _ = bce_walk(g_ast_node_ids[(n.a + i) as i64]); i += 1; }
        return false;
    }

    if k == NK_BREAK {
        let _ = bce_walk(n.a);
        if g_bce_mode != BM_KILLS {
            bce_brk_record();
        }
        return false;
    }

    if k == NK_CONTINUE { return false; }

    if k == NK_DEFER {
        if g_bce_mode != BM_KILLS {
            let saved = bce_flow_push();
            bce_flow_clear();
            g_bce_loopdepth += 1;
            let _ = bce_walk(n.a);
            g_bce_loopdepth -= 1;
            bce_flow_restore_pop(saved);
        }
        bce_strip_kills(n.a);
        return true;
    }

    if k == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        if bce_in_inline_arg(nid) {
            let ib = g_bce_inlined[g_bce_inlined.len - 1];
            g_bce_inlined.pop();
            var i: u32 = 0;
            while i < vd.inits_len { let _ = bce_walk(g_ast_node_ids[(vd.inits_off + i) as i64]); i += 1; }
            g_bce_inlined.push(ib);
        } else {
            var i: u32 = 0;
            while i < vd.inits_len { let _ = bce_walk(g_ast_node_ids[(vd.inits_off + i) as i64]); i += 1; }
        }
        let dcnt = bce_vardecl_def_count(nid);
        if vd.destruct_len == 0 && dcnt == 1 && vd.inits_len == 1 {
            let v = bce_vardecl_def_at(nid, 0);
            if v != NO_ID {
                let init0 = g_ast_node_ids[vd.inits_off as i64];
                let vt = g_tc_vars[v as i64].type_id;
                let vk = if vt != NO_ID { g_ast_types[vt as i64].kind } else { TY_VOID };
                var lt = if g_bce_mode != BM_KILLS && vk == TY_ARRAY { bce_fresh_len_of(init0) } else { BceTerm {} };
                if g_bce_mode != BM_KILLS && vk == TY_SLICE && init0 != NO_ID && g_ast_nodes[init0 as i64].kind == NK_SLICEEXPR {
                    lt = g_bce_slicelen;
                } else if g_bce_mode != BM_KILLS && vt != NO_ID && tc_is_ref_or_slice(vt) {
                    lt = bce_bound_len_of(init0);
                }
                if bce_int_base_var(v) {
                    bce_set_write(v, init0, true);
                } else if vk == TY_STRUCT && (g_tc_vars[v as i64].flags & (VF_ISPARAM | VF_CAPTURED | VF_ISGLOBAL)) == 0 && !bce_is_addrof(v) {
                    if init0 != NO_ID && g_ast_nodes[init0 as i64].kind == NK_STRUCTLIT {
                        let sl = g_ast_slits[g_ast_nodes[init0 as i64].b as i64];
                        let si = g_tc_nsym[init0 as i64];
                        if sl.spread == NO_ID && si != NO_ID && si < g_tc_sinsts.len && !bce_has_kill_effects(init0) {
                            let inst = g_tc_sinsts[si as i64];
                            let st = g_ast_structs[inst.st_id as i64];
                            var fi: u32 = 0;
                            while fi < st.fields_len && fi < inst.ftypes_len {
                                let ft = g_tc_type_ids[(inst.ftypes_off + fi) as i64];
                                if bce_machine_int(ft) {
                                    let fld = g_ast_fields[(st.fields_off + fi) as i64];
                                    let iv = bce_structlit_init_for(init0, fld.name);
                                    if iv != NO_ID { bce_set_field_write(v, fi as i32, ft, iv, g_bce_loopdepth == 0); }
                                }
                                fi += 1;
                            }
                        } else {
                            bce_invalidate_struct_fields(v);
                        }
                    } else {
                        bce_invalidate_struct_fields(v);
                    }
                    if g_bce_loopdepth > 0 { bce_storage_write_kill(UK_OWNED, v, v, NO_ID); }
                } else if g_bce_loopdepth > 0 && vt != NO_ID && tc_is_ref_or_slice(vt) {
                    bce_rebind_kill(v);
                } else if g_bce_loopdepth > 0 && vt != NO_ID && vk != TY_FLT && vk != TY_BOOL && vk != TY_INT {
                    bce_storage_write_kill(UK_OWNED, v, v, NO_ID);
                }
                if lt.ok {
                    let pid = bce_place_of_var(v);
                    if pid >= 0 { bce_exact_len_is(pid, lt); }
                }
                if g_bce_mode != BM_KILLS && vk == TY_SLICE {
                    let cap = bce_decl_cap(init0);
                    let pid = if cap >= 0 { bce_place_of_var(v) } else { -1 };
                    if pid >= 0 { bce_add_fact_b(bce_len_base(pid), bce_zero(), cap); }
                }
            }
        } else {
            var i: u32 = 0;
            while i < dcnt {
                let d = bce_vardecl_def_at(nid, i);
                if d != NO_ID {
                    bce_var_kill_write(d);
                    bce_invalidate_struct_fields(d);
                }
                i += 1;
            }
        }
        return true;
    }

    if k == NK_ASSIGN {
        bce_walk_lval_parts(n.a);
        let gen = g_bce_nextgen;
        let _ = bce_walk(n.b);
        if n.op == TK_DOTASSIGN {
            let ch = bce_chain_of(n.a);
            if g_ast_nodes[n.a as i64].kind == NK_IDENT && ch.kind == CH_OK {
                bce_rebind_kill(ch.root);
                if g_bce_mode != BM_KILLS {
                    let lt = bce_bound_len_of(n.b);
                    let pid = if lt.ok { bce_place_of_var(ch.root) } else { -1 };
                    if pid >= 0 { bce_exact_len_is(pid, lt); }
                }
                return true;
            }
            let ku, u = bce_chain_ult(n.a, true);
            bce_ref_slot_write_kill(ku, u, ch.root);
            return true;
        }
        if (g_tc_nflags[nid as i64] & TCNF_ASSIGN_POINTEE) != 0 {
            let pt = bce_node_ty(n.a);
            let sub = if pt != NO_ID && g_ast_types[pt as i64].kind == TY_REF { g_ast_types[pt as i64].sub } else { NO_ID };
            bce_pointee_write_kill(n.a, sub);
            return true;
        }
        let lvn = g_ast_nodes[n.a as i64];
        if lvn.kind == NK_IDENT {
            let v = g_tc_nsym[n.a as i64];
            if v == NO_ID { return true; }
            if bce_int_base_var(v) {
                if n.op == TK_ASSIGN {
                    bce_set_write(v, n.b, false);
                } else if n.op == TK_PLUSEQ || n.op == TK_MINUSEQ {
                    let is_lit = n.b != NO_ID && g_ast_nodes[n.b as i64].kind == NK_INTLIT &&
                                 (g_ast_nodes[n.b as i64].flags & NF_FLAG0) == 0;
                    let lv = if is_lit { g_ast_i64s[g_ast_nodes[n.b as i64].a as i64] } else { 0 };
                    if is_lit && bce_small_off(lv) {
                        bce_shift_write(v, if n.op == TK_PLUSEQ { lv } else { -lv });
                    } else if bce_is_unit_step(nid, v) {
                        bce_step_write(v);
                    } else {
                        let sum_rhs = if g_bce_nextgen == gen { bce_compound_sum(nid) } else { NO_ID };
                        bce_set_write(v, sum_rhs, false);
                    }
                } else {
                    bce_var_kill_write(v);
                }
                return true;
            }
            let t = g_tc_vars[v as i64].type_id;
            let tk = if t != NO_ID { g_ast_types[t as i64].kind } else { TY_VOID };
            var fresh = if g_bce_mode != BM_KILLS && tk == TY_ARRAY && n.op == TK_ASSIGN { bce_fresh_len_of(n.b) } else { BceTerm {} };
            if g_bce_mode != BM_KILLS && tk == TY_SLICE && n.op == TK_ASSIGN {
                fresh = if n.b != NO_ID && g_ast_nodes[n.b as i64].kind == NK_SLICEEXPR { g_bce_slicelen } else { bce_bound_len_of(n.b) };
            }
            if tk == TY_SLICE {
                bce_slot_write_kill(UK_OWNED, v);
            } else if t != NO_ID && tk != TY_FLT && tk != TY_BOOL && tk != TY_INT {
                bce_invalidate_struct_fields(v);
                bce_storage_write_kill(UK_OWNED, v, v, NO_ID);
            }
            if fresh.ok {
                let pid = bce_place_of_var(v);
                if pid >= 0 { bce_exact_len_is(pid, fresh); }
            }
            return true;
        }
        if lvn.kind == NK_DOT {
            let okf, sv, fi, ft = bce_track_field(n.a);
            if okf {
                if n.op == TK_ASSIGN {
                    bce_set_field_write(sv, fi, ft, n.b, false);
                } else {
                    let fid = bce_field_id(sv, fi, ft);
                    if g_bce_mode == BM_RECORD && fid < g_bce_fieldinvs.len {
                        g_bce_fieldinvs[fid as i64].has = true;
                        g_bce_fieldinvs[fid as i64].ge0 = false;
                        g_bce_fieldinvs[fid as i64].has_ub = false;
                    }
                    bce_bump_field(fid);
                }
                return true;
            }
        }
        let lt = bce_node_ty(n.a);
        if lvn.kind == NK_INDEX {
            if bce_holds_len(lt, false, true, 0) { bce_element_lval_kill(n.a); }
            if bce_holds_ref(lt) {
                let ku, u = bce_chain_ult(n.a, true);
                bce_ref_slot_write_kill(ku, u, NO_ID);
            }
            return true;
        }
        if lt != NO_ID && !bce_holds_len(lt, true, true, 0) { return true; }
        let ch = bce_chain_of(n.a);
        if ch.kind == CH_INDEX {
            if bce_holds_len(lt, false, true, 0) { bce_element_lval_kill(n.a); }
            if bce_holds_ref(lt) {
                let ku, u = bce_chain_ult(n.a, true);
                bce_ref_slot_write_kill(ku, u, NO_ID);
            }
            return true;
        }
        if ch.kind == CH_FAIL || ch.root == NO_ID {
            bce_storage_write_kill(UK_OPAQUE, NO_ID, NO_ID, NO_ID);
            return true;
        }
        if !ch.anycross {
            bce_storage_write_kill(UK_OWNED, ch.root, ch.root, NO_ID);
        } else if ch.rootonlycross {
            let ku, u = bce_ult_of(ch.root, false);
            if ku != UK_STATIC { bce_storage_write_kill(ku, u, ch.root, NO_ID); }
            else { bce_rebind_kill(ch.root); }
        } else {
            bce_storage_write_kill(UK_OPAQUE, NO_ID, ch.root, NO_ID);
        }
        return true;
    }

    if k == NK_INCDEC {
        bce_walk_lval_parts(n.a);
        let lt = bce_node_ty(n.a);
        if lt != NO_ID && g_ast_types[lt as i64].kind == TY_REF {
            bce_pointee_write_kill(n.a, g_ast_types[lt as i64].sub);
            return true;
        }
        let lvn = g_ast_nodes[n.a as i64];
        if lvn.kind == NK_IDENT {
            let v = g_tc_nsym[n.a as i64];
            if v != NO_ID {
                if bce_int_base_var(v) { bce_shift_write(v, if n.op == TK_INC { 1 } else { -1 }); }
                else { bce_var_kill_write(v); bce_invalidate_struct_fields(v); }
            }
        } else if lvn.kind == NK_DOT {
            let okf, sv, fi, ft = bce_track_field(n.a);
            if okf {
                let fid = bce_field_id(sv, fi, ft);
                if g_bce_mode == BM_RECORD && fid < g_bce_fieldinvs.len {
                    g_bce_fieldinvs[fid as i64].has = true;
                    g_bce_fieldinvs[fid as i64].ge0 = false;
                    g_bce_fieldinvs[fid as i64].has_ub = false;
                }
                bce_bump_field(fid);
            }
        }
        return true;
    }

    // Default: evaluate children left to right
    if k == NK_UNARY || k == NK_DOT {
        let _ = bce_walk(n.a);
    } else if k == NK_RANGEEXPR {
        let _ = bce_walk(n.a);
        let _ = bce_walk(n.b);
    } else if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG1) != 0 { let _ = bce_walk(n.c); }
        else if (n.flags & NF_FLAG0) != 0 { let _ = bce_walk(n.a); let _ = bce_walk(n.b); }
        else {
            var i: u32 = 0;
            while i < n.b { let _ = bce_walk(g_ast_node_ids[(n.a + i) as i64]); i += 1; }
        }
    } else if k == NK_STRUCTLIT {
        let sl = g_ast_slits[n.b as i64];
        var i: u32 = 0;
        while i < sl.inits_len { let _ = bce_walk(g_ast_inits[(sl.inits_off + i) as i64].val); i += 1; }
        let _ = bce_walk(sl.spread);
    }
    return true;
}

// ============================================================================
// Per-Spec Setup & Driver (`SetupSpec`, `RunSpec`)
// ============================================================================

fn bce_reset_spec_state() {
    bce_flow_clear();
    g_bce_places.clear();
    g_bce_place_paths.clear();
    g_bce_pl_opaque.clear();
    g_bce_pl_nonstatic.clear();
    g_bce_pl_lenmut_ns.clear();
    g_bce_pl_slice_ns.clear();
    g_bce_pl_readsref_ns.clear();
    g_bce_pl_elem_ns.clear();
    g_bce_fields.clear();
    g_bce_fieldinvs.clear();
    g_bce_addrof_list.clear();
    g_bce_intvars_list.clear();
    g_bce_wdecl_list.clear();
    g_bce_rel_pool.clear();
    g_bce_cls_pool.clear();
    g_bce_cands.clear();
    g_bce_cand_le.clear();
    g_bce_lelen_pool.clear();
    g_bce_effterms.clear();
    g_bce_rebound_tag = 0;
    bce_derived_clear();

    g_bce_spec_ep += 1;
    if g_bce_spec_ep == 0 {
        var i: i64 = 0;
        while i < g_bce_vf_ep.len { g_bce_vf_ep[i] = 0; i += 1; }
        g_bce_spec_ep = 1;
    }
}

fn bce_index_places() {
    var i: i64 = 0;
    while i < g_bce_indexarr_list.len {
        let a = g_bce_indexarr_list[i];
        g_bce_ixpid[a as i64] = bce_place_of_var(a);
        i += 1;
    }
}

fn bce_setup_spec(sp_id: u32) {
    bce_reset_spec_state();
    let sp = g_tc_specs[sp_id as i64];
    var j: u32 = 0;
    while j < sp.params_len {
        let p = g_tc_var_ids[(sp.params_off + j) as i64];
        if p != NO_ID {
            bce_note_own(p);
            let pvd = g_tc_vars[p as i64];
            if pvd.type_id != NO_ID && tc_is_ref_or_slice(pvd.type_id) {
                let rr = tc_roots_root(pvd.ref_prov.roots);
                if rr != ROOT_STATIC && rr != NO_ID && rr < g_bce_vf_ep.len {
                    let ri = rr as i64;
                    let prev = if bce_vf_has(rr, BVF_CLS) { g_bce_cls_head[ri] } else { -1 };
                    let idx_n = g_bce_cls_pool.len as i32;
                    g_bce_cls_pool.push(BceIntNode { val: j as i32, next: prev });
                    g_bce_cls_head[ri] = idx_n;
                    let _ = bce_vf_set(rr, BVF_CLS);
                }
            }
        }
        j += 1;
    }
    var ci: u32 = 0;
    while ci < sp.classroots_len {
        let cr = g_tc_var_ids[(sp.classroots_off + ci) as i64];
        let _ = bce_vf_set(cr, BVF_OWNCLS);
        ci += 1;
    }
    bce_index_places();
    bce_mark(sp.body);
}

fn bce_setup_root_trees() {
    bce_reset_spec_state();
    bce_index_places();
    var gi: i64 = 0;
    while gi < g_prog_globals.len {
        let gn = g_ast_nodes[g_prog_globals[gi] as i64];
        let vd = g_ast_vardecls[gn.b as i64];
        var ii: u32 = 0;
        while ii < vd.inits_len {
            bce_mark(g_ast_node_ids[(vd.inits_off + ii) as i64]);
            ii += 1;
        }
        gi += 1;
    }
}

fn bce_run_spec(sp_id: u32) {
    let sp = g_tc_specs[sp_id as i64];
    if sp.body == NO_ID { return; }
    g_bce_judging = sp_id;
    bce_setup_spec(sp_id);
    var gi: i64 = 0;
    while gi < g_bce_gge0_list.len {
        let gv = g_bce_gge0_list[gi];
        if g_bce_gge0[gv as i64] == 1 { let _ = bce_vf_set(gv, BVF_GE0); }
        gi += 1;
    }

    // Whole-body kill summary (bumped, shrunk, rebound, vbumped)
    let ks = bce_ks_enter(true, true, true, true);
    bce_flow_clear();
    let _ = bce_walk(sp.body);
    let sh_ep = g_bce_ks_sh_ep;
    let vk_ep = g_bce_ks_vk_ep;
    let rb_ep = g_bce_ks_rb_ep;
    // Copy rebound into g_bce_rebound_ep with fresh tag
    bce_ensure_place_marks();
    g_bce_rebound_tag = rb_ep;
    var rbi = ks.rb_base;
    while rbi < g_bce_ks_rb_list.len {
        g_bce_rebound_ep[g_bce_ks_rb_list[rbi] as i64] = rb_ep;
        rbi += 1;
    }
    bce_ks_exit(ks);

    // Build invariant candidates
    var wi: i64 = 0;
    while wi < g_bce_wdecl_list.len {
        let v = g_bce_wdecl_list[wi];
        let vi = v as i64;
        let vd = g_tc_vars[vi];
        if !bce_vf_has(v, BVF_WBAD) &&
           (vd.flags & (VF_CAPTURED | VF_ISGLOBAL | VF_ISPARAM)) == 0 &&
           !bce_is_addrof(v) && bce_int_base_var(v) {
            let cid = g_bce_cands.len as i32;
            let loff = g_bce_cand_le.len as u32;
            var llen: u32 = 0;
            if bce_vf_has(v, BVF_REL) {
                var cur = g_bce_rel_head[vi];
                while cur >= 0 {
                    let pid = g_bce_rel_pool[cur as i64].val;
                    let rv = g_bce_places[pid as i64].rootv;
                    let is_sh = pid < g_bce_ks_sh_mark.len && g_bce_ks_sh_mark[pid as i64] == sh_ep;
                    let is_vb = rv != NO_ID && rv < g_bce_ks_vk_mark.len && g_bce_ks_vk_mark[rv as i64] == vk_ep;
                    if !is_sh && !is_vb {
                        if llen >= 8 { break; }
                        g_bce_cand_le.push(BcePidOff { pid: pid, c: 0 });
                        llen += 1;
                    }
                    cur = g_bce_rel_pool[cur as i64].next;
                }
            }
            g_bce_cands.push(BceCand {
                vid:      v,
                ge0:      true,
                wrapfree: true,
                setdec:   true,
                setinc:   true,
                declseen: false,
                le_off:   loff,
                le_len:   llen,
            });
            g_bce_cand_idx[vi] = cid;
            let _ = bce_vf_set(v, BVF_CAND);
        }
        wi += 1;
    }

    if g_bce_cands.len > 0 {
        g_bce_mode = BM_RECORD;
        bce_flow_clear();
        bce_seed_entry_facts(sp_id);
        bce_derived_clear();
        let _ = bce_walk(sp.body);
        var ci: i64 = 0;
        while ci < g_bce_cands.len {
            let c = g_bce_cands[ci];
            if c.declseen {
                let vi = c.vid as i64;
                if c.ge0 { let _ = bce_vf_set(c.vid, BVF_GE0); }
                if c.le_len > 0 {
                    let loff = g_bce_lelen_pool.len as u32;
                    var k: u32 = 0;
                    while k < c.le_len {
                        g_bce_lelen_pool.push(g_bce_cand_le[(c.le_off + k) as i64]);
                        k += 1;
                    }
                    g_bce_lelen_off[vi] = loff;
                    g_bce_lelen_len[vi] = c.le_len;
                    let _ = bce_vf_set(c.vid, BVF_LELEN);
                }
                let has_inc = bce_vf_has(c.vid, BVF_WK_INC);
                let has_dec = bce_vf_has(c.vid, BVF_WK_DEC);
                let has_setw = bce_vf_has(c.vid, BVF_WK_SETW);
                let dec = !has_inc && (!has_setw || c.setdec);
                let inc = !has_dec && (!has_setw || c.setinc);
                if c.wrapfree && dec != inc {
                    let _ = bce_vf_set(c.vid, if inc { BVF_MONO_POS } else { BVF_MONO_NEG });
                }
            }
            ci += 1;
        }
    }

    g_bce_mode = BM_JUDGE;
    bce_flow_clear();
    bce_seed_entry_facts(sp_id);
    bce_derived_clear();
    let _ = bce_walk(sp.body);
}

// ============================================================================
// Whole-Program Phases: CheckfreeSpans, CallGraph, VerifiedSpecs, Effects, Globals
// ============================================================================

fn bce_checkfree_spans() {
    var i: i64 = 0;
    while i < g_ast_fns.len {
        let f = g_ast_fns[i];
        if (f.flags & FNF_CHECKFREE) != 0 && f.body != NO_ID {
            g_bce_cf_spans.push(bce_span_of_fn(i as u32));
        }
        i += 1;
    }
}

var g_bce_cg_uses: i32[>..<] = [];
var g_bce_cg_vis:  u8[>..<]  = [];

fn bce_cg_add_edge(from: u32, to: u32) {
    if from == NO_ID || to == NO_ID { return; }
    let fi = from as i64;
    let idx = g_bce_cg_pool.len as i32;
    g_bce_cg_pool.push(BceIntNode { val: to as i32, next: g_bce_cg_head[fi] });
    g_bce_cg_head[fi] = idx;
}

recursive fn bce_scan_calls(nid: u32, from: u32) {
    if nid == NO_ID { return; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_CALL {
        let bi = bce_call_builtin(nid);
        let sp = g_tc_nsym[nid as i64];
        if sp != NO_ID && sp < g_tc_specs.len {
            if bi == B_NONE {
                g_bce_nsites[sp as i64] += 1;
                g_bce_cg_uses[sp as i64] += 1;
                if from != NO_ID { bce_cg_add_edge(from, sp); }
            } else {
                g_bce_opaque_sp[sp as i64] = 1;
            }
        }
        if bce_has_cinfo(nid) {
            let ci = g_tc_calls[g_tc_naux[nid as i64] as i64];
            var i: u32 = 0;
            while i < ci.fmtspecs_len {
                let fs = g_tc_spec_ids[(ci.fmtspecs_off + i) as i64];
                if fs != NO_ID && fs < g_tc_specs.len {
                    g_bce_opaque_sp[fs as i64] = 1;
                    g_bce_cg_uses[fs as i64] += 1;
                }
                i += 1;
            }
            i = 0;
            while i < ci.dispatch_len {
                let ds = g_tc_spec_ids[(ci.dispatch_off + i) as i64];
                if ds != NO_ID && ds < g_tc_specs.len {
                    g_bce_nsites[ds as i64] += 1;
                    g_bce_cg_uses[ds as i64] += 1;
                    if from != NO_ID { bce_cg_add_edge(from, ds); }
                }
                i += 1;
            }
            i = 0;
            while i < ci.scope_tasks_len {
                let ts = g_tc_spec_ids[(ci.scope_tasks_off + i) as i64];
                if ts != NO_ID && ts < g_tc_specs.len {
                    g_bce_opaque_sp[ts as i64] = 1;
                    g_bce_cg_uses[ts as i64] += 1;
                    if from != NO_ID { bce_cg_add_edge(from, ts); }
                }
                i += 1;
            }
            if ci.val_args_len > 0 {
                if n.a != NO_ID && g_ast_nodes[n.a as i64].kind != NK_DOT { bce_scan_calls(n.a, from); }
                var ai: u32 = 0;
                while ai < ci.val_args_len { bce_scan_calls(g_tc_call_args[(ci.val_args_off + ai) as i64], from); ai += 1; }
            } else {
                bce_scan_calls(n.a, from);
                let cd = g_ast_calls[n.b as i64];
                var ai: u32 = 0;
                while ai < cd.args_len { bce_scan_calls(g_ast_node_ids[(cd.args_off + ai) as i64], from); ai += 1; }
            }
            bce_scan_calls(ci.fv_body, from);
        } else {
            bce_scan_calls(n.a, from);
            let cd = g_ast_calls[n.b as i64];
            var ai: u32 = 0;
            while ai < cd.args_len { bce_scan_calls(g_ast_node_ids[(cd.args_off + ai) as i64], from); ai += 1; }
            bce_scan_calls(bce_call_defaultinit(nid), from);
        }
        return;
    }
    if k == NK_BLOCK {
        var i: u32 = 0;
        while i < n.b { bce_scan_calls(g_ast_node_ids[(n.a + i) as i64], from); i += 1; }
        bce_scan_calls(n.c, from);
    } else if k == NK_IFEXPR || k == NK_SLICEEXPR {
        bce_scan_calls(n.a, from);
        bce_scan_calls(n.b, from);
        bce_scan_calls(n.c, from);
    } else if k == NK_WHILE || k == NK_BINARY || k == NK_ASSIGN || k == NK_INDEX || k == NK_RANGEEXPR {
        bce_scan_calls(n.a, from);
        bce_scan_calls(n.b, from);
    } else if k == NK_INLINEBLOCK {
        bce_scan_calls(n.c, from);
    } else if k == NK_LOOPEXPR || k == NK_EARLYBLOCK || k == NK_DEFER {
        bce_scan_calls(n.a, from);
    } else if k == NK_FORLOOP {
        let fd = g_ast_fors[n.b as i64];
        bce_scan_calls(fd.iter, from);
        bce_scan_calls(fd.body, from);
    } else if k == NK_MATCHEXPR {
        bce_scan_calls(n.a, from);
        var i: u32 = 0;
        while i < n.c { bce_scan_calls(g_ast_arms[(n.b + i) as i64].body, from); i += 1; }
    } else if k == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        var i: u32 = 0;
        while i < vd.inits_len { bce_scan_calls(g_ast_node_ids[(vd.inits_off + i) as i64], from); i += 1; }
    } else if k == NK_RETURN {
        var i: u32 = 0;
        while i < n.b { bce_scan_calls(g_ast_node_ids[(n.a + i) as i64], from); i += 1; }
    } else if k == NK_UNARY || k == NK_DOT || k == NK_ASCAST || k == NK_INCDEC || k == NK_BREAK {
        bce_scan_calls(n.a, from);
    } else if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG1) != 0 { bce_scan_calls(n.c, from); }
        else if (n.flags & NF_FLAG0) != 0 { bce_scan_calls(n.a, from); bce_scan_calls(n.b, from); }
        else {
            var i: u32 = 0;
            while i < n.b { bce_scan_calls(g_ast_node_ids[(n.a + i) as i64], from); i += 1; }
        }
    } else if k == NK_STRUCTLIT {
        let sl = g_ast_slits[n.b as i64];
        var i: u32 = 0;
        while i < sl.inits_len { bce_scan_calls(g_ast_inits[(sl.inits_off + i) as i64].val, from); i += 1; }
        bce_scan_calls(sl.spread, from);
    }
}

recursive fn bce_cg_visit(sp_id: u32) {
    let si = sp_id as i64;
    if g_bce_cg_vis[si] != 0 { return; }
    g_bce_cg_vis[si] = 1;
    var cur = g_bce_cg_head[si];
    while cur >= 0 {
        let nd = g_bce_cg_pool[cur as i64];
        bce_cg_visit(nd.val as u32);
        cur = nd.next;
    }
    g_bce_calleesfirst.push(sp_id);
}

fn bce_build_call_graph() {
    let n = g_tc_specs.len;
    g_bce_cg_uses.clear();
    g_bce_cg_vis.clear();
    var i: i64 = 0;
    while i < n { g_bce_cg_uses.push(0); g_bce_cg_vis.push(0); i += 1; }

    i = 0;
    while i < n {
        let sp = g_tc_specs[i];
        if (sp.flags & SPF_LIVE) != 0 && sp.body != NO_ID {
            bce_scan_calls(sp.body, i as u32);
            if sp.task_cleanup != NO_ID && sp.task_cleanup < n {
                g_bce_opaque_sp[sp.task_cleanup as i64] = 1;
                g_bce_cg_uses[sp.task_cleanup as i64] += 1;
                bce_cg_add_edge(i as u32, sp.task_cleanup);
            }
        }
        i += 1;
    }
    var gi: i64 = 0;
    while gi < g_prog_globals.len {
        let gn = g_ast_nodes[g_prog_globals[gi] as i64];
        let vd = g_ast_vardecls[gn.b as i64];
        var ii: u32 = 0;
        while ii < vd.inits_len {
            bce_scan_calls(g_ast_node_ids[(vd.inits_off + ii) as i64], NO_ID);
            ii += 1;
        }
        gi += 1;
    }
    i = 0;
    while i < n {
        let sp = g_tc_specs[i];
        if (sp.flags & SPF_LIVE) != 0 {
            if g_bce_cg_uses[i] != sp.uses || (g_ast_fns[sp.fn_id as i64].flags & FNF_EXPORT) != 0 {
                g_bce_opaque_sp[i] = 1;
            }
        }
        i += 1;
    }
    i = 0;
    while i < n {
        if (g_tc_specs[i].flags & SPF_LIVE) != 0 { bce_cg_visit(i as u32); }
        i += 1;
    }
}

var g_bce_ver_in:   u32[>..<] = [];
var g_bce_ver_todo: u32[>..<] = [];

fn bce_ver_reach(sp_id: u32) {
    if sp_id == NO_ID || sp_id >= g_tc_specs.len { return; }
    let si = sp_id as i64;
    let sp = g_tc_specs[si];
    if (sp.flags & SPF_LIVE) == 0 || sp.body == NO_ID || g_bce_ver_has[si] != 0 { return; }
    bce_chain_of_in(g_bce_ver_in[..], g_bce_tmp_ch);
    if g_bce_tmp_ch.len == 0 { return; }
    let off = g_bce_ver_chains.len as u32;
    var k: i64 = 0;
    while k < g_bce_tmp_ch.len { g_bce_ver_chains.push(g_bce_tmp_ch[k]); k += 1; }
    g_bce_ver_chains.push(sp_id);
    g_bce_ver_off[si] = off;
    g_bce_ver_len[si] = (g_bce_ver_chains.len as u32) - off;
    g_bce_ver_has[si] = 1;
    g_bce_ver_todo.push(sp_id);
}

recursive fn bce_scan_verified(nid: u32) {
    if nid == NO_ID { return; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_INLINEBLOCK {
        let bn = g_ast_nodes[n.c as i64];
        var i: u32 = 0;
        while i < bn.b {
            let st = g_ast_node_ids[(bn.a + i) as i64];
            if bce_inline_arg(st) {
                let vd = g_ast_vardecls[g_ast_nodes[st as i64].b as i64];
                var ii: u32 = 0;
                while ii < vd.inits_len { bce_scan_verified(g_ast_node_ids[(vd.inits_off + ii) as i64]); ii += 1; }
            }
            i += 1;
        }
        g_bce_ver_in.push(n.b);
        i = 0;
        while i < bn.b {
            let st = g_ast_node_ids[(bn.a + i) as i64];
            if !bce_inline_arg(st) { bce_scan_verified(st); }
            i += 1;
        }
        bce_scan_verified(bn.c);
        g_bce_ver_in.pop();
        return;
    }
    if k == NK_CALL {
        let bi = bce_call_builtin(nid);
        let sp = g_tc_nsym[nid as i64];
        if sp != NO_ID && bi == B_NONE { bce_ver_reach(sp); }
        if bce_has_cinfo(nid) {
            let ci = g_tc_calls[g_tc_naux[nid as i64] as i64];
            var i: u32 = 0;
            while i < ci.dispatch_len { bce_ver_reach(g_tc_spec_ids[(ci.dispatch_off + i) as i64]); i += 1; }
            i = 0;
            while i < ci.scope_tasks_len { bce_ver_reach(g_tc_spec_ids[(ci.scope_tasks_off + i) as i64]); i += 1; }
            i = 0;
            while i < ci.fmtspecs_len { bce_ver_reach(g_tc_spec_ids[(ci.fmtspecs_off + i) as i64]); i += 1; }
            if ci.val_args_len > 0 {
                if n.a != NO_ID && g_ast_nodes[n.a as i64].kind != NK_DOT { bce_scan_verified(n.a); }
                var ai: u32 = 0;
                while ai < ci.val_args_len { bce_scan_verified(g_tc_call_args[(ci.val_args_off + ai) as i64]); ai += 1; }
            } else {
                bce_scan_verified(n.a);
                let cd = g_ast_calls[n.b as i64];
                var ai: u32 = 0;
                while ai < cd.args_len { bce_scan_verified(g_ast_node_ids[(cd.args_off + ai) as i64]); ai += 1; }
            }
            bce_scan_verified(ci.fv_body);
        } else {
            bce_scan_verified(n.a);
            let cd = g_ast_calls[n.b as i64];
            var ai: u32 = 0;
            while ai < cd.args_len { bce_scan_verified(g_ast_node_ids[(cd.args_off + ai) as i64]); ai += 1; }
            bce_scan_verified(bce_call_defaultinit(nid));
        }
        return;
    }
    if k == NK_BLOCK {
        var i: u32 = 0;
        while i < n.b { bce_scan_verified(g_ast_node_ids[(n.a + i) as i64]); i += 1; }
        bce_scan_verified(n.c);
    } else if k == NK_IFEXPR || k == NK_SLICEEXPR {
        bce_scan_verified(n.a);
        bce_scan_verified(n.b);
        bce_scan_verified(n.c);
    } else if k == NK_WHILE || k == NK_BINARY || k == NK_ASSIGN || k == NK_INDEX || k == NK_RANGEEXPR {
        bce_scan_verified(n.a);
        bce_scan_verified(n.b);
    } else if k == NK_LOOPEXPR || k == NK_EARLYBLOCK || k == NK_DEFER {
        bce_scan_verified(n.a);
    } else if k == NK_FORLOOP {
        let fd = g_ast_fors[n.b as i64];
        bce_scan_verified(fd.iter);
        bce_scan_verified(fd.body);
    } else if k == NK_MATCHEXPR {
        bce_scan_verified(n.a);
        var i: u32 = 0;
        while i < n.c { bce_scan_verified(g_ast_arms[(n.b + i) as i64].body); i += 1; }
    } else if k == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        var i: u32 = 0;
        while i < vd.inits_len { bce_scan_verified(g_ast_node_ids[(vd.inits_off + i) as i64]); i += 1; }
    } else if k == NK_RETURN {
        var i: u32 = 0;
        while i < n.b { bce_scan_verified(g_ast_node_ids[(n.a + i) as i64]); i += 1; }
    } else if k == NK_UNARY || k == NK_DOT || k == NK_ASCAST || k == NK_INCDEC || k == NK_BREAK {
        bce_scan_verified(n.a);
    } else if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG1) != 0 { bce_scan_verified(n.c); }
        else if (n.flags & NF_FLAG0) != 0 { bce_scan_verified(n.a); bce_scan_verified(n.b); }
        else {
            var i: u32 = 0;
            while i < n.b { bce_scan_verified(g_ast_node_ids[(n.a + i) as i64]); i += 1; }
        }
    } else if k == NK_STRUCTLIT {
        let sl = g_ast_slits[n.b as i64];
        var i: u32 = 0;
        while i < sl.inits_len { bce_scan_verified(g_ast_inits[(sl.inits_off + i) as i64].val); i += 1; }
        bce_scan_verified(sl.spread);
    }
}

fn bce_verified_specs() {
    g_bce_ver_todo.clear();
    let n = g_tc_specs.len;
    var i: i64 = 0;
    while i < n {
        let sp = g_tc_specs[i];
        if (sp.flags & SPF_LIVE) != 0 && sp.body != NO_ID &&
           (g_ast_fns[sp.fn_id as i64].flags & FNF_CHECKFREE) != 0 {
            let off = g_bce_ver_chains.len as u32;
            g_bce_ver_chains.push(i as u32);
            g_bce_ver_off[i] = off;
            g_bce_ver_len[i] = 1;
            g_bce_ver_has[i] = 1;
            g_bce_ver_todo.push(i as u32);
        }
        i += 1;
    }
    i = 0;
    while i < n {
        let sp = g_tc_specs[i];
        if (sp.flags & SPF_LIVE) != 0 && sp.body != NO_ID && g_bce_ver_has[i] == 0 {
            g_bce_ver_in.clear();
            g_bce_ver_in.push(i as u32);
            bce_scan_verified(sp.body);
        }
        i += 1;
    }
    var gi: i64 = 0;
    while gi < g_prog_globals.len {
        let gn = g_ast_nodes[g_prog_globals[gi] as i64];
        let vd = g_ast_vardecls[gn.b as i64];
        var ii: u32 = 0;
        while ii < vd.inits_len {
            g_bce_ver_in.clear();
            g_bce_ver_in.push(NO_ID);
            bce_scan_verified(g_ast_node_ids[(vd.inits_off + ii) as i64]);
            ii += 1;
        }
        gi += 1;
    }
    var ti: i64 = 0;
    while ti < g_bce_ver_todo.len {
        let sp_id = g_bce_ver_todo[ti];
        g_bce_ver_in.clear();
        g_bce_ver_in.push(sp_id);
        bce_scan_verified(g_tc_specs[sp_id as i64].body);
        ti += 1;
    }
}

fn bce_summarize_spec_into_cur(sp_id: u32) {
    bce_setup_spec(sp_id);
    g_bce_eff_cur_p.clear();
    g_bce_eff_cur_ip.clear();
    g_bce_eff_cur_v.clear();
    g_bce_eff_cur_iv.clear();
    g_bce_eff_cur_op = false;
    g_bce_eff_cur_iop = false;
    g_bce_eff_on = true;
    bce_flow_clear();
    g_bce_mode = BM_KILLS;
    let _ = bce_walk(g_tc_specs[sp_id as i64].body);
    g_bce_mode = BM_JUDGE;
    g_bce_eff_on = false;
}

fn bce_eff_merge_and_check(sp_id: u32) -> bool {
    let si = sp_id as i64;
    let cur = g_bce_effects[si];
    // Merge existing cur into g_bce_eff_cur_*
    if cur.opaque { g_bce_eff_cur_op = true; }
    if cur.intopaque { g_bce_eff_cur_iop = true; }
    var i: u32 = 0;
    while i < cur.p_len { bce_eff_add_i32(g_bce_eff_cur_p, g_bce_eff_params[(cur.p_off + i) as i64]); i += 1; }
    i = 0;
    while i < cur.ip_len { bce_eff_add_i32(g_bce_eff_cur_ip, g_bce_eff_params[(cur.ip_off + i) as i64]); i += 1; }
    i = 0;
    while i < cur.v_len { bce_eff_add_u32(g_bce_eff_cur_v, g_bce_eff_vars[(cur.v_off + i) as i64]); i += 1; }
    i = 0;
    while i < cur.iv_len { bce_eff_add_u32(g_bce_eff_cur_iv, g_bce_eff_vars[(cur.iv_off + i) as i64]); i += 1; }

    // Because merged is monotonic superset of cur, it changed iff sizes or flags grew!
    if g_bce_eff_cur_op == cur.opaque && g_bce_eff_cur_iop == cur.intopaque &&
       g_bce_eff_cur_p.len == cur.p_len && g_bce_eff_cur_ip.len == cur.ip_len &&
       g_bce_eff_cur_v.len == cur.v_len && g_bce_eff_cur_iv.len == cur.iv_len {
        return false;
    }

    let p_off = g_bce_eff_params.len as u32;
    var k: i64 = 0;
    while k < g_bce_eff_cur_p.len { g_bce_eff_params.push(g_bce_eff_cur_p[k]); k += 1; }
    let ip_off = g_bce_eff_params.len as u32;
    k = 0;
    while k < g_bce_eff_cur_ip.len { g_bce_eff_params.push(g_bce_eff_cur_ip[k]); k += 1; }
    let v_off = g_bce_eff_vars.len as u32;
    k = 0;
    while k < g_bce_eff_cur_v.len { g_bce_eff_vars.push(g_bce_eff_cur_v[k]); k += 1; }
    let iv_off = g_bce_eff_vars.len as u32;
    k = 0;
    while k < g_bce_eff_cur_iv.len { g_bce_eff_vars.push(g_bce_eff_cur_iv[k]); k += 1; }

    g_bce_effects[si] = BceEffects {
        p_off:     p_off,
        p_len:     g_bce_eff_cur_p.len as u32,
        ip_off:    ip_off,
        ip_len:    g_bce_eff_cur_ip.len as u32,
        v_off:     v_off,
        v_len:     g_bce_eff_cur_v.len as u32,
        iv_off:    iv_off,
        iv_len:    g_bce_eff_cur_iv.len as u32,
        opaque:    g_bce_eff_cur_op,
        intopaque: g_bce_eff_cur_iop,
    };
    return true;
}

fn bce_compute_effects() {
    let n = g_tc_specs.len;
    var i: i64 = 0;
    while i < n {
        let sp = g_tc_specs[i];
        if (sp.flags & SPF_LIVE) != 0 && sp.body == NO_ID {
            let p_off = g_bce_eff_params.len as u32;
            var j: u32 = 0;
            while j < sp.argtypes_len {
                let at = g_tc_type_ids[(sp.argtypes_off + j) as i64];
                if at != NO_ID && g_ast_types[at as i64].kind == TY_REF {
                    g_bce_eff_params.push(j as i32);
                }
                j += 1;
            }
            let plen = (g_bce_eff_params.len as u32) - p_off;
            g_bce_effects[i] = BceEffects {
                p_off:  p_off,
                p_len:  plen,
                ip_off: p_off,
                ip_len: plen,
            };
        }
        i += 1;
    }

    var changed = true;
    while changed {
        changed = false;
        var ci: i64 = 0;
        while ci < g_bce_calleesfirst.len {
            let sp_id = g_bce_calleesfirst[ci];
            if g_tc_specs[sp_id as i64].body != NO_ID {
                bce_summarize_spec_into_cur(sp_id);
                if bce_eff_merge_and_check(sp_id) { changed = true; }
            }
            ci += 1;
        }
    }
}

fn bce_check_global_tree(nid: u32) -> bool {
    g_bce_cands.clear();
    g_bce_cand_le.clear();
    // Reset cand_ep & ge0_ep for current spec epoch by clearing just recorded candidates
    // (or bumping a fresh mini-check: since we only clear cands and ge0, clear ge0_ep for gge0_list and cand_ep for previous cands)
    g_bce_seedglobals = true;
    g_bce_mode = BM_RECORD;
    bce_flow_clear();
    let _ = bce_walk(nid);
    g_bce_mode = BM_JUDGE;
    g_bce_seedglobals = false;
    var dropped = false;
    var ci: i64 = 0;
    while ci < g_bce_cands.len {
        let c = g_bce_cands[ci];
        let vi = c.vid as i64;
        bce_vf_clear_bit(c.vid, BVF_CAND);
        if g_bce_gge0[vi] == 1 && !c.ge0 {
            g_bce_gge0[vi] = 0;
            dropped = true;
        }
        ci += 1;
    }
    g_bce_cands.clear();
    g_bce_cand_le.clear();
    return dropped;
}

fn bce_any_gge0_live() -> bool {
    var i: i64 = 0;
    while i < g_bce_gge0_list.len {
        if g_bce_gge0[g_bce_gge0_list[i] as i64] == 1 { return true; }
        i += 1;
    }
    return false;
}

fn bce_validate_global_invariants() {
    var gi: i64 = 0;
    while gi < g_prog_globals.len {
        let gn_id = g_prog_globals[gi];
        let vd = g_ast_vardecls[g_ast_nodes[gn_id as i64].b as i64];
        if bce_vardecl_def_count(gn_id) == 1 && vd.inits_len == 1 {
            let v = bce_vardecl_def_at(gn_id, 0);
            if bce_int_base_var(v) {
                let init0 = g_ast_node_ids[vd.inits_off as i64];
                let ok_init = init0 != NO_ID && g_ast_nodes[init0 as i64].kind == NK_INTLIT &&
                              (g_ast_nodes[init0 as i64].flags & NF_FLAG0) == 0 &&
                              g_ast_i64s[g_ast_nodes[init0 as i64].a as i64] >= 0;
                if g_bce_gge0[v as i64] < 0 { g_bce_gge0_list.push(v); }
                g_bce_gge0[v as i64] = if ok_init { 1 } else { 0 };
            }
        }
        gi += 1;
    }
    if g_bce_gge0_list.len == 0 { return; }

    var si: i64 = 0;
    while si < g_tc_specs.len {
        let sp = g_tc_specs[si];
        if (sp.flags & SPF_LIVE) != 0 && sp.body != NO_ID {
            bce_setup_spec(si as u32);
            var ai: i64 = 0;
            while ai < g_bce_addrof_list.len { g_bce_gaddr[g_bce_addrof_list[ai] as i64] = 1; ai += 1; }
        }
        si += 1;
    }
    bce_setup_root_trees();
    var ai: i64 = 0;
    while ai < g_bce_addrof_list.len { g_bce_gaddr[g_bce_addrof_list[ai] as i64] = 1; ai += 1; }

    var li: i64 = 0;
    while li < g_bce_gge0_list.len {
        let gv = g_bce_gge0_list[li];
        if g_bce_gaddr[gv as i64] != 0 { g_bce_gge0[gv as i64] = 0; }
        li += 1;
    }

    var dropped = true;
    while dropped && bce_any_gge0_live() {
        dropped = false;
        bce_setup_root_trees();
        gi = 0;
        while gi < g_prog_globals.len {
            let gn = g_ast_nodes[g_prog_globals[gi] as i64];
            let vd = g_ast_vardecls[gn.b as i64];
            var ii: u32 = 0;
            while ii < vd.inits_len {
                if bce_check_global_tree(g_ast_node_ids[(vd.inits_off + ii) as i64]) { dropped = true; }
                ii += 1;
            }
            gi += 1;
        }
        si = 0;
        while si < g_tc_specs.len {
            let sp = g_tc_specs[si];
            if (sp.flags & SPF_LIVE) != 0 && sp.body != NO_ID {
                let eff = g_bce_effects[si];
                var here = false;
                var ei: u32 = 0;
                while ei < eff.iv_len {
                    let wv = g_bce_eff_vars[(eff.iv_off + ei) as i64];
                    if wv < g_bce_gge0.len && g_bce_gge0[wv as i64] == 1 { here = true; break; }
                    ei += 1;
                }
                if here {
                    bce_setup_spec(si as u32);
                    if bce_check_global_tree(sp.body) { dropped = true; }
                }
            }
            si += 1;
        }
    }
}

// ============================================================================
// Public Entry Point & CLI Formatting / Verification
// ============================================================================

fn comp_bce_program() {
    bce_reset_all();
    var ti: i64 = 0;
    while ti < g_ast_types.len {
        let tid = ti as u32;
        if bce_is_index_t(tid) {
            let arr = bce_ix_arr(tid);
            if arr != NO_ID && arr < g_bce_indexarr_has.len && g_bce_indexarr_has[arr as i64] == 0 {
                g_bce_indexarr_has[arr as i64] = 1;
                g_bce_indexarr_list.push(arr);
            }
        }
        ti += 1;
    }
    bce_checkfree_spans();
    bce_build_call_graph();
    bce_verified_specs();
    bce_compute_effects();
    bce_validate_global_invariants();

    // Callers first (reverse calleesfirst)
    var i = g_bce_calleesfirst.len;
    while i > 0 {
        i -= 1;
        let sp_id = g_bce_calleesfirst[i];
        let sp = g_tc_specs[sp_id as i64];
        if (sp.flags & SPF_LIVE) != 0 && sp.body != NO_ID &&
           (g_ast_fns[sp.fn_id as i64].flags2 & FNF2_TASK_FLOW) == 0 {
            bce_run_spec(sp_id);
        }
    }

    // Global initializers
    g_bce_judging = NO_ID;
    bce_setup_root_trees();
    g_bce_mode = BM_JUDGE;
    var gi: i64 = 0;
    while gi < g_prog_globals.len {
        let gn = g_ast_nodes[g_prog_globals[gi] as i64];
        let vd = g_ast_vardecls[gn.b as i64];
        var ii: u32 = 0;
        while ii < vd.inits_len {
            bce_flow_clear();
            let _ = bce_walk(g_ast_node_ids[(vd.inits_off + ii) as i64]);
            ii += 1;
        }
        gi += 1;
    }
}

fn comp_format_bce_stats(out: u8[>..]&) {
    out.append("bce: elided ");
    sh_append_i64(out, g_bce_idxelided);
    out.push('/');
    sh_append_i64(out, g_bce_idxtotal);
    out.append(" index and ");
    sh_append_i64(out, g_bce_slelided);
    out.push('/');
    sh_append_i64(out, g_bce_sltotal);
    out.append(" slice checks\n");
}

fn comp_format_bce_lines(out: u8[>..]&) {
    // Insertion sort g_bce_lineout by (fileidx, line) matching std::map order
    var i: i64 = 1;
    while i < g_bce_lineout.len {
        let key = g_bce_lineout[i];
        var j = i - 1;
        while j >= 0 {
            let cur = g_bce_lineout[j];
            if cur.fileidx < key.fileidx || (cur.fileidx == key.fileidx && cur.line <= key.line) { break; }
            g_bce_lineout[j + 1] = cur;
            j -= 1;
        }
        g_bce_lineout[j + 1] = key;
        i += 1;
    }
    i = 0;
    while i < g_bce_lineout.len {
        let r = g_bce_lineout[i];
        out.append("bce-line: ");
        if r.fileidx >= 0 && r.fileidx < g_prog_files.len {
            out.append(ast_str(g_prog_files[r.fileidx as i64].path));
        }
        out.push(':');
        sh_append_i64(out, r.line);
        out.append(": ");
        sh_append_i64(out, r.elided);
        out.append(" elided, ");
        sh_append_i64(out, r.kept);
        out.append(" kept\n");
        i += 1;
    }
}

fn comp_format_checkfree_errors(out: u8[>..]&) {
    var i: i64 = 0;
    while i < g_bce_cf_fails.len {
        let f = g_bce_cf_fails[i];
        if i > 0 { out.push('\n'); }
        if f.fileidx >= 0 && f.fileidx < g_prog_files.len {
            out.append(ast_str(g_prog_files[f.fileidx as i64].path));
        } else {
            out.append("<input>");
        }
        out.push(':');
        sh_append_i64(out, f.line);
        if f.col > 0 {
            out.push(':');
            sh_append_i64(out, f.col);
        }
        out.append(": error: ");
        out.append(ast_str(f.msg));
        i += 1;
    }
}

fn bce_find_line_counts(fileidx: i32, line: u32) -> i32, i32 {
    var i: i64 = 0;
    while i < g_bce_lineout.len {
        let r = g_bce_lineout[i];
        if r.fileidx == fileidx && r.line == line { return r.elided, r.kept; }
        i += 1;
    }
    return 0, 0;
}

fn comp_bce_verify_annotations(err_out: u8[>..]&) -> i64 {
    var fails: i64     = 0;
    var fbuf:  u8[>..] = [];
    var fi:    i64     = 0;
    while fi < g_prog_files.len {
        fbuf.clear();
        let path = ast_str(g_prog_files[fi].path);
        if read_file(path, fbuf) {
            let src = prog_strip_bom(fbuf[..]);
            var line: u32 = 1;
            var pos:  i64 = 0;
            while pos <= src.len {
                let eol = sh_find_byte(src, pos, '\n');
                let end = if eol < 0 { src.len } else { eol };
                let sv = src[pos..end];
                var want: i32 = 0;
                if sh_find_sub(sv, 0, "bce:partial") >= 0 { want = 3; }
                else if sh_find_sub(sv, 0, "bce:elide") >= 0 { want = 1; }
                else if sh_find_sub(sv, 0, "bce:keep") >= 0 { want = 2; }
                if want != 0 {
                    let el, kp = bce_find_line_counts(fi as i32, line);
                    let ok = if want == 1 { el > 0 && kp == 0 }
                             else if want == 2 { kp > 0 && el == 0 }
                             else { el > 0 && kp > 0 };
                    if !ok {
                        err_out.append("bce-test: ");
                        err_out.append(path);
                        err_out.push(':');
                        sh_append_i64(err_out, line);
                        err_out.append(": annotated ");
                        err_out.append(if want == 1 { "bce:elide" } else if want == 2 { "bce:keep" } else { "bce:partial" });
                        err_out.append(", but ");
                        sh_append_i64(err_out, el);
                        err_out.append(" elided / ");
                        sh_append_i64(err_out, kp);
                        err_out.append(" kept\n");
                        fails += 1;
                    }
                }
                if eol < 0 { break; }
                pos = eol + 1;
                line += 1;
            }
        }
        fi += 1;
    }
    return fails;
}
