// Pure-K self-hosted compiler — lexical scopes, variable lookup, value
// adaptation, generic type inference, and lifetime/provenance checks.

import std;
import strutil;
import .token;
import .ast;
import .builtins;
import .tc_state;
import .tc_types;

// ============================================================================
// Frame & Scope Management
// ============================================================================

fn tc_cur_depth() -> i32 {
    return g_tc_scopes.len as i32;
}

fn tc_cur_spec() -> u32 {
    if g_tc_frames.len == 0 { return NO_ID; }
    var i = g_tc_frames.len - 1;
    while i >= 0 {
        if !g_tc_frames[i].isfunval { return g_tc_frames[i].spec_id; }
        i -= 1;
    }
    return g_tc_frames[g_tc_frames.len - 1].spec_id;
}

// Return target for `return expr;` — inside an inline FunVal block, `return`
// exits the lexically enclosing function (`lex_spec`, §7.6).
fn tc_cur_return_spec() -> u32 {
    if g_tc_frames.len == 0 { return NO_ID; }
    return g_tc_frames[g_tc_frames.len - 1].lex_spec;
}

fn tc_is_literal_val(v: TcVal) -> bool {
    return v.ck != CK_NONE ||
           (v.flags & (VALF_LITINT | VALF_LITFLOAT | VALF_FLEXINT | VALF_LITELEMS | VALF_ISNULL | VALF_EMPTYARR | VALF_STRLIT | VALF_UNSIZED)) != 0;
}

fn tc_push_scope(kind: u8, node_id: u32) -> i64 {
    g_tc_scope_seq += 1;
    let idx = g_tc_scopes.len;
    g_tc_scopes.push(TcScope {
        kind:     kind,
        serial:   g_tc_scope_seq,
        var_base: g_tc_scope_vars.len as i32,
        fn_base:  g_tc_local_fns.len as i32,
        node_id:  node_id,
    });
    return idx;
}

// Grow only for large scopes. Zero-slice O(1) mix keeps small scopes fast while
// spreading generated identifiers cleanly across larger tables.
fn tc_lvar_bucket(name: const u8[:]) -> i64 {
    let n = name.len;
    if n == 0 { return 0; }
    var h: u32 = (n as! u32) * 2654435761;
    h = (h ^ name[0]) * 16777619;
    h = (h ^ name[n - 1]) * 16777619;
    h = (h ^ name[n >> 1]) * 16777619;
    if n >= 2 { h = (h ^ name[n - 2]) * 16777619; }
    if n >= 3 { h = (h ^ name[n - 3]) * 16777619; }
    h ^= h >> 16;
    return (h & ((g_tc_lvar_head.len - 1) as! u32)) as i64;
}

fn tc_lvar_var_bucket(vid: u32) -> i64 {
    if vid >= g_tc_vars.len { return 0; }
    return tc_lvar_bucket(ast_str(g_tc_vars[vid as i64].name));
}

fn tc_lvar_grow() {
    let size = max(256, g_tc_lvar_head.len * 2);
    g_tc_lvar_head.clear();
    g_tc_lvar_head.resize(size, -1);
    for i in g_tc_scope_vars.len {
        let b = tc_lvar_var_bucket(g_tc_scope_vars[i]);
        g_tc_lvar_prev[i] = g_tc_lvar_head[b];
        g_tc_lvar_bkt[i] = b as u32;
        g_tc_lvar_head[b] = i as i32;
    }
}

fn tc_scope_vars_push(vid: u32) {
    let idx = g_tc_scope_vars.len as i32;
    if g_tc_scope_vars.len >= g_tc_lvar_head.len { tc_lvar_grow(); }
    let bkt = tc_lvar_var_bucket(vid);
    g_tc_scope_vars.push(vid);
    g_tc_lvar_prev.push(g_tc_lvar_head[bkt]);
    g_tc_lvar_bkt.push(bkt as u32);
    g_tc_lvar_head[bkt] = idx;
}

fn tc_scope_vars_truncate(target: i64, clear_inscope: bool) {
    if g_tc_scope_vars.len <= target { return; }
    var pi = g_tc_scope_vars.len - 1;
    while pi >= target {
        let bkt = g_tc_lvar_bkt[pi] as i64;
        g_tc_lvar_head[bkt] = g_tc_lvar_prev[pi];
        if clear_inscope {
            let pvid = g_tc_scope_vars[pi];
            if pvid < g_tc_vars.len {
                g_tc_vars[pvid as i64].flags = g_tc_vars[pvid as i64].flags & (~VF_INSCOPE);
            }
        }
        pi -= 1;
    }
    let drop = g_tc_scope_vars.len - target;
    g_tc_scope_vars.pop_n(drop);
    g_tc_lvar_prev.pop_n(drop);
    g_tc_lvar_bkt.pop_n(drop);
}

fn tc_pop_scope() {
    if g_tc_scopes.len == 0 { return; }
    let sc = g_tc_scopes[g_tc_scopes.len - 1];
    g_tc_scopes.pop();
    if !tc_stopped() {
        var vi = sc.var_base as i64;
        while vi < g_tc_scope_vars.len {
            let vid = g_tc_scope_vars[vi];
            if vid < g_tc_vars.len && tc_is_pending_array(g_tc_vars[vid as i64].type_id) {
                let vd = g_tc_vars[vid as i64];
                g_tc_msg.clear();
                g_tc_msg.append("the element type of ");
                g_tc_msg.append(ast_str(vd.name));
                g_tc_msg.append(" was never determined: nothing was pushed or appended into it, and no array was assigned to it");
                tc_error_at(vd.fileidx, vd.line, vd.col, g_tc_msg[..]);
                break;
            }
            vi += 1;
        }
    }
    tc_scope_vars_truncate(sc.var_base, true);
    if g_tc_local_fns.len > sc.fn_base {
        g_tc_local_fns.pop_n(g_tc_local_fns.len - sc.fn_base);
    }
}

fn tc_alloc_var_stub(name: AstSpan, tid: u32, fileidx: i32, line: u32, col: u32,
                     is_var: bool, ru_mode: u8, is_param: bool) -> u32 {
    var fl: u32 = VF_ASSIGNED | VF_MAYBEASSIGNED;
    if is_var { fl = fl | VF_ISVAR; }
    if is_param { fl = fl | VF_ISPARAM; }
    if !is_param && g_tc_in_spec > 0 { fl = fl | VF_GHOST; }
    let vid = g_tc_vars.len as u32;
    g_tc_vars.push(TcVar {
        name:            name,
        type_id:         tid,
        fileidx:         fileidx,
        line:            line,
        col:             col,
        flags:           fl,
        ru_mode:         ru_mode,
        depth:           tc_cur_depth(),
        owner_spec:      tc_cur_spec(),
        live_event_base: g_tc_stores.len as u32,
    });
    return vid;
}

