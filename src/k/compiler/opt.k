// Pure-K self-hosted compiler — optimizer (Milestone 3A):
// Function inlining, constant folding & propagation, base-case inlining,
// min/max chain reassociation, accumulator tail-recursion elimination, and
// loop shaping (`src/optimize.h`, `optimize_basecase.h`, `optimize_reassoc.h`,
// `optimize_tre.h`, `optimize_loops.h`).
//
// Performance & §7.8 safety design:
// - Dense parallel arrays indexed by VarId / FnSpecId / NodeId replace every
//   C++ `unordered_map` (`facts`, `consts`, `inlineinfo`) with O(1) indexing.
// - Epoch-stamped O(1) remap tables (`g_inl_gen`, `g_inl_vmap_*`, `g_inl_subst_*`,
//   `g_inl_outer_*`) eliminate per-inline hash tables and zero-clear overhead.
// - All recursive walks use stack-disciplined global scratch buffers (zero
//   local resizable arrays inside recursive functions, §7.8).

import strutil;
import .token;
import .ast;
import .dump;
import .builtins;
import .program;
import .tc_state;
import .tc_types;
import .tc_check;

// ============================================================================
// Constants & Data Structures
// ============================================================================

const OPT_LOOPNCU:  i32 = 4;
const OPT_ONCEMAX:  i32 = 200;
const OPT_MAXNEST:  i32 = 64;
const OPT_MAXSTRIP: i64 = 16;
const OPT_MAXBODY:  i32 = 300;

const OIF_NOINLINE:    u8 = 1;
const OIF_CINLINABLE:  u8 = 2;
const OIF_NESTEDCALLS: u8 = 4;

const LOC_ANY:      u8 = 0;
const LOC_HOLDSOUT: u8 = 1;
const LOC_OUT:      u8 = 2;

struct OptInlineInfo {
    nodecount: i32 = 0,
    nest:      i32 = 0,
    flags:     u8  = 0, // OIF_*
}

// Optimizer configuration & stats
var g_opt_nc:           i32  = 0;
var g_opt_ncu:          i32  = 0;
var g_opt_caninline:    bool = false;
var g_opt_aggressive:   bool = false;
var g_opt_debug:        bool = false;
var g_opt_curspec:      u32  = NO_ID;
var g_opt_inlined:      i32  = 0;
var g_opt_basecases:    i32  = 0;
var g_opt_folded:       i32  = 0;
var g_opt_propagated:   i32  = 0;
var g_opt_tailloops:    i32  = 0;
var g_opt_reassociated: i32  = 0;

// Walk context
var g_opt_depth:       i32  = 0;
var g_opt_loopdepth:   i32  = 0;
var g_opt_colddepth:   i32  = 0;
var g_opt_branchdepth: i32  = 0;
var g_opt_deferonce:   bool = false;
var g_opt_viewed:      u32  = NO_ID;

// Dense per-VarId tables
var g_opt_writes: u32[>..<] = [];
var g_opt_addrof: u32[>..<] = [];
var g_opt_consts: u32[>..<] = []; // NodeId of literal, or NO_ID

// Dense per-FnSpecId tables
var g_opt_info:        OptInlineInfo[>..<] = [];
var g_opt_postorder:   u32[>..<]           = [];
var g_opt_deferred:    u32[>..<]           = [];
var g_opt_loopnodes:   u32[>..<]           = [];
var g_opt_sole_caller: u32[>..<]           = [];
var g_opt_self_rec:    u8[>..<]            = [];
var g_opt_reach_cur:   u32                 = NO_ID;
const OPT_MULTI_CALLER: u32 = NO_ID - 1;

// Loop-shaping outputs (dense per ForLoop / While NodeId, consumed by CodeGen)
var g_opt_stripk:      i32[>..<] = [];
var g_opt_sumred:      u8[>..<]  = [];
var g_opt_countdown:   u8[>..<]  = [];
var g_opt_lanemod_off: u32[>..<] = [];
var g_opt_lanemod_len: u32[>..<] = [];
var g_opt_lanemods:    u32[>..<] = [];

// Epoch-stamped O(1) Inliner tables
var g_inl_gen:           u32       = 1;
var g_inl_src:           u32       = NO_ID;
var g_inl_dst:           u32       = NO_ID;
var g_inl_keepcaptured:  bool      = false;
var g_inl_atsite:        bool      = false;
var g_inl_site_fileidx:  i32       = 0;
var g_inl_site_line:     u32       = 0;
var g_inl_site_col:      u32       = 0;
var g_inl_vmap_gen:      u32[>..<] = [];
var g_inl_vmap:          u32[>..<] = [];
var g_inl_subst_gen:     u32[>..<] = [];
var g_inl_subst:         u32[>..<] = [];
var g_inl_outer_gen:     u32[>..<] = [];
var g_inl_outer:         u32[>..<] = [];
var g_inl_remapped_from: u32[>..<] = [];
var g_inl_remapped_to:   u32[>..<] = [];
var g_inl_nested_from:   u32[>..<] = [];
var g_inl_nested_to:     u32[>..<] = [];

// Base-case inliner state (one active spec at a time)
var g_bc_spec:    u32       = NO_ID;
var g_bc_cond:    u32       = NO_ID;
var g_bc_expr:    u32       = NO_ID;
var g_bc_not:     bool      = false;
var g_bc_guarded: bool      = false;
var g_bc_stmts:   u32[>..<] = [];

// Reassociator cached carried-var stamp per loop node
var g_ra_loop_nid:  u32       = NO_ID;
var g_ra_gen:       u32       = 1;
var g_ra_carr_gen:  u32[>..<] = [];
var g_ra_writ_gen:  u32[>..<] = [];
var g_ra_loc_gen:   u32[>..<] = [];
var g_ra_writ_list: u32[>..<] = [];

// Global §7.8 scratch stacks
var g_opt_tmp_nodes:     u32[>..<]          = [];
var g_opt_tmp_nodes2:    u32[>..<]          = [];
var g_opt_tmp_inits:     AstFieldInit[>..<] = [];
var g_opt_tmp_arms:      AstMatchArm[>..<]  = [];
var g_opt_tmp_arm_b:     u32[>..<]          = [];
var g_opt_tmp_arm_ro:    u32[>..<]          = [];
var g_opt_tmp_arm_rl:    u32[>..<]          = [];
var g_opt_tmp_pitems:    AstPatItem[>..<]   = [];
var g_opt_tmp_vars:      u32[>..<]          = [];
var g_opt_tmp_dep:       i32[>..<]          = [];
var g_opt_tmp_calls:     u32[>..<]          = [];
var g_opt_tmp_refs:      u32[>..<]          = [];
var g_opt_tmp_ord:       i64[>..<]          = [];
var g_opt_tmp_cs:        i64[>..<]          = [];
var g_opt_bc_bound_gen:  u32                = 1;
var g_opt_bc_bound:      u32[>..<]          = [];
var g_opt_tre_bound_gen: u32                = 1;
var g_opt_tre_bgen:      u32[>..<]          = [];
var g_opt_tre_bval:      u32[>..<]          = [];
var g_opt_tre_ret:       u32[>..<]          = [];
var g_opt_tre_call:      u32[>..<]          = [];
var g_opt_tre_e:         u32[>..<]          = [];
var g_opt_tre_op:        u8[>..<]           = [];
var g_opt_tre_rb_p:      u32[>..<]          = [];
var g_opt_tre_rb_v:      u32[>..<]          = [];
var g_opt_tre_tmps:      u32[>..<]          = [];
var g_opt_ls_ibs:        u32[>..<]          = [];
var g_opt_ls_mods:       u32[>..<]          = [];

// ============================================================================
// Reset & Table Sizing
// ============================================================================

fn opt_reset() {
    g_opt_nc = 0;
    g_opt_ncu = 0;
    g_opt_caninline = false;
    g_opt_debug = false;
    g_opt_aggressive = false;
    g_opt_curspec = NO_ID;
    g_opt_inlined = 0;
    g_opt_basecases = 0;
    g_opt_folded = 0;
    g_opt_propagated = 0;
    g_opt_tailloops = 0;
    g_opt_reassociated = 0;
    g_opt_depth = 0;
    g_opt_loopdepth = 0;
    g_opt_colddepth = 0;
    g_opt_branchdepth = 0;
    g_opt_deferonce = false;
    g_opt_viewed = NO_ID;
    g_opt_writes.clear();
    g_opt_addrof.clear();
    g_opt_consts.clear();
    g_opt_info.clear();
    g_opt_postorder.clear();
    g_opt_deferred.clear();
    g_opt_loopnodes.clear();
    g_opt_sole_caller.clear();
    g_opt_self_rec.clear();
    g_opt_reach_cur = NO_ID;
    g_opt_stripk.clear();
    g_opt_sumred.clear();
    g_opt_countdown.clear();
    g_opt_lanemod_off.clear();
    g_opt_lanemod_len.clear();
    g_opt_lanemods.clear();
    g_inl_gen = 1;
    g_inl_vmap_gen.clear();
    g_inl_vmap.clear();
    g_inl_subst_gen.clear();
    g_inl_subst.clear();
    g_inl_outer_gen.clear();
    g_inl_outer.clear();
    g_inl_remapped_from.clear();
    g_inl_remapped_to.clear();
    g_inl_nested_from.clear();
    g_inl_nested_to.clear();
    g_bc_spec = NO_ID;
    g_bc_cond = NO_ID;
    g_bc_expr = NO_ID;
    g_bc_not = false;
    g_bc_guarded = false;
    g_bc_stmts.clear();
    g_ra_loop_nid = NO_ID;
    g_ra_gen = 1;
    g_ra_carr_gen.clear();
    g_ra_writ_gen.clear();
    g_ra_loc_gen.clear();
    g_ra_writ_list.clear();
    g_opt_tmp_nodes.clear();
    g_opt_tmp_nodes2.clear();
    g_opt_tmp_inits.clear();
    g_opt_tmp_arms.clear();
    g_opt_tmp_arm_b.clear();
    g_opt_tmp_arm_ro.clear();
    g_opt_tmp_arm_rl.clear();
    g_opt_tmp_pitems.clear();
    g_opt_tmp_vars.clear();
    g_opt_tmp_dep.clear();
    g_opt_tmp_calls.clear();
    g_opt_tmp_refs.clear();
    g_opt_tmp_ord.clear();
    g_opt_tmp_cs.clear();
    g_opt_bc_bound_gen = 1;
    g_opt_bc_bound.clear();
    g_opt_tre_bound_gen = 1;
    g_opt_tre_bgen.clear();
    g_opt_tre_bval.clear();
    g_opt_tre_ret.clear();
    g_opt_tre_call.clear();
    g_opt_tre_e.clear();
    g_opt_tre_op.clear();
    g_opt_tre_rb_p.clear();
    g_opt_tre_rb_v.clear();
    g_opt_tre_tmps.clear();
    g_opt_ls_ibs.clear();
    g_opt_ls_mods.clear();
}

fn opt_ensure_var_tables() {
    let n = g_tc_vars.len;
    while g_opt_writes.len < n { g_opt_writes.push(0); }
    while g_opt_addrof.len < n { g_opt_addrof.push(0); }
    while g_opt_consts.len < n { g_opt_consts.push(NO_ID); }
    while g_inl_vmap_gen.len < n { g_inl_vmap_gen.push(0); }
    while g_inl_vmap.len < n { g_inl_vmap.push(NO_ID); }
    while g_inl_subst_gen.len < n { g_inl_subst_gen.push(0); }
    while g_inl_subst.len < n { g_inl_subst.push(NO_ID); }
    while g_inl_outer_gen.len < n { g_inl_outer_gen.push(0); }
    while g_inl_outer.len < n { g_inl_outer.push(NO_ID); }
    while g_ra_carr_gen.len < n { g_ra_carr_gen.push(0); }
    while g_ra_writ_gen.len < n { g_ra_writ_gen.push(0); }
    while g_ra_loc_gen.len < n { g_ra_loc_gen.push(0); }
    while g_opt_bc_bound.len < n { g_opt_bc_bound.push(0); }
    while g_opt_tre_bgen.len < n { g_opt_tre_bgen.push(0); }
    while g_opt_tre_bval.len < n { g_opt_tre_bval.push(NO_ID); }
}

fn opt_ensure_spec_tables() {
    let n = g_tc_specs.len;
    while g_opt_info.len < n { g_opt_info.push(OptInlineInfo {}); }
}

fn opt_ensure_shape_tables() {
    let n = g_ast_nodes.len;
    // g_opt_stripk / g_opt_lanemod_{off,len} are grown lazily only when a strip-mined
    // loop is actually found (saving ~30 MB on programs without SIMD strip loops).
    while g_opt_sumred.len < n { g_opt_sumred.push(0); }
    while g_opt_countdown.len < n { g_opt_countdown.push(0); }
}

fn opt_release_scratch() {
    g_opt_wrap_map.clear();
}

// ============================================================================
// Small Predicates & Node Builders
// ============================================================================

fn opt_is_stdlib_file(fileidx: i32) -> bool {
    if fileidx < 0 || fileidx >= g_prog_files.len { return false; }
    let pk = g_prog_files[fileidx as i64].pkg;
    return pk >= 0 && pk < g_prog_pkgs.len && g_prog_pkgs[pk as i64].is_stdlib;
}

fn opt_is_f32(tid: u32) -> bool {
    return tid != NO_ID && g_ast_types[tid as i64].kind == TY_FLT &&
           g_ast_types[tid as i64].storage == FS_F32;
}

fn opt_scalar_type(tid: u32) -> bool {
    if tid == NO_ID { return false; }
    let t = g_ast_types[tid as i64];
    return t.kind == TY_BOOL || t.kind == TY_FLT || (t.kind == TY_INT && t.storage != IS_VARINT);
}

fn opt_unwritten(vid: u32) -> bool {
    if vid == NO_ID || vid >= g_tc_vars.len { return false; }
    if !opt_scalar_type(g_tc_vars[vid as i64].type_id) { return false; }
    if vid >= g_opt_writes.len { return true; }
    return g_opt_writes[vid as i64] == 0 && g_opt_addrof[vid as i64] == 0;
}

fn opt_is_lit(nid: u32) -> bool {
    if nid == NO_ID { return false; }
    let k = g_ast_nodes[nid as i64].kind;
    return k == NK_INTLIT || k == NK_FLTLIT || k == NK_BOOLLIT;
}

recursive fn opt_same_type(a: u32, b: u32) -> bool {
    if a == b { return true; }
    if a == NO_ID || b == NO_ID { return false; }
    let ta = g_ast_types[a as i64];
    let tb = g_ast_types[b as i64];
    if ta.kind != tb.kind { return false; }
    if ta.kind == TY_INT { return ta.storage == tb.storage; }
    if ta.kind == TY_FLT { return ta.storage == tb.storage; }
    if ta.kind == TY_BOOL || ta.kind == TY_VOID { return true; }
    if ta.kind == TY_SLICE {
        return (ta.flags & TYF_CONST) == (tb.flags & TYF_CONST) && opt_same_type(ta.sub, tb.sub);
    }
    if ta.kind == TY_REF {
        return (ta.flags & (TYF_CONST | TYF_OPTIONAL)) == (tb.flags & (TYF_CONST | TYF_OPTIONAL)) &&
               ta.storage == tb.storage && opt_same_type(ta.sub, tb.sub);
    }
    if ta.kind == TY_ARRAY {
        return ta.akind == tb.akind && tc_array_size(a) == tc_array_size(b) && opt_same_type(ta.sub, tb.sub);
    }
    return tc_top_const_eq(a, b);
}

fn opt_int_type_of(nid: u32) -> u32 {
    let tid = tc_get_node_ty(nid);
    if tid == NO_ID { return NO_ID; }
    let t = g_ast_types[tid as i64];
    if t.kind == TY_INT && t.storage != IS_VARINT { return tid; }
    return NO_ID;
}

fn opt_jumps(st: u32) -> bool {
    if st == NO_ID { return false; }
    let k = g_ast_nodes[st as i64].kind;
    if k == NK_RETURN || k == NK_BREAK || k == NK_CONTINUE { return true; }
    if k == NK_CALL {
        let bi = if st < g_tc_nbi.len { g_tc_nbi[st as i64] } else { B_NONE };
        return bi == B_ABORT || bi == B_EXIT;
    }
    return false;
}

fn opt_leaves(nid: u32) -> bool {
    if nid == NO_ID { return false; }
    let n = g_ast_nodes[nid as i64];
    if n.kind != NK_BLOCK || n.c != NO_ID || n.b == 0 { return false; }
    let last = g_ast_node_ids[(n.a + n.b - 1) as i64];
    return opt_jumps(last) && g_ast_nodes[last as i64].kind != NK_CONTINUE;
}

fn opt_has_cinfo(nid: u32) -> bool {
    return nid != NO_ID && nid < g_tc_nflags.len &&
           (g_tc_nflags[nid as i64] & TCNF_HAS_CINFO) != 0 &&
           g_tc_naux[nid as i64] < (g_tc_calls.len as u32);
}

fn opt_spec_needs(spec_id: u32, target_spec: u32) -> bool {
    var i: i64 = 0;
    while i < g_tc_needs.len {
        let nd = g_tc_needs[i];
        if nd.spec_id == spec_id && nd.target_spec == target_spec { return true; }
        i += 1;
    }
    return false;
}

fn opt_new_int(at: u32, v: i64) -> u32 {
    let an = g_ast_nodes[at as i64];
    let tid = tc_get_node_ty(at);
    let uns = v < 0 && tid != NO_ID && g_ast_types[tid as i64].kind == TY_INT &&
              g_ast_types[tid as i64].storage == IS_U64;
    let iidx = g_ast_i64s.len as u32;
    g_ast_i64s.push(v);
    let nid = ast_new_node(AstNode {
        kind:    NK_INTLIT,
        flags:   if uns { NF_FLAG0 } else { 0 },
        fileidx: an.fileidx,
        line:    an.line,
        col:     an.col,
        a:       iidx,
    });
    tc_ensure_node_tables();
    tc_set_node_ty(nid, tid);
    g_opt_folded += 1;
    return nid;
}

fn opt_new_flt(at: u32, v: f64) -> u32 {
    let an = g_ast_nodes[at as i64];
    let tid = tc_get_node_ty(at);
    let fidx = g_ast_f64s.len as u32;
    g_ast_f64s.push(v);
    let nid = ast_new_node(AstNode {
        kind:    NK_FLTLIT,
        fileidx: an.fileidx,
        line:    an.line,
        col:     an.col,
        a:       fidx,
    });
    tc_ensure_node_tables();
    tc_set_node_ty(nid, tid);
    g_opt_folded += 1;
    return nid;
}

fn opt_new_bool(at: u32, v: bool) -> u32 {
    let an = g_ast_nodes[at as i64];
    let tid = tc_get_node_ty(at);
    let nid = ast_new_node(AstNode {
        kind:    NK_BOOLLIT,
        flags:   if v { NF_FLAG0 } else { 0 },
        fileidx: an.fileidx,
        line:    an.line,
        col:     an.col,
    });
    tc_ensure_node_tables();
    tc_set_node_ty(nid, if tid != NO_ID { tid } else { g_tc_prim_bool });
    g_opt_folded += 1;
    return nid;
}

fn opt_empty_block(at: u32) -> u32 {
    let an = g_ast_nodes[at as i64];
    let nid = ast_new_node(AstNode {
        kind:    NK_BLOCK,
        fileidx: an.fileidx,
        line:    an.line,
        col:     an.col,
        a:       0,
        b:       0,
        c:       NO_ID,
    });
    tc_ensure_node_tables();
    tc_set_node_ty(nid, g_tc_prim_void);
    return nid;
}

fn opt_clone_lit(lit: u32, usetype: u32) -> u32 {
    let ln = g_ast_nodes[lit as i64];
    let ltid = tc_get_node_ty(lit);
    let dst_ty = if usetype != NO_ID { usetype } else { ltid };
    if ln.kind == NK_INTLIT {
        let it = if usetype != NO_ID && g_ast_types[usetype as i64].kind == TY_INT {
            g_ast_types[usetype as i64].storage
        } else {
            IS_I64
        };
        let orig_v = g_ast_i64s[ln.a as i64];
        let orig_uns = (ln.flags & NF_FLAG0) != 0;
        var v = orig_v;
        var uns = orig_uns;
        var txt = ln.text;
        if it != IS_VARINT && !orig_uns {
            v = tc_wrap_storage(orig_v, it);
            if v != orig_v { txt = AstSpan {}; }
            uns = it == IS_U64 && v < 0;
        }
        let iidx = g_ast_i64s.len as u32;
        g_ast_i64s.push(v);
        let nid = ast_new_node(AstNode {
            kind:    NK_INTLIT,
            flags:   if uns { NF_FLAG0 } else { 0 },
            fileidx: ln.fileidx,
            line:    ln.line,
            col:     ln.col,
            a:       iidx,
            text:    txt,
        });
        tc_ensure_node_tables();
        tc_set_node_ty(nid, dst_ty);
        return nid;
    }
    if ln.kind == NK_FLTLIT {
        let orig_f = g_ast_f64s[ln.a as i64];
        let v: f64 = if opt_is_f32(ltid) { orig_f as f32 } else { orig_f };
        let fidx = g_ast_f64s.len as u32;
        g_ast_f64s.push(v);
        let nid = ast_new_node(AstNode {
            kind:    NK_FLTLIT,
            fileidx: ln.fileidx,
            line:    ln.line,
            col:     ln.col,
            a:       fidx,
            text:    ln.text,
        });
        tc_ensure_node_tables();
        tc_set_node_ty(nid, dst_ty);
        return nid;
    }
    let nid = ast_new_node(AstNode {
        kind:    NK_BOOLLIT,
        flags:   ln.flags,
        fileidx: ln.fileidx,
        line:    ln.line,
        col:     ln.col,
    });
    tc_ensure_node_tables();
    tc_set_node_ty(nid, dst_ty);
    return nid;
}

// ============================================================================
// Integer Folding (`FoldIntOp`, `src/ast.h:180-225`)
// ============================================================================

fn opt_int_bits(s: i8) -> u64 {
    if s == IS_I8 || s == IS_U8 { return 8; }
    if s == IS_I16 || s == IS_U16 { return 16; }
    if s == IS_I32 || s == IS_U32 { return 32; }
    return 64;
}

fn opt_euclid_mod(a: i64, b: i64) -> i64 {
    if b == -1 { return 0; }
    return a % b;
}

fn opt_fold_int_op(op: u8, la: i64, rb: i64, s: i8) -> bool, i64 {
    let bits = opt_int_bits(s);
    if ast_int_is_unsigned(s) {
        let a = la as u64;
        let b = rb as u64;
        let mask: u64 = if bits == 64 { 0xFFFFFFFFFFFFFFFF } else { ((1 as u64) << bits) - 1 };
        let sh = b & (bits - 1);
        var r: u64 = 0;
        if op == TK_PLUS { r = a + b; }
        else if op == TK_MINUS { r = a - b; }
        else if op == TK_MUL { r = a * b; }
        else if op == TK_DIV { if b == 0 { return false, 0; } r = a / b; }
        else if op == TK_MOD { if b == 0 { return false, 0; } r = a % b; }
        else if op == TK_BITAND { r = a & b; }
        else if op == TK_BITOR { r = a | b; }
        else if op == TK_XOR { r = a ^ b; }
        else if op == TK_SHL { r = a << sh; }
        else if op == TK_SHR { r = (a & mask) >> sh; }
        else { return false, 0; }
        return true, tc_wrap_storage(r as i64, s);
    }
    let min64: i64 = (((1 as u64) << 63) as i64);
    let max64: i64 = ((((1 as u64) << 63) - 1) as i64);
    var r: i64 = 0;
    if op == TK_PLUS {
        if (rb > 0 && la > max64 - rb) || (rb < 0 && la < min64 - rb) { return false, 0; }
        r = la + rb;
    } else if op == TK_MINUS {
        if (rb < 0 && la > max64 + rb) || (rb > 0 && la < min64 + rb) { return false, 0; }
        r = la - rb;
    } else if op == TK_MUL {
        if la != 0 && rb != 0 {
            if (la == min64 && rb == -1) || (rb == min64 && la == -1) { return false, 0; }
            let prod = ((la as u64) * (rb as u64)) as i64;
            if prod / la != rb { return false, 0; }
            r = prod;
        } else {
            r = 0;
        }
    } else if op == TK_DIV {
        if rb == 0 || (la == min64 && rb == -1) { return false, 0; }
        r = la / rb;
    } else if op == TK_MOD {
        if rb == 0 { return false, 0; }
        r = opt_euclid_mod(la, rb);
    } else if op == TK_BITAND {
        r = la & rb;
    } else if op == TK_BITOR {
        r = la | rb;
    } else if op == TK_XOR {
        r = la ^ rb;
    } else if op == TK_SHL {
        let sh = (rb as u64) & (bits - 1);
        return true, tc_wrap_storage(((la as u64) << sh) as i64, s);
    } else if op == TK_SHR {
        let sh = (rb as u64) & (bits - 1);
        r = la >> (sh as i64);
    } else {
        return false, 0;
    }
    if !tc_fits_int_storage(r, false, s) { return false, 0; }
    return true, r;
}

// ============================================================================
// Hooked Format Overload Helpers & Path Predicates
// ============================================================================

fn opt_hooked(call_nid: u32, k: i64) -> bool {
    if !opt_has_cinfo(call_nid) { return false; }
    let bi = if call_nid < g_tc_nbi.len { g_tc_nbi[call_nid as i64] } else { B_NONE };
    let first: i64 = if bi == B_FORMAT { 1 } else { 0 };
    if k < first || k - first >= 64 { return false; }
    let ci = g_tc_calls[g_tc_naux[call_nid as i64] as i64];
    let bit: u64 = (1 as u64) << ((k - first) as u64);
    return (ci.fmt_hook_mask & bit) != 0;
}

fn opt_hooked_byref(call_nid: u32, k: i64) -> bool {
    if !opt_has_cinfo(call_nid) { return false; }
    let bi = if call_nid < g_tc_nbi.len { g_tc_nbi[call_nid as i64] } else { B_NONE };
    let first: i64 = if bi == B_FORMAT { 1 } else { 0 };
    if k < first || k - first >= 64 { return false; }
    let ci = g_tc_calls[g_tc_naux[call_nid as i64] as i64];
    let bit: u64 = (1 as u64) << ((k - first) as u64);
    return (ci.fmt_byref_mask & bit) != 0;
}

fn opt_dot_is_field(nid: u32) -> bool {
    if nid == NO_ID || g_ast_nodes[nid as i64].kind != NK_DOT { return false; }
    if (g_tc_nflags[nid as i64] & TCNF_VARIANT_CONST) != 0 { return false; }
    if nid < g_tc_nbi.len && g_tc_nbi[nid as i64] != B_NONE { return false; }
    return g_tc_nsym[nid as i64] != NO_ID;
}

fn opt_is_path(nid: u32) -> bool {
    if nid == NO_ID { return false; }
    var cur = nid;
    let n = g_ast_nodes[cur as i64];
    if n.kind == NK_UNARY && n.op == TK_BITAND && n.a != NO_ID {
        let ct = tc_get_node_ty(n.a);
        if ct != NO_ID && g_ast_types[ct as i64].kind != TY_REF {
            cur = n.a;
        }
    }
    let k = g_ast_nodes[cur as i64].kind;
    if k == NK_IDENT || k == NK_INDEX { return true; }
    if k == NK_DOT { return opt_dot_is_field(cur); }
    return false;
}

fn opt_names_storage(nid: u32) -> bool {
    if !opt_is_path(nid) { return false; }
    var cur = nid;
    while cur != NO_ID && g_ast_nodes[cur as i64].kind == NK_UNARY && g_ast_nodes[cur as i64].op == TK_BITAND {
        cur = g_ast_nodes[cur as i64].a;
    }
    let tid = tc_get_node_ty(cur);
    if tid == NO_ID { return false; }
    let tk = g_ast_types[tid as i64].kind;
    return tk == TY_ARRAY || tk == TY_STRUCT || tk == TY_ENUM || tk == TY_VARIANT;
}

recursive fn opt_code_free(nid: u32) -> bool {
    if nid == NO_ID { return true; }
    if opt_is_lit(nid) { return true; }
    let n = g_ast_nodes[nid as i64];
    if n.kind == NK_IDENT { return true; }
    if n.kind == NK_UNARY { return opt_code_free(n.a); }
    if n.kind == NK_BINARY { return n.op != TK_QQUESTION && opt_code_free(n.a) && opt_code_free(n.b); }
    if n.kind == NK_ASCAST { return opt_code_free(n.a); }
    if n.kind == NK_DOT {
        if (n.flags & NF_FLAG0) != 0 { return false; }
        if (g_tc_nflags[nid as i64] & TCNF_VARIANT_CONST) != 0 { return true; }
        return opt_code_free(n.a);
    }
    if n.kind == NK_INDEX { return opt_code_free(n.a) && opt_code_free(n.b); }
    return false;
}

fn opt_around(parent: u32, ch: u32) -> i32 {
    if parent == NO_ID { return 0; }
    let n = g_ast_nodes[parent as i64];
    let k = n.kind;
    if k == NK_IFEXPR {
        if ch == n.b { return if (n.flags & NF_FLAG0) != 0 { -1 } else { 0 }; }
        if ch == n.c && ch != NO_ID && g_ast_nodes[ch as i64].kind != NK_BLOCK { return 1; }
        return 0;
    }
    if k == NK_MATCHEXPR {
        return if ch != n.a { 2 } else { 0 };
    }
    if k == NK_BINARY {
        return if ch == n.b && (n.op == TK_ANDAND || n.op == TK_OROR) { 1 } else { 0 };
    }
    if k == NK_WHILE {
        return if ch == n.a { 1 } else { 0 };
    }
    if k == NK_CALL {
        if opt_has_cinfo(parent) {
            let ci = g_tc_calls[g_tc_naux[parent as i64] as i64];
            if ci.fv_body != NO_ID && ch != n.a && ch != ci.fv_body { return 1; }
        }
        return 0;
    }
    if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG0) != 0 && (n.flags & NF_FLAG1) == 0 && ch == n.a { return 1; }
        return 0;
    }
    return 0;
}

// ============================================================================
// Reachability, Node Counting, ReturnsTo & Write/Address Analysis
// ============================================================================

recursive fn opt_count_nodes(nid: u32) -> i32 {
    if nid == NO_ID { return 0; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    var c: i32 = 1;
    if k == NK_UNARY || k == NK_ASCAST || k == NK_EARLYBLOCK || k == NK_LOOPEXPR ||
       k == NK_BREAK || k == NK_DEFER || k == NK_INCDEC {
        return c + opt_count_nodes(n.a);
    }
    if k == NK_DOT { return c + opt_count_nodes(n.a); }
    if k == NK_BINARY || k == NK_INDEX || k == NK_RANGEEXPR || k == NK_WHILE || k == NK_ASSIGN {
        return c + opt_count_nodes(n.a) + opt_count_nodes(n.b);
    }
    if k == NK_SLICEEXPR || k == NK_IFEXPR {
        return c + opt_count_nodes(n.a) + opt_count_nodes(n.b) + opt_count_nodes(n.c);
    }
    if k == NK_BLOCK {
        var i: u32 = 0;
        while i < n.b { c += opt_count_nodes(g_ast_node_ids[(n.a + i) as i64]); i += 1; }
        return c + opt_count_nodes(n.c);
    }
    if k == NK_RETURN {
        var i: u32 = 0;
        while i < n.b { c += opt_count_nodes(g_ast_node_ids[(n.a + i) as i64]); i += 1; }
        return c;
    }
    if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG1) != 0 { return c + opt_count_nodes(n.c); }
        if (n.flags & NF_FLAG0) != 0 { return c + opt_count_nodes(n.a) + opt_count_nodes(n.b); }
        var i: u32 = 0;
        while i < n.b { c += opt_count_nodes(g_ast_node_ids[(n.a + i) as i64]); i += 1; }
        return c;
    }
    if k == NK_STRUCTLIT {
        let sd = g_ast_slits[n.b as i64];
        var i: u32 = 0;
        while i < sd.inits_len { c += opt_count_nodes(g_ast_inits[(sd.inits_off + i) as i64].val); i += 1; }
        return c + opt_count_nodes(sd.spread);
    }
    if k == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        var i: u32 = 0;
        while i < vd.inits_len { c += opt_count_nodes(g_ast_node_ids[(vd.inits_off + i) as i64]); i += 1; }
        return c;
    }
    if k == NK_FORLOOP {
        let fd = g_ast_fors[n.b as i64];
        return c + opt_count_nodes(fd.iter) + opt_count_nodes(fd.body);
    }
    if k == NK_MATCHEXPR {
        c += opt_count_nodes(n.a);
        var i: u32 = 0;
        while i < n.c {
            let arm = g_ast_arms[(n.b + i) as i64];
            var pi: u32 = 0;
            while pi < arm.items_len {
                let it = g_ast_patitems[(arm.items_off + pi) as i64];
                c += opt_count_nodes(it.lo) + opt_count_nodes(it.hi);
                pi += 1;
            }
            c += opt_count_nodes(arm.body);
            i += 1;
        }
        return c;
    }
    if k == NK_INLINEBLOCK { return c + opt_count_nodes(n.c); }
    if k == NK_CALL {
        let cd = g_ast_calls[n.b as i64];
        if opt_has_cinfo(nid) {
            let ci = g_tc_calls[g_tc_naux[nid as i64] as i64];
            if ci.val_args_len > 0 {
                let is_dot = n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_DOT;
                if is_dot { c += 1; } else { c += opt_count_nodes(n.a); }
                var vi: u32 = 0;
                while vi < ci.val_args_len { c += opt_count_nodes(g_tc_call_args[(ci.val_args_off + vi) as i64]); vi += 1; }
                var ndef: u32 = 0;
                var dm = ci.default_mask;
                while dm != 0 { ndef += (dm & 1) as u32; dm = dm >> 1; }
                let wr_val = ci.val_args_len - (if is_dot { 1 } else { 0 }) - ndef;
                var fi = wr_val;
                while fi < cd.args_len { c += opt_count_nodes(g_ast_node_ids[(cd.args_off + fi) as i64]); fi += 1; }
            } else {
                c += opt_count_nodes(n.a);
                var i: u32 = 0;
                while i < cd.args_len { c += opt_count_nodes(g_ast_node_ids[(cd.args_off + i) as i64]); i += 1; }
            }
            if ci.fv_body != NO_ID { c += opt_count_nodes(ci.fv_body); }
            if ci.default_init != NO_ID { c += opt_count_nodes(ci.default_init); }
        } else {
            c += opt_count_nodes(n.a);
            var i: u32 = 0;
            while i < cd.args_len { c += opt_count_nodes(g_ast_node_ids[(cd.args_off + i) as i64]); i += 1; }
            if nid < g_tc_nflags.len && (g_tc_nflags[nid as i64] & TCNF_HAS_DEFAULTINIT) != 0 && g_tc_naux[nid as i64] != NO_ID {
                c += opt_count_nodes(g_tc_naux[nid as i64]);
            }
        }
        return c;
    }
    return c;
}