recursive fn tc_reset_var_preserve(vid: u32) {
    if vid == NO_ID || vid >= g_tc_vars.len { return; }
    let old = g_tc_vars[vid as i64];
    let keep_fl = old.flags & (VF_CAPTURED | VF_SLOTREF | VF_STOREDINTO);
    var ci: u32 = 0;
    while ci < old.comps_len {
        let cvid = g_tc_var_ids[(old.comps_off + ci) as i64];
        if cvid != NO_ID && cvid < g_tc_vars.len {
            let cold = g_tc_vars[cvid as i64];
            tc_reset_var_preserve(cvid);
            g_tc_vars[cvid as i64].name = cold.name;
            g_tc_vars[cvid as i64].type_id = cold.type_id;
            g_tc_vars[cvid as i64].fileidx = cold.fileidx;
            g_tc_vars[cvid as i64].line = cold.line;
            g_tc_vars[cvid as i64].col = cold.col;
            g_tc_vars[cvid as i64].flags = g_tc_vars[cvid as i64].flags |
                (cold.flags & (VF_ISGLOBAL | VF_ISPARAM | VF_POOLCLASS | VF_ISVAR)) |
                VF_ASSIGNED | VF_MAYBEASSIGNED;
            g_tc_vars[cvid as i64].depth = tc_cur_depth();
            g_tc_vars[cvid as i64].owner_spec = tc_cur_spec();
            g_tc_vars[cvid as i64].comp_owner = cold.comp_owner;
            g_tc_vars[cvid as i64].comp_field = cold.comp_field;
            g_tc_vars[cvid as i64].comp_base = cold.comp_base;
            g_tc_vars[cvid as i64].class_pool = cold.class_pool;
        }
        ci += 1;
    }
    g_tc_vars[vid as i64] = TcVar {
        flags:           keep_fl,
        comps_off:       old.comps_off,
        comps_len:       old.comps_len,
        nonneg_use:      old.nonneg_use,
        mark_use:        old.mark_use,
        const_use:       old.const_use,
        ref_write:       old.ref_write,
        live_event_base: g_tc_stores.len as u32,
    };
}

fn tc_reset_local_var(prev: u32, name: AstSpan, tid: u32, fileidx: i32, line: u32, col: u32,
                      is_var: bool, ru_mode: u8, is_param: bool) -> u32 {
    let cur_sp = tc_cur_spec();
    if prev != NO_ID && prev < g_tc_vars.len && (g_tc_vars[prev as i64].flags & VF_ISGLOBAL) == 0 &&
       g_tc_vars[prev as i64].owner_spec == cur_sp {
        tc_reset_var_preserve(prev);
        var fl = g_tc_vars[prev as i64].flags | VF_ASSIGNED | VF_MAYBEASSIGNED;
        if is_var { fl = fl | VF_ISVAR; }
        if is_param { fl = fl | VF_ISPARAM; }
        if !is_param && g_tc_in_spec > 0 { fl = fl | VF_GHOST; }
        g_tc_vars[prev as i64].name = name;
        g_tc_vars[prev as i64].type_id = tid;
        g_tc_vars[prev as i64].fileidx = fileidx;
        g_tc_vars[prev as i64].line = line;
        g_tc_vars[prev as i64].col = col;
        g_tc_vars[prev as i64].flags = fl;
        g_tc_vars[prev as i64].ru_mode = ru_mode;
        g_tc_vars[prev as i64].depth = tc_cur_depth();
        g_tc_vars[prev as i64].owner_spec = cur_sp;
        return prev;
    }
    return tc_alloc_var_stub(name, tid, fileidx, line, col, is_var, ru_mode, is_param);
}

fn tc_bind_var_in_scope(vid: u32) {
    if vid < g_tc_vars.len {
        g_tc_vars[vid as i64].flags = g_tc_vars[vid as i64].flags | VF_INSCOPE;
    }
    tc_scope_vars_push(vid);
}

fn tc_declare_var(name: AstSpan, tid: u32, fileidx: i32, line: u32, col: u32,
                  is_var: bool, ru_mode: u8, is_param: bool) -> u32 {
    let vid = tc_alloc_var_stub(name, tid, fileidx, line, col, is_var, ru_mode, is_param);
    g_tc_vars[vid as i64].flags = g_tc_vars[vid as i64].flags | VF_INSCOPE;
    tc_scope_vars_push(vid);
    return vid;
}

fn tc_lookup_local_var(name: const u8[:]) -> u32 {
    if g_tc_frames.len == 0 { return NO_ID; }
    let top_spec = tc_cur_spec();
    if g_tc_scope_vars.len == 0 { return NO_ID; }
    let bkt = tc_lvar_bucket(name);
    var cur = g_tc_lvar_head[bkt];
    var max_idx: i32 = -1;
    var fi = (g_tc_frames.len - 1) as i32;
    while fi >= 0 {
        let fr = g_tc_frames[fi as i64];
        var limit = if fi == (g_tc_frames.len - 1) as i32 {
            g_tc_scope_vars.len as i32
        } else {
            g_tc_frames[(fi + 1) as i64].var_base
        };
        if max_idx >= 0 && max_idx < limit { limit = max_idx; }
        while cur >= limit { cur = g_tc_lvar_prev[cur as i64]; }
        while cur >= fr.var_base {
            let vid = g_tc_scope_vars[cur as i64];
            if ast_span_eq_str(g_tc_vars[vid as i64].name, name) {
                if g_tc_vars[vid as i64].owner_spec != top_spec {
                    g_tc_vars[vid as i64].flags = g_tc_vars[vid as i64].flags | VF_CAPTURED;
                }
                return vid;
            }
            cur = g_tc_lvar_prev[cur as i64];
        }
        // A function's own generic type parameters hide outer locals of the same name (§11.1)
        if !fr.isfunval && fr.fn_id != NO_ID {
            let f_loc = g_ast_fns[fr.fn_id as i64];
            var gi_l: u32 = 0;
            while gi_l < f_loc.generics_len {
                if ast_span_eq_str(g_ast_gparams[(f_loc.generics_off + gi_l) as i64].name, name) {
                    return NO_ID;
                }
                gi_l += 1;
            }
        }
        max_idx = fr.lex_var_limit;
        fi = fr.lex_frame;
    }
    return NO_ID;
}

fn tc_lookup_var(name: const u8[:], ns: const u8[:]) -> u32 {
    if sh_find_sub(name, 0, "::") < 0 {
        let lv = tc_lookup_local_var(name);
        if lv != NO_ID { return lv; }
    }
    let gnode = tc_lookup_global(name, ns);
    if gnode != NO_ID {
        return g_tc_nsym[gnode as i64];
    }
    return NO_ID;
}

fn tc_find_break_scope(is_continue: bool) -> i64 {
    if g_tc_scopes.len == 0 { return -1; }
    let min_sc = if g_tc_frames.len > 0 { g_tc_frames[g_tc_frames.len - 1].scope_base } else { 0 };
    var i = g_tc_scopes.len - 1;
    while i >= min_sc {
        let k = g_tc_scopes[i].kind;
        if k == SK_LOOP { return i; }
        if !is_continue && k == SK_BLOCK { return i; }
        if k == SK_EXPANSION { return -2; }
        if k == SK_FN { return -1; }
        i -= 1;
    }
    return -1;
}