recursive fn opt_returns_to(nid: u32, fn_id: u32) -> bool {
    if nid == NO_ID { return false; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_RETURN { return g_tc_naux[nid as i64] == fn_id; }
    if k == NK_UNARY || k == NK_ASCAST || k == NK_EARLYBLOCK || k == NK_LOOPEXPR ||
       k == NK_BREAK || k == NK_DEFER || k == NK_INCDEC || k == NK_DOT {
        return opt_returns_to(n.a, fn_id);
    }
    if k == NK_BINARY || k == NK_INDEX || k == NK_RANGEEXPR || k == NK_WHILE || k == NK_ASSIGN {
        return opt_returns_to(n.a, fn_id) || opt_returns_to(n.b, fn_id);
    }
    if k == NK_SLICEEXPR || k == NK_IFEXPR {
        return opt_returns_to(n.a, fn_id) || opt_returns_to(n.b, fn_id) || opt_returns_to(n.c, fn_id);
    }
    if k == NK_BLOCK {
        var i: u32 = 0;
        while i < n.b {
            if opt_returns_to(g_ast_node_ids[(n.a + i) as i64], fn_id) { return true; }
            i += 1;
        }
        return opt_returns_to(n.c, fn_id);
    }
    if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG1) != 0 { return opt_returns_to(n.c, fn_id); }
        if (n.flags & NF_FLAG0) != 0 { return opt_returns_to(n.a, fn_id) || opt_returns_to(n.b, fn_id); }
        var i: u32 = 0;
        while i < n.b {
            if opt_returns_to(g_ast_node_ids[(n.a + i) as i64], fn_id) { return true; }
            i += 1;
        }
        return false;
    }
    if k == NK_STRUCTLIT {
        let sd = g_ast_slits[n.b as i64];
        var i: u32 = 0;
        while i < sd.inits_len {
            if opt_returns_to(g_ast_inits[(sd.inits_off + i) as i64].val, fn_id) { return true; }
            i += 1;
        }
        return opt_returns_to(sd.spread, fn_id);
    }
    if k == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        var i: u32 = 0;
        while i < vd.inits_len {
            if opt_returns_to(g_ast_node_ids[(vd.inits_off + i) as i64], fn_id) { return true; }
            i += 1;
        }
        return false;
    }
    if k == NK_FORLOOP {
        let fd = g_ast_fors[n.b as i64];
        return opt_returns_to(fd.iter, fn_id) || opt_returns_to(fd.body, fn_id);
    }
    if k == NK_MATCHEXPR {
        if opt_returns_to(n.a, fn_id) { return true; }
        var i: u32 = 0;
        while i < n.c {
            if opt_returns_to(g_ast_arms[(n.b + i) as i64].body, fn_id) { return true; }
            i += 1;
        }
        return false;
    }
    if k == NK_INLINEBLOCK { return opt_returns_to(n.c, fn_id); }
    if k == NK_CALL {
        let cd = g_ast_calls[n.b as i64];
        if opt_has_cinfo(nid) {
            let ci = g_tc_calls[g_tc_naux[nid as i64] as i64];
            if ci.val_args_len > 0 {
                var vi: u32 = 0;
                while vi < ci.val_args_len {
                    if opt_returns_to(g_tc_call_args[(ci.val_args_off + vi) as i64], fn_id) { return true; }
                    vi += 1;
                }
            } else {
                if opt_returns_to(n.a, fn_id) { return true; }
                var i: u32 = 0;
                while i < cd.args_len {
                    if opt_returns_to(g_ast_node_ids[(cd.args_off + i) as i64], fn_id) { return true; }
                    i += 1;
                }
            }
            if ci.fv_body != NO_ID && opt_returns_to(ci.fv_body, fn_id) { return true; }
        } else {
            if opt_returns_to(n.a, fn_id) { return true; }
            var i: u32 = 0;
            while i < cd.args_len {
                if opt_returns_to(g_ast_node_ids[(cd.args_off + i) as i64], fn_id) { return true; }
                i += 1;
            }
        }
        return false;
    }
    return false;
}

fn opt_note_call(callee: u32, direct: bool) {
    if callee == NO_ID || callee >= g_opt_sole_caller.len { return; }
    if !direct || g_opt_reach_cur == NO_ID {
        g_opt_sole_caller[callee as i64] = OPT_MULTI_CALLER;
        return;
    }
    if callee == g_opt_reach_cur {
        g_opt_self_rec[callee as i64] = 1;
        return;
    }
    let cur = g_opt_sole_caller[callee as i64];
    if cur == NO_ID {
        g_opt_sole_caller[callee as i64] = g_opt_reach_cur;
    } else if cur != g_opt_reach_cur {
        g_opt_sole_caller[callee as i64] = OPT_MULTI_CALLER;
    }
}

recursive fn opt_reach(sp_id: u32) {
    if sp_id == NO_ID || sp_id >= g_tc_specs.len { return; }
    if (g_tc_specs[sp_id as i64].flags & SPF_LIVE) != 0 { return; }
    g_tc_specs[sp_id as i64].flags = g_tc_specs[sp_id as i64].flags | SPF_LIVE;
    let sp = g_tc_specs[sp_id as i64];
    if sp.body == NO_ID { return; }
    let prev_cur = g_opt_reach_cur;
    g_opt_reach_cur = sp_id;
    opt_reach_tree(sp.body);
    g_opt_reach_cur = prev_cur;
    if sp.task_cleanup != NO_ID && sp.task_cleanup < g_tc_specs.len {
        g_tc_specs[sp.task_cleanup as i64].uses += 1;
        opt_note_call(sp.task_cleanup, false);
        opt_reach(sp.task_cleanup);
    }
    let fn_id = sp.fn_id;
    if fn_id != NO_ID && fn_id < g_tc_fn_comb_len.len {
        let coff = g_tc_fn_comb_off[fn_id as i64];
        let clen = g_tc_fn_comb_len[fn_id as i64];
        var ci: u32 = 0;
        while ci < clen {
            let ch = g_tc_comb_kids[(coff + ci) as i64];
            if ch != NO_ID && ch < g_tc_specs.len {
                g_tc_specs[ch as i64].uses += 1;
                opt_note_call(ch, false);
                opt_reach(ch);
            }
            ci += 1;
        }
    }
    g_opt_postorder.push(sp_id);
}

recursive fn opt_reach_tree(nid: u32) {
    if nid == NO_ID { return; }
    if nid < g_tc_nflags.len && (g_tc_nflags[nid as i64] & TCNF_TASK_BOX) != 0 {
        var tbi: i64 = g_tc_task_boxes.len - 1;
        while tbi >= 0 {
            if g_tc_task_boxes[tbi].nid == nid {
                let c_sp = g_tc_task_boxes[tbi].child_sp;
                let e_sp = g_tc_task_boxes[tbi].erased_sp;
                if c_sp != NO_ID && c_sp < g_tc_specs.len {
                    g_tc_specs[c_sp as i64].uses += 1;
                    opt_note_call(c_sp, false);
                    opt_reach(c_sp);
                }
                if e_sp != NO_ID && e_sp < g_tc_specs.len {
                    g_tc_specs[e_sp as i64].uses += 1;
                    opt_note_call(e_sp, false);
                    opt_reach(e_sp);
                }
                break;
            }
            tbi -= 1;
        }
    }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_CALL {
        let bi = if nid < g_tc_nbi.len { g_tc_nbi[nid as i64] } else { B_NONE };
        let sp_id = g_tc_nsym[nid as i64];
        if sp_id != NO_ID && sp_id < g_tc_specs.len {
            if bi == B_NONE {
                g_tc_specs[sp_id as i64].uses += 1;
                opt_note_call(sp_id, true);
            } else {
                opt_note_call(sp_id, false);
            }
            opt_reach(sp_id);
        }
        let cd = g_ast_calls[n.b as i64];
        if opt_has_cinfo(nid) {
            let ci = g_tc_calls[g_tc_naux[nid as i64] as i64];
            if ci.callable_target != NO_ID && ci.callable_target < g_tc_specs.len {
                g_tc_specs[ci.callable_target as i64].uses += 1;
                opt_note_call(ci.callable_target, false);
                opt_reach(ci.callable_target);
            }
            if ci.task_box_child != NO_ID && ci.task_box_child < g_tc_specs.len {
                g_tc_specs[ci.task_box_child as i64].uses += 1;
                opt_note_call(ci.task_box_child, false);
                opt_reach(ci.task_box_child);
            }
            if ci.task_box_erased != NO_ID && ci.task_box_erased < g_tc_specs.len {
                g_tc_specs[ci.task_box_erased as i64].uses += 1;
                opt_note_call(ci.task_box_erased, false);
                opt_reach(ci.task_box_erased);
            }
            var i: u32 = 0;
            while i < ci.fmtspecs_len {
                let fs = g_tc_spec_ids[(ci.fmtspecs_off + i) as i64];
                if fs != NO_ID && fs < g_tc_specs.len {
                    g_tc_specs[fs as i64].uses += 1;
                    opt_note_call(fs, false);
                    opt_reach(fs);
                }
                i += 1;
            }
            i = 0;
            while i < ci.dispatch_len {
                let ds = g_tc_spec_ids[(ci.dispatch_off + i) as i64];
                if ds != NO_ID && ds < g_tc_specs.len {
                    g_tc_specs[ds as i64].uses += 1;
                    opt_note_call(ds, false);
                    opt_reach(ds);
                }
                i += 1;
            }
            i = 0;
            while i < ci.scope_tasks_len {
                let ts = g_tc_spec_ids[(ci.scope_tasks_off + i) as i64];
                if ts != NO_ID && ts < g_tc_specs.len {
                    g_tc_specs[ts as i64].uses += 1;
                    opt_note_call(ts, false);
                    opt_reach(ts);
                }
                i += 1;
            }
            if ci.val_args_len > 0 {
                var vi: u32 = 0;
                while vi < ci.val_args_len {
                    opt_reach_tree(g_tc_call_args[(ci.val_args_off + vi) as i64]);
                    vi += 1;
                }
            } else {
                opt_reach_tree(n.a);
                var ai: u32 = 0;
                while ai < cd.args_len {
                    opt_reach_tree(g_ast_node_ids[(cd.args_off + ai) as i64]);
                    ai += 1;
                }
            }
            if ci.fv_body != NO_ID { opt_reach_tree(ci.fv_body); }
            if ci.default_init != NO_ID { opt_reach_tree(ci.default_init); }
        } else {
            opt_reach_tree(n.a);
            var ai: u32 = 0;
            while ai < cd.args_len {
                opt_reach_tree(g_ast_node_ids[(cd.args_off + ai) as i64]);
                ai += 1;
            }
            if nid < g_tc_nflags.len && (g_tc_nflags[nid as i64] & TCNF_HAS_DEFAULTINIT) != 0 && g_tc_naux[nid as i64] != NO_ID {
                opt_reach_tree(g_tc_naux[nid as i64]);
            }
        }
        return;
    }
    if k == NK_UNARY || k == NK_ASCAST || k == NK_EARLYBLOCK || k == NK_LOOPEXPR ||
       k == NK_BREAK || k == NK_DEFER || k == NK_INCDEC || k == NK_DOT {
        opt_reach_tree(n.a);
        return;
    }
    if k == NK_BINARY || k == NK_INDEX || k == NK_RANGEEXPR || k == NK_WHILE || k == NK_ASSIGN {
        opt_reach_tree(n.a);
        opt_reach_tree(n.b);
        return;
    }
    if k == NK_SLICEEXPR || k == NK_IFEXPR {
        opt_reach_tree(n.a);
        opt_reach_tree(n.b);
        opt_reach_tree(n.c);
        return;
    }
    if k == NK_BLOCK {
        var i: u32 = 0;
        while i < n.b { opt_reach_tree(g_ast_node_ids[(n.a + i) as i64]); i += 1; }
        opt_reach_tree(n.c);
        return;
    }
    if k == NK_RETURN {
        var i: u32 = 0;
        while i < n.b { opt_reach_tree(g_ast_node_ids[(n.a + i) as i64]); i += 1; }
        return;
    }
    if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG1) != 0 { opt_reach_tree(n.c); return; }
        if (n.flags & NF_FLAG0) != 0 { opt_reach_tree(n.a); opt_reach_tree(n.b); return; }
        var i: u32 = 0;
        while i < n.b { opt_reach_tree(g_ast_node_ids[(n.a + i) as i64]); i += 1; }
        return;
    }
    if k == NK_STRUCTLIT {
        let sd = g_ast_slits[n.b as i64];
        var i: u32 = 0;
        while i < sd.inits_len { opt_reach_tree(g_ast_inits[(sd.inits_off + i) as i64].val); i += 1; }
        opt_reach_tree(sd.spread);
        return;
    }
    if k == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        var i: u32 = 0;
        while i < vd.inits_len { opt_reach_tree(g_ast_node_ids[(vd.inits_off + i) as i64]); i += 1; }
        return;
    }
    if k == NK_FORLOOP {
        let fd = g_ast_fors[n.b as i64];
        opt_reach_tree(fd.iter);
        opt_reach_tree(fd.body);
        return;
    }
    if k == NK_MATCHEXPR {
        opt_reach_tree(n.a);
        var i: u32 = 0;
        while i < n.c {
            let arm = g_ast_arms[(n.b + i) as i64];
            var pi: u32 = 0;
            while pi < arm.items_len {
                let it = g_ast_patitems[(arm.items_off + pi) as i64];
                if it.lo != NO_ID { opt_reach_tree(it.lo); }
                if it.hi != NO_ID { opt_reach_tree(it.hi); }
                pi += 1;
            }
            opt_reach_tree(arm.body);
            i += 1;
        }
        return;
    }
    if k == NK_INLINEBLOCK { opt_reach_tree(n.c); }
}

fn opt_reach_roots() {
    g_opt_sole_caller.clear();
    g_opt_self_rec.clear();
    var rzi: i64 = 0;
    while rzi < g_tc_specs.len {
        g_opt_sole_caller.push(NO_ID);
        g_opt_self_rec.push(0);
        rzi += 1;
    }
    g_opt_reach_cur = NO_ID;
    var fi: i64 = 0;
    while fi < g_ast_fns.len {
        let f = g_ast_fns[fi];
        let is_main = ast_span_eq_str(f.name, "main") && f.ns.len == 0 && (f.flags & FNF_NESTED) == 0;
        if is_main || (f.flags & (FNF_THREAD | FNF_EXPORT)) != 0 {
            var sp0 = g_tc_fn_specs[fi];
            while sp0 != NO_ID && g_tc_specs[sp0 as i64].next_spec != NO_ID {
                sp0 = g_tc_specs[sp0 as i64].next_spec;
            }
            if sp0 != NO_ID {
                opt_note_call(sp0, false);
                opt_reach(sp0);
            }
        }
        fi += 1;
    }
    var gi: i64 = 0;
    while gi < g_tc_global_vds.len {
        let gn = g_tc_global_vds[gi];
        let vd = g_ast_vardecls[g_ast_nodes[gn as i64].b as i64];
        var ii: u32 = 0;
        while ii < vd.inits_len {
            opt_reach_tree(g_ast_node_ids[(vd.inits_off + ii) as i64]);
            ii += 1;
        }
        gi += 1;
    }
}

fn opt_promote_cycle_inline() {
    let n = g_tc_specs.len;
    var pinned: u8[>..] = [];
    pinned.resize(n, 0);
    var si: i64 = 0;
    while si < n {
        let sp = g_tc_specs[si];
        if (sp.flags & SPF_LIVE) != 0 && (sp.flags & SPF_INCYCLE) != 0 &&
           (sp.flags & (SPF_OUTOFLINE | SPF_CINLINE | SPF_RELNAMEDRESULT)) == 0 && sp.body != NO_ID &&
           g_opt_self_rec[si] == 0 && pinned[si] == 0 && si < g_opt_info.len {
            let caller = g_opt_sole_caller[si];
            if caller != NO_ID && caller != OPT_MULTI_CALLER && caller != (si as u32) &&
               pinned[caller as i64] == 0 && caller < g_opt_info.len &&
               (g_tc_specs[caller as i64].flags & SPF_CINLINE) == 0 {
                let f = g_ast_fns[sp.fn_id as i64];
                let info = g_opt_info[si];
                let cinfo = g_opt_info[caller as i64];
                var small_ret = sp.rets_len == 0;
                if sp.rets_len == 1 {
                    let rt = g_tc_type_ids[sp.rets_off as i64];
                    if rt != NO_ID {
                        let rk = g_ast_types[rt as i64].kind;
                        small_ret = rk == TY_INT || rk == TY_FLT || rk == TY_BOOL ||
                                    rk == TY_REF || rk == TY_VOID;
                    }
                }
                if small_ret && (f.flags & (FNF_EXTERN | FNF_EXPORT | FNF_THREAD | FNF_SIMD | FNF_ASYNC)) == 0 &&
                   (f.flags2 & (FNF2_TASK_FLOW | FNF2_TASK_JOIN | FNF2_TASK_STAGE | FNF2_TASK_ERASED)) == 0 &&
                   info.nodecount > 0 && info.nodecount <= 80 && cinfo.nodecount <= 160 &&
                   sp.uses > 0 && info.nodecount * (sp.uses as i64) <= 160 {
                    g_tc_specs[si].flags = g_tc_specs[si].flags | SPF_CINLINE;
                    pinned[caller as i64] = 1;
                }
            }
        }
        si += 1;
    }
}

recursive fn opt_analyze(nid: u32) {
    if nid == NO_ID { return; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_ASSIGN {
        if n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_IDENT {
            let vid = g_tc_nsym[n.a as i64];
            if vid != NO_ID && vid < g_opt_writes.len { g_opt_writes[vid as i64] += 1; }
        }
        opt_analyze(n.a);
        opt_analyze(n.b);
        return;
    }
    if k == NK_INCDEC {
        if n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_IDENT {
            let vid = g_tc_nsym[n.a as i64];
            if vid != NO_ID && vid < g_opt_writes.len { g_opt_writes[vid as i64] += 1; }
        }
        opt_analyze(n.a);
        return;
    }
    if k == NK_UNARY {
        if n.op == TK_BITAND && n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_IDENT {
            let vid = g_tc_nsym[n.a as i64];
            if vid != NO_ID && vid < g_opt_addrof.len { g_opt_addrof[vid as i64] += 1; }
        }
        opt_analyze(n.a);
        return;
    }
    if k == NK_CALL {
        let cd = g_ast_calls[n.b as i64];
        let has_d = n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_DOT;
        if has_d && opt_hooked_byref(nid, 0) {
            let obj = g_ast_nodes[n.a as i64].a;
            if obj != NO_ID && g_ast_nodes[obj as i64].kind == NK_IDENT {
                let vid = g_tc_nsym[obj as i64];
                if vid != NO_ID && vid < g_opt_addrof.len { g_opt_addrof[vid as i64] += 1; }
            }
        }
        var ai: u32 = 0;
        while ai < cd.args_len {
            let arg = g_ast_node_ids[(cd.args_off + ai) as i64];
            let ak = (ai as i64) + (if has_d { 1 } else { 0 });
            if opt_hooked_byref(nid, ak) && arg != NO_ID && g_ast_nodes[arg as i64].kind == NK_IDENT {
                let vid = g_tc_nsym[arg as i64];
                if vid != NO_ID && vid < g_opt_addrof.len { g_opt_addrof[vid as i64] += 1; }
            }
            ai += 1;
        }
        if opt_has_cinfo(nid) {
            let ci = g_tc_calls[g_tc_naux[nid as i64] as i64];
            if ci.val_args_len > 0 {
                var vi: u32 = 0;
                while vi < ci.val_args_len { opt_analyze(g_tc_call_args[(ci.val_args_off + vi) as i64]); vi += 1; }
            } else {
                opt_analyze(n.a);
                ai = 0;
                while ai < cd.args_len { opt_analyze(g_ast_node_ids[(cd.args_off + ai) as i64]); ai += 1; }
            }
            if ci.fv_body != NO_ID { opt_analyze(ci.fv_body); }
            if ci.default_init != NO_ID { opt_analyze(ci.default_init); }
        } else {
            opt_analyze(n.a);
            ai = 0;
            while ai < cd.args_len { opt_analyze(g_ast_node_ids[(cd.args_off + ai) as i64]); ai += 1; }
            if nid < g_tc_nflags.len && (g_tc_nflags[nid as i64] & TCNF_HAS_DEFAULTINIT) != 0 && g_tc_naux[nid as i64] != NO_ID {
                opt_analyze(g_tc_naux[nid as i64]);
            }
        }
        return;
    }
    if k == NK_ASCAST || k == NK_EARLYBLOCK || k == NK_LOOPEXPR || k == NK_BREAK || k == NK_DEFER || k == NK_DOT {
        opt_analyze(n.a);
        return;
    }
    if k == NK_BINARY || k == NK_INDEX || k == NK_RANGEEXPR || k == NK_WHILE {
        opt_analyze(n.a);
        opt_analyze(n.b);
        return;
    }
    if k == NK_SLICEEXPR || k == NK_IFEXPR {
        opt_analyze(n.a);
        opt_analyze(n.b);
        opt_analyze(n.c);
        return;
    }
    if k == NK_BLOCK {
        var i: u32 = 0;
        while i < n.b { opt_analyze(g_ast_node_ids[(n.a + i) as i64]); i += 1; }
        opt_analyze(n.c);
        return;
    }
    if k == NK_RETURN {
        var i: u32 = 0;
        while i < n.b { opt_analyze(g_ast_node_ids[(n.a + i) as i64]); i += 1; }
        return;
    }
    if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG1) != 0 { opt_analyze(n.c); return; }
        if (n.flags & NF_FLAG0) != 0 { opt_analyze(n.a); opt_analyze(n.b); return; }
        var i: u32 = 0;
        while i < n.b { opt_analyze(g_ast_node_ids[(n.a + i) as i64]); i += 1; }
        return;
    }
    if k == NK_STRUCTLIT {
        let sd = g_ast_slits[n.b as i64];
        var i: u32 = 0;
        while i < sd.inits_len { opt_analyze(g_ast_inits[(sd.inits_off + i) as i64].val); i += 1; }
        opt_analyze(sd.spread);
        return;
    }
    if k == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        var i: u32 = 0;
        while i < vd.inits_len { opt_analyze(g_ast_node_ids[(vd.inits_off + i) as i64]); i += 1; }
        return;
    }
    if k == NK_FORLOOP {
        let fd = g_ast_fors[n.b as i64];
        opt_analyze(fd.iter);
        opt_analyze(fd.body);
        return;
    }
    if k == NK_MATCHEXPR {
        opt_analyze(n.a);
        var i: u32 = 0;
        while i < n.c { opt_analyze(g_ast_arms[(n.b + i) as i64].body); i += 1; }
        return;
    }
    if k == NK_INLINEBLOCK { opt_analyze(n.c); }
}

// ============================================================================
// Post-Optimization Scan (nodecount, nest, noinline, c_inlinable, nestedcalls)
// ============================================================================

var g_scan_sp:     u32  = NO_ID;
var g_scan_nodes:  i32  = 0;
var g_scan_nest:   i32  = 0;
var g_scan_noin:   bool = false;
var g_scan_nested: bool = false;

fn opt_scan_callee(k: u32) {
    if k == NO_ID || k >= g_tc_specs.len { return; }
    let ks = g_tc_specs[k as i64];
    if ks.fnvals_len > 0 { g_scan_noin = true; }
    if opt_spec_needs(k, g_scan_sp) { g_scan_noin = true; }
    if ks.lex_parent != NO_ID { g_scan_nested = true; }
}

recursive fn opt_scan_walk(nid: u32, d_in: i32) {
    if nid == NO_ID { return; }
    var d = d_in;
    g_scan_nodes += 1;
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_BLOCK {
        d += 1;
        if d > g_scan_nest { g_scan_nest = d; }
        var i: u32 = 0;
        while i < n.b { opt_scan_walk(g_ast_node_ids[(n.a + i) as i64], d); i += 1; }
        opt_scan_walk(n.c, d);
        return;
    }
    if k == NK_CALL {
        let bi = if nid < g_tc_nbi.len { g_tc_nbi[nid as i64] } else { B_NONE };
        if bi == B_NONE { opt_scan_callee(g_tc_nsym[nid as i64]); }
        let cd = g_ast_calls[n.b as i64];
        if opt_has_cinfo(nid) {
            let ci = g_tc_calls[g_tc_naux[nid as i64] as i64];
            var i: u32 = 0;
            while i < ci.dispatch_len { opt_scan_callee(g_tc_spec_ids[(ci.dispatch_off + i) as i64]); i += 1; }
            i = 0;
            while i < ci.scope_tasks_len { opt_scan_callee(g_tc_spec_ids[(ci.scope_tasks_off + i) as i64]); i += 1; }
            if ci.val_args_len > 0 {
                let a0_is_callee = n.a != NO_ID && g_tc_call_args[ci.val_args_off as i64] == n.a;
                let is_dot = n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_DOT && !a0_is_callee;
                if is_dot { g_scan_nodes += 1; }
                else if !a0_is_callee { opt_scan_walk(n.a, d + opt_around(nid, n.a)); }
                var vi: u32 = 0;
                while vi < ci.val_args_len {
                    let arg = g_tc_call_args[(ci.val_args_off + vi) as i64];
                    opt_scan_walk(arg, d + opt_around(nid, arg));
                    vi += 1;
                }
                var ndef: u32 = 0;
                var dm = ci.default_mask;
                while dm != 0 { ndef += (dm & 1) as u32; dm = dm >> 1; }
                let wr_val = ci.val_args_len - (if is_dot || a0_is_callee { 1 } else { 0 }) - ndef;
                var fi = wr_val;
                while fi < cd.args_len {
                    let arg = g_ast_node_ids[(cd.args_off + fi) as i64];
                    opt_scan_walk(arg, d + opt_around(nid, arg));
                    fi += 1;
                }
            } else {
                opt_scan_walk(n.a, d + opt_around(nid, n.a));
                var ai: u32 = 0;
                while ai < cd.args_len {
                    let arg = g_ast_node_ids[(cd.args_off + ai) as i64];
                    opt_scan_walk(arg, d + opt_around(nid, arg));
                    ai += 1;
                }
            }
            if ci.fv_body != NO_ID { opt_scan_walk(ci.fv_body, d + opt_around(nid, ci.fv_body)); }
            if ci.default_init != NO_ID { opt_scan_walk(ci.default_init, d); }
        } else {
            opt_scan_walk(n.a, d + opt_around(nid, n.a));
            var ai: u32 = 0;
            while ai < cd.args_len {
                let arg = g_ast_node_ids[(cd.args_off + ai) as i64];
                opt_scan_walk(arg, d + opt_around(nid, arg));
                ai += 1;
            }
            if nid < g_tc_nflags.len && (g_tc_nflags[nid as i64] & TCNF_HAS_DEFAULTINIT) != 0 && g_tc_naux[nid as i64] != NO_ID {
                opt_scan_walk(g_tc_naux[nid as i64], d);
            }
        }
        return;
    }
    if k == NK_UNARY || k == NK_ASCAST || k == NK_EARLYBLOCK || k == NK_LOOPEXPR ||
       k == NK_BREAK || k == NK_DEFER || k == NK_INCDEC || k == NK_DOT {
        opt_scan_walk(n.a, d + opt_around(nid, n.a));
        return;
    }
    if k == NK_BINARY || k == NK_INDEX || k == NK_RANGEEXPR || k == NK_WHILE || k == NK_ASSIGN {
        opt_scan_walk(n.a, d + opt_around(nid, n.a));
        opt_scan_walk(n.b, d + opt_around(nid, n.b));
        return;
    }
    if k == NK_SLICEEXPR || k == NK_IFEXPR {
        opt_scan_walk(n.a, d + opt_around(nid, n.a));
        opt_scan_walk(n.b, d + opt_around(nid, n.b));
        opt_scan_walk(n.c, d + opt_around(nid, n.c));
        return;
    }
    if k == NK_RETURN {
        var i: u32 = 0;
        while i < n.b { opt_scan_walk(g_ast_node_ids[(n.a + i) as i64], d); i += 1; }
        return;
    }
    if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG1) != 0 { opt_scan_walk(n.c, d); return; }
        if (n.flags & NF_FLAG0) != 0 {
            opt_scan_walk(n.a, d + opt_around(nid, n.a));
            opt_scan_walk(n.b, d);
            return;
        }
        var i: u32 = 0;
        while i < n.b { opt_scan_walk(g_ast_node_ids[(n.a + i) as i64], d); i += 1; }
        return;
    }
    if k == NK_STRUCTLIT {
        let sd = g_ast_slits[n.b as i64];
        var i: u32 = 0;
        while i < sd.inits_len { opt_scan_walk(g_ast_inits[(sd.inits_off + i) as i64].val, d); i += 1; }
        opt_scan_walk(sd.spread, d);
        return;
    }
    if k == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        var i: u32 = 0;
        while i < vd.inits_len { opt_scan_walk(g_ast_node_ids[(vd.inits_off + i) as i64], d); i += 1; }
        return;
    }
    if k == NK_FORLOOP {
        let fd = g_ast_fors[n.b as i64];
        opt_scan_walk(fd.iter, d);
        opt_scan_walk(fd.body, d);
        return;
    }
    if k == NK_MATCHEXPR {
        opt_scan_walk(n.a, d + opt_around(nid, n.a));
        var i: u32 = 0;
        while i < n.c {
            let arm = g_ast_arms[(n.b + i) as i64];
            var pi: u32 = 0;
            while pi < arm.items_len {
                let it = g_ast_patitems[(arm.items_off + pi) as i64];
                if it.lo != NO_ID { opt_scan_walk(it.lo, d + opt_around(nid, it.lo)); }
                if it.hi != NO_ID { opt_scan_walk(it.hi, d + opt_around(nid, it.hi)); }
                pi += 1;
            }
            let ab = arm.body;
            opt_scan_walk(ab, d + opt_around(nid, ab));
            i += 1;
        }
        return;
    }
    if k == NK_INLINEBLOCK { opt_scan_walk(n.c, d); }
}

fn opt_scan(sp_id: u32) {
    opt_ensure_spec_tables();
    let sp = g_tc_specs[sp_id as i64];
    let f = g_ast_fns[sp.fn_id as i64];
    g_scan_sp = sp_id;
    g_scan_nodes = 0;
    g_scan_nest = 0;
    g_scan_nested = false;
    g_scan_noin = (f.flags & (FNF_REC | FNF_THREAD | FNF_EXPORT | FNF_SIMD)) != 0 ||
                  (sp.flags & (SPF_INCYCLE | SPF_RELNAMEDRESULT)) != 0;
    let multiret = sp.rets_len > 1;
    opt_scan_walk(sp.body, 0);
    var fl: u8 = 0;
    if g_scan_noin || multiret { fl = fl | OIF_NOINLINE; }
    if multiret && !g_scan_noin { fl = fl | OIF_CINLINABLE; }
    if g_scan_nested { fl = fl | OIF_NESTEDCALLS; }
    g_opt_info[sp_id as i64] = OptInlineInfo {
        nodecount: g_scan_nodes,
        nest:      g_scan_nest,
        flags:     fl,
    };
}

// ============================================================================
// Annotation-Preserving Inline Copier (`Inliner` + `Cp1`, `src/optimize.h:678`)
// ============================================================================

fn opt_inl_begin(src_sp: u32, dst_sp: u32, keepcaptured: bool, call_nid: u32) {
    g_inl_gen += 1;
    if g_inl_gen == 0 {
        g_inl_gen = 1;
        var i: i64 = 0;
        while i < g_inl_vmap_gen.len {
            g_inl_vmap_gen[i] = 0;
            g_inl_subst_gen[i] = 0;
            g_inl_outer_gen[i] = 0;
            i += 1;
        }
    }
    g_inl_src = src_sp;
    g_inl_dst = dst_sp;
    g_inl_keepcaptured = keepcaptured;
    g_inl_remapped_from.clear();
    g_inl_remapped_to.clear();
    g_inl_nested_from.clear();
    g_inl_nested_to.clear();
    g_inl_atsite = false;
    if call_nid != NO_ID && src_sp != NO_ID {
        let cn = g_ast_nodes[call_nid as i64];
        let src_fn = g_ast_fns[g_tc_specs[src_sp as i64].fn_id as i64];
        let dst_cf = dst_sp != NO_ID && (g_ast_fns[g_tc_specs[dst_sp as i64].fn_id as i64].flags & FNF_CHECKFREE) != 0;
        g_inl_atsite = opt_is_stdlib_file(src_fn.fileidx) && !opt_is_stdlib_file(cn.fileidx) && !dst_cf;
        g_inl_site_fileidx = cn.fileidx;
        g_inl_site_line = cn.line;
        g_inl_site_col = cn.col;
    }
}

fn opt_inl_set_vmap(old_v: u32, new_v: u32) {
    opt_ensure_var_tables();
    g_inl_vmap_gen[old_v as i64] = g_inl_gen;
    g_inl_vmap[old_v as i64] = new_v;
    g_inl_remapped_from.push(old_v);
    g_inl_remapped_to.push(new_v);
}

fn opt_inl_set_outer(old_v: u32, new_v: u32) {
    opt_ensure_var_tables();
    g_inl_outer_gen[old_v as i64] = g_inl_gen;
    g_inl_outer[old_v as i64] = new_v;
}

recursive fn opt_inl_remap(v: u32) -> u32 {
    if v == NO_ID || v == ROOT_STATIC || v >= g_tc_vars.len { return v; }
    opt_ensure_var_tables();
    if g_tc_vars[v as i64].owner_spec != g_inl_src {
        if g_inl_outer_gen[v as i64] == g_inl_gen { return g_inl_outer[v as i64]; }
        return v;
    }
    if g_inl_vmap_gen[v as i64] == g_inl_gen { return g_inl_vmap[v as i64]; }
    var nv = g_tc_vars[v as i64];
    let nvid = g_tc_vars.len as u32;
    nv.owner_spec = g_inl_dst;
    nv.flags = nv.flags & (~VF_ISPARAM);
    if !g_inl_keepcaptured { nv.flags = nv.flags & (~VF_CAPTURED); }
    g_tc_vars.push(nv);
    opt_ensure_var_tables();
    g_inl_vmap_gen[v as i64] = g_inl_gen;
    g_inl_vmap[v as i64] = nvid;
    g_inl_remapped_from.push(v);
    g_inl_remapped_to.push(nvid);
    g_opt_writes[nvid as i64] = g_opt_writes[v as i64];
    g_opt_addrof[nvid as i64] = g_opt_addrof[v as i64];
    if nv.comp_owner != NO_ID {
        g_tc_vars[nvid as i64].comp_owner = opt_inl_remap(nv.comp_owner);
    }
    if nv.comps_len > 0 {
        let coff = g_tc_var_ids.len as u32;
        var ci: u32 = 0;
        while ci < nv.comps_len {
            g_tc_var_ids.push(opt_inl_remap(g_tc_var_ids[(nv.comps_off + ci) as i64]));
            ci += 1;
        }
        g_tc_vars[nvid as i64].comps_off = coff;
    }
    return nvid;
}

fn opt_inl_bind_arg(pv: u32, arg: u32, at: u32) -> u32 {
    let pvd = g_tc_vars[pv as i64];
    if opt_is_lit(arg) && opt_unwritten(pv) && !(g_inl_keepcaptured && (pvd.flags & VF_CAPTURED) != 0) {
        opt_ensure_var_tables();
        g_inl_subst_gen[pv as i64] = g_inl_gen;
        g_inl_subst[pv as i64] = arg;
        return NO_ID;
    }
    let an = g_ast_nodes[at as i64];
    let npv = opt_inl_remap(pv);
    let noff = g_ast_spans.len as u32;
    g_ast_spans.push(pvd.name);
    let ioff = g_ast_node_ids.len as u32;
    g_ast_node_ids.push(arg);
    let vdid = g_ast_vardecls.len as u32;
    g_ast_vardecls.push(AstVarDeclData {
        names_off: noff,
        names_len: 1,
        inits_off: ioff,
        inits_len: 1,
        type_id:   NO_ID,
    });
    let nid = ast_new_node(AstNode {
        kind:    NK_VARDECL,
        flags:   if (pvd.flags & VF_ISVAR) != 0 { NF_FLAG1 } else { 0 },
        fileidx: an.fileidx,
        line:    an.line,
        col:     an.col,
        b:       vdid,
    });
    tc_ensure_node_tables();
    g_tc_nsym[nid as i64] = npv;
    g_tc_nflags[nid as i64] = g_tc_nflags[nid as i64] | TCNF_INLINE_ARG;
    tc_set_node_ty(nid, g_tc_prim_void);
    return nid;
}

fn opt_inl_remap_root_id(r: u32) -> u32 {
    if r == NO_ID || r == ROOT_STATIC || r >= g_inl_vmap_gen.len { return r; }
    if g_inl_vmap_gen[r as i64] == g_inl_gen { return g_inl_vmap[r as i64]; }
    return r;
}