fn tc_lookup_local_fn_env(fn_id: u32) -> u32 {
    var i = g_tc_local_fns.len - 1;
    while i >= 0 {
        if g_tc_local_fns[i].fn_id == fn_id { return g_tc_local_fns[i].env_spec; }
        i -= 1;
    }
    return tc_cur_spec();
}

fn tc_lookup_local_fn_frame(fn_id: u32) -> i32 {
    var i = g_tc_local_fns.len - 1;
    while i >= 0 {
        if g_tc_local_fns[i].fn_id == fn_id { return g_tc_local_fns[i].env_frame; }
        i -= 1;
    }
    return -1;
}

// Stack of compile-time FunVal arguments bound as parameters of an inline block
// (e.g., `Body(next(), add, next())` -> `{ first, operation, second => operation(first) }`).
var g_tc_blk_fnvals: TcFnValBind[>..<] = [];

fn tc_lookup_fnval(name: const u8[:]) -> i64 {
    var bi = g_tc_blk_fnvals.len - 1;
    while bi >= 0 {
        if ast_span_eq_str(g_tc_blk_fnvals[bi].name, name) { return -2 - bi; }
        bi -= 1;
    }
    if g_tc_frames.len == 0 { return -1; }
    var sp = g_tc_frames[g_tc_frames.len - 1].lex_spec;
    while sp != NO_ID {
        let spec = g_tc_specs[sp as i64];
        var i: u32 = 0;
        while i < spec.fnvals_len {
            let idx = (spec.fnvals_off + i) as i64;
            if ast_span_eq_str(g_tc_fnvals[idx].name, name) { return idx; }
            i += 1;
        }
        sp = spec.lex_parent;
    }
    return -1;
}

fn tc_get_fnval_bind(fvi: i64) -> TcFnValBind {
    if fvi <= -2 { return g_tc_blk_fnvals[-2 - fvi]; }
    return g_tc_fnvals[fvi];
}

// Innermost type-parameter lookup: returns (bound_type, fnval_index) where at most one is set.
// Mirrors C++ `TypeCheck::LookupTypeParam` so inner `F = i64` hides outer `F = g` (§11.1).
fn tc_lookup_type_param_innermost(name: const u8[:]) -> u32, i64 {
    if g_tc_frames.len == 0 { return NO_ID, -1; }
    if g_tc_extra_on && g_tc_frames[g_tc_frames.len - 1].isdefault {
        var ei = g_tc_extra_base;
        while ei < g_tc_extra_bnds.len {
            if ast_span_eq_str(g_tc_extra_bnds[ei].name, name) {
                return g_tc_extra_bnds[ei].type_id, -1;
            }
            ei += 1;
        }
    }
    var min_d: i32 = 0;
    var rfi = g_tc_frames.len - 1;
    while rfi >= 0 && g_tc_frames[rfi].isfunval { rfi -= 1; }
    if rfi >= 0 { min_d = g_tc_frames[rfi].scope_base; }
    var bi = g_tc_blk_fnvals.len - 1;
    while bi >= 0 {
        if g_tc_blk_fnvals[bi].depth >= min_d && ast_span_eq_str(g_tc_blk_fnvals[bi].name, name) {
            return NO_ID, -2 - bi;
        }
        bi -= 1;
    }
    var sp = g_tc_frames[g_tc_frames.len - 1].lex_spec;
    while sp != NO_ID {
        let spec = g_tc_specs[sp as i64];
        if spec.fn_id == NO_ID || g_ast_fns[spec.fn_id as i64].deco_layer == NO_ID {
            var i: u32 = 0;
            while i < spec.bindings_len {
                let b = g_tc_binds[(spec.bindings_off + i) as i64];
                if ast_span_eq_str(b.name, name) { return b.type_id, -1; }
                i += 1;
            }
        }
        var fi: u32 = 0;
        while fi < spec.fnvals_len {
            let idx = (spec.fnvals_off + fi) as i64;
            if ast_span_eq_str(g_tc_fnvals[idx].name, name) { return NO_ID, idx; }
            fi += 1;
        }
        sp = spec.lex_parent;
    }
    bi = g_tc_blk_fnvals.len - 1;
    while bi >= 0 {
        if g_tc_blk_fnvals[bi].depth < min_d && ast_span_eq_str(g_tc_blk_fnvals[bi].name, name) {
            return NO_ID, -2 - bi;
        }
        bi -= 1;
    }
    return NO_ID, -1;
}

// ============================================================================
// TcVal Constructors & Auto-Deref
// ============================================================================

fn tc_val_of(tid: u32) -> TcVal {
    return TcVal { type_id: tid };
}

fn tc_val_int(val: i64, uns: bool) -> TcVal {
    let tid = g_tc_prim_ints[if uns { IS_U64 as i64 } else { IS_I64 as i64 }];
    var fl: u32 = 0;
    if uns { fl = fl | VALF_UNS; }
    if uns || val >= 0 { fl = fl | VALF_NONNEG; }
    return TcVal {
        type_id: tid,
        ck:      CK_INT,
        flags:   fl,
        ival:    val,
        litlo:   val,
        lithi:   val,
    };
}

fn tc_val_flt(val: f64, tid: u32, litflt: bool) -> TcVal {
    let fl: u32 = if litflt { VALF_LITFLOAT } else { 0 };
    return TcVal {
        type_id: tid,
        ck:      CK_FLT,
        flags:   fl,
        fval:    val,
    };
}

fn tc_val_bool() -> TcVal {
    return TcVal { type_id: g_tc_prim_bool };
}

fn tc_val_void() -> TcVal {
    return TcVal { type_id: g_tc_prim_void };
}

fn tc_val_null() -> TcVal {
    return TcVal {
        prov:    TcProv { flags: PRVF_WRITABLE },
        type_id: g_tc_prim_void,
        flags:   VALF_ISNULL,
    };
}