fn opt_inl_remap_roots(rs: TcRoots&) {
    var i: i64 = 0;
    while i < rs.len {
        var a = tc_roots_get(rs, i);
        a.root = opt_inl_remap_root_id(a.root);
        a.from = opt_inl_remap_root_id(a.from);
        tc_roots_set_at(rs, i, a);
        i += 1;
    }
}

fn opt_inl_finish() {
    // 1. Fill fvremap on every copied nested call
    var ni: i64 = 0;
    while ni < g_inl_nested_from.len {
        let from_c = g_inl_nested_from[ni];
        let to_c = g_inl_nested_to[ni];
        if opt_has_cinfo(to_c) {
            let to_cid = g_tc_naux[to_c as i64] as i64;
            let foff = g_tc_fvremaps.len as u32;
            if opt_has_cinfo(from_c) {
                let fc = g_tc_calls[g_tc_naux[from_c as i64] as i64];
                var k: u32 = 0;
                while k < fc.fvremap_len {
                    let p = g_tc_fvremaps[(fc.fvremap_off + k) as i64];
                    let mapped = opt_inl_remap(p.to_vid);
                    if p.from_vid != mapped {
                        g_tc_fvremaps.push(TcFvRemap { from_vid: p.from_vid, to_vid: mapped });
                    }
                    k += 1;
                }
            }
            var ri: i64 = 0;
            while ri < g_inl_remapped_from.len {
                let fv = g_inl_remapped_from[ri];
                let tv = g_inl_remapped_to[ri];
                if fv != tv && (g_tc_vars[fv as i64].flags & VF_CAPTURED) != 0 {
                    var dup = false;
                    var di = foff as i64;
                    while di < g_tc_fvremaps.len {
                        if g_tc_fvremaps[di].from_vid == fv { dup = true; break; }
                        di += 1;
                    }
                    if !dup { g_tc_fvremaps.push(TcFvRemap { from_vid: fv, to_vid: tv }); }
                }
                ri += 1;
            }
            // Also propagate outer fvremap entries from the inlined call itself
            var oi: i64 = 0;
            while oi < g_inl_outer_gen.len {
                if g_inl_outer_gen[oi] == g_inl_gen {
                    let fv = oi as u32;
                    let tv = g_inl_outer[oi];
                    if fv != tv {
                        var dup = false;
                        var di = foff as i64;
                        while di < g_tc_fvremaps.len {
                            if g_tc_fvremaps[di].from_vid == fv { dup = true; break; }
                            di += 1;
                        }
                        if !dup { g_tc_fvremaps.push(TcFvRemap { from_vid: fv, to_vid: tv }); }
                    }
                }
                oi += 1;
            }
            g_tc_calls[to_cid].fvremap_off = foff;
            g_tc_calls[to_cid].fvremap_len = (g_tc_fvremaps.len as u32) - foff;
        }
        ni += 1;
    }
    g_inl_nested_from.clear();
    g_inl_nested_to.clear();
    // 2. Remap provenance of all newly copied variables
    var ri: i64 = 0;
    while ri < g_inl_remapped_from.len {
        let ov = g_inl_remapped_from[ri];
        let nv = g_inl_remapped_to[ri];
        if nv != ov && nv < g_tc_vars.len {
            opt_inl_remap_roots(g_tc_vars[nv as i64].ref_prov.roots);
            opt_inl_remap_roots(g_tc_vars[nv as i64].contents);
        }
        ri += 1;
    }
}

recursive fn opt_cp_node_list(off: u32, len: u32) -> u32, u32 {
    if len == 0 { return 0, 0; }
    let base = g_opt_tmp_nodes.len;
    var i: u32 = 0;
    while i < len {
        g_opt_tmp_nodes.push(opt_cp_node(g_ast_node_ids[(off + i) as i64]));
        i += 1;
    }
    let out_off = g_ast_node_ids.len as u32;
    var j = base;
    while j < g_opt_tmp_nodes.len {
        g_ast_node_ids.push(g_opt_tmp_nodes[j]);
        j += 1;
    }
    g_opt_tmp_nodes.pop_n(g_opt_tmp_nodes.len - base);
    return out_off, len;
}

recursive fn opt_cp_node(nid: u32) -> u32 {
    if nid == NO_ID { return NO_ID; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    let orig_ty = tc_get_node_ty(nid);
    let orig_sym = if nid < g_tc_nsym.len { g_tc_nsym[nid as i64] } else { NO_ID };
    let orig_aux = if nid < g_tc_naux.len { g_tc_naux[nid as i64] } else { 0 };
    let orig_bi = if nid < g_tc_nbi.len { g_tc_nbi[nid as i64] } else { B_NONE };
    let orig_fl = if nid < g_tc_nflags.len { g_tc_nflags[nid as i64] } else { 0 };

    if k == NK_IDENT {
        if (orig_fl & TCNF_VARIANT_CONST) == 0 && orig_sym != NO_ID &&
           orig_sym < g_inl_subst_gen.len && g_inl_subst_gen[orig_sym as i64] == g_inl_gen {
            g_opt_propagated += 1;
            return opt_clone_lit(g_inl_subst[orig_sym as i64], orig_ty);
        }
        var nn = n;
        if g_inl_atsite && opt_is_stdlib_file(nn.fileidx) {
            nn.fileidx = g_inl_site_fileidx;
            nn.line = g_inl_site_line;
            nn.col = g_inl_site_col;
            nn.end_line = 0;
            nn.end_col = 0;
        }
        let cid = ast_new_node(nn);
        tc_ensure_node_tables();
        g_tc_nty[cid as i64] = orig_ty;
        g_tc_nsym[cid as i64] = if (orig_fl & TCNF_VARIANT_CONST) != 0 { orig_sym } else { opt_inl_remap(orig_sym) };
        g_tc_naux[cid as i64] = orig_aux;
        g_tc_nbi[cid as i64] = orig_bi;
        g_tc_nflags[cid as i64] = orig_fl;
        return cid;
    }

    var nn = n;
    var new_sym = orig_sym;
    var new_aux = orig_aux;
    var new_fl = orig_fl;

    if k == NK_INTLIT || k == NK_FLTLIT || k == NK_BOOLLIT || k == NK_STRLIT ||
       k == NK_NULLLIT || k == NK_SELFREF || k == NK_CONTINUE || k == NK_FNDECL {
        // leaf copy
    } else if k == NK_UNARY || k == NK_ASCAST || k == NK_EARLYBLOCK || k == NK_LOOPEXPR ||
              k == NK_BREAK || k == NK_DEFER || k == NK_INCDEC || k == NK_DOT {
        nn.a = opt_cp_node(n.a);
    } else if k == NK_BINARY || k == NK_INDEX || k == NK_RANGEEXPR || k == NK_ASSIGN {
        nn.a = opt_cp_node(n.a);
        nn.b = opt_cp_node(n.b);
    } else if k == NK_SLICEEXPR || k == NK_IFEXPR || k == NK_WHILE {
        nn.a = opt_cp_node(n.a);
        nn.b = opt_cp_node(n.b);
        nn.c = opt_cp_node(n.c);
    } else if k == NK_BLOCK {
        let so, sl = opt_cp_node_list(n.a, n.b);
        nn.a = so;
        nn.b = sl;
        nn.c = opt_cp_node(n.c);
    } else if k == NK_RETURN {
        let vo, vl = opt_cp_node_list(n.a, n.b);
        nn.a = vo;
        nn.b = vl;
    } else if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG1) != 0 {
            nn.c = opt_cp_node(n.c);
        } else if (n.flags & NF_FLAG0) != 0 {
            nn.a = opt_cp_node(n.a);
            nn.b = opt_cp_node(n.b);
        } else {
            let eo, el = opt_cp_node_list(n.a, n.b);
            nn.a = eo;
            nn.b = el;
        }
    } else if k == NK_STRUCTLIT {
        var sd = g_ast_slits[n.b as i64];
        let ibase = g_opt_tmp_inits.len;
        var i: u32 = 0;
        while i < sd.inits_len {
            var fi = g_ast_inits[(sd.inits_off + i) as i64];
            fi.val = opt_cp_node(fi.val);
            g_opt_tmp_inits.push(fi);
            i += 1;
        }
        let ioff = g_ast_inits.len as u32;
        var j = ibase;
        while j < g_opt_tmp_inits.len { g_ast_inits.push(g_opt_tmp_inits[j]); j += 1; }
        g_opt_tmp_inits.pop_n(g_opt_tmp_inits.len - ibase);
        sd.inits_off = ioff;
        sd.spread = opt_cp_node(sd.spread);
        let sid = g_ast_slits.len as u32;
        g_ast_slits.push(sd);
        nn.b = sid;
    } else if k == NK_MATCHEXPR {
        nn.a = opt_cp_node(n.a);
        let abase = g_opt_tmp_arms.len;
        var i: u32 = 0;
        while i < n.c {
            let aidx = (n.b + i) as i64;
            var arm = g_ast_arms[aidx];
            let pbase = g_opt_tmp_pitems.len;
            var pi: u32 = 0;
            while pi < arm.items_len {
                var pit = g_ast_patitems[(arm.items_off + pi) as i64];
                pit.lo = opt_cp_node(pit.lo);
                if pit.hi != NO_ID { pit.hi = opt_cp_node(pit.hi); }
                g_opt_tmp_pitems.push(pit);
                pi += 1;
            }
            let poff = g_ast_patitems.len as u32;
            var pj = pbase;
            while pj < g_opt_tmp_pitems.len { g_ast_patitems.push(g_opt_tmp_pitems[pj]); pj += 1; }
            g_opt_tmp_pitems.pop_n(g_opt_tmp_pitems.len - pbase);
            arm.items_off = poff;
            arm.body = opt_cp_node(arm.body);
            g_opt_tmp_arms.push(arm);
            let old_b = if aidx < g_tc_arm_binder.len { g_tc_arm_binder[aidx] } else { NO_ID };
            g_opt_tmp_arm_b.push(opt_inl_remap(old_b));
            g_opt_tmp_arm_ro.push(if aidx < g_tc_arm_rng_off.len { g_tc_arm_rng_off[aidx] } else { 0 });
            g_opt_tmp_arm_rl.push(if aidx < g_tc_arm_rng_len.len { g_tc_arm_rng_len[aidx] } else { 0 });
            i += 1;
        }
        let aoff = g_ast_arms.len as u32;
        var aj = abase;
        while aj < g_opt_tmp_arms.len {
            g_ast_arms.push(g_opt_tmp_arms[aj]);
            tc_ensure_node_tables();
            let na = g_ast_arms.len - 1;
            g_tc_arm_binder[na] = g_opt_tmp_arm_b[aj];
            g_tc_arm_rng_off[na] = g_opt_tmp_arm_ro[aj];
            g_tc_arm_rng_len[na] = g_opt_tmp_arm_rl[aj];
            aj += 1;
        }
        let cnt = g_opt_tmp_arms.len - abase;
        g_opt_tmp_arms.pop_n(cnt);
        g_opt_tmp_arm_b.pop_n(cnt);
        g_opt_tmp_arm_ro.pop_n(cnt);
        g_opt_tmp_arm_rl.pop_n(cnt);
        nn.b = aoff;
    } else if k == NK_FORLOOP {
        var fd = g_ast_fors[n.b as i64];
        fd.iter = opt_cp_node(fd.iter);
        fd.body = opt_cp_node(fd.body);
        let old_idx = if n.b < g_tc_for_idx.len { g_tc_for_idx[n.b as i64] } else { NO_ID };
        let fid = g_ast_fors.len as u32;
        g_ast_fors.push(fd);
        tc_ensure_node_tables();
        g_tc_for_idx[fid as i64] = opt_inl_remap(old_idx);
        nn.b = fid;
        new_sym = opt_inl_remap(orig_sym);
    } else if k == NK_VARDECL {
        var vd = g_ast_vardecls[n.b as i64];
        let io, il = opt_cp_node_list(vd.inits_off, vd.inits_len);
        vd.inits_off = io;
        vd.inits_len = il;
        let vdid = g_ast_vardecls.len as u32;
        g_ast_vardecls.push(vd);
        nn.b = vdid;
        if vd.names_len > 1 || vd.destruct_len > 0 {
            let ncnt = if vd.destruct_len > 0 { vd.destruct_len } else { vd.names_len };
            let vbase = g_opt_tmp_vars.len;
            var i: u32 = 0;
            while i < ncnt {
                g_opt_tmp_vars.push(opt_inl_remap(g_tc_var_ids[(orig_aux + i) as i64]));
                i += 1;
            }
            let voff = g_tc_var_ids.len as u32;
            var j = vbase;
            while j < g_opt_tmp_vars.len { g_tc_var_ids.push(g_opt_tmp_vars[j]); j += 1; }
            g_opt_tmp_vars.pop_n(g_opt_tmp_vars.len - vbase);
            new_aux = voff;
        } else {
            new_sym = opt_inl_remap(orig_sym);
        }
    } else if k == NK_INLINEBLOCK {
        nn.c = opt_cp_node(n.c);
    } else if k == NK_CALL {
        var cd = g_ast_calls[n.b as i64];
        var is_nested_call = false;
        if orig_sym != NO_ID && orig_sym < g_tc_specs.len && g_tc_specs[orig_sym as i64].lex_parent != NO_ID {
            is_nested_call = true;
        }
        if opt_has_cinfo(nid) {
            var ci = g_tc_calls[orig_aux as i64];
            var di: u32 = 0;
            while di < ci.dispatch_len {
                let ds = g_tc_spec_ids[(ci.dispatch_off + di) as i64];
                if ds != NO_ID && ds < g_tc_specs.len && g_tc_specs[ds as i64].lex_parent != NO_ID {
                    is_nested_call = true;
                }
                di += 1;
            }
            if ci.val_args_len > 0 {
                let a0_is_callee = n.a != NO_ID && g_tc_call_args[ci.val_args_off as i64] == n.a;
                let vbase = g_opt_tmp_nodes.len;
                var vi: u32 = 0;
                while vi < ci.val_args_len {
                    g_opt_tmp_nodes.push(opt_cp_node(g_tc_call_args[(ci.val_args_off + vi) as i64]));
                    vi += 1;
                }
                let va_off = g_tc_call_args.len as u32;
                var j = vbase;
                while j < g_opt_tmp_nodes.len { g_tc_call_args.push(g_opt_tmp_nodes[j]); j += 1; }
                g_opt_tmp_nodes.pop_n(g_opt_tmp_nodes.len - vbase);
                ci.val_args_off = va_off;
                if a0_is_callee {
                    nn.a = g_tc_call_args[va_off as i64];
                    let ao = g_ast_node_ids.len as u32;
                    var ai: u32 = 1;
                    while ai < ci.val_args_len { g_ast_node_ids.push(g_tc_call_args[(va_off + ai) as i64]); ai += 1; }
                    cd.args_off = ao;
                    cd.args_len = ci.val_args_len - 1;
                } else if n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_DOT {
                    var dn = g_ast_nodes[n.a as i64];
                    dn.a = g_tc_call_args[va_off as i64];
                    let nd_id = ast_new_node(dn);
                    tc_ensure_node_tables();
                    g_tc_nty[nd_id as i64] = tc_get_node_ty(n.a);
                    g_tc_nsym[nd_id as i64] = g_tc_nsym[n.a as i64];
                    g_tc_naux[nd_id as i64] = g_tc_naux[n.a as i64];
                    g_tc_nbi[nd_id as i64] = g_tc_nbi[n.a as i64];
                    g_tc_nflags[nd_id as i64] = g_tc_nflags[n.a as i64];
                    nn.a = nd_id;
                    let ao = g_ast_node_ids.len as u32;
                    var ai: u32 = 1;
                    while ai < ci.val_args_len { g_ast_node_ids.push(g_tc_call_args[(va_off + ai) as i64]); ai += 1; }
                    cd.args_off = ao;
                    cd.args_len = ci.val_args_len - 1;
                } else {
                    nn.a = opt_cp_node(n.a);
                    let ao = g_ast_node_ids.len as u32;
                    var ai: u32 = 0;
                    while ai < ci.val_args_len { g_ast_node_ids.push(g_tc_call_args[(va_off + ai) as i64]); ai += 1; }
                    cd.args_off = ao;
                    cd.args_len = ci.val_args_len;
                }
            } else {
                nn.a = opt_cp_node(n.a);
                let ao, al = opt_cp_node_list(cd.args_off, cd.args_len);
                cd.args_off = ao;
                cd.args_len = al;
            }
            if ci.fv_params_len > 0 {
                let pbase = g_opt_tmp_vars.len;
                var pi: u32 = 0;
                while pi < ci.fv_params_len {
                    g_opt_tmp_vars.push(opt_inl_remap(g_tc_var_ids[(ci.fv_params_off + pi) as i64]));
                    pi += 1;
                }
                let poff = g_tc_var_ids.len as u32;
                var pj = pbase;
                while pj < g_opt_tmp_vars.len { g_tc_var_ids.push(g_opt_tmp_vars[pj]); pj += 1; }
                g_opt_tmp_vars.pop_n(g_opt_tmp_vars.len - pbase);
                ci.fv_params_off = poff;
            }
            if ci.fv_body != NO_ID { ci.fv_body = opt_cp_node(ci.fv_body); }
            if ci.default_init != NO_ID { ci.default_init = opt_cp_node(ci.default_init); }
            if ci.scope_ctrl != NO_ID { ci.scope_ctrl = opt_inl_remap(ci.scope_ctrl); }
            if ci.task_loans_len > 0 {
                let lbase = g_opt_tmp_vars.len;
                var li: u32 = 0;
                while li < ci.task_loans_len {
                    g_opt_tmp_vars.push(opt_inl_remap(g_tc_task_loans[(ci.task_loans_off + li) as i64]));
                    li += 1;
                }
                let loff = g_tc_task_loans.len as u32;
                var lj = lbase;
                while lj < g_opt_tmp_vars.len { g_tc_task_loans.push(g_opt_tmp_vars[lj]); lj += 1; }
                g_opt_tmp_vars.pop_n(g_opt_tmp_vars.len - lbase);
                ci.task_loans_off = loff;
            }
            if ci.task_slots_len > 0 {
                let soff = g_tc_task_slots.len as u32;
                var si_l: u32 = 0;
                while si_l < ci.task_slots_len {
                    var sl = g_tc_task_slots[(ci.task_slots_off + si_l) as i64];
                    if sl.owner != NO_ID { sl.owner = opt_inl_remap(sl.owner); }
                    if sl.local != NO_ID { sl.local = opt_inl_remap(sl.local); }
                    g_tc_task_slots.push(sl);
                    si_l += 1;
                }
                ci.task_slots_off = soff;
            }
            if ci.scope_loans_len > 0 {
                let r_off = g_tc_scope_loan_runs.len as u32;
                var ri_l: u32 = 0;
                while ri_l < ci.scope_loans_len {
                    let run = g_tc_scope_loan_runs[(ci.scope_loans_off + ri_l) as i64];
                    let loff = g_tc_task_loans.len as u32;
                    var li: u32 = 0;
                    while li < run.len {
                        g_tc_task_loans.push(opt_inl_remap(g_tc_task_loans[(run.off + li) as i64]));
                        li += 1;
                    }
                    g_tc_scope_loan_runs.push(TcIdRun { off: loff, len: run.len });
                    ri_l += 1;
                }
                ci.scope_loans_off = r_off;
            }
            if ci.scope_res_len > 0 {
                let r_off = g_tc_scope_res_runs.len as u32;
                var ri_r: u32 = 0;
                while ri_r < ci.scope_res_len {
                    let run = g_tc_scope_res_runs[(ci.scope_res_off + ri_r) as i64];
                    let loff = g_tc_task_res_owners.len as u32;
                    var li: u32 = 0;
                    while li < run.len {
                        g_tc_task_res_owners.push(opt_inl_remap(g_tc_task_res_owners[(run.off + li) as i64]));
                        li += 1;
                    }
                    g_tc_scope_res_runs.push(TcScopeResizeRun { off: loff, len: run.len });
                    ri_r += 1;
                }
                ci.scope_res_off = r_off;
            }
            if ci.scope_slots_len > 0 {
                let r_off = g_tc_scope_slot_runs.len as u32;
                var ri_s: u32 = 0;
                while ri_s < ci.scope_slots_len {
                    let run = g_tc_scope_slot_runs[(ci.scope_slots_off + ri_s) as i64];
                    let soff = g_tc_task_slots.len as u32;
                    var si_s: u32 = 0;
                    while si_s < run.len {
                        var sl = g_tc_task_slots[(run.off + si_s) as i64];
                        if sl.owner != NO_ID { sl.owner = opt_inl_remap(sl.owner); }
                        if sl.local != NO_ID { sl.local = opt_inl_remap(sl.local); }
                        g_tc_task_slots.push(sl);
                        si_s += 1;
                    }
                    g_tc_scope_slot_runs.push(TcIdRun { off: soff, len: run.len });
                    ri_s += 1;
                }
                ci.scope_slots_off = r_off;
            }
            ci.fvremap_off = 0;
            ci.fvremap_len = 0;
            let new_cid = g_tc_calls.len as u32;
            g_tc_calls.push(ci);
            new_aux = new_cid;
        } else {
            nn.a = opt_cp_node(n.a);
            let ao, al = opt_cp_node_list(cd.args_off, cd.args_len);
            cd.args_off = ao;
            cd.args_len = al;
            if (orig_fl & TCNF_HAS_DEFAULTINIT) != 0 && orig_aux != NO_ID {
                new_aux = opt_cp_node(orig_aux);
            }
        }
        let call_data_id = g_ast_calls.len as u32;
        g_ast_calls.push(cd);
        nn.b = call_data_id;
        if g_inl_atsite && opt_is_stdlib_file(nn.fileidx) {
            nn.fileidx = g_inl_site_fileidx;
            nn.line = g_inl_site_line;
            nn.col = g_inl_site_col;
            nn.end_line = 0;
            nn.end_col = 0;
        }
        let out_id = ast_new_node(nn);
        tc_ensure_node_tables();
        g_tc_nty[out_id as i64] = orig_ty;
        g_tc_nsym[out_id as i64] = new_sym;
        g_tc_naux[out_id as i64] = new_aux;
        g_tc_nbi[out_id as i64] = orig_bi;
        g_tc_nflags[out_id as i64] = new_fl;
        if is_nested_call {
            g_inl_nested_from.push(nid);
            g_inl_nested_to.push(out_id);
        }
        if (orig_fl & TCNF_TASK_BOX) != 0 {
            var tbi_c: i64 = g_tc_task_boxes.len - 1;
            while tbi_c >= 0 {
                if g_tc_task_boxes[tbi_c].nid == nid {
                    g_tc_task_boxes.push(TcTaskBox {
                        nid:       out_id,
                        child_sp:  g_tc_task_boxes[tbi_c].child_sp,
                        erased_sp: g_tc_task_boxes[tbi_c].erased_sp,
                    });
                    break;
                }
                tbi_c -= 1;
            }
        }
        return out_id;
    }

    if g_inl_atsite && opt_is_stdlib_file(nn.fileidx) {
        nn.fileidx = g_inl_site_fileidx;
        nn.line = g_inl_site_line;
        nn.col = g_inl_site_col;
        nn.end_line = 0;
        nn.end_col = 0;
    }
    let out_id = ast_new_node(nn);
    tc_ensure_node_tables();
    g_tc_nty[out_id as i64] = orig_ty;
    g_tc_nsym[out_id as i64] = new_sym;
    g_tc_naux[out_id as i64] = new_aux;
    g_tc_nbi[out_id as i64] = orig_bi;
    g_tc_nflags[out_id as i64] = new_fl;
    if (orig_fl & TCNF_TASK_BOX) != 0 {
        var tbi: i64 = g_tc_task_boxes.len - 1;
        while tbi >= 0 {
            if g_tc_task_boxes[tbi].nid == nid {
                g_tc_task_boxes.push(TcTaskBox {
                    nid:       out_id,
                    child_sp:  g_tc_task_boxes[tbi].child_sp,
                    erased_sp: g_tc_task_boxes[tbi].erased_sp,
                });
                break;
            }
            tbi -= 1;
        }
    }
    return out_id;
}

// ============================================================================
// Inlining (`TryInline`, `src/optimize.h:818-929`)
// ============================================================================

fn opt_restore_inline_val(v: u32, dst_ty: u32) -> u32 {
    let from = tc_get_node_ty(v);
    if opt_same_type(from, dst_ty) { return v; }
    if from == NO_ID || dst_ty == NO_ID { return NO_ID; }
    let ft = g_ast_types[from as i64];
    let tt = g_ast_types[dst_ty as i64];
    var ok = ft.kind == TY_INT && tt.kind == TY_INT && (tt.flags & TYF_HAS_IX) == 0 &&
             tc_implicit_int(ft.storage, tt.storage);
    if !ok && ft.kind == TY_FLT && tt.kind == TY_FLT && opt_is_f32(from) && !opt_is_f32(dst_ty) {
        ok = true;
    }
    if !ok { return NO_ID; }
    let vn = g_ast_nodes[v as i64];
    if vn.kind == NK_INTLIT && vn.c == NO_ID && tt.kind == TY_INT {
        let iidx = g_ast_i64s.len as u32;
        g_ast_i64s.push(g_ast_i64s[vn.a as i64]);
        let r = ast_new_node(AstNode {
            kind:    NK_INTLIT,
            flags:   vn.flags,
            fileidx: vn.fileidx,
            line:    vn.line,
            col:     vn.col,
            a:       iidx,
            text:    vn.text,
        });
        tc_ensure_node_tables();
        tc_set_node_ty(r, dst_ty);
        return r;
    }
    if vn.kind == NK_FLTLIT && vn.c == NO_ID && tt.kind == TY_FLT {
        let fv = g_ast_f64s[vn.a as i64];
        let fidx = g_ast_f64s.len as u32;
        g_ast_f64s.push(if opt_is_f32(from) { fv as f32 } else { fv });
        let r = ast_new_node(AstNode {
            kind:    NK_FLTLIT,
            fileidx: vn.fileidx,
            line:    vn.line,
            col:     vn.col,
            a:       fidx,
        });
        tc_ensure_node_tables();
        tc_set_node_ty(r, dst_ty);
        return r;
    }
    let a = ast_new_node(AstNode {
        kind:    NK_ASCAST,
        fileidx: vn.fileidx,
        line:    vn.line,
        col:     vn.col,
        a:       v,
        b:       dst_ty,
    });
    tc_ensure_node_tables();
    tc_set_node_ty(a, dst_ty);
    return a;
}

recursive fn opt_try_inline(call_nid: u32) -> u32 {
    if !g_opt_caninline { return NO_ID; }
    let bi = if call_nid < g_tc_nbi.len { g_tc_nbi[call_nid as i64] } else { B_NONE };
    if bi != B_NONE { return NO_ID; }
    let K = g_tc_nsym[call_nid as i64];
    if K == NO_ID || K >= g_tc_specs.len { return NO_ID; }
    if !opt_has_cinfo(call_nid) { return NO_ID; }
    let ci = g_tc_calls[g_tc_naux[call_nid as i64] as i64];
    if ci.dispatch_len > 0 { return NO_ID; }
    let ksp = g_tc_specs[K as i64];
    let kfn = g_ast_fns[ksp.fn_id as i64];
    if (kfn.flags2 & (FNF2_TASK_JOIN | FNF2_TASK_STAGE)) != 0 { return NO_ID; }
    if kfn.contracts_len > 0 {
        if (ksp.flags & SPF_OUTOFLINE) == 0 && (kfn.flags & (FNF_SIMD | FNF_REC)) == 0 &&
           (ksp.flags & SPF_INCYCLE) == 0 {
            g_tc_specs[K as i64].flags = g_tc_specs[K as i64].flags | SPF_CINLINE;
        }
        return NO_ID;
    }
    if (ksp.flags & SPF_LIVE) == 0 || ksp.body == NO_ID { return NO_ID; }
    let info = g_opt_info[K as i64];
    let ncuhere = if g_opt_loopdepth > 0 && g_opt_colddepth == 0 { g_opt_ncu * OPT_LOOPNCU } else { g_opt_ncu };
    let small = ((kfn.flags & FNF_INLINE) != 0 && g_opt_nc > 0) ||
                info.nodecount < g_opt_nc ||
                info.nodecount * ksp.uses < ncuhere;
    if (info.flags & OIF_NOINLINE) != 0 {
        if (info.flags & OIF_CINLINABLE) != 0 && small && (ksp.flags & SPF_OUTOFLINE) == 0 {
            g_tc_specs[K as i64].flags = g_tc_specs[K as i64].flags | SPF_CINLINE;
        }
        return NO_ID;
    }
    if g_opt_curspec != NO_ID {
        let csp = g_tc_specs[g_opt_curspec as i64];
        if (csp.flags & SPF_INCYCLE) != 0 || (g_ast_fns[csp.fn_id as i64].flags & FNF_REC) != 0 {
            if (ksp.flags & SPF_OUTOFLINE) == 0 && (kfn.flags & (FNF_SIMD | FNF_REC)) == 0 &&
               (ksp.flags & SPF_INCYCLE) == 0 && small &&
               ((info.flags & OIF_NOINLINE) == 0 || (info.flags & OIF_CINLINABLE) != 0) {
                g_tc_specs[K as i64].flags = g_tc_specs[K as i64].flags | SPF_CINLINE;
            }
            return NO_ID;
        }
    }
    if !small && ksp.uses == 1 && g_opt_colddepth > 0 {
        g_tc_specs[K as i64].flags = g_tc_specs[K as i64].flags | SPF_OUTOFLINE;
        return NO_ID;
    }
    if !((ksp.uses == 1 && info.nodecount <= OPT_ONCEMAX) || small) { return NO_ID; }
    if g_opt_depth + info.nest > OPT_MAXNEST { return NO_ID; }
    if (info.flags & OIF_NESTEDCALLS) != 0 && g_opt_curspec == NO_ID { return NO_ID; }
    if ci.val_args_len != ksp.params_len { return NO_ID; }
    if !small && g_opt_deferonce && g_opt_branchdepth > 0 && g_opt_loopdepth == 0 {
        g_opt_deferred.push(K);
        return NO_ID;
    }

    opt_inl_begin(K, g_opt_curspec, (info.flags & OIF_NESTEDCALLS) != 0, call_nid);
    var fi_r: u32 = 0;
    while fi_r < ci.fvremap_len {
        let p = g_tc_fvremaps[(ci.fvremap_off + fi_r) as i64];
        opt_inl_set_outer(p.from_vid, p.to_vid);
        fi_r += 1;
    }
    let dbase = g_opt_tmp_nodes2.len;
    var pi: u32 = 0;
    while pi < ksp.params_len {
        let pv = g_tc_var_ids[(ksp.params_off + pi) as i64];
        let arg = g_tc_call_args[(ci.val_args_off + pi) as i64];
        let vd = opt_inl_bind_arg(pv, arg, call_nid);
        if vd != NO_ID { g_opt_tmp_nodes2.push(vd); }
        pi += 1;
    }
    let body = opt_cp_node(ksp.body);
    opt_inl_finish();
    let dcnt = g_opt_tmp_nodes2.len - dbase;
    if dcnt > 0 {
        let bn = g_ast_nodes[body as i64];
        let soff = g_ast_node_ids.len as u32;
        var di = dbase;
        while di < g_opt_tmp_nodes2.len { g_ast_node_ids.push(g_opt_tmp_nodes2[di]); di += 1; }
        var si: u32 = 0;
        while si < bn.b { g_ast_node_ids.push(g_ast_node_ids[(bn.a + si) as i64]); si += 1; }
        g_ast_nodes[body as i64].a = soff;
        g_ast_nodes[body as i64].b = (dcnt as u32) + bn.b;
        g_opt_tmp_nodes2.pop_n(dcnt);
    }
    let cn = g_ast_nodes[call_nid as i64];
    let cty = tc_get_node_ty(call_nid);
    let ib = ast_new_node(AstNode {
        kind:    NK_INLINEBLOCK,
        fileidx: cn.fileidx,
        line:    cn.line,
        col:     cn.col,
        a:       ksp.fn_id,
        b:       K,
        c:       body,
    });
    tc_ensure_node_tables();
    tc_set_node_ty(ib, cty);
    g_opt_inlined += 1;
    // Re-fold newly spliced body
    opt_block(body);

    let lim_ret_cap = ksp.rets_len == 1 && g_tc_type_ids[ksp.rets_off as i64] != NO_ID &&
                      g_ast_types[g_tc_type_ids[ksp.rets_off as i64] as i64].kind == TY_ARRAY &&
                      g_ast_types[g_tc_type_ids[ksp.rets_off as i64] as i64].akind == AK_LIMITED &&
                      tc_class_of(g_tc_type_ids[ksp.rets_off as i64]) == SC_FIXED;
    let bn2 = g_ast_nodes[body as i64];
    if !lim_ret_cap && bn2.b == 0 && bn2.c != NO_ID && !opt_returns_to(bn2.c, ksp.fn_id) {
        let rv = opt_restore_inline_val(bn2.c, cty);
        if rv != NO_ID { return rv; }
    }
    if bn2.b == 0 && bn2.c == NO_ID { return opt_empty_block(call_nid); }
    if !lim_ret_cap && bn2.b == 1 && bn2.c == NO_ID {
        let st0 = g_ast_node_ids[bn2.a as i64];
        let stn = g_ast_nodes[st0 as i64];
        if stn.kind == NK_RETURN && g_tc_naux[st0 as i64] == ksp.fn_id {
            if stn.b == 0 { return opt_empty_block(call_nid); }
            if stn.b == 1 {
                let rv0 = g_ast_node_ids[stn.a as i64];
                if !opt_returns_to(rv0, ksp.fn_id) {
                    let rv = opt_restore_inline_val(rv0, cty);
                    if rv != NO_ID { return rv; }
                }
            }
        }
    }
    return ib;
}

// ============================================================================
// Core Fold / Propagate / Inline Walk (`Opt`, `src/optimize.h:1219-1653`)
// ============================================================================

recursive fn opt_in(parent: u32, ch: u32) -> u32 {
    if ch == NO_ID { return NO_ID; }
    let k = opt_around(parent, ch);
    g_opt_depth += k;
    let r = opt_node(ch);
    g_opt_depth -= k;
    return r;
}

fn opt_is_viewed(nid: u32) -> bool {
    if g_opt_viewed == nid { return true; }
    let tid = tc_get_node_ty(nid);
    return tid != NO_ID && g_ast_types[tid as i64].kind == TY_SLICE;
}

recursive fn opt_viewed(nid: u32, anytype: bool) -> u32 {
    if nid == NO_ID { return NO_ID; }
    let outer = g_opt_viewed;
    g_opt_viewed = nid;
    let r = opt_node(nid);
    g_opt_viewed = outer;
    if r == nid { return r; }
    let needs_wrap = if anytype { opt_is_path(r) } else { opt_names_storage(r) };
    if !needs_wrap { return r; }
    let rn = g_ast_nodes[r as i64];
    let b = ast_new_node(AstNode {
        kind:    NK_BLOCK,
        fileidx: rn.fileidx,
        line:    rn.line,
        col:     rn.col,
        a:       0,
        b:       0,
        c:       r,
    });
    tc_ensure_node_tables();
    let orig_ty = tc_get_node_ty(nid);
    tc_set_node_ty(b, if orig_ty != NO_ID { orig_ty } else { tc_get_node_ty(r) });
    return b;
}

fn opt_param_is_viewed(call_nid: u32, pos: u32) -> bool {
    var sp = g_tc_nsym[call_nid as i64];
    if sp == NO_ID && opt_has_cinfo(call_nid) {
        let ci = g_tc_calls[g_tc_naux[call_nid as i64] as i64];
        if ci.spec_id != NO_ID { sp = ci.spec_id; }
        else if ci.dispatch_len > 0 { sp = g_tc_spec_ids[ci.dispatch_off as i64]; }
    }
    if sp == NO_ID || sp >= g_tc_specs.len { return false; }
    let s = g_tc_specs[sp as i64];
    if pos >= s.argtypes_len { return false; }
    let pt = g_tc_type_ids[(s.argtypes_off + pos) as i64];
    return pt != NO_ID && g_ast_types[pt as i64].kind == TY_SLICE;
}