// Decays non-optional references to their pointee value (§3.8).
fn tc_decay_ref(v: TcVal) -> TcVal {
    if v.type_id == NO_ID { return v; }
    var out = v;
    while out.type_id != NO_ID {
        let t = g_ast_types[out.type_id as i64];
        if t.kind != TY_REF || (t.flags & TYF_OPTIONAL) != 0 { break; }
        let sub = t.sub;
        out.type_id = tc_load_type(sub);
        out.prov.reached = out.type_id;
        out.flags = out.flags | VALF_POINTEE;
        if g_ast_types[sub as i64].kind == TY_SLICE &&
           out.prov.roots.len == 1 && (out.prov.roots.alt0.flags & RAF_EXACT) != 0 {
            let rv = out.prov.roots.alt0.root;
            if rv != ROOT_STATIC && rv < g_tc_vars.len {
                let rvd = g_tc_vars[rv as i64];
                let ref_wr = (out.prov.flags & PRVF_WRITABLE) != 0 && (t.flags & TYF_CONST) == 0;
                if rvd.type_id == NO_ID && rvd.held_slice != NO_ID && rvd.held_slice < g_tc_vars.len {
                    tc_note_env_read(rvd.held_slice);
                    out.prov = g_tc_vars[rvd.held_slice as i64].ref_prov;
                    if !ref_wr || (g_ast_types[sub as i64].flags & TYF_CONST) != 0 {
                        out.prov.flags = out.prov.flags & (~PRVF_WRITABLE);
                    }
                } else if rvd.type_id != NO_ID && g_ast_types[rvd.type_id as i64].kind == TY_SLICE &&
                          (rvd.flags & VF_REFROOTKNOWN) != 0 {
                    out.prov = rvd.ref_prov;
                    if !ref_wr || (g_ast_types[sub as i64].flags & TYF_CONST) != 0 {
                        out.prov.flags = out.prov.flags & (~PRVF_WRITABLE);
                    }
                } else if (rvd.flags & VF_POOLCLASS) != 0 {
                    out.prov.roots.alt0.from = rv;
                    out.prov.roots.alt0.flags = (out.prov.roots.alt0.flags & (~RAF_EXACT)) | RAF_CLASSREAD;
                }
            }
        } else {
            tc_roots_clear_reads(out.prov.roots);
            if !tc_is_ref_or_slice(sub) && tc_holds_plain_ref(out.type_id) {
                if out.prov.roots.len == 1 && (out.prov.roots.alt0.flags & RAF_EXACT) != 0 {
                    let rv = out.prov.roots.alt0.root;
                    if rv != ROOT_STATIC && rv < g_tc_vars.len {
                        let rvd = g_tc_vars[rv as i64];
                        if rvd.held_holder != NO_ID && rvd.held_holder < g_tc_vars.len {
                            tc_note_env_read(rvd.held_holder);
                            out.holder_roots = g_tc_vars[rvd.held_holder as i64].contents;
                            out.flags = out.flags | VALF_HOLDER_SET;
                            out.holder_from = rv;
                        } else if rvd.type_id != NO_ID && (rvd.flags & VF_ISGLOBAL) == 0 && !tc_is_ref_or_slice(rvd.type_id) {
                            out.holder_roots = rvd.contents;
                            out.flags = out.flags | VALF_HOLDER_SET;
                            out.holder_from = rv;
                        } else if rvd.type_id == NO_ID && !tc_is_temp(rv) {
                            out.holder_roots = TcRoots {};
                            let _ = tc_roots_add_alt(out.holder_roots, TcRootAlt {
                                root:  rv,
                                from:  NO_ID,
                                flags: RAF_CLASSREAD,
                            });
                            out.flags = out.flags | VALF_HOLDER_SET;
                            out.holder_from = rv;
                        }
                    }
                }
            }
        }
        if g_ast_types[sub as i64].kind == TY_INT && g_ast_types[sub as i64].storage == IS_VARINT {
            out.flags = out.flags | VALF_ISVARINT;
        }
        if (t.flags & TYF_CONST) != 0 {
            out.prov.flags = out.prov.flags & (~PRVF_WRITABLE);
        }
    }
    return out;
}

// ============================================================================
// Value Compatibility & Adaptation (§6.3 / §3.8 / §4.2)
// ============================================================================

recursive fn tc_fits_at(v: TcVal, dst_id: u32) -> bool {
    if dst_id == NO_ID || v.type_id == NO_ID { return true; }
    let dst = g_ast_types[dst_id as i64];

    // Deferred implicit `.Variant` or `{ ... }` call argument
    if (v.flags & VALF_PENDING_DOT) != 0 {
        var dt_id = dst_id;
        if g_ast_types[dt_id as i64].kind == TY_REF { dt_id = g_ast_types[dt_id as i64].sub; }
        let dt = g_ast_types[dt_id as i64];
        let pn = g_ast_nodes[v.fnv_node as i64];
        if pn.kind == NK_DOT {
            if dt.kind == TY_ENUM {
                let en = g_ast_enums[dt.sub as i64];
                var vi: u32 = 0;
                while vi < en.vars_len {
                    if ast_span_eq(g_ast_variants[(en.vars_off + vi) as i64].name, pn.text) { return true; }
                    vi += 1;
                }
            }
            if dt.kind == TY_VARIANT {
                return ast_span_eq(dt.name, pn.text);
            }
            return false;
        }
        if pn.kind == NK_STRUCTLIT {
            let sd = g_ast_slits[pn.b as i64];
            if sd.implicit_variant.len > 0 {
                if dt.kind == TY_ENUM {
                    let en = g_ast_enums[dt.sub as i64];
                    var vi: u32 = 0;
                    while vi < en.vars_len {
                        if ast_span_eq(g_ast_variants[(en.vars_off + vi) as i64].name, sd.implicit_variant) { return true; }
                        vi += 1;
                    }
                }
                return false;
            }
            return dt.kind == TY_STRUCT;
        }
        return false;
    }

    // null adapts to any optional reference T?
    if (v.flags & VALF_ISNULL) != 0 {
        return dst.kind == TY_REF && (dst.flags & TYF_OPTIONAL) != 0;
    }

    // Empty array literal `[]` adapts to any non-fixed-nonzero array or slice
    if (v.flags & VALF_EMPTYARR) != 0 || tc_is_untyped_empty_array(v.type_id) {
        if dst.kind == TY_SLICE { return true; }
        if dst.kind == TY_ARRAY {
            if dst.akind == AK_FIXED { return tc_array_size(dst_id) == 0; }
            return true;
        }
        return false;
    }

    // String literal adapts to u8[:], const u8[:], u8[], u8[N], u8[..N], u8[>..], u8[>..<]
    if (v.flags & VALF_STRLIT) != 0 {
        if dst.kind == TY_SLICE {
            let sub = g_ast_types[dst.sub as i64];
            return sub.kind == TY_INT && sub.storage == IS_U8 && (dst.flags & TYF_CONST) != 0;
        }
        if dst.kind == TY_ARRAY {
            let sub = g_ast_types[dst.sub as i64];
            if sub.kind == TY_INT && sub.storage == IS_U8 {
                if dst.akind == AK_FIXED { return tc_array_size(dst_id) == v.ival; }
                if dst.akind == AK_LIMITED && dst.size_expr != NO_ID {
                    let cap = tc_array_size(dst_id);
                    if cap >= 0 && v.ival > cap { return false; }
                }
                return true;
            }
        }
    }

    let vt_id = v.type_id;
    let vt = g_ast_types[vt_id as i64];

    // Direct equality (and top-const equality for value types, NEVER stripping const on ref/slice!)
    if tc_type_eq(vt_id, dst_id) { return true; }
    if !tc_is_ref_or_slice(dst_id) && !tc_is_ref_or_slice(vt_id) && tc_top_const_eq(vt_id, dst_id) {
        return true;
    }

    // Auto-deref non-optional references when destination is not a reference/slice (§3.8)
    if vt.kind == TY_REF && (vt.flags & TYF_OPTIONAL) == 0 && dst.kind != TY_REF && dst.kind != TY_SLICE {
        let dec = tc_decay_ref(v);
        if dec.type_id != v.type_id {
            return tc_fits_at(dec, dst_id);
        }
    }

    // Numeric conversions
    if dst.kind == TY_INT {
        let lt_id = tc_load_type(vt_id);
        let lt = g_ast_types[lt_id as i64];
        if lt.kind != TY_INT { return false; }
        if (dst.flags & TYF_HAS_IX) != 0 {
            if (lt.flags & TYF_HAS_IX) == 0 { return false; }
            if !tc_same_index(lt, dst) {
                let d_upto = (dst.flags & TYF_IX_UPTO) != 0;
                let l_upto = (lt.flags & TYF_IX_UPTO) != 0;
                if !d_upto || l_upto { return false; }
            }
            return tc_implicit_int(lt.storage, dst.storage);
        }
        if lt.storage == dst.storage { return true; }
        if (v.flags & VALF_UNSIZED) != 0 { return true; }
        if (v.flags & VALF_NOTCONST) != 0 && dst.storage != IS_VARINT {
            return tc_fits_int_storage(v.litlo, false, dst.storage);
        }
        if v.ck == CK_INT && (v.flags & VALF_UNSIZED) == 0 {
            return tc_fits_int_storage(v.ival, (v.flags & VALF_UNS) != 0, dst.storage);
        }
        if (v.flags & (VALF_LITINT | VALF_FLEXINT)) != 0 && dst.storage != IS_VARINT {
            return tc_fits_int_storage(v.litlo, (v.flags & VALF_UNS) != 0, dst.storage) &&
                   tc_fits_int_storage(v.lithi, (v.flags & VALF_UNS) != 0, dst.storage);
        }
        if dst.storage == IS_VARINT { return lt.storage != IS_U64; }
        return tc_implicit_int(lt.storage, dst.storage);
    }

    if dst.kind == TY_FLT {
        let lt_id = tc_load_type(vt_id);
        let lt = g_ast_types[lt_id as i64];
        if lt.kind == TY_INT { return true; }
        if lt.kind != TY_FLT { return false; }
        if lt.storage == dst.storage { return true; }
        if dst.storage == FS_F64 { return true; }
        return (v.flags & (VALF_LITFLOAT | VALF_UNSIZED)) != 0 || v.ck == CK_FLT;
    }

    // Reference conversions: T& -> const T&, T& -> T?, T& -> const T?, T -> T& / const T& (if lvalue)
    if dst.kind == TY_REF {
        let dst_opt = (dst.flags & TYF_OPTIONAL) != 0;
        let dst_cq = (dst.flags & TYF_CONST) != 0;
        if vt.kind == TY_REF {
            var cur_v = vt_id;
            var src_cq = (vt.flags & TYF_CONST) != 0;
            // Peel nested non-optional refs (`Cell&&` -> `Cell&`) so `Cell&&` fits `Cell?`
            while g_ast_types[cur_v as i64].kind == TY_REF &&
                  (g_ast_types[cur_v as i64].flags & TYF_OPTIONAL) == 0 &&
                  g_ast_types[g_ast_types[cur_v as i64].sub as i64].kind == TY_REF {
                cur_v = g_ast_types[cur_v as i64].sub;
                if (g_ast_types[cur_v as i64].flags & TYF_CONST) != 0 { src_cq = true; }
            }
            let cvt = g_ast_types[cur_v as i64];
            let src_opt = (cvt.flags & TYF_OPTIONAL) != 0;
            if src_opt && !dst_opt { return false; }
            if src_cq && !dst_cq { return false; }
            if tc_top_const_eq(cvt.sub, dst.sub) { return true; }
            if g_ast_types[cvt.sub as i64].kind == TY_VARIANT &&
               g_ast_types[dst.sub as i64].kind == TY_ENUM &&
               tc_same_adt(g_ast_types[cvt.sub as i64].sub, dst.sub) {
                return true;
            }
            if g_ast_types[cvt.sub as i64].kind == TY_ENUM &&
               g_ast_types[dst.sub as i64].kind == TY_ENUM &&
               tc_same_adt(cvt.sub, dst.sub) {
                return true;
            }
            return false;
        }
        // Auto-ref of lvalue (or pointee / const value for const ref)
        if (v.flags & VALF_ISVARINT) == 0 && tc_top_const_eq(vt_id, dst.sub) {
            if vt.kind == TY_SLICE && (v.flags & (VALF_LVALUE | VALF_POINTEE | VALF_STORAGE_BRANCHES)) == 0 {
                return false;
            }
            return true;
        }
        // Varint storage lvalue -> varint& / const varint& (§3.6)
        if (v.flags & VALF_ISVARINT) != 0 &&
           g_ast_types[dst.sub as i64].kind == TY_INT &&
           g_ast_types[dst.sub as i64].storage == IS_VARINT {
            return true;
        }
        // Variant -> Enum&/Enum?
        if vt.kind == TY_VARIANT && g_ast_types[dst.sub as i64].kind == TY_ENUM &&
           tc_same_adt(vt.sub, dst.sub) {
            return true;
        }
        // Enum fixed <-> variable mode ref (`Shape` -> `Shape..&` or `const Shape..&`)
        if vt.kind == TY_ENUM && g_ast_types[dst.sub as i64].kind == TY_ENUM &&
           tc_same_adt(vt_id, dst.sub) {
            return true;
        }
        return false;
    }

    // Slice conversions: T[:] -> const T[:], array T[...] -> T[:] / const T[:]
    if dst.kind == TY_SLICE {
        let dst_cq = (dst.flags & TYF_CONST) != 0;
        if vt.kind == TY_SLICE {
            let src_cq = (vt.flags & TYF_CONST) != 0;
            if src_cq && !dst_cq { return false; }
            return tc_top_const_eq(vt.sub, dst.sub);
        }
        if vt.kind == TY_ARRAY {
            if tc_top_const_eq(vt.sub, dst.sub) { return true; }
            if (v.flags & VALF_LITELEMS) != 0 {
                let dsub = g_ast_types[dst.sub as i64];
                if dsub.kind == TY_INT && g_ast_types[vt.sub as i64].kind == TY_INT {
                    if dsub.storage == IS_VARINT { return (v.flags & VALF_UNS) == 0; }
                    return tc_fits_int_storage(v.litlo, (v.flags & VALF_UNS) != 0, dsub.storage) &&
                           tc_fits_int_storage(v.lithi, (v.flags & VALF_UNS) != 0, dsub.storage);
                }
                if dsub.kind == TY_FLT && (g_ast_types[vt.sub as i64].kind == TY_INT || g_ast_types[vt.sub as i64].kind == TY_FLT) {
                    return true;
                }
            }
            return false;
        }
        if vt.kind == TY_REF && (vt.flags & TYF_OPTIONAL) == 0 {
            let sub_t = g_ast_types[vt.sub as i64];
            if sub_t.kind == TY_ARRAY {
                let src_cq = (vt.flags & TYF_CONST) != 0;
                if src_cq && !dst_cq { return false; }
                return tc_top_const_eq(sub_t.sub, dst.sub);
            }
            if sub_t.kind == TY_SLICE {
                let src_cq = (vt.flags & TYF_CONST) != 0 || (sub_t.flags & TYF_CONST) != 0;
                if src_cq && !dst_cq { return false; }
                return tc_top_const_eq(sub_t.sub, dst.sub);
            }
        }
        return false;
    }

    // Concrete task struct -> erased `task<R...>` boxing (§async)
    if dst.kind == TY_TASK && vt.kind == TY_STRUCT && g_ast_structs[vt.sub as i64].task_join != NO_ID {
        let st_decl = g_ast_structs[vt.sub as i64];
        let jfn = g_ast_fns[st_decl.task_join as i64];
        if jfn.rets_len == dst.args_len {
            let bbase = g_tc_extra_bnds.len;
            let saved_on = g_tc_extra_on;
            let saved_base = g_tc_extra_base;
            if st_decl.generics_len > 0 && vt.args_len > 0 {
                var gi: u32 = 0;
                while gi < st_decl.generics_len && gi < vt.args_len {
                    g_tc_extra_bnds.push(TcBind {
                        name:    g_ast_gparams[(st_decl.generics_off + gi) as i64].name,
                        type_id: g_ast_type_ids[(vt.args_off + gi) as i64],
                    });
                    gi += 1;
                }
                g_tc_extra_base = bbase;
                g_tc_extra_on = true;
            }
            var ok = true;
            var ri: u32 = 0;
            while ri < dst.args_len {
                let r_src = tc_subst(g_ast_type_ids[(jfn.rets_off + ri) as i64]);
                let r_dst = g_ast_type_ids[(dst.args_off + ri) as i64];
                if !tc_type_eq(r_src, r_dst) { ok = false; break; }
                ri += 1;
            }
            g_tc_extra_base = saved_base;
            g_tc_extra_on = saved_on;
            if g_tc_extra_bnds.len > bbase { g_tc_extra_bnds.pop_n(g_tc_extra_bnds.len - bbase); }
            if ok { return true; }
        }
    }

    // Variant -> Enum (fixed or variable mode of same ADT), and Enum fixed <-> variable mode
    if dst.kind == TY_ENUM && vt.kind == TY_VARIANT {
        return tc_same_adt(vt.sub, dst_id);
    }
    if dst.kind == TY_ENUM && vt.kind == TY_ENUM && tc_same_adt(vt_id, dst_id) {
        return true;
    }

    // Array literal / growable array / slice -> array copy adaptation
    if dst.kind == TY_ARRAY && (vt.kind == TY_ARRAY || vt.kind == TY_SLICE) {
        var elem_ok = tc_top_const_eq(vt.sub, dst.sub);
        if !elem_ok && (v.flags & VALF_LITELEMS) != 0 {
            let dsub = g_ast_types[dst.sub as i64];
            if dsub.kind == TY_INT && g_ast_types[vt.sub as i64].kind == TY_INT {
                elem_ok = if dsub.storage == IS_VARINT { (v.flags & VALF_UNS) == 0 }
                          else { tc_fits_int_storage(v.litlo, (v.flags & VALF_UNS) != 0, dsub.storage) &&
                    tc_fits_int_storage(v.lithi, (v.flags & VALF_UNS) != 0, dsub.storage) };
            } else if dsub.kind == TY_FLT && (g_ast_types[vt.sub as i64].kind == TY_INT || g_ast_types[vt.sub as i64].kind == TY_FLT) {
                elem_ok = true;
            } else if dsub.kind == TY_ARRAY && g_ast_types[vt.sub as i64].kind == TY_ARRAY {
                var inner_v = tc_val_of(vt.sub);
                inner_v.flags = v.flags & (VALF_LITELEMS | VALF_UNS | VALF_LITINT | VALF_LITFLOAT);
                inner_v.litlo = v.litlo;
                inner_v.lithi = v.lithi;
                elem_ok = tc_fits_at(inner_v, dst.sub);
            }
        }
        if !elem_ok && tc_fits_at(tc_val_of(vt.sub), dst.sub) {
            elem_ok = true;
        }
        if elem_ok {
            if dst.akind == AK_FIXED {
                return vt.kind == TY_ARRAY && vt.akind == AK_FIXED && tc_array_size(vt_id) == tc_array_size(dst_id);
            }
            if dst.akind == AK_LIMITED {
                let cap = tc_array_size(dst_id);
                if cap >= 0 {
                    if (v.flags & VALF_STRLIT) != 0 && v.ival > cap { return false; }
                    if vt.kind == TY_ARRAY && vt.akind == AK_FIXED && tc_array_size(vt_id) > cap { return false; }
                }
                return true;
            }
            if dst.akind == AK_VAR {
                if dst.storage >= 0 {
                    if (v.flags & VALF_STRLIT) != 0 && !tc_fits_int_storage(v.ival, false, dst.storage) { return false; }
                    if vt.kind == TY_ARRAY && vt.akind == AK_FIXED &&
                       tc_array_size(vt_id) >= 0 && !tc_fits_int_storage(tc_array_size(vt_id), false, dst.storage) {
                        return false;
                    }
                }
                return true;
            }
            if dst.akind == AK_GROW || dst.akind == AK_GROWSHRINK {
                return true;
            }
        }
    }

    // Auto-deref when destination is a value type
    if vt.kind == TY_REF && (vt.flags & TYF_OPTIONAL) == 0 {
        let dec = tc_decay_ref(v);
        if dec.type_id != v.type_id {
            return tc_fits_at(dec, dst_id);
        }
    }

    return false;
}