recursive fn opt_stmt(nid: u32) -> u32 {
    if nid == NO_ID { return NO_ID; }
    let n = g_ast_nodes[nid as i64];
    if n.kind == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        var i: u32 = 0;
        while i < vd.inits_len {
            let idx = (vd.inits_off + i) as i64;
            g_ast_node_ids[idx] = opt_node(g_ast_node_ids[idx]);
            i += 1;
        }
        if !g_opt_debug && vd.names_len == 1 && vd.inits_len == 1 {
            let d = g_tc_nsym[nid as i64];
            let init_n = g_ast_node_ids[vd.inits_off as i64];
            if d != NO_ID && d < g_tc_vars.len && opt_is_lit(init_n) && opt_unwritten(d) {
                opt_ensure_var_tables();
                g_opt_consts[d as i64] = init_n;
                if (g_tc_vars[d as i64].flags & VF_CAPTURED) == 0 { return NO_ID; }
            }
        }
        return nid;
    }
    let r = opt_node(nid);
    if r != NO_ID && g_ast_nodes[r as i64].kind == NK_BLOCK &&
       g_ast_nodes[r as i64].b == 0 && g_ast_nodes[r as i64].c == NO_ID {
        return NO_ID;
    }
    return r;
}

recursive fn opt_block(blk: u32) {
    if blk == NO_ID || g_ast_nodes[blk as i64].kind != NK_BLOCK { return; }
    g_opt_depth += 1;
    let bn = g_ast_nodes[blk as i64];
    let sbase = g_opt_tmp_nodes.len;
    var dead = false;
    var i: u32 = 0;
    while i < bn.b {
        if dead { break; }
        let st = g_ast_node_ids[(bn.a + i) as i64];
        let r = opt_stmt(st);
        if r != NO_ID {
            g_opt_tmp_nodes.push(r);
            if opt_jumps(r) { dead = true; }
        }
        i += 1;
    }
    let cnt = g_opt_tmp_nodes.len - sbase;
    if cnt == 0 {
        g_ast_nodes[blk as i64].a = 0;
        g_ast_nodes[blk as i64].b = 0;
    } else if cnt <= bn.b {
        var j: i64 = 0;
        while j < cnt {
            g_ast_node_ids[bn.a + j] = g_opt_tmp_nodes[sbase + j];
            j += 1;
        }
        g_ast_nodes[blk as i64].b = cnt as u32;
    } else {
        let soff = g_ast_node_ids.len as u32;
        var j: i64 = 0;
        while j < cnt {
            g_ast_node_ids.push(g_opt_tmp_nodes[sbase + j]);
            j += 1;
        }
        g_ast_nodes[blk as i64].a = soff;
        g_ast_nodes[blk as i64].b = cnt as u32;
    }
    g_opt_tmp_nodes.pop_n(cnt);
    if bn.c != NO_ID {
        if dead {
            g_ast_nodes[blk as i64].c = NO_ID;
            tc_set_node_ty(blk, g_tc_prim_void);
        } else {
            g_ast_nodes[blk as i64].c = opt_node(bn.c);
        }
    }
    g_opt_depth -= 1;
}

fn opt_cmp_i64(op: u8, a: i64, b: i64, at: u32) -> u32 {
    if op == TK_LT { return opt_new_bool(at, a < b); }
    if op == TK_GT { return opt_new_bool(at, a > b); }
    if op == TK_LTEQ { return opt_new_bool(at, a <= b); }
    if op == TK_GTEQ { return opt_new_bool(at, a >= b); }
    if op == TK_EQ { return opt_new_bool(at, a == b); }
    if op == TK_NEQ { return opt_new_bool(at, a != b); }
    return NO_ID;
}

fn opt_cmp_u64(op: u8, a: u64, b: u64, at: u32) -> u32 {
    if op == TK_LT { return opt_new_bool(at, a < b); }
    if op == TK_GT { return opt_new_bool(at, a > b); }
    if op == TK_LTEQ { return opt_new_bool(at, a <= b); }
    if op == TK_GTEQ { return opt_new_bool(at, a >= b); }
    if op == TK_EQ { return opt_new_bool(at, a == b); }
    if op == TK_NEQ { return opt_new_bool(at, a != b); }
    return NO_ID;
}

fn opt_cmp_f64(op: u8, a: f64, b: f64, at: u32) -> u32 {
    if op == TK_LT { return opt_new_bool(at, a < b); }
    if op == TK_GT { return opt_new_bool(at, a > b); }
    if op == TK_LTEQ { return opt_new_bool(at, a <= b); }
    if op == TK_GTEQ { return opt_new_bool(at, a >= b); }
    if op == TK_EQ { return opt_new_bool(at, a == b); }
    if op == TK_NEQ { return opt_new_bool(at, a != b); }
    return NO_ID;
}

recursive fn opt_node(nid: u32) -> u32 {
    if nid == NO_ID { return NO_ID; }
    if g_ast_nodes[nid as i64].kind == NK_BLOCK {
        opt_block(nid);
        let bn = g_ast_nodes[nid as i64];
        if bn.b == 0 && bn.c != NO_ID { return bn.c; }
        return nid;
    }
    return opt_nonblock(nid);
}

// Avoid retaining all other node handlers' temporaries across a block tail.
recursive fn opt_nonblock(nid: u32) -> u32 {
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_INTLIT || k == NK_FLTLIT || k == NK_BOOLLIT || k == NK_STRLIT ||
       k == NK_NULLLIT || k == NK_SELFREF || k == NK_CONTINUE || k == NK_FNDECL {
        return nid;
    }
    if k == NK_DEFER {
        opt_block(n.a);
        if n.a != NO_ID && g_ast_nodes[n.a as i64].b == 0 && g_ast_nodes[n.a as i64].c == NO_ID {
            return n.a;
        }
        return nid;
    }
    if k == NK_IDENT {
        let vid = g_tc_nsym[nid as i64];
        if vid != NO_ID && vid < g_opt_consts.len && g_opt_consts[vid as i64] != NO_ID {
            g_opt_propagated += 1;
            return opt_clone_lit(g_opt_consts[vid as i64], tc_get_node_ty(nid));
        }
        return nid;
    }
    if k == NK_UNARY {
        let ch = if n.op == TK_BITAND { opt_viewed(n.a, false) } else { opt_node(n.a) };
        g_ast_nodes[nid as i64].a = ch;
        let cn = g_ast_nodes[ch as i64];
        if n.op == TK_MINUS {
            if cn.kind == NK_INTLIT {
                let ot = opt_int_type_of(ch);
                if ot != NO_ID {
                    let v = g_ast_i64s[cn.a as i64];
                    let min64: i64 = (((1 as u64) << 63) as i64);
                    if (cn.flags & NF_FLAG0) != 0 {
                        if v == min64 { return opt_new_int(nid, min64); }
                    } else if v != min64 && tc_fits_int_storage(-v, false, g_ast_types[ot as i64].storage) {
                        return opt_new_int(nid, -v);
                    }
                }
            } else if cn.kind == NK_FLTLIT {
                return opt_new_flt(nid, -g_ast_f64s[cn.a as i64]);
            }
        } else if n.op == TK_BITNOT {
            if cn.kind == NK_INTLIT {
                let ot = opt_int_type_of(ch);
                if ot != NO_ID {
                    return opt_new_int(nid, tc_wrap_storage(~g_ast_i64s[cn.a as i64], g_ast_types[ot as i64].storage));
                }
            }
        } else if n.op == TK_NOT {
            if cn.kind == NK_BOOLLIT {
                return opt_new_bool(nid, (cn.flags & NF_FLAG0) == 0);
            }
        }
        return nid;
    }
    if k == NK_BINARY {
        let op = n.op;
        if op == TK_QQUESTION {
            g_ast_nodes[nid as i64].a = opt_node(n.a);
            g_opt_branchdepth += 1;
            g_ast_nodes[nid as i64].b = opt_in(nid, n.b);
            g_opt_branchdepth -= 1;
            return nid;
        }
        if op == TK_ANDAND || op == TK_OROR {
            let l = opt_node(n.a);
            g_ast_nodes[nid as i64].a = l;
            if g_ast_nodes[l as i64].kind == NK_BOOLLIT {
                let lv = (g_ast_nodes[l as i64].flags & NF_FLAG0) != 0;
                g_opt_folded += 1;
                if op == TK_ANDAND { return if lv { opt_node(n.b) } else { l }; }
                return if lv { l } else { opt_node(n.b) };
            }
            g_opt_branchdepth += 1;
            let r = opt_in(nid, n.b);
            g_ast_nodes[nid as i64].b = r;
            g_opt_branchdepth -= 1;
            if g_ast_nodes[r as i64].kind == NK_BOOLLIT {
                let rv = (g_ast_nodes[r as i64].flags & NF_FLAG0) != 0;
                if op == TK_ANDAND && rv { g_opt_folded += 1; return l; }
                if op == TK_OROR && !rv { g_opt_folded += 1; return l; }
            }
            return nid;
        }
        let l = opt_node(n.a);
        let r = opt_node(n.b);
        g_ast_nodes[nid as i64].a = l;
        g_ast_nodes[nid as i64].b = r;
        let ln = g_ast_nodes[l as i64];
        let rn = g_ast_nodes[r as i64];
        if ln.kind == NK_INTLIT && rn.kind == NK_INTLIT {
            var ot = opt_int_type_of(l);
            if ot == NO_ID { return nid; }
            if op != TK_SHL && op != TK_SHR {
                let rt_op = opt_int_type_of(r);
                if rt_op != NO_ID {
                    let ls_b = g_ast_types[ot as i64].storage;
                    let rs_b = g_ast_types[rt_op as i64].storage;
                    if ls_b != rs_b {
                        if tc_implicit_int(ls_b, rs_b) { ot = rt_op; }
                        else if tc_implicit_int(rs_b, ls_b) {}
                        else if tc_int_bits(rs_b) > tc_int_bits(ls_b) { ot = rt_op; }
                    }
                }
            }
            let st = g_ast_types[ot as i64].storage;
            let lv = g_ast_i64s[ln.a as i64];
            let rv = g_ast_i64s[rn.a as i64];
            let ok, res = opt_fold_int_op(op, lv, rv, st);
            if ok { return opt_new_int(nid, res); }
            let cmp = if ast_int_is_unsigned(st) { opt_cmp_u64(op, lv as u64, rv as u64, nid) }
                      else { opt_cmp_i64(op, lv, rv, nid) };
            return if cmp != NO_ID { cmp } else { nid };
        }
        if ln.kind == NK_FLTLIT && rn.kind == NK_FLTLIT {
            let f32m = opt_is_f32(tc_get_node_ty(l)) && opt_is_f32(tc_get_node_ty(r));
            var a = g_ast_f64s[ln.a as i64];
            var b = g_ast_f64s[rn.a as i64];
            if f32m { a = a as f32; b = b as f32; }
            if op == TK_PLUS { return opt_new_flt(nid, if f32m { (a + b) as f32 } else { a + b }); }
            if op == TK_MINUS { return opt_new_flt(nid, if f32m { (a - b) as f32 } else { a - b }); }
            if op == TK_MUL { return opt_new_flt(nid, if f32m { (a * b) as f32 } else { a * b }); }
            if op == TK_DIV { return opt_new_flt(nid, if f32m { (a / b) as f32 } else { a / b }); }
            let cmp = opt_cmp_f64(op, a, b, nid);
            return if cmp != NO_ID { cmp } else { nid };
        }
        if ln.kind == NK_BOOLLIT && rn.kind == NK_BOOLLIT && (op == TK_EQ || op == TK_NEQ) {
            let lv = (ln.flags & NF_FLAG0) != 0;
            let rv = (rn.flags & NF_FLAG0) != 0;
            return opt_new_bool(nid, (lv == rv) == (op == TK_EQ));
        }
        return nid;
    }
    if k == NK_DOT {
        if n.a == NO_ID { return nid; }
        let obj = if opt_dot_is_field(nid) && opt_is_viewed(nid) { opt_viewed(n.a, false) } else { opt_node(n.a) };
        g_ast_nodes[nid as i64].a = obj;
        let bi = if nid < g_tc_nbi.len { g_tc_nbi[nid as i64] } else { B_NONE };
        if (n.flags & NF_FLAG0) == 0 && (bi == B_LEN || bi == B_CAP) && g_ast_nodes[obj as i64].kind == NK_IDENT {
            var ot = tc_get_node_ty(obj);
            if ot != NO_ID && g_ast_types[ot as i64].kind == TY_REF && (g_ast_types[ot as i64].flags & TYF_OPTIONAL) == 0 {
                ot = g_ast_types[ot as i64].sub;
            }
            if ot != NO_ID && g_ast_types[ot as i64].kind == TY_ARRAY {
                let at = g_ast_types[ot as i64];
                let sz = tc_array_size(ot);
                if bi == B_LEN && at.akind == AK_FIXED && sz >= 0 { return opt_new_int(nid, sz); }
                if bi == B_CAP && at.akind == AK_LIMITED && at.size_expr != NO_ID && sz >= 0 { return opt_new_int(nid, sz); }
            }
        }
        return nid;
    }
    if k == NK_CALL {
        let cd = g_ast_calls[n.b as i64];
        if opt_has_cinfo(nid) {
            let cid = g_tc_naux[nid as i64] as i64;
            let ci = g_tc_calls[cid];
            if ci.scope_ctrl != NO_ID {
                var ai: u32 = 0;
                while ai < cd.args_len {
                    let idx = (cd.args_off + ai) as i64;
                    g_ast_node_ids[idx] = opt_in(nid, g_ast_node_ids[idx]);
                    ai += 1;
                }
                if ci.fv_body != NO_ID {
                    if g_ast_nodes[ci.fv_body as i64].kind == NK_BLOCK {
                        opt_block(ci.fv_body);
                    } else {
                        g_tc_calls[cid].fv_body = opt_node(ci.fv_body);
                    }
                }
                return nid;
            }
        }
        let ra_r = opt_try_reassoc(nid);
        if ra_r != NO_ID { return ra_r; }
        let bi = if nid < g_tc_nbi.len { g_tc_nbi[nid as i64] } else { B_NONE };
        let recv = bi != B_NONE && (comp_builtin_meta(bi).flags & BF_MEMBER) != 0;
        let has_d = n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_DOT;
        if has_d && (g_ast_nodes[n.a as i64].flags & NF_FLAG0) != 0 {
            g_ast_nodes[n.a as i64].a = opt_node(g_ast_nodes[n.a as i64].a);
            g_opt_branchdepth += 1;
            var ai: u32 = 0;
            while ai < cd.args_len {
                let idx = (cd.args_off + ai) as i64;
                g_ast_node_ids[idx] = opt_in(nid, g_ast_node_ids[idx]);
                ai += 1;
            }
            g_opt_branchdepth -= 1;
            return nid;
        }
        if opt_has_cinfo(nid) {
            let cid = g_tc_naux[nid as i64] as i64;
            let ci = g_tc_calls[cid];
            if ci.val_args_len > 0 {
                let a0_is_callee = n.a != NO_ID && g_tc_call_args[ci.val_args_off as i64] == n.a;
                let is_ufcs = has_d && !a0_is_callee;
                var vi: u32 = 0;
                while vi < ci.val_args_len {
                    let arg = g_tc_call_args[(ci.val_args_off + vi) as i64];
                    let pview = opt_param_is_viewed(nid, vi);
                    let na = if vi == 0 && is_ufcs {
                        if opt_hooked(nid, 0) { opt_viewed(arg, true) }
                        else if recv || pview { opt_viewed(arg, false) }
                        else { opt_node(arg) }
                    } else {
                        if opt_hooked(nid, vi) { opt_viewed(arg, true) }
                        else if (recv && !is_ufcs && vi == 0) || pview {
                            let k_a = opt_around(nid, arg);
                            g_opt_depth += k_a;
                            let r_v = opt_viewed(arg, false);
                            g_opt_depth -= k_a;
                            r_v
                        }
                        else { opt_in(nid, arg) }
                    };
                    g_tc_call_args[(ci.val_args_off + vi) as i64] = na;
                    if vi == 0 && a0_is_callee {
                        g_ast_nodes[nid as i64].a = na;
                    } else if vi == 0 && is_ufcs {
                        g_ast_nodes[n.a as i64].a = na;
                    } else if cd.argnames_len == 0 && ci.default_mask == 0 {
                        let a_idx = (vi as i64) - (if is_ufcs || a0_is_callee { 1 } else { 0 });
                        if a_idx >= 0 && a_idx < cd.args_len {
                            g_ast_node_ids[cd.args_off + a_idx] = na;
                        }
                    }
                    vi += 1;
                }
            } else {
                if has_d {
                    let dobj = g_ast_nodes[n.a as i64].a;
                    g_ast_nodes[n.a as i64].a = if opt_hooked(nid, 0) { opt_viewed(dobj, true) }
                                                else if recv { opt_viewed(dobj, false) }
                                                else { opt_node(dobj) };
                }
                var ai: u32 = 0;
                while ai < cd.args_len {
                    let idx = (cd.args_off + ai) as i64;
                    let arg = g_ast_node_ids[idx];
                    let ak = (ai as i64) + (if has_d { 1 } else { 0 });
                    g_ast_node_ids[idx] = if opt_hooked(nid, ak) { opt_viewed(arg, true) }
                                          else if recv && !has_d && ai == 0 { opt_viewed(arg, false) }
                                          else { opt_in(nid, arg) };
                    ai += 1;
                }
            }
            if ci.fv_body != NO_ID { opt_block(ci.fv_body); }
            if ci.default_init != NO_ID {
                g_tc_calls[cid].default_init = opt_node(ci.default_init);
            }
        } else {
            if has_d {
                let dobj = g_ast_nodes[n.a as i64].a;
                g_ast_nodes[n.a as i64].a = if opt_hooked(nid, 0) { opt_viewed(dobj, true) }
                                            else if recv { opt_viewed(dobj, false) }
                                            else { opt_node(dobj) };
            }
            var ai: u32 = 0;
            while ai < cd.args_len {
                let idx = (cd.args_off + ai) as i64;
                let arg = g_ast_node_ids[idx];
                let ak = (ai as i64) + (if has_d { 1 } else { 0 });
                g_ast_node_ids[idx] = if opt_hooked(nid, ak) { opt_viewed(arg, true) }
                                      else if recv && !has_d && ai == 0 { opt_viewed(arg, false) }
                                      else { opt_in(nid, arg) };
                ai += 1;
            }
            if nid < g_tc_nflags.len && (g_tc_nflags[nid as i64] & TCNF_HAS_DEFAULTINIT) != 0 && g_tc_naux[nid as i64] != NO_ID {
                g_tc_naux[nid as i64] = opt_node(g_tc_naux[nid as i64]);
            }
        }
        if bi == B_ASSERT {
            let first_a = if has_d { g_ast_nodes[n.a as i64].a }
                          else if cd.args_len > 0 { g_ast_node_ids[cd.args_off as i64] }
                          else { NO_ID };
            if first_a != NO_ID && g_ast_nodes[first_a as i64].kind == NK_BOOLLIT &&
               (g_ast_nodes[first_a as i64].flags & NF_FLAG0) != 0 {
                g_opt_folded += 1;
                return opt_empty_block(nid);
            }
        }
        if nid >= g_tc_nflags.len || (g_tc_nflags[nid as i64] & TCNF_TASK_BOX) == 0 {
            let inl_r = opt_try_inline(nid);
            if inl_r != NO_ID { return inl_r; }
            let bc_r = opt_try_basecase(nid);
            if bc_r != NO_ID { return bc_r; }
        }
        return nid;
    }
    if k == NK_INDEX {
        g_ast_nodes[nid as i64].a = if opt_is_viewed(nid) || !opt_code_free(n.b) { opt_viewed(n.a, false) } else { opt_node(n.a) };
        g_ast_nodes[nid as i64].b = opt_node(n.b);
        return nid;
    }
    if k == NK_SLICEEXPR {
        g_ast_nodes[nid as i64].a = opt_viewed(n.a, false);
        if n.b != NO_ID { g_ast_nodes[nid as i64].b = opt_node(n.b); }
        if n.c != NO_ID { g_ast_nodes[nid as i64].c = opt_node(n.c); }
        return nid;
    }
    if k == NK_ASCAST {
        let ch = opt_node(n.a);
        g_ast_nodes[nid as i64].a = ch;
        let tt_id = tc_get_node_ty(nid);
        if tt_id == NO_ID { return nid; }
        let tt = g_ast_types[tt_id as i64];
        if (tt.flags & TYF_HAS_IX) != 0 { return nid; }
        let unchk = (n.flags & NF_FLAG0) != 0;
        let cn = g_ast_nodes[ch as i64];
        if cn.kind == NK_INTLIT {
            let st_id = opt_int_type_of(ch);
            let iv = g_ast_i64s[cn.a as i64];
            let suns = iv < 0 && ((cn.flags & NF_FLAG0) != 0 || (st_id != NO_ID && g_ast_types[st_id as i64].storage == IS_U64));
            if tt.kind == TY_INT {
                if unchk { return opt_new_int(nid, tc_wrap_storage(iv, tt.storage)); }
                if tc_fits_int_storage(iv, suns, tt.storage) { return opt_new_int(nid, iv); }
            } else if tt.kind == TY_FLT {
                if suns { return nid; }
                if opt_is_f32(tt_id) { return opt_new_flt(nid, iv as f32); }
                return opt_new_flt(nid, iv);
            }
            return nid;
        }
        if cn.kind == NK_FLTLIT {
            let fv = g_ast_f64s[cn.a as i64];
            let d: f64 = if opt_is_f32(tc_get_node_ty(ch)) { fv as f32 } else { fv };
            if tt.kind == TY_INT {
                if d >= -9223372036854775808.0 && d < 9223372036854775808.0 {
                    let tv = d as! i64;
                    if unchk { return opt_new_int(nid, tc_wrap_storage(tv, tt.storage)); }
                    let tv_f: f64 = tv;
                    if tv_f == d && tc_fits_int_storage(tv, false, tt.storage) {
                        return opt_new_int(nid, tv);
                    }
                }
            } else if tt.kind == TY_FLT {
                return opt_new_flt(nid, if opt_is_f32(tt_id) { d as f32 } else { d });
            }
            return nid;
        }
        return nid;
    }
    if k == NK_RANGEEXPR {
        g_ast_nodes[nid as i64].a = opt_node(n.a);
        g_ast_nodes[nid as i64].b = opt_node(n.b);
        return nid;
    }
    if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG1) != 0 {
            g_ast_nodes[nid as i64].c = opt_node(n.c);
        } else if (n.flags & NF_FLAG0) != 0 {
            g_ast_nodes[nid as i64].a = opt_in(nid, n.a);
            g_ast_nodes[nid as i64].b = opt_node(n.b);
        } else {
            var i: u32 = 0;
            while i < n.b {
                let idx = (n.a + i) as i64;
                g_ast_node_ids[idx] = opt_node(g_ast_node_ids[idx]);
                i += 1;
            }
        }
        return nid;
    }
    if k == NK_STRUCTLIT {
        let sd = g_ast_slits[n.b as i64];
        if sd.spread != NO_ID { g_ast_slits[n.b as i64].spread = opt_node(sd.spread); }
        var i: u32 = 0;
        while i < sd.inits_len {
            let idx = (sd.inits_off + i) as i64;
            g_ast_inits[idx].val = opt_node(g_ast_inits[idx].val);
            i += 1;
        }
        return nid;
    }
    if k == NK_IFEXPR {
        let cond = opt_node(n.a);
        g_ast_nodes[nid as i64].a = cond;
        let my_ty = tc_get_node_ty(nid);
        if g_ast_nodes[cond as i64].kind == NK_BOOLLIT {
            let bv = (g_ast_nodes[cond as i64].flags & NF_FLAG0) != 0;
            let taken = if bv { n.b } else { n.c };
            if taken == NO_ID { g_opt_folded += 1; return opt_empty_block(nid); }
            if my_ty == NO_ID || g_ast_types[my_ty as i64].kind == TY_VOID || opt_same_type(tc_get_node_ty(taken), my_ty) {
                g_opt_folded += 1;
                return opt_node(taken);
            }
        }
        let flat = (n.flags & NF_FLAG0) != 0;
        let thenleaves = opt_leaves(n.b);
        let elseleaves = n.c != NO_ID && opt_leaves(n.c);
        let thencold: i32 = if thenleaves && !elseleaves && !flat { 1 } else { 0 };
        let elsecold: i32 = if elseleaves && (flat || !thenleaves) { 1 } else { 0 };
        let ka = opt_around(nid, n.b);
        g_opt_branchdepth += 1;
        g_opt_depth += ka;
        g_opt_colddepth += thencold;
        opt_block(n.b);
        g_opt_colddepth -= thencold;
        g_opt_depth -= ka;
        g_opt_colddepth += elsecold;
        if n.c != NO_ID { g_ast_nodes[nid as i64].c = opt_in(nid, n.c); }
        g_opt_colddepth -= elsecold;
        g_opt_branchdepth -= 1;
        return nid;
    }
    if k == NK_MATCHEXPR {
        let scr = opt_node(n.a);
        g_ast_nodes[nid as i64].a = scr;
        if g_ast_nodes[scr as i64].kind == NK_INTLIT {
            let st = opt_int_type_of(scr);
            let uns = st != NO_ID && ast_int_is_unsigned(g_ast_types[st as i64].storage);
            let iv = g_ast_i64s[g_ast_nodes[scr as i64].a as i64];
            var sel_arm: i64 = -1;
            var ai:      u32 = 0;
            while ai < n.c {
                let aidx = (n.b + ai) as i64;
                let arm = g_ast_arms[aidx];
                if arm.is_wildcard { sel_arm = aidx; break; }
                let roff = if aidx < g_tc_arm_rng_off.len { g_tc_arm_rng_off[aidx] } else { 0 };
                let rlen = if aidx < g_tc_arm_rng_len.len { g_tc_arm_rng_len[aidx] } else { 0 };
                var ri: u32 = 0;
                var hit = false;
                while ri < rlen {
                    let rg = g_tc_arm_ranges[(roff + ri) as i64];
                    if uns {
                        if (iv as u64) >= (rg.lo as u64) && (iv as u64) <= (rg.hi as u64) { hit = true; break; }
                    } else {
                        if iv >= rg.lo && iv <= rg.hi { hit = true; break; }
                    }
                    ri += 1;
                }
                if hit { sel_arm = aidx; break; }
                ai += 1;
            }
            let my_ty = tc_get_node_ty(nid);
            if sel_arm >= 0 {
                let sb = g_ast_arms[sel_arm].body;
                if my_ty == NO_ID || g_ast_types[my_ty as i64].kind == TY_VOID || opt_same_type(tc_get_node_ty(sb), my_ty) {
                    g_opt_folded += 1;
                    return opt_node(sb);
                }
            }
        }
        g_opt_branchdepth += 1;
        var ai: u32 = 0;
        while ai < n.c {
            let aidx = (n.b + ai) as i64;
            g_ast_arms[aidx].body = opt_in(nid, g_ast_arms[aidx].body);
            ai += 1;
        }
        g_opt_branchdepth -= 1;
        return nid;
    }
    if k == NK_EARLYBLOCK {
        opt_block(n.a);
        return nid;
    }
    if k == NK_WHILE {
        g_opt_loopdepth += 1;
        g_opt_loopnodes.push(nid);
        let cond = opt_in(nid, n.a);
        g_ast_nodes[nid as i64].a = cond;
        if g_ast_nodes[cond as i64].kind == NK_BOOLLIT && (g_ast_nodes[cond as i64].flags & NF_FLAG0) == 0 {
            g_opt_loopnodes.pop();
            g_opt_loopdepth -= 1;
            g_opt_folded += 1;
            return opt_empty_block(nid);
        }
        opt_block(n.b);
        g_opt_loopnodes.pop();
        g_opt_loopdepth -= 1;
        return nid;
    }
    if k == NK_LOOPEXPR {
        g_opt_loopdepth += 1;
        g_opt_loopnodes.push(nid);
        opt_block(n.a);
        g_opt_loopnodes.pop();
        g_opt_loopdepth -= 1;
        return nid;
    }
    if k == NK_FORLOOP {
        let fd = g_ast_fors[n.b as i64];
        g_ast_fors[n.b as i64].iter = opt_viewed(fd.iter, false);
        g_opt_loopdepth += 1;
        g_opt_loopnodes.push(nid);
        opt_block(fd.body);
        g_opt_loopnodes.pop();
        g_opt_loopdepth -= 1;
        return nid;
    }
    if k == NK_RETURN {
        var i: u32 = 0;
        while i < n.b {
            let idx = (n.a + i) as i64;
            g_ast_node_ids[idx] = opt_node(g_ast_node_ids[idx]);
            i += 1;
        }
        return nid;
    }
    if k == NK_BREAK {
        if n.a != NO_ID { g_ast_nodes[nid as i64].a = opt_node(n.a); }
        return nid;
    }
    if k == NK_ASSIGN {
        g_ast_nodes[nid as i64].a = opt_node(n.a);
        g_ast_nodes[nid as i64].b = opt_node(n.b);
        return nid;
    }
    if k == NK_INCDEC {
        g_ast_nodes[nid as i64].a = opt_node(n.a);
        return nid;
    }
    if k == NK_INLINEBLOCK {
        opt_block(n.c);
        return nid;
    }
    return nid;
}

fn opt_body(sp_id: u32) {
    let sp = g_tc_specs[sp_id as i64];
    let f = g_ast_fns[sp.fn_id as i64];
    if (f.flags2 & (FNF2_TASK_JOIN | FNF2_TASK_FLOW)) != 0 { return; }
    g_opt_deferonce = sp.uses > 1;
    g_opt_deferred.clear();
    opt_block(sp.body);
    g_opt_deferonce = false;
    if g_opt_deferred.len == 0 { return; }
    opt_scan(sp_id);
    let info = g_opt_info[sp_id as i64];
    let lim_u = (g_opt_ncu * OPT_LOOPNCU - 1) / sp.uses;
    let maxsize = if g_opt_nc - 1 > lim_u { g_opt_nc - 1 } else { lim_u };
    let inlinable = (info.flags & OIF_NOINLINE) == 0 && info.nodecount <= maxsize;
    var sz = info.nodecount;
    var any = false;
    var di: i64 = 0;
    while di < g_opt_deferred.len {
        let K = g_opt_deferred[di];
        let ksize = g_opt_info[K as i64].nodecount;
        if !inlinable || sz + ksize <= maxsize {
            sz += ksize;
            any = true;
        } else {
            g_tc_specs[K as i64].uses = sp.uses;
        }
        di += 1;
    }
    if any { opt_block(sp.body); }
}

fn opt_global(vd_nid: u32) {
    g_opt_depth = 1;
    let vd = g_ast_vardecls[g_ast_nodes[vd_nid as i64].b as i64];
    var i: u32 = 0;
    while i < vd.inits_len {
        let idx = (vd.inits_off + i) as i64;
        g_ast_node_ids[idx] = opt_node(g_ast_node_ids[idx]);
        i += 1;
    }
    g_opt_depth = 0;
    if vd.names_len == 1 && vd.inits_len == 1 {
        let d = g_tc_nsym[vd_nid as i64];
        let init_n = g_ast_node_ids[vd.inits_off as i64];
        if d != NO_ID && d < g_tc_vars.len && opt_is_lit(init_n) && opt_unwritten(d) {
            opt_ensure_var_tables();
            g_opt_consts[d as i64] = init_n;
        }
    }
}

// ============================================================================
// Base-Case Inlining (`src/optimize_basecase.h`)
// ============================================================================

fn opt_bc_fixed_type(tid: u32) -> bool {
    if tid == NO_ID { return false; }
    let t = g_ast_types[tid as i64];
    if t.kind == TY_INT { return t.storage != IS_VARINT; }
    if t.kind == TY_REF { return t.storage != IS_VARINT; }
    if t.kind == TY_FLT || t.kind == TY_BOOL || t.kind == TY_SLICE { return true; }
    if t.kind == TY_STRUCT {
        let si = if tid < g_tc_ty_inst.len { g_tc_ty_inst[tid as i64] } else { NO_ID };
        return si != NO_ID && si < g_tc_sinsts.len && g_tc_sinsts[si as i64].sclass == SC_FIXED;
    }
    if t.kind == TY_ENUM { return (t.flags & TYF_VARMODE) == 0; }
    if t.kind == TY_ARRAY { return t.akind == AK_FIXED; }
    return false;
}

recursive fn opt_bc_self_calls(nid: u32, sp_id: u32) -> i32 {
    if nid == NO_ID { return 0; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    var cnt: i32 = 0;
    if k == NK_CALL {
        let bi = if nid < g_tc_nbi.len { g_tc_nbi[nid as i64] } else { B_NONE };
        let has_disp = opt_has_cinfo(nid) && g_tc_calls[g_tc_naux[nid as i64] as i64].dispatch_len > 0;
        let ck = if n.a != NO_ID { g_ast_nodes[n.a as i64].kind } else { 255 };
        if g_tc_nsym[nid as i64] == sp_id && bi == B_NONE && !has_disp && (ck == NK_IDENT || ck == NK_DOT) {
            cnt += 1;
        }
        let cd = g_ast_calls[n.b as i64];
        if opt_has_cinfo(nid) {
            let ci = g_tc_calls[g_tc_naux[nid as i64] as i64];
            if ci.val_args_len > 0 {
                var vi: u32 = 0;
                while vi < ci.val_args_len { cnt += opt_bc_self_calls(g_tc_call_args[(ci.val_args_off + vi) as i64], sp_id); vi += 1; }
            } else {
                cnt += opt_bc_self_calls(n.a, sp_id);
                var i: u32 = 0;
                while i < cd.args_len { cnt += opt_bc_self_calls(g_ast_node_ids[(cd.args_off + i) as i64], sp_id); i += 1; }
            }
            if ci.fv_body != NO_ID { cnt += opt_bc_self_calls(ci.fv_body, sp_id); }
        } else {
            cnt += opt_bc_self_calls(n.a, sp_id);
            var i: u32 = 0;
            while i < cd.args_len { cnt += opt_bc_self_calls(g_ast_node_ids[(cd.args_off + i) as i64], sp_id); i += 1; }
        }
        return cnt;
    }
    if k == NK_UNARY || k == NK_ASCAST || k == NK_EARLYBLOCK || k == NK_LOOPEXPR ||
       k == NK_BREAK || k == NK_DEFER || k == NK_INCDEC || k == NK_DOT {
        return opt_bc_self_calls(n.a, sp_id);
    }
    if k == NK_BINARY || k == NK_INDEX || k == NK_RANGEEXPR || k == NK_WHILE || k == NK_ASSIGN {
        return opt_bc_self_calls(n.a, sp_id) + opt_bc_self_calls(n.b, sp_id);
    }
    if k == NK_SLICEEXPR || k == NK_IFEXPR {
        return opt_bc_self_calls(n.a, sp_id) + opt_bc_self_calls(n.b, sp_id) + opt_bc_self_calls(n.c, sp_id);
    }
    if k == NK_BLOCK {
        var i: u32 = 0;
        while i < n.b { cnt += opt_bc_self_calls(g_ast_node_ids[(n.a + i) as i64], sp_id); i += 1; }
        return cnt + opt_bc_self_calls(n.c, sp_id);
    }
    if k == NK_RETURN {
        var i: u32 = 0;
        while i < n.b { cnt += opt_bc_self_calls(g_ast_node_ids[(n.a + i) as i64], sp_id); i += 1; }
        return cnt;
    }
    if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG1) != 0 { return opt_bc_self_calls(n.c, sp_id); }
        if (n.flags & NF_FLAG0) != 0 { return opt_bc_self_calls(n.a, sp_id) + opt_bc_self_calls(n.b, sp_id); }
        var i: u32 = 0;
        while i < n.b { cnt += opt_bc_self_calls(g_ast_node_ids[(n.a + i) as i64], sp_id); i += 1; }
        return cnt;
    }
    if k == NK_STRUCTLIT {
        let sd = g_ast_slits[n.b as i64];
        var i: u32 = 0;
        while i < sd.inits_len { cnt += opt_bc_self_calls(g_ast_inits[(sd.inits_off + i) as i64].val, sp_id); i += 1; }
        return cnt + opt_bc_self_calls(sd.spread, sp_id);
    }
    if k == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        var i: u32 = 0;
        while i < vd.inits_len { cnt += opt_bc_self_calls(g_ast_node_ids[(vd.inits_off + i) as i64], sp_id); i += 1; }
        return cnt;
    }
    if k == NK_FORLOOP {
        let fd = g_ast_fors[n.b as i64];
        return opt_bc_self_calls(fd.iter, sp_id) + opt_bc_self_calls(fd.body, sp_id);
    }
    if k == NK_MATCHEXPR {
        cnt += opt_bc_self_calls(n.a, sp_id);
        var i: u32 = 0;
        while i < n.c { cnt += opt_bc_self_calls(g_ast_arms[(n.b + i) as i64].body, sp_id); i += 1; }
        return cnt;
    }
    if k == NK_INLINEBLOCK { return opt_bc_self_calls(n.c, sp_id); }
    return 0;
}