// Helper: parameter-mode compatibility (in K §9.5, a non-const ref/slice
// parameter accepts a const argument and infers constness per specialization).
fn tc_fits_param(v: TcVal, pty_id: u32) -> bool, u32 {
    if tc_fits_at(v, pty_id) { return true, pty_id; }
    if pty_id != NO_ID && tc_is_ref_or_slice(pty_id) && (g_ast_types[pty_id as i64].flags & TYF_CONST) == 0 {
        let cpty = tc_const_of(pty_id);
        if tc_fits_at(v, cpty) { return true, cpty; }
    }
    return false, pty_id;
}

fn tc_is_own_local(nid: u32) -> bool {
    var cur = nid;
    while cur != NO_ID && cur < g_ast_nodes.len && g_ast_nodes[cur as i64].kind == NK_BLOCK {
        cur = g_ast_nodes[cur as i64].c;
    }
    if cur == NO_ID || cur >= g_ast_nodes.len { return false; }
    if g_ast_nodes[cur as i64].kind != NK_IDENT { return false; }
    let vid = g_tc_nsym[cur as i64];
    if vid == NO_ID || vid >= g_tc_vars.len { return false; }
    let vd = g_tc_vars[vid as i64];
    let cur_sp = tc_cur_spec();
    return (vd.flags & VF_ISGLOBAL) == 0 && cur_sp != NO_ID && vd.owner_spec == cur_sp;
}

// §4.1: A non-fixed value reaches a value destination only as an rvalue or an
// explicit copy(); an lvalue or plain reference to one is never copied implicitly.
fn tc_implicit_copy(v: TcVal, nid: u32, dt: u32) -> bool {
    if !g_tc_reachable || dt == NO_ID || v.type_id == NO_ID { return false; }
    if tc_is_ref_or_slice(dt) || g_ast_types[dt as i64].kind == TY_VOID { return false; }
    if tc_class_of(dt) == SC_FIXED { return false; }
    let vt = g_ast_types[v.type_id as i64];
    let is_pref = vt.kind == TY_REF && (vt.flags & TYF_OPTIONAL) == 0;
    let src = if is_pref { vt.sub } else { v.type_id };
    if src == NO_ID || tc_class_of(src) == SC_FIXED ||
       (g_ast_types[src as i64].kind == TY_INT && g_ast_types[src as i64].storage == IS_VARINT) {
        return false;
    }
    if (v.flags & VALF_LVALUE) == 0 && !is_pref { return false; }
    if g_tc_in_return && (v.flags & VALF_LVALUE) != 0 && !is_pref && tc_is_own_local(nid) {
        return false;
    }
    return true;
}