fn opt_bc_mark_bound(vid: u32) {
    if vid == NO_ID || vid >= g_tc_vars.len { return; }
    opt_ensure_var_tables();
    g_opt_bc_bound[vid as i64] = g_opt_bc_bound_gen;
}

fn opt_bc_bad_callee(k: u32) -> bool {
    if k == NO_ID || k >= g_tc_specs.len { return false; }
    let ks = g_tc_specs[k as i64];
    if (ks.flags & SPF_INCYCLE) != 0 || (g_ast_fns[ks.fn_id as i64].flags & FNF_REC) != 0 { return true; }
    if opt_spec_needs(k, g_opt_curspec) { return true; }
    return ks.env_read_head != NO_ID;
}

recursive fn opt_bc_ok(nid: u32, pure: bool) -> bool {
    if nid == NO_ID { return true; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_IDENT {
        let v = g_tc_nsym[nid as i64];
        if v == NO_ID || v >= g_tc_vars.len { return true; }
        let vd = g_tc_vars[v as i64];
        if (vd.flags & VF_ISGLOBAL) != 0 || vd.owner_spec != g_opt_curspec { return true; }
        if (vd.flags & VF_ISPARAM) != 0 { return true; }
        return v < g_opt_bc_bound.len && g_opt_bc_bound[v as i64] == g_opt_bc_bound_gen;
    }
    if pure && !(k == NK_INTLIT || k == NK_FLTLIT || k == NK_BOOLLIT || k == NK_STRLIT ||
                 k == NK_NULLLIT || k == NK_UNARY || k == NK_BINARY || k == NK_DOT ||
                 k == NK_ASCAST || k == NK_INDEX || k == NK_SLICEEXPR) {
        return false;
    }
    if k == NK_BREAK || k == NK_CONTINUE || k == NK_RETURN || k == NK_FNDECL ||
       k == NK_FUNVAL || k == NK_DEFER || k == NK_INLINEBLOCK {
        return false;
    }
    if k == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        if vd.names_len > 1 {
            let voff = g_tc_naux[nid as i64];
            var i: u32 = 0;
            while i < vd.names_len { opt_bc_mark_bound(g_tc_var_ids[(voff + i) as i64]); i += 1; }
        } else {
            opt_bc_mark_bound(g_tc_nsym[nid as i64]);
        }
        var i: u32 = 0;
        while i < vd.inits_len {
            if !opt_bc_ok(g_ast_node_ids[(vd.inits_off + i) as i64], pure) { return false; }
            i += 1;
        }
        return true;
    }
    if k == NK_FORLOOP {
        let fd = g_ast_fors[n.b as i64];
        opt_bc_mark_bound(g_tc_nsym[nid as i64]);
        if n.b < g_tc_for_idx.len { opt_bc_mark_bound(g_tc_for_idx[n.b as i64]); }
        return opt_bc_ok(fd.iter, pure) && opt_bc_ok(fd.body, pure);
    }
    if k == NK_MATCHEXPR {
        if !opt_bc_ok(n.a, pure) { return false; }
        var i: u32 = 0;
        while i < n.c {
            let aidx = (n.b + i) as i64;
            if aidx < g_tc_arm_binder.len { opt_bc_mark_bound(g_tc_arm_binder[aidx]); }
            if !opt_bc_ok(g_ast_arms[aidx].body, pure) { return false; }
            i += 1;
        }
        return true;
    }
    if k == NK_CALL {
        if opt_bc_bad_callee(g_tc_nsym[nid as i64]) { return false; }
        let cd = g_ast_calls[n.b as i64];
        if opt_has_cinfo(nid) {
            let ci = g_tc_calls[g_tc_naux[nid as i64] as i64];
            var i: u32 = 0;
            while i < ci.dispatch_len {
                if opt_bc_bad_callee(g_tc_spec_ids[(ci.dispatch_off + i) as i64]) { return false; }
                i += 1;
            }
            i = 0;
            while i < ci.fv_params_len { opt_bc_mark_bound(g_tc_var_ids[(ci.fv_params_off + i) as i64]); i += 1; }
            if ci.val_args_len > 0 {
                var vi: u32 = 0;
                while vi < ci.val_args_len {
                    if !opt_bc_ok(g_tc_call_args[(ci.val_args_off + vi) as i64], pure) { return false; }
                    vi += 1;
                }
            } else {
                if !opt_bc_ok(n.a, pure) { return false; }
                var ai: u32 = 0;
                while ai < cd.args_len {
                    if !opt_bc_ok(g_ast_node_ids[(cd.args_off + ai) as i64], pure) { return false; }
                    ai += 1;
                }
            }
            if ci.fv_body != NO_ID && !opt_bc_ok(ci.fv_body, pure) { return false; }
        } else {
            if !opt_bc_ok(n.a, pure) { return false; }
            var ai: u32 = 0;
            while ai < cd.args_len {
                if !opt_bc_ok(g_ast_node_ids[(cd.args_off + ai) as i64], pure) { return false; }
                ai += 1;
            }
        }
        return true;
    }
    if k == NK_UNARY || k == NK_ASCAST || k == NK_EARLYBLOCK || k == NK_LOOPEXPR || k == NK_INCDEC || k == NK_DOT {
        return opt_bc_ok(n.a, pure);
    }
    if k == NK_BINARY || k == NK_INDEX || k == NK_RANGEEXPR || k == NK_WHILE || k == NK_ASSIGN {
        return opt_bc_ok(n.a, pure) && opt_bc_ok(n.b, pure);
    }
    if k == NK_SLICEEXPR || k == NK_IFEXPR {
        return opt_bc_ok(n.a, pure) && opt_bc_ok(n.b, pure) && opt_bc_ok(n.c, pure);
    }
    if k == NK_BLOCK {
        var i: u32 = 0;
        while i < n.b {
            if !opt_bc_ok(g_ast_node_ids[(n.a + i) as i64], pure) { return false; }
            i += 1;
        }
        return opt_bc_ok(n.c, pure);
    }
    if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG1) != 0 { return opt_bc_ok(n.c, pure); }
        if (n.flags & NF_FLAG0) != 0 { return opt_bc_ok(n.a, pure) && opt_bc_ok(n.b, pure); }
        var i: u32 = 0;
        while i < n.b {
            if !opt_bc_ok(g_ast_node_ids[(n.a + i) as i64], pure) { return false; }
            i += 1;
        }
        return true;
    }
    if k == NK_STRUCTLIT {
        let sd = g_ast_slits[n.b as i64];
        var i: u32 = 0;
        while i < sd.inits_len {
            if !opt_bc_ok(g_ast_inits[(sd.inits_off + i) as i64].val, pure) { return false; }
            i += 1;
        }
        return opt_bc_ok(sd.spread, pure);
    }
    return true;
}

fn opt_bc_size_ok(sp_id: u32, sz: i32) -> bool {
    let sites = opt_bc_self_calls(g_tc_specs[sp_id as i64].body, sp_id);
    return sites > 0 && (sz < g_opt_nc || sz * sites < g_opt_ncu);
}

fn opt_bc_setup_leading(sp_id: u32) -> bool {
    let sp = g_tc_specs[sp_id as i64];
    let bn = g_ast_nodes[sp.body as i64];
    let first = if bn.b == 0 { bn.c } else { g_ast_node_ids[bn.a as i64] };
    if first == NO_ID || g_ast_nodes[first as i64].kind != NK_IFEXPR { return false; }
    let ifn = g_ast_nodes[first as i64];
    let neg = ifn.c != NO_ID;
    let arm = if neg { ifn.c } else { ifn.b };
    if arm == NO_ID || g_ast_nodes[arm as i64].kind != NK_BLOCK { return false; }
    let an = g_ast_nodes[arm as i64];
    if an.c != NO_ID || an.b != 1 { return false; }
    let r = g_ast_node_ids[an.a as i64];
    let rn = g_ast_nodes[r as i64];
    if rn.kind != NK_RETURN || g_tc_naux[r as i64] != sp.fn_id || rn.text.len > 0 { return false; }
    if rn.b > 1 || rn.b != sp.rets_len { return false; }
    let expr = if rn.b == 0 { NO_ID } else { g_ast_node_ids[rn.a as i64] };
    g_opt_bc_bound_gen += 1;
    if !opt_bc_ok(ifn.a, true) { return false; }
    if !opt_bc_ok(expr, false) { return false; }
    if !opt_bc_size_ok(sp_id, opt_count_nodes(ifn.a) + opt_count_nodes(expr)) { return false; }
    opt_inl_begin(sp_id, sp_id, false, NO_ID);
    var pi: u32 = 0;
    while pi < sp.params_len {
        let pv = g_tc_var_ids[(sp.params_off + pi) as i64];
        opt_inl_set_vmap(pv, pv);
        pi += 1;
    }
    g_bc_cond = opt_cp_node(ifn.a);
    g_bc_expr = if expr != NO_ID { opt_cp_node(expr) } else { NO_ID };
    opt_inl_finish();
    g_bc_not = neg;
    g_bc_spec = sp_id;
    return true;
}

recursive fn opt_bc_guard_ok(nid: u32, sp_id: u32) -> bool {
    if nid == NO_ID { return false; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_INTLIT || k == NK_FLTLIT || k == NK_BOOLLIT || k == NK_NULLLIT { return true; }
    if k == NK_IDENT {
        let v = g_tc_nsym[nid as i64];
        if v == NO_ID || v >= g_tc_vars.len { return false; }
        let vd = g_tc_vars[v as i64];
        if (vd.flags & VF_ISPARAM) == 0 || vd.owner_spec != sp_id { return false; }
        return opt_unwritten(v);
    }
    if k == NK_UNARY { return n.op == TK_NOT && opt_bc_guard_ok(n.a, sp_id); }
    if k == NK_BINARY {
        let op = n.op;
        if op == TK_EQ || op == TK_NEQ || op == TK_LT || op == TK_GT ||
           op == TK_LTEQ || op == TK_GTEQ || op == TK_ANDAND || op == TK_OROR {
            return opt_bc_guard_ok(n.a, sp_id) && opt_bc_guard_ok(n.b, sp_id);
        }
    }
    return false;
}

fn opt_bc_setup_guarded(sp_id: u32) {
    let sp = g_tc_specs[sp_id as i64];
    let body = sp.body;
    let sites = opt_bc_self_calls(body, sp_id);
    if sites == 0 { return; }
    let bn = g_ast_nodes[body as i64];
    let abase = g_opt_tmp_nodes.len;
    var i: u32 = 0;
    while i < bn.b { g_opt_tmp_nodes.push(g_ast_node_ids[(bn.a + i) as i64]); i += 1; }
    if bn.c != NO_ID { g_opt_tmp_nodes.push(bn.c); }
    let alen = g_opt_tmp_nodes.len - abase;
    defer { g_opt_tmp_nodes.pop_n(alen); }

    var k: i64 = 0;
    var ife = NO_ID;
    while k < alen {
        let st = g_opt_tmp_nodes[abase + k];
        if g_ast_nodes[st as i64].kind == NK_IFEXPR &&
           opt_bc_self_calls(g_ast_nodes[st as i64].b, sp_id) == sites {
            ife = st;
            break;
        }
        if opt_bc_self_calls(st, sp_id) > 0 { return; }
        k += 1;
    }
    if ife == NO_ID { return; }
    let ifn = g_ast_nodes[ife as i64];
    if ifn.c != NO_ID || !opt_bc_guard_ok(ifn.a, sp_id) { return; }

    var post_end = alen;
    var expr = NO_ID;
    if post_end > k + 1 && bn.c != NO_ID && g_opt_tmp_nodes[abase + post_end - 1] == bn.c {
        if sp.rets_len != 1 { return; }
        expr = bn.c;
        post_end -= 1;
    } else if post_end > k + 1 && g_ast_nodes[g_opt_tmp_nodes[abase + post_end - 1] as i64].kind == NK_RETURN {
        let r = g_opt_tmp_nodes[abase + post_end - 1];
        let rn = g_ast_nodes[r as i64];
        if g_tc_naux[r as i64] != sp.fn_id || rn.text.len > 0 || rn.b > 1 || rn.b != sp.rets_len { return; }
        expr = if rn.b == 0 { NO_ID } else { g_ast_node_ids[rn.a as i64] };
        post_end -= 1;
    } else if sp.rets_len > 0 {
        return;
    }
    g_opt_bc_bound_gen += 1;
    var sz = opt_count_nodes(ifn.a) + opt_count_nodes(expr);
    var pi: i64 = 0;
    while pi < k {
        let st = g_opt_tmp_nodes[abase + pi];
        if !opt_bc_ok(st, false) { return; }
        sz += opt_count_nodes(st);
        pi += 1;
    }
    pi = k + 1;
    while pi < post_end {
        let st = g_opt_tmp_nodes[abase + pi];
        if !opt_bc_ok(st, false) { return; }
        sz += opt_count_nodes(st);
        pi += 1;
    }
    if !opt_bc_ok(expr, false) || !opt_bc_size_ok(sp_id, sz) { return; }

    opt_inl_begin(sp_id, sp_id, false, NO_ID);
    var p: u32 = 0;
    while p < sp.params_len {
        let pv = g_tc_var_ids[(sp.params_off + p) as i64];
        opt_inl_set_vmap(pv, pv);
        p += 1;
    }
    g_bc_cond = opt_cp_node(ifn.a);
    pi = 0;
    while pi < k { g_bc_stmts.push(opt_cp_node(g_opt_tmp_nodes[abase + pi])); pi += 1; }
    pi = k + 1;
    while pi < post_end { g_bc_stmts.push(opt_cp_node(g_opt_tmp_nodes[abase + pi])); pi += 1; }
    g_bc_expr = if expr != NO_ID { opt_cp_node(expr) } else { NO_ID };
    opt_inl_finish();
    g_bc_guarded = true;
    g_bc_spec = sp_id;
}

fn opt_setup_basecase(sp_id: u32) {
    g_bc_spec = NO_ID;
    g_bc_cond = NO_ID;
    g_bc_expr = NO_ID;
    g_bc_not = false;
    g_bc_guarded = false;
    g_bc_stmts.clear();
    if !g_opt_caninline || sp_id == NO_ID { return; }
    let sp = g_tc_specs[sp_id as i64];
    if (g_ast_fns[sp.fn_id as i64].flags & FNF_REC) == 0 || sp.body == NO_ID { return; }
    var pi: u32 = 0;
    while pi < sp.params_len {
        let pv = g_tc_var_ids[(sp.params_off + pi) as i64];
        if !opt_bc_fixed_type(g_tc_vars[pv as i64].type_id) { return; }
        pi += 1;
    }
    if !opt_bc_setup_leading(sp_id) { opt_bc_setup_guarded(sp_id); }
}

fn opt_bc_make_arm(at: u32, v: u32, vt: u32) -> u32 {
    let an = g_ast_nodes[at as i64];
    let b = ast_new_node(AstNode {
        kind:    NK_BLOCK,
        fileidx: an.fileidx,
        line:    an.line,
        col:     an.col,
        a:       0,
        b:       0,
        c:       v,
    });
    tc_ensure_node_tables();
    tc_set_node_ty(b, vt);
    return b;
}

recursive fn opt_try_basecase(call_nid: u32) -> u32 {
    if g_bc_spec == NO_ID || g_bc_spec != g_opt_curspec { return NO_ID; }
    let bi = if call_nid < g_tc_nbi.len { g_tc_nbi[call_nid as i64] } else { B_NONE };
    if g_tc_nsym[call_nid as i64] != g_bc_spec || bi != B_NONE { return NO_ID; }
    if !opt_has_cinfo(call_nid) { return NO_ID; }
    let cid = g_tc_naux[call_nid as i64] as i64;
    let ci = g_tc_calls[cid];
    if ci.dispatch_len > 0 { return NO_ID; }
    let cn = g_ast_nodes[call_nid as i64];
    let ck = if cn.a != NO_ID { g_ast_nodes[cn.a as i64].kind } else { 255 };
    if ck != NK_IDENT && ck != NK_DOT { return NO_ID; }
    let K = g_bc_spec;
    let ksp = g_tc_specs[K as i64];
    if ci.val_args_len != ksp.params_len { return NO_ID; }
    let cty = tc_get_node_ty(call_nid);
    if cty != NO_ID && g_ast_types[cty as i64].kind == TY_SLICE && ksp.rets_len == 1 &&
       g_ast_types[g_tc_type_ids[ksp.rets_off as i64] as i64].kind == TY_ARRAY {
        return NO_ID;
    }

    let has_d = ck == NK_DOT;
    let cd = g_ast_calls[cn.b as i64];
    opt_inl_begin(K, g_opt_curspec, false, call_nid);
    let dbase = g_opt_tmp_nodes2.len;
    var pi: u32 = 0;
    while pi < ksp.params_len {
        let pv = g_tc_var_ids[(ksp.params_off + pi) as i64];
        let arg = g_tc_call_args[(ci.val_args_off + pi) as i64];
        let vd = opt_inl_bind_arg(pv, arg, call_nid);
        if vd != NO_ID {
            g_opt_tmp_nodes2.push(vd);
            let npv = g_tc_nsym[vd as i64];
            let pvd = g_tc_vars[pv as i64];
            let idn = ast_new_node(AstNode {
                kind:    NK_IDENT,
                fileidx: cn.fileidx,
                line:    cn.line,
                col:     cn.col,
                text:    pvd.name,
            });
            tc_ensure_node_tables();
            g_tc_nsym[idn as i64] = npv;
            tc_set_node_ty(idn, pvd.type_id);
            g_tc_call_args[(ci.val_args_off + pi) as i64] = idn;
            if pi == 0 && has_d {
                g_ast_nodes[cn.a as i64].a = idn;
            } else if cd.argnames_len == 0 && ci.default_mask == 0 {
                let a_idx = (pi as i64) - (if has_d { 1 } else { 0 });
                if a_idx >= 0 && a_idx < cd.args_len {
                    g_ast_node_ids[cd.args_off + a_idx] = idn;
                }
            }
        }
        pi += 1;
    }
    let cond_cp = opt_cp_node(g_bc_cond);
    let vt = if cty != NO_ID { cty } else { g_tc_prim_void };
    var leaf = NO_ID;
    var val_cp = NO_ID;
    if g_bc_guarded {
        leaf = opt_bc_make_arm(call_nid, NO_ID, vt);
        let lbase = g_opt_tmp_nodes.len;
        var si: i64 = 0;
        while si < g_bc_stmts.len { g_opt_tmp_nodes.push(opt_cp_node(g_bc_stmts[si])); si += 1; }
        let lcnt = g_opt_tmp_nodes.len - lbase;
        if lcnt > 0 {
            let soff = g_ast_node_ids.len as u32;
            var sj = lbase;
            while sj < g_opt_tmp_nodes.len { g_ast_node_ids.push(g_opt_tmp_nodes[sj]); sj += 1; }
            g_ast_nodes[leaf as i64].a = soff;
            g_ast_nodes[leaf as i64].b = lcnt as u32;
            g_opt_tmp_nodes.pop_n(lcnt);
        }
        if g_bc_expr != NO_ID { g_ast_nodes[leaf as i64].c = opt_cp_node(g_bc_expr); }
    } else if g_bc_expr != NO_ID {
        val_cp = opt_cp_node(g_bc_expr);
    }
    opt_inl_finish();

    let dcnt = g_opt_tmp_nodes2.len - dbase;
    let cond = opt_node(cond_cp);
    var ife = NO_ID;
    if g_bc_guarded {
        let around: i32 = if dcnt == 0 { 0 } else { 1 };
        g_opt_depth += around;
        opt_block(leaf);
        g_opt_depth -= around;
        ife = ast_new_node(AstNode {
            kind:    NK_IFEXPR,
            fileidx: cn.fileidx,
            line:    cn.line,
            col:     cn.col,
            a:       cond,
            b:       opt_bc_make_arm(call_nid, call_nid, vt),
            c:       leaf,
        });
    } else {
        let around: i32 = if dcnt == 0 { 1 } else { 2 };
        g_opt_depth += around;
        let val = if val_cp != NO_ID { opt_node(val_cp) } else { NO_ID };
        g_opt_depth -= around;
        ife = ast_new_node(AstNode {
            kind:    NK_IFEXPR,
            fileidx: cn.fileidx,
            line:    cn.line,
            col:     cn.col,
            a:       cond,
            b:       opt_bc_make_arm(call_nid, if g_bc_not { call_nid } else { val }, vt),
            c:       opt_bc_make_arm(call_nid, if g_bc_not { val } else { call_nid }, vt),
        });
    }
    tc_ensure_node_tables();
    tc_set_node_ty(ife, vt);
    g_opt_basecases += 1;
    if dcnt == 0 { return ife; }
    let soff = g_ast_node_ids.len as u32;
    var di = dbase;
    while di < g_opt_tmp_nodes2.len { g_ast_node_ids.push(g_opt_tmp_nodes2[di]); di += 1; }
    g_opt_tmp_nodes2.pop_n(dcnt);
    let blk = ast_new_node(AstNode {
        kind:    NK_BLOCK,
        fileidx: cn.fileidx,
        line:    cn.line,
        col:     cn.col,
        a:       soff,
        b:       dcnt as u32,
        c:       ife,
    });
    tc_ensure_node_tables();
    tc_set_node_ty(blk, vt);
    return blk;
}

// ============================================================================
// Integer Min/Max Chain Reassociation (`src/optimize_reassoc.h`)
// ============================================================================

fn opt_ra_root_var(nid: u32) -> u32 {
    var cur = nid;
    while cur != NO_ID {
        let n = g_ast_nodes[cur as i64];
        if n.kind == NK_IDENT { return g_tc_nsym[cur as i64]; }
        if n.kind == NK_INDEX || n.kind == NK_SLICEEXPR { cur = n.a; continue; }
        if n.kind == NK_DOT && opt_dot_is_field(cur) { cur = n.a; continue; }
        return NO_ID;
    }
    return NO_ID;
}

recursive fn opt_ra_walk_loop(nid: u32) {
    if nid == NO_ID { return; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        if vd.names_len > 1 {
            let voff = g_tc_naux[nid as i64];
            var i: u32 = 0;
            while i < vd.names_len {
                let d = g_tc_var_ids[(voff + i) as i64];
                if d != NO_ID && d < g_ra_loc_gen.len { g_ra_loc_gen[d as i64] = g_ra_gen; }
                i += 1;
            }
        } else {
            let d = g_tc_nsym[nid as i64];
            if d != NO_ID && d < g_ra_loc_gen.len { g_ra_loc_gen[d as i64] = g_ra_gen; }
        }
        var i: u32 = 0;
        while i < vd.inits_len { opt_ra_walk_loop(g_ast_node_ids[(vd.inits_off + i) as i64]); i += 1; }
        return;
    }
    if k == NK_FORLOOP {
        let fd = g_ast_fors[n.b as i64];
        let v1 = g_tc_nsym[nid as i64];
        if v1 != NO_ID && v1 < g_ra_loc_gen.len { g_ra_loc_gen[v1 as i64] = g_ra_gen; }
        if n.b < g_tc_for_idx.len {
            let v2 = g_tc_for_idx[n.b as i64];
            if v2 != NO_ID && v2 < g_ra_loc_gen.len { g_ra_loc_gen[v2 as i64] = g_ra_gen; }
        }
        opt_ra_walk_loop(fd.iter);
        opt_ra_walk_loop(fd.body);
        return;
    }
    if k == NK_ASSIGN {
        let rv = opt_ra_root_var(n.a);
        if rv != NO_ID && rv < g_ra_writ_gen.len && g_ra_writ_gen[rv as i64] != g_ra_gen {
            g_ra_writ_gen[rv as i64] = g_ra_gen;
            g_ra_writ_list.push(rv);
        }
        opt_ra_walk_loop(n.a);
        opt_ra_walk_loop(n.b);
        return;
    }
    if k == NK_INCDEC {
        let rv = opt_ra_root_var(n.a);
        if rv != NO_ID && rv < g_ra_writ_gen.len && g_ra_writ_gen[rv as i64] != g_ra_gen {
            g_ra_writ_gen[rv as i64] = g_ra_gen;
            g_ra_writ_list.push(rv);
        }
        opt_ra_walk_loop(n.a);
        return;
    }
    if k == NK_UNARY {
        if n.op == TK_BITAND {
            let rv = opt_ra_root_var(n.a);
            if rv != NO_ID && rv < g_ra_writ_gen.len && g_ra_writ_gen[rv as i64] != g_ra_gen {
                g_ra_writ_gen[rv as i64] = g_ra_gen;
                g_ra_writ_list.push(rv);
            }
        }
        opt_ra_walk_loop(n.a);
        return;
    }
    if k == NK_ASCAST || k == NK_EARLYBLOCK || k == NK_LOOPEXPR || k == NK_BREAK || k == NK_DEFER || k == NK_DOT {
        opt_ra_walk_loop(n.a);
        return;
    }
    if k == NK_BINARY || k == NK_INDEX || k == NK_RANGEEXPR || k == NK_WHILE {
        opt_ra_walk_loop(n.a);
        opt_ra_walk_loop(n.b);
        return;
    }
    if k == NK_SLICEEXPR || k == NK_IFEXPR {
        opt_ra_walk_loop(n.a);
        opt_ra_walk_loop(n.b);
        opt_ra_walk_loop(n.c);
        return;
    }
    if k == NK_BLOCK || k == NK_RETURN {
        var i: u32 = 0;
        while i < n.b { opt_ra_walk_loop(g_ast_node_ids[(n.a + i) as i64]); i += 1; }
        if k == NK_BLOCK { opt_ra_walk_loop(n.c); }
        return;
    }
    if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG1) != 0 { opt_ra_walk_loop(n.c); return; }
        if (n.flags & NF_FLAG0) != 0 { opt_ra_walk_loop(n.a); opt_ra_walk_loop(n.b); return; }
        var i: u32 = 0;
        while i < n.b { opt_ra_walk_loop(g_ast_node_ids[(n.a + i) as i64]); i += 1; }
        return;
    }
    if k == NK_STRUCTLIT {
        let sd = g_ast_slits[n.b as i64];
        var i: u32 = 0;
        while i < sd.inits_len { opt_ra_walk_loop(g_ast_inits[(sd.inits_off + i) as i64].val); i += 1; }
        opt_ra_walk_loop(sd.spread);
        return;
    }
    if k == NK_MATCHEXPR {
        opt_ra_walk_loop(n.a);
        var i: u32 = 0;
        while i < n.c { opt_ra_walk_loop(g_ast_arms[(n.b + i) as i64].body); i += 1; }
        return;
    }
    if k == NK_INLINEBLOCK { opt_ra_walk_loop(n.c); return; }
    if k == NK_CALL {
        let cd = g_ast_calls[n.b as i64];
        if opt_has_cinfo(nid) {
            let ci = g_tc_calls[g_tc_naux[nid as i64] as i64];
            if ci.val_args_len > 0 {
                var vi: u32 = 0;
                while vi < ci.val_args_len { opt_ra_walk_loop(g_tc_call_args[(ci.val_args_off + vi) as i64]); vi += 1; }
            } else {
                opt_ra_walk_loop(n.a);
                var ai: u32 = 0;
                while ai < cd.args_len { opt_ra_walk_loop(g_ast_node_ids[(cd.args_off + ai) as i64]); ai += 1; }
            }
            if ci.fv_body != NO_ID { opt_ra_walk_loop(ci.fv_body); }
        } else {
            opt_ra_walk_loop(n.a);
            var ai: u32 = 0;
            while ai < cd.args_len { opt_ra_walk_loop(g_ast_node_ids[(cd.args_off + ai) as i64]); ai += 1; }
        }
    }
}

fn opt_ra_ensure_carried(loop_nid: u32) {
    if g_ra_loop_nid == loop_nid { return; }
    opt_ensure_var_tables();
    g_ra_gen += 1;
    g_ra_writ_list.clear();
    opt_ra_walk_loop(loop_nid);
    var i: i64 = 0;
    while i < g_ra_writ_list.len {
        let v = g_ra_writ_list[i];
        if v < g_ra_loc_gen.len && g_ra_loc_gen[v as i64] != g_ra_gen {
            g_ra_carr_gen[v as i64] = g_ra_gen;
        }
        i += 1;
    }
    g_ra_loop_nid = loop_nid;
}

recursive fn opt_ra_reads_carried(nid: u32) -> bool {
    if nid == NO_ID { return false; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_IDENT {
        let v = g_tc_nsym[nid as i64];
        return v != NO_ID && v < g_ra_carr_gen.len && g_ra_carr_gen[v as i64] == g_ra_gen;
    }
    if k == NK_UNARY || k == NK_ASCAST || k == NK_EARLYBLOCK || k == NK_LOOPEXPR ||
       k == NK_BREAK || k == NK_DEFER || k == NK_INCDEC || k == NK_DOT {
        return opt_ra_reads_carried(n.a);
    }
    if k == NK_BINARY || k == NK_INDEX || k == NK_RANGEEXPR || k == NK_WHILE || k == NK_ASSIGN {
        return opt_ra_reads_carried(n.a) || opt_ra_reads_carried(n.b);
    }
    if k == NK_SLICEEXPR || k == NK_IFEXPR {
        return opt_ra_reads_carried(n.a) || opt_ra_reads_carried(n.b) || opt_ra_reads_carried(n.c);
    }
    if k == NK_BLOCK || k == NK_RETURN {
        var i: u32 = 0;
        while i < n.b {
            if opt_ra_reads_carried(g_ast_node_ids[(n.a + i) as i64]) { return true; }
            i += 1;
        }
        return k == NK_BLOCK && opt_ra_reads_carried(n.c);
    }
    if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG1) != 0 { return opt_ra_reads_carried(n.c); }
        if (n.flags & NF_FLAG0) != 0 { return opt_ra_reads_carried(n.a) || opt_ra_reads_carried(n.b); }
        var i: u32 = 0;
        while i < n.b {
            if opt_ra_reads_carried(g_ast_node_ids[(n.a + i) as i64]) { return true; }
            i += 1;
        }
        return false;
    }
    if k == NK_STRUCTLIT {
        let sd = g_ast_slits[n.b as i64];
        var i: u32 = 0;
        while i < sd.inits_len {
            if opt_ra_reads_carried(g_ast_inits[(sd.inits_off + i) as i64].val) { return true; }
            i += 1;
        }
        return opt_ra_reads_carried(sd.spread);
    }
    if k == NK_MATCHEXPR {
        if opt_ra_reads_carried(n.a) { return true; }
        var i: u32 = 0;
        while i < n.c {
            if opt_ra_reads_carried(g_ast_arms[(n.b + i) as i64].body) { return true; }
            i += 1;
        }
        return false;
    }
    if k == NK_INLINEBLOCK { return opt_ra_reads_carried(n.c); }
    if k == NK_CALL {
        let cd = g_ast_calls[n.b as i64];
        if opt_has_cinfo(nid) {
            let ci = g_tc_calls[g_tc_naux[nid as i64] as i64];
            if ci.val_args_len > 0 {
                var vi: u32 = 0;
                while vi < ci.val_args_len {
                    if opt_ra_reads_carried(g_tc_call_args[(ci.val_args_off + vi) as i64]) { return true; }
                    vi += 1;
                }
            } else {
                if opt_ra_reads_carried(n.a) { return true; }
                var ai: u32 = 0;
                while ai < cd.args_len {
                    if opt_ra_reads_carried(g_ast_node_ids[(cd.args_off + ai) as i64]) { return true; }
                    ai += 1;
                }
            }
            if ci.fv_body != NO_ID && opt_ra_reads_carried(ci.fv_body) { return true; }
        } else {
            if opt_ra_reads_carried(n.a) { return true; }
            var ai: u32 = 0;
            while ai < cd.args_len {
                if opt_ra_reads_carried(g_ast_node_ids[(cd.args_off + ai) as i64]) { return true; }
                ai += 1;
            }
        }
    }
    return false;
}

fn opt_ra_returned(nid: u32) -> u32 {
    if nid == NO_ID { return NO_ID; }
    var cur = nid;
    let n = g_ast_nodes[cur as i64];
    if n.kind == NK_RETURN && n.b == 1 { cur = g_ast_node_ids[n.a as i64]; }
    if cur != NO_ID && g_ast_nodes[cur as i64].kind == NK_IDENT { return g_tc_nsym[cur as i64]; }
    return NO_ID;
}

fn opt_ra_minmax_shaped(K: u32) -> bool {
    let sp = g_tc_specs[K as i64];
    if sp.body == NO_ID || sp.params_len != 2 || sp.rets_len != 1 { return false; }
    let p = g_tc_var_ids[sp.params_off as i64];
    let q = g_tc_var_ids[(sp.params_off + 1) as i64];
    let t = g_tc_vars[p as i64].type_id;
    if t == NO_ID || g_ast_types[t as i64].kind != TY_INT ||
       !opt_same_type(t, g_tc_vars[q as i64].type_id) ||
       !opt_same_type(t, g_tc_type_ids[sp.rets_off as i64]) {
        return false;
    }
    let bn = g_ast_nodes[sp.body as i64];
    var last = bn.c;
    if bn.b == 2 && last == NO_ID { last = g_ast_node_ids[(bn.a + 1) as i64]; }
    else if bn.b != 1 || last == NO_ID { return false; }
    let st0 = g_ast_node_ids[bn.a as i64];
    let ifn = g_ast_nodes[st0 as i64];
    if ifn.kind != NK_IFEXPR || ifn.c != NO_ID { return false; }
    let thn = g_ast_nodes[ifn.b as i64];
    if thn.b != 1 || thn.c != NO_ID { return false; }
    let r0 = g_ast_node_ids[thn.a as i64];
    if g_ast_nodes[r0 as i64].kind != NK_RETURN { return false; }
    let cn = g_ast_nodes[ifn.a as i64];
    if cn.kind != NK_BINARY || cn.op != TK_LT { return false; }
    let x = opt_ra_returned(cn.a);
    let y = opt_ra_returned(cn.b);
    if !((x == p && y == q) || (x == q && y == p)) { return false; }
    let taken = opt_ra_returned(r0);
    let other = opt_ra_returned(last);
    return (taken == x && other == y) || (taken == y && other == x);
}

fn opt_ra_link(nid: u32, K: u32) -> bool {
    if nid == NO_ID || g_ast_nodes[nid as i64].kind != NK_CALL { return false; }
    let bi = if nid < g_tc_nbi.len { g_tc_nbi[nid as i64] } else { B_NONE };
    if g_tc_nsym[nid as i64] != K || bi != B_NONE { return false; }
    let n = g_ast_nodes[nid as i64];
    if n.a == NO_ID || g_ast_nodes[n.a as i64].kind != NK_IDENT { return false; }
    if !opt_has_cinfo(nid) { return false; }
    let ci = g_tc_calls[g_tc_naux[nid as i64] as i64];
    if ci.dispatch_len > 0 || ci.fv_body != NO_ID { return false; }
    return ci.val_args_len == 2;
}

recursive fn opt_ra_flatten(nid: u32, K: u32, d: i32) {
    if !opt_ra_link(nid, K) {
        g_opt_tmp_nodes.push(nid);
        g_opt_tmp_dep.push(d);
        return;
    }
    g_opt_tmp_calls.push(nid);
    let ci = g_tc_calls[g_tc_naux[nid as i64] as i64];
    opt_ra_flatten(g_tc_call_args[ci.val_args_off as i64], K, d + 1);
    opt_ra_flatten(g_tc_call_args[(ci.val_args_off + 1) as i64], K, d + 1);
}

recursive fn opt_try_reassoc(call_nid: u32) -> u32 {
    if !g_opt_caninline || g_opt_curspec == NO_ID || g_opt_loopnodes.len == 0 { return NO_ID; }
    let K = g_tc_nsym[call_nid as i64];
    if K == NO_ID || K >= g_tc_specs.len || !opt_ra_link(call_nid, K) || !opt_ra_minmax_shaped(K) { return NO_ID; }
    let obase = g_opt_tmp_nodes.len;
    let dbase = g_opt_tmp_dep.len;
    let cbase = g_opt_tmp_calls.len;
    opt_ra_flatten(call_nid, K, 0);
    let nops = g_opt_tmp_nodes.len - obase;
    let ncalls = g_opt_tmp_calls.len - cbase;
    if nops < 3 {
        g_opt_tmp_nodes.pop_n(nops);
        g_opt_tmp_dep.pop_n(g_opt_tmp_dep.len - dbase);
        g_opt_tmp_calls.pop_n(ncalls);
        return NO_ID;
    }
    opt_ra_ensure_carried(g_opt_loopnodes[g_opt_loopnodes.len - 1]);
    let ord_base = g_opt_tmp_ord.len;
    let cs_base = g_opt_tmp_cs.len;
    var deepest: i32 = 0;
    var i:       i64 = 0;
    while i < nops {
        if opt_ra_reads_carried(g_opt_tmp_nodes[obase + i]) {
            g_opt_tmp_cs.push(i);
            let dp = g_opt_tmp_dep[dbase + i];
            if dp > deepest { deepest = dp; }
        } else {
            g_opt_tmp_ord.push(i);
        }
        i += 1;
    }
    let n_cs = g_opt_tmp_cs.len - cs_base;
    let n_ns = g_opt_tmp_ord.len - ord_base;
    if n_cs == 0 || n_ns == 0 || deepest <= (n_cs as i32) {
        g_opt_tmp_nodes.pop_n(nops);
        g_opt_tmp_dep.pop_n(g_opt_tmp_dep.len - dbase);
        g_opt_tmp_calls.pop_n(ncalls);
        g_opt_tmp_ord.pop_n(n_ns);
        g_opt_tmp_cs.pop_n(n_cs);
        return NO_ID;
    }
    // Append carried indices after non-carried indices in `g_opt_tmp_ord`
    var ci_o: i64 = 0;
    while ci_o < n_cs { g_opt_tmp_ord.push(g_opt_tmp_cs[cs_base + ci_o]); ci_o += 1; }
    g_opt_tmp_cs.pop_n(n_cs);

    let cn = g_ast_nodes[call_nid as i64];
    let p0 = g_tc_vars[g_tc_var_ids[g_tc_specs[K as i64].params_off as i64] as i64];
    let rbase = g_opt_tmp_refs.len;
    let sbase = g_opt_tmp_nodes2.len;
    i = 0;
    while i < nops {
        let op_n = g_opt_tmp_nodes[obase + i];
        if opt_is_lit(op_n) {
            g_opt_tmp_refs.push(op_n);
        } else {
            let on = g_ast_nodes[op_n as i64];
            g_tc_msg.clear();
            g_tc_msg.append("operand");
            sh_append_i64(g_tc_msg, i + 1);
            let nm_sp = ast_text_add(g_tc_msg[..]);
            var nv = p0;
            nv.name = nm_sp;
            nv.owner_spec = g_opt_curspec;
            nv.flags = nv.flags & (~(VF_ISPARAM | VF_ISVAR | VF_CAPTURED));
            let nvid = g_tc_vars.len as u32;
            g_tc_vars.push(nv);
            opt_ensure_var_tables();
            let noff = g_ast_spans.len as u32;
            g_ast_spans.push(nm_sp);
            let ioff = g_ast_node_ids.len as u32;
            g_ast_node_ids.push(op_n);
            let vdid = g_ast_vardecls.len as u32;
            g_ast_vardecls.push(AstVarDeclData {
                names_off: noff,
                names_len: 1,
                inits_off: ioff,
                inits_len: 1,
                type_id:   NO_ID,
            });
            let vdn = ast_new_node(AstNode {
                kind:    NK_VARDECL,
                fileidx: on.fileidx,
                line:    on.line,
                col:     on.col,
                b:       vdid,
            });
            tc_ensure_node_tables();
            g_tc_nsym[vdn as i64] = nvid;
            tc_set_node_ty(vdn, g_tc_prim_void);
            g_opt_tmp_nodes2.push(vdn);

            let idn = ast_new_node(AstNode {
                kind:    NK_IDENT,
                fileidx: on.fileidx,
                line:    on.line,
                col:     on.col,
                text:    nm_sp,
            });
            tc_ensure_node_tables();
            g_tc_nsym[idn as i64] = nvid;
            tc_set_node_ty(idn, nv.type_id);
            g_opt_tmp_refs.push(idn);
        }
        i += 1;
    }
    var acc = g_opt_tmp_refs[rbase + g_opt_tmp_ord[ord_base]];
    var ki: i64 = 1;
    while ki < nops {
        let cc = g_opt_tmp_calls[cbase + ki - 1];
        let rhs_ref = g_opt_tmp_refs[rbase + g_opt_tmp_ord[ord_base + ki]];
        let cci = g_tc_calls[g_tc_naux[cc as i64] as i64];
        g_tc_call_args[cci.val_args_off as i64] = acc;
        g_tc_call_args[(cci.val_args_off + 1) as i64] = rhs_ref;
        let ccd = g_ast_calls[g_ast_nodes[cc as i64].b as i64];
        if ccd.args_len == 2 {
            g_ast_node_ids[ccd.args_off as i64] = acc;
            g_ast_node_ids[(ccd.args_off + 1) as i64] = rhs_ref;
        }
        acc = cc;
        ki += 1;
    }
    let scnt = g_opt_tmp_nodes2.len - sbase;
    let soff = g_ast_node_ids.len as u32;
    var sj = sbase;
    while sj < g_opt_tmp_nodes2.len { g_ast_node_ids.push(g_opt_tmp_nodes2[sj]); sj += 1; }
    g_opt_tmp_nodes2.pop_n(scnt);
    g_opt_tmp_refs.pop_n(nops);
    g_opt_tmp_ord.pop_n(nops);
    g_opt_tmp_nodes.pop_n(nops);
    g_opt_tmp_dep.pop_n(g_opt_tmp_dep.len - dbase);
    g_opt_tmp_calls.pop_n(ncalls);

    let blk = ast_new_node(AstNode {
        kind:    NK_BLOCK,
        fileidx: cn.fileidx,
        line:    cn.line,
        col:     cn.col,
        a:       soff,
        b:       scnt as u32,
        c:       acc,
    });
    tc_ensure_node_tables();
    tc_set_node_ty(blk, tc_get_node_ty(call_nid));
    g_opt_reassociated += 1;
    return opt_node(blk);
}

// ============================================================================
// Accumulator Tail-Recursion Elimination (`src/optimize_tre.h`)
// ============================================================================

var g_tre_sp:    u32 = NO_ID;
var g_tre_rt:    u32 = NO_ID;
var g_tre_acc:   u32 = NO_ID;
var g_tre_op:    u8  = TK_PLUS;
var g_tre_comp:  u8  = TK_PLUSEQ;
var g_tre_ident: i64 = 0;

fn opt_tre_assoc_op(op: u8) -> bool, u8, i64 {
    if op == TK_PLUS { return true, TK_PLUSEQ, 0; }
    if op == TK_MUL { return true, TK_MULEQ, 1; }
    if op == TK_BITAND { return true, TK_ANDEQ, -1; }
    if op == TK_BITOR { return true, TK_OREQ, 0; }
    if op == TK_XOR { return true, TK_XOREQ, 0; }
    return false, TK_PLUS, 0;
}

fn opt_tre_compound_base(comp: u8) -> bool, u8 {
    if comp == TK_PLUSEQ { return true, TK_PLUS; }
    if comp == TK_MULEQ { return true, TK_MUL; }
    if comp == TK_ANDEQ { return true, TK_BITAND; }
    if comp == TK_OREQ { return true, TK_BITOR; }
    if comp == TK_XOREQ { return true, TK_XOR; }
    return false, TK_PLUS;
}

fn opt_tre_self_call(nid: u32) -> u32 {
    if nid == NO_ID || g_ast_nodes[nid as i64].kind != NK_CALL { return NO_ID; }
    let bi = if nid < g_tc_nbi.len { g_tc_nbi[nid as i64] } else { B_NONE };
    if bi != B_NONE || g_tc_nsym[nid as i64] != g_tre_sp { return NO_ID; }
    if opt_has_cinfo(nid) && g_tc_calls[g_tc_naux[nid as i64] as i64].dispatch_len > 0 { return NO_ID; }
    return nid;
}

recursive fn opt_tre_resz_type(tid: u32) -> bool {
    if tid == NO_ID { return false; }
    let t = g_ast_types[tid as i64];
    if t.kind == TY_ARRAY { return t.akind == AK_GROW || t.akind == AK_GROWSHRINK; }
    if t.kind == TY_STRUCT {
        let si = if tid < g_tc_ty_inst.len { g_tc_ty_inst[tid as i64] } else { NO_ID };
        return si == NO_ID || g_tc_sinsts[si as i64].sclass == SC_RESIZABLE;
    }
    if t.kind == TY_ENUM {
        if (t.flags & TYF_VARMODE) == 0 { return false; }
        let ei = if tid < g_tc_ty_inst.len { g_tc_ty_inst[tid as i64] } else { NO_ID };
        return ei == NO_ID || g_tc_einsts[ei as i64].varclass == SC_RESIZABLE;
    }
    if t.kind == TY_VARIANT { return t.sub == NO_ID || opt_tre_resz_type(t.sub); }
    return false;
}

fn opt_tre_rebindable(p: u32) -> bool {
    let vd = g_tc_vars[p as i64];
    let t = vd.type_id;
    if t == NO_ID || (vd.flags & VF_CAPTURED) != 0 { return false; }
    if opt_scalar_type(t) { return true; }
    let tt = g_ast_types[t as i64];
    return tt.kind == TY_REF && tt.storage < 0 && vd.ru_mode == RU_NONE &&
           vd.ref_prov.ru_mode == RU_NONE && !opt_tre_resz_type(tt.sub);
}

fn opt_tre_pure(nid: u32) -> bool {
    if opt_is_lit(nid) { return true; }
    if nid == NO_ID || g_ast_nodes[nid as i64].kind != NK_IDENT { return false; }
    let v = g_tc_nsym[nid as i64];
    if v == NO_ID || v >= g_tc_vars.len || (g_tc_vars[v as i64].flags & VF_ISGLOBAL) != 0 { return false; }
    return opt_unwritten(v);
}

recursive fn opt_tre_collect_bound(nid: u32) {
    if nid == NO_ID { return; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        if (n.flags & NF_FLAG4) == 0 && vd.names_len == 1 && vd.inits_len == 1 {
            let d = g_tc_nsym[nid as i64];
            if d != NO_ID && d < g_opt_tre_bgen.len {
                g_opt_tre_bgen[d as i64] = g_opt_tre_bound_gen;
                g_opt_tre_bval[d as i64] = g_ast_node_ids[vd.inits_off as i64];
            }
        }
        var i: u32 = 0;
        while i < vd.inits_len { opt_tre_collect_bound(g_ast_node_ids[(vd.inits_off + i) as i64]); i += 1; }
        return;
    }
    if k == NK_MATCHEXPR {
        opt_tre_collect_bound(n.a);
        var i: u32 = 0;
        while i < n.c {
            let aidx = (n.b + i) as i64;
            if aidx < g_tc_arm_binder.len {
                let bv = g_tc_arm_binder[aidx];
                if bv != NO_ID && bv < g_opt_tre_bgen.len {
                    g_opt_tre_bgen[bv as i64] = g_opt_tre_bound_gen;
                    g_opt_tre_bval[bv as i64] = n.a;
                }
            }
            opt_tre_collect_bound(g_ast_arms[aidx].body);
            i += 1;
        }
        return;
    }
    if k == NK_UNARY || k == NK_ASCAST || k == NK_EARLYBLOCK || k == NK_LOOPEXPR ||
       k == NK_BREAK || k == NK_DEFER || k == NK_INCDEC || k == NK_DOT {
        opt_tre_collect_bound(n.a);
        return;
    }
    if k == NK_BINARY || k == NK_INDEX || k == NK_RANGEEXPR || k == NK_WHILE || k == NK_ASSIGN {
        opt_tre_collect_bound(n.a);
        opt_tre_collect_bound(n.b);
        return;
    }
    if k == NK_SLICEEXPR || k == NK_IFEXPR {
        opt_tre_collect_bound(n.a);
        opt_tre_collect_bound(n.b);
        opt_tre_collect_bound(n.c);
        return;
    }
    if k == NK_BLOCK || k == NK_RETURN {
        var i: u32 = 0;
        while i < n.b { opt_tre_collect_bound(g_ast_node_ids[(n.a + i) as i64]); i += 1; }
        if k == NK_BLOCK { opt_tre_collect_bound(n.c); }
        return;
    }
    if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG1) != 0 { opt_tre_collect_bound(n.c); return; }
        if (n.flags & NF_FLAG0) != 0 { opt_tre_collect_bound(n.a); opt_tre_collect_bound(n.b); return; }
        var i: u32 = 0;
        while i < n.b { opt_tre_collect_bound(g_ast_node_ids[(n.a + i) as i64]); i += 1; }
        return;
    }
    if k == NK_STRUCTLIT {
        let sd = g_ast_slits[n.b as i64];
        var i: u32 = 0;
        while i < sd.inits_len { opt_tre_collect_bound(g_ast_inits[(sd.inits_off + i) as i64].val); i += 1; }
        opt_tre_collect_bound(sd.spread);
        return;
    }
    if k == NK_FORLOOP {
        let fd = g_ast_fors[n.b as i64];
        opt_tre_collect_bound(fd.iter);
        opt_tre_collect_bound(fd.body);
        return;
    }
    if k == NK_INLINEBLOCK { opt_tre_collect_bound(n.c); return; }
    if k == NK_CALL {
        let cd = g_ast_calls[n.b as i64];
        if opt_has_cinfo(nid) {
            let ci = g_tc_calls[g_tc_naux[nid as i64] as i64];
            if ci.val_args_len > 0 {
                var vi: u32 = 0;
                while vi < ci.val_args_len { opt_tre_collect_bound(g_tc_call_args[(ci.val_args_off + vi) as i64]); vi += 1; }
            } else {
                opt_tre_collect_bound(n.a);
                var ai: u32 = 0;
                while ai < cd.args_len { opt_tre_collect_bound(g_ast_node_ids[(cd.args_off + ai) as i64]); ai += 1; }
            }
            if ci.fv_body != NO_ID { opt_tre_collect_bound(ci.fv_body); }
        } else {
            opt_tre_collect_bound(n.a);
            var ai: u32 = 0;
            while ai < cd.args_len { opt_tre_collect_bound(g_ast_node_ids[(cd.args_off + ai) as i64]); ai += 1; }
        }
    }
}

fn opt_tre_through(tid: u32, loc: u8, viewed: bool) -> u8 {
    if tid == NO_ID { return loc; }
    let tk = g_ast_types[tid as i64].kind;
    let is_ref = tk == TY_REF || (tk == TY_SLICE && viewed);
    return if is_ref && loc == LOC_HOLDSOUT { LOC_OUT } else { loc };
}

recursive fn opt_tre_locate(nid: u32, viewed: bool) -> u8 {
    if nid == NO_ID { return LOC_ANY; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_NULLLIT { return LOC_OUT; }
    if k == NK_UNARY && n.op == TK_BITAND { return opt_tre_locate(n.a, viewed); }
    if k == NK_DOT {
        return if opt_dot_is_field(nid) { opt_tre_through(tc_get_node_ty(nid), opt_tre_locate(n.a, false), viewed) } else { LOC_ANY };
    }
    if k == NK_INDEX { return opt_tre_through(tc_get_node_ty(nid), opt_tre_locate(n.a, true), viewed); }
    if k == NK_SLICEEXPR { return opt_tre_locate(n.a, true); }
    if k == NK_CALL && opt_has_cinfo(nid) {
        let rt = tc_get_node_ty(nid);
        if rt != NO_ID && g_ast_types[rt as i64].kind == TY_REF {
            let ci = g_tc_calls[g_tc_naux[nid as i64] as i64];
            if ci.fv_body == NO_ID {
                var targets_ok = false;
                if ci.dispatch_len > 0 {
                    targets_ok = true;
                    var di: u32 = 0;
                    while di < ci.dispatch_len {
                        let dsp = g_tc_spec_ids[(ci.dispatch_off + di) as i64];
                        if dsp == NO_ID || dsp >= g_tc_specs.len { targets_ok = false; break; }
                        let df = g_ast_fns[g_tc_specs[dsp as i64].fn_id as i64];
                        if (df.flags & (FNF_NESTED | FNF_EXTERN)) != 0 { targets_ok = false; break; }
                        di += 1;
                    }
                } else if ci.spec_id != NO_ID && ci.spec_id < g_tc_specs.len {
                    let cf = g_ast_fns[g_tc_specs[ci.spec_id as i64].fn_id as i64];
                    targets_ok = (cf.flags & (FNF_NESTED | FNF_EXTERN)) == 0;
                }
                if targets_ok {
                    var ok_args = true;
                    var ai: u32 = 0;
                    while ai < ci.val_args_len {
                        let a = g_tc_call_args[(ci.val_args_off + ai) as i64];
                        let at = tc_get_node_ty(a);
                        let ak = if at != NO_ID { g_ast_types[at as i64].kind } else { TY_VOID };
                        if ak != TY_INT && ak != TY_FLT && ak != TY_BOOL {
                            if opt_tre_locate(a, true) != LOC_OUT { ok_args = false; break; }
                        }
                        ai += 1;
                    }
                    if ok_args { return LOC_OUT; }
                }
            }
        }
        return LOC_ANY;
    }
    if k != NK_IDENT { return LOC_ANY; }
    let v = g_tc_nsym[nid as i64];
    if v == NO_ID || v >= g_tc_vars.len { return LOC_ANY; }
    let vd = g_tc_vars[v as i64];
    if vd.type_id == NO_ID { return LOC_ANY; }
    if (vd.flags & VF_ISGLOBAL) != 0 || vd.owner_spec != g_tre_sp { return LOC_OUT; }
    if (vd.flags & VF_ISVAR) != 0 { return LOC_ANY; }
    if (vd.flags & VF_ISPARAM) != 0 { return opt_tre_through(vd.type_id, LOC_HOLDSOUT, viewed); }
    if v >= g_opt_tre_bgen.len || g_opt_tre_bgen[v as i64] != g_opt_tre_bound_gen {
        return LOC_ANY;
    }
    let bv = g_opt_tre_bval[v as i64];
    let tk = g_ast_types[vd.type_id as i64].kind;
    if tk == TY_REF { return opt_tre_locate(bv, false); }
    if tk == TY_SLICE { return if viewed { opt_tre_locate(bv, true) } else { LOC_ANY }; }
    return if opt_tre_locate(bv, false) == LOC_ANY { LOC_ANY } else { LOC_HOLDSOUT };
}

recursive fn opt_tre_abandons(nid: u32, breaks: bool) -> bool {
    if nid == NO_ID { return false; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_RETURN && g_tc_naux[nid as i64] == g_tc_specs[g_tre_sp as i64].fn_id { return true; }
    if breaks && k == NK_BREAK { return true; }
    if k == NK_FORLOOP {
        let fd = g_ast_fors[n.b as i64];
        return opt_tre_abandons(fd.iter, breaks) || opt_tre_abandons(fd.body, false);
    }
    let inner_b = if k == NK_EARLYBLOCK || k == NK_WHILE || k == NK_LOOPEXPR { false } else { breaks };
    if k == NK_UNARY || k == NK_ASCAST || k == NK_EARLYBLOCK || k == NK_LOOPEXPR ||
       k == NK_BREAK || k == NK_DEFER || k == NK_INCDEC || k == NK_DOT {
        return opt_tre_abandons(n.a, inner_b);
    }
    if k == NK_BINARY || k == NK_INDEX || k == NK_RANGEEXPR || k == NK_WHILE || k == NK_ASSIGN {
        return opt_tre_abandons(n.a, inner_b) || opt_tre_abandons(n.b, inner_b);
    }
    if k == NK_SLICEEXPR || k == NK_IFEXPR {
        return opt_tre_abandons(n.a, inner_b) || opt_tre_abandons(n.b, inner_b) || opt_tre_abandons(n.c, inner_b);
    }
    if k == NK_BLOCK || k == NK_RETURN {
        var i: u32 = 0;
        while i < n.b {
            if opt_tre_abandons(g_ast_node_ids[(n.a + i) as i64], inner_b) { return true; }
            i += 1;
        }
        return k == NK_BLOCK && opt_tre_abandons(n.c, inner_b);
    }
    if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG1) != 0 { return opt_tre_abandons(n.c, inner_b); }
        if (n.flags & NF_FLAG0) != 0 { return opt_tre_abandons(n.a, inner_b) || opt_tre_abandons(n.b, inner_b); }
        var i: u32 = 0;
        while i < n.b {
            if opt_tre_abandons(g_ast_node_ids[(n.a + i) as i64], inner_b) { return true; }
            i += 1;
        }
        return false;
    }
    if k == NK_STRUCTLIT {
        let sd = g_ast_slits[n.b as i64];
        var i: u32 = 0;
        while i < sd.inits_len {
            if opt_tre_abandons(g_ast_inits[(sd.inits_off + i) as i64].val, inner_b) { return true; }
            i += 1;
        }
        return opt_tre_abandons(sd.spread, inner_b);
    }
    if k == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        var i: u32 = 0;
        while i < vd.inits_len {
            if opt_tre_abandons(g_ast_node_ids[(vd.inits_off + i) as i64], inner_b) { return true; }
            i += 1;
        }
        return false;
    }
    if k == NK_MATCHEXPR {
        if opt_tre_abandons(n.a, inner_b) { return true; }
        var i: u32 = 0;
        while i < n.c {
            if opt_tre_abandons(g_ast_arms[(n.b + i) as i64].body, inner_b) { return true; }
            i += 1;
        }
        return false;
    }
    if k == NK_INLINEBLOCK { return opt_tre_abandons(n.c, inner_b); }
    if k == NK_CALL {
        let cd = g_ast_calls[n.b as i64];
        if opt_has_cinfo(nid) {
            let ci = g_tc_calls[g_tc_naux[nid as i64] as i64];
            if ci.val_args_len > 0 {
                var vi: u32 = 0;
                while vi < ci.val_args_len {
                    if opt_tre_abandons(g_tc_call_args[(ci.val_args_off + vi) as i64], inner_b) { return true; }
                    vi += 1;
                }
            } else {
                if opt_tre_abandons(n.a, inner_b) { return true; }
                var ai: u32 = 0;
                while ai < cd.args_len {
                    if opt_tre_abandons(g_ast_node_ids[(cd.args_off + ai) as i64], inner_b) { return true; }
                    ai += 1;
                }
            }
            if ci.fv_body != NO_ID && opt_tre_abandons(ci.fv_body, inner_b) { return true; }
        } else {
            if opt_tre_abandons(n.a, inner_b) { return true; }
            var ai: u32 = 0;
            while ai < cd.args_len {
                if opt_tre_abandons(g_ast_node_ids[(cd.args_off + ai) as i64], inner_b) { return true; }
                ai += 1;
            }
        }
    }
    return false;
}

fn opt_tre_rebinds(call_nid: u32) -> bool {
    g_opt_tre_rb_p.clear();
    g_opt_tre_rb_v.clear();
    if !opt_has_cinfo(call_nid) { return false; }
    let ci = g_tc_calls[g_tc_naux[call_nid as i64] as i64];
    let sp = g_tc_specs[g_tre_sp as i64];
    if ci.val_args_len != sp.params_len { return false; }
    if opt_tre_abandons(call_nid, true) { return false; }
    var i: u32 = 0;
    while i < ci.val_args_len {
        let p = g_tc_var_ids[(sp.params_off + i) as i64];
        let a = g_tc_call_args[(ci.val_args_off + i) as i64];
        let pvd = g_tc_vars[p as i64];
        if a != NO_ID && g_ast_nodes[a as i64].kind == NK_IDENT && g_tc_nsym[a as i64] == p &&
           (opt_unwritten(p) || (g_ast_types[pvd.type_id as i64].kind == TY_REF && (pvd.flags & VF_ISVAR) == 0)) {
            i += 1;
            continue;
        }
        if !opt_tre_rebindable(p) { return false; }
        if g_ast_types[pvd.type_id as i64].kind == TY_REF && opt_tre_locate(a, false) != LOC_OUT { return false; }
        g_opt_tre_rb_p.push(p);
        g_opt_tre_rb_v.push(a);
        i += 1;
    }
    return true;
}

fn opt_tre_classify(v: u32) -> bool, u32, u32, u8 {
    if v == NO_ID || !opt_same_type(tc_get_node_ty(v), g_tre_rt) { return false, NO_ID, NO_ID, TK_PLUS; }
    let sc = opt_tre_self_call(v);
    if sc != NO_ID { return true, sc, NO_ID, TK_PLUS; }
    let n = g_ast_nodes[v as i64];
    if n.kind != NK_BINARY { return false, NO_ID, NO_ID, TK_PLUS; }
    let ok_a, _, _ = opt_tre_assoc_op(n.op);
    if !ok_a { return false, NO_ID, NO_ID, TK_PLUS; }
    if !opt_same_type(tc_get_node_ty(n.a), g_tre_rt) || !opt_same_type(tc_get_node_ty(n.b), g_tre_rt) {
        return false, NO_ID, NO_ID, TK_PLUS;
    }
    let scr = opt_tre_self_call(n.b);
    if scr != NO_ID { return true, scr, n.a, n.op; }
    let scl = opt_tre_self_call(n.a);
    if scl != NO_ID && opt_tre_pure(n.b) { return true, scl, n.b, n.op; }
    return false, NO_ID, NO_ID, TK_PLUS;
}

fn opt_tre_var_ref(vid: u32, at: u32) -> u32 {
    let an = g_ast_nodes[at as i64];
    let vd = g_tc_vars[vid as i64];
    let nid = ast_new_node(AstNode {
        kind:    NK_IDENT,
        fileidx: an.fileidx,
        line:    an.line,
        col:     an.col,
        text:    vd.name,
    });
    tc_ensure_node_tables();
    g_tc_nsym[nid as i64] = vid;
    tc_set_node_ty(nid, vd.type_id);
    return nid;
}

fn opt_tre_acc_var_form() {
    let body = g_tc_specs[g_tre_sp as i64].body;
    let bn = g_ast_nodes[body as i64];
    if bn.b == 0 || bn.c == NO_ID { return; }
    if g_ast_nodes[bn.c as i64].kind != NK_IDENT { return; }
    let v = g_tc_nsym[bn.c as i64];
    if v == NO_ID || v >= g_tc_vars.len || (g_tc_vars[v as i64].flags & VF_ISGLOBAL) != 0 { return; }
    let vd = g_tc_vars[v as i64];
    if !opt_same_type(vd.type_id, g_tre_rt) || !opt_same_type(tc_get_node_ty(bn.c), g_tre_rt) { return; }
    if (v < g_opt_addrof.len && g_opt_addrof[v as i64] > 0) || (vd.flags & VF_CAPTURED) != 0 { return; }
    var slot_idx = (bn.a + bn.b - 1) as i64;
    var wholestmt = true;
    let last_st = g_ast_node_ids[slot_idx];
    let lsn = g_ast_nodes[last_st as i64];
    if lsn.kind == NK_IFEXPR && lsn.c == NO_ID {
        let thn = g_ast_nodes[lsn.b as i64];
        if thn.b == 1 && thn.c == NO_ID {
            slot_idx = thn.a;
            wholestmt = false;
        }
    }
    let an_id = g_ast_node_ids[slot_idx];
    let an = g_ast_nodes[an_id as i64];
    if an.kind != NK_ASSIGN || (g_tc_nflags[an_id as i64] & TCNF_ASSIGN_POINTEE) != 0 { return; }
    let ok_cb, binop = opt_tre_compound_base(an.op);
    if !ok_cb { return; }
    if an.a == NO_ID || g_ast_nodes[an.a as i64].kind != NK_IDENT || g_tc_nsym[an.a as i64] != v { return; }
    let c = opt_tre_self_call(an.b);
    if c == NO_ID || !opt_same_type(tc_get_node_ty(an.b), g_tre_rt) { return; }
    if !opt_tre_rebinds(c) { return; }
    let bin = ast_new_node(AstNode {
        kind:    NK_BINARY,
        op:      binop,
        fileidx: an.fileidx,
        line:    an.line,
        col:     an.col,
        a:       opt_tre_var_ref(v, an_id),
        b:       an.b,
    });
    tc_ensure_node_tables();
    tc_set_node_ty(bin, g_tre_rt);
    let roff = g_ast_node_ids.len as u32;
    g_ast_node_ids.push(bin);
    let r = ast_new_node(AstNode {
        kind:    NK_RETURN,
        fileidx: an.fileidx,
        line:    an.line,
        col:     an.col,
        a:       roff,
        b:       1,
    });
    tc_ensure_node_tables();
    g_tc_nsym[r as i64] = g_tre_sp;
    g_tc_naux[r as i64] = g_tc_specs[g_tre_sp as i64].fn_id;
    tc_set_node_ty(r, g_tc_prim_void);
    g_ast_node_ids[slot_idx] = r;
    if wholestmt {
        g_ast_nodes[body as i64].c = NO_ID;
        tc_set_node_ty(body, g_tc_prim_void);
    }
}

fn opt_tre_step(ret_nid: u32, call_nid: u32, e_nid: u32) -> u32 {
    let rn = g_ast_nodes[ret_nid as i64];
    let sbase = g_opt_tmp_nodes.len;
    if e_nid != NO_ID {
        let a = ast_new_node(AstNode {
            kind:    NK_ASSIGN,
            op:      g_tre_comp,
            fileidx: rn.fileidx,
            line:    rn.line,
            col:     rn.col,
            a:       opt_tre_var_ref(g_tre_acc, ret_nid),
            b:       e_nid,
        });
        tc_ensure_node_tables();
        tc_set_node_ty(a, g_tc_prim_void);
        g_opt_tmp_nodes.push(a);
    }
    let _ = opt_tre_rebinds(call_nid);
    g_opt_tre_tmps.clear();
    if g_opt_tre_rb_p.len > 1 {
        var i: i64 = 0;
        while i < g_opt_tre_rb_p.len {
            let p = g_opt_tre_rb_p[i];
            let val = g_opt_tre_rb_v[i];
            var nv = g_tc_vars[p as i64];
            nv.flags = nv.flags & (~(VF_ISPARAM | VF_ISVAR | VF_CAPTURED));
            nv.owner_spec = g_tre_sp;
            let nvid = g_tc_vars.len as u32;
            g_tc_vars.push(nv);
            opt_ensure_var_tables();
            let noff = g_ast_spans.len as u32;
            g_ast_spans.push(nv.name);
            let ioff = g_ast_node_ids.len as u32;
            g_ast_node_ids.push(val);
            let vdid = g_ast_vardecls.len as u32;
            g_ast_vardecls.push(AstVarDeclData {
                names_off: noff,
                names_len: 1,
                inits_off: ioff,
                inits_len: 1,
                type_id:   NO_ID,
            });
            let vdn = ast_new_node(AstNode {
                kind:    NK_VARDECL,
                fileidx: rn.fileidx,
                line:    rn.line,
                col:     rn.col,
                b:       vdid,
            });
            tc_ensure_node_tables();
            g_tc_nsym[vdn as i64] = nvid;
            tc_set_node_ty(vdn, g_tc_prim_void);
            g_opt_tmp_nodes.push(vdn);
            g_opt_tre_tmps.push(nvid);
            i += 1;
        }
    }
    var i: i64 = 0;
    while i < g_opt_tre_rb_p.len {
        let p = g_opt_tre_rb_p[i];
        let val = if g_opt_tre_tmps.len == 0 { g_opt_tre_rb_v[i] } else { opt_tre_var_ref(g_opt_tre_tmps[i], ret_nid) };
        let aop = if g_ast_types[g_tc_vars[p as i64].type_id as i64].kind == TY_REF { TK_DOTASSIGN } else { TK_ASSIGN };
        let a = ast_new_node(AstNode {
            kind:    NK_ASSIGN,
            op:      aop,
            fileidx: rn.fileidx,
            line:    rn.line,
            col:     rn.col,
            a:       opt_tre_var_ref(p, ret_nid),
            b:       val,
        });
        tc_ensure_node_tables();
        tc_set_node_ty(a, g_tc_prim_void);
        g_opt_tmp_nodes.push(a);
        opt_ensure_var_tables();
        g_opt_writes[p as i64] += 1;
        i += 1;
    }
    let cont = ast_new_node(AstNode {
        kind:    NK_CONTINUE,
        fileidx: rn.fileidx,
        line:    rn.line,
        col:     rn.col,
    });
    tc_ensure_node_tables();
    tc_set_node_ty(cont, g_tc_prim_void);
    g_opt_tmp_nodes.push(cont);

    let scnt = g_opt_tmp_nodes.len - sbase;
    let soff = g_ast_node_ids.len as u32;
    var j = sbase;
    while j < g_opt_tmp_nodes.len { g_ast_node_ids.push(g_opt_tmp_nodes[j]); j += 1; }
    g_opt_tmp_nodes.pop_n(scnt);
    let blk = ast_new_node(AstNode {
        kind:    NK_BLOCK,
        fileidx: rn.fileidx,
        line:    rn.line,
        col:     rn.col,
        a:       soff,
        b:       scnt as u32,
        c:       NO_ID,
    });
    tc_ensure_node_tables();
    tc_set_node_ty(blk, g_tc_prim_void);
    return blk;
}

fn opt_tre_find_tail(ret_nid: u32) -> i64 {
    var i: i64 = 0;
    while i < g_opt_tre_ret.len {
        if g_opt_tre_ret[i] == ret_nid { return i; }
        i += 1;
    }
    return -1;
}

recursive fn opt_tre_rw_slot(nid: u32) -> u32 {
    if nid == NO_ID { return NO_ID; }
    var cur = nid;
    if g_ast_nodes[cur as i64].kind == NK_RETURN {
        let ti = opt_tre_find_tail(cur);
        if ti >= 0 { cur = opt_tre_step(cur, g_opt_tre_call[ti], g_opt_tre_e[ti]); }
    }
    opt_tre_rw_walk(cur);
    return cur;
}