fn tc_implicit_copy_error(nid: u32) {
    if tc_stopped() { return; }
    var target = nid;
    if target != NO_ID && target < g_ast_nodes.len {
        let tn = g_ast_nodes[target as i64];
        if tn.kind == NK_UNARY && tn.op == TK_BITAND && tn.a != NO_ID { target = tn.a; }
    }
    let st_m = g_tc_scratch_text.len;
    let ex_sp = tc_expr_scratch(target, "value");
    let nm = tc_scratch_str(ex_sp);
    g_tc_msg.clear();
    g_tc_msg.append(nm);
    g_tc_msg.append(" is not fixed-size and is not copied implicitly (§4.1): pass copy(");
    g_tc_msg.append(nm);
    g_tc_msg.append(") for a copy, or bind it by reference");
    tc_error_node(nid, g_tc_msg[..]);
    if g_tc_scratch_text.len > st_m { g_tc_scratch_text.pop_n(g_tc_scratch_text.len - st_m); }
}

fn tc_require_copyable(v: TcVal, nid: u32, dt: u32) {
    if tc_implicit_copy(v, nid, dt) { tc_implicit_copy_error(nid); }
}

// ============================================================================
// Generic Type Inference (`InferType`)
// ============================================================================

fn tc_bind_or_match(gname: AstSpan, concrete: u32, bbase: i64) -> bool {
    var i = bbase;
    while i < g_tc_extra_bnds.len {
        if ast_span_eq(g_tc_extra_bnds[i].name, gname) {
            let bound = g_tc_extra_bnds[i].type_id;
            if tc_top_const_eq(bound, concrete) { return true; }
            if tc_fits_at(tc_val_of(concrete), bound) { return true; }
            return false;
        }
        i += 1;
    }
    let bound_ty = if tc_is_ref_or_slice(concrete) { concrete } else { tc_plain_of(concrete) };
    g_tc_extra_bnds.push(TcBind { name: gname, type_id: bound_ty });
    return true;
}

recursive fn tc_infer_type(pat_id: u32, arg_id: u32, bbase: i64) -> bool {
    if pat_id == NO_ID || arg_id == NO_ID { return true; }
    let pat = g_ast_types[pat_id as i64];
    let arg = g_ast_types[arg_id as i64];
    if pat.kind == TY_GENERIC {
        return tc_bind_or_match(pat.name, arg_id, bbase);
    }
    if pat.kind == TY_REF {
        if arg.kind == TY_REF {
            // If pat.sub is an already-bound generic of ref type (`setv<Cell&>(r: T&)`),
            // match arg_id directly against T instead of stripping the ref!
            if g_ast_types[pat.sub as i64].kind == TY_GENERIC {
                let gnm = g_ast_types[pat.sub as i64].name;
                var bi = bbase;
                while bi < g_tc_extra_bnds.len {
                    if ast_span_eq(g_tc_extra_bnds[bi].name, gnm) &&
                       g_ast_types[g_tc_extra_bnds[bi].type_id as i64].kind == TY_REF {
                        return tc_fits_at(tc_val_of(arg_id), tc_load_type(g_tc_extra_bnds[bi].type_id));
                    }
                    bi += 1;
                }
            }
            return tc_infer_type(pat.sub, arg.sub, bbase);
        }
        return tc_infer_type(pat.sub, arg_id, bbase);
    }
    if pat.kind == TY_SLICE {
        if arg.kind == TY_SLICE { return tc_infer_type(pat.sub, arg.sub, bbase); }
        if arg.kind == TY_ARRAY { return tc_infer_type(pat.sub, arg.sub, bbase); }
        if arg.kind == TY_REF {
            let sub = g_ast_types[arg.sub as i64];
            if sub.kind == TY_SLICE || sub.kind == TY_ARRAY {
                return tc_infer_type(pat.sub, sub.sub, bbase);
            }
        }
        return false;
    }
    if pat.kind == TY_ARRAY {
        if arg.kind != TY_ARRAY { return false; }
        return tc_infer_type(pat.sub, arg.sub, bbase);
    }
    if pat.kind == TY_STRUCT {
        var cur = arg_id;
        if arg.kind == TY_REF { cur = arg.sub; }
        let at = g_ast_types[cur as i64];
        if at.kind != TY_STRUCT || at.sub != pat.sub || at.args_len != pat.args_len { return false; }
        var i: u32 = 0;
        while i < pat.args_len {
            if !tc_infer_type(g_ast_type_ids[(pat.args_off + i) as i64],
                              g_ast_type_ids[(at.args_off + i) as i64], bbase) {
                return false;
            }
            i += 1;
        }
        return true;
    }
    if pat.kind == TY_ENUM {
        var cur = arg_id;
        if arg.kind == TY_REF { cur = arg.sub; }
        if g_ast_types[cur as i64].kind == TY_VARIANT { cur = g_ast_types[cur as i64].sub; }
        let at = g_ast_types[cur as i64];
        if at.kind != TY_ENUM || at.sub != pat.sub || at.args_len != pat.args_len { return false; }
        var i: u32 = 0;
        while i < pat.args_len {
            if !tc_infer_type(g_ast_type_ids[(pat.args_off + i) as i64],
                              g_ast_type_ids[(at.args_off + i) as i64], bbase) {
                return false;
            }
            i += 1;
        }
        return true;
    }
    if pat.kind == TY_VARIANT {
        var cur = arg_id;
        if arg.kind == TY_REF { cur = arg.sub; }
        let at = g_ast_types[cur as i64];
        if at.kind != TY_VARIANT || at.variant_idx != pat.variant_idx { return false; }
        return tc_infer_type(pat.sub, at.sub, bbase);
    }
    if pat.kind == TY_TASK {
        var cur = arg_id;
        if arg.kind == TY_REF { cur = arg.sub; }
        let at = g_ast_types[cur as i64];
        if at.kind == TY_TASK {
            if at.args_len != pat.args_len { return false; }
            var i: u32 = 0;
            while i < pat.args_len {
                if !tc_infer_type(g_ast_type_ids[(pat.args_off + i) as i64],
                                  g_ast_type_ids[(at.args_off + i) as i64], bbase) {
                    return false;
                }
                i += 1;
            }
            return true;
        }
        if at.kind == TY_STRUCT && g_ast_structs[at.sub as i64].task_join != NO_ID {
            let st_decl = g_ast_structs[at.sub as i64];
            let jfn = g_ast_fns[st_decl.task_join as i64];
            if jfn.rets_len != pat.args_len { return false; }
            var i: u32 = 0;
            while i < pat.args_len {
                var rty = g_ast_type_ids[(jfn.rets_off + i) as i64];
                if st_decl.generics_len > 0 && at.args_len > 0 {
                    let s_mark = g_tc_extra_bnds.len;
                    let saved_on = g_tc_extra_on;
                    let saved_base = g_tc_extra_base;
                    var gi: u32 = 0;
                    while gi < st_decl.generics_len && gi < at.args_len {
                        g_tc_extra_bnds.push(TcBind {
                            name:    g_ast_gparams[(st_decl.generics_off + gi) as i64].name,
                            type_id: g_ast_type_ids[(at.args_off + gi) as i64],
                        });
                        gi += 1;
                    }
                    g_tc_extra_base = s_mark;
                    g_tc_extra_on = true;
                    rty = tc_subst(rty);
                    g_tc_extra_on = saved_on;
                    g_tc_extra_base = saved_base;
                    if g_tc_extra_bnds.len > s_mark { g_tc_extra_bnds.pop_n(g_tc_extra_bnds.len - s_mark); }
                    if tc_stopped() { return false; }
                }
                if !tc_infer_type(g_ast_type_ids[(pat.args_off + i) as i64], rty, bbase) {
                    return false;
                }
                i += 1;
            }
            return true;
        }
        return false;
    }
    if pat.kind == TY_CALLABLE {
        var cur = arg_id;
        if arg.kind == TY_REF { cur = arg.sub; }
        let at = g_ast_types[cur as i64];
        if at.kind != TY_CALLABLE { return false; }
        if ((pat.flags & TYF_CALLABLE_INLINE) != 0) != ((at.flags & TYF_CALLABLE_INLINE) != 0) { return false; }
        if pat.args_len != at.args_len || pat.rets_len != at.rets_len { return false; }
        var i: u32 = 0;
        while i < pat.args_len {
            if !tc_infer_type(g_ast_type_ids[(pat.args_off + i) as i64],
                              g_ast_type_ids[(at.args_off + i) as i64], bbase) {
                return false;
            }
            i += 1;
        }
        i = 0;
        while i < pat.rets_len {
            if !tc_infer_type(g_ast_type_ids[(pat.rets_off + i) as i64],
                              g_ast_type_ids[(at.rets_off + i) as i64], bbase) {
                return false;
            }
            i += 1;
        }
        return true;
    }
    return true;
}