recursive fn opt_tre_rw_walk(nid: u32) {
    if nid == NO_ID { return; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_BLOCK {
        var i: u32 = 0;
        while i < n.b {
            let idx = (n.a + i) as i64;
            g_ast_node_ids[idx] = opt_tre_rw_slot(g_ast_node_ids[idx]);
            i += 1;
        }
        if n.c != NO_ID { g_ast_nodes[nid as i64].c = opt_tre_rw_slot(n.c); }
        return;
    }
    if k == NK_IFEXPR {
        opt_tre_rw_walk(n.a);
        opt_tre_rw_walk(n.b);
        if n.c != NO_ID { g_ast_nodes[nid as i64].c = opt_tre_rw_slot(n.c); }
        return;
    }
    if k == NK_MATCHEXPR {
        opt_tre_rw_walk(n.a);
        var i: u32 = 0;
        while i < n.c {
            let aidx = (n.b + i) as i64;
            g_ast_arms[aidx].body = opt_tre_rw_slot(g_ast_arms[aidx].body);
            i += 1;
        }
        return;
    }
    if k == NK_UNARY || k == NK_ASCAST || k == NK_EARLYBLOCK || k == NK_LOOPEXPR ||
       k == NK_BREAK || k == NK_DEFER || k == NK_INCDEC || k == NK_DOT {
        opt_tre_rw_walk(n.a);
        return;
    }
    if k == NK_BINARY || k == NK_INDEX || k == NK_RANGEEXPR || k == NK_WHILE || k == NK_ASSIGN {
        opt_tre_rw_walk(n.a);
        opt_tre_rw_walk(n.b);
        return;
    }
    if k == NK_SLICEEXPR {
        opt_tre_rw_walk(n.a);
        opt_tre_rw_walk(n.b);
        opt_tre_rw_walk(n.c);
        return;
    }
    if k == NK_RETURN {
        var i: u32 = 0;
        while i < n.b { opt_tre_rw_walk(g_ast_node_ids[(n.a + i) as i64]); i += 1; }
        return;
    }
    if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG1) != 0 { opt_tre_rw_walk(n.c); return; }
        if (n.flags & NF_FLAG0) != 0 { opt_tre_rw_walk(n.a); opt_tre_rw_walk(n.b); return; }
        var i: u32 = 0;
        while i < n.b { opt_tre_rw_walk(g_ast_node_ids[(n.a + i) as i64]); i += 1; }
        return;
    }
    if k == NK_STRUCTLIT {
        let sd = g_ast_slits[n.b as i64];
        var i: u32 = 0;
        while i < sd.inits_len { opt_tre_rw_walk(g_ast_inits[(sd.inits_off + i) as i64].val); i += 1; }
        opt_tre_rw_walk(sd.spread);
        return;
    }
    if k == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        var i: u32 = 0;
        while i < vd.inits_len { opt_tre_rw_walk(g_ast_node_ids[(vd.inits_off + i) as i64]); i += 1; }
        return;
    }
    if k == NK_FORLOOP {
        let fd = g_ast_fors[n.b as i64];
        opt_tre_rw_walk(fd.iter);
        opt_tre_rw_walk(fd.body);
        return;
    }
    if k == NK_INLINEBLOCK { opt_tre_rw_walk(n.c); return; }
    if k == NK_CALL {
        let cd = g_ast_calls[n.b as i64];
        if opt_has_cinfo(nid) {
            let ci = g_tc_calls[g_tc_naux[nid as i64] as i64];
            if ci.val_args_len > 0 {
                var vi: u32 = 0;
                while vi < ci.val_args_len { opt_tre_rw_walk(g_tc_call_args[(ci.val_args_off + vi) as i64]); vi += 1; }
            } else {
                opt_tre_rw_walk(n.a);
                var ai: u32 = 0;
                while ai < cd.args_len { opt_tre_rw_walk(g_ast_node_ids[(cd.args_off + ai) as i64]); ai += 1; }
            }
            if ci.fv_body != NO_ID { opt_tre_rw_walk(ci.fv_body); }
        } else {
            opt_tre_rw_walk(n.a);
            var ai: u32 = 0;
            while ai < cd.args_len { opt_tre_rw_walk(g_ast_node_ids[(cd.args_off + ai) as i64]); ai += 1; }
        }
    }
}

recursive fn opt_tre_fold_returns(nid: u32) {
    if nid == NO_ID { return; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_RETURN && g_tc_naux[nid as i64] == g_tc_specs[g_tre_sp as i64].fn_id && n.b == 1 {
        let val = g_ast_node_ids[n.a as i64];
        opt_tre_fold_returns(val);
        let vn = g_ast_nodes[val as i64];
        if vn.kind == NK_INTLIT && g_ast_i64s[vn.a as i64] == g_tre_ident {
            g_ast_node_ids[n.a as i64] = opt_tre_var_ref(g_tre_acc, nid);
            return;
        }
        let bin = ast_new_node(AstNode {
            kind:    NK_BINARY,
            op:      g_tre_op,
            fileidx: n.fileidx,
            line:    n.line,
            col:     n.col,
            a:       opt_tre_var_ref(g_tre_acc, nid),
            b:       val,
        });
        tc_ensure_node_tables();
        tc_set_node_ty(bin, g_tre_rt);
        g_ast_node_ids[n.a as i64] = bin;
        return;
    }
    if k == NK_UNARY || k == NK_ASCAST || k == NK_EARLYBLOCK || k == NK_LOOPEXPR ||
       k == NK_BREAK || k == NK_DEFER || k == NK_INCDEC || k == NK_DOT {
        opt_tre_fold_returns(n.a);
        return;
    }
    if k == NK_BINARY || k == NK_INDEX || k == NK_RANGEEXPR || k == NK_WHILE || k == NK_ASSIGN {
        opt_tre_fold_returns(n.a);
        opt_tre_fold_returns(n.b);
        return;
    }
    if k == NK_SLICEEXPR || k == NK_IFEXPR {
        opt_tre_fold_returns(n.a);
        opt_tre_fold_returns(n.b);
        opt_tre_fold_returns(n.c);
        return;
    }
    if k == NK_BLOCK || k == NK_RETURN {
        var i: u32 = 0;
        while i < n.b { opt_tre_fold_returns(g_ast_node_ids[(n.a + i) as i64]); i += 1; }
        if k == NK_BLOCK { opt_tre_fold_returns(n.c); }
        return;
    }
    if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG1) != 0 { opt_tre_fold_returns(n.c); return; }
        if (n.flags & NF_FLAG0) != 0 { opt_tre_fold_returns(n.a); opt_tre_fold_returns(n.b); return; }
        var i: u32 = 0;
        while i < n.b { opt_tre_fold_returns(g_ast_node_ids[(n.a + i) as i64]); i += 1; }
        return;
    }
    if k == NK_STRUCTLIT {
        let sd = g_ast_slits[n.b as i64];
        var i: u32 = 0;
        while i < sd.inits_len { opt_tre_fold_returns(g_ast_inits[(sd.inits_off + i) as i64].val); i += 1; }
        opt_tre_fold_returns(sd.spread);
        return;
    }
    if k == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        var i: u32 = 0;
        while i < vd.inits_len { opt_tre_fold_returns(g_ast_node_ids[(vd.inits_off + i) as i64]); i += 1; }
        return;
    }
    if k == NK_FORLOOP {
        let fd = g_ast_fors[n.b as i64];
        opt_tre_fold_returns(fd.iter);
        opt_tre_fold_returns(fd.body);
        return;
    }
    if k == NK_MATCHEXPR {
        opt_tre_fold_returns(n.a);
        var i: u32 = 0;
        while i < n.c { opt_tre_fold_returns(g_ast_arms[(n.b + i) as i64].body); i += 1; }
        return;
    }
    if k == NK_INLINEBLOCK { opt_tre_fold_returns(n.c); return; }
    if k == NK_CALL {
        let cd = g_ast_calls[n.b as i64];
        if opt_has_cinfo(nid) {
            let ci = g_tc_calls[g_tc_naux[nid as i64] as i64];
            if ci.val_args_len > 0 {
                var vi: u32 = 0;
                while vi < ci.val_args_len { opt_tre_fold_returns(g_tc_call_args[(ci.val_args_off + vi) as i64]); vi += 1; }
            } else {
                opt_tre_fold_returns(n.a);
                var ai: u32 = 0;
                while ai < cd.args_len { opt_tre_fold_returns(g_ast_node_ids[(cd.args_off + ai) as i64]); ai += 1; }
            }
            if ci.fv_body != NO_ID { opt_tre_fold_returns(ci.fv_body); }
        } else {
            opt_tre_fold_returns(n.a);
            var ai: u32 = 0;
            while ai < cd.args_len { opt_tre_fold_returns(g_ast_node_ids[(cd.args_off + ai) as i64]); ai += 1; }
        }
    }
}

recursive fn opt_tre_diverges(nid: u32) -> bool {
    if nid == NO_ID { return false; }
    if opt_jumps(nid) { return true; }
    let n = g_ast_nodes[nid as i64];
    if n.kind == NK_BLOCK && n.c == NO_ID && n.b > 0 {
        return opt_tre_diverges(g_ast_node_ids[(n.a + n.b - 1) as i64]);
    }
    return false;
}

var g_tre_seen_self: bool = false;

recursive fn opt_tre_applicable(nid: u32) -> bool {
    if nid == NO_ID { return true; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_RETURN {
        if g_tc_naux[nid as i64] == g_tc_specs[g_tre_sp as i64].fn_id && n.b != 1 { return false; }
        var i: u32 = 0;
        while i < n.b { if !opt_tre_applicable(g_ast_node_ids[(n.a + i) as i64]) { return false; } i += 1; }
        return true;
    }
    if k == NK_CALL {
        if opt_tre_self_call(nid) != NO_ID { g_tre_seen_self = true; }
        let bi = if nid < g_tc_nbi.len { g_tc_nbi[nid as i64] } else { B_NONE };
        if bi == B_NONE && g_tc_nsym[nid as i64] != NO_ID && opt_spec_needs(g_tc_nsym[nid as i64], g_tre_sp) { return false; }
        let cd = g_ast_calls[n.b as i64];
        if opt_has_cinfo(nid) {
            let ci = g_tc_calls[g_tc_naux[nid as i64] as i64];
            var i: u32 = 0;
            while i < ci.dispatch_len {
                if opt_spec_needs(g_tc_spec_ids[(ci.dispatch_off + i) as i64], g_tre_sp) { return false; }
                i += 1;
            }
            if ci.val_args_len > 0 {
                var vi: u32 = 0;
                while vi < ci.val_args_len {
                    if !opt_tre_applicable(g_tc_call_args[(ci.val_args_off + vi) as i64]) { return false; }
                    vi += 1;
                }
            } else {
                if !opt_tre_applicable(n.a) { return false; }
                var ai: u32 = 0;
                while ai < cd.args_len { if !opt_tre_applicable(g_ast_node_ids[(cd.args_off + ai) as i64]) { return false; } ai += 1; }
            }
            if ci.fv_body != NO_ID && !opt_tre_applicable(ci.fv_body) { return false; }
        } else {
            if !opt_tre_applicable(n.a) { return false; }
            var ai: u32 = 0;
            while ai < cd.args_len { if !opt_tre_applicable(g_ast_node_ids[(cd.args_off + ai) as i64]) { return false; } ai += 1; }
        }
        return true;
    }
    if k == NK_UNARY || k == NK_ASCAST || k == NK_EARLYBLOCK || k == NK_LOOPEXPR ||
       k == NK_BREAK || k == NK_DEFER || k == NK_INCDEC || k == NK_DOT {
        return opt_tre_applicable(n.a);
    }
    if k == NK_BINARY || k == NK_INDEX || k == NK_RANGEEXPR || k == NK_WHILE || k == NK_ASSIGN {
        return opt_tre_applicable(n.a) && opt_tre_applicable(n.b);
    }
    if k == NK_SLICEEXPR || k == NK_IFEXPR {
        return opt_tre_applicable(n.a) && opt_tre_applicable(n.b) && opt_tre_applicable(n.c);
    }
    if k == NK_BLOCK {
        var i: u32 = 0;
        while i < n.b { if !opt_tre_applicable(g_ast_node_ids[(n.a + i) as i64]) { return false; } i += 1; }
        return opt_tre_applicable(n.c);
    }
    if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG1) != 0 { return opt_tre_applicable(n.c); }
        if (n.flags & NF_FLAG0) != 0 { return opt_tre_applicable(n.a) && opt_tre_applicable(n.b); }
        var i: u32 = 0;
        while i < n.b { if !opt_tre_applicable(g_ast_node_ids[(n.a + i) as i64]) { return false; } i += 1; }
        return true;
    }
    if k == NK_STRUCTLIT {
        let sd = g_ast_slits[n.b as i64];
        var i: u32 = 0;
        while i < sd.inits_len { if !opt_tre_applicable(g_ast_inits[(sd.inits_off + i) as i64].val) { return false; } i += 1; }
        return opt_tre_applicable(sd.spread);
    }
    if k == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        var i: u32 = 0;
        while i < vd.inits_len { if !opt_tre_applicable(g_ast_node_ids[(vd.inits_off + i) as i64]) { return false; } i += 1; }
        return true;
    }
    if k == NK_FORLOOP {
        let fd = g_ast_fors[n.b as i64];
        return opt_tre_applicable(fd.iter) && opt_tre_applicable(fd.body);
    }
    if k == NK_MATCHEXPR {
        if !opt_tre_applicable(n.a) { return false; }
        var i: u32 = 0;
        while i < n.c { if !opt_tre_applicable(g_ast_arms[(n.b + i) as i64].body) { return false; } i += 1; }
        return true;
    }
    if k == NK_INLINEBLOCK { return opt_tre_applicable(n.c); }
    return true;
}

recursive fn opt_tre_has_defer(nid: u32) -> bool {
    if nid == NO_ID { return false; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_FNDECL { return false; }
    if k == NK_DEFER { return true; }
    if k == NK_UNARY || k == NK_ASCAST || k == NK_EARLYBLOCK || k == NK_LOOPEXPR ||
       k == NK_BREAK || k == NK_INCDEC || k == NK_DOT {
        return opt_tre_has_defer(n.a);
    }
    if k == NK_BINARY || k == NK_INDEX || k == NK_RANGEEXPR || k == NK_WHILE || k == NK_ASSIGN {
        return opt_tre_has_defer(n.a) || opt_tre_has_defer(n.b);
    }
    if k == NK_SLICEEXPR || k == NK_IFEXPR {
        return opt_tre_has_defer(n.a) || opt_tre_has_defer(n.b) || opt_tre_has_defer(n.c);
    }
    if k == NK_BLOCK || k == NK_RETURN {
        var i: u32 = 0;
        while i < n.b { if opt_tre_has_defer(g_ast_node_ids[(n.a + i) as i64]) { return true; } i += 1; }
        return k == NK_BLOCK && opt_tre_has_defer(n.c);
    }
    if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG1) != 0 { return opt_tre_has_defer(n.c); }
        if (n.flags & NF_FLAG0) != 0 { return opt_tre_has_defer(n.a) || opt_tre_has_defer(n.b); }
        var i: u32 = 0;
        while i < n.b { if opt_tre_has_defer(g_ast_node_ids[(n.a + i) as i64]) { return true; } i += 1; }
        return false;
    }
    if k == NK_STRUCTLIT {
        let sd = g_ast_slits[n.b as i64];
        var i: u32 = 0;
        while i < sd.inits_len { if opt_tre_has_defer(g_ast_inits[(sd.inits_off + i) as i64].val) { return true; } i += 1; }
        return opt_tre_has_defer(sd.spread);
    }
    if k == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        var i: u32 = 0;
        while i < vd.inits_len { if opt_tre_has_defer(g_ast_node_ids[(vd.inits_off + i) as i64]) { return true; } i += 1; }
        return false;
    }
    if k == NK_FORLOOP {
        let fd = g_ast_fors[n.b as i64];
        return opt_tre_has_defer(fd.iter) || opt_tre_has_defer(fd.body);
    }
    if k == NK_MATCHEXPR {
        if opt_tre_has_defer(n.a) { return true; }
        var i: u32 = 0;
        while i < n.c { if opt_tre_has_defer(g_ast_arms[(n.b + i) as i64].body) { return true; } i += 1; }
        return false;
    }
    if k == NK_INLINEBLOCK { return opt_tre_has_defer(n.c); }
    if k == NK_CALL {
        let cd = g_ast_calls[n.b as i64];
        if opt_has_cinfo(nid) {
            let ci = g_tc_calls[g_tc_naux[nid as i64] as i64];
            if ci.val_args_len > 0 {
                var vi: u32 = 0;
                while vi < ci.val_args_len { if opt_tre_has_defer(g_tc_call_args[(ci.val_args_off + vi) as i64]) { return true; } vi += 1; }
            } else {
                if opt_tre_has_defer(n.a) { return true; }
                var ai: u32 = 0;
                while ai < cd.args_len { if opt_tre_has_defer(g_ast_node_ids[(cd.args_off + ai) as i64]) { return true; } ai += 1; }
            }
            if ci.fv_body != NO_ID && opt_tre_has_defer(ci.fv_body) { return true; }
        } else {
            if opt_tre_has_defer(n.a) { return true; }
            var ai: u32 = 0;
            while ai < cd.args_len { if opt_tre_has_defer(g_ast_node_ids[(cd.args_off + ai) as i64]) { return true; } ai += 1; }
        }
    }
    return false;
}

recursive fn opt_tre_collect(nid: u32, tailok: bool) {
    if nid == NO_ID { return; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if tailok && k == NK_RETURN && g_tc_naux[nid as i64] == g_tc_specs[g_tre_sp as i64].fn_id && n.b == 1 {
        let ok, c, e, op = opt_tre_classify(g_ast_node_ids[n.a as i64]);
        if ok {
            g_opt_tre_ret.push(nid);
            g_opt_tre_call.push(c);
            g_opt_tre_e.push(e);
            g_opt_tre_op.push(op);
        }
    }
    if k == NK_CALL {
        let cd = g_ast_calls[n.b as i64];
        if opt_has_cinfo(nid) {
            let ci = g_tc_calls[g_tc_naux[nid as i64] as i64];
            if ci.val_args_len > 0 {
                var vi: u32 = 0;
                while vi < ci.val_args_len { opt_tre_collect(g_tc_call_args[(ci.val_args_off + vi) as i64], tailok); vi += 1; }
            } else {
                opt_tre_collect(n.a, tailok);
                var ai: u32 = 0;
                while ai < cd.args_len { opt_tre_collect(g_ast_node_ids[(cd.args_off + ai) as i64], tailok); ai += 1; }
            }
            if ci.fv_body != NO_ID { opt_tre_collect(ci.fv_body, false); }
        } else {
            opt_tre_collect(n.a, tailok);
            var ai: u32 = 0;
            while ai < cd.args_len { opt_tre_collect(g_ast_node_ids[(cd.args_off + ai) as i64], tailok); ai += 1; }
        }
        return;
    }
    let inner = tailok && k != NK_WHILE && k != NK_LOOPEXPR && k != NK_FORLOOP;
    if k == NK_UNARY || k == NK_ASCAST || k == NK_EARLYBLOCK || k == NK_LOOPEXPR ||
       k == NK_BREAK || k == NK_DEFER || k == NK_INCDEC || k == NK_DOT {
        opt_tre_collect(n.a, inner);
        return;
    }
    if k == NK_BINARY || k == NK_INDEX || k == NK_RANGEEXPR || k == NK_WHILE || k == NK_ASSIGN {
        opt_tre_collect(n.a, inner);
        opt_tre_collect(n.b, inner);
        return;
    }
    if k == NK_SLICEEXPR || k == NK_IFEXPR {
        opt_tre_collect(n.a, inner);
        opt_tre_collect(n.b, inner);
        opt_tre_collect(n.c, inner);
        return;
    }
    if k == NK_BLOCK || k == NK_RETURN {
        var i: u32 = 0;
        while i < n.b { opt_tre_collect(g_ast_node_ids[(n.a + i) as i64], inner); i += 1; }
        if k == NK_BLOCK { opt_tre_collect(n.c, inner); }
        return;
    }
    if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG1) != 0 { opt_tre_collect(n.c, inner); return; }
        if (n.flags & NF_FLAG0) != 0 { opt_tre_collect(n.a, inner); opt_tre_collect(n.b, inner); return; }
        var i: u32 = 0;
        while i < n.b { opt_tre_collect(g_ast_node_ids[(n.a + i) as i64], inner); i += 1; }
        return;
    }
    if k == NK_STRUCTLIT {
        let sd = g_ast_slits[n.b as i64];
        var i: u32 = 0;
        while i < sd.inits_len { opt_tre_collect(g_ast_inits[(sd.inits_off + i) as i64].val, inner); i += 1; }
        opt_tre_collect(sd.spread, inner);
        return;
    }
    if k == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        var i: u32 = 0;
        while i < vd.inits_len { opt_tre_collect(g_ast_node_ids[(vd.inits_off + i) as i64], inner); i += 1; }
        return;
    }
    if k == NK_FORLOOP {
        let fd = g_ast_fors[n.b as i64];
        opt_tre_collect(fd.iter, inner);
        opt_tre_collect(fd.body, inner);
        return;
    }
    if k == NK_MATCHEXPR {
        opt_tre_collect(n.a, inner);
        var i: u32 = 0;
        while i < n.c { opt_tre_collect(g_ast_arms[(n.b + i) as i64].body, inner); i += 1; }
        return;
    }
    if k == NK_INLINEBLOCK { opt_tre_collect(n.c, inner); }
}

fn opt_tail_recurse(sp_id: u32) {
    if g_opt_nc == 0 { return; }
    let sp = g_tc_specs[sp_id as i64];
    if sp.rets_len != 1 || sp.body == NO_ID { return; }
    let fn_d = g_ast_fns[sp.fn_id as i64];
    if sp.decreases != NO_ID || (fn_d.flags & (FNF_TOTAL | FNF_INHERIT_TOT)) != 0 || fn_d.contracts_len > 0 { return; }
    let rt = g_tc_type_ids[sp.rets_off as i64];
    let rtt = g_ast_types[rt as i64];
    if rtt.kind != TY_INT || rtt.storage == IS_VARINT { return; }
    if opt_tre_has_defer(sp.body) { return; }
    g_tre_sp = sp_id;
    g_tre_rt = rt;
    g_tre_acc = NO_ID;
    g_tre_op = TK_PLUS;
    g_tre_comp = TK_PLUSEQ;
    g_tre_ident = 0;
    g_tre_seen_self = false;
    if !opt_tre_applicable(sp.body) || !g_tre_seen_self { return; }
    opt_ensure_var_tables();
    g_opt_tre_bound_gen += 1;
    opt_tre_collect_bound(sp.body);
    opt_tre_acc_var_form();

    let body = sp.body;
    let tail = g_ast_nodes[body as i64].c;
    var tailisvalue = tail != NO_ID && tc_get_node_ty(tail) != NO_ID &&
                      g_ast_types[tc_get_node_ty(tail) as i64].kind != TY_VOID;
    if tail != NO_ID && g_ast_nodes[tail as i64].kind == NK_IFEXPR && g_ast_nodes[tail as i64].c == NO_ID {
        tailisvalue = false;
    }
    g_opt_tre_ret.clear();
    g_opt_tre_call.clear();
    g_opt_tre_e.clear();
    g_opt_tre_op.clear();
    opt_tre_collect(body, true);

    // Filter candidates by `opt_tre_rebinds` in-place
    var kept: i64 = 0;
    var fi:   i64 = 0;
    while fi < g_opt_tre_ret.len {
        if opt_tre_rebinds(g_opt_tre_call[fi]) {
            g_opt_tre_ret[kept] = g_opt_tre_ret[fi];
            g_opt_tre_call[kept] = g_opt_tre_call[fi];
            g_opt_tre_e[kept] = g_opt_tre_e[fi];
            g_opt_tre_op[kept] = g_opt_tre_op[fi];
            kept += 1;
        }
        fi += 1;
    }
    if g_opt_tre_ret.len > kept {
        let drop = g_opt_tre_ret.len - kept;
        g_opt_tre_ret.pop_n(drop);
        g_opt_tre_call.pop_n(drop);
        g_opt_tre_e.pop_n(drop);
        g_opt_tre_op.pop_n(drop);
    }

    var tail_c = NO_ID;
    var tail_e = NO_ID;
    var tail_op: u8 = TK_PLUS;
    var tailistail = false;
    if tailisvalue {
        let ok_t, tc, te, top = opt_tre_classify(tail);
        if ok_t && opt_tre_rebinds(tc) {
            tailistail = true;
            tail_c = tc;
            tail_e = te;
            tail_op = top;
        }
    }
    var haveop = false;
    fi = 0;
    while fi < g_opt_tre_ret.len {
        if g_opt_tre_e[fi] != NO_ID { g_tre_op = g_opt_tre_op[fi]; haveop = true; break; }
        fi += 1;
    }
    if !haveop && tailistail && tail_e != NO_ID { g_tre_op = tail_op; haveop = true; }
    if haveop {
        let _, cp, idv = opt_tre_assoc_op(g_tre_op);
        g_tre_comp = cp;
        g_tre_ident = idv;
    }

    // Keep only candidates matching `g_tre_op`
    kept = 0;
    fi = 0;
    while fi < g_opt_tre_ret.len {
        if g_opt_tre_e[fi] == NO_ID || g_opt_tre_op[fi] == g_tre_op {
            g_opt_tre_ret[kept] = g_opt_tre_ret[fi];
            g_opt_tre_call[kept] = g_opt_tre_call[fi];
            g_opt_tre_e[kept] = g_opt_tre_e[fi];
            g_opt_tre_op[kept] = g_opt_tre_op[fi];
            kept += 1;
        }
        fi += 1;
    }
    if g_opt_tre_ret.len > kept {
        let drop = g_opt_tre_ret.len - kept;
        g_opt_tre_ret.pop_n(drop);
        g_opt_tre_call.pop_n(drop);
        g_opt_tre_e.pop_n(drop);
        g_opt_tre_op.pop_n(drop);
    }
    let tail_usable = tailistail && (tail_e == NO_ID || tail_op == g_tre_op);
    if g_opt_tre_ret.len == 0 && !tail_usable { return; }

    // Committed: rewrite body into `var acc = <id>; loop { ... }`
    if tailisvalue {
        let tn = g_ast_nodes[tail as i64];
        let roff = g_ast_node_ids.len as u32;
        g_ast_node_ids.push(tail);
        let r = ast_new_node(AstNode {
            kind:    NK_RETURN,
            fileidx: tn.fileidx,
            line:    tn.line,
            col:     tn.col,
            a:       roff,
            b:       1,
        });
        tc_ensure_node_tables();
        g_tc_nsym[r as i64] = sp_id;
        g_tc_naux[r as i64] = sp.fn_id;
        tc_set_node_ty(r, g_tc_prim_void);
        let bn = g_ast_nodes[body as i64];
        let soff = g_ast_node_ids.len as u32;
        var si: u32 = 0;
        while si < bn.b { g_ast_node_ids.push(g_ast_node_ids[(bn.a + si) as i64]); si += 1; }
        g_ast_node_ids.push(r);
        g_ast_nodes[body as i64].a = soff;
        g_ast_nodes[body as i64].b = bn.b + 1;
        g_ast_nodes[body as i64].c = NO_ID;
        tc_set_node_ty(body, g_tc_prim_void);
        if tail_usable {
            g_opt_tre_ret.push(r);
            g_opt_tre_call.push(tail_c);
            g_opt_tre_e.push(tail_e);
            g_opt_tre_op.push(tail_op);
        }
    }
    if haveop {
        let fn_d = g_ast_fns[sp.fn_id as i64];
        let acc_id = g_tc_vars.len as u32;
        g_tc_vars.push(TcVar {
            name:       ast_text_add("acc"),
            type_id:    rt,
            fileidx:    fn_d.fileidx,
            line:       fn_d.line,
            col:        fn_d.col,
            flags:      VF_ISVAR | VF_ASSIGNED | VF_MAYBEASSIGNED,
            owner_spec: sp_id,
        });
        opt_ensure_var_tables();
        g_opt_writes[acc_id as i64] = 1;
        g_tre_acc = acc_id;
    }
    opt_tre_rw_walk(body);
    if g_tre_acc != NO_ID { opt_tre_fold_returns(body); }

    let bn2 = g_ast_nodes[body as i64];
    let ibase = g_opt_tmp_nodes.len;
    var si: u32 = 0;
    while si < bn2.b { g_opt_tmp_nodes.push(g_ast_node_ids[(bn2.a + si) as i64]); si += 1; }
    if bn2.c != NO_ID { g_opt_tmp_nodes.push(bn2.c); }
    let icnt = g_opt_tmp_nodes.len - ibase;
    if icnt == 0 || !opt_tre_diverges(g_opt_tmp_nodes[ibase + icnt - 1]) {
        let br = ast_new_node(AstNode {
            kind:    NK_BREAK,
            fileidx: bn2.fileidx,
            line:    bn2.line,
            col:     bn2.col,
            a:       NO_ID,
        });
        tc_ensure_node_tables();
        tc_set_node_ty(br, g_tc_prim_void);
        g_opt_tmp_nodes.push(br);
    }
    let final_icnt = g_opt_tmp_nodes.len - ibase;
    let isoff = g_ast_node_ids.len as u32;
    var ij = ibase;
    while ij < g_opt_tmp_nodes.len { g_ast_node_ids.push(g_opt_tmp_nodes[ij]); ij += 1; }
    g_opt_tmp_nodes.pop_n(final_icnt);
    let inner = ast_new_node(AstNode {
        kind:    NK_BLOCK,
        fileidx: bn2.fileidx,
        line:    bn2.line,
        col:     bn2.col,
        a:       isoff,
        b:       final_icnt as u32,
        c:       NO_ID,
    });
    tc_ensure_node_tables();
    tc_set_node_ty(inner, g_tc_prim_void);
    let lp = ast_new_node(AstNode {
        kind:    NK_LOOPEXPR,
        fileidx: bn2.fileidx,
        line:    bn2.line,
        col:     bn2.col,
        a:       inner,
    });
    tc_ensure_node_tables();
    tc_set_node_ty(lp, g_tc_prim_void);

    var acc_vdn = NO_ID;
    if g_tre_acc != NO_ID {
        let v = tc_wrap_storage(g_tre_ident, rtt.storage);
        let iidx = g_ast_i64s.len as u32;
        g_ast_i64s.push(v);
        let init_n = ast_new_node(AstNode {
            kind:    NK_INTLIT,
            flags:   if rtt.storage == IS_U64 && v < 0 { NF_FLAG0 } else { 0 },
            fileidx: bn2.fileidx,
            line:    bn2.line,
            col:     bn2.col,
            a:       iidx,
        });
        tc_ensure_node_tables();
        tc_set_node_ty(init_n, rt);
        let noff = g_ast_spans.len as u32;
        g_ast_spans.push(g_tc_vars[g_tre_acc as i64].name);
        let ioff = g_ast_node_ids.len as u32;
        g_ast_node_ids.push(init_n);
        let vdid = g_ast_vardecls.len as u32;
        g_ast_vardecls.push(AstVarDeclData {
            names_off: noff,
            names_len: 1,
            inits_off: ioff,
            inits_len: 1,
            type_id:   NO_ID,
        });
        let vdn = ast_new_node(AstNode {
            kind:    NK_VARDECL,
            flags:   NF_FLAG1,
            fileidx: bn2.fileidx,
            line:    bn2.line,
            col:     bn2.col,
            b:       vdid,
        });
        tc_ensure_node_tables();
        g_tc_nsym[vdn as i64] = g_tre_acc;
        tc_set_node_ty(vdn, g_tc_prim_void);
        acc_vdn = vdn;
    }
    let osoff = g_ast_node_ids.len as u32;
    var ocnt: u32 = 0;
    if acc_vdn != NO_ID {
        g_ast_node_ids.push(acc_vdn);
        ocnt += 1;
    }
    g_ast_node_ids.push(lp);
    ocnt += 1;
    g_ast_nodes[body as i64].a = osoff;
    g_ast_nodes[body as i64].b = ocnt;
    g_ast_nodes[body as i64].c = NO_ID;
    tc_set_node_ty(body, g_tc_prim_void);
    g_opt_tailloops += 1;
}

// ============================================================================
// Loop Shaping (`src/optimize_loops.h`)
// ============================================================================

fn opt_ls_private_scalar(v: u32) -> bool {
    if v == NO_ID || v >= g_tc_vars.len { return false; }
    let vd = g_tc_vars[v as i64];
    if (vd.flags & (VF_ISGLOBAL | VF_CAPTURED)) != 0 || vd.type_id == NO_ID { return false; }
    return v >= g_opt_addrof.len || g_opt_addrof[v as i64] == 0;
}

fn opt_ls_is_var_ref(nid: u32, v: u32) -> bool {
    return nid != NO_ID && g_ast_nodes[nid as i64].kind == NK_IDENT && g_tc_nsym[nid as i64] == v;
}

fn opt_ls_is_int_const(nid: u32, val: i64) -> bool {
    if nid == NO_ID || g_ast_nodes[nid as i64].kind != NK_INTLIT { return false; }
    let n = g_ast_nodes[nid as i64];
    return (n.flags & NF_FLAG0) == 0 && g_ast_i64s[n.a as i64] == val;
}

recursive fn opt_ls_writes(nid: u32, v: u32) -> bool {
    if nid == NO_ID { return false; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if (k == NK_ASSIGN || k == NK_INCDEC) && opt_ls_is_var_ref(n.a, v) { return true; }
    if k == NK_UNARY || k == NK_ASCAST || k == NK_EARLYBLOCK || k == NK_LOOPEXPR ||
       k == NK_BREAK || k == NK_DEFER || k == NK_INCDEC || k == NK_DOT {
        return opt_ls_writes(n.a, v);
    }
    if k == NK_BINARY || k == NK_INDEX || k == NK_RANGEEXPR || k == NK_WHILE || k == NK_ASSIGN {
        return opt_ls_writes(n.a, v) || opt_ls_writes(n.b, v);
    }
    if k == NK_SLICEEXPR || k == NK_IFEXPR {
        return opt_ls_writes(n.a, v) || opt_ls_writes(n.b, v) || opt_ls_writes(n.c, v);
    }
    if k == NK_BLOCK || k == NK_RETURN {
        var i: u32 = 0;
        while i < n.b { if opt_ls_writes(g_ast_node_ids[(n.a + i) as i64], v) { return true; } i += 1; }
        return k == NK_BLOCK && opt_ls_writes(n.c, v);
    }
    if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG1) != 0 { return opt_ls_writes(n.c, v); }
        if (n.flags & NF_FLAG0) != 0 { return opt_ls_writes(n.a, v) || opt_ls_writes(n.b, v); }
        var i: u32 = 0;
        while i < n.b { if opt_ls_writes(g_ast_node_ids[(n.a + i) as i64], v) { return true; } i += 1; }
        return false;
    }
    if k == NK_STRUCTLIT {
        let sd = g_ast_slits[n.b as i64];
        var i: u32 = 0;
        while i < sd.inits_len { if opt_ls_writes(g_ast_inits[(sd.inits_off + i) as i64].val, v) { return true; } i += 1; }
        return opt_ls_writes(sd.spread, v);
    }
    if k == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        var i: u32 = 0;
        while i < vd.inits_len { if opt_ls_writes(g_ast_node_ids[(vd.inits_off + i) as i64], v) { return true; } i += 1; }
        return false;
    }
    if k == NK_FORLOOP {
        let fd = g_ast_fors[n.b as i64];
        return opt_ls_writes(fd.iter, v) || opt_ls_writes(fd.body, v);
    }
    if k == NK_MATCHEXPR {
        if opt_ls_writes(n.a, v) { return true; }
        var i: u32 = 0;
        while i < n.c { if opt_ls_writes(g_ast_arms[(n.b + i) as i64].body, v) { return true; } i += 1; }
        return false;
    }
    if k == NK_INLINEBLOCK { return opt_ls_writes(n.c, v); }
    if k == NK_CALL {
        let cd = g_ast_calls[n.b as i64];
        if opt_has_cinfo(nid) {
            let ci = g_tc_calls[g_tc_naux[nid as i64] as i64];
            if ci.val_args_len > 0 {
                var vi: u32 = 0;
                while vi < ci.val_args_len { if opt_ls_writes(g_tc_call_args[(ci.val_args_off + vi) as i64], v) { return true; } vi += 1; }
            } else {
                if opt_ls_writes(n.a, v) { return true; }
                var ai: u32 = 0;
                while ai < cd.args_len { if opt_ls_writes(g_ast_node_ids[(cd.args_off + ai) as i64], v) { return true; } ai += 1; }
            }
            if ci.fv_body != NO_ID && opt_ls_writes(ci.fv_body, v) { return true; }
        } else {
            if opt_ls_writes(n.a, v) { return true; }
            var ai: u32 = 0;
            while ai < cd.args_len { if opt_ls_writes(g_ast_node_ids[(cd.args_off + ai) as i64], v) { return true; } ai += 1; }
        }
    }
    return false;
}

fn opt_ls_shape_while(wnid: u32) {
    let wn = g_ast_nodes[wnid as i64];
    if wn.a == NO_ID || g_ast_nodes[wn.a as i64].kind != NK_BINARY { return; }
    let cn = g_ast_nodes[wn.a as i64];
    var varn = NO_ID;
    if cn.op == TK_GT && opt_ls_is_int_const(cn.b, 0) { varn = cn.a; }
    else if cn.op == TK_LT && opt_ls_is_int_const(cn.a, 0) { varn = cn.b; }
    if varn == NO_ID || g_ast_nodes[varn as i64].kind != NK_IDENT { return; }
    let v = g_tc_nsym[varn as i64];
    if v == NO_ID || v >= g_tc_vars.len { return; }
    let vd = g_tc_vars[v as i64];
    if (vd.flags & VF_ISVAR) == 0 || vd.type_id == NO_ID { return; }
    let vt = g_ast_types[vd.type_id as i64];
    if vt.kind != TY_INT || vt.storage == IS_VARINT || !opt_ls_private_scalar(v) { return; }
    let bn = g_ast_nodes[wn.b as i64];
    if bn.b == 0 { return; }
    let st0 = g_ast_node_ids[bn.a as i64];
    let s0n = g_ast_nodes[st0 as i64];
    let is_dec = s0n.kind == NK_INCDEC && s0n.op == TK_DEC && opt_ls_is_var_ref(s0n.a, v);
    let is_sub = s0n.kind == NK_ASSIGN && s0n.op == TK_MINUSEQ && opt_ls_is_var_ref(s0n.a, v) && opt_ls_is_int_const(s0n.b, 1);
    if !is_dec && !is_sub { return; }
    var i: u32 = 1;
    while i < bn.b {
        if opt_ls_writes(g_ast_node_ids[(bn.a + i) as i64], v) { return; }
        i += 1;
    }
    if opt_ls_writes(bn.c, v) { return; }
    g_opt_countdown[wnid as i64] = 1;
}

fn opt_ls_zero_based_counter(fnid: u32) -> u32 {
    let n = g_ast_nodes[fnid as i64];
    let ik = g_tc_naux[fnid as i64] as u8;
    if ik == IK_ARRAY || ik == IK_SLICE {
        let ix = if n.b < g_tc_for_idx.len { g_tc_for_idx[n.b as i64] } else { NO_ID };
        if ix != NO_ID && ix < g_tc_vars.len && g_tc_vars[ix as i64].type_id != NO_ID &&
           g_ast_types[g_tc_vars[ix as i64].type_id as i64].storage == IS_I64 {
            return ix;
        }
        return NO_ID;
    }
    let fd = g_ast_fors[n.b as i64];
    if fd.iter != NO_ID && g_ast_nodes[fd.iter as i64].kind == NK_RANGEEXPR {
        if !opt_ls_is_int_const(g_ast_nodes[fd.iter as i64].a, 0) { return NO_ID; }
    }
    let ct = tc_get_node_ty(fd.iter);
    let v = g_tc_nsym[fnid as i64];
    if v == NO_ID || v >= g_tc_vars.len || ct == NO_ID { return NO_ID; }
    let vt = g_tc_vars[v as i64].type_id;
    if vt == NO_ID || g_ast_types[ct as i64].kind != TY_INT || g_ast_types[vt as i64].kind != TY_INT ||
       g_ast_types[vt as i64].storage != g_ast_types[ct as i64].storage {
        return NO_ID;
    }
    return v;
}

var g_ls_strip_k: i64 = 0;

recursive fn opt_ls_find_mods(nid: u32, ctr: u32) {
    if nid == NO_ID { return; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_BINARY && n.op == TK_MOD && opt_ls_is_var_ref(n.a, ctr) {
        if n.b != NO_ID && g_ast_nodes[n.b as i64].kind == NK_INTLIT && (g_ast_nodes[n.b as i64].flags & NF_FLAG0) == 0 {
            let kv = g_ast_i64s[g_ast_nodes[n.b as i64].a as i64];
            if kv >= 2 && kv <= OPT_MAXSTRIP && (g_ls_strip_k == 0 || kv == g_ls_strip_k) {
                g_ls_strip_k = kv;
                g_opt_ls_mods.push(nid);
            }
        }
    }
    if k == NK_UNARY || k == NK_ASCAST || k == NK_EARLYBLOCK || k == NK_LOOPEXPR ||
       k == NK_BREAK || k == NK_DEFER || k == NK_INCDEC || k == NK_DOT {
        opt_ls_find_mods(n.a, ctr);
        return;
    }
    if k == NK_BINARY || k == NK_INDEX || k == NK_RANGEEXPR || k == NK_WHILE || k == NK_ASSIGN {
        opt_ls_find_mods(n.a, ctr);
        opt_ls_find_mods(n.b, ctr);
        return;
    }
    if k == NK_SLICEEXPR || k == NK_IFEXPR {
        opt_ls_find_mods(n.a, ctr);
        opt_ls_find_mods(n.b, ctr);
        opt_ls_find_mods(n.c, ctr);
        return;
    }
    if k == NK_BLOCK || k == NK_RETURN {
        var i: u32 = 0;
        while i < n.b { opt_ls_find_mods(g_ast_node_ids[(n.a + i) as i64], ctr); i += 1; }
        if k == NK_BLOCK { opt_ls_find_mods(n.c, ctr); }
        return;
    }
    if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG1) != 0 { opt_ls_find_mods(n.c, ctr); return; }
        if (n.flags & NF_FLAG0) != 0 { opt_ls_find_mods(n.a, ctr); opt_ls_find_mods(n.b, ctr); return; }
        var i: u32 = 0;
        while i < n.b { opt_ls_find_mods(g_ast_node_ids[(n.a + i) as i64], ctr); i += 1; }
        return;
    }
    if k == NK_STRUCTLIT {
        let sd = g_ast_slits[n.b as i64];
        var i: u32 = 0;
        while i < sd.inits_len { opt_ls_find_mods(g_ast_inits[(sd.inits_off + i) as i64].val, ctr); i += 1; }
        opt_ls_find_mods(sd.spread, ctr);
        return;
    }
    if k == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        var i: u32 = 0;
        while i < vd.inits_len { opt_ls_find_mods(g_ast_node_ids[(vd.inits_off + i) as i64], ctr); i += 1; }
        return;
    }
    if k == NK_FORLOOP {
        let fd = g_ast_fors[n.b as i64];
        opt_ls_find_mods(fd.iter, ctr);
        opt_ls_find_mods(fd.body, ctr);
        return;
    }
    if k == NK_MATCHEXPR {
        opt_ls_find_mods(n.a, ctr);
        var i: u32 = 0;
        while i < n.c { opt_ls_find_mods(g_ast_arms[(n.b + i) as i64].body, ctr); i += 1; }
        return;
    }
    if k == NK_INLINEBLOCK { opt_ls_find_mods(n.c, ctr); return; }
    if k == NK_CALL {
        let cd = g_ast_calls[n.b as i64];
        if opt_has_cinfo(nid) {
            let ci = g_tc_calls[g_tc_naux[nid as i64] as i64];
            if ci.val_args_len > 0 {
                var vi: u32 = 0;
                while vi < ci.val_args_len { opt_ls_find_mods(g_tc_call_args[(ci.val_args_off + vi) as i64], ctr); vi += 1; }
            } else {
                opt_ls_find_mods(n.a, ctr);
                var ai: u32 = 0;
                while ai < cd.args_len { opt_ls_find_mods(g_ast_node_ids[(cd.args_off + ai) as i64], ctr); ai += 1; }
            }
            if ci.fv_body != NO_ID { opt_ls_find_mods(ci.fv_body, ctr); }
        } else {
            opt_ls_find_mods(n.a, ctr);
            var ai: u32 = 0;
            while ai < cd.args_len { opt_ls_find_mods(g_ast_node_ids[(cd.args_off + ai) as i64], ctr); ai += 1; }
        }
    }
}

fn opt_ls_shape_strip(fnid: u32) {
    let ctr = opt_ls_zero_based_counter(fnid);
    if ctr == NO_ID || (g_tc_vars[ctr as i64].flags & VF_CAPTURED) != 0 { return; }
    g_ls_strip_k = 0;
    g_opt_ls_mods.clear();
    opt_ls_find_mods(g_ast_fors[g_ast_nodes[fnid as i64].b as i64].body, ctr);
    if g_ls_strip_k == 0 { return; }
    let fi = fnid as i64;
    if fi >= g_opt_stripk.len {
        let n = g_ast_nodes.len;
        while g_opt_stripk.len < n { g_opt_stripk.push(0); }
        while g_opt_lanemod_off.len < n { g_opt_lanemod_off.push(0); }
        while g_opt_lanemod_len.len < n { g_opt_lanemod_len.push(0); }
    }
    g_opt_stripk[fi] = g_ls_strip_k as i32;
    let moff = g_opt_lanemods.len as u32;
    var i: i64 = 0;
    while i < g_opt_ls_mods.len { g_opt_lanemods.push(g_opt_ls_mods[i]); i += 1; }
    g_opt_lanemod_off[fi] = moff;
    g_opt_lanemod_len[fi] = g_opt_ls_mods.len as u32;
}

recursive fn opt_ls_pure_term(nid: u32, s: u32) -> bool {
    if nid == NO_ID { return true; }
    if opt_is_lit(nid) { return true; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_IDENT { let v = g_tc_nsym[nid as i64]; return v != NO_ID && v != s; }
    if k == NK_BINARY { return n.op != TK_QQUESTION && opt_ls_pure_term(n.a, s) && opt_ls_pure_term(n.b, s); }
    if k == NK_UNARY { return n.op != TK_BITAND && opt_ls_pure_term(n.a, s); }
    if k == NK_ASCAST { return opt_ls_pure_term(n.a, s); }
    if k == NK_INDEX { return opt_ls_pure_term(n.a, s) && opt_ls_pure_term(n.b, s); }
    if k == NK_DOT {
        if (n.flags & NF_FLAG0) != 0 { return false; }
        if (g_tc_nflags[nid as i64] & TCNF_VARIANT_CONST) != 0 { return true; }
        let bi = if nid < g_tc_nbi.len { g_tc_nbi[nid as i64] } else { B_NONE };
        return (opt_dot_is_field(nid) || bi == B_LEN || bi == B_CAP) && opt_ls_pure_term(n.a, s);
    }
    if k == NK_IFEXPR { return opt_ls_pure_term(n.a, s) && opt_ls_pure_term(n.b, s) && opt_ls_pure_term(n.c, s); }
    if k == NK_INLINEBLOCK {
        g_opt_ls_ibs.push(n.a);
        let ok = opt_ls_pure_term(n.c, s);
        g_opt_ls_ibs.pop();
        return ok;
    }
    if k == NK_RETURN {
        let tfn = g_tc_naux[nid as i64];
        var found = false;
        var i: i64 = 0;
        while i < g_opt_ls_ibs.len { if g_opt_ls_ibs[i] == tfn { found = true; break; } i += 1; }
        if !found { return false; }
        var vi: u32 = 0;
        while vi < n.b { if !opt_ls_pure_term(g_ast_node_ids[(n.a + vi) as i64], s) { return false; } vi += 1; }
        return true;
    }
    if k == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        if vd.names_len != 1 || vd.inits_len != 1 || (n.flags & NF_FLAG0) != 0 { return false; }
        let d = g_tc_nsym[nid as i64];
        if d == NO_ID || d >= g_tc_vars.len || (g_tc_vars[d as i64].flags & VF_CAPTURED) != 0 { return false; }
        let t = g_tc_vars[d as i64].type_id;
        if t == NO_ID { return false; }
        let tk = g_ast_types[t as i64].kind;
        if tk != TY_INT && tk != TY_FLT && tk != TY_BOOL { return false; }
        return opt_ls_pure_term(g_ast_node_ids[vd.inits_off as i64], s);
    }
    if k == NK_BLOCK {
        var i: u32 = 0;
        while i < n.b { if !opt_ls_pure_term(g_ast_node_ids[(n.a + i) as i64], s) { return false; } i += 1; }
        return opt_ls_pure_term(n.c, s);
    }
    return false;
}

fn opt_ls_shape_sum(fnid: u32) {
    let body = g_ast_fors[g_ast_nodes[fnid as i64].b as i64].body;
    let bn = g_ast_nodes[body as i64];
    var st = NO_ID;
    if bn.b == 1 && bn.c == NO_ID { st = g_ast_node_ids[bn.a as i64]; }
    else if bn.b == 0 { st = bn.c; }
    if st == NO_ID || g_ast_nodes[st as i64].kind != NK_ASSIGN { return; }
    let an = g_ast_nodes[st as i64];
    if an.op != TK_PLUSEQ || (g_tc_nflags[st as i64] & TCNF_ASSIGN_POINTEE) != 0 { return; }
    if an.a == NO_ID || g_ast_nodes[an.a as i64].kind != NK_IDENT { return; }
    let s = g_tc_nsym[an.a as i64];
    if s == NO_ID || s >= g_tc_vars.len || g_tc_vars[s as i64].type_id == NO_ID { return; }
    if g_ast_types[g_tc_vars[s as i64].type_id as i64].kind != TY_FLT || !opt_ls_private_scalar(s) { return; }
    g_opt_ls_ibs.clear();
    if !opt_ls_pure_term(an.b, s) { return; }
    g_opt_sumred[fnid as i64] = 1;
}

recursive fn opt_ls_walk(nid: u32) {
    if nid == NO_ID { return; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_FORLOOP {
        let fd = g_ast_fors[n.b as i64];
        if opt_count_nodes(fd.body) <= OPT_MAXBODY {
            opt_ls_shape_strip(nid);
            if nid >= g_opt_stripk.len || g_opt_stripk[nid as i64] == 0 { opt_ls_shape_sum(nid); }
        }
        opt_ls_walk(fd.iter);
        opt_ls_walk(fd.body);
        return;
    }
    if k == NK_WHILE {
        opt_ls_shape_while(nid);
        opt_ls_walk(n.a);
        opt_ls_walk(n.b);
        return;
    }
    if k == NK_UNARY || k == NK_ASCAST || k == NK_EARLYBLOCK || k == NK_LOOPEXPR ||
       k == NK_BREAK || k == NK_DEFER || k == NK_INCDEC || k == NK_DOT {
        opt_ls_walk(n.a);
        return;
    }
    if k == NK_BINARY || k == NK_INDEX || k == NK_RANGEEXPR || k == NK_ASSIGN {
        opt_ls_walk(n.a);
        opt_ls_walk(n.b);
        return;
    }
    if k == NK_SLICEEXPR || k == NK_IFEXPR {
        opt_ls_walk(n.a);
        opt_ls_walk(n.b);
        opt_ls_walk(n.c);
        return;
    }
    if k == NK_BLOCK || k == NK_RETURN {
        var i: u32 = 0;
        while i < n.b { opt_ls_walk(g_ast_node_ids[(n.a + i) as i64]); i += 1; }
        if k == NK_BLOCK { opt_ls_walk(n.c); }
        return;
    }
    if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG1) != 0 { opt_ls_walk(n.c); return; }
        if (n.flags & NF_FLAG0) != 0 { opt_ls_walk(n.a); opt_ls_walk(n.b); return; }
        var i: u32 = 0;
        while i < n.b { opt_ls_walk(g_ast_node_ids[(n.a + i) as i64]); i += 1; }
        return;
    }
    if k == NK_STRUCTLIT {
        let sd = g_ast_slits[n.b as i64];
        var i: u32 = 0;
        while i < sd.inits_len { opt_ls_walk(g_ast_inits[(sd.inits_off + i) as i64].val); i += 1; }
        opt_ls_walk(sd.spread);
        return;
    }
    if k == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        var i: u32 = 0;
        while i < vd.inits_len { opt_ls_walk(g_ast_node_ids[(vd.inits_off + i) as i64]); i += 1; }
        return;
    }
    if k == NK_MATCHEXPR {
        opt_ls_walk(n.a);
        var i: u32 = 0;
        while i < n.c { opt_ls_walk(g_ast_arms[(n.b + i) as i64].body); i += 1; }
        return;
    }
    if k == NK_INLINEBLOCK { opt_ls_walk(n.c); return; }
    if k == NK_CALL {
        let cd = g_ast_calls[n.b as i64];
        if opt_has_cinfo(nid) {
            let ci = g_tc_calls[g_tc_naux[nid as i64] as i64];
            if ci.val_args_len > 0 {
                var vi: u32 = 0;
                while vi < ci.val_args_len { opt_ls_walk(g_tc_call_args[(ci.val_args_off + vi) as i64]); vi += 1; }
            } else {
                opt_ls_walk(n.a);
                var ai: u32 = 0;
                while ai < cd.args_len { opt_ls_walk(g_ast_node_ids[(cd.args_off + ai) as i64]); ai += 1; }
            }
            if ci.fv_body != NO_ID { opt_ls_walk(ci.fv_body); }
        } else {
            opt_ls_walk(n.a);
            var ai: u32 = 0;
            while ai < cd.args_len { opt_ls_walk(g_ast_node_ids[(cd.args_off + ai) as i64]); ai += 1; }
        }
    }
}

fn opt_shape_loops() {
    opt_ensure_shape_tables();
    var i: i64 = 0;
    while i < g_tc_specs.len {
        let sp = g_tc_specs[i];
        if (sp.flags & SPF_LIVE) != 0 && sp.body != NO_ID &&
           (g_ast_fns[sp.fn_id as i64].flags2 & FNF2_TASK_FLOW) == 0 {
            opt_ls_walk(sp.body);
        }
        i += 1;
    }
}

// ============================================================================
// Post-TC Implicit Wrapper Materialization (`AutoRef` -> `&n`, `ToFloat` -> `n as flt`)
// ============================================================================

var g_opt_wrap_map: u32[>..<] = [];

fn opt_lookup_tofloat(nid: u32) -> u32, u32 {
    var i: i64 = g_tc_tofloats.len - 1;
    while i >= 0 {
        if g_tc_tofloats[i].nid == nid {
            return g_tc_tofloats[i].from_ty, g_tc_tofloats[i].flt_ty;
        }
        i -= 1;
    }
    return NO_ID, NO_ID;
}

recursive fn opt_materialize_node(nid: u32) -> u32 {
    if nid == NO_ID { return NO_ID; }
    if nid < g_opt_wrap_map.len && g_opt_wrap_map[nid as i64] != NO_ID {
        return g_opt_wrap_map[nid as i64];
    }
    while g_opt_wrap_map.len <= nid { g_opt_wrap_map.push(NO_ID); }
    g_opt_wrap_map[nid as i64] = nid;
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_CONSTFOR || k == NK_CONSTIF {
        let exp = if nid < g_tc_naux.len { g_tc_naux[nid as i64] } else { NO_ID };
        if exp != NO_ID {
            let r = opt_materialize_node(exp);
            g_opt_wrap_map[nid as i64] = r;
            return r;
        }
        return nid;
    }
    if k == NK_CONSTQUERY {
        let qv = nid < g_tc_naux.len && g_tc_naux[nid as i64] != 0;
        let b = ast_new_node(AstNode {
            kind:    NK_BOOLLIT,
            flags:   if qv { NF_FLAG0 } else { 0 },
            fileidx: n.fileidx,
            line:    n.line,
            col:     n.col,
        });
        tc_ensure_node_tables();
        tc_set_node_ty(b, g_tc_prim_bool);
        g_opt_wrap_map[nid as i64] = b;
        while g_opt_wrap_map.len <= b { g_opt_wrap_map.push(NO_ID); }
        g_opt_wrap_map[b as i64] = b;
        return b;
    }
    if k == NK_UNARY || k == NK_ASCAST || k == NK_EARLYBLOCK || k == NK_LOOPEXPR ||
       k == NK_BREAK || k == NK_DEFER || k == NK_INCDEC || k == NK_DOT {
        if n.a != NO_ID { g_ast_nodes[nid as i64].a = opt_materialize_node(n.a); }
    } else if k == NK_BINARY || k == NK_INDEX || k == NK_RANGEEXPR || k == NK_ASSIGN {
        if n.a != NO_ID { g_ast_nodes[nid as i64].a = opt_materialize_node(n.a); }
        if n.b != NO_ID { g_ast_nodes[nid as i64].b = opt_materialize_node(n.b); }
    } else if k == NK_SLICEEXPR || k == NK_IFEXPR || k == NK_WHILE {
        if n.a != NO_ID { g_ast_nodes[nid as i64].a = opt_materialize_node(n.a); }
        if n.b != NO_ID { g_ast_nodes[nid as i64].b = opt_materialize_node(n.b); }
        if n.c != NO_ID { g_ast_nodes[nid as i64].c = opt_materialize_node(n.c); }
    } else if k == NK_BLOCK {
        var i: u32 = 0;
        while i < n.b {
            let idx = (n.a + i) as i64;
            g_ast_node_ids[idx] = opt_materialize_node(g_ast_node_ids[idx]);
            i += 1;
        }
        if n.c != NO_ID { g_ast_nodes[nid as i64].c = opt_materialize_node(n.c); }
    } else if k == NK_RETURN {
        var i: u32 = 0;
        while i < n.b {
            let idx = (n.a + i) as i64;
            g_ast_node_ids[idx] = opt_materialize_node(g_ast_node_ids[idx]);
            i += 1;
        }
    } else if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG1) != 0 {
            if n.c != NO_ID { g_ast_nodes[nid as i64].c = opt_materialize_node(n.c); }
        } else if (n.flags & NF_FLAG0) != 0 {
            if n.a != NO_ID { g_ast_nodes[nid as i64].a = opt_materialize_node(n.a); }
            if n.b != NO_ID { g_ast_nodes[nid as i64].b = opt_materialize_node(n.b); }
        } else {
            var i: u32 = 0;
            while i < n.b {
                let idx = (n.a + i) as i64;
                g_ast_node_ids[idx] = opt_materialize_node(g_ast_node_ids[idx]);
                i += 1;
            }
        }
    } else if k == NK_STRUCTLIT {
        let sd = g_ast_slits[n.b as i64];
        if sd.spread != NO_ID { g_ast_slits[n.b as i64].spread = opt_materialize_node(sd.spread); }
        var i: u32 = 0;
        while i < sd.inits_len {
            let idx = (sd.inits_off + i) as i64;
            g_ast_inits[idx].val = opt_materialize_node(g_ast_inits[idx].val);
            i += 1;
        }
    } else if k == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        var i: u32 = 0;
        while i < vd.inits_len {
            let idx = (vd.inits_off + i) as i64;
            g_ast_node_ids[idx] = opt_materialize_node(g_ast_node_ids[idx]);
            i += 1;
        }
    } else if k == NK_FORLOOP {
        let fd = g_ast_fors[n.b as i64];
        g_ast_fors[n.b as i64].iter = opt_materialize_node(fd.iter);
        g_ast_fors[n.b as i64].body = opt_materialize_node(fd.body);
    } else if k == NK_MATCHEXPR {
        g_ast_nodes[nid as i64].a = opt_materialize_node(n.a);
        var i: u32 = 0;
        while i < n.c {
            let idx = (n.b + i) as i64;
            g_ast_arms[idx].body = opt_materialize_node(g_ast_arms[idx].body);
            i += 1;
        }
    } else if k == NK_INLINEBLOCK {
        if n.c != NO_ID { g_ast_nodes[nid as i64].c = opt_materialize_node(n.c); }
    } else if k == NK_CALL {
        let cd = g_ast_calls[n.b as i64];
        if n.a != NO_ID { g_ast_nodes[nid as i64].a = opt_materialize_node(n.a); }
        var ai: u32 = 0;
        while ai < cd.args_len {
            let idx = (cd.args_off + ai) as i64;
            g_ast_node_ids[idx] = opt_materialize_node(g_ast_node_ids[idx]);
            ai += 1;
        }
        if opt_has_cinfo(nid) {
            let ci = g_tc_calls[g_tc_naux[nid as i64] as i64];
            var vi: u32 = 0;
            while vi < ci.val_args_len {
                let idx = (ci.val_args_off + vi) as i64;
                g_tc_call_args[idx] = opt_materialize_node(g_tc_call_args[idx]);
                vi += 1;
            }
            if ci.fv_body != NO_ID {
                let nb = opt_materialize_node(ci.fv_body);
                g_tc_calls[g_tc_naux[nid as i64] as i64].fv_body = nb;
            }
            if ci.default_init != NO_ID {
                let ndi = opt_materialize_node(ci.default_init);
                g_tc_calls[g_tc_naux[nid as i64] as i64].default_init = ndi;
            }
        } else {
            if nid < g_tc_nflags.len && (g_tc_nflags[nid as i64] & TCNF_HAS_DEFAULTINIT) != 0 && g_tc_naux[nid as i64] != NO_ID {
                g_tc_naux[nid as i64] = opt_materialize_node(g_tc_naux[nid as i64]);
            }
        }
    }

    if nid >= g_tc_nflags.len { return nid; }
    let fl = g_tc_nflags[nid as i64];
    var res = nid;
    if (fl & TCNF_AUTOREF) != 0 {
        g_tc_nflags[nid as i64] = g_tc_nflags[nid as i64] & (~TCNF_AUTOREF);
        let ref_ty = tc_get_node_ty(nid);
        if ref_ty != NO_ID && g_ast_types[ref_ty as i64].kind == TY_REF {
            if k == NK_BLOCK && n.c != NO_ID {
                var blk_cur = nid;
                while g_ast_nodes[blk_cur as i64].kind == NK_BLOCK && g_ast_nodes[blk_cur as i64].c != NO_ID {
                    tc_set_node_ty(blk_cur, ref_ty);
                    let nxt_c = g_ast_nodes[blk_cur as i64].c;
                    if g_ast_nodes[nxt_c as i64].kind == NK_BLOCK && g_ast_nodes[nxt_c as i64].c != NO_ID {
                        blk_cur = nxt_c;
                    } else {
                        let u = ast_new_node(AstNode {
                            kind:    NK_UNARY,
                            op:      TK_BITAND,
                            flags:   NF_FLAG0,
                            fileidx: n.fileidx,
                            line:    n.line,
                            col:     n.col,
                            a:       nxt_c,
                        });
                        tc_ensure_node_tables();
                        tc_set_node_ty(u, ref_ty);
                        g_ast_nodes[blk_cur as i64].c = u;
                        break;
                    }
                }
            } else {
                let sub_ty = g_ast_types[ref_ty as i64].sub;
                if sub_ty != NO_ID { tc_set_node_ty(nid, sub_ty); }
                let u = ast_new_node(AstNode {
                    kind:    NK_UNARY,
                    op:      TK_BITAND,
                    flags:   NF_FLAG0,
                    fileidx: n.fileidx,
                    line:    n.line,
                    col:     n.col,
                    a:       res,
                });
                tc_ensure_node_tables();
                tc_set_node_ty(u, ref_ty);
                res = u;
            }
        }
    } else if (fl & TCNF_TOFLOAT) != 0 {
        g_tc_nflags[nid as i64] = g_tc_nflags[nid as i64] & (~TCNF_TOFLOAT);
        let from_ty, flt_ty = opt_lookup_tofloat(nid);
        if from_ty != NO_ID && flt_ty != NO_ID {
            if k == NK_BLOCK && n.c != NO_ID {
                var blk_cur = nid;
                while g_ast_nodes[blk_cur as i64].kind == NK_BLOCK && g_ast_nodes[blk_cur as i64].c != NO_ID {
                    tc_set_node_ty(blk_cur, flt_ty);
                    let nxt_c = g_ast_nodes[blk_cur as i64].c;
                    if g_ast_nodes[nxt_c as i64].kind == NK_BLOCK && g_ast_nodes[nxt_c as i64].c != NO_ID {
                        blk_cur = nxt_c;
                    } else {
                        tc_set_node_ty(nxt_c, from_ty);
                        let a = ast_new_node(AstNode {
                            kind:    NK_ASCAST,
                            fileidx: n.fileidx,
                            line:    n.line,
                            col:     n.col,
                            a:       nxt_c,
                            b:       flt_ty,
                        });
                        tc_ensure_node_tables();
                        tc_set_node_ty(a, flt_ty);
                        g_tc_naux[a as i64] = CAST_NUM;
                        g_tc_nflags[a as i64] = g_tc_nflags[a as i64] | TCNF_IMPLICIT;
                        g_ast_nodes[blk_cur as i64].c = a;
                        break;
                    }
                }
            } else {
                tc_set_node_ty(nid, from_ty);
                let a = ast_new_node(AstNode {
                    kind:    NK_ASCAST,
                    fileidx: n.fileidx,
                    line:    n.line,
                    col:     n.col,
                    a:       res,
                    b:       flt_ty,
                });
                tc_ensure_node_tables();
                tc_set_node_ty(a, flt_ty);
                g_tc_naux[a as i64] = CAST_NUM;
                g_tc_nflags[a as i64] = g_tc_nflags[a as i64] | TCNF_IMPLICIT;
                res = a;
            }
        }
    }
    if res != nid {
        g_opt_wrap_map[nid as i64] = res;
        while g_opt_wrap_map.len <= res { g_opt_wrap_map.push(NO_ID); }
        g_opt_wrap_map[res as i64] = res;
    }
    return res;
}

fn opt_materialize_wrappers() {
    g_opt_wrap_map.clear();
    var si: i64 = 0;
    while si < g_tc_specs.len {
        let sp = g_tc_specs[si];
        if sp.body != NO_ID { let _ = opt_materialize_node(sp.body); }
        si += 1;
    }
    var gi: i64 = 0;
    while gi < g_tc_global_vds.len {
        let gn = g_tc_global_vds[gi];
        let vd = g_ast_vardecls[g_ast_nodes[gn as i64].b as i64];
        var ii: u32 = 0;
        while ii < vd.inits_len {
            let idx = (vd.inits_off + ii) as i64;
            g_ast_node_ids[idx] = opt_materialize_node(g_ast_node_ids[idx]);
            ii += 1;
        }
        gi += 1;
    }
    var oi: i64 = 0;
    while oi < g_tc_task_ops.len {
        let onid = g_tc_task_ops[oi].nid;
        if onid != NO_ID && onid < g_opt_wrap_map.len && g_opt_wrap_map[onid as i64] != NO_ID {
            g_tc_task_ops[oi].nid = g_opt_wrap_map[onid as i64];
        }
        oi += 1;
    }
}

// ============================================================================
// Driver Entry Point (`comp_optimize_program`)
// ============================================================================

fn comp_optimize_program(level: i32, debug: bool) {
    opt_reset();
    opt_materialize_wrappers();
    g_opt_debug = debug;
    // Speculating on the fourth digit helps irregular decimal scans but
    // can lose to predictable scalar branches for fixed-width fields.
    g_opt_aggressive = level >= 3 && !debug;
    if level == 0 { g_opt_nc = 0; g_opt_ncu = 0; }
    else if level == 1 { g_opt_nc = 8; g_opt_ncu = 48; }
    else if level == 2 { g_opt_nc = 16; g_opt_ncu = 96; }
    else { g_opt_nc = 24; g_opt_ncu = 144; }

    var si: i64 = 0;
    while si < g_tc_specs.len {
        g_tc_specs[si].flags = g_tc_specs[si].flags & (~(SPF_LIVE | SPF_OUTOFLINE | SPF_CINLINE));
        g_tc_specs[si].uses = 0;
        si += 1;
    }
    opt_ensure_var_tables();
    opt_ensure_spec_tables();

    // 1. Reachability + postorder from roots
    opt_reach_roots();

    // 2. Write/address facts across every live body & root tree
    var pi: i64 = 0;
    while pi < g_opt_postorder.len {
        let sp = g_tc_specs[g_opt_postorder[pi] as i64];
        if sp.body != NO_ID { opt_analyze(sp.body); }
        pi += 1;
    }
    var gi: i64 = 0;
    while gi < g_tc_global_vds.len {
        let gn = g_tc_global_vds[gi];
        let vd = g_ast_vardecls[g_ast_nodes[gn as i64].b as i64];
        var ii: u32 = 0;
        while ii < vd.inits_len {
            opt_analyze(g_ast_node_ids[(vd.inits_off + ii) as i64]);
            ii += 1;
        }
        gi += 1;
    }

    // 3. Globals first (fold only) so constant scalar globals propagate everywhere
    g_opt_caninline = false;
    gi = 0;
    while gi < g_tc_global_vds.len {
        opt_global(g_tc_global_vds[gi]);
        gi += 1;
    }

    // 4. Every reachable specialization, callees before callers
    g_opt_caninline = g_opt_nc > 0;
    pi = 0;
    while pi < g_opt_postorder.len {
        let sp_id = g_opt_postorder[pi];
        g_opt_curspec = sp_id;
        g_ra_loop_nid = NO_ID;
        if g_opt_caninline { opt_setup_basecase(sp_id); }
        opt_body(sp_id);
        if !g_opt_debug { opt_tail_recurse(sp_id); }
        opt_scan(sp_id);
        pi += 1;
    }
    g_opt_curspec = NO_ID;
    g_bc_spec = NO_ID;

    // 5. Globals again, now able to inline into initializers
    gi = 0;
    while gi < g_tc_global_vds.len {
        opt_global(g_tc_global_vds[gi]);
        gi += 1;
    }

    // 6. Final liveness over rewritten trees
    si = 0;
    while si < g_tc_specs.len {
        g_tc_specs[si].flags = g_tc_specs[si].flags & (~SPF_LIVE);
        g_tc_specs[si].uses = 0;
        si += 1;
    }
    g_opt_postorder.clear();
    opt_reach_roots();
    if g_opt_caninline && !g_opt_debug { opt_promote_cycle_inline(); }
    if !g_opt_debug { opt_shape_loops(); }
}

fn comp_format_opt_stats(out: u8[>..]&) {
    var live_specs: i64 = 0;
    var si:         i64 = 0;
    while si < g_tc_specs.len {
        if (g_tc_specs[si].flags & SPF_LIVE) != 0 { live_specs += 1; }
        si += 1;
    }
    sh_append_i64(out, g_opt_inlined);
    out.push(' ');
    sh_append_i64(out, g_opt_basecases);
    out.push(' ');
    sh_append_i64(out, g_opt_folded);
    out.push(' ');
    sh_append_i64(out, g_opt_propagated);
    out.push(' ');
    sh_append_i64(out, g_opt_tailloops);
    out.push(' ');
    sh_append_i64(out, g_opt_reassociated);
    out.push(' ');
    sh_append_i64(out, live_specs);
}

fn comp_dump_opt_specs(out: u8[>..]&) {
    var si: i64 = 0;
    while si < g_tc_specs.len {
        let sp = g_tc_specs[si];
        if (sp.flags & SPF_LIVE) != 0 {
            let info = if si < g_opt_info.len { g_opt_info[si] } else { OptInlineInfo {} };
            let f = g_ast_fns[sp.fn_id as i64];
            out.append("// spec ");
            sh_append_i64(out, si);
            out.append(": uses ");
            sh_append_i64(out, sp.uses);
            out.append(", nodes ");
            sh_append_i64(out, info.nodecount);
            out.append(", nest ");
            sh_append_i64(out, info.nest);
            if (info.flags & OIF_NOINLINE) != 0 { out.append(", noinline"); }
            out.push('\n');
            out.append("fn ");
            out.append(ast_str(f.qname));
            out.push('(');
            var pi: u32 = 0;
            while pi < sp.params_len {
                if pi > 0 { out.append(", "); }
                let pvd = g_tc_vars[g_tc_var_ids[(sp.params_off + pi) as i64] as i64];
                out.append(ast_str(pvd.name));
                out.append(": ");
                g_tc_msg.clear();
                tc_append_type_str(g_tc_msg, pvd.type_id);
                out.append(g_tc_msg[..]);
                pi += 1;
            }
            out.append(") ");
            if sp.body != NO_ID { dump_node(out, sp.body, 0); }
            else { out.push(';'); }
            out.append("\n\n");
        }
        si += 1;
    }
}