// ============================================================================
// Core Lifetime & Provenance Checks (§9.2)
// ============================================================================

fn tc_check_outlives(at: u32, src_roots: TcRoots, dst_depth: i32, what: const u8[:],
                     vid: u32 = NO_ID, tid: u32 = NO_ID) {
    if !g_tc_reachable || tc_stopped() { return; }
    let n = src_roots.len as i64;
    var i: i64 = 0;
    while i < n {
        let a = tc_roots_get(src_roots, i);
        if a.root != ROOT_STATIC && tc_root_depth(a.root) > dst_depth {
            let rvd = g_tc_vars[a.root as i64];
            if (rvd.flags & VF_ISPARAM) != 0 && tc_is_ref_or_slice(rvd.type_id) &&
               rvd.owner_spec == tc_cur_spec() {
                i += 1;
                continue;
            }
            g_tc_msg.clear();
            if vid != NO_ID && vid < g_tc_vars.len {
                g_tc_msg.append("binding ");
                g_tc_msg.append(ast_str(g_tc_vars[vid as i64].name));
                g_tc_msg.append(" to ");
                if tid != NO_ID && g_ast_types[tid as i64].kind == TY_SLICE {
                    g_tc_msg.append("a slice");
                } else if tid != NO_ID && g_ast_types[tid as i64].kind == TY_REF {
                    g_tc_msg.append("a reference");
                } else {
                    g_tc_msg.append("a value holding references");
                }
                g_tc_msg.append(" rooted at ");
                if tc_is_temp(a.root) {
                    g_tc_msg.append("a temporary, which does not outlive it (§9.2): a temporary lasts until the end of its statement, so bind it to a variable of its own first");
                } else {
                    g_tc_msg.append(ast_str(g_tc_vars[a.root as i64].name));
                    g_tc_msg.append(", which does not outlive it (§9.2)");
                }
            } else {
                g_tc_msg.append(what);
                g_tc_msg.append(" does not live long enough: rooted at ");
                g_tc_msg.append(ast_str(g_tc_vars[a.root as i64].name));
            }
            tc_error_node(at, g_tc_msg[..]);
            return;
        }
        i += 1;
    }
}

fn tc_note_loop_fact(vid: u32) {
    if g_tc_loop_passes.len == 0 || vid == NO_ID || vid == ROOT_STATIC || vid >= g_tc_vars.len { return; }
    let vd = g_tc_vars[vid as i64];
    let is_ext = (vd.flags & VF_ISGLOBAL) != 0 || vd.type_id == NO_ID;
    let vdepth = vd.depth;
    var i = g_tc_loop_passes.len - 1;
    while i >= 0 {
        if is_ext || vdepth <= g_tc_loop_passes[i].scope_depth {
            g_tc_loop_passes[i].changed = true;
        }
        i -= 1;
    }
}

fn tc_record_var_ref_bind(vid: u32, prov: TcProv) {
    if vid == NO_ID || vid == ROOT_STATIC { return; }
    let vd = g_tc_vars[vid as i64];
    let fl = vd.flags;
    let vty = vd.type_id;
    let is_cq = vty != NO_ID && (g_ast_types[vty as i64].flags & TYF_CONST) != 0;
    if (fl & VF_REFROOTKNOWN) == 0 {
        var bp = prov;
        if !tc_carries_pool(vty) { bp.ru_mode = RU_NONE; }
        if is_cq { bp.flags = bp.flags & (~PRVF_WRITABLE); }
        g_tc_vars[vid as i64].ref_prov = bp;
        g_tc_vars[vid as i64].flags = fl | VF_REFROOTKNOWN;
        tc_note_loop_fact(vid);
        if (fl & (VF_ISGLOBAL | VF_POOLCLASS)) == 0 && vd.owner_spec != NO_ID && vd.owner_spec != tc_cur_spec() { g_tc_cycle_changed = true; }
    } else {
        var rp = vd.ref_prov;
        let old_fl = rp.flags;
        let added = tc_roots_add(rp.roots, prov.roots);
        if (prov.flags & PRVF_WRITABLE) == 0 || is_cq {
            rp.flags = rp.flags & (~PRVF_WRITABLE);
        }
        if (prov.flags & PRVF_BYTEVIEW) != 0 {
            rp.flags = rp.flags | PRVF_BYTEVIEW;
        }
        if (prov.flags & PRVF_FRESHVIEW) != 0 {
            rp.flags = rp.flags | PRVF_FRESHVIEW;
        }
        g_tc_vars[vid as i64].ref_prov = rp;
        if added || rp.flags != old_fl {
            tc_note_loop_fact(vid);
            if (fl & (VF_ISGLOBAL | VF_POOLCLASS)) == 0 && vd.owner_spec != NO_ID && vd.owner_spec != tc_cur_spec() { g_tc_cycle_changed = true; }
        }
    }
}
